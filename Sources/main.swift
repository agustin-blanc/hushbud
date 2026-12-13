// Hushbud: mute/unmute Google Meet in Chrome by pressing your AirPods stem.
//
// Pieces:
//  - The Chrome extension (extension/) clicks Meet's mic button and reports
//    whether a call is on and whether the mic is muted.
//  - This app runs in the background. During a call it follows the system log
//    for AirPods presses (PressWatcher) and asks the extension to toggle the mic.
//  - Chrome talks to the app through a native-messaging shim: this same binary,
//    started by Chrome, copying bytes to the app's Unix socket (NativeHost).
//
// Modes:
//  Hushbud                       menu bar app (opened by the user or at login)
//  Hushbud chrome-extension://…  native-messaging shim, started by Chrome
//  Hushbud --selftest            run self-tests and exit
//  Hushbud --uninstall           remove the browsers' registration and exit

import AppKit

let arguments = CommandLine.arguments

if arguments.dropFirst().contains(where: { $0.hasPrefix("chrome-extension://") }) || arguments.contains("--native-host") {
    NativeHost.run()
}
if arguments.contains("--selftest") {
    exit(SelfTest.run() ? 0 : 1)
}
if arguments.contains("--uninstall") {
    NativeHostManifest.uninstall()
    LoginItem.disable()
    print("Removed Hushbud's browser registrations and its open-at-login entry.")
    exit(0)
}

// Menu bar app.
setvbuf(stdout, nil, _IOLBF, 0)
signal(SIGPIPE, SIG_IGN)
Log.rotateIfNeeded()

// One instance only: an exclusive lock held for the life of the process.
try? FileManager.default.createDirectory(at: UnixSocket.directory, withIntermediateDirectories: true,
                                         attributes: [.posixPermissions: 0o700])
let lockFD = open(UnixSocket.directory.appendingPathComponent("hushbud.lock").path, O_CREAT | O_RDWR, 0o600)
if lockFD < 0 || flock(lockFD, LOCK_EX | LOCK_NB) != 0 {
    log("Hushbud is already running. Exiting.")
    exit(0)
}

log("Hushbud \(AppInfo.version) starting — \(ProcessInfo.processInfo.operatingSystemVersionString)")
NativeHostManifest.install()
LoginItem.refresh()
PressWatcher.killStaleReaders()

let app = NSApplication.shared
app.setActivationPolicy(.accessory)  // No Dock icon (LSUIElement covers the bundle case too).

var core: Core!
let bannerGuard = BannerGuard()
let menuBar = MenuBar(bannerGuard: bannerGuard, onQuit: {
    log("Hushbud quitting (menu).")
    core.stop()
    exit(0)
})
core = Core(onStatusChange: { status in
    menuBar.update(status)
    bannerGuard.update(inCall: status.inCall)
})
core.start()

// Clean shutdown (stops the log reader) on SIGTERM/SIGINT; SIGUSR1 simulates a press.
var signalSources: [DispatchSourceSignal] = []
for (number, action) in [(SIGTERM, "stop"), (SIGINT, "stop"), (SIGUSR1, "press")] {
    signal(number, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
    source.setEventHandler {
        if action == "press" {
            core.simulatePress()
        } else {
            log("Hushbud stopping.")
            core.stop()
            exit(0)
        }
    }
    source.resume()
    signalSources.append(source)
}

DispatchQueue.main.async {
    menuBar.offerOpenAtLoginOnce()
    // After an update macOS may ask again for the microphone: ask now, not mid-call.
    if BannerGuard.isOn { BannerGuard.requestPermission { _ in menuBar.refreshMenu() } }
}
app.run()
