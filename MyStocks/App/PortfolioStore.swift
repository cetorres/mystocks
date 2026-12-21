import AppKit
import Foundation
import Observation
import SwiftUI

struct PortfolioTotals {
    var marketValue: Double = 0
    var costBasis: Double = 0
    var dayGain: Double = 0
    var previousValue: Double = 0
    var positions: Int = 0

    var totalGain: Double { marketValue - costBasis }
    var totalGainPercent: Double { costBasis > 0 ? totalGain / costBasis * 100 : 0 }
    var dayGainPercent: Double { previousValue > 0 ? dayGain / previousValue * 100 : 0 }
}

struct PortfolioSeries {
    var points: [PricePoint] = []
    var baseline: Double?
    var sessionDuration: TimeInterval?
}

/// Which page the menu bar panel shows.
enum Route: Hashable {
    case list
    case detail(String)
    case edit(String)
}

/// The app's state: holdings, quotes, the data file, the Stocks app watchlist, and refreshing.
@MainActor
@Observable
final class PortfolioStore {
    let settings: AppSettings
    /// Set by the "MyStocks Demo" scheme (`-DemoMode YES`): made-up data from DemoData, with no
    /// network requests, no watchlist sync, and no reading or writing of portfolio.json.
    let isDemo: Bool

    private(set) var holdings: [Holding] = []
    private(set) var hiddenWatchlistSymbols: [String] = []
    private(set) var quotes: [String: Quote] = [:]
    private(set) var quoteErrors: [String: String] = [:]
    private(set) var unknownSymbols: Set<String> = []
    private(set) var lastUpdated: Date?
    private(set) var isRefreshing = false
    private(set) var watchlistStatus: WatchlistStatus = .disabled
    private(set) var dataFileError: String?

    var route: Route = .list
    var pendingDeletion: String?

    /// portfolio.json, inside the app's sandbox container.
    let dataFileURL: URL

    private let yahoo = YahooClient.shared
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var fileMonitor: FileChangeMonitor?
    @ObservationIgnored private var lastSavedData: Data?
    @ObservationIgnored private var reloadTask: Task<Void, Never>?
    @ObservationIgnored private var chartCache: [String: (fetched: Date, data: ChartData)] = [:]
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?
    private let addStockWindow: AddStockWindowController
    @ObservationIgnored private var captureHelper: CaptureHelper?

    init(settings: AppSettings) {
        self.settings = settings
        isDemo = UserDefaults.standard.bool(forKey: "DemoMode")
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        dataFileURL = support.appendingPathComponent("MyStocks", isDirectory: true).appendingPathComponent("portfolio.json")
        addStockWindow = AddStockWindowController()
    }

    // MARK: - Lifecycle

    func start() {
        if isDemo {
            startDemo()
            return
        }
        load()
        fileMonitor = FileChangeMonitor(fileURL: dataFileURL) { [weak self] in
            self?.scheduleReloadFromDisk()
        }
        restartTimer()
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(5)) // give the network a moment
                await self?.refresh()
            }
        }
        Task {
            await syncWatchlist()
            await refresh()
        }
    }

    func restartTimer() {
        timer?.invalidate()
        guard !isDemo else { return }
        let interval = max(15, settings.refreshInterval)
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in await self?.autoRefresh() }
        }
        timer.tolerance = interval * 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Timer tick. Skips the network when every market is closed and the data is recent.
    private func autoRefresh() async {
        await syncWatchlist()
        let allClosed = !quotes.isEmpty && quotes.values.allSatisfy { $0.marketState == .closed }
        if allClosed, let lastUpdated, Date().timeIntervalSince(lastUpdated) < 15 * 60 { return }
        await refresh()
    }

    /// Demo mode: the made-up portfolio and prices from DemoData.
    private func startDemo() {
        Log.store.info("Demo mode: using made-up data")
        holdings = DemoData.holdings
        refreshDemoQuotes()
        // Lets the screenshot script find the menu bar item without Accessibility permission.
        let helper = CaptureHelper()
        helper.start()
        captureHelper = helper
    }

    private func refreshDemoQuotes(_ symbols: [String]? = nil) {
        var newQuotes = quotes
        for symbol in symbols ?? holdings.map(\.symbol) {
            newQuotes[symbol] = DemoData.quote(for: symbol)
        }
        quotes = newQuotes
        lastUpdated = Date()
    }

    func refreshIfStale() {
        guard let lastUpdated else { Task { await refresh() }; return }
        if Date().timeIntervalSince(lastUpdated) > 20 { Task { await refresh() } }
    }

    // MARK: - Quotes

    func refresh(symbols requested: [String]? = nil) async {
        if isDemo {
            refreshDemoQuotes(requested)
            return
        }
        let symbols = requested ?? holdings.map(\.symbol)
        guard !symbols.isEmpty else { lastUpdated = Date(); return }
        if requested == nil {
            guard !isRefreshing else { return }
            isRefreshing = true
        }
        defer { if requested == nil { isRefreshing = false } }

        let client = yahoo
        let results: [(String, Result<Quote, Error>)] = await withTaskGroup(of: (String, Result<Quote, Error>).self) { group in
            for symbol in symbols {
                group.addTask {
                    do { return (symbol, .success(try await client.quote(symbol: symbol))) }
                    catch { return (symbol, .failure(error)) }
                }
            }
            var collected: [(String, Result<Quote, Error>)] = []
            for await item in group { collected.append(item) }
            return collected
        }

        var newQuotes = quotes
        var newErrors = quoteErrors
        var newUnknown = unknownSymbols
        for (symbol, result) in results {
            switch result {
            case .success(let quote):
                newQuotes[symbol] = quote
                newErrors[symbol] = nil
                newUnknown.remove(symbol)
            case .failure(let error):
                Log.quotes.error("Couldn't load \(symbol, privacy: .public): \(error.localizedDescription, privacy: .public)")
                newErrors[symbol] = error.localizedDescription
                if (error as? YahooError)?.isNotFound == true { newUnknown.insert(symbol) }
            }
        }
        quotes = newQuotes
        quoteErrors = newErrors
        unknownSymbols = newUnknown
        lastUpdated = Date()
    }

    func chart(for symbol: String, range: ChartRange) async throws -> ChartData {
        if isDemo { return DemoData.chart(for: symbol, range: range) }
        if range == .day, let quote = quotes[symbol], quote.intraday.count > 1,
           let lastUpdated, Date().timeIntervalSince(lastUpdated) < range.cacheLifetime {
            return ChartData(points: quote.intraday, referenceClose: quote.previousClose, sessionDuration: quote.sessionDuration)
        }
        let key = "\(symbol)|\(range.rawValue)"
        if let cached = chartCache[key], Date().timeIntervalSince(cached.fetched) < range.cacheLifetime {
            return cached.data
        }
        let data = try await yahoo.chart(symbol: symbol, range: range)
        chartCache[key] = (Date(), data)
        return data
    }

    func search(_ text: String) async throws -> [SearchResult] {
        if isDemo { return DemoData.search(text) }
        return try await yahoo.search(text)
    }

    /// Looks up a symbol without adding it (used by the Add Stock window).
    func lookUpQuote(_ symbol: String) async throws -> Quote {
        if isDemo { return DemoData.quote(for: symbol) }
        return try await yahoo.quote(symbol: symbol)
    }

    /// Opens the Add Stock window, or brings it forward if it's already open.
    func showAddStock() {
        addStockWindow.show(store: self)
    }

    // MARK: - Derived values

    var visibleHoldings: [Holding] {
        var list = holdings.filter { holding in
            guard holding.source == .stocksApp, !holding.isPosition else { return true }
            if !settings.showWatchOnly { return false }
            return !unknownSymbols.contains(holding.symbol) // junk from the watchlist parser
        }
        switch settings.sortOrder {
        case .custom:
            break
        case .symbol:
            list.sort { $0.symbol < $1.symbol }
        case .value:
            list.sort { marketValue(of: $0) > marketValue(of: $1) }
        case .dayPercent:
            list.sort { (quotes[$0.symbol]?.changePercent ?? -.greatestFiniteMagnitude) > (quotes[$1.symbol]?.changePercent ?? -.greatestFiniteMagnitude) }
        case .totalPercent:
            list.sort { (totalReturnPercent(of: $0) ?? -.greatestFiniteMagnitude) > (totalReturnPercent(of: $1) ?? -.greatestFiniteMagnitude) }
        }
        return list
    }

    func holding(_ symbol: String) -> Holding? {
        holdings.first { $0.symbol == symbol }
    }

    func marketValue(of holding: Holding) -> Double {
        guard let quote = quotes[holding.symbol] else { return 0 }
        return holding.shares * quote.price
    }

    func dayGain(of holding: Holding) -> Double? {
        guard holding.isPosition, let quote = quotes[holding.symbol] else { return nil }
        return holding.shares * quote.change
    }

    func totalReturn(of holding: Holding) -> Double? {
        guard holding.isPosition, holding.averageCost > 0, let quote = quotes[holding.symbol] else { return nil }
        return holding.shares * (quote.price - holding.averageCost)
    }

    func totalReturnPercent(of holding: Holding) -> Double? {
        guard holding.isPosition, holding.averageCost > 0, let quote = quotes[holding.symbol] else { return nil }
        return (quote.price - holding.averageCost) / holding.averageCost * 100
    }

    var totals: PortfolioTotals {
        var totals = PortfolioTotals()
        for holding in holdings where holding.isPosition {
            guard let quote = quotes[holding.symbol] else { continue }
            totals.positions += 1
            totals.marketValue += holding.shares * quote.price
            totals.previousValue += holding.shares * quote.previousClose
            totals.dayGain += holding.shares * quote.change
            totals.costBasis += holding.costBasis
        }
        return totals
    }

    /// Today's value of the whole portfolio, built from each position's 5-minute points.
    var portfolioSeries: PortfolioSeries {
        struct Line { let shares: Double; let previous: Double; let values: [Int: Double] }
        var lines: [Line] = []
        var buckets = Set<Int>()
        var duration: TimeInterval?
        for holding in holdings where holding.isPosition {
            guard let quote = quotes[holding.symbol], quote.intraday.count > 1 else { continue }
            var values: [Int: Double] = [:]
            for point in quote.intraday {
                let bucket = Int(point.date.timeIntervalSince1970 / 300)
                values[bucket] = point.close
                buckets.insert(bucket)
            }
            lines.append(Line(shares: holding.shares, previous: quote.previousClose, values: values))
            if duration == nil { duration = quote.sessionDuration }
        }
        guard !lines.isEmpty else { return PortfolioSeries() }

        var last = lines.map(\.previous)
        var points: [PricePoint] = []
        for bucket in buckets.sorted() {
            var total = 0.0
            for index in lines.indices {
                if let value = lines[index].values[bucket] { last[index] = value }
                total += last[index] * lines[index].shares
            }
            points.append(PricePoint(date: Date(timeIntervalSince1970: TimeInterval(bucket * 300)), close: total))
        }
        let baseline = lines.reduce(0) { $0 + $1.previous * $1.shares }
        return PortfolioSeries(points: points, baseline: baseline, sessionDuration: duration)
    }

    /// The holding whose price goes in the menu bar.
    var menuBarHolding: Holding? {
        if !settings.pinnedSymbol.isEmpty, let pinned = holding(settings.pinnedSymbol) { return pinned }
        return visibleHoldings.first ?? holdings.first
    }

    var marketState: MarketState? {
        if let symbol = menuBarHolding?.symbol, let quote = quotes[symbol] { return quote.marketState }
        return quotes.values.first?.marketState
    }

    // MARK: - Editing

    func saveHolding(_ updated: Holding, replacing originalSymbol: String?) {
        var holding = updated
        holding.symbol = holding.symbol.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !holding.symbol.isEmpty else { return }

        if let originalSymbol, let index = holdings.firstIndex(where: { $0.symbol == originalSymbol }) {
            if originalSymbol != holding.symbol {
                holdings.removeAll { $0.symbol == holding.symbol } // avoid duplicates after a rename
                if settings.pinnedSymbol == originalSymbol { settings.pinnedSymbol = holding.symbol }
            }
            let target = holdings.firstIndex(where: { $0.symbol == originalSymbol }) ?? index
            holdings[target] = holding
        } else if let index = holdings.firstIndex(where: { $0.symbol == holding.symbol }) {
            holding.source = holdings[index].source
            holdings[index] = holding
        } else {
            holdings.append(holding)
        }
        hiddenWatchlistSymbols.removeAll { $0 == holding.symbol }
        save()
        let symbol = holding.symbol
        Task { await refresh(symbols: [symbol]) }
    }

    func requestDelete(_ symbol: String) {
        guard let target = self.holding(symbol) else { return }
        if target.isPosition {
            pendingDeletion = symbol // ask first, it has position data
        } else {
            delete(symbol)
        }
    }

    func delete(_ symbol: String) {
        guard let index = holdings.firstIndex(where: { $0.symbol == symbol }) else { return }
        let removed = holdings.remove(at: index)
        if removed.source == .stocksApp, !hiddenWatchlistSymbols.contains(symbol) {
            hiddenWatchlistSymbols.append(symbol)
        }
        quotes[symbol] = nil
        quoteErrors[symbol] = nil
        if settings.pinnedSymbol == symbol { settings.pinnedSymbol = "" }
        if pendingDeletion == symbol { pendingDeletion = nil }
        if case .detail(let current) = route, current == symbol { route = .list }
        save()
    }

    /// Moves a stock to where another one is in the visible (custom-ordered) list, for drag and
    /// drop. Returns false if either symbol isn't in the list.
    @discardableResult
    func move(_ symbol: String, onto target: String) -> Bool {
        var visible = visibleHoldings
        guard symbol != target,
              let from = visible.firstIndex(where: { $0.symbol == symbol }),
              let to = visible.firstIndex(where: { $0.symbol == target })
        else { return false }
        visible.insert(visible.remove(at: from), at: to)
        let visibleSymbols = Set(visible.map(\.symbol))
        holdings = visible + holdings.filter { !visibleSymbols.contains($0.symbol) }
        save()
        return true
    }

    func moveToTop(_ symbol: String) {
        guard let index = holdings.firstIndex(where: { $0.symbol == symbol }) else { return }
        let item = holdings.remove(at: index)
        holdings.insert(item, at: 0)
        save()
    }

    // MARK: - Stocks app watchlist

    func syncWatchlist() async {
        guard settings.syncStocksWatchlist, !isDemo else {
            watchlistStatus = .disabled
            return
        }
        let result = await Task.detached(priority: .utility) { StocksWatchlistReader.read() }.value
        switch result {
        case .notFound:
            Log.watchlist.info("No Stocks app data at \(StocksWatchlistReader.fileURL.path, privacy: .public)")
            watchlistStatus = .notFound
        case .noPermission:
            Log.watchlist.error("No permission to read the Stocks app data")
            watchlistStatus = .noPermission
        case .failed(let message):
            Log.watchlist.error("Couldn't read the Stocks app data: \(message, privacy: .public)")
            watchlistStatus = .failed(message)
        case .ok(let symbols):
            Log.watchlist.debug("Found \(symbols.count) watchlist symbols")
            watchlistStatus = .synced(symbols.count)
            applyWatchlist(symbols)
        }
    }

    private func applyWatchlist(_ symbols: [String]) {
        let current = Set(symbols)
        let hidden = Set(hiddenWatchlistSymbols)
        var changed = false

        let before = holdings.count
        holdings.removeAll { $0.source == .stocksApp && !$0.isPosition && !current.contains($0.symbol) }
        if holdings.count != before { changed = true }

        var existing = Set(holdings.map(\.symbol))
        var added: [String] = []
        for symbol in symbols where !existing.contains(symbol) && !hidden.contains(symbol) {
            holdings.append(Holding(symbol: symbol, source: .stocksApp))
            existing.insert(symbol)
            added.append(symbol)
            changed = true
        }
        if changed { save() }
        if !added.isEmpty { Task { await refresh(symbols: added) } }
    }

    /// Called when the sync toggle changes.
    func watchlistSyncSettingChanged() {
        guard !isDemo else { return }
        if settings.syncStocksWatchlist {
            Task { await syncWatchlist() }
        } else {
            let before = holdings.count
            holdings.removeAll { $0.source == .stocksApp && !$0.isPosition }
            if holdings.count != before { save() }
            watchlistStatus = .disabled
        }
    }

    // MARK: - Persistence

    private func load() {
        let fileManager = FileManager.default
        try? fileManager.createDirectory(at: dataFileURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        if fileManager.fileExists(atPath: dataFileURL.path) {
            reloadFromDisk(force: true)
        } else if copyUnsandboxedDataFile() {
            reloadFromDisk(force: true)
        } else {
            save() // first launch: start with an empty portfolio file
        }
    }

    /// Builds from before the sandbox kept portfolio.json outside the container. On the first
    /// sandboxed launch it's copied in. The original is left where it was.
    private func copyUnsandboxedDataFile() -> Bool {
        let old = Paths.unsandboxedDataFile
        guard old.standardizedFileURL.path != dataFileURL.standardizedFileURL.path,
              let data = try? Data(contentsOf: old) else { return false }
        do {
            try data.write(to: dataFileURL, options: .atomic)
            Log.store.info("Copied portfolio.json from \(Paths.display(old), privacy: .public)")
            return true
        } catch {
            Log.store.error("Couldn't copy the old portfolio.json: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    private func scheduleReloadFromDisk() {
        reloadTask?.cancel()
        reloadTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.reloadFromDisk(force: false)
        }
    }

    private func reloadFromDisk(force: Bool) {
        guard let data = try? Data(contentsOf: dataFileURL) else { return }
        if !force, data == lastSavedData { return } // our own write
        do {
            let file = try JSONDecoder().decode(PortfolioFile.self, from: data)
            var seen = Set<String>()
            holdings = file.holdings.filter { seen.insert($0.symbol).inserted }
            hiddenWatchlistSymbols = file.hiddenWatchlistSymbols
            lastSavedData = data
            dataFileError = nil
            if !force { Task { await refresh() } }
        } catch {
            dataFileError = "portfolio.json couldn't be read: \(Self.describe(error))"
            Log.store.error("portfolio.json couldn't be read: \(Self.describe(error), privacy: .public)")
        }
    }

    private func save() {
        guard !isDemo else { return }
        let file = PortfolioFile(holdings: holdings, hiddenWatchlistSymbols: hiddenWatchlistSymbols)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(file) else { return }
        lastSavedData = data
        do {
            try data.write(to: dataFileURL, options: .atomic)
            dataFileError = nil
        } catch {
            dataFileError = "Couldn't save portfolio.json: \(error.localizedDescription)"
            Log.store.error("Couldn't save portfolio.json: \(error.localizedDescription, privacy: .public)")
        }
    }

    func openDataFile() {
        guard !isDemo else { return }
        if !FileManager.default.fileExists(atPath: dataFileURL.path) { save() }
        NSWorkspace.shared.open(dataFileURL)
    }

    func revealDataFile() {
        guard !isDemo else { return }
        NSWorkspace.shared.activateFileViewerSelecting([dataFileURL])
    }

    private static func describe(_ error: Error) -> String {
        if let decoding = error as? DecodingError {
            switch decoding {
            case .dataCorrupted(let context): return context.underlyingError?.localizedDescription ?? context.debugDescription
            case .keyNotFound(let key, _): return "missing \"\(key.stringValue)\""
            case .typeMismatch(_, let context), .valueNotFound(_, let context):
                let path = context.codingPath.map(\.stringValue).joined(separator: ".")
                return "wrong value at \(path)"
            @unknown default: return error.localizedDescription
            }
        }
        return error.localizedDescription
    }
}
