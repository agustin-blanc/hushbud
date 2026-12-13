import Foundation

/// `Hushbud --selftest`: checks the pure pieces (framing, press filter, log-line
/// detection, install path). Run by CI and by `brew test`.
enum SelfTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ condition: Bool, _ name: String) {
            print("\(condition ? "ok  " : "FAIL") \(name)")
            if !condition { failures += 1 }
        }

        // Framing round trip, split delivery, oversize.
        let message: [String: Any] = ["type": "toggle", "id": "abc"]
        let frame = Framing.encode(message) ?? Data()
        var buffer = frame + frame
        let decoded = Framing.decode(&buffer) ?? []
        check(decoded.count == 2 && decoded[0]["id"] as? String == "abc" && buffer.isEmpty, "framing: two frames decode")
        var partial = frame.prefix(5)
        let partialResult = Framing.decode(&partial)
        check(partialResult?.isEmpty == true && partial.count == 5, "framing: partial frame waits")
        var oversized = Data([0xFF, 0xFF, 0xFF, 0x7F])
        check(Framing.decode(&oversized) == nil, "framing: oversized frame rejected")

        // Press filter.
        let now = Date()
        check(PressFilter.shouldAccept(now: now, lastAccepted: nil, pendingSince: nil), "filter: first press accepted")
        check(!PressFilter.shouldAccept(now: now, lastAccepted: now.addingTimeInterval(-0.2), pendingSince: nil),
              "filter: bounce rejected")
        check(!PressFilter.shouldAccept(now: now, lastAccepted: now.addingTimeInterval(-1), pendingSince: now.addingTimeInterval(-1)),
              "filter: press during pending toggle rejected")
        check(PressFilter.shouldAccept(now: now, lastAccepted: now.addingTimeInterval(-2), pendingSince: now.addingTimeInterval(-2)),
              "filter: press after toggle timeout accepted")

        // Log lines.
        check(PressWatcher.isPress(#"{"eventMessage":"Received Software Mute (control cmd 0x27) as unknown from device X"}"#),
              "watcher: JSON event counts")
        check(!PressWatcher.isPress("Filtering the log data using \"eventMessage CONTAINS Received Software Mute\""),
              "watcher: header line ignored")

        // Stable install path.
        check(NativeHostManifest.stableExecutablePath("/opt/homebrew/Cellar/hushbud/0.2.0/Hushbud.app/Contents/MacOS/Hushbud")
              == "/opt/homebrew/opt/hushbud/Hushbud.app/Contents/MacOS/Hushbud", "install: Cellar path -> opt path")
        check(NativeHostManifest.stableExecutablePath("/Users/x/Applications/Hushbud.app/Contents/MacOS/Hushbud")
              == "/Users/x/Applications/Hushbud.app/Contents/MacOS/Hushbud", "install: other paths unchanged")

        // Extension IDs.
        check(NativeHostManifest.isExtensionID("cigjdpdhaegbgcglpafncacgooejapjg"), "extension id: store id is valid")
        check(!NativeHostManifest.isExtensionID("not-an-id") && !NativeHostManifest.isExtensionID("cigjdpdhaegbgcglpafncacgooejapjz"),
              "extension id: rejects malformed ids")
        check(NativeHostManifest.extensionIDs.first == NativeHostManifest.storeExtensionID, "extension id: store id always allowed")

        // Browsers: Chrome always, others only when installed.
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("hushbud-selftest-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: root.appendingPathComponent("BraveSoftware/Brave-Browser"),
                                                 withIntermediateDirectories: true)
        let registered = NativeHostManifest.install(in: root)
        let exists = { (name: String) in
            Browser.all.first { $0.name == name }.map {
                FileManager.default.fileExists(atPath: NativeHostManifest.manifestURL(for: $0, in: root).path)
            } ?? false
        }
        check(registered == ["Chrome", "Brave"] && exists("Chrome") && exists("Brave") && !exists("Microsoft Edge"),
              "browsers: registers Chrome and installed browsers only")
        NativeHostManifest.uninstall(in: root)
        check(!exists("Chrome") && !exists("Brave"), "browsers: uninstall removes every registration")
        try? FileManager.default.removeItem(at: root)

        // Several Chrome profiles.
        func report(_ inCall: Bool, at: TimeInterval = 0, since: TimeInterval = -60) -> ExtensionReport {
            ExtensionReport(inCall: inCall, muted: false, at: now.addingTimeInterval(at),
                            callSince: inCall ? now.addingTimeInterval(since) : nil)
        }
        func pick(_ reports: [Int: ExtensionReport]) -> Int? {
            CallPicker.active(reports, now: now, timeout: Core.stateTimeout)
        }
        check(pick([:]) == nil, "profiles: none connected -> no call")
        check(pick([1: report(true), 2: report(false)]) == 1, "profiles: the one in a call wins over one without")
        check(pick([1: report(false), 2: report(true)]) == 2, "profiles: order doesn't matter")
        check(pick([1: report(true, since: -300), 2: report(true, since: -10)]) == 2,
              "profiles: both in a call -> the call that started last")
        check(pick([1: report(true, at: -20)]) == nil, "profiles: a silent profile doesn't count")

        // Menu bar icon.
        check(MenuBarState(Core.Status()) == .notConnected, "menu bar: no extension -> not connected")
        check(MenuBarState(Core.Status(extensionConnected: true)) == .noCall, "menu bar: extension, no call -> no call")
        check(MenuBarState(Core.Status(extensionConnected: true, inCall: true)) == .micOn, "menu bar: call -> mic on")
        check(MenuBarState(Core.Status(extensionConnected: true, inCall: true, muted: true)) == .muted, "menu bar: muted")
        check(MenuBarState(Core.Status(extensionConnected: false, inCall: true, muted: true)) == .notConnected,
              "menu bar: no extension wins")

        // Open at login.
        let agent = LoginItem.plist(executable: "/opt/homebrew/opt/hushbud/Hushbud.app/Contents/MacOS/Hushbud")
        check(agent["Label"] as? String == "io.github.agustin-blanc.hushbud"
              && (agent["ProgramArguments"] as? [String])?.first == "/opt/homebrew/opt/hushbud/Hushbud.app/Contents/MacOS/Hushbud"
              && agent["RunAtLoad"] as? Bool == true
              && agent["KeepAlive"] == nil, "login item: LaunchAgent starts the stable path once, no keep-alive")

        print(failures == 0 ? "All self-tests passed." : "\(failures) self-test(s) failed.")
        return failures == 0
    }
}
