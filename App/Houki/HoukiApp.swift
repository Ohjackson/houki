import AppKit
import SwiftUI

@main
struct HoukiApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // The menu bar item, popover and windows are managed by AppDelegate.
        Settings { EmptyView() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusController: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        statusController = StatusItemController(model: AppModel.shared)
        // The menu bar icon can be hidden when the menu bar is full, so show the settings
        // window until a project folder is set up.
        if AppModel.shared.config.projectRoots.isEmpty {
            Windows.show(WindowID.settings)
        }
    }

    /// Opening the app again while it is running (Finder, Spotlight, `open`) shows the settings window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Windows.show(WindowID.settings)
        return false
    }
}

enum WindowID {
    static let settings = "settings"
    static let history = "history"
}

/// Opens the settings and history windows. Menu bar apps are not active by default,
/// so the app is activated to bring the window to the front.
@MainActor
enum Windows {
    private static var windows: [String: NSWindow] = [:]

    static func show(_ id: String) {
        let window = windows[id] ?? makeWindow(id)
        windows[id] = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private static func makeWindow(_ id: String) -> NSWindow {
        let model = AppModel.shared
        let window: NSWindow
        switch id {
        case WindowID.history:
            window = NSWindow(contentViewController: NSHostingController(rootView: HistoryView().environment(model)))
            window.title = String(localized: "Houki History")
            window.styleMask.insert(.resizable)
            window.setContentSize(NSSize(width: 760, height: 420))
        default:
            window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView().environment(model)))
            window.title = String(localized: "Houki Settings")
        }
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }
}
