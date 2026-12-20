import AppKit
import SwiftUI

/// What sits in the menu bar, e.g. "MSFT 452.15 ▲2.95%".
///
/// The menu bar turns SwiftUI labels into template images, which drops any color. Rendering the
/// title into a non-template image keeps the green and red.
struct MenuBarLabel: View {
    let store: PortfolioStore
    let settings: AppSettings

    // Arrow icon shown before the amount ("Show an up or down arrow" in Settings).
    // Tweak these to change how it looks in the menu bar.
    /// Size of the arrow in points (the menu bar text is 13 pt).
    static let trendIconPointSize: CGFloat = 13
    /// Weight of the arrow: .regular, .medium, .semibold, .bold, .heavy...
    static let trendIconWeight: Font.Weight = .bold
    /// Nudges the arrow up (positive) or down (negative), in points, from centered on the text.
    static let trendIconYOffset: CGFloat = -1
    /// Space between the arrow and the amount, in points.
    static let trendIconSpacing: CGFloat = 1

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if let title = MenuBarTitle.make(store: store, settings: settings) {
            Image(nsImage: image(for: title))
                .accessibilityLabel(title.accessibilityText)
        } else {
            Image(systemName: "chart.line.uptrend.xyaxis")
                .accessibilityLabel("MyStocks")
        }
    }

    private func image(for title: MenuBarTitle) -> NSImage {
        let renderer = ImageRenderer(content: titleView(title).environment(\.colorScheme, colorScheme))
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
        let image = renderer.nsImage ?? NSImage()
        image.isTemplate = false
        return image
    }

    private func titleView(_ title: MenuBarTitle) -> some View {
        HStack(alignment: .center, spacing: 0) {
            ForEach(Array(title.parts.enumerated()), id: \.offset) { _, part in
                partView(part)
            }
        }
        .fixedSize()
        .font(Font(NSFont.menuBarFont(ofSize: 0)).monospacedDigit())
    }

    @ViewBuilder
    private func partView(_ part: MenuBarTitle.Part) -> some View {
        switch part {
        case .symbol(let symbol):
            Text(symbol)
                .fontWeight(.semibold)
                .foregroundStyle(Color.primary)
                .padding(.trailing, 5)
        case .arrow(let value, let colored):
            Image(systemName: value > 0 ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                .font(.system(size: Self.trendIconPointSize, weight: Self.trendIconWeight))
                .foregroundStyle(colored ? Color.trend(value) : Color.primary)
                .offset(y: -Self.trendIconYOffset)
                .padding(.trailing, Self.trendIconSpacing)
        case .text(let text, let trend):
            Text(text)
                .foregroundStyle(trend.map { Color.trend($0) } ?? Color.primary)
        }
    }
}

/// The menu bar title broken into parts, built from the store and settings.
@MainActor
struct MenuBarTitle {
    enum Part {
        case symbol(String)
        case arrow(Double, colored: Bool)
        /// `trend` colors the text green or red; nil keeps the normal menu bar color.
        case text(String, trend: Double?)
    }

    var parts: [Part] = []
    var accessibilityText = ""

    /// Nil means "show the plain icon" (icon only mode, or nothing to show yet).
    static func make(store: PortfolioStore, settings: AppSettings) -> MenuBarTitle? {
        var title = MenuBarTitle()
        let colored = settings.colorMenuBar

        func trend(_ value: Double) -> Double? { colored ? value : nil }
        func addArrow(_ value: Double) {
            guard settings.showTrendIcon, abs(value) > 0.000001 else { return }
            title.parts.append(.arrow(value, colored: colored))
        }
        /// With the arrow icon on, the direction is already shown, so the change uses a +/− sign;
        /// with it off, a ▲/▼ glyph carries the direction.
        func changeText(percent: Double, change: Double) -> String {
            if settings.showTrendIcon { return DisplayFormat.signedPercent(percent) }
            return arrowGlyph(change) + String(format: "%.2f%%", abs(percent))
        }

        switch settings.menuBarMode {
        case .iconOnly:
            return nil

        case .portfolioValue, .dayGain:
            let totals = store.totals
            guard totals.positions > 0 else { return nil }
            addArrow(totals.dayGain)
            if settings.menuBarMode == .portfolioValue {
                let value = totals.marketValue.formatted(.currency(code: "USD").precision(.fractionLength(0)))
                title.parts.append(.text(value, trend: nil))
                if settings.showChangeInMenuBar {
                    let change = " " + changeText(percent: totals.dayGainPercent, change: totals.dayGain)
                    title.parts.append(.text(change, trend: trend(totals.dayGain)))
                }
            } else {
                title.parts.append(.text(DisplayFormat.compactMoney(totals.dayGain, signed: true), trend: trend(totals.dayGain)))
                if settings.showChangeInMenuBar {
                    title.parts.append(.text(" (\(DisplayFormat.signedPercent(totals.dayGainPercent)))", trend: trend(totals.dayGain)))
                }
            }
            title.accessibilityText = "Portfolio \(DisplayFormat.money(totals.marketValue)), today \(DisplayFormat.signedMoney(totals.dayGain))"

        case .symbol:
            guard let holding = store.menuBarHolding else { return nil }
            guard let quote = store.quotes[holding.symbol] else {
                // Still loading: show the symbol so the item isn't just a dash.
                title.parts = [.symbol(holding.symbol), .text("—", trend: nil)]
                title.accessibilityText = "\(holding.symbol), loading"
                return title
            }
            if settings.showSymbolInMenuBar {
                title.parts.append(.symbol(holding.symbol))
            }
            addArrow(quote.change)
            title.parts.append(.text(String(format: "%.2f", quote.price), trend: nil))
            if settings.showChangeInMenuBar {
                let change = " " + changeText(percent: quote.changePercent, change: quote.change)
                title.parts.append(.text(change, trend: trend(quote.change)))
            }
            title.accessibilityText = "\(holding.symbol) \(DisplayFormat.price(quote.price, currency: quote.currency)), \(DisplayFormat.signedPercent(quote.changePercent)) today"
        }
        return title
    }

    private static func arrowGlyph(_ value: Double) -> String {
        if value > 0.000001 { return "▲" }
        if value < -0.000001 { return "▼" }
        return ""
    }
}
