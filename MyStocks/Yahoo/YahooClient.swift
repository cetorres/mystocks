import Foundation

enum YahooError: LocalizedError {
    case badURL
    case notFound(String)
    case http(Int)
    case api(String)

    var errorDescription: String? {
        switch self {
        case .badURL: return "Invalid request."
        case .notFound(let symbol): return "\(symbol) wasn't found on Yahoo Finance."
        case .http(let code): return code == 429 ? "Yahoo is rate limiting requests. Try again in a minute." : "Yahoo Finance returned HTTP \(code)."
        case .api(let message): return message
        }
    }

    var isNotFound: Bool {
        if case .notFound = self { return true }
        return false
    }
}

/// Talks to Yahoo Finance's public chart and search endpoints, the same data the yfinance
/// Python library uses. One chart request per symbol returns both the quote and the intraday
/// points for the sparkline.
struct YahooClient: Sendable {
    static let shared = YahooClient()

    private static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    static func quotePageURL(_ symbol: String) -> URL? {
        let encoded = symbol.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? symbol
        return URL(string: "https://finance.yahoo.com/quote/\(encoded)/")
    }

    // MARK: Quote + intraday

    func quote(symbol: String) async throws -> Quote {
        let result = try await chartResult(symbol: symbol, range: .day)
        let meta = result.meta
        let points = result.points
        let price = meta.regularMarketPrice ?? points.last?.close ?? 0
        let previous = meta.previousClose ?? meta.chartPreviousClose ?? price
        return Quote(
            symbol: (meta.symbol ?? symbol).uppercased(),
            name: meta.longName ?? meta.shortName,
            currency: meta.currency ?? "USD",
            exchange: meta.fullExchangeName ?? meta.exchangeName,
            price: price,
            previousClose: previous,
            dayHigh: meta.regularMarketDayHigh,
            dayLow: meta.regularMarketDayLow,
            volume: meta.regularMarketVolume,
            fiftyTwoWeekHigh: meta.fiftyTwoWeekHigh,
            fiftyTwoWeekLow: meta.fiftyTwoWeekLow,
            marketTime: meta.regularMarketTime.map { Date(timeIntervalSince1970: $0) },
            marketState: Self.marketState(meta.currentTradingPeriod, now: Date()),
            sessionDuration: Self.sessionDuration(meta.currentTradingPeriod),
            intraday: points
        )
    }

    // MARK: History for the detail chart

    func chart(symbol: String, range: ChartRange) async throws -> ChartData {
        let result = try await chartResult(symbol: symbol, range: range)
        return ChartData(
            points: result.points,
            referenceClose: result.meta.chartPreviousClose ?? result.meta.previousClose,
            sessionDuration: Self.sessionDuration(result.meta.currentTradingPeriod)
        )
    }

    // MARK: Symbol search

    func search(_ query: String) async throws -> [SearchResult] {
        guard var components = URLComponents(string: "https://query1.finance.yahoo.com/v1/finance/search") else {
            throw YahooError.badURL
        }
        components.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "quotesCount", value: "8"),
            URLQueryItem(name: "newsCount", value: "0"),
            URLQueryItem(name: "listsCount", value: "0"),
        ]
        guard let url = components.url else { throw YahooError.badURL }
        let data = try await get(url, symbol: query)
        let response = try JSONDecoder().decode(YahooSearchResponse.self, from: data)
        return (response.quotes ?? []).compactMap(\.value).filter { !$0.symbol.isEmpty }
    }

    // MARK: Internals

    private struct ParsedChart {
        var meta: YahooChartResponse.Meta
        var points: [PricePoint]
    }

    private func chartResult(symbol: String, range: ChartRange) async throws -> ParsedChart {
        let encoded = symbol.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? symbol
        guard var components = URLComponents(string: "https://query1.finance.yahoo.com/v8/finance/chart/\(encoded)") else {
            throw YahooError.badURL
        }
        components.queryItems = [
            URLQueryItem(name: "range", value: range.yahooRange),
            URLQueryItem(name: "interval", value: range.yahooInterval),
            URLQueryItem(name: "includePrePost", value: "false"),
        ]
        guard let url = components.url else { throw YahooError.badURL }

        let data = try await get(url, symbol: symbol)
        let response = try JSONDecoder().decode(YahooChartResponse.self, from: data)
        if let error = response.chart.error {
            if (error.code ?? "").localizedCaseInsensitiveContains("not found") { throw YahooError.notFound(symbol) }
            throw YahooError.api(error.description ?? error.code ?? "Unknown Yahoo Finance error.")
        }
        guard let result = response.chart.result?.first else { throw YahooError.notFound(symbol) }

        let timestamps = result.timestamp ?? []
        let closes = result.indicators?.quote?.first?.close ?? []
        var points: [PricePoint] = []
        points.reserveCapacity(timestamps.count)
        for (index, timestamp) in timestamps.enumerated() where index < closes.count {
            if let close = closes[index] {
                points.append(PricePoint(date: Date(timeIntervalSince1970: timestamp), close: close))
            }
        }
        return ParsedChart(meta: result.meta, points: points)
    }

    private func get(_ url: URL, symbol: String) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            if http.statusCode == 404 { throw YahooError.notFound(symbol) }
            throw YahooError.http(http.statusCode)
        }
        return data
    }

    private static func marketState(_ periods: YahooChartResponse.TradingPeriods?, now: Date) -> MarketState {
        let t = now.timeIntervalSince1970
        func contains(_ period: YahooChartResponse.Period?) -> Bool {
            guard let start = period?.start, let end = period?.end else { return false }
            return t >= start && t < end
        }
        if contains(periods?.regular) { return .regular }
        if contains(periods?.pre) { return .pre }
        if contains(periods?.post) { return .post }
        return .closed
    }

    private static func sessionDuration(_ periods: YahooChartResponse.TradingPeriods?) -> TimeInterval? {
        guard let start = periods?.regular?.start, let end = periods?.regular?.end, end > start else { return nil }
        return end - start
    }
}
