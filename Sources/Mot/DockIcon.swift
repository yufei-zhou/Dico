import AppKit

/// The app's icon in the Dock: there or not (Settings). An app that is not in the Dock has no menus at the top of the
/// screen either, and no place in ⌘Tab — macOS gives both to the apps in the Dock alone. The rest is the same: the windows'
/// ⌘ keys are their own (see `performEditShortcut`), and what only the menus had is in the menu of the icon in the
/// menu bar meanwhile (`AppDelegate.onlyInMenus`).
@MainActor
enum DockIcon {
    private static let pref = "showInDock"
    static var isShown: Bool { UserDefaults.standard.object(forKey: pref) as? Bool ?? true }
    static var policy: NSApplication.ActivationPolicy { isShown ? .regular : .accessory }

    /// There or not from now on. (macOS may take the front from an app that leaves the Dock: the window the switch is in
    /// has it again, and the keys.)
    static func show(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: pref)
        let window = NSApp.isActive ? NSApp.keyWindow : nil
        NSApp.setActivationPolicy(policy)
        guard let window else { return }
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }
    }

    /// Its last window gone, an app stays the one in front. In the Dock, its menus at the top of the screen say so; out
    /// of it nothing would, and what is typed next would go nowhere: the app before has the keys again.
    static func followWindows() {
        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { _ in
            // (Once it is through: the window may have given the keys to another of the app's.)
            DispatchQueue.main.async { MainActor.assumeIsolated { leaveFrontIfEmpty() } }
        }
    }

    private static func leaveFrontIfEmpty() {
        guard !isShown, NSApp.isActive, NSApp.keyWindow == nil, NSApp.modalWindow == nil,
              !NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) else { return }
        NSApp.hide(nil)
    }
}
