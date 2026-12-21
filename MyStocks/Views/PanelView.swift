import AppKit
import SwiftUI

/// The panel that opens from the menu bar. The detail and edit pages swap in place; Add Stock and
/// Settings open in their own windows.
///
/// A menu bar panel keeps the size it opened with, so the inner pages are given the list page's
/// height. That way they fill the panel instead of floating in the middle of it.
struct PanelView: View {
    @Environment(PortfolioStore.self) private var store
    @State private var panelHeight: CGFloat = 480

    var body: some View {
        ZStack(alignment: .top) {
            switch store.route {
            case .list:
                PortfolioView()
                    .background(
                        GeometryReader { proxy in
                            Color.clear
                                .onAppear { panelHeight = proxy.size.height }
                                .onChange(of: proxy.size.height) { panelHeight = proxy.size.height }
                        }
                    )
                    .transition(.opacity)
            case .detail(let symbol):
                StockDetailView(symbol: symbol)
                    .id(symbol)
                    .frame(height: panelHeight, alignment: .top)
                    .transition(.opacity.combined(with: .move(edge: .trailing)))
            case .edit(let symbol):
                EditHoldingView(symbol: symbol)
                    .id("edit-\(symbol)")
                    .frame(height: panelHeight, alignment: .top)
                    .transition(.opacity.combined(with: .move(edge: .trailing)))
            }
        }
        .frame(width: 460)
        .animation(.snappy(duration: 0.25), value: store.route)
        .onExitCommand {
            if store.route != .list { store.route = .list }
        }
        .onAppear { store.refreshIfStale() }
        .onDisappear {
            // Start from the list next time the panel opens.
            store.route = .list
            store.pendingDeletion = nil
        }
    }
}

// MARK: - List page

/// The list page: title bar, portfolio summary, the stocks, and the footer.
struct PortfolioView: View {
    @Environment(PortfolioStore.self) private var store
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let rows = store.visibleHoldings
        VStack(spacing: 0) {
            PanelTitleBar()
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 10)
            PortfolioHeader()
            Divider().padding(.horizontal, 14)

            if rows.isEmpty {
                EmptyPortfolioView()
                    .frame(height: Self.listHeight(rowCount: 0))
            } else {
                // A plain stack in a scroll view, not a List. On macOS a List is an AppKit table with
                // a hosting view per row, and on macOS 26 those rows can get stuck in a layout loop
                // that AppKit ends by terminating the app.
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(rows) { holding in
                            StockRow(holding: holding)
                                .modifier(ReorderableRow(symbol: holding.symbol, enabled: settings.sortOrder == .custom))
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 5)
                }
                .frame(height: Self.listHeight(rowCount: rows.count))
            }

            if let symbol = store.pendingDeletion {
                DeleteConfirmBar(symbol: symbol)
            }
            if let error = store.dataFileError {
                NoticeBar(text: error, systemImage: "exclamationmark.triangle.fill")
            }

            Divider().padding(.horizontal, 14)
            FooterBar()
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
        }
        // Every part has a fixed height, so the panel opens at exactly this size.
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Height of the list area: one 52 pt row per stock, scrolling after nine rows.
    /// The minimum keeps the panel tall enough for the detail and edit pages, which fill it.
    private static func listHeight(rowCount: Int) -> CGFloat {
        min(max(CGFloat(rowCount) * 52 + 10, 300), 470)
    }
}

/// Drag a row onto another to move it there. Only in the custom sort order.
private struct ReorderableRow: ViewModifier {
    @Environment(PortfolioStore.self) private var store
    let symbol: String
    let enabled: Bool
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        if enabled {
            content
                .draggable(symbol)
                .dropDestination(for: String.self) { items, _ in
                    guard let source = items.first else { return false }
                    return store.move(source, onto: symbol)
                } isTargeted: { isTargeted = $0 }
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: 1.5)
                        .opacity(isTargeted ? 1 : 0)
                )
        } else {
            content
        }
    }
}

// MARK: - Header

private struct PortfolioHeader: View {
    @Environment(PortfolioStore.self) private var store

    var body: some View {
        let totals = store.totals
        let series = store.portfolioSeries
        VStack(alignment: .leading, spacing: 6) {
            if totals.positions > 0 {
                HStack(alignment: .bottom, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(DisplayFormat.money(totals.marketValue))
                            .font(.system(size: 28, weight: .semibold, design: .rounded).monospacedDigit())
                            .contentTransition(.numericText())
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        HStack(spacing: 16) {
                            HeaderStat(
                                title: "Today",
                                value: "\(DisplayFormat.signedMoney(totals.dayGain)) (\(DisplayFormat.signedPercent(totals.dayGainPercent)))",
                                trend: totals.dayGain
                            )
                            HeaderStat(
                                title: "Total return",
                                value: "\(DisplayFormat.signedMoney(totals.totalGain)) (\(DisplayFormat.signedPercent(totals.totalGainPercent)))",
                                trend: totals.totalGain
                            )
                        }
                    }
                    Spacer(minLength: 8)
                    SparklineView(
                        points: series.points,
                        baseline: series.baseline,
                        sessionDuration: series.sessionDuration,
                        lineWidth: 1.6,
                        showsArea: true
                    )
                    .frame(width: 120, height: 52)
                    .help("Portfolio value today")
                }
            } else {
                Text("Add shares and a cost to a symbol to see portfolio totals.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
    }
}

/// Top row: icon and name on the left, actions on the right.
private struct PanelTitleBar: View {
    @Environment(PortfolioStore.self) private var store

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            HStack {
                Image(systemName: "chart.line.uptrend.xyaxis")
                Text("MyStocks")
                    .font(.headline)
            }

            Spacer()

            if let state = store.marketState {
                MarketBadge(state: state)
            }

            Button {
                store.showAddStock()
            } label: {
                Image(systemName: "plus")
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.borderless)
            .help("Add a stock")

            Button {
                Task { await store.refresh() }
            } label: {
                Group {
                    if store.isRefreshing {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .frame(width: 18, height: 18)
            }
            .buttonStyle(.borderless)
            .disabled(store.isRefreshing)
            .help("Refresh")
        }
    }
}

private struct HeaderStat: View {
    let title: String
    let value: String
    let trend: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Text(value)
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(Color.trend(trend))
                .lineLimit(1)
        }
    }
}

// MARK: - Footer

private struct FooterBar: View {
    @Environment(PortfolioStore.self) private var store

    var body: some View {
        HStack(spacing: 12) {
            Text(statusText)
                .foregroundStyle(.secondary)
            Spacer()
            SortMenu()
            PanelMenu()
        }
        .font(.caption)
    }

    private var statusText: String {
        if let lastUpdated = store.lastUpdated {
            return "Updated \(lastUpdated.formatted(date: .omitted, time: .shortened))"
        }
        return store.isRefreshing ? "Loading…" : "Not updated yet"
    }
}

/// Sort order picker, next to the gear menu.
private struct SortMenu: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var prefs = settings
        Menu {
            Picker("Sort By", selection: $prefs.sortOrder) {
                ForEach(SortOrder.allCases) { order in
                    Text(order.title).tag(order)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: "arrow.up.arrow.down")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Sort")
        .accessibilityLabel("Sort")
    }
}

// MARK: - Empty state and bars

private struct EmptyPortfolioView: View {
    @Environment(PortfolioStore.self) private var store

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "chart.line.uptrend.xyaxis")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.secondary)
            Text("No stocks yet")
                .font(.system(size: 15, weight: .semibold))
            Text("Add a symbol, or turn on Stocks app sync in Settings.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button("Add Stock") { store.showAddStock() }
                .buttonStyle(.borderedProminent)
                .padding(.top, 4)
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 28)
        .frame(maxWidth: .infinity)
    }
}

private struct DeleteConfirmBar: View {
    @Environment(PortfolioStore.self) private var store
    let symbol: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "trash.fill").foregroundStyle(.red)
            Text("Delete \(symbol) and its shares and cost?")
                .font(.system(size: 12))
            Spacer()
            Button("Cancel") { store.pendingDeletion = nil }
                .controlSize(.small)
            Button("Delete", role: .destructive) { store.delete(symbol) }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                .tint(.red)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.06)))
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
    }
}

struct NoticeBar: View {
    let text: String
    let systemImage: String

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.system(size: 11))
            .foregroundStyle(.orange)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
    }
}
