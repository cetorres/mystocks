import Foundation
import OSLog

/// Unified logging. Filter in Console.app by the app's bundle identifier.
enum Log {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "com.cetorres.MyStocks"

    static let quotes = Logger(subsystem: subsystem, category: "quotes")
    static let watchlist = Logger(subsystem: subsystem, category: "watchlist")
    static let store = Logger(subsystem: subsystem, category: "store")
}
