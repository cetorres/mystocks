import Foundation

/// Made-up portfolio for demo mode (the "MyStocks Demo" scheme), used for screenshots and for
/// trying the app. Prices and charts are generated from each symbol, so demo mode makes no
/// network requests and never reads or writes your portfolio file. The numbers are not real.
enum DemoData {
    private struct Stock {
        let symbol: String
        let name: String
        let exchange: String
        let kind: String
        /// Made-up last price.
        let close: Double
        /// Made-up change since the previous close, in percent.
        let changePercent: Double
    }

    private static let catalog: [Stock] = [
        Stock(symbol: "MSFT", name: "Microsoft Corporation", exchange: "NASDAQ", kind: "Equity", close: 452.15, changePercent: 2.95),
        Stock(symbol: "AAPL", name: "Apple Inc.", exchange: "NASDAQ", kind: "Equity", close: 231.40, changePercent: 1.12),
        Stock(symbol: "NVDA", name: "NVIDIA Corporation", exchange: "NASDAQ", kind: "Equity", close: 138.60, changePercent: 3.48),
        Stock(symbol: "GOOGL", name: "Alphabet Inc.", exchange: "NASDAQ", kind: "Equity", close: 176.30, changePercent: -0.64),
        Stock(symbol: "AMZN", name: "Amazon.com, Inc.", exchange: "NASDAQ", kind: "Equity", close: 198.20, changePercent: 0.87),
        Stock(symbol: "META", name: "Meta Platforms, Inc.", exchange: "NASDAQ", kind: "Equity", close: 562.80, changePercent: 1.35),
        Stock(symbol: "TSLA", name: "Tesla, Inc.", exchange: "NASDAQ", kind: "Equity", close: 248.90, changePercent: -2.21),
        Stock(symbol: "COST", name: "Costco Wholesale Corporation", exchange: "NASDAQ", kind: "Equity", close: 905.40, changePercent: 0.42),
        Stock(symbol: "VOO", name: "Vanguard S&P 500 ETF", exchange: "NYSE Arca", kind: "ETF", close: 528.70, changePercent: 0.96),
        Stock(symbol: "AMD", name: "Advanced Micro Devices, Inc.", exchange: "NASDAQ", kind: "Equity", close: 142.10, changePercent: -1.18),
        Stock(symbol: "NFLX", name: "Netflix, Inc.", exchange: "NASDAQ", kind: "Equity", close: 712.50, changePercent: 0.55),
        Stock(symbol: "QQQ", name: "Invesco QQQ Trust", exchange: "NASDAQ", kind: "ETF", close: 488.30, changePercent: 1.21),
        Stock(symbol: "BTC-USD", name: "Bitcoin USD", exchange: "CCC", kind: "Cryptocurrency", close: 67250.00, changePercent: 1.80),
    ]

    /// The demo portfolio: eight positions and two watch only symbols "from the Stocks app".
    static let holdings: [Holding] = [
        Holding(symbol: "MSFT", shares: 40, averageCost: 318.40),
        Holding(symbol: "AAPL", shares: 60, averageCost: 172.50, note: "Long term"),
        Holding(symbol: "NVDA", shares: 120, averageCost: 48.20),
        Holding(symbol: "GOOGL", shares: 35, averageCost: 141.10),
        Holding(symbol: "AMZN", shares: 25, averageCost: 152.30),
        Holding(symbol: "VOO", shares: 18, averageCost: 410.00),
        Holding(symbol: "TSLA", shares: 12, averageCost: 265.00),
        Holding(symbol: "COST", shares: 6, averageCost: 620.00),
        Holding(symbol: "AMD", source: .stocksApp),
        Holding(symbol: "NFLX", source: .stocksApp),
    ]

    // MARK: Quotes and charts

    static func quote(for symbol: String) -> Quote {
        let stock = info(for: symbol)
        let previous = stock.close / (1 + stock.changePercent / 100)
        let closes = path(symbol, salt: 11, count: 79, from: previous, to: stock.close, wiggle: 0.0018)
        let start = sessionStart
        let points = closes.enumerated().map { index, close in
            PricePoint(date: start.addingTimeInterval(TimeInterval(index * 300)), close: close)
        }
        return Quote(
            symbol: symbol,
            name: stock.name,
            currency: "USD",
            exchange: stock.exchange,
            price: stock.close,
            previousClose: previous,
            dayHigh: closes.max(),
            dayLow: closes.min(),
            volume: seeded(symbol, salt: 7, in: 2_000_000...90_000_000).rounded(),
            fiftyTwoWeekHigh: stock.close * (1 + seeded(symbol, salt: 3, in: 0.04...0.25)),
            fiftyTwoWeekLow: stock.close * (1 - seeded(symbol, salt: 4, in: 0.20...0.45)),
            marketTime: points.last?.date,
            marketState: .regular,
            sessionDuration: 6.5 * 3600,
            intraday: points
        )
    }

    static func chart(for symbol: String, range: ChartRange) -> ChartData {
        let current = quote(for: symbol)
        guard range != .day else {
            return ChartData(points: current.intraday, referenceClose: current.previousClose, sessionDuration: current.sessionDuration)
        }
        let shape = RangeShape(range)
        let salt = UInt64(20 + (ChartRange.allCases.firstIndex(of: range) ?? 0))
        let start = current.price / (1 + seeded(symbol, salt: salt, in: shape.totalReturn))
        let closes = path(symbol, salt: salt + 100, count: shape.count, from: start, to: current.price, wiggle: shape.wiggle)
        let now = Date()
        let step = shape.span / Double(shape.count - 1)
        let points = closes.enumerated().map { index, close in
            PricePoint(date: now.addingTimeInterval(-shape.span + step * Double(index)), close: close)
        }
        return ChartData(points: points, referenceClose: closes.first, sessionDuration: nil)
    }

    static func search(_ text: String) -> [SearchResult] {
        let query = text.lowercased()
        return catalog
            .filter { $0.symbol.lowercased().hasPrefix(query) || $0.name.lowercased().contains(query) }
            .map { SearchResult(symbol: $0.symbol, shortname: $0.name, longname: $0.name, exchDisp: $0.exchange, typeDisp: $0.kind) }
    }

    // MARK: Generation

    /// How many points a range has, how long it spans, and how far it can move.
    private struct RangeShape {
        let count: Int
        let span: TimeInterval
        let totalReturn: ClosedRange<Double>
        let wiggle: Double

        init(_ range: ChartRange) {
            let day: TimeInterval = 86_400
            switch range {
            case .day, .week:
                count = 130
                span = 5 * day
                totalReturn = -0.04...0.06
                wiggle = 0.004
            case .month:
                count = 154
                span = 30 * day
                totalReturn = -0.08...0.12
                wiggle = 0.006
            case .sixMonths:
                count = 126
                span = 182 * day
                totalReturn = -0.15...0.30
                wiggle = 0.012
            case .ytd:
                let dayOfYear = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 1
                count = max(20, dayOfYear * 5 / 7)
                span = Double(dayOfYear) * day
                totalReturn = -0.15...0.35
                wiggle = 0.012
            case .year:
                count = 252
                span = 365 * day
                totalReturn = -0.25...0.60
                wiggle = 0.012
            case .fiveYears:
                count = 260
                span = 5 * 365 * day
                totalReturn = -0.30...2.50
                wiggle = 0.02
            }
        }
    }

    private static func info(for symbol: String) -> Stock {
        if let stock = catalog.first(where: { $0.symbol == symbol }) { return stock }
        let close = (seeded(symbol, salt: 1, in: 20...400) * 100).rounded() / 100
        return Stock(symbol: symbol, name: "\(symbol) (demo)", exchange: "Demo", kind: "Equity",
                     close: close, changePercent: seeded(symbol, salt: 2, in: -3...3))
    }

    /// Today's 9:30 AM in New York, when the made-up trading day starts.
    private static var sessionStart: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        let today = calendar.startOfDay(for: Date())
        return calendar.date(bySettingHour: 9, minute: 30, second: 0, of: today) ?? today
    }

    /// A random walk from `start` to `end` (a Brownian bridge), the same for a symbol every time.
    private static func path(_ symbol: String, salt: UInt64, count: Int, from start: Double, to end: Double, wiggle: Double) -> [Double] {
        var generator = SeededGenerator(seed: seed(symbol) &+ salt &* 0x9E37_79B9_7F4A_7C15)
        var walk: [Double] = [0]
        for _ in 1..<max(count, 2) {
            walk.append(walk[walk.count - 1] + Double.random(in: -1...1, using: &generator))
        }
        let last = walk[walk.count - 1]
        let steps = Double(walk.count - 1)
        return walk.indices.map { index in
            let t = Double(index) / steps
            let base = start + (end - start) * t
            return base * (1 + (walk[index] - last * t) * wiggle)
        }
    }

    private static func seeded(_ symbol: String, salt: UInt64, in range: ClosedRange<Double>) -> Double {
        var generator = SeededGenerator(seed: seed(symbol) &+ salt &* 0x9E37_79B9_7F4A_7C15)
        return Double.random(in: range, using: &generator)
    }

    /// FNV-1a, so a symbol gives the same made-up numbers on every launch.
    private static func seed(_ symbol: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in symbol.utf8 {
            hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01b3
        }
        return hash
    }
}

/// SplitMix64: small, fast and repeatable for a given seed.
private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
