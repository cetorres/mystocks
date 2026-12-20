import SwiftUI

/// Two steps in one window: find the symbol, then enter shares, cost and a note.
struct AddStockView: View {
    static let size = CGSize(width: 500, height: 480)

    let onClose: () -> Void
    @State private var chosenSymbol: String?

    var body: some View {
        Group {
            if let chosenSymbol {
                AddStockDetails(symbol: chosenSymbol, onBack: { self.chosenSymbol = nil }, onClose: onClose)
            } else {
                AddStockSearch(onPick: { chosenSymbol = $0 }, onCancel: onClose)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }
}

// MARK: - Step 1: search

private struct AddStockSearch: View {
    @Environment(PortfolioStore.self) private var store
    let onPick: (String) -> Void
    let onCancel: () -> Void

    @State private var query = ""
    @State private var results: [SearchResult] = []
    @State private var searching = false
    @State private var errorText: String?
    @FocusState private var focused: Bool

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Symbol or company, like AAPL, Microsoft or BTC-USD", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($focused)
                    .onSubmit(pickFirst)
                if searching {
                    ProgressView().controlSize(.small)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
            .padding(16)

            Divider()

            ScrollView {
                LazyVStack(spacing: 2) {
                    let typed = trimmed.uppercased()
                    if !typed.isEmpty && !results.contains(where: { $0.symbol == typed }) {
                        ResultRow(symbol: typed, name: "Use the symbol as typed", detail: nil, owned: store.holding(typed) != nil) {
                            onPick(typed)
                        }
                    }
                    ForEach(results) { result in
                        ResultRow(
                            symbol: result.symbol,
                            name: result.displayName,
                            detail: [result.exchDisp, result.typeDisp].compactMap { $0 }.joined(separator: " · "),
                            owned: store.holding(result.symbol) != nil
                        ) { onPick(result.symbol) }
                    }
                }
                .padding(8)
            }
            .overlay { placeholder }

            Divider()

            HStack {
                Text("Search results from Yahoo Finance")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .onAppear { focused = true }
        .task(id: query) { await search() }
    }

    @ViewBuilder
    private var placeholder: some View {
        if trimmed.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .font(.system(size: 30, weight: .light))
                Text("Search for a stock, ETF, index or crypto.")
            }
            .foregroundStyle(.secondary)
        } else if let errorText {
            Label(errorText, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.secondary)
                .padding(.top, 60)
                .frame(maxWidth: 360)
        }
    }

    @MainActor
    private func search() async {
        let text = trimmed
        guard !text.isEmpty else {
            results = []
            errorText = nil
            return
        }
        try? await Task.sleep(for: .milliseconds(250)) // wait for typing to pause
        guard !Task.isCancelled else { return }
        searching = true
        defer { searching = false }
        do {
            let found = try await store.search(text)
            guard !Task.isCancelled else { return }
            results = found
            errorText = nil
        } catch {
            guard !Task.isCancelled else { return }
            results = []
            errorText = error.localizedDescription
        }
    }

    private func pickFirst() {
        if let first = results.first {
            onPick(first.symbol)
        } else if !trimmed.isEmpty {
            onPick(trimmed.uppercased())
        }
    }
}

private struct ResultRow: View {
    let symbol: String
    let name: String
    let detail: String?
    let owned: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 96, alignment: .leading)
                    .lineLimit(1)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name)
                        .font(.system(size: 13))
                        .lineLimit(1)
                    if let detail, !detail.isEmpty {
                        Text(detail)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                if owned {
                    Text("In list")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(hovering ? 0.07 : 0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

// MARK: - Step 2: shares, cost and note

private struct AddStockDetails: View {
    @Environment(PortfolioStore.self) private var store
    let symbol: String
    let onBack: () -> Void
    let onClose: () -> Void

    @State private var sharesText = ""
    @State private var costText = ""
    @State private var noteText = ""
    @State private var errorText: String?
    @State private var quote: Quote?
    @State private var lookupError: String?
    @State private var looking = true
    @FocusState private var focus: Field?

    private enum Field: Hashable { case shares, cost, note }

    var body: some View {
        let existing = store.holding(symbol)

        VStack(spacing: 0) {
            header
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 4)

            Form {
                Section {
                    TextField("Shares", text: $sharesText, prompt: Text("0"))
                        .focused($focus, equals: .shares)
                    TextField("Average cost per share", text: $costText, prompt: Text("0.00"))
                        .focused($focus, equals: .cost)
                } header: {
                    Text(existing == nil ? "Position" : "Position (already in your list, saving updates it)")
                } footer: {
                    PositionSummary(sharesText: sharesText, costText: costText, quote: quote)
                }

                Section("Note") {
                    TextField("Note", text: $noteText, prompt: Text("Optional"), axis: .vertical)
                        .lineLimit(2...4)
                        .labelsHidden()
                        .focused($focus, equals: .note)
                }
            }
            .formStyle(.grouped)

            if let errorText {
                Label(errorText, systemImage: "exclamationmark.circle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
            }

            Divider()

            HStack {
                Button(action: onBack) {
                    Label("Back", systemImage: "chevron.left")
                }
                Spacer()
                Button("Cancel", action: onClose)
                    .keyboardShortcut(.cancelAction)
                Button(existing == nil ? "Add to Portfolio" : "Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .onAppear(perform: populate)
        .task { await lookUp() }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(symbol)
                    .font(.system(size: 22, weight: .semibold))
                Group {
                    if let quote {
                        Text([quote.name, quote.exchange].compactMap { $0 }.joined(separator: " · "))
                    } else if looking {
                        Text("Looking up…")
                    } else if let lookupError {
                        Text(lookupError)
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            Spacer()
            if let quote {
                VStack(alignment: .trailing, spacing: 4) {
                    Text(DisplayFormat.price(quote.price, currency: quote.currency))
                        .font(.system(size: 20, weight: .semibold).monospacedDigit())
                    ChangePill(text: DisplayFormat.signedPercent(quote.changePercent), value: quote.change)
                }
            } else if looking {
                ProgressView().controlSize(.small)
            }
        }
    }

    private func populate() {
        if let holding = store.holding(symbol) {
            sharesText = DisplayFormat.plain(holding.shares)
            costText = DisplayFormat.plain(holding.averageCost)
            noteText = holding.note
        }
        focus = .shares
    }

    @MainActor
    private func lookUp() async {
        looking = true
        defer { looking = false }
        do {
            quote = try await store.lookUpQuote(symbol)
            lookupError = nil
        } catch {
            quote = nil
            if (error as? YahooError)?.isNotFound == true {
                lookupError = "Yahoo Finance doesn't know this symbol. You can still add it."
            } else {
                lookupError = error.localizedDescription
            }
        }
    }

    private func save() {
        let position: PositionInput
        do {
            position = try PositionInput(shares: sharesText, cost: costText)
        } catch {
            errorText = error.localizedDescription
            return
        }
        let existing = store.holding(symbol)
        var holding = existing ?? Holding(symbol: symbol)
        holding.shares = position.shares
        holding.averageCost = position.cost
        holding.note = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
        store.saveHolding(holding, replacing: existing == nil ? nil : symbol)
        onClose()
    }
}
