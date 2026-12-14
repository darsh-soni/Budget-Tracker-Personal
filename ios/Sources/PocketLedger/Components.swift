import SwiftUI
import LedgerCore

struct CategoryBadge: View {
    let category: LedgerCore.Category?
    var size: CGFloat = 40
    var body: some View {
        ZStack {
            Circle().fill(Palette.color(category))
            if let symbol = Palette.symbol(category) {
                Image(systemName: symbol).font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.white)
            } else {
                Text(category?.icon ?? "•").font(.system(size: size * 0.48))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct CategoryTile: View {
    let category: LedgerCore.Category?
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Palette.color(category))
            if let symbol = Palette.symbol(category) {
                Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
            } else {
                Text(category?.icon ?? "•").font(.system(size: 15))
            }
        }
        .frame(width: 29, height: 29)
    }
}

struct SettingsIcon: View {
    let symbol: String
    let color: Color
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 29, height: 29)
            .background(color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

/// Apple-Wallet-style card.
struct CardFace: View {
    let card: Card
    var spent: Int?
    var currency: String = "CAD"
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.cardGradient(card.color))
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(RadialGradient(colors: [.white.opacity(0.28), .clear], center: .topTrailing, startRadius: 4, endRadius: 260))
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text(card.name).font(.headline).lineLimit(1)
                    Spacer(minLength: 8)
                    if let spent { Text(Money.format(spent, currency: currency)).font(.system(.headline, design: .rounded).weight(.bold)).monospacedDigit() }
                }
                Spacer()
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 36, height: 27)
                Spacer()
                HStack(alignment: .lastTextBaseline) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(limitLabel).font(.caption2.weight(.bold)).tracking(1).opacity(0.85)
                        if let limit = card.monthlyLimitCents, limit > 0, let spent {
                            Capsule().fill(.white.opacity(0.3)).frame(width: 120, height: 5)
                                .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: 120 * min(1, Double(spent) / Double(limit)), height: 5) }
                        }
                    }
                    Spacer()
                    Text("•••• \(card.last4 ?? "····")").font(.system(.subheadline, design: .monospaced)).opacity(0.9)
                }
            }
            .padding(18)
            .foregroundStyle(.white)
        }
        .aspectRatio(1.586, contentMode: .fit)
        .shadow(color: .black.opacity(0.18), radius: 14, y: 8)
        .accessibilityElement(children: .combine)
    }
    private var limitLabel: String {
        let t = card.type == "debit" ? "DEBIT" : "CREDIT"
        if let l = card.monthlyLimitCents, l > 0 { return "\(t) · \(Money.format(l, currency: currency, compact: true)) LIMIT" }
        return t
    }
}

struct MiniCard: View {
    let hex: String?
    var selected: Bool
    var label: String
    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                if let hex {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Palette.cardGradient(hex))
                } else {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color(.tertiarySystemFill))
                    Image(systemName: "dollarsign").foregroundStyle(.secondary)
                }
            }
            .frame(width: 80, height: 50)
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(selected ? Color.accentColor : .clear, lineWidth: 3).padding(-4))
            .shadow(color: .black.opacity(hex == nil ? 0 : 0.15), radius: 4, y: 2)
            .offset(y: selected ? -2 : 0)
            Text(label).font(.caption).fontWeight(selected ? .semibold : .regular).foregroundStyle(selected ? .primary : .secondary).lineLimit(1).frame(width: 84)
        }
        .padding(.top, 6)
        .animation(.spring(duration: 0.25), value: selected)
    }
}

struct CardPicker: View {
    @Environment(Store.self) var store
    @Binding var cardId: String?
    var noneLabel = "Cash"
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(store.activeCards) { c in
                    Button { cardId = c.id } label: { MiniCard(hex: c.color, selected: cardId == c.id, label: c.name) }.buttonStyle(.plain)
                }
                Button { cardId = nil } label: { MiniCard(hex: nil, selected: cardId == nil, label: noneLabel) }.buttonStyle(.plain)
            }
            .padding(.horizontal, 2)
        }
        .sensoryFeedback(.selection, trigger: cardId)
    }
}

struct Chip: View {
    let title: String
    var category: LedgerCore.Category? = nil
    var symbol: String? = nil
    var symbolColor: Color = .indigo
    var selected: Bool
    var body: some View {
        HStack(spacing: 7) {
            if let category { CategoryBadge(category: category, size: 24) }
            else if let symbol { Image(systemName: symbol).font(.caption.weight(.semibold)).foregroundStyle(.white).frame(width: 24, height: 24).background(symbolColor, in: Circle()) }
            Text(title).font(.subheadline)
        }
        .padding(.leading, category == nil && symbol == nil ? 14 : 8)
        .padding(.trailing, 14)
        .frame(height: 38)
        .background(selected ? Color.accentColor : Color(.secondarySystemGroupedBackground), in: Capsule())
        .foregroundStyle(selected ? Color.white : Color.primary)
        .overlay(Capsule().stroke(Color(.separator).opacity(selected ? 0 : 0.6), lineWidth: 0.5))
    }
}

struct CategoryPicker: View {
    @Environment(Store.self) var store
    @Binding var categoryId: String?
    var allowAutomatic = false
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if allowAutomatic {
                    Button { categoryId = nil } label: { Chip(title: "Automatic", symbol: "sparkles", selected: categoryId == nil) }.buttonStyle(.plain)
                }
                ForEach(store.categories) { c in
                    Button { categoryId = c.id } label: { Chip(title: c.name, category: c, selected: categoryId == c.id) }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 2)
        }
        .sensoryFeedback(.selection, trigger: categoryId)
    }
}

struct ExpenseRow: View {
    @Environment(Store.self) var store
    let expense: Expense
    var showCard = true
    var body: some View {
        HStack(spacing: 12) {
            CategoryBadge(category: store.category(expense.categoryId))
            VStack(alignment: .leading, spacing: 2) {
                Text(expense.merchant).font(.body).lineLimit(1)
                Text(subtitle).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(store.money(expense.amountCents, signed: expense.amountCents < 0))
                    .font(.system(.body, design: .rounded).weight(.semibold)).monospacedDigit()
                    .foregroundStyle(expense.amountCents < 0 ? Color.green : Color.primary)
                if let badge = sourceBadge { Text(badge).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
    private var subtitle: String {
        let first: String
        if showCard {
            if let c = store.card(expense.cardId) { first = c.name }
            else if let raw = expense.rawCard { first = "\(raw) · not linked" }
            else { first = "No card" }
        } else { first = store.category(expense.categoryId)?.name ?? "Uncategorized" }
        return "\(first) · \(expense.occurredAt.formatted(date: .omitted, time: .shortened))"
    }
    private var sourceBadge: String? {
        switch expense.source { case "wallet": return "Apple Pay"; case "email": return "Bank alert"; default: return nil }
    }
}

/// Day-grouped list in inset cards, for use inside ScrollViews.
struct ExpenseSections: View {
    @Environment(Store.self) var store
    let expenses: [Expense]
    var showCard = true
    var emptyText = "No transactions yet."
    var onSelect: (Expense) -> Void
    private var groups: [(day: Date, items: [Expense])] {
        let cal = Calendar.current
        let dict = Dictionary(grouping: expenses) { cal.startOfDay(for: $0.occurredAt) }
        return dict.keys.sorted(by: >).map { ($0, dict[$0]!.sorted { $0.occurredAt > $1.occurredAt }) }
    }
    var body: some View {
        if expenses.isEmpty {
            ContentUnavailableView(emptyText, systemImage: "list.bullet.rectangle")
                .frame(maxWidth: .infinity).groupedSurface(padding: 8)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(groups, id: \.day) { g in
                    HStack {
                        Text(dayTitle(g.day))
                        Spacer()
                        Text(store.money(g.items.reduce(0) { $0 + $1.amountCents })).monospacedDigit()
                    }
                    .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    .padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 7)
                    VStack(spacing: 0) {
                        ForEach(Array(g.items.enumerated()), id: \.element.id) { i, e in
                            Button { onSelect(e) } label: { ExpenseRow(expense: e, showCard: showCard).padding(.horizontal, 16).padding(.vertical, 8) }
                                .buttonStyle(.plain)
                            if i < g.items.count - 1 { Divider().padding(.leading, 68) }
                        }
                    }
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
            }
        }
    }
}

func dayTitle(_ day: Date) -> String {
    let cal = Calendar.current
    if cal.isDateInToday(day) { return "Today" }
    if cal.isDateInYesterday(day) { return "Yesterday" }
    return day.formatted(.dateTime.weekday(.wide).month(.wide).day())
}

struct MonthSwitcher: View {
    @Environment(Store.self) var store
    var body: some View {
        HStack(spacing: 4) {
            Button { Task { await store.changeMonth(by: -1) } } label: { Image(systemName: "chevron.left").frame(width: 36, height: 36) }
                .accessibilityLabel("Previous month")
            Text(store.month.formatted(.dateTime.month(.wide).year())).font(.subheadline.weight(.semibold)).frame(minWidth: 120)
            Button { Task { await store.changeMonth(by: 1) } } label: { Image(systemName: "chevron.right").frame(width: 36, height: 36) }
                .disabled(store.isCurrentMonth)
                .accessibilityLabel("Next month")
        }
        .padding(.horizontal, 4)
        .background(.regularMaterial, in: Capsule())
    }
}

struct SectionTitle: View {
    let title: String
    var trailing: String? = nil
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title3.weight(.bold))
            Spacer()
            if let trailing { Text(trailing).font(.subheadline).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 4).padding(.top, 10)
    }
}

/// "$1,234.56" with a small currency sign and raised cents.
struct BigAmount: View {
    let cents: Int
    let currency: String
    var size: CGFloat = 46
    var body: some View {
        let whole = abs(cents) / 100, frac = abs(cents) % 100
        let f = NumberFormatter(); f.numberStyle = .decimal; f.locale = Locale(identifier: "en_CA")
        let wholeText = (cents < 0 ? "−" : "") + (f.string(from: NSNumber(value: whole)) ?? "\(whole)")
        return HStack(alignment: .firstTextBaseline, spacing: 1) {
            Text(Money.symbol(for: currency)).font(.system(size: size * 0.6, weight: .bold, design: .rounded)).foregroundStyle(.secondary)
            Text(wholeText).font(.system(size: size, weight: .bold, design: .rounded))
            Text(String(format: ".%02d", frac)).font(.system(size: size * 0.5, weight: .bold, design: .rounded)).baselineOffset(size * 0.36)
        }
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Money.format(cents, currency: currency))
    }
}
