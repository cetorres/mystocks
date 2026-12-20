import SwiftUI

/// Edits shares, average cost and note for a symbol already in the list (inside the panel).
/// New symbols are added in the Add Stock window.
struct EditHoldingView: View {
    @Environment(PortfolioStore.self) private var store
    let symbol: String

    @State private var symbolText = ""
    @State private var sharesText = ""
    @State private var costText = ""
    @State private var noteText = ""
    @State private var errorText: String?
    @FocusState private var focus: Field?

    private enum Field: Hashable { case symbol, shares, cost, note }

    var body: some View {
        let quote = store.quotes[symbol]

        VStack(spacing: 0) {
            NavHeader(title: "Edit \(symbol)", subtitle: quote?.name) {
                goBack()
            }
            Divider().padding(.horizontal, 12)

            Form {
                Section {
                    TextField("Symbol", text: $symbolText)
                        .focused($focus, equals: .symbol)
                    TextField("Shares", text: $sharesText, prompt: Text("0"))
                        .focused($focus, equals: .shares)
                    TextField("Average cost per share", text: $costText, prompt: Text("0.00"))
                        .focused($focus, equals: .cost)
                } header: {
                    Text("Position")
                } footer: {
                    PositionSummary(sharesText: sharesText, costText: costText, quote: quote)
                }

                Section("Note") {
                    TextField("Note", text: $noteText, prompt: Text("Optional, e.g. bought in the 2024 dip"), axis: .vertical)
                        .lineLimit(2...4)
                        .labelsHidden()
                        .focused($focus, equals: .note)
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)

            if let errorText {
                NoticeBar(text: errorText, systemImage: "exclamationmark.circle.fill")
            }

            HStack(spacing: 8) {
                Button("Delete", role: .destructive) {
                    store.route = .list
                    store.requestDelete(symbol)
                }
                Spacer()
                Button("Cancel") { goBack() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
        .onAppear(perform: populate)
    }

    private func populate() {
        if let holding = store.holding(symbol) {
            symbolText = holding.symbol
            sharesText = DisplayFormat.plain(holding.shares)
            costText = DisplayFormat.plain(holding.averageCost)
            noteText = holding.note
        } else {
            symbolText = symbol
        }
        focus = .shares
    }

    private func goBack() {
        store.route = store.holding(symbol) == nil ? .list : .detail(symbol)
    }

    private func save() {
        let newSymbol = symbolText.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !newSymbol.isEmpty else {
            errorText = "Enter a symbol."
            return
        }
        let position: PositionInput
        do {
            position = try PositionInput(shares: sharesText, cost: costText)
        } catch {
            errorText = error.localizedDescription
            return
        }

        let existing = store.holding(symbol)
        var holding = existing ?? Holding(symbol: newSymbol)
        holding.symbol = newSymbol
        holding.shares = position.shares
        holding.averageCost = position.cost
        holding.note = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
        store.saveHolding(holding, replacing: existing == nil ? nil : symbol)
        store.route = .detail(newSymbol)
    }
}

// MARK: - Shared by the edit page and the Add Stock window

/// The shares and average cost fields, checked and parsed. An empty field counts as 0.
struct PositionInput {
    let shares: Double
    let cost: Double

    struct InvalidField: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    init(shares sharesText: String, cost costText: String) throws {
        let sharesInput = sharesText.trimmingCharacters(in: .whitespaces)
        let costInput = costText.trimmingCharacters(in: .whitespaces)
        guard let shares = sharesInput.isEmpty ? 0 : DisplayFormat.parseNumber(sharesInput), shares >= 0 else {
            throw InvalidField(message: "Shares must be a number, like 100 or 12.5.")
        }
        guard let cost = costInput.isEmpty ? 0 : DisplayFormat.parseNumber(costInput), cost >= 0 else {
            throw InvalidField(message: "Average cost must be a number, like 420.12.")
        }
        self.shares = shares
        self.cost = cost
    }
}

/// Cost basis and what the position is worth now, shown under the shares and cost fields.
struct PositionSummary: View {
    let sharesText: String
    let costText: String
    let quote: Quote?

    var body: some View {
        let shares = DisplayFormat.parseNumber(sharesText) ?? 0
        let cost = DisplayFormat.parseNumber(costText) ?? 0
        if shares > 0 {
            let currency = quote?.currency ?? "USD"
            VStack(alignment: .leading, spacing: 2) {
                if cost > 0 {
                    Text("Cost basis \(DisplayFormat.money(shares * cost, currency: currency))")
                }
                if let quote {
                    let value = shares * quote.price
                    if cost > 0 {
                        let gain = value - shares * cost
                        Text("Worth \(DisplayFormat.money(value, currency: currency)) now, \(DisplayFormat.signedMoney(gain, currency: currency)) (\(DisplayFormat.signedPercent(gain / (shares * cost) * 100)))")
                    } else {
                        Text("Worth \(DisplayFormat.money(value, currency: currency)) now")
                    }
                }
            }
            .font(.callout.monospacedDigit())
            .foregroundStyle(.secondary)
        } else {
            Text("Leave shares at 0 to just watch the price.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}
