package com.sensen.voice

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import io.livekit.android.ConnectOptions
import io.livekit.android.LiveKit
import io.livekit.android.events.RoomEvent
import io.livekit.android.events.collect
import io.livekit.android.room.Room
import io.livekit.android.room.participant.LocalParticipant
import io.livekit.android.room.participant.Participant
import io.livekit.android.room.participant.ParticipantTrackPermission
import io.livekit.android.room.participant.RemoteParticipant
import io.livekit.android.room.track.RemoteAudioTrack
import io.livekit.android.room.track.RemoteTrackPublication
import io.livekit.android.room.track.Track
import io.livekit.android.util.LoggingLevel
import com.twilio.audioswitch.AudioDevice
import com.sensen.permission.PermissionActivity
import kotlinx.coroutines.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot
import org.json.JSONArray
import org.json.JSONObject
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicLong

/** Audio stays in the official native SDK. No samples, URLs or credentials are logged. */
class GodotVoicePlugin(godot: Godot) : GodotPlugin(godot) {
    private val handler = Handler(Looper.getMainLooper())
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val micLock = Mutex()
    private var room: Room? = null
    private var eventJob: Job? = null
    private var connectJob: Job? = null
    private var session = ""
    private var foreground = true
    private var permissionRequest = ""
    private var permissionResult: Boolean? = null
    private var expiresAt = 0L
    private var desiredMic = false
    private var listening = true
    // P0 rooms (2026-11-02): per person, by LiveKit identity (the hub's peer id) — Mute is this phone's volume only,
    // Block never subscribes to them. Both last one session; Godot sets them again after each connect.
    private val muted = mutableSetOf<String>()
    private val blocked = mutableSetOf<String>()
    // SGODOT-384: whom this phone's own tracks are kept from — LiveKit refuses them the subscription (a changed client
    // cannot take it either); everyone else in the room is allowed, the list renewed as people come and go.
    private val denied = mutableSetOf<String>()
    private val decodedFrames = AtomicLong()
    private val decodedEnergy = AtomicLong()
    private val watchdog = object : Runnable {
        override fun run() {
            if (room != null && SystemClock.elapsedRealtime() >= expiresAt) finish("VOICE_EXPIRED")
            if (room != null) handler.postDelayed(this, 500)
        }
    }
    override fun getPluginName() = "GodotVoice"
    override fun getPluginSignals() = setOf(SignalInfo("voice_event", String::class.java))
    @UsedByGodot fun capabilities(): String = JSONObject().put("protocol", 1).put("supported", true).put("platform", "android")
        .put("per_participant", true)   // set_participant_volume / _subscribed (P0 Mute and Block, 2026-11-02)
        .put("publish_permissions", true)   // set_publish_allowed (SGODOT-384)
        // SEN-C-542: microphone_allowed / open_app_settings (the dynamic farm's team voice joins listening, the system
        // asks for the microphone only at the first Mic on); listening off unsubscribes, no audio is fetched
        .put("listen_only", true)
        // SEN-C-642: connect_voice_with takes the first Sound with the room (off: nobody's audio is taken at Connected)
        .put("connect_listening", true)
        // SEN-C-740: has_microphone (a device without one: Mic on says so instead of asking for the permission)
        .put("microphone_check", true).toString()
    /** SEN-C-542: whether the microphone may be used now (no system dialog). */
    @UsedByGodot fun microphone_allowed(): Boolean =
        activity?.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
    /** SEN-C-740: whether this device has a microphone at all (the package no longer requires one, C-737#27). */
    @UsedByGodot fun has_microphone(): Boolean = hasMicrophone()
    private fun hasMicrophone(): Boolean =
        activity?.packageManager?.hasSystemFeature(PackageManager.FEATURE_MICROPHONE) ?: true
    /** SEN-C-542 (D-1453 5D `Open Settings`): this app's page in the system settings, to allow the microphone there. */
    @UsedByGodot fun open_app_settings() = runOnUiThread {
        val activity = activity ?: return@runOnUiThread
        try {
            activity.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", activity.packageName, null))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (_: Exception) { }
    }
    @UsedByGodot fun diagnostics(): String = JSONObject().put("decoded_frames", decodedFrames.get()).put("audio_energy", decodedEnergy.get()).toString()
    private fun emit(kind: String, id: String = session, body: JSONObject = JSONObject()) {
        body.put("event", kind).put("session", id)
        emitSignal("voice_event", body.toString())
    }
    @UsedByGodot fun request_permission(id: String) = runOnUiThread {
        val activity = activity ?: return@runOnUiThread emit("permission", id, JSONObject().put("granted", false))
        if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
            emit("permission", id, JSONObject().put("granted", true))
        } else {
            permissionRequest = id
            permissionResult = null
            // Not activity.requestPermissions: GodotActivity's result would start the engine's own microphone input,
            // left open until the app quits (SGODOT-349; PermissionActivity).
            PermissionActivity.request(activity, Manifest.permission.RECORD_AUDIO) { granted ->
                if (permissionRequest != id) return@request
                permissionResult = granted
                flushPermission()
            }
        }
    }
    private fun flushPermission() {
        val result = permissionResult ?: return
        if (!foreground || permissionRequest.isEmpty()) return
        val id = permissionRequest
        permissionRequest = ""; permissionResult = null
        emit("permission", id, JSONObject().put("granted", result))
    }
    @UsedByGodot fun connect_voice(id: String, url: String, token: String) = runOnUiThread { openRoom(id, url, token, true) }
    /** SEN-C-642 (V-2215 / V-2217): the room entered with this listening, so Sound off takes no one's audio even for the
     *  moment between Connected and Godot's set_listening. */
    @UsedByGodot fun connect_voice_with(id: String, url: String, token: String, listen: Boolean) = runOnUiThread { openRoom(id, url, token, listen) }
    private fun openRoom(id: String, url: String, token: String, listen: Boolean) {
        finish("REPLACED", false)
        if (!foreground) {
            emit("disconnected", id, JSONObject().put("reason", "BACKGROUND"))
            return
        }
        session = id; desiredMic = false; listening = listen; muted.clear(); blocked.clear(); denied.clear()
        decodedFrames.set(0); decodedEnergy.set(0)
        LiveKit.loggingLevel = LoggingLevel.OFF
        val current = LiveKit.create(activity!!.applicationContext)
        current.audioSwitchHandler?.loggingEnabled = false
        room = current
        expiresAt = SystemClock.elapsedRealtime() + 20000
        handler.post(watchdog)
        eventJob = scope.launch {
            current.events.collect { event ->
                if (room !== current || session != id) return@collect
                when (event) {
                    // nothing is taken by itself (autoSubscribe off): everyone not blocked, here and after a full
                    // reconnect, which builds every publication anew unsubscribed (SGODOT-384; 亚瑟 on 2.28.2)
                    is RoomEvent.Connected, is RoomEvent.Reconnected -> { applyPermissions(); takeAllowed(); snapshot("connected") }
                    is RoomEvent.Reconnecting -> emit("reconnecting")
                    is RoomEvent.Disconnected -> finish("DISCONNECTED")
                    is RoomEvent.ParticipantConnected -> {
                        applyPermissions()   // a newcomer allowed unless denied (SGODOT-384)
                        // and taken unless blocked, should its first info carry tracks whose TrackPublished is lost (亚瑟);
                        // the newcomer's alone, not everyone's again at each arrival (周瑜 on #661)
                        takeAllowed(event.participant)
                        snapshot("participants")
                    }
                    is RoomEvent.ParticipantDisconnected -> { applyPermissions(); snapshot("participants") }
                    is RoomEvent.ActiveSpeakersChanged, is RoomEvent.TrackMuted, is RoomEvent.TrackUnmuted,
                    is RoomEvent.TrackUnsubscribed, is RoomEvent.TrackSubscriptionPermissionChanged -> snapshot("participants")
                    is RoomEvent.TrackPublished -> {
                        // our own microphone out: say so (383 6372bffe); someone's new track taken unless blocked (P0 Block)
                        if (event.participant is LocalParticipant) snapshot("microphone")
                        else (event.publication as? RemoteTrackPublication)?.setSubscribed(takes(event.participant.identity?.value))
                    }
                    is RoomEvent.TrackSubscribed -> {
                        val who = event.participant.identity?.value
                        if (!takes(who)) {
                            (event.publication as? RemoteTrackPublication)?.setSubscribed(false)
                            return@collect
                        }
                        (event.track as? RemoteAudioTrack)?.let { track ->
                            track.setVolume(volumeFor(who))
                            // Counters only: no recording, retention or transport of PCM.
                            track.addSink { data, bits, _, _, _, _ ->
                                decodedFrames.incrementAndGet()
                                if (bits == 16) {
                                    val copy = data.duplicate().order(ByteOrder.LITTLE_ENDIAN)
                                    var energy = 0L
                                    while (copy.remaining() >= 2) {
                                        val sample = copy.short.toLong(); energy += sample * sample
                                        copy.position((copy.position() + 30).coerceAtMost(copy.limit()))
                                    }
                                    decodedEnergy.addAndGet(energy)
                                }
                            }
                        }
                        snapshot("participants")
                    }
                    else -> Unit
                }
            }
        }
        connectJob = scope.launch {
            try {
                // SGODOT-384: LiveKit took the blocked one's tracks for some 200 ms before Block could drop them (李元芳 on
                // 384 046f7b43); Godot sets the blocks right after connect_voice, Connected takes the rest
                current.connect(url, token, ConnectOptions(autoSubscribe = false))
                if (room === current && session == id) {
                    takeAllowed()   // again here, in case Connected came before the participants did (亚瑟)
                    snapshot("connected")
                }
            } catch (_: CancellationException) { }
              catch (_: Exception) { if (room === current) finish("VOICE_CONNECT_FAILED") }
        }
    }
    @UsedByGodot fun renew_lease(id: String, milliseconds: Int) = runOnUiThread {
        if (id == session && room != null) expiresAt = SystemClock.elapsedRealtime() + milliseconds.coerceIn(0, 20000)
    }
    @UsedByGodot fun set_microphone(id: String, enabled: Boolean) = runOnUiThread {
        if (id != session || room == null) return@runOnUiThread
        desiredMic = enabled
        scope.launch {
            micLock.withLock {
                val current = room ?: return@withLock
                if (session != id) return@withLock
                try {
                    // SEN-C-740: no microphone on this device — say so, and leave it off (LiveKit is never asked for one)
                    if (desiredMic && !hasMicrophone()) {
                        desiredMic = false
                        emit("error", body = JSONObject().put("code", "MICROPHONE_UNAVAILABLE"))
                    }
                    if (desiredMic && activity?.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
                        desiredMic = false
                        emit("error", body = JSONObject().put("code", "MICROPHONE_DENIED"))
                    }
                    current.localParticipant.setMicrophoneEnabled(desiredMic)
                    if (room === current && session == id) snapshot("microphone")
                } catch (_: Exception) {
                    desiredMic = false
                    if (room === current) emit("error", body = JSONObject().put("code", "MICROPHONE_FAILED"))
                }
            }
        }
    }
    /** Listening off: no one's audio is taken (unsubscribed, nothing downloaded — SEN-C-542); on: everyone not blocked again. */
    @UsedByGodot fun set_listening(id: String, enabled: Boolean) = runOnUiThread {
        if (id != session) return@runOnUiThread
        listening = enabled
        takeAllowed()
        applyVolumes()
        snapshot("listening")
    }
    /** P0 Mute (2026-11-02): one person's volume on this phone only, 0 or 1; they still hear us. */
    @UsedByGodot fun set_participant_volume(id: String, identity: String, volume: Double) = runOnUiThread {
        if (id != session || identity.isEmpty()) return@runOnUiThread
        if (volume <= 0.0) muted.add(identity) else muted.remove(identity)
        applyVolumes()
        snapshot("participants")
    }
    /** P0 Block (2026-11-02): stop (or start again) taking one person's tracks; the server lists both ways' blocks. */
    @UsedByGodot fun set_participant_subscribed(id: String, identity: String, subscribed: Boolean) = runOnUiThread {
        if (id != session || identity.isEmpty()) return@runOnUiThread
        if (subscribed) blocked.remove(identity) else blocked.add(identity)
        room?.remoteParticipants?.values?.filter { it.identity?.value == identity }?.forEach { participant ->
            participant.trackPublications.values.forEach { (it as? RemoteTrackPublication)?.setSubscribed(takes(identity)) }
        }
        snapshot("participants")
    }
    /** SGODOT-384 Block: keep (or stop keeping) this phone's tracks from one person — LiveKit refuses their subscription. */
    @UsedByGodot fun set_publish_allowed(id: String, identity: String, allowed: Boolean) = runOnUiThread {
        if (id != session || identity.isEmpty()) return@runOnUiThread
        if (allowed) denied.remove(identity) else denied.add(identity)
        applyPermissions()
    }
    /** Every track of everyone here not blocked (TrackPublished is not to be counted on for those already in the room),
     *  or of one person only. */
    private fun takeAllowed(only: Participant? = null) {
        val people = if (only != null) listOf(only) else room?.remoteParticipants?.values ?: return
        people.forEach { participant ->
            val allow = takes(participant.identity?.value)
            participant.trackPublications.values.forEach { (it as? RemoteTrackPublication)?.setSubscribed(allow) }
        }
    }
    /** Whether this phone takes one person's audio: listening, and not blocked. */
    private fun takes(identity: String?): Boolean = listening && identity !in blocked
    /** Nobody denied: everyone may subscribe. Otherwise only the room's others not denied, each by identity. */
    private fun applyPermissions() {
        val current = room ?: return
        if (denied.isEmpty()) {
            current.localParticipant.setTrackSubscriptionPermissions(true, emptyList())
            return
        }
        val allowed = current.remoteParticipants.values.mapNotNull { it.identity?.value }.filter { it !in denied }
            .map { ParticipantTrackPermission(it, null, true, emptyList()) }
        current.localParticipant.setTrackSubscriptionPermissions(false, allowed)
    }
    private fun volumeFor(identity: String?): Double = if (!listening || (identity != null && identity in muted)) 0.0 else 1.0
    private fun applyVolumes() {
        room?.remoteParticipants?.values?.forEach { participant ->
            val v = volumeFor(participant.identity?.value)
            participant.trackPublications.values.forEach { (it.track as? RemoteAudioTrack)?.setVolume(v) }
        }
    }
    @UsedByGodot fun set_speaker(id: String, enabled: Boolean) = runOnUiThread {
        if (id != session) return@runOnUiThread
        val audio = room?.audioSwitchHandler ?: return@runOnUiThread
        val target = audio.availableAudioDevices.firstOrNull {
            if (enabled) it is AudioDevice.Speakerphone else it is AudioDevice.Earpiece
        }
        audio.selectDevice(target)
    }
    @UsedByGodot fun disconnect_voice(id: String) = runOnUiThread {
        if (id == permissionRequest) { permissionRequest = ""; permissionResult = null }
        if (id == session) finish("LEFT")
    }
    private fun snapshot(kind: String) {
        val current = room ?: return
        val users = JSONArray()
        fun add(p: Participant, local: Boolean) {
            val id = p.identity?.value ?: return
            // SGODOT-384: someone is speaking, or has a microphone on, only as far as this phone takes their audio — LiveKit
            // still says a blocker speaks to the one they blocked, whose card would light with no sound (and tell them).
            val heard = local || audible(p)
            users.put(JSONObject().put("id", id).put("name", p.name ?: id.take(8))
                .put("speaking", p.isSpeaking && heard).put("microphone", micOn(p) && heard).put("local", local)
                .put("audible", heard).put("muted", id in muted).put("blocked", id in blocked))
        }
        add(current.localParticipant, true)
        current.remoteParticipants.values.forEach { add(it, false) }
        emit(kind, body = JSONObject().put("participants", users).put("microphone", micOn(current.localParticipant))
            .put("listening", listening))
    }
    /** Whether someone's microphone is out and not muted, read off the publication itself: isMicrophoneEnabled is a flow
     *  derived from it a beat later, so right after setMicrophoneEnabled a first mic on still read false — the key stayed
     *  off while the room heard us (383 6372bffe). */
    private fun micOn(p: Participant): Boolean = p.getTrackPublication(Track.Source.MICROPHONE)?.let { !it.muted } ?: false
    /** A remote participant whose audio this phone has subscribed to (allowed by them and taken by us). */
    private fun audible(p: Participant): Boolean = (p as? RemoteParticipant)?.trackPublications?.values?.any {
        val pub = it as? RemoteTrackPublication
        pub != null && pub.subscribed && pub.track is RemoteAudioTrack
    } ?: false
    private fun finish(reason: String, send: Boolean = true) {
        val previous = room; val id = session
        room = null; session = ""; desiredMic = false
        handler.removeCallbacks(watchdog)
        connectJob?.cancel(); connectJob = null
        eventJob?.cancel(); eventJob = null
        previous?.disconnect(); previous?.release()
        if (send && id.isNotEmpty()) emit("disconnected", id, JSONObject().put("reason", reason))
    }
    override fun onMainPause() {
        foreground = false
        if (permissionRequest.isEmpty()) finish("BACKGROUND")
    }
    override fun onMainResume() { foreground = true; flushPermission() }
    override fun onMainStop() {
        permissionRequest = ""; permissionResult = null
        finish("BACKGROUND")
    }
    override fun onMainDestroy() { finish("DESTROYED", false); scope.cancel(); super.onMainDestroy() }
}
