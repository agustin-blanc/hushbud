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
    private var reminderTimer: Timer?
    private let bannerGuard: BannerGuard
    private let onQuit: () -> Void

    init(bannerGuard: BannerGuard, onQuit: @escaping () -> Void) {
        self.bannerGuard = bannerGuard
        self.onQuit = onQuit
        super.init()
        menu.autoenablesItems = false
        statusItem.menu = menu
        show(.notConnected)
        scheduleExtensionReminder()
    }

    func update(_ status: Core.Status) {
        show(MenuBarState(status))
        if status.extensionConnected {
            reminderTimer?.invalidate()
            reminderTimer = nil
        }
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

    // MARK: Missing extension

    static let extensionReminderDelay: TimeInterval = 120
    static let extensionReminderOffKey = "ExtensionReminderOff"

    /// Once per launch: if Chrome is open but no extension has connected for two
    /// minutes, says so and offers the install page. The extension reconnects
    /// within 30 s, so two minutes means it's missing or turned off.
    private func scheduleExtensionReminder() {
        guard !UserDefaults.standard.bool(forKey: Self.extensionReminderOffKey) else { return }
        let timer = Timer(timeInterval: Self.extensionReminderDelay, repeats: true) { [weak self] _ in
            self?.remindAboutExtensionIfNeeded()
        }
        RunLoop.main.add(timer, forMode: .common)
        reminderTimer = timer
    }

    private func remindAboutExtensionIfNeeded() {
        guard state == .notConnected else {
            reminderTimer?.invalidate()
            reminderTimer = nil
            return
        }
        // Chrome closed: nothing to say yet; check again later.
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.Chrome").isEmpty else { return }
        reminderTimer?.invalidate()
        reminderTimer = nil
        log("Chrome is open but its extension hasn't connected; reminding the user.")

        let alert = NSAlert()
        alert.messageText = "Hushbud can't reach its Chrome extension"
        alert.informativeText = "Chrome is open, but the Hushbud extension isn't connected, so your AirPods can't mute Google Meet. Add the extension in Chrome, or turn it on in chrome://extensions."
        alert.addButton(withTitle: "Get the Extension")
        alert.addButton(withTitle: "Later")
        alert.addButton(withTitle: "Don't Remind Me")
        NSApp.activate()
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            NSWorkspace.shared.open(Self.extensionURL)
        case .alertThirdButtonReturn:
            UserDefaults.standard.set(true, forKey: Self.extensionReminderOffKey)
        default:
            break
        }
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
