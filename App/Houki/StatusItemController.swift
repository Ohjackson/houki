import AppKit
import Observation
import SwiftUI

/// The menu bar item and its popover.
@MainActor
final class StatusItemController: NSObject {
    private let model: AppModel
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()

    init(model: AppModel) {
        self.model = model
        super.init()
        popover.behavior = .transient
        popover.animates = false
        popover.contentViewController = NSHostingController(rootView: PopoverView().environment(model))
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(toggle)
            button.toolTip = "Houki"
            button.setAccessibilityLabel("Houki")
        }
        updateIcon()
    }

    /// Re-renders the icon whenever the model's icon state changes.
    private func updateIcon() {
        let state = withObservationTracking {
            model.iconState
        } onChange: { [weak self] in
            Task { @MainActor in self?.updateIcon() }
        }
        statusItem.button?.image = MenuBarIcon.image(for: state)
    }

    @objc func toggle() {
        if popover.isShown {
            popover.performClose(nil)
        } else if let button = statusItem.button {
            model.refreshIfStale()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}
