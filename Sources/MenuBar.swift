import AppKit

/// What the menu bar icon shows. Pure, so it can be self-tested.
enum MenuBarState: Equatable {
    case notConnected, noCall, micOn, muted

    init(_ status: Core.Status) {
        if !status.extensionConnected {
            self = .notConnected
        } else if !status.inCall {
            self = .noCall
        } else {
            self = status.muted ? .muted : .micOn
        }
    }

    /// Template image in the app's Resources (18 pt, with an @2x version).
    var imageName: String {
        switch self {
        case .notConnected: return "MenuBarBroken"
        case .noCall: return "MenuBarIdle"
        case .micOn: return "MenuBarOn"
        case .muted: return "MenuBarMuted"
        }
    }

    var title: String {
        switch self {
        case .notConnected: return "Not connected to Chrome"
        case .noCall: return "No Meet call"
        case .micOn: return "In a Meet call · mic on"
        case .muted: return "In a Meet call · muted"
        }
    }
}

/// The menu bar icon and its menu. Main thread only.
final class MenuBar: NSObject {
    static let extensionURL = URL(string: "https://github.com/agustin-blanc/hushbud#2-add-the-chrome-extension")!
    static let releasesURL = URL(string: "https://github.com/agustin-blanc/hushbud/releases")!
    static let helpURL = URL(string: "https://github.com/agustin-blanc/hushbud#troubleshooting")!

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private var state = MenuBarState.notConnected
    private let bannerGuard: BannerGuard
    private let onQuit: () -> Void

    init(bannerGuard: BannerGuard, onQuit: @escaping () -> Void) {
        self.bannerGuard = bannerGuard
        self.onQuit = onQuit
        super.init()
        menu.autoenablesItems = false
        statusItem.menu = menu
        show(.notConnected)
    }

    func update(_ status: Core.Status) {
        show(MenuBarState(status))
    }

    /// Redraws the menu (after a setting or permission changed elsewhere).
    func refreshMenu() {
        rebuildMenu()
    }

    private func show(_ newState: MenuBarState) {
        state = newState
        if let button = statusItem.button {
            if let image = Bundle.main.image(forResource: NSImage.Name(newState.imageName)) {
                image.isTemplate = true
                image.size = NSSize(width: 18, height: 18)
                image.accessibilityDescription = "Hushbud: \(newState.title)"
                button.image = image
                button.title = ""
            } else {
                button.image = nil
                button.title = "H"  // Running outside the app bundle (development).
            }
            button.toolTip = "Hushbud: \(newState.title)"
        }
        rebuildMenu()
    }

    private func rebuildMenu() {
        menu.removeAllItems()

        menu.addItem(disabledItem(state.title))
        if state == .notConnected {
            menu.addItem(disabledItem("Open Chrome, or add the Hushbud extension."))
            menu.addItem(item("Get the Chrome Extension…", #selector(getExtension)))
        }
        menu.addItem(.separator())

        let sounds = item("Confirmation Sounds", #selector(toggleSounds))
        sounds.state = Sounds.enabled ? .on : .off
        menu.addItem(sounds)

        let homebrew = LoginItem.isManagedByHomebrew
        let login = item(homebrew ? "Open at Login (brew services)" : "Open at Login", #selector(toggleOpenAtLogin))
        login.state = LoginItem.isEnabled ? .on : .off
        login.isEnabled = !homebrew
        menu.addItem(login)

        let needsPermission = BannerGuard.isOn && !BannerGuard.hasPermission
        let banner = item(needsPermission ? "Hide macOS Banner (needs microphone access)" : "Hide macOS Banner",
                          #selector(toggleBanner))
        banner.state = BannerGuard.isOn ? .on : .off
        banner.toolTip = "Hides macOS's \"Cannot Control Mic with AirPods\" banner on each press. Uses the microphone during Meet calls (audio is thrown away)."
        menu.addItem(banner)
        menu.addItem(.separator())

        menu.addItem(item("Check for Updates…", #selector(checkForUpdates)))
        menu.addItem(item("Help…", #selector(openHelp)))
        menu.addItem(.separator())

        menu.addItem(disabledItem("Hushbud \(AppInfo.version)"))
        menu.addItem(item("Quit Hushbud", #selector(quit), key: "q"))
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func disabledItem(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    // MARK: Actions

    @objc private func getExtension() {
        NSWorkspace.shared.open(Self.extensionURL)
    }

    @objc private func toggleSounds() {
        UserDefaults.standard.set(!Sounds.enabled, forKey: Sounds.settingKey)
        log("Confirmation sounds: \(Sounds.enabled ? "on" : "off").")
        rebuildMenu()
    }

    @objc private func toggleOpenAtLogin() {
        if LoginItem.isEnabled {
            LoginItem.disable()
        } else {
            LoginItem.enable()
        }
        rebuildMenu()
    }

    @objc private func toggleBanner() {
        if BannerGuard.isOn, !BannerGuard.hasPermission {
            explainMicrophoneAccess(offerTurnOff: true)  // On, but macOS took the permission away.
            return
        }
        if BannerGuard.isOn {
            BannerGuard.isOn = false
            log("Hide macOS banner: off.")
            bannerGuard.refresh()
            rebuildMenu()
            return
        }
        BannerGuard.requestPermission { [weak self] granted in
            guard let self else { return }
            if granted {
                BannerGuard.isOn = true
                log("Hide macOS banner: on.")
                self.bannerGuard.refresh()
            } else {
                self.explainMicrophoneAccess(offerTurnOff: false)
            }
            self.rebuildMenu()
        }
    }

    private func explainMicrophoneAccess(offerTurnOff: Bool) {
        let alert = NSAlert()
        alert.messageText = "Hushbud can't use the microphone"
        alert.informativeText = "To hide the macOS banner, allow Hushbud in System Settings › Privacy & Security › Microphone. Hushbud only opens the AirPods mic during Meet calls and throws the audio away."
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")
        if offerTurnOff { alert.addButton(withTitle: "Turn Off") }
        NSApp.activate()
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            NSWorkspace.shared.open(BannerGuard.microphoneSettingsURL)
        case .alertThirdButtonReturn:
            BannerGuard.isOn = false
            log("Hide macOS banner: off.")
            bannerGuard.refresh()
            rebuildMenu()
        default:
            break
        }
    }

    @objc private func checkForUpdates() {
        NSWorkspace.shared.open(Self.releasesURL)
    }

    @objc private func openHelp() {
        NSWorkspace.shared.open(Self.helpURL)
    }

    @objc private func quit() {
        onQuit()
    }

    // MARK: First run

    static let askedOpenAtLoginKey = "AskedOpenAtLogin"

    /// Once, on the first launch: offers to open Hushbud at login.
    func offerOpenAtLoginOnce() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: Self.askedOpenAtLoginKey) else { return }
        defaults.set(true, forKey: Self.askedOpenAtLoginKey)
        guard !LoginItem.isEnabled else { return }

        let alert = NSAlert()
        alert.messageText = "Open Hushbud at login?"
        alert.informativeText = "Hushbud lives in the menu bar and must be running to mute Google Meet with your AirPods. You can change this later from its menu."
        alert.addButton(withTitle: "Open at Login")
        alert.addButton(withTitle: "Not Now")
        if let icon = NSImage(named: NSImage.applicationIconName) { alert.icon = icon }
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            LoginItem.enable()
        }
        rebuildMenu()
    }
}
