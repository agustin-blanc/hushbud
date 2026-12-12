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

/// What one connected extension (one Chrome profile) last reported.
struct ExtensionReport: Equatable {
    var inCall: Bool
    var muted: Bool
    var at: Date
    /// When this profile's call started, while it is in a call.
    var callSince: Date?
}

/// Picks the call Hushbud controls when several Chrome profiles have the
/// extension. Pure, so it can be self-tested.
enum CallPicker {
    /// Among profiles in a call that reported recently, the one whose call
    /// started last (the call you most likely just joined).
    static func active(_ reports: [Int: ExtensionReport], now: Date, timeout: TimeInterval) -> Int? {
        reports
            .filter { $0.value.inCall && now.timeIntervalSince($0.value.at) <= timeout }
            .max { a, b in
                let (sinceA, sinceB) = (a.value.callSince ?? .distantPast, b.value.callSince ?? .distantPast)
                return sinceA != sinceB ? sinceA < sinceB : a.key < b.key
            }?
            .key
    }
}

/// Owns all state, on one serial queue. The extension is the source of truth for
/// the call: it reports whether a Meet call is on and whether the mic is muted.
/// Each Chrome profile with the extension is a separate connection; presses go
/// only to the profile picked by CallPicker.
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

    /// Latest report per connection (Chrome profile).
    private var reports: [Int: ExtensionReport] = [:]
    /// The connection whose Meet call presses toggle; nil when no call.
    private var activeClient: Int?
    private var inCall: Bool { activeClient != nil }
    private var muted: Bool { activeClient.flatMap { reports[$0]?.muted } ?? false }
    private var lastAcceptedPress: Date?
    private var pending: (id: String, sentAt: Date, client: Int)?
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
            bridge.onMessage = { [weak self] in self?.handle($1, from: $0) }
            bridge.onDisconnected = { [weak self] client in
                self?.reports[client] = nil
                self?.updateCall(reason: "extension disconnected")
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

    private func handle(_ message: [String: Any], from client: Int) {
        switch message["type"] as? String {
        case "hello":
            log("Extension \(message["ext"] as? String ?? "?") said hello (#\(client)).")
            bridge.send(["type": "hello_ack", "v": 1, "app": AppInfo.version], to: client)
        case "state":
            let now = Date()
            let previous = reports[client]
            let callNow = message["inCall"] as? Bool ?? false
            let mutedNow = message["muted"] as? Bool ?? false
            if client == activeClient, callNow, mutedNow != previous?.muted {
                log("Meet mic is now \(mutedNow ? "muted" : "on").")
            }
            // Same call as before only if this profile was in a call and kept reporting.
            let sameCall = previous.map { $0.inCall && now.timeIntervalSince($0.at) <= Self.stateTimeout } ?? false
            reports[client] = ExtensionReport(
                inCall: callNow, muted: mutedNow, at: now,
                callSince: callNow ? (sameCall ? previous?.callSince ?? now : now) : nil)
            updateCall(reason: "extension")
        case "toggled":
            handleToggled(message, from: client)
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

    /// Re-picks the controlled call from the reports and starts or stops the
    /// press listener to match.
    private func updateCall(reason: String) {
        let wasInCall = inCall
        let previous = activeClient
        activeClient = CallPicker.active(reports, now: Date(), timeout: Self.stateTimeout)
        if inCall != wasInCall {
            log(inCall ? "Meet call detected." : "No Meet call (\(reason)).")
            if inCall {
                watcher.start()
            } else {
                watcher.stop()
            }
        } else if inCall, activeClient != previous {
            log("Now controlling the Meet call in another Chrome profile (#\(activeClient ?? 0)).")
        }
        if activeClient != previous { pending = nil }
        publishStatus()
    }

    private func checkHeartbeat() {
        if inCall {
            updateCall(reason: "no news from the extension for \(Int(Self.stateTimeout)) s")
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
        guard let client = activeClient else {
            log("\(source) press ignored: no Meet call.")
            return
        }
        guard PressFilter.shouldAccept(now: now, lastAccepted: lastAcceptedPress, pendingSince: pending?.sentAt) else {
            log("\(source) press ignored: too soon after the previous one.")
            return
        }
        lastAcceptedPress = now
        let id = String(UUID().uuidString.prefix(8))
        pending = (id, now, client)
        log("\(source) press: asking Meet to toggle the mic (\(id)).")
        bridge.send(["type": "toggle", "id": id], to: client)
    }

    private func handleToggled(_ message: [String: Any], from client: Int) {
        guard let pending, pending.id == message["id"] as? String, pending.client == client else {
            log("Ignoring a late or unexpected toggle reply (#\(client)).")
            return
        }
        let pressAt = pending.sentAt
        self.pending = nil
        guard message["ok"] as? Bool == true else {
            log("Meet could not toggle the mic: \(message["err"] as? String ?? "unknown error").")
            return
        }
        let nowMuted = message["muted"] as? Bool ?? !muted
        reports[client]?.muted = nowMuted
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
