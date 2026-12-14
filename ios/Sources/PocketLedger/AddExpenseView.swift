import SwiftUI
import LedgerCore

/// Apple Cash–style entry: big amount, keypad, one tap for merchant, card and category.
struct AddExpenseView: View {
    @Environment(Store.self) var store
    @Environment(\.dismiss) var dismiss
    @State var amount = ""
    @State var merchant = ""
    @State var cardId: String?
    @State var categoryId: String?
    @State var date = Date()
    @State var note = ""
    @State var showDetails = false
    @State var shake = 0
    @FocusState var merchantFocused: Bool

    private var cents: Int? { Money.parseCents(amount) }
    private var canSave: Bool { (cents ?? 0) > 0 && !merchant.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    VStack(spacing: 4) {
                        Text(Money.symbol(for: store.currency) + (amount.isEmpty ? "0" : amount))
                            .font(.system(size: 60, weight: .bold, design: .rounded))
                            .foregroundStyle(amount.isEmpty ? HierarchicalShapeStyle.tertiary : HierarchicalShapeStyle.primary)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .modifier(Shake(trigger: shake))
                            .accessibilityLabel("Amount \(amount.isEmpty ? "zero" : amount)")
                        Button {
                            withAnimation { showDetails.toggle() }
                        } label: {
                            Text(showDetails ? "\(store.currency) · Hide Details" : "\(store.currency) · \(dateLabel) · Add Date or Note").font(.footnote.weight(.semibold))
                        }
                    }
                    .padding(.top, 4)

                    HStack(spacing: 10) {
                        Image(systemName: "bag").foregroundStyle(.secondary)
                        TextField("Merchant", text: $merchant)
                            .textInputAutocapitalization(.words).autocorrectionDisabled()
                            .focused($merchantFocused).submitLabel(.done)
                    }
                    .padding(.horizontal, 16).frame(height: 52)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))

                    if showDetails {
                        VStack(spacing: 0) {
                            DatePicker("Date", selection: $date).padding(.horizontal, 16).frame(minHeight: 52)
                            Divider().padding(.leading, 16)
                            TextField("Note", text: $note).padding(.horizontal, 16).frame(height: 52)
                        }
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }

                    if !store.recentMerchants.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(store.recentMerchants, id: \.merchant) { r in
                                    Button {
                                        merchant = r.merchant
                                        if let c = r.categoryId { categoryId = c }
                                        merchantFocused = false
                                    } label: { Chip(title: r.merchant, selected: merchant == r.merchant) }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 2)
                        }
                    }
                    CardPicker(cardId: $cardId)
                    CategoryPicker(categoryId: $categoryId, allowAutomatic: true)
                    Keypad { key in press(key) }.padding(.top, 4)
                }
                .padding(.horizontal)
                .padding(.bottom, 12)
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("New Expense")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Add", systemImage: "checkmark") { save() }.disabled(!canSave) }
            }
            .onAppear {
                let last = UserDefaults.standard.string(forKey: "lastCardId")
                cardId = store.activeCards.first(where: { $0.id == last })?.id ?? store.activeCards.first?.id
            }
        }
        .presentationDragIndicator(.visible)
        .sensoryFeedback(.impact(weight: .light), trigger: amount)
    }

    private var dateLabel: String {
        Calendar.current.isDateInToday(date) && abs(date.timeIntervalSinceNow) < 120 ? "Now" : date.formatted(date: .abbreviated, time: .shortened)
    }

    private func press(_ key: String) {
        merchantFocused = false
        var a = amount
        switch key {
        case "del": a = String(a.dropLast())
        case ".":
            if a.contains(".") { shake += 1; return }
            a = (a.isEmpty ? "0" : a) + "."
        default:
            if let dot = a.firstIndex(of: "."), a[a.index(after: dot)...].count >= 2 { shake += 1; return }
            if !a.contains(".") && a.count >= 7 { shake += 1; return }
            a = a == "0" ? key : a + key
        }
        withAnimation(.snappy(duration: 0.2)) { amount = a }
    }

    private func save() {
        guard let cents, cents > 0 else { shake += 1; return }
        let m = merchant.trimmingCharacters(in: .whitespaces)
        guard !m.isEmpty else { merchantFocused = true; return }
        if let cardId { UserDefaults.standard.set(cardId, forKey: "lastCardId") }
        let (c, cat, d, n) = (cardId, categoryId, date, note)
        dismiss()
        Task { await store.addExpense(cents: cents, merchant: m, cardId: c, categoryId: cat, date: d, note: n) }
    }
}

struct Keypad: View {
    var onKey: (String) -> Void
    private let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", ".", "0", "del"]
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(keys, id: \.self) { k in
                Button { onKey(k) } label: {
                    Group {
                        if k == "del" { Image(systemName: "delete.left").font(.title2) }
                        else { Text(k).font(.system(size: 26, weight: .medium, design: .rounded)) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Color(.secondarySystemGroupedBackground), in: Capsule())
                    .foregroundStyle(.primary)
                }
                .buttonStyle(KeyStyle())
                .accessibilityLabel(k == "del" ? "Delete" : k)
            }
        }
    }
    struct KeyStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.scaleEffect(configuration.isPressed ? 0.95 : 1).opacity(configuration.isPressed ? 0.7 : 1)
                .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
        }
    }
}

struct Shake: ViewModifier {
    var trigger: Int
    @State var offset: CGFloat = 0
    func body(content: Content) -> some View {
        content.offset(x: offset).onChange(of: trigger) { _, _ in
            withAnimation(.spring(response: 0.08, dampingFraction: 0.2)) { offset = 8 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { withAnimation(.spring(response: 0.2, dampingFraction: 0.4)) { offset = 0 } }
        }
    }
}

/// Edit a purchase. Changing its category teaches a merchant rule.
struct ExpenseDetailView: View {
    @Environment(Store.self) var store
    @Environment(\.dismiss) var dismiss
    let original: Expense
    @State var amount = ""
    @State var merchant = ""
    @State var date = Date()
    @State var note = ""
    @State var categoryId: String?
    @State var cardId: String?
    @State var applyToSimilar = true
    @State var confirmDelete = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 6) {
                        CategoryBadge(category: store.category(categoryId), size: 64).padding(.bottom, 6)
                        TextField("0.00", text: $amount)
                            .keyboardType(.numbersAndPunctuation)
                            .font(.system(size: 46, weight: .bold, design: .rounded)).monospacedDigit()
                            .multilineTextAlignment(.center)
                        TextField("Merchant", text: $merchant).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
                        Text(sourceText).font(.footnote).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }
                Section {
                    DatePicker("Date", selection: $date)
                    TextField("Note", text: $note)
                } footer: { Text("Use a negative amount for a refund.") }
                Section("Category") {
                    CategoryPicker(categoryId: $categoryId)
                        .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
                    if categoryId != nil && categoryId != original.categoryId {
                        Toggle(isOn: $applyToSimilar) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Apply to all “\(original.merchant)”")
                                Text("Future purchases here use this category either way.").font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Section("Card") {
                    CardPicker(cardId: $cardId, noneLabel: "None")
                        .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 10, trailing: 12))
                    if let raw = original.rawCard, original.cardId == nil {
                        Text("Apple Wallet sent “\(raw)”.").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section {
                    Button("Delete Transaction", role: .destructive) { confirmDelete = true }
                        .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("Transaction")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", systemImage: "checkmark") { save() } }
            }
            .confirmationDialog("Delete this transaction?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete Transaction", role: .destructive) {
                    let e = original
                    dismiss()
                    Task { await store.delete(e) }
                }
            } message: { Text("\(original.merchant) · \(store.money(original.amountCents))") }
            .onAppear {
                amount = Money.decimalString(original.amountCents)
                merchant = original.merchant
                date = original.occurredAt
                note = original.note ?? ""
                categoryId = original.categoryId
                cardId = original.cardId
            }
        }
    }

    private var sourceText: String {
        switch original.source {
        case "wallet": return "Apple Pay"
        case "email": return "From a bank alert email"
        case "import": return "Imported from CSV"
        default: return "Added by you"
        }
    }

    private func save() {
        guard let cents = Money.parseCents(amount), cents != 0 else { store.show("Enter an amount.", .warning); return }
        let m = merchant.trimmingCharacters(in: .whitespaces)
        guard !m.isEmpty else { store.show("Enter a merchant.", .warning); return }
        var e = original
        e.amountCents = cents
        e.merchant = m
        e.merchantKey = Merchant.key(m)
        e.occurredAt = date
        e.note = note.isEmpty ? nil : note
        e.categoryId = categoryId
        e.cardId = cardId
        let edited = e, similar = applyToSimilar, orig = original
        dismiss()
        Task { await store.save(edited, original: orig, applyToSimilar: similar) }
    }
}
