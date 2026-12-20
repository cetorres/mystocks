import Foundation
import Observation

/// Preferences shown in Settings and in the panel, saved to UserDefaults whenever one changes.
@MainActor
@Observable
final class AppSettings {
    var menuBarMode: MenuBarMode
    /// Symbol shown in the menu bar. Empty means "first in the list".
    var pinnedSymbol: String
    var showSymbolInMenuBar: Bool
    var showTrendIcon: Bool
    var showChangeInMenuBar: Bool
    var colorMenuBar: Bool
    var refreshInterval: Double
    var syncStocksWatchlist: Bool
    var showWatchOnly: Bool
    var pillMode: PillMode
    var sortOrder: SortOrder

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        menuBarMode = MenuBarMode(rawValue: defaults.string(forKey: Keys.menuBarMode) ?? "") ?? .symbol
        pinnedSymbol = defaults.string(forKey: Keys.pinnedSymbol) ?? ""
        showSymbolInMenuBar = defaults.object(forKey: Keys.showSymbol) as? Bool ?? true
        showTrendIcon = defaults.object(forKey: Keys.showTrendIcon) as? Bool ?? false
        showChangeInMenuBar = defaults.object(forKey: Keys.showChange) as? Bool ?? true
        colorMenuBar = defaults.object(forKey: Keys.colorMenuBar) as? Bool ?? true
        refreshInterval = defaults.object(forKey: Keys.refreshInterval) as? Double ?? 60
        syncStocksWatchlist = defaults.object(forKey: Keys.syncStocks) as? Bool ?? false
        showWatchOnly = defaults.object(forKey: Keys.showWatchOnly) as? Bool ?? true
        pillMode = PillMode(rawValue: defaults.string(forKey: Keys.pillMode) ?? "") ?? .dayPercent
        sortOrder = SortOrder(rawValue: defaults.string(forKey: Keys.sortOrder) ?? "") ?? .custom
        persistOnChange()
    }

    private enum Keys {
        static let menuBarMode = "menuBarMode"
        static let pinnedSymbol = "pinnedSymbol"
        static let showSymbol = "showSymbolInMenuBar"
        static let showTrendIcon = "showTrendIcon"
        static let showChange = "showChangeInMenuBar"
        static let colorMenuBar = "colorMenuBar"
        static let refreshInterval = "refreshInterval"
        static let syncStocks = "syncStocksWatchlist"
        static let showWatchOnly = "showWatchOnly"
        static let pillMode = "pillMode"
        static let sortOrder = "sortOrder"
    }

    private func persistOnChange() {
        withObservationTracking {
            _ = (menuBarMode, pinnedSymbol, showSymbolInMenuBar, showTrendIcon, showChangeInMenuBar, colorMenuBar,
                 refreshInterval, syncStocksWatchlist, showWatchOnly, pillMode, sortOrder)
        } onChange: { [weak self] in
            // onChange fires before the new value lands, so save on the next turn.
            Task { @MainActor [weak self] in
                self?.save()
                self?.persistOnChange()
            }
        }
    }

    private func save() {
        defaults.set(menuBarMode.rawValue, forKey: Keys.menuBarMode)
        defaults.set(pinnedSymbol, forKey: Keys.pinnedSymbol)
        defaults.set(showSymbolInMenuBar, forKey: Keys.showSymbol)
        defaults.set(showTrendIcon, forKey: Keys.showTrendIcon)
        defaults.set(showChangeInMenuBar, forKey: Keys.showChange)
        defaults.set(colorMenuBar, forKey: Keys.colorMenuBar)
        defaults.set(refreshInterval, forKey: Keys.refreshInterval)
        defaults.set(syncStocksWatchlist, forKey: Keys.syncStocks)
        defaults.set(showWatchOnly, forKey: Keys.showWatchOnly)
        defaults.set(pillMode.rawValue, forKey: Keys.pillMode)
        defaults.set(sortOrder.rawValue, forKey: Keys.sortOrder)
    }
}

/// App details for the About tab, read from the bundle where possible.
enum AboutInfo {
    static let authorURL = URL(string: "https://cetorres.com")!
    static let appURL = URL(string: "https://github.com/cetorres/mystocks")!
    static let supportURL = URL(string: "https://buymeacoffee.com/cetorres")!
    static let contactURL = URL(string: "https://cetorres.com/contact?subject=MyStocks%20support")!
    static let appInfo = "Shows your stock portfolio in the menu bar with live prices, charts, and your gains, and lets you add and edit positions from there."
    static let disclaimer = "MyStocks is an independent project, not affiliated with Apple or Yahoo. Prices come from Yahoo Finance and may be delayed."
    static let copyrightHolder = "Carlos E. Torres"

    /// Prefers the display name, which is how the app is written everywhere else.
    static var name: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? "MyStocks"
    }

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }
}
