import AppKit
import SwiftUI

/// Opens Add Stock in its own window. A menu bar panel is too small and too fixed in size for
/// a search and a form.
@MainActor
final class AddStockWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?

    func show(store: PortfolioStore) {
        if let window {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            return
        }

        let content = AddStockView(onClose: { [weak self] in self?.window?.close() })
            .environment(store)
        let hosting = NSHostingController(rootView: content)
        hosting.sizingOptions = [.preferredContentSize]

        let window = NSWindow(contentViewController: hosting)
        window.title = "Add Stock"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(NSSize(width: AddStockView.size.width, height: AddStockView.size.height))
        window.center()
        self.window = window

        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: NSWindowDelegate

    /// Each time the window opens it starts over with an empty search.
    func windowWillClose(_ notification: Notification) {
        window?.delegate = nil
        window = nil
    }
}
