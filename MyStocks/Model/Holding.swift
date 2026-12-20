import Foundation

/// One row in the portfolio. A row with zero shares is a "watch only" symbol.
struct Holding: Codable, Identifiable, Hashable, Sendable {
    enum Source: String, Codable, Sendable {
        /// Added by you in MyStocks.
        case manual
        /// Added automatically from the Apple Stocks watchlist.
        case stocksApp
    }

    var symbol: String
    var shares: Double
    var averageCost: Double
    var note: String
    var source: Source

    var id: String { symbol }
    var isPosition: Bool { shares > 0 }
    var costBasis: Double { shares * averageCost }

    init(symbol: String, shares: Double = 0, averageCost: Double = 0, note: String = "", source: Source = .manual) {
        self.symbol = symbol.uppercased()
        self.shares = shares
        self.averageCost = averageCost
        self.note = note
        self.source = source
    }

    enum CodingKeys: String, CodingKey {
        case symbol, shares, averageCost, note, source
    }

    // Tolerant decoding so a hand-edited file with missing fields still loads.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        symbol = try c.decode(String.self, forKey: .symbol).uppercased()
        shares = try c.decodeIfPresent(Double.self, forKey: .shares) ?? 0
        averageCost = try c.decodeIfPresent(Double.self, forKey: .averageCost) ?? 0
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        source = try c.decodeIfPresent(Source.self, forKey: .source) ?? .manual
    }

    // Keep the JSON short: omit empty notes and the default source.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(symbol, forKey: .symbol)
        try c.encode(shares, forKey: .shares)
        try c.encode(averageCost, forKey: .averageCost)
        if !note.isEmpty { try c.encode(note, forKey: .note) }
        if source != .manual { try c.encode(source, forKey: .source) }
    }
}

struct PortfolioFile: Codable {
    var version: Int
    var holdings: [Holding]
    /// Stocks app symbols you removed in MyStocks, so the sync doesn't add them back.
    var hiddenWatchlistSymbols: [String]

    init(version: Int = 1, holdings: [Holding] = [], hiddenWatchlistSymbols: [String] = []) {
        self.version = version
        self.holdings = holdings
        self.hiddenWatchlistSymbols = hiddenWatchlistSymbols
    }

    enum CodingKeys: String, CodingKey { case version, holdings, hiddenWatchlistSymbols }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        holdings = try c.decodeIfPresent([Holding].self, forKey: .holdings) ?? []
        hiddenWatchlistSymbols = try c.decodeIfPresent([String].self, forKey: .hiddenWatchlistSymbols) ?? []
    }
}
