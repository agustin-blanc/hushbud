import AppKit

enum AppInfo {
    static let bundleID = "io.github.agustin-blanc.hushbud"
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
}

/// A Chromium browser that can run the Chrome Web Store extension. Each one looks
/// for native messaging hosts in its own support folder.
struct Browser {
    let name: String
    let bundleID: String
    /// Under ~/Library/Application Support.
    let supportFolder: String

    /// Chrome first: it is always registered. The others only when installed.
    /// Only Chrome is tested by the maintainer; see issue #1 for the others.
    static let all = [
        Browser(name: "Chrome", bundleID: "com.google.Chrome", supportFolder: "Google/Chrome"),
        Browser(name: "Chrome Beta", bundleID: "com.google.Chrome.beta", supportFolder: "Google/Chrome Beta"),
        Browser(name: "Chrome Canary", bundleID: "com.google.Chrome.canary", supportFolder: "Google/Chrome Canary"),
        Browser(name: "Chromium", bundleID: "org.chromium.Chromium", supportFolder: "Chromium"),
        Browser(name: "Arc", bundleID: "company.thebrowser.Browser", supportFolder: "Arc/User Data"),
        Browser(name: "Brave", bundleID: "com.brave.Browser", supportFolder: "BraveSoftware/Brave-Browser"),
        Browser(name: "Microsoft Edge", bundleID: "com.microsoft.edgemac", supportFolder: "Microsoft Edge"),
        Browser(name: "Vivaldi", bundleID: "com.vivaldi.Vivaldi", supportFolder: "Vivaldi"),
    ]

    /// The first supported browser that is running, if any.
    static var running: Browser? {
        let ids = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        return all.first { ids.contains($0.bundleID) }
    }
}

/// Registers Hushbud as a native messaging host in Chrome and in every other
/// supported browser that is installed, so the extension can reach it. Homebrew
/// can't write to the home folder, so the app does it on every launch (and fixes
/// the files if the app moved).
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

    static let supportRoot = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support")

    static func manifestURL(for browser: Browser, in root: URL = supportRoot) -> URL {
        root.appendingPathComponent(browser.supportFolder)
            .appendingPathComponent("NativeMessagingHosts/\(hostName).json")
    }

    /// Writes the manifest for Chrome, and for each other browser whose support
    /// folder exists. Returns the browsers it registered with.
    @discardableResult
    static func install(in root: URL = supportRoot) -> [String] {
        let manifest: [String: Any] = [
            "name": hostName,
            "description": "Hushbud: mute Google Meet with your AirPods",
            "path": stableExecutablePath(Bundle.main.executablePath ?? CommandLine.arguments[0]),
            "type": "stdio",
            "allowed_origins": extensionIDs.map { "chrome-extension://\($0)/" },
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys]) else { return [] }
        var registered: [String] = []
        for (index, browser) in Browser.all.enumerated() {
            let folder = root.appendingPathComponent(browser.supportFolder)
            guard index == 0 || FileManager.default.fileExists(atPath: folder.path) else { continue }
            let url = manifestURL(for: browser, in: root)
            registered.append(browser.name)
            if (try? Data(contentsOf: url)) == data { continue }
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: url)
                log("Registered with \(browser.name): \(url.path)")
            } catch {
                log("Could not register with \(browser.name) (\(url.path)): \(error)")
            }
        }
        return registered
    }

    static func uninstall(in root: URL = supportRoot) {
        for browser in Browser.all {
            try? FileManager.default.removeItem(at: manifestURL(for: browser, in: root))
        }
    }

    /// Homebrew installs into a versioned Cellar folder that changes on every
    /// upgrade; point the browser at the stable `opt` link instead.
    /// /opt/homebrew/Cellar/hushbud/0.2.0/Hushbud.app/... -> /opt/homebrew/opt/hushbud/Hushbud.app/...
    static func stableExecutablePath(_ path: String) -> String {
        guard let cellar = path.range(of: "/Cellar/hushbud/") else { return path }
        let afterVersion = path[cellar.upperBound...]
        guard let slash = afterVersion.firstIndex(of: "/") else { return path }
        return String(path[..<cellar.lowerBound]) + "/opt/hushbud" + String(afterVersion[slash...])
    }
}
