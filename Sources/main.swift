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

enum MeetAction { case select, keystroke, check }

/// Builds the script at runtime for a browser that is running (and therefore
/// installed), so compiling never asks for a missing application.
///  - select: make the Meet tab the active tab of its window (no app activation).
///  - keystroke: fallback; bring the tab to the front and send Cmd+D, waiting until
///    the browser is really frontmost (up to ~1.5 s). Never sends Cmd+D to another app.
///  - check: only report whether a Meet tab exists.
func meetScriptSource(browser: String, action: MeetAction) -> String {
    let selectTab: String
    switch family(of: browser) {
    case .chromium: selectTab = "set active tab index of w to i"
    case .safari: selectTab = "set current tab of w to tab i of w"
    }
    let onMatch: String
    switch action {
    case .select:
        onMatch = """
                    \(selectTab)
                    return "ok"
        """
    case .keystroke:
        onMatch = """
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
                        if not (frontmost of browserProcess) then return "not-frontmost"
                        delay 0.15
                        keystroke "d" using command down
                    end tell
                    delay 0.15
                    return "ok"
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

// MARK: - Pressing Meet's mic button through Accessibility

/// Reads several attributes of an accessibility element in one round trip.
func axValues(_ element: AXUIElement, _ names: [String]) -> [AnyObject]? {
    var values: CFArray?
    guard AXUIElementCopyMultipleAttributeValues(element, names as CFArray, [], &values) == .success else { return nil }
    return values as? [AnyObject]
}

/// Breadth-first search for Meet's mic button in the browser's accessibility tree.
/// Its label ends with the "(⌘ + d)" shortcut hint in every language.
var lastSearchStats = ""

func findMeetMicButton(in app: AXUIElement) -> AXUIElement? {
    var windows: CFTypeRef?
    guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &windows) == .success,
          let roots = windows as? [AXUIElement] else { return nil }
    let names = [kAXRoleAttribute, kAXDescriptionAttribute, kAXTitleAttribute, kAXHelpAttribute, kAXChildrenAttribute]
    let pressableRoles: Set<String> = [kAXButtonRole, kAXCheckBoxRole]  // Toggle buttons show up as checkboxes.
    var queue = roots
    var index = 0
    var buttons = 0
    defer { lastSearchStats = "\(roots.count) window(s), \(index) elements, \(buttons) buttons" }
    while index < queue.count, index < 30_000 {
        let element = queue[index]
        index += 1
        guard let values = axValues(element, names), values.count == names.count else { continue }
        if let role = values[0] as? String, pressableRoles.contains(role) {
            buttons += 1
            let label = ((values[1] as? String ?? "") + (values[2] as? String ?? "") + (values[3] as? String ?? ""))
                .lowercased().replacingOccurrences(of: " ", with: "")
            if label.contains("+d)") { return element }
        }
        if let children = values[4] as? [AXUIElement] { queue.append(contentsOf: children) }
    }
    return nil
}

/// Chromium browsers build their web accessibility tree only on request
/// (AXManualAccessibility). It is kept on during calls so a press finds Meet's
/// button at once, and restored when the call ends.
let manualAccessibilityKey = "AXManualAccessibility" as CFString
var boostedBrowsers: [pid_t: Bool] = [:]  // pid -> whether it was already on

func setBrowserAccessibilityBoost(_ on: Bool) {
    if on {
        for browser in runningBrowsers() where family(of: browser) == .chromium {
            guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: browser).first?.processIdentifier,
                  boostedBrowsers[pid] == nil else { continue }
            let app = AXUIElementCreateApplication(pid)
            var current: CFTypeRef?
            _ = AXUIElementCopyAttributeValue(app, manualAccessibilityKey, &current)
            boostedBrowsers[pid] = (current as? Bool) == true
            _ = AXUIElementSetAttributeValue(app, manualAccessibilityKey, kCFBooleanTrue)
        }
    } else {
        for (pid, wasOn) in boostedBrowsers where !wasOn {
            _ = AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), manualAccessibilityKey, kCFBooleanFalse)
        }
        boostedBrowsers = [:]
    }
}

/// Presses Meet's mic button without switching windows or needing keyboard focus.
func pressMeetMicButton(browser: String) -> Bool {
    guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: browser).first?.processIdentifier
    else { return false }
    setBrowserAccessibilityBoost(true)
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 1.0)

    for _ in 0..<30 {  // The tree is built lazily: retry for up to ~3 s.
        if let button = findMeetMicButton(in: app) {
            return AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
        }
        Thread.sleep(forTimeInterval: 0.1)
    }
    return false
}

// MARK: - Toggle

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
        guard let select = meetScript(browser: browser, action: .select) else { continue }
        guard let selected = runAppleScript(select) else { return }  // Error already logged.
        if selected == "no-meet-tab" { continue }

        // 1) Press the mic button through Accessibility: no window switching.
        if pressMeetMicButton(browser: browser) {
            log("Toggled the Meet mic in \(browser).")
            return
        }

        // 2) Fallback: bring the tab to the front and send Cmd+D.
        log("Meet's mic button not found through Accessibility (\(lastSearchStats)); falling back to Cmd+D.")
        guard let keystroke = meetScript(browser: browser, action: .keystroke),
              let result = runAppleScript(keystroke) else { return }
        if result == "ok" {
            log("Sent Cmd+D to Google Meet in \(browser).")
        } else {
            log("\(browser) did not come to the front in time; Cmd+D skipped so it cannot reach another app.")
        }
        if previous?.bundleIdentifier != browser { restoreFocus(to: previous) }
        return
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
/// macOS calls the mute handler right after an app opens its mic, to report the
/// current state. That callback is not a press and must not toggle Meet.
var ignoreMuteCallbacksUntil = Date.distantPast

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
        ignoreMuteCallbacksUntil = Date().addingTimeInterval(1.5)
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
    capturingProcesses().map { !$0.isEmpty }
}

/// PIDs of the other processes capturing audio input right now.
/// Returns nil when the system cannot tell (macOS earlier than 14.2).
func capturingProcesses() -> Set<pid_t>? {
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

    var pids = Set<pid_t>()
    for process in processes {
        let pid: pid_t = readAudioProperty(process, kAudioProcessPropertyPID, fallback: -1)
        guard pid != myPID, pid > 0 else { continue }
        let capturing: UInt32 = readAudioProperty(process, kAudioProcessPropertyIsRunningInput, fallback: 0)
        if capturing != 0 { pids.insert(pid) }
    }
    return pids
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
var lastCapturingPIDs = Set<pid_t>()

func updateMicState() {
    guard let capturing = capturingProcesses() else { return }
    lastCapturingPIDs = capturing
    let callDetected = !capturing.isEmpty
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
        if !micIsOpen {
            log("Call detected.")
            setBrowserAccessibilityBoost(true)
            openMic()
        }
    } else if micIsOpen {
        let since = idleSince ?? Date()
        idleSince = since
        if Date().timeIntervalSince(since) >= closeAfterIdleSeconds {
            log("No call detected.")
            closeMic()
            setBrowserAccessibilityBoost(false)
            idleSince = nil
        }
    }
}

// MARK: - AirPods gesture

func registerMuteGestureHandler() {
    do {
        try AVAudioApplication.shared.setInputMuteStateChangeHandler { muted in
            DispatchQueue.main.async {
                guard Date() >= ignoreMuteCallbacksUntil else {
                    log("Mute-state callback right after opening the mic (requested: \(muted ? "muted" : "unmuted")); not a press, ignored.")
                    return
                }
                log("AirPods press (requested: \(muted ? "muted" : "unmuted")).")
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

// MARK: - Gesture test (--gesture-test)

/// Step 0 of v0.2: checks whether real AirPods presses reach Hushbud while the
/// browser is also using the mic. Touches nothing else. It follows the order
/// that makes presses distinguishable: register the handler, set Hushbud's own
/// mute state (assumes Meet starts unmuted), then start record I/O. Each
/// callback is classified:
///   - echo:   caused by our own setInputMuted
///   - replay: macOS repeating the stored state (requested == current)
///   - REAL PRESS: requested != current; Hushbud then mirrors the new state
/// Run it during a Meet call with:
///   open /opt/homebrew/opt/hushbud/Hushbud.app --args --gesture-test
/// Stop it with: pkill -x Hushbud
var settingInputMutedUntil = Date.distantPast
var realPresses = 0

func setOwnInputMuted(_ muted: Bool) {
    settingInputMutedUntil = Date().addingTimeInterval(0.5)
    do {
        try AVAudioApplication.shared.setInputMuted(muted)
        log("GESTURE-TEST: Hushbud's input mute state set to \(muted ? "muted" : "unmuted").")
    } catch {
        log("GESTURE-TEST: setInputMuted(\(muted)) failed: \(error)")
    }
}

func runGestureTest() {
    log("GESTURE-TEST: start. Press the AirPods stem a few times, about 5 s apart.")
    do {
        try AVAudioApplication.shared.setInputMuteStateChangeHandler { requested in
            let current = AVAudioApplication.shared.isInputMuted
            let arrival = Date()
            DispatchQueue.main.async {
                let kind: String
                if arrival < settingInputMutedUntil {
                    kind = "echo of our own setInputMuted"
                } else if requested == current {
                    kind = "replay of the stored state"
                } else {
                    realPresses += 1
                    kind = "REAL PRESS #\(realPresses)"
                }
                log("GESTURE-TEST: callback requested=\(requested ? "muted" : "unmuted") current=\(current ? "muted" : "unmuted") -> \(kind)")
                if kind.hasPrefix("REAL PRESS") { setOwnInputMuted(requested) }
            }
            return true
        }
        log("GESTURE-TEST: handler registered.")
    } catch {
        log("GESTURE-TEST: could not register the handler: \(error)")
        exit(1)
    }
    setOwnInputMuted(false)
    openMic()
    log("GESTURE-TEST: listening. Stop with: pkill -x Hushbud")
}

// MARK: - Diagnostics (--probe)

/// Read-only check of what the browsers expose through Accessibility: whether
/// web content (AXWebArea) shows up and whether Meet's mic button can be found,
/// with its role, label and value. Presses nothing. Run it with:
///   open /opt/homebrew/opt/hushbud/Hushbud.app --args --probe
/// Note: Chrome cannot switch AXEnhancedUserInterface off again; restart Chrome
/// afterwards to drop the extra accessibility work.
func runAccessibilityProbe() {
    log("PROBE: start")
    let browsers = runningBrowsers()
    if browsers.isEmpty { log("PROBE: no supported browser is running.") }
    log("PROBE: AXIsProcessTrusted = \(AXIsProcessTrusted())")
    for browser in browsers {
        let instances = NSRunningApplication.runningApplications(withBundleIdentifier: browser)
        log("PROBE \(browser): \(instances.count) process(es): " + instances.map {
            "pid \($0.processIdentifier) \($0.bundleURL?.path ?? "?") active=\($0.isActive) hidden=\($0.isHidden)"
        }.joined(separator: "; "))
        for instance in instances {
            let pid = instance.processIdentifier
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 2.0)
            var role: CFTypeRef?
            var title: CFTypeRef?
            var children: CFTypeRef?
            var focused: CFTypeRef?
            let roleErr = AXUIElementCopyAttributeValue(app, kAXRoleAttribute as CFString, &role)
            _ = AXUIElementCopyAttributeValue(app, kAXTitleAttribute as CFString, &title)
            let childErr = AXUIElementCopyAttributeValue(app, kAXChildrenAttribute as CFString, &children)
            let focusErr = AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &focused)
            log("PROBE pid \(pid): role=\(role as? String ?? "-") (err \(roleErr.rawValue)), title=\(title as? String ?? "-"), children=\((children as? [AXUIElement])?.count ?? -1) (err \(childErr.rawValue)), focusedWindow err \(focusErr.rawValue)")
            if family(of: browser) == .chromium {
                let enhanced = AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
                let manual = AXUIElementSetAttributeValue(app, manualAccessibilityKey, kCFBooleanTrue)
                log("PROBE pid \(pid): set AXEnhancedUserInterface -> \(enhanced.rawValue), AXManualAccessibility -> \(manual.rawValue) (0 = success)")
            }
            for attempt in 1...6 {
                Thread.sleep(forTimeInterval: 0.5)
                let (summary, found) = probeAccessibilityTree(app)
                log("PROBE pid \(pid) attempt \(attempt): \(summary)")
                if found { break }
            }
        }
    }
    log("PROBE: done")
}

func probeAccessibilityTree(_ app: AXUIElement) -> (String, Bool) {
    var windowsRef: CFTypeRef?
    guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &windowsRef) == .success,
          let windows = windowsRef as? [AXUIElement] else { return ("no windows readable", false) }
    let names = [kAXRoleAttribute, kAXSubroleAttribute, kAXDescriptionAttribute, kAXTitleAttribute,
                 kAXHelpAttribute, kAXValueAttribute, kAXChildrenAttribute]
    var queue = windows
    var index = 0
    var webAreas = 0
    var buttons = 0
    var matches: [String] = []
    while index < queue.count, index < 60_000 {
        let element = queue[index]
        index += 1
        guard let v = axValues(element, names), v.count == names.count else { continue }
        let role = v[0] as? String ?? ""
        if role == "AXWebArea" { webAreas += 1 }
        if role == kAXButtonRole || role == kAXCheckBoxRole {
            buttons += 1
            let label = (v[2] as? String ?? "") + " | " + (v[3] as? String ?? "") + " | " + (v[4] as? String ?? "")
            if label.lowercased().replacingOccurrences(of: " ", with: "").contains("+d)") {
                let value = v[5] is NSNull ? "-" : String(describing: v[5])
                matches.append("[role=\(role) subrole=\(v[1] as? String ?? "-") label=\(label) value=\(value)]")
            }
        }
        if let children = v[6] as? [AXUIElement] { queue.append(contentsOf: children) }
    }
    let summary = "\(windows.count) window(s), \(index) elements, \(webAreas) web area(s), \(buttons) buttons, mic button: \(matches.isEmpty ? "NOT FOUND" : matches.joined(separator: " "))"
    return (summary, !matches.isEmpty)
}

// MARK: - Startup

rotateLogIfNeeded()

let app = NSApplication.shared
app.setActivationPolicy(.accessory)   // No Dock icon (LSUIElement covers the bundle case too).

log("Hushbud \(appVersion) starting — \(ProcessInfo.processInfo.operatingSystemVersionString)\(alwaysOn ? " [--always-on]" : "")")
checkAccessibility()

if CommandLine.arguments.contains("--probe") {
    runAccessibilityProbe()
    exit(0)
}

withMicrophoneAccess {
    if CommandLine.arguments.contains("--gesture-test") {
        runGestureTest()
        return
    }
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
