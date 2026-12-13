import AppKit
import AudioToolbox
import AVFAudio
import CoreAudio

/// Optional, off by default: hides macOS's "Cannot Control Mic with AirPods"
/// banner on each press.
///
/// macOS shows that banner when the only apps recording from the AirPods don't
/// handle their mute gesture (Chrome doesn't). While an app that registered a mute
/// handler records too, macOS drops the banner (it still plays its chime). So
/// during a Meet call, if another app is already recording from a Bluetooth mic,
/// Hushbud records from that same mic and throws the audio away. It never opens a
/// mic nobody else is using, so it can't switch the AirPods to their lower-quality
/// call mode. Needs microphone permission. Main thread only.
final class BannerGuard {
    static let settingKey = "HideMuteBanner"

    static var isOn: Bool {
        get { UserDefaults.standard.bool(forKey: settingKey) }
        set { UserDefaults.standard.set(newValue, forKey: settingKey) }
    }

    static var hasPermission: Bool { AVAudioApplication.shared.recordPermission == .granted }

    private var inCall = false
    private var engine: AVAudioEngine?
    private var device: AudioDeviceID = 0
    private var timer: Timer?
    private var handlerRegistered = false
    /// After a failed start, don't retry the same mic for a while (no log spam).
    private var failed: (device: AudioDeviceID, at: Date)?
    static let retryDelay: TimeInterval = 30
    /// Checks in a row that found no other app on the mic. Closing waits for two
    /// (about 4 s), so an app letting go for a moment doesn't open a gap.
    private var misses = 0
    static let closeAfterMisses = 2
    /// macOS stops an engine when the audio setup changes; restart right away
    /// instead of at the next check, but at most once a second.
    private var configObserver: NSObjectProtocol?
    private var lastQuickRestart = Date.distantPast

    func update(inCall: Bool) {
        guard inCall != self.inCall else { return }
        self.inCall = inCall
        refresh()
    }

    /// Re-checks everything; call after the setting changes.
    func refresh() {
        let active = Self.isOn && inCall
        if active, timer == nil {
            // The mic Meet uses can change during a call: check every 2 s.
            let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.reconcile() }
            RunLoop.main.add(timer, forMode: .common)  // Keeps running while a menu is open.
            self.timer = timer
        } else if !active {
            timer?.invalidate()
            timer = nil
        }
        reconcile()
    }

    private func reconcile() {
        let allowed = Self.isOn && inCall && Self.hasPermission
        let target = allowed ? AudioDevices.bluetoothInputInUseByOthers() : nil
        if let engine, engine.isRunning {
            if target == device {
                misses = 0
                return
            }
            if allowed, target == nil {
                misses += 1
                if misses < Self.closeAfterMisses { return }
            }
        }
        misses = 0
        stop(reason: !allowed ? (inCall ? "turned off" : "call ended")
                     : target == nil ? "no other app on the AirPods mic" : "audio setup changed")
        guard let target else { return }
        if let failed, failed.device == target, Date().timeIntervalSince(failed.at) < Self.retryDelay { return }
        if start(on: target) {
            failed = nil
        } else {
            failed = (target, Date())
        }
    }

    private func start(on device: AudioDeviceID) -> Bool {
        registerMuteHandler()
        let engine = AVAudioEngine()
        let input = engine.inputNode
        guard let unit = input.audioUnit else {
            log("Banner guard: no audio unit for the mic.")
            return false
        }
        var id = device
        let status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                          &id, UInt32(MemoryLayout<AudioDeviceID>.size))
        guard status == noErr else {
            log("Banner guard: could not pick the AirPods mic (\(status)).")
            return false
        }
        input.installTap(onBus: 0, bufferSize: 4096, format: nil) { _, _ in }  // Audio is discarded.
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            log("Banner guard: could not open the AirPods mic: \(error)")
            return false
        }
        self.engine = engine
        self.device = device
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            guard let self, Date().timeIntervalSince(self.lastQuickRestart) > 1 else { return }
            self.lastQuickRestart = Date()
            self.reconcile()
        }
        log("Banner guard: listening to the AirPods mic (audio discarded), so macOS skips its banner.")
        return true
    }

    private func stop(reason: String) {
        guard let engine else { return }
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
        configObserver = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        self.engine = nil
        device = 0
        log("Banner guard: AirPods mic closed (\(reason)).")
    }

    /// The handler is what makes macOS treat Hushbud as handling the gesture. macOS
    /// doesn't actually deliver presses to it (they come from the system log), so
    /// it only accepts.
    private func registerMuteHandler() {
        guard !handlerRegistered else { return }
        do {
            try AVAudioApplication.shared.setInputMuteStateChangeHandler { _ in true }
            handlerRegistered = true
        } catch {
            log("Banner guard: could not register the mute handler: \(error)")
        }
    }

    /// Asks for microphone permission if macOS hasn't asked yet. Calls back on the
    /// main thread with whether Hushbud may use the microphone.
    static func requestPermission(_ done: @escaping (Bool) -> Void) {
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            done(true)
        case .undetermined:
            AVAudioApplication.requestRecordPermission { granted in
                DispatchQueue.main.async { done(granted) }
            }
        default:
            done(false)
        }
    }

    static let microphoneSettingsURL =
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!
}

/// Core Audio lookups for the banner guard.
enum AudioDevices {
    /// A Bluetooth input device (the AirPods mic) that another process is
    /// recording from right now, if any.
    static func bluetoothInputInUseByOthers() -> AudioDeviceID? {
        let devices = bluetoothInputDevices()
        guard !devices.isEmpty else { return nil }
        let me = getpid()
        for process in objectIDs(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList) {
            let pid: pid_t = value(process, kAudioProcessPropertyPID, default: 0)
            let recording: UInt32 = value(process, kAudioProcessPropertyIsRunningInput, default: 0)
            guard pid != me, recording != 0 else { continue }
            let used = objectIDs(process, kAudioProcessPropertyDevices, scope: kAudioObjectPropertyScopeInput)
            if let device = devices.first(where: { used.contains($0) }) { return device }
        }
        return nil
    }

    static func bluetoothInputDevices() -> [AudioDeviceID] {
        objectIDs(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices).filter { device in
            let transport: UInt32 = value(device, kAudioDevicePropertyTransportType, default: 0)
            guard transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE else {
                return false
            }
            return !objectIDs(device, kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput).isEmpty
        }
    }

    private static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func value<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                 scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, default fallback: T) -> T {
        var propertyAddress = address(selector, scope)
        var result = fallback
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutablePointer(to: &result) {
            AudioObjectGetPropertyData(object, &propertyAddress, 0, nil, &size, $0)
        }
        return status == noErr ? result : fallback
    }

    private static func objectIDs(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                  scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [AudioObjectID] {
        var propertyAddress = address(selector, scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &propertyAddress, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &propertyAddress, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }
}
