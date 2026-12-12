// Hushbud — mute/unmute Google Meet in the browser by pressing your AirPods stem
// (or the Digital Crown on AirPods Max). Requires macOS 14+.
//
// How it works:
//  1. While another app is using the microphone (e.g. a Meet call), Hushbud opens
//     the mic too (an AVAudioEngine tap that discards every sample) so macOS
//     delivers the AirPods mute gesture to it (AVAudioApplication, macOS 14+).
//  2. On each press, AppleScript finds the Meet tab in a supported browser,
//     brings it to the front and sends Cmd+D (Meet's mic shortcut), so Meet's
//     own mute button stays in sync.
//  3. Focus goes back to the app you were using.
//
// Outside calls the mic stays closed: no permanent orange mic indicator and no
// Bluetooth "headset mode" audio downgrade. Pass --always-on to keep it open.

import AppKit
import ApplicationServices
import AVFAudio
import AVFoundation
import CoreAudio

setvbuf(stdout, nil, _IOLBF, 0)

let appBundleID = "io.github.agustin-blanc.hushbud"
let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
let alwaysOn = CommandLine.arguments.contains("--always-on")
let myPID = ProcessInfo.processInfo.processIdentifier

/// AppleScript dialects: Chromium-based browsers share Chrome's dictionary; Safari has its own.
enum BrowserFamily { case chromium, safari }

/// Supported browsers, in priority order.
let supportedBrowsers: [(bundleID: String, family: BrowserFamily)] = [
    ("com.google.Chrome", .chromium),
    ("com.google.Chrome.beta", .chromium),
    ("com.google.Chrome.dev", .chromium),
    ("com.google.Chrome.canary", .chromium),
    ("com.microsoft.edgemac", .chromium),
    ("com.brave.Browser", .chromium),
    ("org.chromium.Chromium", .chromium),
    ("com.apple.Safari", .safari),
    ("com.apple.SafariTechnologyPreview", .safari),
]

func family(of browser: String) -> BrowserFamily {
    supportedBrowsers.first { $0.bundleID == browser }?.family ?? .chromium
}

// MARK: - Logging (stdout + ~/Library/Logs/Hushbud.log, rotated at 1 MB)

let logURL = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Logs/Hushbud.log")
let rotatedLogURL = logURL.appendingPathExtension("1")
let maxLogBytes: UInt64 = 1_000_000
let timestampFormatter = ISO8601DateFormatter()
var linesSinceRotationCheck = 0

/// Keeps one previous log (Hushbud.log.1) so the log never grows without limit.
func rotateLogIfNeeded() {
    let fm = FileManager.default
    guard let size = (try? fm.attributesOfItem(atPath: logURL.path))?[.size] as? UInt64,
          size > maxLogBytes else { return }
    try? fm.removeItem(at: rotatedLogURL)
    try? fm.moveItem(at: logURL, to: rotatedLogURL)
}

/// Always call from the main thread.
func log(_ message: String) {
    let line = "\(timestampFormatter.string(from: Date())) \(message)\n"
    print(line, terminator: "")
    linesSinceRotationCheck += 1
    if linesSinceRotationCheck >= 200 {
        linesSinceRotationCheck = 0
        rotateLogIfNeeded()
    }
    guard let data = line.data(using: .utf8) else { return }
    if let handle = try? FileHandle(forWritingTo: logURL) {
        handle.seekToEndOfFile()
        handle.write(data)
        try? handle.close()
    } else {
        try? data.write(to: logURL)
    }
}

// MARK: - Single instance

if let other = NSRunningApplication.runningApplications(withBundleIdentifier: appBundleID)
    .first(where: { $0.processIdentifier != myPID }) {
    log("Hushbud is already running (pid \(other.processIdentifier)). Exiting.")
    exit(0)
}

// MARK: - AppleScript

enum MeetAction { case toggle, check }

/// Clicks Meet's microphone button from inside the page. It needs no window
/// switching and no keyboard focus. Meet marks its mic and camera buttons with
/// data-is-muted; the mic one shows the "+ d" shortcut in its label in every
/// language, and comes first otherwise. Single quotes only: it is embedded in an
/// AppleScript string.
let meetClickMicJS = "(function(){var b=Array.prototype.slice.call(document.querySelectorAll('[data-is-muted]'));if(!b.length)return 'no-button';var m=b.filter(function(e){var l=((e.getAttribute('aria-label')||'')+(e.getAttribute('data-tooltip')||'')).toLowerCase().split(' ').join('');return l.indexOf('+d)')>=0;})[0]||b[0];m.click();return 'ok';})()"

/// Builds the script at runtime for a browser that is running (and therefore
/// installed), so compiling never asks for a missing application.
func meetScriptSource(browser: String, action: MeetAction) -> String {
    let selectTab: String
    let tryJavaScript: String
    switch family(of: browser) {
    case .chromium:
        selectTab = "set active tab index of w to i"
        // Needs Chrome > View > Developer > Allow JavaScript from Apple Events.
        tryJavaScript = """
                    try
                        set jsResult to (execute t javascript "\(meetClickMicJS)")
                    on error errMsg number errNum
                        set jsResult to "error " & errNum & ": " & errMsg
                    end try
                    if jsResult is "ok" then return "ok-js"
        """
    case .safari:
        selectTab = "set current tab of w to tab i of w"
        tryJavaScript = ""
    }
    let onMatch: String
    switch action {
    case .toggle:
        // 1) Click the mic button with JavaScript when the browser allows it.
        // 2) Otherwise bring the tab to the front and send Cmd+D, waiting until the
        //    browser is really frontmost (up to ~1.5 s). Never send Cmd+D to another app.
        onMatch = """
                    set jsResult to ""
        \(tryJavaScript)
                    \(selectTab)
                    set index of w to 1
                    activate
                    tell application "System Events"
                        set browserProcess to first process whose bundle identifier is "\(browser)"
                        set frontmost of browserProcess to true
                        repeat 30 times
                            if frontmost of browserProcess then exit repeat
                            delay 0.05
                        end repeat
                        if not (frontmost of browserProcess) then return "not-frontmost|" & jsResult
                        delay 0.15
                        keystroke "d" using command down
                    end tell
                    delay 0.15
                    return "ok-keys|" & jsResult
        """
    case .check:
        onMatch = "            return \"ok\""
    }
    // Windows without tabs (e.g. settings) and empty tabs (no URL) are skipped.
    return """
    tell application id "\(browser)"
        repeat with w in windows
            set theTabs to {}
            try
                set theTabs to tabs of w
            end try
            set i to 0
            repeat with t in theTabs
                set i to i + 1
                set u to ""
                try
                    set u to URL of t
                end try
                if u is missing value then set u to ""
                if (u contains "meet.google.com/") and (u does not contain "meet.google.com/landing") then
    \(onMatch)
                end if
            end repeat
        end repeat
    end tell
    return "no-meet-tab"
    """
}

var scriptCache: [String: NSAppleScript] = [:]

func meetScript(browser: String, action: MeetAction) -> NSAppleScript? {
    let key = "\(browser)|\(action)"
    if let cached = scriptCache[key] { return cached }
    guard let script = NSAppleScript(source: meetScriptSource(browser: browser, action: action)) else { return nil }
    scriptCache[key] = script
    return script
}

/// Runs a script and returns its string result, or nil on error (logged).
@discardableResult
func runAppleScript(_ script: NSAppleScript, quiet: Bool = false) -> String? {
    var error: NSDictionary?
    let result = script.executeAndReturnError(&error)
    if let error {
        guard !quiet else { return nil }
        let number = error[NSAppleScript.errorNumber] as? Int ?? 0
        let message = error[NSAppleScript.errorMessage] as? String ?? "\(error)"
        var hint = ""
        if number == -1743 {
            hint = " → Missing Automation permission (System Settings > Privacy & Security > Automation > Hushbud)."
        } else if number == 1002 || message.contains("1002") {
            hint = " → Missing Accessibility permission (System Settings > Privacy & Security > Accessibility > Hushbud)."
        }
        log("AppleScript error \(number): \(message)\(hint)")
        return nil
    }
    return result.stringValue
}

/// Running supported browsers, with the frontmost one first.
func runningBrowsers() -> [String] {
    let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    var browsers = supportedBrowsers.map { $0.bundleID }.filter(running.contains)
    if let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
       let index = browsers.firstIndex(of: front) {
        browsers.remove(at: index)
        browsers.insert(front, at: 0)
    }
    return browsers
}

/// Brings the previous app back to the front. Done through System Events because
/// on macOS 14 a background app cannot reliably activate another app directly.
func restoreFocus(to app: NSRunningApplication?) {
    guard let app, let bundleID = app.bundleIdentifier, !bundleID.contains("\"") else { return }
    let source = "tell application \"System Events\" to set frontmost of (first process whose bundle identifier is \"\(bundleID)\") to true"
    if let script = NSAppleScript(source: source) { runAppleScript(script) }
}

var isToggling = false
var lastPressDate: Date?

func toggleMeet() {
    guard !isToggling else { log("Press ignored (still handling the previous one)."); return }
    isToggling = true
    defer { isToggling = false }

    let previous = NSWorkspace.shared.frontmostApplication
    let browsers = runningBrowsers()
    guard !browsers.isEmpty else { log("No supported browser is running."); return }

    for browser in browsers {
        guard let script = meetScript(browser: browser, action: .toggle) else { continue }
        guard let result = runAppleScript(script) else { return }  // Error already logged.
        let parts = result.split(separator: "|", maxSplits: 1).map(String.init)
        let status = parts.first ?? ""
        let javaScriptNote = parts.count > 1 ? parts[1] : ""
        switch status {
        case "ok-js":
            log("Toggled the Meet mic in \(browser).")
            return
        case "ok-keys", "not-frontmost":
            if family(of: browser) == .chromium {
                log("JavaScript route unavailable (\(javaScriptNote.isEmpty ? "unknown" : javaScriptNote)). For a reliable toggle, enable View > Developer > Allow JavaScript from Apple Events in the browser.")
            }
            if status == "ok-keys" {
                log("Sent Cmd+D to Google Meet in \(browser).")
            } else {
                log("\(browser) did not come to the front in time; Cmd+D skipped so it cannot reach another app.")
            }
            if previous?.bundleIdentifier != browser { restoreFocus(to: previous) }
            return
        case "no-meet-tab":
            continue
        default:
            log("Unexpected script result: \(result)")
            return
        }
    }
    log("No Google Meet tab found in: \(browsers.joined(separator: ", ")).")
}

func meetTabIsOpen() -> Bool {
    runningBrowsers().contains { browser in
        guard let script = meetScript(browser: browser, action: .check) else { return false }
        return runAppleScript(script, quiet: true) == "ok"
    }
}

// MARK: - Permissions

func checkAccessibility() {
    let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
    if AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary) {
        log("Accessibility: granted.")
    } else {
        log("Accessibility: MISSING. Enable Hushbud in System Settings > Privacy & Security > Accessibility (needed to send Cmd+D).")
    }
}

func withMicrophoneAccess(_ then: @escaping () -> Void) {
    switch AVCaptureDevice.authorizationStatus(for: .audio) {
    case .authorized:
        log("Microphone: granted.")
        then()
    case .notDetermined:
        AVCaptureDevice.requestAccess(for: .audio) { granted in
            DispatchQueue.main.async {
                if granted { log("Microphone: granted."); then() }
                else { log("Microphone: denied. Exiting."); exit(1) }
            }
        }
    default:
        log("Microphone: denied. Enable Hushbud in System Settings > Privacy & Security > Microphone. Exiting.")
        exit(1)
    }
}

// MARK: - Microphone

let engine = AVAudioEngine()
var micIsOpen = false

func openMic() {
    guard !micIsOpen else { return }
    let input = engine.inputNode
    let format = input.inputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0 else {
        log("No input device available.")
        return
    }
    // The tap discards every buffer: the mic only needs to be open.
    input.installTap(onBus: 0, bufferSize: 1024, format: nil) { _, _ in }
    do {
        try engine.start()
        micIsOpen = true
        log("Mic opened (\(Int(format.sampleRate)) Hz, \(format.channelCount) ch).")
    } catch {
        input.removeTap(onBus: 0)
        log("Could not open the mic: \(error)")
    }
}

func closeMic() {
    guard micIsOpen else { return }
    engine.stop()
    engine.inputNode.removeTap(onBus: 0)
    micIsOpen = false
    log("Mic closed.")
}

// Connecting or disconnecting AirPods changes the input device: reopen the mic.
NotificationCenter.default.addObserver(
    forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
) { _ in
    guard micIsOpen else { return }
    log("Audio configuration changed. Reopening the mic.")
    closeMic()
    openMic()
}

// MARK: - Call detection (Core Audio process objects, macOS 14.2+)

func readAudioProperty<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, fallback: T) -> T {
    var address = AudioObjectPropertyAddress(
        mSelector: selector,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)
    var value = fallback
    var size = UInt32(MemoryLayout<T>.size)
    let status = AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value)
    return status == noErr ? value : fallback
}

/// Whether another process is capturing audio input right now.
/// Returns nil when the system cannot tell (macOS earlier than 14.2).
func otherProcessIsCapturingInput() -> Bool? {
    guard #available(macOS 14.2, *) else { return nil }
    let system = AudioObjectID(kAudioObjectSystemObject)
    var address = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyProcessObjectList,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return nil }
    var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &processes) == noErr else { return nil }

    return processes.contains { process in
        let pid: pid_t = readAudioProperty(process, kAudioProcessPropertyPID, fallback: -1)
        guard pid != myPID else { return false }
        let capturing: UInt32 = readAudioProperty(process, kAudioProcessPropertyIsRunningInput, fallback: 0)
        return capturing != 0
    }
}

let pollInterval: TimeInterval = 2
let closeAfterIdleSeconds: TimeInterval = 6
let meetTabCheckInterval: TimeInterval = 10
var idleSince: Date?
var lastMeetTabCheck = Date.distantPast
var lastMeetTabResult = false

/// Keeps the mic open while a call is going on. After a stem press the mic also
/// stays open while a Meet tab exists, in case the browser releases the mic
/// while muted (otherwise the next press could not unmute).
func updateMicState() {
    guard let callDetected = otherProcessIsCapturingInput() else { return }
    var wanted = callDetected
    if !wanted, lastPressDate != nil {
        if Date().timeIntervalSince(lastMeetTabCheck) >= meetTabCheckInterval {
            lastMeetTabCheck = Date()
            lastMeetTabResult = meetTabIsOpen()
            if !lastMeetTabResult { lastPressDate = nil }
        }
        wanted = lastMeetTabResult
    }

    if wanted {
        idleSince = nil
        if !micIsOpen { log("Call detected."); openMic() }
    } else if micIsOpen {
        let since = idleSince ?? Date()
        idleSince = since
        if Date().timeIntervalSince(since) >= closeAfterIdleSeconds {
            log("No call detected.")
            closeMic()
            idleSince = nil
        }
    }
}

// MARK: - AirPods gesture

func registerMuteGestureHandler() {
    do {
        try AVAudioApplication.shared.setInputMuteStateChangeHandler { muted in
            DispatchQueue.main.async {
                log("AirPods press (system state: \(muted ? "muted" : "unmuted")).")
                lastPressDate = Date()
                toggleMeet()
            }
            return true
        }
        log("Mute gesture handler registered.")
    } catch {
        log("Could not register the mute gesture handler: \(error). Exiting.")
        exit(1)
    }
}

// MARK: - Startup

rotateLogIfNeeded()

let app = NSApplication.shared
app.setActivationPolicy(.accessory)   // No Dock icon (LSUIElement covers the bundle case too).

log("Hushbud \(appVersion) starting — \(ProcessInfo.processInfo.operatingSystemVersionString)\(alwaysOn ? " [--always-on]" : "")")
checkAccessibility()

withMicrophoneAccess {
    registerMuteGestureHandler()
    if alwaysOn {
        openMic()
    } else if otherProcessIsCapturingInput() == nil {
        log("Call detection needs macOS 14.2+. Keeping the mic open.")
        openMic()
    } else {
        updateMicState()
        Timer.scheduledTimer(withTimeInterval: pollInterval, repeats: true) { _ in updateMicState() }
    }
    log("Ready. Press your AirPods stem during a Meet call to mute/unmute.")
}

app.run()
