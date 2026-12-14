import SwiftUI
import LedgerCore

struct ActivityView: View {
    @Environment(Store.self) var store
    @Binding var showAdd: Bool
    @State var query = ""
    @State var cardFilter: String?      // card id, or "none"
    @State var categoryFilter: String?
    @State var results: [Expense] = []
    @State var loading = true
    @State var selected: Expense?

    private var searchKey: String { "\(query)|\(cardFilter ?? "")|\(categoryFilter ?? "")|\(store.expenses.count)" }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if cardFilter != nil || categoryFilter != nil {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                if let c = cardFilter {
                                    Button { cardFilter = nil } label: { Chip(title: (c == "none" ? "No card" : store.card(c)?.name ?? "Card") + "  ✕", selected: true) }.buttonStyle(.plain)
                                }
                                if let c = categoryFilter {
                                    Button { categoryFilter = nil } label: { Chip(title: (store.category(c)?.name ?? "Category") + "  ✕", selected: true) }.buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    Text(loading ? "Searching…" : "\(results.count)\(results.count == 300 ? "+" : "") transaction\(results.count == 1 ? "" : "s") · \(store.money(results.reduce(0) { $0 + $1.amountCents }))")
                        .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4)
                    if loading && results.isEmpty {
                        ProgressView().frame(maxWidth: .infinity).padding(40)
                    } else {
                        ExpenseSections(expenses: results, emptyText: query.isEmpty && cardFilter == nil && categoryFilter == nil ? "No transactions yet" : "No matches") { selected = $0 }
                    }
                }
                .padding(.horizontal).padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Activity")
            .searchable(text: $query, prompt: "Search merchants")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Card", selection: $cardFilter) {
                            Text("Any Card").tag(String?.none)
                            ForEach(store.cards) { c in Text(c.name).tag(String?.some(c.id)) }
                            Text("No Card").tag(String?.some("none"))
                        }
                        Picker("Category", selection: $categoryFilter) {
                            Text("Any Category").tag(String?.none)
                            ForEach(store.categories) { c in Text(c.name).tag(String?.some(c.id)) }
                        }
                    } label: {
                        Image(systemName: cardFilter == nil && categoryFilter == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                    }
                    .accessibilityLabel("Filter")
                }
                AddExpenseButton(showAdd: $showAdd)
            }
            .task(id: searchKey) {
                loading = true
                try? await Task.sleep(for: .milliseconds(250))
                if Task.isCancelled { return }
                let noCard = cardFilter == "none"
                results = await store.search(text: query, cardId: noCard ? nil : cardFilter, categoryId: categoryFilter, noCard: noCard)
                loading = false
            }
            .refreshable { await store.refresh() }
            .sheet(item: $selected, onDismiss: { results = results.map { r in store.expenses.first { $0.id == r.id } ?? r } }) { ExpenseDetailView(original: $0) }
        }
    }
}
