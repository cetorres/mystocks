import AppKit

/// Demo mode only. Tells Design/Screenshots/capture.swift where the menu bar item is, so the
/// script doesn't need Accessibility permission to find it.
///
/// The script posts `requestName` as a distributed notification. The app answers with
/// `replyName`, whose object is the item's frame as "x,y,width,height" in global screen points
/// with a top-left origin, the same coordinates CGWindowList uses. Nothing else is shared.
@MainActor
final class CaptureHelper {
    static let requestName = Notification.Name("com.cetorres.MyStocks.capture.request")
    static let replyName = Notification.Name("com.cetorres.MyStocks.capture.itemFrame")

    private var observer: NSObjectProtocol?

    func start() {
        guard observer == nil else { return }
        observer = DistributedNotificationCenter.default().addObserver(
            forName: Self.requestName, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in CaptureHelper.reply() }
        }
    }

    private static func reply() {
        guard let frame = statusItemFrame() else {
            Log.store.error("Capture request: menu bar item window not found")
            return
        }
        // Cocoa screen coordinates start at the bottom left of the primary screen. Flip them to a
        // top-left origin.
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let values = [frame.minX, primaryHeight - frame.maxY, frame.width, frame.height]
        let text = values.map { String(Int($0.rounded())) }.joined(separator: ",")
        DistributedNotificationCenter.default().postNotificationName(
            replyName, object: text, userInfo: nil, deliverImmediately: true
        )
    }

    /// AppKit keeps the menu bar item in a window of its own, NSStatusBarWindow.
    private static func statusItemFrame() -> CGRect? {
        let window = NSApp.windows.first { $0.className.contains("NSStatusBarWindow") && $0.frame.width > 2 }
        return window?.frame
    }
}
