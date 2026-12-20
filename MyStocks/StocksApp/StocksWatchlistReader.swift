import Foundation

enum WatchlistStatus: Equatable, Sendable {
    case disabled
    case notFound
    case noPermission
    case failed(String)
    case synced(Int)
}

enum WatchlistReadResult: Sendable {
    case notFound
    case noPermission
    case failed(String)
    case ok([String])
}

/// Reads the ticker symbols from the Apple Stocks app's local data. Apple doesn't document
/// this file, so the parser is defensive: it never writes anything and returns an empty list
/// rather than crashing when the format changes.
///
/// Layout (as of macOS 15/26): a JSON file whose `database.zones[name == "Watchlist"]`
/// holds `serverRecords`, each a base64 binary plist (NSKeyedArchiver). Symbols are stored
/// inside `$objects` data blobs as [tag][length][ascii] runs.
enum StocksWatchlistReader {
    static var fileURL: URL { Paths.stocksWatchlist }

    private static let junk: Set<String> = [
        "Crypto", "Equity", "Index", "ETF", "MutualFund", "Fund",
        "watchlist", "Stocks", "Watchlist", "WatchlistOrder",
    ]

    static func read() -> WatchlistReadResult {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch let error as CocoaError {
            switch error.code {
            case .fileReadNoSuchFile, .fileNoSuchFile: return .notFound
            case .fileReadNoPermission: return .noPermission
            default:
                let underlying = (error as NSError).userInfo[NSUnderlyingErrorKey] as? NSError
                if let underlying, underlying.domain == NSPOSIXErrorDomain,
                   underlying.code == Int(EPERM) || underlying.code == Int(EACCES) {
                    return .noPermission
                }
                return .failed(error.localizedDescription)
            }
        } catch {
            return .failed(error.localizedDescription)
        }

        do {
            return .ok(try parse(data))
        } catch {
            return .failed("Unexpected Stocks data format.")
        }
    }

    static func parse(_ data: Data) throws -> [String] {
        guard
            let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let database = root["database"] as? [String: Any],
            let zones = database["zones"] as? [[String: Any]],
            let zone = zones.first(where: { ($0["name"] as? String) == "Watchlist" }),
            let records = zone["serverRecords"] as? [String]
        else { return [] }

        var perRecord: [[String]] = []
        for record in records {
            var found: [String] = []
            if let blob = Data(base64Encoded: record, options: .ignoreUnknownCharacters),
               let plist = try? PropertyListSerialization.propertyList(from: blob, options: [], format: nil) as? [String: Any],
               let objects = plist["$objects"] as? [Any] {
                for case let chunk as Data in objects where chunk.count > 3 {
                    let symbols = extractSymbols(from: chunk).filter { !junk.contains($0) }
                    if !symbols.isEmpty { found = symbols }
                }
            }
            perRecord.append(found)
        }

        // Equities have been in record 2 and crypto in record 0. If that layout changes,
        // fall back to every record so we still find something.
        var ordered: [String] = []
        if perRecord.count > 2 { ordered += perRecord[2] }
        if !perRecord.isEmpty { ordered += perRecord[0] }
        if ordered.isEmpty { ordered = perRecord.flatMap { $0 } }

        var seen = Set<String>()
        var result: [String] = []
        for symbol in ordered {
            let upper = symbol.uppercased()
            guard upper.contains(where: \.isLetter), !seen.contains(upper) else { continue }
            seen.insert(upper)
            result.append(upper)
        }
        return result
    }

    static func extractSymbols(from data: Data) -> [String] {
        let bytes = [UInt8](data)
        let count = bytes.count
        var symbols: [String] = []
        var i = 0
        while i + 1 < count {
            let length = Int(bytes[i + 1])
            if length >= 1, length <= 12, i + 2 + length <= count {
                let chunk = bytes[(i + 2)..<(i + 2 + length)]
                if chunk.allSatisfy(isSymbolByte), let text = String(bytes: chunk, encoding: .ascii) {
                    symbols.append(text)
                    i += 2 + length
                    continue
                }
            }
            i += 1
        }
        return symbols
    }

    private static func isSymbolByte(_ b: UInt8) -> Bool {
        switch b {
        case 0x30...0x39, 0x41...0x5A, 0x61...0x7A: return true // 0-9 A-Z a-z
        case 0x2E, 0x2D, 0x3D, 0x5E: return true                 // . - = ^
        default: return false
        }
    }
}
