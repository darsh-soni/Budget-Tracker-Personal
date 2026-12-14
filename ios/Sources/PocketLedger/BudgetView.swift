import SwiftUI
import Charts
import LedgerCore

struct BudgetView: View {
    @Environment(Store.self) var store
    @Binding var showAdd: Bool
    @State var editing = false
    @State var selectedDay: Int?
    @State var filterCategory: LedgerCore.Category?

    struct Day: Identifiable { let day: Int; let amount: Double; var id: Int { day } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    MonthSwitcher()
                    ringCard
                    if let line = perDayLine { Text(line).font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4) }
                    SectionTitle(title: "Daily Spending")
                    dailyChart
                    SectionTitle(title: "Categories")
                    categoryList
                }
                .padding(.horizontal).padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Budget")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Edit") { editing = true } }
                AddExpenseButton(showAdd: $showAdd)
            }
            .refreshable { await store.refresh() }
            .sheet(isPresented: $editing) { NavigationStack { BudgetEditorView() } }
            .navigationDestination(item: $filterCategory) { CategoryDetailView(category: $0) }
        }
    }

    private var pct: Double { store.budgetTotal > 0 ? Double(store.monthTotal) / Double(store.budgetTotal) : 0 }
    private var statusColor: Color { pct >= 1 ? .red : pct >= 0.8 ? .orange : .green }

    private var ringCard: some View {
        let left = store.budgetTotal - store.monthTotal
        return HStack(spacing: 20) {
            ZStack {
                Circle().stroke(Color(.tertiarySystemFill), lineWidth: 16)
                Circle().trim(from: 0, to: min(1, pct))
                    .stroke(statusColor, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.spring(duration: 0.8), value: pct)
                VStack(spacing: 2) {
                    Text(left < 0 ? "OVER" : "LEFT").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    Text(store.money(abs(left), compact: true)).font(.system(.title3, design: .rounded).weight(.bold)).monospacedDigit()
                        .foregroundStyle(left < 0 ? Color.red : Color.primary).minimumScaleFactor(0.6).lineLimit(1)
                }
                .padding(.horizontal, 20)
            }
            .frame(width: 140, height: 140)
            VStack(alignment: .leading, spacing: 10) {
                stat("Spent", store.money(store.monthTotal, compact: true))
                stat("Monthly budget", store.money(store.budgetTotal, compact: true))
                if store.budgetTotal > 0 {
                    Label(pct >= 1 ? "Over budget" : pct >= 0.8 ? "\(Int(pct * 100))% used" : "On track",
                          systemImage: pct >= 0.8 ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.footnote.weight(.semibold)).foregroundStyle(statusColor)
                }
            }
            Spacer(minLength: 0)
        }
        .groupedSurface(padding: 18)
    }

    private func stat(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k).font(.footnote).foregroundStyle(.secondary)
            Text(v).font(.system(.title3, design: .rounded).weight(.bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private var perDayLine: String? {
        guard store.isCurrentMonth else { return nil }
        let left = store.budgetTotal - store.monthTotal
        let daysLeft = MonthMath.days(in: store.month) - Calendar.current.component(.day, from: Date()) + 1
        guard left > 0, daysLeft > 0 else { return nil }
        return "About \(store.money(left / daysLeft)) a day for the next \(daysLeft) day\(daysLeft == 1 ? "" : "s")."
    }

    private var days: [Day] {
        let n = MonthMath.days(in: store.month)
        var totals = Array(repeating: 0, count: n)
        for e in store.expenses where e.amountCents > 0 {
            let d = Calendar.current.component(.day, from: e.occurredAt)
            if d >= 1 && d <= n { totals[d - 1] += e.amountCents }
        }
        return totals.enumerated().map { Day(day: $0.offset + 1, amount: Double($0.element) / 100) }
    }

    private var dailyChart: some View {
        let data = days
        let today = store.isCurrentMonth ? Calendar.current.component(.day, from: Date()) : data.count
        let avg = data.prefix(today).map(\.amount).reduce(0, +) / Double(max(1, today))
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                if let d = selectedDay, d >= 1, d <= data.count {
                    Text(store.money(Int(data[d - 1].amount * 100))).font(.headline).monospacedDigit()
                    Text(dayDate(d).formatted(.dateTime.month(.abbreviated).day())).font(.subheadline).foregroundStyle(.secondary)
                } else {
                    Text(store.money(Int(avg * 100))).font(.headline).monospacedDigit()
                    Text("average a day").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Chart {
                ForEach(data) { d in
                    BarMark(x: .value("Day", d.day), y: .value("Spent", d.amount), width: .ratio(0.7))
                        .foregroundStyle(d.day > today ? Color(.tertiarySystemFill) : (d.day == today || d.day == selectedDay) ? Color.accentColor : Color.accentColor.opacity(0.5))
                        .cornerRadius(3)
                }
                if avg > 0 {
                    RuleMark(y: .value("Average", avg))
                        .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                        .foregroundStyle(.secondary)
                }
            }
            .chartXSelection(value: $selectedDay)
            .chartXAxis { AxisMarks(values: [1, (data.count + 1) / 2, data.count]) }
            .chartYAxis {
                AxisMarks(position: .trailing) { value in
                    AxisGridLine()
                    AxisValueLabel { if let v = value.as(Double.self) { Text(store.money(Int(v * 100), compact: true)) } }
                }
            }
            .frame(height: 170)
        }
        .groupedSurface()
    }

    private func dayDate(_ day: Int) -> Date { Calendar.current.date(byAdding: .day, value: day - 1, to: store.month) ?? store.month }

    private var categoryList: some View {
        VStack(spacing: 0) {
            ForEach(Array(store.categories.enumerated()), id: \.element.id) { i, c in
                Button { filterCategory = c } label: { CategoryBudgetRow(category: c) }.buttonStyle(.plain)
                if i < store.categories.count - 1 { Divider().padding(.leading, 58) }
            }
            let uncategorized = store.spent(category: nil)
            if uncategorized != 0 {
                Divider().padding(.leading, 58)
                HStack(spacing: 12) {
                    CategoryTile(category: nil)
                    Text("Uncategorized")
                    Spacer()
                    Text(store.money(uncategorized)).font(.system(.body, design: .rounded).weight(.semibold)).monospacedDigit()
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

struct CategoryBudgetRow: View {
    @Environment(Store.self) var store
    let category: LedgerCore.Category
    var body: some View {
        let spent = store.spent(category: category.id)
        let budget = store.budgets[category.id] ?? 0
        let pct = budget > 0 ? Double(spent) / Double(budget) : 0
        let over = budget > 0 && spent > budget
        let near = !over && pct >= 0.8
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                CategoryTile(category: category)
                Text(category.name)
                Spacer()
                Text(store.money(spent)).font(.system(.body, design: .rounded).weight(.semibold)).monospacedDigit()
            }
            if budget > 0 {
                VStack(alignment: .leading, spacing: 5) {
                    ProgressView(value: min(1, pct)).tint(Palette.color(category))
                    HStack {
                        Text(over ? "\(store.money(spent - budget)) over" : near ? "\(Int(pct * 100))% used" : "\(store.money(budget - spent)) left")
                            .foregroundStyle(over ? Color.red : near ? Color.orange : Color.secondary)
                            .fontWeight(over || near ? .semibold : .regular)
                        Spacer()
                        Text("of \(store.money(budget, compact: true))").foregroundStyle(.secondary).monospacedDigit()
                    }
                    .font(.footnote)
                }
                .padding(.leading, 41)
            } else {
                Text("No budget set").font(.footnote).foregroundStyle(.secondary).padding(.leading, 41)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

struct CategoryDetailView: View {
    @Environment(Store.self) var store
    let category: LedgerCore.Category
    @State var selected: Expense?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                CategoryBudgetRow(category: category).background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                ExpenseSections(expenses: store.expenses.filter { $0.categoryId == category.id }, emptyText: "Nothing in \(category.name) this month") { selected = $0 }
            }
            .padding(.horizontal).padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(category.name)
        .sheet(item: $selected) { ExpenseDetailView(original: $0) }
    }
}

struct BudgetEditorView: View {
    @Environment(Store.self) var store
    @Environment(\.dismiss) var dismiss
    @State var values: [String: String] = [:]
    @State var newName = ""
    @State var newIcon = ""
    @State var newBudget = ""
    @State var saving = false
    var body: some View {
        Form {
            Section {
                ForEach(store.categories) { c in
                    HStack(spacing: 12) {
                        CategoryTile(category: c)
                        Text(c.name)
                        Spacer()
                        TextField("0.00", text: Binding(get: { values[c.id] ?? "" }, set: { values[c.id] = $0 }))
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 120).monospacedDigit()
                    }
                }
            } footer: { Text("Monthly amounts. They repeat every month, and you’ll get a notification at 80% and 100%.") }
            Section("New Category") {
                TextField("Name (e.g. Pets)", text: $newName)
                TextField("Emoji (e.g. 🐶)", text: $newIcon)
                TextField("Monthly budget", text: $newBudget).keyboardType(.decimalPad)
            }
        }
        .navigationTitle("Budgets")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", systemImage: "checkmark") {
                    saving = true
                    var parsed: [String: Int] = [:]
                    for (k, v) in values { parsed[k] = Money.parseCents(v.isEmpty ? "0" : v) ?? 0 }
                    let newCat = newName.trimmingCharacters(in: .whitespaces).isEmpty ? nil : (name: newName.trimmingCharacters(in: .whitespaces), icon: newIcon, cents: Money.parseCents(newBudget) ?? 0)
                    let budgetValues = parsed
                    Task { if await store.saveBudgets(budgetValues, newCategory: newCat) { dismiss() }; saving = false }
                }
                .disabled(saving)
            }
        }
        .onAppear { for c in store.categories { values[c.id] = Money.decimalString(store.budgets[c.id] ?? 0) } }
    }
}
