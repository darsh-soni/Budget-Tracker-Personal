import SwiftUI
import LedgerCore

struct AliasPrompt: Identifiable { let raw: String; var id: String { raw } }

struct WalletView: View {
    @Environment(Store.self) var store
    @Binding var showAdd: Bool
    @State var selected: Expense?
    @State var linkPrompt: AliasPrompt?
    @State var newCard = false
    @State var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    MonthSwitcher()
                    SpendingHero()
                    ForEach(store.unknownCards) { u in
                        Button { linkPrompt = AliasPrompt(raw: u.raw) } label: { UnknownCardBanner(card: u) }.buttonStyle(.plain)
                    }
                    if store.profile.lastWalletAt == nil && !store.activeCards.isEmpty {
                        NavigationLink { WalletSetupView() } label: {
                            Banner(symbol: "bolt.fill", color: .black, title: "Log Apple Pay automatically", text: "Set up the Shortcuts automation in about 2 minutes.")
                        }.buttonStyle(.plain)
                    }
                    HStack {
                        SectionTitle(title: "Cards", trailing: store.activeCards.isEmpty ? nil : "\(store.activeCards.count)")
                        Button { newCard = true } label: { Image(systemName: "plus.circle.fill").font(.title3) }.padding(.top, 10).accessibilityLabel("Add card")
                    }
                    CardStack { path.append($0) }
                    SectionTitle(title: "Latest Transactions")
                    ExpenseSections(expenses: Array(store.expenses.prefix(50)), emptyText: "Nothing yet this month") { selected = $0 }
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Wallet")
            .toolbar { AddExpenseButton(showAdd: $showAdd) }
            .navigationDestination(for: Card.self) { CardDetailView(cardId: $0.id) }
            .refreshable { await store.refresh() }
            .sheet(item: $selected) { ExpenseDetailView(original: $0) }
            .sheet(item: $linkPrompt) { LinkCardView(alias: $0.raw) }
            .sheet(isPresented: $newCard) { CardEditorView(card: nil, alias: nil) }
            .overlay { if !store.hasLoaded { ProgressView() } }
        }
    }
}

struct SpendingHero: View {
    @Environment(Store.self) var store
    var body: some View {
        let total = store.monthTotal
        let byCat = Dictionary(grouping: store.expenses.filter { $0.amountCents > 0 }, by: { $0.categoryId ?? "" })
            .map { (id: $0.key, cents: $0.value.reduce(0) { $0 + $1.amountCents }) }
            .sorted { $0.cents > $1.cents }
        let positive = max(1, byCat.reduce(0) { $0 + $1.cents })
        return VStack(alignment: .leading, spacing: 6) {
            Text("\(store.month.formatted(.dateTime.month(.wide))) Spending").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            BigAmount(cents: total, currency: store.currency)
            Text(subtitle(total)).font(.subheadline).foregroundStyle(.secondary)
            if !byCat.isEmpty {
                GeometryReader { geo in
                    HStack(spacing: 2) {
                        ForEach(byCat, id: \.id) { item in
                            Rectangle().fill(Palette.color(store.category(item.id)))
                                .frame(width: max(4, (geo.size.width - CGFloat(byCat.count - 1) * 2) * CGFloat(item.cents) / CGFloat(positive)))
                        }
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 10)
                .padding(.top, 10)
                .accessibilityHidden(true)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible())], alignment: .leading, spacing: 10) {
                    ForEach(byCat.prefix(6), id: \.id) { item in
                        HStack(spacing: 7) {
                            Circle().fill(Palette.color(store.category(item.id))).frame(width: 8, height: 8)
                            Text(store.category(item.id)?.name ?? "Uncategorized").foregroundStyle(.secondary).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(store.money(item.cents, compact: true)).fontWeight(.semibold).monospacedDigit()
                        }
                        .font(.subheadline)
                    }
                }
                .padding(.top, 8)
            }
        }
        .groupedSurface(padding: 20)
    }
    private func subtitle(_ total: Int) -> String {
        let n = store.expenses.count
        let purchases = "\(n) purchase\(n == 1 ? "" : "s")"
        guard store.budgetTotal > 0 else { return purchases }
        return "\(Int((Double(total) / Double(store.budgetTotal) * 100).rounded()))% of \(store.money(store.budgetTotal, compact: true)) budget · \(purchases)"
    }
}

/// Overlapping Apple-Wallet-style stack. Tap a card to open it.
struct CardStack: View {
    @Environment(Store.self) var store
    var onSelect: (Card) -> Void
    private let peek: CGFloat = 62
    var body: some View {
        let cards = store.activeCards
        if cards.isEmpty {
            ContentUnavailableView("No Cards Yet", systemImage: "creditcard", description: Text("Add the cards you pay with. Use the names Apple Wallet shows."))
                .groupedSurface(padding: 8)
        } else {
            GeometryReader { geo in
                ZStack(alignment: .top) {
                    ForEach(Array(cards.enumerated()), id: \.element.id) { i, card in
                        CardFace(card: card, spent: store.spent(card: card.id), currency: store.currency)
                            .offset(y: CGFloat(i) * peek)
                            .onTapGesture { onSelect(card) }
                            .accessibilityAddTraits(.isButton)
                    }
                }
                .frame(width: geo.size.width)
            }
            .aspectRatio(1.586, contentMode: .fit)
            .padding(.bottom, CGFloat(cards.count - 1) * peek)
        }
    }
}

struct Banner: View {
    let symbol: String, color: Color, title: String, text: String
    var body: some View {
        HStack(spacing: 12) {
            SettingsIcon(symbol: symbol, color: color).scaleEffect(1.2)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(text).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .groupedSurface(padding: 14)
    }
}

struct UnknownCardBanner: View {
    let card: UnknownCard
    var body: some View {
        Banner(symbol: "link", color: .blue, title: "New card from Apple Wallet",
               text: "“\(card.raw)” · \(card.count) purchase\(card.count == 1 ? "" : "s"). Tap to link it.")
    }
}

struct CardDetailView: View {
    @Environment(Store.self) var store
    let cardId: String
    @State var selected: Expense?
    @State var editing = false
    var body: some View {
        if let card = store.card(cardId) {
            let list = store.expenses.filter { $0.cardId == card.id }
            let spent = list.reduce(0) { $0 + $1.amountCents }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(store.month.formatted(.dateTime.month(.wide).year())).font(.subheadline).foregroundStyle(.secondary)
                    CardFace(card: card, spent: spent, currency: store.currency)
                    HStack(spacing: 0) {
                        stat("Spent", store.money(spent, compact: true))
                        Divider().frame(height: 34)
                        if let limit = card.monthlyLimitCents, limit > 0 {
                            stat(spent > limit ? "Over limit" : "Left", store.money(abs(limit - spent), compact: true), color: spent > limit ? .red : .primary)
                        } else { stat("Limit", "None") }
                        Divider().frame(height: 34)
                        stat("Purchases", "\(list.count)")
                    }
                    .groupedSurface(padding: 14)
                    SectionTitle(title: "Latest Transactions")
                    ExpenseSections(expenses: list, showCard: false, emptyText: "No purchases on this card this month") { selected = $0 }
                }
                .padding(.horizontal).padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(card.name)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Edit") { editing = true } } }
            .sheet(item: $selected) { ExpenseDetailView(original: $0) }
            .sheet(isPresented: $editing) { CardEditorView(card: card, alias: nil) }
        } else {
            ContentUnavailableView("Card Removed", systemImage: "creditcard")
        }
    }
    private func stat(_ k: String, _ v: String, color: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(k).font(.footnote).foregroundStyle(.secondary)
            Text(v).font(.system(.title3, design: .rounded).weight(.bold)).monospacedDigit().foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 8)
    }
}

struct LinkCardView: View {
    @Environment(Store.self) var store
    @Environment(\.dismiss) var dismiss
    let alias: String
    @State var creating = false
    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(store.activeCards) { c in
                        Button {
                            Task { await store.link(alias: alias, to: c.id); dismiss() }
                        } label: {
                            HStack(spacing: 12) {
                                RoundedRectangle(cornerRadius: 5).fill(Palette.cardGradient(c.color)).frame(width: 46, height: 29)
                                Text(c.name).foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                            }
                        }
                    }
                } header: {
                    Text("Apple Wallet calls this card “\(alias)”. Which of your cards is it? You’ll only be asked once.").textCase(nil)
                }
                Section { Button { creating = true } label: { Label("New Card", systemImage: "plus") } }
            }
            .navigationTitle("Link Card")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .sheet(isPresented: $creating, onDismiss: { dismiss() }) { CardEditorView(card: nil, alias: alias) }
        }
    }
}
