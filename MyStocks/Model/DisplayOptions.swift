import Foundation

// Choices made in Settings and in the panel. AppSettings saves them.

enum MenuBarMode: String, CaseIterable, Identifiable {
    case symbol, portfolioValue, dayGain, iconOnly
    var id: String { rawValue }
    var title: String {
        switch self {
        case .symbol: return "One symbol"
        case .portfolioValue: return "Portfolio value"
        case .dayGain: return "Today's gain"
        case .iconOnly: return "Icon only"
        }
    }
}

/// What the colored pill in each row shows. Click a pill to cycle.
enum PillMode: String, CaseIterable, Identifiable {
    case dayPercent, dayChange, dayGain, totalPercent, totalGain
    var id: String { rawValue }
    var title: String {
        switch self {
        case .dayPercent: return "Today %"
        case .dayChange: return "Today, per share"
        case .dayGain: return "Today, position"
        case .totalPercent: return "Total return %"
        case .totalGain: return "Total return"
        }
    }
    var next: PillMode {
        let all = Self.allCases
        let i = all.firstIndex(of: self) ?? 0
        return all[(i + 1) % all.count]
    }
}

enum SortOrder: String, CaseIterable, Identifiable {
    case custom, symbol, value, dayPercent, totalPercent
    var id: String { rawValue }
    var title: String {
        switch self {
        case .custom: return "Custom order"
        case .symbol: return "Symbol"
        case .value: return "Market value"
        case .dayPercent: return "Today %"
        case .totalPercent: return "Total return %"
        }
    }
}
