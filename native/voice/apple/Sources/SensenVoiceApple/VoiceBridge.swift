import Foundation
import AVFoundation
import LiveKit
#if os(iOS)
import UIKit
#endif

public typealias SensenVoiceCallback = @convention(c) (UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void
// Unregistration waits for in-flight delivery before an engine adapter can unload.
private final class CallbackRegistry: @unchecked Sendable {
    static let shared = CallbackRegistry()
    private let lock = NSRecursiveLock()
    private var callback: SensenVoiceCallback?
    private var context: UnsafeMutableRawPointer?
    private var handler: (@Sendable (String) -> Void)?
    func set(_ callback: SensenVoiceCallback?, _ context: UnsafeMutableRawPointer?) {
        lock.lock(); defer { lock.unlock() }
        self.callback = callback; self.context = context
    }
    func set(_ handler: (@Sendable (String) -> Void)?) {
        lock.lock(); defer { lock.unlock() }
        self.handler = handler
    }
    func emit(_ text: String) {
        lock.lock(); defer { lock.unlock() }
        text.withCString { callback?($0, context) }
        handler?(text)
    }
}
@_cdecl("sensen_voice_set_event_callback")
public func setVoiceCallback(_ callback: SensenVoiceCallback?, _ context: UnsafeMutableRawPointer?) {
    CallbackRegistry.shared.set(callback, context)
}
@_cdecl("sensen_voice_command")
public func voiceCommand(_ command: UnsafePointer<CChar>?) {
    guard let command else { return }
    SensenVoice.command(String(cString: command))
}

/// The same bridge for Swift callers (SEN-C-886: tools/ios/GodotVoiceIOS.swift, the app's loopback UDP adapter): the
/// Android plugin's (GodotVoicePlugin) commands as JSON {op, session, …}, its events back as the plugin's event JSON.
public enum SensenVoice {
    /// GodotVoicePlugin.capabilities(): what this side does, the same keys.
    public static var capabilities: String {
        var caps: [String: Any] = ["protocol": 1, "per_participant": true, "publish_permissions": true, "listen_only": true,
                                   "connect_listening": true, "microphone_check": true]
        #if os(iOS)
        caps["supported"] = true; caps["platform"] = "ios"
        #else
        caps["supported"] = false; caps["platform"] = "macos"
        #endif
        guard let bytes = try? JSONSerialization.data(withJSONObject: caps, options: [.sortedKeys]) else { return "{}" }
        return String(decoding: bytes, as: UTF8.self)
    }
    /// GodotVoicePlugin.microphone_allowed(): the system said yes already (no dialog).
    public static var microphoneAllowed: Bool {
        #if os(iOS)
        if #available(iOS 17.0, *) { return AVAudioApplication.shared.recordPermission == .granted }
        return AVAudioSession.sharedInstance().recordPermission == .granted
        #else
        return AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        #endif
    }
    /// GodotVoicePlugin.has_microphone() (SEN-C-740): this device has a microphone to turn on.
    public static var hasMicrophone: Bool {
        #if os(iOS)
        return AVAudioSession.sharedInstance().isInputAvailable
        #else
        return AVCaptureDevice.default(for: .audio) != nil
        #endif
    }
    /// Every event, as JSON (nil: none). Called on the main thread.
    public static func setEventHandler(_ handler: (@Sendable (String) -> Void)?) { CallbackRegistry.shared.set(handler) }
    public static func command(_ text: String) {
        Task { @MainActor in await VoiceBridge.shared.command(text) }
    }
}

/// GodotVoicePlugin's behaviour on LiveKit Swift: nothing is taken by itself (autoSubscribe off) — everyone not blocked
/// while listening; Mute is this phone's volume; Block keeps one's tracks from them (subscription permissions, by sid);
/// the microphone only with the system's yes and a microphone present. The game's audio session is left as it was.
@MainActor
private final class VoiceBridge: NSObject, RoomDelegate, @unchecked Sendable {
    static let shared = VoiceBridge()
    private var intent = ""
    private var generation = 0
    private var desiredMic = false
    private var microphoneTask: Task<Void, Never>?
    private var current: Room?
    private var session = ""
    private var listening = true
    private var muted = Set<String>()
    private var blocked = Set<String>()
    private var denied = Set<String>()
    private var expires = 0.0
    private var watchdog: Timer?
    private var foreground = true
    private var observers: [NSObjectProtocol] = []
    #if os(iOS)
    // Godot's own session (its category, mode and options) from before the first room, put back after each.
    private var gameAudio: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)?
    #endif
    override init() {
        super.init()
        #if os(iOS)
        // LiveKit would deactivate the shared session when a room ends, under Godot's running audio.
        AudioManager.shared.audioSession.isAutomaticDeactivationEnabled = false
        observers.append(NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.foreground = false; await self?.finish("BACKGROUND") }
        })
        observers.append(NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.foreground = true }
        })
        #endif
    }
    private func emit(_ kind: String, id: String? = nil, values: [String: Any] = [:]) {
        var data = values; data["event"] = kind; data["session"] = id ?? session
        guard let bytes = try? JSONSerialization.data(withJSONObject: data), let text = String(data: bytes, encoding: .utf8) else { return }
        CallbackRegistry.shared.emit(text)
    }
    func command(_ text: String) async {
        guard let bytes = text.data(using: .utf8), let body = (try? JSONSerialization.jsonObject(with: bytes)) as? [String: Any],
              let op = body["op"] as? String, let id = body["session"] as? String else { return }
        if op == "request_permission" {
            #if os(iOS)
            let answer: @Sendable (Bool) -> Void = { [weak self] granted in
                Task { @MainActor in self?.emit("permission", id: id, values: ["granted": granted]) }
            }
            if #available(iOS 17.0, *) { AVAudioApplication.requestRecordPermission(completionHandler: answer) }
            else { AVAudioSession.sharedInstance().requestRecordPermission(answer) }
            #else
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                Task { @MainActor in self?.emit("permission", id: id, values: ["granted": granted]) }
            }
            #endif
            return
        }
        if op == "connect_voice" {
            generation += 1
            let turn = generation
            intent = id
            await finish("REPLACED", send: false, cancelIntent: false)
            guard generation == turn, intent == id else { return }
            guard foreground, let url = body["url"] as? String, let token = body["token"] as? String else {
                emit("disconnected", id: id, values: ["reason": "BACKGROUND"]); return
            }
            // SEN-C-642's connect_voice_with: the room entered with the first Sound already (off: nobody's audio taken)
            session = id; listening = body["listening"] as? Bool ?? true
            muted = []; blocked = []; denied = []
            #if os(iOS)
            if gameAudio == nil {
                let audio = AVAudioSession.sharedInstance()
                gameAudio = (audio.category, audio.mode, audio.categoryOptions)
            }
            #endif
            let room = Room(delegate: self)
            current = room
            expires = ProcessInfo.processInfo.systemUptime + 20
            watchdog = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.current != nil else { return }
                    if ProcessInfo.processInfo.systemUptime >= self.expires { await self.finish("VOICE_EXPIRED") }
                }
            }
            do {
                // the blocks come right after connect_voice: Connected takes the rest (SGODOT-384)
                try await room.connect(url: url, token: token, connectOptions: ConnectOptions(autoSubscribe: false))
                guard current === room, session == id else { await room.disconnect(); return }
                applyPermissions(room); takeAllowed(room)
                snapshot("connected")
            } catch {
                if current === room { await finish("VOICE_CONNECT_FAILED") }
            }
            return
        }
        if op == "disconnect_voice" {
            if intent == id || session == id { await finish("LEFT") }
            return
        }
        guard session == id, let room = current else { return }
        let identity = body["identity"] as? String ?? ""
        switch op {
        case "renew_lease":
            expires = ProcessInfo.processInfo.systemUptime + Double(min(20000, max(0, body["milliseconds"] as? Int ?? 0))) / 1000
        case "set_microphone":
            desiredMic = body["enabled"] as? Bool ?? false
            guard microphoneTask == nil else { return }
            microphoneTask = Task { @MainActor in
                while current === room, session == id, !Task.isCancelled {
                    // SEN-C-740 and the plugin's own refusal: no microphone, or no yes from the system — said, and left off
                    if desiredMic && !SensenVoice.hasMicrophone {
                        desiredMic = false; emit("error", values: ["code": "MICROPHONE_UNAVAILABLE"])
                    }
                    if desiredMic && !SensenVoice.microphoneAllowed {
                        desiredMic = false; emit("error", values: ["code": "MICROPHONE_DENIED"])
                    }
                    let enabled = desiredMic
                    do { try await room.localParticipant.setMicrophone(enabled: enabled) }
                    catch { if current === room { desiredMic = false; emit("error", values: ["code": "MICROPHONE_FAILED"]) }; break }
                    if current === room { snapshot("microphone") }
                    if desiredMic == enabled { break }
                }
                if current === room { microphoneTask = nil }
            }
        case "set_listening":
            // off: unsubscribed, nothing downloaded (SEN-C-542); on: everyone not blocked again
            listening = body["enabled"] as? Bool ?? true
            takeAllowed(room); setVolumes(room); snapshot("listening")
        case "set_participant_volume":
            guard !identity.isEmpty else { return }
            if (body["volume"] as? Double ?? 1) <= 0 { muted.insert(identity) } else { muted.remove(identity) }
            setVolumes(room); snapshot("participants")
        case "set_participant_subscribed":
            guard !identity.isEmpty else { return }
            if body["enabled"] as? Bool ?? true { blocked.remove(identity) } else { blocked.insert(identity) }
            if let participant = room.remoteParticipants.values.first(where: { $0.identity?.stringValue == identity }) {
                takeAllowed(room, only: participant)
            }
            snapshot("participants")
        case "set_publish_allowed":
            guard !identity.isEmpty else { return }
            if body["enabled"] as? Bool ?? true { denied.remove(identity) } else { denied.insert(identity) }
            applyPermissions(room)
        case "set_speaker":
            #if os(iOS)
            do { try AVAudioSession.sharedInstance().overrideOutputAudioPort((body["enabled"] as? Bool ?? false) ? .speaker : .none) }
            catch { emit("error", values: ["code": "AUDIO_ROUTE_FAILED"]) }
            #endif
        default: break
        }
    }
    /// Whether this phone takes one person's audio: listening, and not blocked.
    private func takes(_ identity: String?) -> Bool { listening && !(identity.map { blocked.contains($0) } ?? false) }
    /// Every track of everyone here not blocked (or one person's only), and none of the rest.
    private func takeAllowed(_ room: Room, only: RemoteParticipant? = nil) {
        let people = only.map { [$0] } ?? Array(room.remoteParticipants.values)
        for participant in people {
            let allow = takes(participant.identity?.stringValue)
            for case let publication as RemoteTrackPublication in participant.trackPublications.values {
                Task { try? await publication.set(subscribed: allow) }
            }
        }
    }
    /// Nobody denied: everyone may subscribe. Otherwise only the room's others not denied (LiveKit Swift names them by sid).
    private func applyPermissions(_ room: Room) {
        let all = denied.isEmpty
        let allowed = all ? [] : room.remoteParticipants.values.compactMap { participant -> ParticipantTrackPermission? in
            guard let sid = participant.sid?.stringValue, let identity = participant.identity?.stringValue,
                  !denied.contains(identity) else { return nil }
            return ParticipantTrackPermission(participantSid: sid, allTracksAllowed: true)
        }
        Task { try? await room.localParticipant.setTrackSubscriptionPermissions(allParticipantsAllowed: all, trackPermissions: allowed) }
    }
    private func setVolumes(_ room: Room) {
        for participant in room.remoteParticipants.values {
            let identity = participant.identity?.stringValue ?? ""
            let volume: Double = !listening || muted.contains(identity) ? 0 : 1
            for publication in participant.trackPublications.values {
                (publication.track as? RemoteAudioTrack)?.volume = volume
            }
        }
    }
    /// Someone's microphone out and not muted, read off the publication itself (as the plugin, 383 6372bffe).
    private func micOn(_ participant: Participant) -> Bool {
        participant.trackPublications.values.contains { $0.source == .microphone && !$0.isMuted }
    }
    /// A remote participant whose audio this phone has subscribed to (allowed by them and taken by us).
    private func audible(_ participant: Participant) -> Bool {
        participant.trackPublications.values.contains { ($0 as? RemoteTrackPublication)?.track is RemoteAudioTrack }
    }
    private func snapshot(_ kind: String) {
        guard let room = current else { return }
        let all: [Participant] = [room.localParticipant] + Array(room.remoteParticipants.values)
        let rows: [[String: Any]] = all.compactMap { participant in
            guard let identity = participant.identity?.stringValue else { return nil }
            let local = participant === room.localParticipant
            // SGODOT-384: speaking or a microphone on only as far as this phone takes their audio
            let heard = local || audible(participant)
            return ["id": identity, "name": participant.name.flatMap { $0.isEmpty ? nil : $0 } ?? String(identity.prefix(8)),
                    "speaking": participant.isSpeaking && heard, "microphone": micOn(participant) && heard, "local": local,
                    "audible": heard, "muted": muted.contains(identity), "blocked": blocked.contains(identity)]
        }
        emit(kind, values: ["participants": rows, "microphone": micOn(room.localParticipant), "listening": listening])
    }
    private func finish(_ reason: String, send: Bool = true, cancelIntent: Bool = true) async {
        if cancelIntent { generation += 1; intent = "" }
        desiredMic = false
        microphoneTask?.cancel(); microphoneTask = nil
        let room = current, id = session
        current = nil; session = ""
        watchdog?.invalidate(); watchdog = nil
        if let room {
            try? await room.localParticipant.setMicrophone(enabled: false); await room.disconnect()
            #if os(iOS)
            if current == nil, let (category, mode, options) = gameAudio {
                try? AVAudioSession.sharedInstance().setCategory(category, mode: mode, options: options)
            }
            #endif
        }
        if send && !id.isEmpty { emit("disconnected", id: id, values: ["reason": reason]) }
    }
    nonisolated func roomDidConnect(_ room: Room) { update(room, "connected", take: true) }
    nonisolated func roomDidReconnect(_ room: Room) { update(room, "connected", take: true) }
    nonisolated func roomIsReconnecting(_ room: Room) { update(room, "reconnecting") }
    nonisolated func room(_ room: Room, participantDidConnect participant: RemoteParticipant) {
        // a newcomer allowed unless denied, and taken unless blocked — theirs alone (周瑜 on #661)
        Task { @MainActor in
            guard current === room else { return }
            applyPermissions(room); takeAllowed(room, only: participant); snapshot("participants")
        }
    }
    nonisolated func room(_ room: Room, participantDidDisconnect participant: RemoteParticipant) {
        Task { @MainActor in
            guard current === room else { return }
            applyPermissions(room); snapshot("participants")
        }
    }
    nonisolated func room(_ room: Room, didUpdateSpeakingParticipants participants: [Participant]) { update(room, "participants") }
    nonisolated func room(_ room: Room, participant: Participant, trackPublication: TrackPublication, didUpdateIsMuted isMuted: Bool) {
        update(room, "participants")
    }
    nonisolated func room(_ room: Room, participant: LocalParticipant, didPublishTrack publication: LocalTrackPublication) {
        update(room, "microphone")
    }
    nonisolated func room(_ room: Room, participant: RemoteParticipant, didPublishTrack publication: RemoteTrackPublication) {
        Task { @MainActor in
            guard current === room else { return }
            let allow = takes(participant.identity?.stringValue)
            Task { try? await publication.set(subscribed: allow) }
        }
    }
    nonisolated func room(_ room: Room, participant: RemoteParticipant, didSubscribeTrack publication: RemoteTrackPublication) {
        Task { @MainActor in
            guard current === room else { return }
            if !takes(participant.identity?.stringValue) {
                Task { try? await publication.set(subscribed: false) }
                return
            }
            setVolumes(room); snapshot("participants")
        }
    }
    nonisolated func room(_ room: Room, participant: RemoteParticipant, didUnsubscribeTrack publication: RemoteTrackPublication) {
        update(room, "participants")
    }
    nonisolated func room(_ room: Room, participant: RemoteParticipant, trackPublication: RemoteTrackPublication, didUpdateIsSubscriptionAllowed isSubscriptionAllowed: Bool) {
        update(room, "participants")
    }
    nonisolated func room(_ room: Room, didDisconnectWithError error: LiveKitError?) {
        Task { @MainActor in if current === room { await finish("DISCONNECTED") } }
    }
    nonisolated private func update(_ room: Room, _ kind: String, take: Bool = false) {
        Task { @MainActor in
            guard current === room else { return }
            // a full reconnect builds every publication anew, unsubscribed (亚瑟 on 2.28.2)
            if take { applyPermissions(room); takeAllowed(room) }
            setVolumes(room)
            if kind == "reconnecting" { emit(kind) } else { snapshot(kind) }
        }
    }
}
