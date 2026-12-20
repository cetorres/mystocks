import SwiftUI

/// One stock in the panel list: symbol, sparkline, price, shares × cost, value and the change badge.
struct StockRow: View {
    @Environment(PortfolioStore.self) private var store
    @Environment(AppSettings.self) private var settings
    let holding: Holding
    @State private var hovering = false

    var body: some View {
        let quote = store.quotes[holding.symbol]
        let pill = pillContent(quote)

        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(holding.symbol)
                        .font(.system(size: 13, weight: .semibold))
                    if holding.source == .stocksApp && !holding.isPosition {
                        Image(systemName: "eye")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.tertiary)
                            .help("From your Stocks app watchlist")
                    }
                    if !holding.note.isEmpty {
                        Image(systemName: "note.text")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.tertiary)
                            .help(holding.note)
                    }
                }
                Text(quote?.name ?? store.quoteErrors[holding.symbol] ?? " ")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(width: 108, alignment: .leading)

            SparklineView(
                points: quote?.intraday ?? [],
                baseline: quote?.previousClose,
                sessionDuration: quote?.sessionDuration
            )
            .frame(width: 62, height: 26)

            Spacer(minLength: 0)

            VStack(alignment: .trailing, spacing: 2) {
                Text(quote.map { DisplayFormat.price($0.price, currency: $0.currency) } ?? "—")
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                    .lineLimit(1)
                Text(positionLine)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            VStack(alignment: .trailing, spacing: 3) {
                ChangePill(text: pill.text, value: pill.value)
                    .onTapGesture { settings.pillMode = settings.pillMode.next }
                    .help("Showing \(settings.pillMode.title). Click to switch.")
                Text(valueLine(quote))
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(width: 90, alignment: .trailing)
        }
        .padding(.horizontal, 10)
        .frame(height: 50)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(hovering ? 0.07 : 0))
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { store.route = .detail(holding.symbol) }
        .contextMenu { contextMenu }
    }

    private var positionLine: String {
        guard holding.isPosition else { return "Watching" }
        if holding.averageCost > 0 {
            return "\(DisplayFormat.shares(holding.shares)) × \(DisplayFormat.price(holding.averageCost))"
        }
        return "\(DisplayFormat.shares(holding.shares)) shares"
    }

    private func valueLine(_ quote: Quote?) -> String {
        guard let quote else { return store.quoteErrors[holding.symbol] == nil ? "" : "Unavailable" }
        guard holding.isPosition else { return "" }
        return DisplayFormat.money(holding.shares * quote.price, currency: quote.currency)
    }

    private func pillContent(_ quote: Quote?) -> (text: String, value: Double) {
        guard let quote else { return ("—", 0) }
        let dayPercent = (DisplayFormat.signedPercent(quote.changePercent), quote.change)
        switch settings.pillMode {
        case .dayPercent:
            return dayPercent
        case .dayChange:
            return (DisplayFormat.signedNumber(quote.change), quote.change)
        case .dayGain:
            guard let gain = store.dayGain(of: holding) else { return dayPercent }
            return (DisplayFormat.compactMoney(gain, currency: quote.currency, signed: true), gain)
        case .totalPercent:
            guard let percent = store.totalReturnPercent(of: holding) else { return ("—", 0) }
            return (DisplayFormat.signedPercent(percent), percent)
        case .totalGain:
            guard let gain = store.totalReturn(of: holding) else { return ("—", 0) }
            return (DisplayFormat.compactMoney(gain, currency: quote.currency, signed: true), gain)
        }
    }

    @ViewBuilder private var contextMenu: some View {
        let symbol = holding.symbol
        let removeTitle: String = (holding.source == .stocksApp && !holding.isPosition) ? "Hide \(symbol)" : "Delete \(symbol)"

        Button("View on Yahoo Finance", systemImage: "globe") { Links.openYahoo(symbol) }
        Button("Open in Stocks", systemImage: "chart.line.uptrend.xyaxis") { Links.openStocksApp(symbol) }
        Divider()
        Button("Edit \(symbol)…", systemImage: "pencil") { store.route = .edit(symbol) }
        Button("Show in Menu Bar", systemImage: "menubar.rectangle") {
            settings.menuBarMode = .symbol
            settings.pinnedSymbol = symbol
        }
        if settings.sortOrder == .custom {
            Button("Move to Top", systemImage: "arrow.up.to.line") { store.moveToTop(symbol) }
        }
        Divider()
        Button(removeTitle, systemImage: "trash", role: .destructive) { store.requestDelete(symbol) }
    }
}
