import Foundation

struct PricePoint: Identifiable, Equatable, Sendable {
    var date: Date
    var close: Double
    var id: Date { date }
}

enum MarketState: String, Sendable {
    case pre, regular, post, closed

    var label: String {
        switch self {
        case .pre: return "Pre-Market"
        case .regular: return "Market Open"
        case .post: return "After Hours"
        case .closed: return "Market Closed"
        }
    }
}

struct Quote: Equatable, Sendable {
    var symbol: String
    var name: String?
    var currency: String
    var exchange: String?
    var price: Double
    var previousClose: Double
    var dayHigh: Double?
    var dayLow: Double?
    var volume: Double?
    var fiftyTwoWeekHigh: Double?
    var fiftyTwoWeekLow: Double?
    var marketTime: Date?
    var marketState: MarketState
    /// Length of the regular session, used to draw a partial day correctly.
    var sessionDuration: TimeInterval?
    var intraday: [PricePoint]

    var change: Double { price - previousClose }
    var changePercent: Double { previousClose == 0 ? 0 : change / previousClose * 100 }
}

/// Price history for the detail chart.
struct ChartData: Sendable {
    var points: [PricePoint]
    /// Close before the first point of the range (Yahoo's chartPreviousClose).
    var referenceClose: Double?
    var sessionDuration: TimeInterval?
}

enum ChartRange: String, CaseIterable, Identifiable, Sendable {
    case day = "1D"
    case week = "5D"
    case month = "1M"
    case sixMonths = "6M"
    case ytd = "YTD"
    case year = "1Y"
    case fiveYears = "5Y"

    var id: String { rawValue }

    var yahooRange: String {
        switch self {
        case .day: return "1d"
        case .week: return "5d"
        case .month: return "1mo"
        case .sixMonths: return "6mo"
        case .ytd: return "ytd"
        case .year: return "1y"
        case .fiveYears: return "5y"
        }
    }

    var yahooInterval: String {
        switch self {
        case .day: return "5m"
        case .week: return "15m"
        case .month: return "60m"
        case .sixMonths, .ytd, .year: return "1d"
        case .fiveYears: return "1wk"
        }
    }

    /// How long a fetched chart stays fresh.
    var cacheLifetime: TimeInterval {
        switch self {
        case .day: return 60
        case .week: return 300
        default: return 1800
        }
    }

    var changeCaption: String {
        switch self {
        case .day: return "today"
        case .week: return "past 5 days"
        case .month: return "past month"
        case .sixMonths: return "past 6 months"
        case .ytd: return "year to date"
        case .year: return "past year"
        case .fiveYears: return "past 5 years"
        }
    }
}
