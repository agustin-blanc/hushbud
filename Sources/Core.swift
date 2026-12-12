import AppKit
import AVFAudio

/// Decides whether a press should toggle Meet. Pure, so it can be self-tested.
enum PressFilter {
    /// Ignore a press this soon after the previous accepted one (bounce).
    static let minimumInterval: TimeInterval = 0.4
    /// How long a toggle may stay unanswered before a new press is accepted.
    static let toggleTimeout: TimeInterval = 1.5

    static func shouldAccept(now: Date, lastAccepted: Date?, pendingSince: Date?) -> Bool {
        if let lastAccepted, now.timeIntervalSince(lastAccepted) < minimumInterval { return false }
        if let pendingSince, now.timeIntervalSince(pendingSince) < toggleTimeout { return false }
        return true
    }
}

/// Owns all state, on one serial queue. The extension is the source of truth for
/// the call: it reports whether a Meet call is on and whether the mic is muted.
final class Core {
    /// What the menu bar shows.
    struct Status: Equatable {
        var extensionConnected = false
        var inCall = false
        var muted = false
    }

    let queue = DispatchQueue(label: "io.github.agustin-blanc.hushbud.core")
    /// Called on the main thread whenever the status changes.
    private let onStatusChange: (Status) -> Void
    private var publishedStatus = Status()
    private lazy var bridge = Bridge(queue: queue)
    private lazy var watcher = PressWatcher(queue: queue)

    private var inCall = false
    private var muted = false
    private var lastStateAt = Date.distantPast
    private var lastAcceptedPress: Date?
    private var pending: (id: String, sentAt: Date)?
    private var heartbeat: DispatchSourceTimer?

    /// No state from the extension for this long means no call.
    static let stateTimeout: TimeInterval = 10
    /// Gap between a press and its confirmation sound, so it doesn't overlap the
    /// chime macOS plays when it rejects the gesture.
    static let soundDelay: TimeInterval = 0.4

    init(onStatusChange: @escaping (Status) -> Void = { _ in }) {
        self.onStatusChange = onStatusChange
    }

    func start() {
        queue.async { [self] in
            bridge.onMessage = { [weak self] in self?.handle($0) }
            bridge.onAllDisconnected = { [weak self] in
                self?.setCall(false, reason: "extension disconnected")
                self?.publishStatus()
            }
            watcher.onPress = { [weak self] in self?.handlePress(source: "AirPods") }
            do {
                try bridge.start()
            } catch {
                log("Could not open the extension socket: \(error)")
            }
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + 2, repeating: 2)
            timer.setEventHandler { [weak self] in self?.checkHeartbeat() }
            timer.resume()
            heartbeat = timer
        }
    }

    func stop() {
        queue.sync { watcher.stop() }
    }

    /// Debug aid: `pkill -USR1 -x Hushbud` simulates a press.
    func simulatePress() {
        queue.async { [self] in handlePress(source: "simulated") }
    }

    // MARK: Extension messages

    private func handle(_ message: [String: Any]) {
        switch message["type"] as? String {
        case "hello":
            log("Extension \(message["ext"] as? String ?? "?") said hello.")
            bridge.send(["type": "hello_ack", "v": 1, "app": AppInfo.version])
        case "state":
            lastStateAt = Date()
            let newMuted = message["muted"] as? Bool ?? false
            if newMuted != muted, inCall { log("Meet mic is now \(newMuted ? "muted" : "on").") }
            muted = newMuted
            setCall(message["inCall"] as? Bool ?? false, reason: "extension")
        case "toggled":
            handleToggled(message)
        default:
            log("Unknown message from the extension: \(message)")
        }
        publishStatus()
    }

    /// Tells the menu bar about a change. Core queue only.
    private func publishStatus() {
        let status = Status(extensionConnected: bridge.hasClients, inCall: inCall, muted: inCall && muted)
        guard status != publishedStatus else { return }
        publishedStatus = status
        DispatchQueue.main.async { [onStatusChange] in onStatusChange(status) }
    }

    private func setCall(_ active: Bool, reason: String) {
        guard active != inCall else { return }
        inCall = active
        log(active ? "Meet call detected." : "No Meet call (\(reason)).")
        if active {
            watcher.start()
        } else {
            watcher.stop()
            pending = nil
        }
        publishStatus()
    }

    private func checkHeartbeat() {
        if inCall, Date().timeIntervalSince(lastStateAt) > Self.stateTimeout {
            setCall(false, reason: "no news from the extension for \(Int(Self.stateTimeout)) s")
        }
        if inCall, !watcher.isRunning, watcher.canRestart {
            log("The press listener stopped during the call; restarting it.")
            watcher.start()
        }
        if let pending, Date().timeIntervalSince(pending.sentAt) > PressFilter.toggleTimeout {
            log("The extension did not confirm toggle \(pending.id); not retrying.")
            self.pending = nil
        }
    }

    // MARK: Presses

    private func handlePress(source: String) {
        let now = Date()
        guard inCall else {
            log("\(source) press ignored: no Meet call.")
            return
        }
        guard PressFilter.shouldAccept(now: now, lastAccepted: lastAcceptedPress, pendingSince: pending?.sentAt) else {
            log("\(source) press ignored: too soon after the previous one.")
            return
        }
        lastAcceptedPress = now
        let id = String(UUID().uuidString.prefix(8))
        pending = (id, now)
        log("\(source) press: asking Meet to toggle the mic (\(id)).")
        bridge.send(["type": "toggle", "id": id])
    }

    private func handleToggled(_ message: [String: Any]) {
        let id = message["id"] as? String
        let pressAt = pending?.sentAt ?? Date()
        if let pending, pending.id == id { self.pending = nil }
        guard message["ok"] as? Bool == true else {
            log("Meet could not toggle the mic: \(message["err"] as? String ?? "unknown error").")
            return
        }
        let nowMuted = message["muted"] as? Bool ?? !muted
        muted = nowMuted
        publishStatus()
        log("Meet mic \(nowMuted ? "muted" : "unmuted").")
        let delay = max(0, Self.soundDelay - Date().timeIntervalSince(pressAt))
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            Sounds.play(muted: nowMuted)
        }
    }
}

/// Confirmation sounds, built from macOS's own Tink sound (played from the Mac,
/// not bundled): Tink when unmuted, the same Tink played at half speed (one octave
/// lower, crisp attack kept) when muted.
/// On by default; turn off with
///   defaults write io.github.agustin-blanc.hushbud ConfirmationSounds -bool false
/// (read on every toggle, so no restart is needed). Main thread only.
enum Sounds {
    static let unmutedSound: NSSound.Name = "Tink"
    static let fallbackMutedSound: NSSound.Name = "Bottle"
    static let tinkURL = URL(fileURLWithPath: "/System/Library/Sounds/Tink.aiff")
    /// Playback rate for the muted sound: 0.5 = one octave lower, like a slowed-down
    /// record. (A pitch shifter keeps the length but smears the attack.)
    static let mutedRate: Float = 0.5
    static let settingKey = "ConfirmationSounds"

    static var enabled: Bool {
        UserDefaults.standard.object(forKey: settingKey) as? Bool ?? true
    }

    private static let engine = AVAudioEngine()
    private static let player = AVAudioPlayerNode()
    private static let varispeed = AVAudioUnitVarispeed()
    private static let tink: AVAudioFile? = try? AVAudioFile(forReading: tinkURL)
    private static var engineReady = false
    private static var plays = 0

    static func play(muted: Bool) {
        guard enabled else { return }
        if muted {
            if !playLowTink() { NSSound(named: fallbackMutedSound)?.play() }
        } else {
            NSSound(named: unmutedSound)?.play()
        }
    }

    /// Plays Tink at half speed (an octave lower). The engine only runs
    /// while the sound plays, so no audio device is held between toggles.
    private static func playLowTink() -> Bool {
        guard let tink else { return false }
        if !engineReady {
            engine.attach(player)
            engine.attach(varispeed)
            varispeed.rate = mutedRate
            engine.connect(player, to: varispeed, format: tink.processingFormat)
            engine.connect(varispeed, to: engine.mainMixerNode, format: tink.processingFormat)
            engineReady = true
        }
        do {
            if !engine.isRunning { try engine.start() }
        } catch {
            log("Could not play the muted sound: \(error)")
            return false
        }
        plays += 1
        let thisPlay = plays
        player.stop()
        player.scheduleFile(tink, at: nil) {
            // Called when the last samples are queued: give them time to be heard.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                guard thisPlay == plays else { return }  // A newer sound is playing.
                player.stop()
                engine.stop()
            }
        }
        player.play()
        return true
    }
}
