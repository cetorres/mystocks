import AppKit
import SwiftUI

/// Number and money formatting shared by the menu bar, the panel and the windows.
enum DisplayFormat {
    static func price(_ value: Double, currency: String = "USD") -> String {
        let digits = (abs(value) < 1 && value != 0) ? 4 : 2
        return value.formatted(.currency(code: currency).precision(.fractionLength(digits)))
    }

    static func money(_ value: Double, currency: String = "USD") -> String {
        value.formatted(.currency(code: currency).precision(.fractionLength(2)))
    }

    static func signedMoney(_ value: Double, currency: String = "USD") -> String {
        sign(value) + money(abs(value), currency: currency)
    }

    /// Short money for tight spaces: $87,333 / $129.2K / $1.25M
    static func compactMoney(_ value: Double, currency: String = "USD", signed: Bool = false) -> String {
        let magnitude = abs(value)
        let symbol = currency == "USD" ? "$" : currency + " "
        let body: String
        if magnitude >= 1_000_000 {
            body = symbol + String(format: "%.2fM", magnitude / 1_000_000)
        } else if magnitude >= 10_000 {
            body = symbol + String(format: "%.1fK", magnitude / 1_000)
        } else {
            body = money(magnitude, currency: currency)
        }
        if signed { return sign(value) + body }
        return value < 0 ? "−" + body : body
    }

    static func signedNumber(_ value: Double) -> String {
        sign(value) + String(format: "%.2f", abs(value))
    }

    static func signedPercent(_ value: Double) -> String {
        sign(value) + String(format: "%.2f%%", abs(value))
    }

    static func percent(_ value: Double) -> String {
        String(format: "%.1f%%", value)
    }

    static func shares(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...4)))
    }

    static func compact(_ value: Double) -> String {
        value.formatted(.number.notation(.compactName).precision(.fractionLength(0...1)))
    }

    private static func sign(_ value: Double) -> String {
        if value > 0.0049 { return "+" }
        if value < -0.0049 { return "−" }
        return ""
    }

    /// Parses what people type in a number field: "1,234.50", "$420.12", " 200 ".
    static func parseNumber(_ text: String) -> Double? {
        let cleaned = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "$", with: "")
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: " ", with: "")
        guard !cleaned.isEmpty else { return nil }
        return Double(cleaned)
    }

    static func plain(_ value: Double) -> String {
        value == 0 ? "" : value.formatted(.number.precision(.fractionLength(0...4)).grouping(.never))
    }
}

// MARK: - Colors

extension Color {
    static let gain = Color(nsColor: .systemGreen)
    static let loss = Color(nsColor: .systemRed)

    /// Green when up, red when down, gray when flat.
    static func trend(_ value: Double) -> Color {
        if value > 0.000001 { return .gain }
        if value < -0.000001 { return .loss }
        return .secondary
    }
}
