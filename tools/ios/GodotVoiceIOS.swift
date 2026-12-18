// Party voice on iOS (SEN-C-886): modules/net/voice_backend_ios.gd's lines over loopback UDP (46467) to the LiveKit
// bridge in native/voice/apple (SensenVoice: the Android plugin's commands and events as JSON). Protocol v1.1
// (SGODOT-387, 亚瑟), one line per packet, | between fields; every line Godot sends ends |key=<NativeBridgeKey>, and
// one without it is dropped (VOICE_CONNECT carries the LiveKit token):
//   Godot → native  VOICE_CAPS                           VOICE_CAPS and VOICE_MIC_STATE back
//                   VOICE_PERMISSION|<s>                 the system's microphone question (asked once; then its answer)
//                   VOICE_CONNECT|<s>|<url>|<token>|<listen 0/1>   (no listen field: 1)
//                   VOICE_LEASE|<s>|<ms>   VOICE_MIC|<s>|<0/1>   VOICE_LISTEN|<s>|<0/1>
//                   VOICE_VOLUME|<s>|<identity>|<0..1>   VOICE_SUBSCRIBE|<s>|<identity>|<0/1>
//                   VOICE_PUBLISH|<s>|<identity>|<0/1>   VOICE_DISCONNECT|<s>
//                   VOICE_SETTINGS                       this app's page in the system settings
//                   VOICE_ACK|<n>                        one-off n heard
//   native → Godot  VOICE_CAPS|<json>                    GodotVoicePlugin.capabilities()
//                   VOICE_MIC_STATE|<allowed 0/1>|<present 0/1>   microphone_allowed / has_microphone: at VOICE_CAPS,
//                                                        before a permission answer and whenever the app is back in front
//                   VOICE_EVENT|<n>|<json>               the plugin's event; n 0 a snapshot (participants, microphone,
//                                                        listening), else a one-off sent every 250 ms till VOICE_ACK|n
// Bootstrapped by GodotVoiceBoot.m; built in by tools/ios/inject_voice.py.
import Foundation
import Network
import SensenVoiceApple
import UIKit

@objc(GodotVoiceIOS)
final class GodotVoiceIOS: NSObject {
    @objc static let shared = GodotVoiceIOS()
    private static let port: NWEndpoint.Port = 46467
    private static let snapshots: Set<String> = ["participants", "microphone", "listening"]
    /// A one-off not answered is dropped after this many sends (30 s: Godot is not drawing while the app is inactive).
    private static let resendLimit = 120

    private var listener: NWListener?
    /// Godot's socket, the last one heard from with the key: where events go.
    private var client: NWConnection?
    private var retryScheduled = false
    private var counter = 0
    private var pending: [Int: (line: String, sends: Int)] = [:]
    private var resend: Timer?

    @objc class func setup() {
        _ = NativeBridgeKey.value   // written before Godot can ask
        SensenVoice.setEventHandler { text in DispatchQueue.main.async { shared.forward(text) } }
        shared.startListener()
        NotificationCenter.default.addObserver(shared, selector: #selector(becameActive),
            name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    /// Back from the system settings (or its microphone question): what Godot's recheck_microphone reads.
    @objc private func becameActive() { sendMicState() }

    private func startListener() {
        guard listener == nil else { return }
        do {
            let parameters = NWParameters.udp
            parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: Self.port)
            let l = try NWListener(using: parameters)
            listener = l
            l.stateUpdateHandler = { [weak self, weak l] state in
                guard let self, let l, self.listener === l else { return }
                switch state {
                case .ready:
                    NSLog("[GodotVoiceIOS] listener ready on loopback udp/46467")
                case .failed(let error):
                    NSLog("[GodotVoiceIOS] listener failed: \(error); will retry")
                    l.cancel()
                    self.listener = nil
                    self.scheduleRetry()
                default:
                    break
                }
            }
            l.newConnectionHandler = { [weak self] conn in
                guard let self else { conn.cancel(); return }
                conn.stateUpdateHandler = { [weak self, weak conn] state in
                    guard let self, let conn else { return }
                    switch state {
                    case .failed, .cancelled:
                        if self.client === conn { self.client = nil }
                    default:
                        break
                    }
                }
                conn.start(queue: .main)
                self.receiveLoop(conn)
            }
            l.start(queue: .main)
        } catch {
            NSLog("[GodotVoiceIOS] listener error: \(error)")
            scheduleRetry()
        }
    }

    private func scheduleRetry() {
        guard !retryScheduled else { return }
        retryScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self else { return }
            self.retryScheduled = false
            self.startListener()
        }
    }

    private func receiveLoop(_ conn: NWConnection) {
        conn.receiveMessage { [weak self] data, _, _, error in
            guard let self else { conn.cancel(); return }
            if error != nil { conn.cancel(); return }
            if let d = data, let s = String(data: d, encoding: .utf8) { self.handle(s, from: conn) }
            self.receiveLoop(conn)
        }
    }

    private func handle(_ msg: String, from conn: NWConnection) {
        var p = msg.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "|")
        guard NativeBridgeKey.accepts(p) else { return }
        p.removeLast()
        client = conn
        let session = p.count > 1 ? p[1] : ""
        func bit(_ i: Int) -> Bool { p.count > i && p[i] == "1" }
        switch p.first {
        case "VOICE_CAPS":
            send("VOICE_CAPS|" + SensenVoice.capabilities)
            sendMicState()
        case "VOICE_ACK" where p.count >= 2:
            if let n = Int(p[1]) { pending[n] = nil }
        case "VOICE_PERMISSION" where p.count >= 2:
            command(["op": "request_permission", "session": session])
        case "VOICE_CONNECT" where p.count >= 4:
            command(["op": "connect_voice", "session": session, "url": p[2], "token": p[3], "listening": p.count < 5 || bit(4)])
        case "VOICE_LEASE" where p.count >= 3:
            command(["op": "renew_lease", "session": session, "milliseconds": Int(p[2]) ?? 0])
        case "VOICE_MIC" where p.count >= 3:
            command(["op": "set_microphone", "session": session, "enabled": bit(2)])
        case "VOICE_LISTEN" where p.count >= 3:
            command(["op": "set_listening", "session": session, "enabled": bit(2)])
        case "VOICE_VOLUME" where p.count >= 4:
            command(["op": "set_participant_volume", "session": session, "identity": p[2], "volume": Double(p[3]) ?? 1])
        case "VOICE_SUBSCRIBE" where p.count >= 4:
            command(["op": "set_participant_subscribed", "session": session, "identity": p[2], "enabled": bit(3)])
        case "VOICE_PUBLISH" where p.count >= 4:
            command(["op": "set_publish_allowed", "session": session, "identity": p[2], "enabled": bit(3)])
        case "VOICE_DISCONNECT" where p.count >= 2:
            command(["op": "disconnect_voice", "session": session])
        case "VOICE_SETTINGS":
            if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
        default:
            break
        }
    }

    private func command(_ body: [String: Any]) {
        guard let json = try? JSONSerialization.data(withJSONObject: body) else { return }
        SensenVoice.command(String(decoding: json, as: UTF8.self))
    }

    /// One event of the bridge's: a snapshot once, a one-off numbered and sent till answered.
    private func forward(_ text: String) {
        let event = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
        let kind = event?["event"] as? String ?? ""
        if Self.snapshots.contains(kind) {
            send("VOICE_EVENT|0|" + text)
            return
        }
        if kind == "permission" { sendMicState() }   // read as allowed before the answer is taken
        counter += 1
        let line = "VOICE_EVENT|\(counter)|" + text
        pending[counter] = (line, 1)
        send(line)
        guard resend == nil else { return }
        resend = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            for (n, entry) in self.pending.sorted(by: { $0.key < $1.key }) {
                if entry.sends >= Self.resendLimit { self.pending[n] = nil; continue }
                self.pending[n] = (entry.line, entry.sends + 1)
                self.send(entry.line)
            }
            if self.pending.isEmpty { timer.invalidate(); self.resend = nil }
        }
    }

    private func sendMicState() {
        send("VOICE_MIC_STATE|\(SensenVoice.microphoneAllowed ? 1 : 0)|\(SensenVoice.hasMicrophone ? 1 : 0)")
    }

    private func send(_ line: String) {
        client?.send(content: Data(line.utf8), completion: .contentProcessed { _ in })
    }
}
