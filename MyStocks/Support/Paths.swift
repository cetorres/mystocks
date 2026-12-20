import Foundation

/// Files MyStocks reads outside its sandbox container, each allowed read only in
/// MyStocks.entitlements.
///
/// In a sandboxed app the home folder APIs point into the container, so the real home folder
/// comes from the user database instead.
enum Paths {
    static let realHome: URL = {
        if let entry = getpwuid(getuid()), let directory = entry.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: directory), isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }()

    /// The Apple Stocks app's local data, which holds the watchlist.
    static var stocksWatchlist: URL {
        realHome.appendingPathComponent("Library/Group Containers/group.com.apple.stocks/Library/Documents/PrivateData/com.apple.stocks.private-production-dbstore.json")
    }

    /// Where builds from before the sandbox kept portfolio.json. Read once, on the first launch,
    /// to copy it into the container.
    static var unsandboxedDataFile: URL {
        realHome.appendingPathComponent("Library/Application Support/MyStocks/portfolio.json")
    }

    /// A path for display, with the real home folder shown as ~.
    static func display(_ url: URL) -> String {
        let home = realHome.path
        let path = url.path
        return path.hasPrefix(home) ? "~" + String(path.dropFirst(home.count)) : path
    }
}
