import Foundation

// Response shapes for the Yahoo Finance endpoints. Every field is optional where Yahoo leaves
// it out for some symbols, so one odd value never fails a whole response.

/// The v8 chart endpoint: quote details in `meta`, prices in `indicators`.
struct YahooChartResponse: Decodable {
    struct Chart: Decodable {
        let result: [Result]?
        let error: APIError?
    }

    struct APIError: Decodable {
        let code: String?
        let description: String?
    }

    struct Result: Decodable {
        let meta: Meta
        let timestamp: [Double]?
        let indicators: Indicators?
    }

    struct Meta: Decodable {
        let currency: String?
        let symbol: String?
        let exchangeName: String?
        let fullExchangeName: String?
        let regularMarketTime: Double?
        let regularMarketPrice: Double?
        let regularMarketDayHigh: Double?
        let regularMarketDayLow: Double?
        let regularMarketVolume: Double?
        let fiftyTwoWeekHigh: Double?
        let fiftyTwoWeekLow: Double?
        let longName: String?
        let shortName: String?
        let chartPreviousClose: Double?
        let previousClose: Double?
        let currentTradingPeriod: TradingPeriods?
    }

    struct TradingPeriods: Decodable {
        let pre: Period?
        let regular: Period?
        let post: Period?
    }

    struct Period: Decodable {
        let start: Double?
        let end: Double?
    }

    struct Indicators: Decodable {
        let quote: [Series]?
    }

    struct Series: Decodable {
        let close: [Double?]?
    }

    let chart: Chart
}

/// The v1 search endpoint.
struct YahooSearchResponse: Decodable {
    let quotes: [Lossy<SearchResult>]?
}

/// Decodes an element if it can and skips it otherwise, so one odd entry doesn't fail the list.
struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}

/// One match from the search endpoint.
struct SearchResult: Identifiable, Hashable, Decodable, Sendable {
    let symbol: String
    let shortname: String?
    let longname: String?
    let exchDisp: String?
    let typeDisp: String?

    var id: String { symbol }
    var displayName: String { longname ?? shortname ?? symbol }
}
