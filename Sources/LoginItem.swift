import Foundation

/// "Open at Login": a per-user LaunchAgent that starts Hushbud from its stable
/// path, so it keeps working after `brew upgrade`. Same label and file as
/// autostart.sh. No sudo, no permission prompt.
///
/// Turning it on or off takes effect at the next login: the running app is not
/// restarted. `brew services start hushbud` does the same job with its own
/// LaunchAgent; while that one exists, the menu shows it and leaves it alone.
enum LoginItem {
    static let label = AppInfo.bundleID

    static var agentsDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents")
    }
    static var plistURL: URL { agentsDirectory.appendingPathComponent("\(label).plist") }
    static var homebrewPlistURL: URL { agentsDirectory.appendingPathComponent("homebrew.mxcl.hushbud.plist") }

    static var isManagedByHomebrew: Bool { FileManager.default.fileExists(atPath: homebrewPlistURL.path) }
    static var isEnabled: Bool { FileManager.default.fileExists(atPath: plistURL.path) || isManagedByHomebrew }

    static func plist(executable: String) -> [String: Any] {
        [
            "Label": label,
            "ProgramArguments": [executable],
            "RunAtLoad": true,
            "ProcessType": "Interactive",
        ]
    }

    @discardableResult
    static func enable() -> Bool {
        let executable = NativeHostManifest.stableExecutablePath(Bundle.main.executablePath ?? CommandLine.arguments[0])
        do {
            let data = try PropertyListSerialization.data(fromPropertyList: plist(executable: executable),
                                                          format: .xml, options: 0)
            if (try? Data(contentsOf: plistURL)) == data { return true }
            try FileManager.default.createDirectory(at: agentsDirectory, withIntermediateDirectories: true)
            try data.write(to: plistURL)
            log("Open at login: on (\(plistURL.path)).")
            return true
        } catch {
            log("Could not turn on open at login (\(plistURL.path)): \(error)")
            return false
        }
    }

    static func disable() {
        guard FileManager.default.fileExists(atPath: plistURL.path) else { return }
        do {
            try FileManager.default.removeItem(at: plistURL)
            log("Open at login: off.")
        } catch {
            log("Could not turn off open at login (\(plistURL.path)): \(error)")
        }
    }

    /// If open at login is on but points at an app that is gone (moved or
    /// deleted), points it at this copy instead.
    static func refresh() {
        guard let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let executable = (plist["ProgramArguments"] as? [String])?.first,
              !FileManager.default.isExecutableFile(atPath: executable) else { return }
        enable()
    }
}
