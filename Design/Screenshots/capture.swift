#!/usr/bin/env swift
// Captures the MyStocks menu bar item and its open panel, and nothing else, into one PNG.
//
// The panel and the menu bar item are captured on their own and placed on a clean background
// with a plain menu bar strip, at their real positions. Other menu bar items, the clock, and
// the desktop never appear.
//
// Usage, from the repository root, with MyStocks running from the "MyStocks Demo" scheme
// (made-up data):
//
//   swift Design/Screenshots/capture.swift [output.png] [delay in seconds]
//
// Then click the MyStocks item in the menu bar before the countdown ends. The default output is
// Design/Screenshots/panel.png, and the default delay is 5 seconds.
//
// The terminal app you run it from needs Screen & System Audio Recording permission (System
// Settings › Privacy & Security). Quit and reopen the terminal app after turning it on.
//
// In demo mode MyStocks tells the script where its menu bar item is, through a distributed
// notification (see MyStocks/Support/CaptureHelper.swift), so no Accessibility permission is
// needed. When MyStocks isn't in demo mode, the script falls back to the accessibility interface
// (which needs Accessibility permission for the terminal app) and then to the window under the
// pointer.
//
// If the menu bar item can't be found, a report of what's on screen is saved next to the
// output as capture-debug.txt.

import ApplicationServices
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let arguments = CommandLine.arguments
let outputPath = arguments.count > 1 ? arguments[1] : "Design/Screenshots/panel.png"
let delay = arguments.count > 2 ? max(0, Int(arguments[2]) ?? 5) : 5
let appName = "MyStocks"
let outputURL = URL(fileURLWithPath: outputPath)
let debugURL = outputURL.deletingLastPathComponent().appendingPathComponent("capture-debug.txt")

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    exit(1)
}

/// The app macOS checks permissions for: the terminal running this script.
let terminalName: String = {
    switch ProcessInfo.processInfo.environment["TERM_PROGRAM"] {
    case "Apple_Terminal"?: return "Terminal"
    case "iTerm.app"?: return "iTerm"
    case "vscode"?: return "Visual Studio Code"
    case "WarpTerminal"?: return "Warp"
    case "ghostty"?: return "Ghostty"
    case let other?: return other
    case nil: return "your terminal app"
    }
}()

// MARK: - Windows

struct Window: CustomStringConvertible {
    let id: CGWindowID
    let owner: String
    let pid: pid_t
    let name: String
    let layer: Int
    let bounds: CGRect   // points, top-left origin, global screen coordinates

    var description: String {
        let b = bounds
        return "window \(id)  owner \"\(owner)\" (pid \(pid))  name \"\(name)\"  layer \(layer)  "
            + "x \(Int(b.minX)) y \(Int(b.minY)) w \(Int(b.width)) h \(Int(b.height))"
    }
}

func onScreenWindows() -> [Window] {
    let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
    return list.compactMap { info in
        guard let number = info[kCGWindowNumber as String] as? Int,
              let boundsInfo = info[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: boundsInfo as CFDictionary),
              bounds.width > 2, bounds.height > 2
        else { return nil }
        return Window(
            id: CGWindowID(number),
            owner: info[kCGWindowOwnerName as String] as? String ?? "",
            pid: pid_t(info[kCGWindowOwnerPID as String] as? Int ?? 0),
            name: info[kCGWindowName as String] as? String ?? "",
            layer: info[kCGWindowLayer as String] as? Int ?? 0,
            bounds: bounds
        )
    }
}

/// The frame of the app's menu bar item, from the accessibility interface. Needs Accessibility
/// permission for the terminal app. Returns nil without it.
func accessibilityItemFrame(pid: pid_t) -> CGRect? {
    guard pid > 0, AXIsProcessTrusted() else { return nil }
    let app = AXUIElementCreateApplication(pid)

    var barValue: CFTypeRef?
    guard AXUIElementCopyAttributeValue(app, "AXExtrasMenuBar" as CFString, &barValue) == .success,
          let barValue, CFGetTypeID(barValue) == AXUIElementGetTypeID()
    else { return nil }
    let bar = barValue as! AXUIElement

    var childrenValue: CFTypeRef?
    guard AXUIElementCopyAttributeValue(bar, kAXChildrenAttribute as CFString, &childrenValue) == .success,
          let children = childrenValue as? [AXUIElement], let element = children.first
    else { return nil }

    var positionValue: CFTypeRef?
    var sizeValue: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &positionValue) == .success,
          AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeValue) == .success,
          let positionValue, let sizeValue,
          CFGetTypeID(positionValue) == AXValueGetTypeID(), CFGetTypeID(sizeValue) == AXValueGetTypeID()
    else { return nil }

    var position = CGPoint.zero
    var size = CGSize.zero
    AXValueGetValue(positionValue as! AXValue, .cgPoint, &position)
    AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
    let frame = CGRect(origin: position, size: size)
    return frame.width > 2 && frame.height > 2 ? frame : nil
}

/// Asks MyStocks where its menu bar item is. Only MyStocks in demo mode answers (see
/// MyStocks/Support/CaptureHelper.swift). Needs no permission.
func appReportedItemFrame(timeout: TimeInterval = 1.5) -> CGRect? {
    final class Reply: @unchecked Sendable { var frame: CGRect? }
    let reply = Reply()
    let center = DistributedNotificationCenter.default()
    let observer = center.addObserver(
        forName: Notification.Name("com.cetorres.MyStocks.capture.itemFrame"), object: nil, queue: nil
    ) { note in
        guard let text = note.object as? String else { return }
        let values = text.split(separator: ",").compactMap { Double($0) }
        guard values.count == 4 else { return }
        reply.frame = CGRect(x: values[0], y: values[1], width: values[2], height: values[3])
    }
    defer { center.removeObserver(observer) }

    center.postNotificationName(
        Notification.Name("com.cetorres.MyStocks.capture.request"),
        object: nil, userInfo: nil, deliverImmediately: true
    )
    let deadline = Date().addingTimeInterval(timeout)
    while reply.frame == nil, Date() < deadline {
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
    }
    return reply.frame
}

// MARK: - Capturing

func runScreencapture(_ captureArguments: [String], to url: URL, what: String) -> CGImage {
    try? FileManager.default.removeItem(at: url)
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    process.arguments = ["-x"] + captureArguments + [url.path]   // -x: no sound
    do {
        try process.run()
        process.waitUntilExit()
    } catch {
        fail("couldn't run screencapture: \(error.localizedDescription)")
    }
    guard process.terminationStatus == 0,
          let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else {
        if CGPreflightScreenCaptureAccess() { fail("screencapture couldn't capture \(what).") }
        fail("screencapture failed. Give \(terminalName) Screen Recording permission, quit and reopen it, and try again.")
    }
    return image
}

/// One window by itself, with transparent corners and no shadow.
func captureWindow(_ window: Window, to url: URL) -> CGImage {
    runScreencapture(["-o", "-l", String(window.id)], to: url, what: "window \(window.id) (\(window.owner) \"\(window.name)\")")
}

/// A rectangle of the screen, including whatever is behind it.
func captureRegion(_ rect: CGRect, to url: URL) -> CGImage {
    let r = rect.integral
    return runScreencapture(["-R", "\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))"], to: url,
                            what: "the screen region \(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))")
}

// MARK: - Drawing helpers

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: a)
}

/// Draws an image into a context whose coordinates are flipped to a top-left origin.
func draw(_ image: CGImage, in rect: CGRect, on context: CGContext) {
    context.saveGState()
    context.translateBy(x: rect.minX, y: rect.maxY)
    context.scaleBy(x: 1, y: -1)
    context.draw(image, in: CGRect(origin: .zero, size: rect.size))
    context.restoreGState()
}

/// Average color of an image's leftmost pixel columns, used to match a region capture's background.
func edgeColor(of image: CGImage) -> CGColor? {
    guard let edge = image.cropping(to: CGRect(x: 0, y: 0, width: min(3, image.width), height: image.height)),
          let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
          let data = context.data
    else { return nil }
    context.interpolationQuality = .high
    context.draw(edge, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    let pixel = data.bindMemory(to: UInt8.self, capacity: 4)
    let alpha = CGFloat(pixel[3]) / 255
    guard alpha > 0 else { return nil }
    return color(CGFloat(pixel[0]) / 255 / alpha, CGFloat(pixel[1]) / 255 / alpha, CGFloat(pixel[2]) / 255 / alpha)
}

// MARK: - Permissions

// Also asks macOS to show its permission prompt, or to list the app in System Settings.
if !CGPreflightScreenCaptureAccess() {
    _ = CGRequestScreenCaptureAccess()
    print("""
    Note: \(terminalName) doesn't seem to have Screen Recording permission, so the capture may fail.
    Turn it on in System Settings › Privacy & Security › Screen & System Audio Recording, then quit and \
    reopen \(terminalName).

    """)
}

// MARK: - Wait for the panel

print("Click the \(appName) item in the menu bar so its panel is open.")
for remaining in stride(from: delay, to: 0, by: -1) {
    print("  capturing in \(remaining)…")
    Thread.sleep(forTimeInterval: 1)
}

let pointer = CGEvent(source: nil)?.location ?? .zero   // global, top-left origin
let windows = onScreenWindows()

guard let panel = windows
    .filter({ $0.owner == appName && $0.bounds.height > 100 })
    .max(by: { $0.bounds.height < $1.bounds.height })
else { fail("the panel isn't open. Run the script again and click the \(appName) item before the countdown ends.") }

// MARK: - Find the menu bar item

/// Short windows above the panel, on the same display. On recent macOS versions menu bar items
/// can be owned by the system rather than the app, so every owner is considered.
let menuBarWindows = windows.filter {
    $0.id != panel.id
        && $0.layer < 1000              // leaves out the mouse cursor and other overlays
        && $0.name != "Cursor"
        && $0.bounds.height <= 60
        && $0.bounds.width <= 600
        && $0.bounds.minY < panel.bounds.minY
        && $0.bounds.minY >= panel.bounds.minY - 80
        && abs($0.bounds.midX - panel.bounds.midX) < 1200
}
func closestToPanel(_ a: Window, _ b: Window) -> Bool {
    abs(a.bounds.midX - panel.bounds.midX) < abs(b.bounds.midX - panel.bounds.midX)
}
func smallest(_ a: Window, _ b: Window) -> Bool {
    a.bounds.width * a.bounds.height < b.bounds.width * b.bounds.height
}
func nearlyEqual(_ a: CGRect, _ b: CGRect) -> Bool {
    abs(a.minX - b.minX) <= 3 && abs(a.minY - b.minY) <= 3 && abs(a.width - b.width) <= 6 && abs(a.height - b.height) <= 6
}

/// A frame is believable if it sits in the menu bar right above the panel.
func isPlausibleItemFrame(_ frame: CGRect) -> Bool {
    frame.width > 2 && frame.width <= 600 && frame.height > 2 && frame.height <= 60
        && frame.maxY <= panel.bounds.minY + 10
        && frame.minY >= panel.bounds.minY - 80
        && abs(frame.midX - panel.bounds.midX) < 1200
}

var appFrame = appReportedItemFrame()
if let frame = appFrame, !isPlausibleItemFrame(frame) {
    print("Note: \(appName) reported its menu bar item at \(frame), which isn't above the panel. Ignoring it.")
    appFrame = nil
}
let axFrame = appFrame == nil ? accessibilityItemFrame(pid: panel.pid) : nil
let knownFrame = appFrame ?? axFrame
let knownHow = appFrame != nil ? "reported by \(appName)" : "from accessibility"

enum ItemSource {
    case window(Window, how: String)
    case region(CGRect)
}

let itemSource: ItemSource
if let owned = menuBarWindows.filter({ $0.owner == appName }).min(by: closestToPanel) {
    itemSource = .window(owned, how: "owned by \(appName)")
} else if let named = menuBarWindows.filter({ $0.name.localizedCaseInsensitiveContains(appName) }).min(by: closestToPanel) {
    itemSource = .window(named, how: "named after \(appName)")
} else if let knownFrame,
          let matching = windows.filter({ $0.layer < 1000 && nearlyEqual($0.bounds, knownFrame) }).min(by: smallest) {
    itemSource = .window(matching, how: "matched to the frame \(knownHow)")
} else if let knownFrame {
    itemSource = .region(knownFrame)
} else if let underPointer = menuBarWindows
    .filter({ $0.bounds.insetBy(dx: -2, dy: -2).contains(pointer) })
    .min(by: smallest) {
    itemSource = .window(underPointer, how: "under the pointer")
} else {
    var report = ["MyStocks capture report", ""]
    report.append("pointer: x \(Int(pointer.x)) y \(Int(pointer.y))")
    report.append("accessibility permission for \(terminalName): \(AXIsProcessTrusted() ? "yes" : "no")")
    report.append("frame reported by \(appName): \(appFrame.map { "\($0)" } ?? "none (run the MyStocks Demo scheme)")")
    report.append("accessibility item frame: \(axFrame.map { "\($0)" } ?? "none")")
    report.append("panel: \(panel)")
    report.append("")
    report.append("\(appName) windows:")
    report += windows.filter { $0.owner == appName }.map { "  \($0)" }
    report.append("")
    report.append("windows near the top of the panel's display (any owner):")
    report += windows
        .filter { $0.bounds.minY < panel.bounds.minY + 10 && abs($0.bounds.midX - panel.bounds.midX) < 2000 }
        .sorted { $0.bounds.minX < $1.bounds.minX }
        .map { "  \($0)" }
    let text = report.joined(separator: "\n") + "\n"
    try? FileManager.default.createDirectory(at: debugURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? text.write(to: debugURL, atomically: true, encoding: .utf8)
    print("\n" + text)
    fail("""
    couldn't find the \(appName) menu bar item. A report was saved to \(debugURL.path).
    Run \(appName) from the "MyStocks Demo" scheme, which tells the script where the item is, and try again.
    """)
}

let temporary = FileManager.default.temporaryDirectory
let itemFrame: CGRect
let itemImage: CGImage
var itemBackground: CGColor? = nil

switch itemSource {
case .window(let window, let how):
    print("Menu bar item: \(window), \(how)")
    itemFrame = window.bounds
    itemImage = captureWindow(window, to: temporary.appendingPathComponent("mystocks-item.png"))
case .region(let frame):
    // No separate window to capture. Take that exact rectangle of the menu bar, and match the
    // strip's color to what's behind it.
    print("Menu bar item: region x \(Int(frame.minX)) y \(Int(frame.minY)) w \(Int(frame.width)) h \(Int(frame.height)), \(knownHow)")
    itemFrame = frame
    itemImage = captureRegion(frame, to: temporary.appendingPathComponent("mystocks-item.png"))
    itemBackground = edgeColor(of: itemImage)
}
print("Panel: \(panel)")
let panelImage = captureWindow(panel, to: temporary.appendingPathComponent("mystocks-panel.png"))
try? FileManager.default.removeItem(at: debugURL)

// MARK: - Compose

let scale = CGFloat(panelImage.width) / panel.bounds.width   // 2 on Retina displays
let isDark = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"

let padding: CGFloat = 40
let menuBarTop = itemFrame.minY
let menuBarHeight = max(itemFrame.height, 24)
let content = itemFrame.union(panel.bounds)
let canvas = CGRect(
    x: content.minX - padding,
    y: menuBarTop,
    width: content.width + padding * 2,
    height: content.maxY - menuBarTop + padding
)
func local(_ rect: CGRect) -> CGRect {
    rect.offsetBy(dx: -canvas.minX, dy: -canvas.minY)
}

let pixelWidth = Int((canvas.width * scale).rounded())
let pixelHeight = Int((canvas.height * scale).rounded())
guard let space = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
        data: nil, width: pixelWidth, height: pixelHeight, bitsPerComponent: 8, bytesPerRow: 0,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
else { fail("couldn't create an image context") }

context.scaleBy(x: scale, y: scale)
context.translateBy(x: 0, y: canvas.height)
context.scaleBy(x: 1, y: -1)   // from here on, points with a top-left origin

// Background
let backgroundColors = isDark
    ? [color(0.15, 0.18, 0.28), color(0.07, 0.08, 0.13)]
    : [color(0.80, 0.86, 0.95), color(0.94, 0.95, 0.98)]
if let gradient = CGGradient(colorsSpace: space, colors: backgroundColors as CFArray, locations: [0, 1]) {
    context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: canvas.height), options: [])
}

// Menu bar strip with only the MyStocks item in it
let stripColor = itemBackground ?? (isDark ? color(0.09, 0.10, 0.13, 0.82) : color(1, 1, 1, 0.78))
context.setFillColor(stripColor)
context.fill(CGRect(x: 0, y: 0, width: canvas.width, height: menuBarHeight))
context.setFillColor(isDark ? color(1, 1, 1, 0.06) : color(0, 0, 0, 0.08))
context.fill(CGRect(x: 0, y: menuBarHeight - 0.5, width: canvas.width, height: 0.5))
draw(itemImage, in: local(itemFrame), on: context)

// Panel with a soft shadow. Shadow offsets are in pixels, with y pointing up.
context.saveGState()
context.setShadow(
    offset: CGSize(width: 0, height: -10 * scale),
    blur: 30 * scale,
    color: color(0, 0, 0, isDark ? 0.55 : 0.28)
)
draw(panelImage, in: local(panel.bounds), on: context)
context.restoreGState()

// MARK: - Save

guard let result = context.makeImage() else { fail("couldn't render the image") }
try? FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
guard let destination = CGImageDestinationCreateWithURL(outputURL as CFURL, UTType.png.identifier as CFString, 1, nil) else {
    fail("couldn't write \(outputPath)")
}
let dpi = 72 * scale
let properties: [String: Any] = [
    kCGImagePropertyDPIWidth as String: dpi,
    kCGImagePropertyDPIHeight as String: dpi,
]
CGImageDestinationAddImage(destination, result, properties as CFDictionary)
guard CGImageDestinationFinalize(destination) else { fail("couldn't write \(outputPath)") }

print("Saved \(outputPath) (\(pixelWidth) × \(pixelHeight) px, \(isDark ? "dark" : "light") appearance)")
