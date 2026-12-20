import AppKit
import Charts
import SwiftUI

struct StockDetailView: View {
    @Environment(PortfolioStore.self) private var store
    @Environment(AppSettings.self) private var settings
    let symbol: String

    @State private var range: ChartRange = .day
    @State private var chart: ChartData?
    @State private var loadedRange: ChartRange?
    @State private var loading = false
    @State private var errorText: String?
    @State private var selection: PricePoint?

    var body: some View {
        let holding = store.holding(symbol)
        let quote = store.quotes[symbol]

        VStack(spacing: 0) {
            NavHeader(title: symbol, subtitle: quote?.name, onBack: { store.route = .list }) {
                actionsMenu(holding: holding)
            }
            Divider().padding(.horizontal, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    priceHeader(quote)

                    Picker("Range", selection: $range) {
                        ForEach(ChartRange.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    chartArea(quote)
                        .frame(height: 170)

                    if let quote { statsCard(quote) }

                    if let holding {
                        positionCard(holding, quote: quote)
                    }

                    HStack(spacing: 8) {
                        Button {
                            store.route = .edit(symbol)
                        } label: {
                            Label(holding?.isPosition == true ? "Edit Position" : "Add Shares", systemImage: "pencil")
                        }
                        .buttonStyle(.borderedProminent)

                        Button {
                            Links.openYahoo(symbol)
                        } label: {
                            Label("Yahoo Finance", systemImage: "globe")
                        }

                        Button {
                            Links.openStocksApp(symbol)
                        } label: {
                            Label("Stocks", systemImage: "chart.line.uptrend.xyaxis")
                        }
                    }
                    .controlSize(.regular)
                }
                .padding(16)
            }
        }
        .task(id: range) { await loadChart() }
    }

    // MARK: Price header

    @ViewBuilder
    private func priceHeader(_ quote: Quote?) -> some View {
        let currency = quote?.currency ?? "USD"
        let reference = referencePrice(quote)
        let shownPrice = selection?.close ?? currentPrice(quote)
        let change = (shownPrice ?? 0) - (reference ?? shownPrice ?? 0)
        let percent = (reference ?? 0) != 0 ? change / (reference ?? 1) * 100 : 0

        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text(shownPrice.map { DisplayFormat.price($0, currency: currency) } ?? "—")
                    .font(.system(size: 30, weight: .semibold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                HStack(spacing: 6) {
                    Text("\(DisplayFormat.signedNumber(change)) (\(DisplayFormat.signedPercent(percent)))")
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color.trend(change))
                    Text(captionText(quote))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let quote {
                MarketBadge(state: quote.marketState)
            }
        }
    }

    private func currentPrice(_ quote: Quote?) -> Double? {
        if range == .day { return quote?.price ?? chart?.points.last?.close }
        return chart?.points.last?.close ?? quote?.price
    }

    private func referencePrice(_ quote: Quote?) -> Double? {
        if range == .day { return quote?.previousClose ?? chart?.referenceClose }
        return chart?.points.first?.close
    }

    private func captionText(_ quote: Quote?) -> String {
        if let selection {
            let style: Date.FormatStyle = (range == .day || range == .week)
                ? .dateTime.month(.abbreviated).day().hour().minute()
                : .dateTime.month(.abbreviated).day().year()
            return selection.date.formatted(style)
        }
        return range.changeCaption
    }

    // MARK: Chart

    @ViewBuilder
    private func chartArea(_ quote: Quote?) -> some View {
        if let chart, loadedRange == range, chart.points.count > 1 {
            PriceChartView(data: chart, range: range, selection: $selection)
        } else if let errorText, !loading {
            VStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                Text(errorText).font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Try Again") { Task { await loadChart() } }.controlSize(.small)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if loading || chart == nil {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Text("No chart data for this range.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @MainActor
    private func loadChart() async {
        let requested = range
        loading = true
        errorText = nil
        selection = nil
        do {
            let data = try await store.chart(for: symbol, range: requested)
            guard requested == range else { return }
            chart = data
            loadedRange = requested
        } catch {
            guard requested == range, !Task.isCancelled else { return }
            errorText = error.localizedDescription
        }
        loading = false
    }

    // MARK: Cards

    private func statsCard(_ quote: Quote) -> some View {
        let c = quote.currency
        func span(_ low: Double?, _ high: Double?) -> String {
            guard let low, let high else { return "—" }
            return "\(DisplayFormat.price(low, currency: c)) – \(DisplayFormat.price(high, currency: c))"
        }
        return Card {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                GridRow {
                    StatView(title: "Prev close", value: DisplayFormat.price(quote.previousClose, currency: c))
                    StatView(title: "Day range", value: span(quote.dayLow, quote.dayHigh))
                }
                GridRow {
                    StatView(title: "52-week range", value: span(quote.fiftyTwoWeekLow, quote.fiftyTwoWeekHigh))
                    StatView(title: "Volume", value: quote.volume.map(DisplayFormat.compact) ?? "—")
                }
                GridRow {
                    StatView(title: "Exchange", value: quote.exchange ?? "—")
                    StatView(title: "Currency", value: quote.currency)
                }
            }
        }
    }

    @ViewBuilder
    private func positionCard(_ holding: Holding, quote: Quote?) -> some View {
        if holding.isPosition {
            let c = quote?.currency ?? "USD"
            let value = quote.map { holding.shares * $0.price }
            let dayGain = store.dayGain(of: holding)
            let totalGain = store.totalReturn(of: holding)
            let totalPercent = store.totalReturnPercent(of: holding)
            let totals = store.totals
            let weight = (value ?? 0) / max(totals.marketValue, 0.0001) * 100

            Card {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Your Position")
                            .font(.system(size: 12, weight: .semibold))
                        Spacer()
                        if let value, totals.marketValue > 0 {
                            Text("\(DisplayFormat.percent(weight)) of portfolio")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .help("\(DisplayFormat.money(value, currency: c)) of \(DisplayFormat.money(totals.marketValue))")
                        }
                    }
                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                        GridRow {
                            StatView(title: "Shares", value: DisplayFormat.shares(holding.shares))
                            StatView(title: "Avg cost", value: holding.averageCost > 0 ? DisplayFormat.price(holding.averageCost, currency: c) : "—")
                        }
                        GridRow {
                            StatView(title: "Market value", value: value.map { DisplayFormat.money($0, currency: c) } ?? "—")
                            StatView(title: "Cost basis", value: holding.averageCost > 0 ? DisplayFormat.money(holding.costBasis, currency: c) : "—")
                        }
                        GridRow {
                            StatView(
                                title: "Today",
                                value: dayGain.map { DisplayFormat.signedMoney($0, currency: c) } ?? "—",
                                color: Color.trend(dayGain ?? 0)
                            )
                            StatView(
                                title: "Total return",
                                value: totalGain.map { "\(DisplayFormat.signedMoney($0, currency: c)) (\(DisplayFormat.signedPercent(totalPercent ?? 0)))" } ?? "—",
                                color: Color.trend(totalGain ?? 0)
                            )
                        }
                    }
                    if !holding.note.isEmpty {
                        Divider()
                        Label(holding.note, systemImage: "note.text")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } else if !holding.note.isEmpty {
            Card {
                Label(holding.note, systemImage: "note.text")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Menu

    private func actionsMenu(holding: Holding?) -> some View {
        Menu {
            Button("Edit \(symbol)…", systemImage: "pencil") { store.route = .edit(symbol) }
            Button("Show in Menu Bar", systemImage: "menubar.rectangle") {
                settings.menuBarMode = .symbol
                settings.pinnedSymbol = symbol
            }
            Divider()
            Button("View on Yahoo Finance", systemImage: "globe") { Links.openYahoo(symbol) }
            Button("Open in Stocks", systemImage: "chart.line.uptrend.xyaxis") { Links.openStocksApp(symbol) }
            if holding != nil {
                Divider()
                Button("Delete \(symbol)", systemImage: "trash", role: .destructive) {
                    store.route = .list
                    store.requestDelete(symbol)
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .padding(.horizontal, 6)
    }
}

// MARK: - Interactive price chart

struct PriceChartView: View {
    let data: ChartData
    let range: ChartRange
    @Binding var selection: PricePoint?

    @State private var selectedX: Int?

    /// Points placed on an integer axis so nights and weekends don't leave gaps.
    private struct Slot: Identifiable {
        let x: Int
        let date: Date
        let close: Double
        var id: Int { x }
    }

    private var slots: [Slot] {
        let points = data.points
        guard let first = points.first?.date else { return [] }
        if range == .day {
            // 5-minute slots from the open, so a partial day leaves room on the right.
            var seen = Set<Int>()
            var result: [Slot] = []
            for point in points {
                let x = max(0, Int((point.date.timeIntervalSince(first) / 300).rounded()))
                if seen.insert(x).inserted { result.append(Slot(x: x, date: point.date, close: point.close)) }
            }
            return result
        }
        return points.enumerated().map { Slot(x: $0.offset, date: $0.element.date, close: $0.element.close) }
    }

    var body: some View {
        let slots = self.slots
        let maxX = upperX(slots)
        let domain = yDomain(slots)
        let reference = range == .day ? data.referenceClose : slots.first?.close
        let trend = (slots.last?.close ?? 0) - (reference ?? slots.first?.close ?? 0)
        let color = Color.trend(trend)
        let selected = selectedSlot(in: slots)

        Chart {
            ForEach(slots) { slot in
                AreaMark(
                    x: .value("Time", slot.x),
                    yStart: .value("Floor", domain.lowerBound),
                    yEnd: .value("Price", slot.close)
                )
                .foregroundStyle(
                    LinearGradient(colors: [color.opacity(0.28), color.opacity(0.02)], startPoint: .top, endPoint: .bottom)
                )
                LineMark(x: .value("Time", slot.x), y: .value("Price", slot.close))
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
            }
            if range == .day, let reference {
                RuleMark(y: .value("Previous close", reference))
                    .lineStyle(StrokeStyle(lineWidth: 0.8, dash: [3, 3]))
                    .foregroundStyle(Color.secondary.opacity(0.7))
            }
            if let selected {
                RuleMark(x: .value("Selected", selected.x))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .foregroundStyle(Color.secondary.opacity(0.5))
                PointMark(x: .value("Selected", selected.x), y: .value("Price", selected.close))
                    .foregroundStyle(color)
                    .symbolSize(40)
            }
        }
        .chartXScale(domain: 0...maxX)
        .chartYScale(domain: domain)
        .chartXSelection(value: $selectedX)
        .chartLegend(.hidden)
        .chartXAxis {
            AxisMarks(values: tickValues(maxX: maxX)) { value in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15))
                AxisValueLabel {
                    if let x = value.as(Int.self) {
                        Text(label(forX: x, slots: slots))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15))
                AxisValueLabel {
                    if let price = value.as(Double.self) {
                        Text(price.formatted(.number.precision(.fractionLength(price < 10 ? 2 : 0))))
                    }
                }
            }
        }
        .onChange(of: selectedX) {
            selection = selectedSlot(in: slots).map { PricePoint(date: $0.date, close: $0.close) }
        }
    }

    private func upperX(_ slots: [Slot]) -> Int {
        var upper = slots.last?.x ?? 1
        if range == .day, let duration = data.sessionDuration {
            upper = max(upper, Int(duration / 300))
        }
        return max(upper, 1)
    }

    private func yDomain(_ slots: [Slot]) -> ClosedRange<Double> {
        var values = slots.map(\.close)
        if range == .day, let reference = data.referenceClose { values.append(reference) }
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let pad = max((high - low) * 0.08, abs(high) * 0.001, 0.0001)
        return (low - pad)...(high + pad)
    }

    private func selectedSlot(in slots: [Slot]) -> Slot? {
        guard let selectedX, !slots.isEmpty else { return nil }
        // Nearest slot at or before the pointer, else the first after it.
        return slots.last(where: { $0.x <= selectedX }) ?? slots.first
    }

    private func tickValues(maxX: Int) -> [Int] {
        let count = 4
        let step = max(1, maxX / count)
        return Array(stride(from: 0, through: maxX - step / 2, by: step))
    }

    private func date(forX x: Int, slots: [Slot]) -> Date? {
        if range == .day, let first = slots.first?.date {
            return first.addingTimeInterval(TimeInterval(x * 300))
        }
        guard !slots.isEmpty else { return nil }
        return slots[min(max(x, 0), slots.count - 1)].date
    }

    private func label(forX x: Int, slots: [Slot]) -> String {
        guard let date = date(forX: x, slots: slots) else { return "" }
        switch range {
        case .day: return date.formatted(.dateTime.hour())
        case .week: return date.formatted(.dateTime.weekday(.abbreviated))
        case .month: return date.formatted(.dateTime.month(.abbreviated).day())
        case .sixMonths, .ytd, .year: return date.formatted(.dateTime.month(.abbreviated))
        case .fiveYears: return date.formatted(.dateTime.year())
        }
    }
}
