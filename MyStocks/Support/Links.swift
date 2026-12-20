import AppKit

/// Opens Yahoo Finance, the Stocks app and System Settings.
enum Links {
    static func openYahoo(_ symbol: String) {
        if let url = YahooClient.quotePageURL(symbol) { NSWorkspace.shared.open(url) }
    }

    static func openYahooHome() {
        if let url = URL(string: "https://finance.yahoo.com") { NSWorkspace.shared.open(url) }
    }

    static func openStocksApp(_ symbol: String) {
        let encoded = symbol.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? symbol
        if let url = URL(string: "stocks://?symbol=\(encoded)") { NSWorkspace.shared.open(url) }
    }

    static func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }
}
