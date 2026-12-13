import Foundation

enum AppInfo {
    static let bundleID = "io.github.agustin-blanc.hushbud"
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
}

/// Registers Hushbud as a Chrome native messaging host, so the extension can reach
/// it. Homebrew can't write to the home folder, so the app does it on every launch
/// (and fixes the file if the app moved).
enum NativeHostManifest {
    static let hostName = "io.github.agustin_blanc.hushbud"
    /// The only extension allowed to connect: the Chrome Web Store build.
    static let storeExtensionID = "cigjdpdhaegbgcglpafncacgooejapjg"
    static let storeURL = URL(string: "https://chromewebstore.google.com/detail/\(storeExtensionID)")!
    /// For development: extra extension IDs (an unpacked copy) to allow, set with
    /// `defaults write io.github.agustin-blanc.hushbud DevExtensionIDs -array <id>`.
    static let devExtensionIDsKey = "DevExtensionIDs"

    static var extensionIDs: [String] {
        let extra = UserDefaults.standard.stringArray(forKey: devExtensionIDsKey) ?? []
        return [storeExtensionID] + extra.filter(isExtensionID).filter { $0 != storeExtensionID }
    }

    /// Chrome extension IDs are 32 letters from a to p.
    static func isExtensionID(_ id: String) -> Bool {
        id.count == 32 && id.allSatisfy { (Character("a")...Character("p")).contains($0) }
    }

    static let chromeHostsDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Google/Chrome/NativeMessagingHosts")
    static var manifestURL: URL { chromeHostsDirectory.appendingPathComponent("\(hostName).json") }

    static func install() {
        let manifest: [String: Any] = [
            "name": hostName,
            "description": "Hushbud: mute Google Meet with your AirPods",
            "path": stableExecutablePath(Bundle.main.executablePath ?? CommandLine.arguments[0]),
            "type": "stdio",
            "allowed_origins": extensionIDs.map { "chrome-extension://\($0)/" },
        ]
        do {
            let data = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
            if (try? Data(contentsOf: manifestURL)) == data { return }
            try FileManager.default.createDirectory(at: chromeHostsDirectory, withIntermediateDirectories: true)
            try data.write(to: manifestURL)
            log("Registered with Chrome: \(manifestURL.path)")
        } catch {
            log("Could not register with Chrome (\(manifestURL.path)): \(error)")
        }
    }

    static func uninstall() {
        try? FileManager.default.removeItem(at: manifestURL)
    }

    /// Homebrew installs into a versioned Cellar folder that changes on every
    /// upgrade; point Chrome at the stable `opt` link instead.
    /// /opt/homebrew/Cellar/hushbud/0.2.0/Hushbud.app/... -> /opt/homebrew/opt/hushbud/Hushbud.app/...
    static func stableExecutablePath(_ path: String) -> String {
        guard let cellar = path.range(of: "/Cellar/hushbud/") else { return path }
        let afterVersion = path[cellar.upperBound...]
        guard let slash = afterVersion.firstIndex(of: "/") else { return path }
        return String(path[..<cellar.lowerBound]) + "/opt/hushbud" + String(afterVersion[slash...])
    }
}
