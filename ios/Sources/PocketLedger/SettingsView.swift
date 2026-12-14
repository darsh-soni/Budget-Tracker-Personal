import SwiftUI
import UIKit
import UniformTypeIdentifiers
import LedgerCore

struct SettingsView: View {
    @Environment(Store.self) var store
    @State var notificationsAllowed = true
    @State var exportURL: URL?
    @State var exporting = false
    @State var confirmSignOut = false

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        Text(String(store.session?.email.first ?? "?").uppercased())
                            .font(.system(size: 26, weight: .bold, design: .rounded)).foregroundStyle(.white)
                            .frame(width: 58, height: 58)
                            .background(LinearGradient(colors: [Color(hex: "#a5b4fc"), Color(hex: "#4338ca")], startPoint: .top, endPoint: .bottom), in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.session?.email ?? "").font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                            Text("Pocket Ledger account").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
                Section("Capture") {
                    NavigationLink { WalletSetupView() } label: {
                        row("Apple Wallet", "bolt.fill", .black, value: store.profile.lastWalletAt.map { $0.formatted(.relative(presentation: .named)) } ?? "Not set up")
                    }
                    NavigationLink { EmailCaptureView() } label: { row("Bank Alert Emails", "envelope.fill", .blue) }
                    NavigationLink { ImportView() } label: { row("Import Bank CSV", "tray.and.arrow.down.fill", .green) }
                }
                Section("Organize") {
                    NavigationLink { CardsListView() } label: { row("Cards", "creditcard.fill", .blue, value: "\(store.activeCards.count)") }
                    NavigationLink { BudgetEditorView() } label: { row("Categories & Budgets", "chart.pie.fill", .orange) }
                    NavigationLink { RulesView() } label: {
                        let n = store.rules.filter { $0.source == "user" }.count
                        row("Auto-Categorize", "tag.fill", .purple, value: n > 0 ? "\(n)" : nil)
                    }
                    Picker(selection: Binding(get: { store.currency }, set: { code in Task { await store.setCurrency(code) } })) {
                        ForEach(["CAD", "USD", "EUR", "GBP", "AUD"], id: \.self) { Text($0).tag($0) }
                    } label: { Label { Text("Currency") } icon: { SettingsIcon(symbol: "dollarsign", color: .teal) } }
                }
                Section {
                    if !notificationsAllowed {
                        Button {
                            Task {
                                if await Notifier.requestPermission() { notificationsAllowed = true }
                                else if let url = URL(string: UIApplication.openSettingsURLString) { await UIApplication.shared.open(url) }
                            }
                        } label: { row("Allow Notifications", "bell.badge.fill", .red) }
                    }
                    Toggle(isOn: $store.notifyPurchases) { Label { Text("New purchases") } icon: { SettingsIcon(symbol: "bell.fill", color: .red) } }
                    Toggle(isOn: $store.notifyBudgets) { Label { Text("Budget alerts") } icon: { SettingsIcon(symbol: "exclamationmark.triangle.fill", color: .orange) } }
                } header: { Text("Notifications") } footer: {
                    Text("Ledger checks for new purchases when you open it and in the background every so often. iOS decides exactly when.")
                }
                Section {
                    if let exportURL {
                        ShareLink(item: exportURL) { row("Share Export", "square.and.arrow.up", .gray) }
                    } else {
                        Button {
                            exporting = true
                            Task { exportURL = await store.exportCSV(); exporting = false }
                        } label: {
                            HStack { row("Export Transactions (CSV)", "square.and.arrow.up", .gray); if exporting { ProgressView() } }
                        }
                        .disabled(exporting)
                    }
                    Link(destination: LedgerConfig.webAppURL) { row("Open Web Version", "safari.fill", .blue) }
                }
                Section {
                    Button("Sign Out", role: .destructive) { confirmSignOut = true }.frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("Settings")
            .task { notificationsAllowed = await Notifier.isAuthorized() }
            .onChange(of: store.notifyPurchases) { _, v in UserDefaults.standard.set(v, forKey: "notifyPurchases") }
            .onChange(of: store.notifyBudgets) { _, v in UserDefaults.standard.set(v, forKey: "notifyBudgets") }
            .confirmationDialog("Sign out of Pocket Ledger?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Sign Out", role: .destructive) { store.signOut() }
            }
        }
    }

    private func row(_ title: String, _ symbol: String, _ color: Color, value: String? = nil) -> some View {
        HStack {
            Label { Text(title).foregroundStyle(Color.primary) } icon: { SettingsIcon(symbol: symbol, color: color) }
            Spacer()
            if let value { Text(value).foregroundStyle(.secondary) }
        }
    }
}

// MARK: - Cards

struct CardsListView: View {
    @Environment(Store.self) var store
    @State var editing: Card?
    @State var adding = false
    var body: some View {
        List {
            Section {
                ForEach(store.cards) { c in
                    Button { editing = c } label: {
                        HStack(spacing: 12) {
                            RoundedRectangle(cornerRadius: 5).fill(Palette.cardGradient(c.color)).frame(width: 46, height: 29)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.name + (c.archived ? " (archived)" : "")).foregroundStyle(.primary)
                                Text(detail(c)).font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        .opacity(c.archived ? 0.5 : 1)
                    }
                }
            } footer: { Text("Name each card the way Apple Wallet does (for example “Amex Cobalt”) so purchases match automatically.") }
        }
        .overlay { if store.cards.isEmpty { ContentUnavailableView("No Cards", systemImage: "creditcard", description: Text("Add the cards you pay with.")) } }
        .navigationTitle("Cards")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { adding = true } label: { Image(systemName: "plus") } } }
        .sheet(item: $editing) { CardEditorView(card: $0, alias: nil) }
        .sheet(isPresented: $adding) { CardEditorView(card: nil, alias: nil) }
    }
    private func detail(_ c: Card) -> String {
        var s = c.type == "debit" ? "Debit" : "Credit"
        if let l = c.last4 { s += " ·· \(l)" }
        if let lim = c.monthlyLimitCents, lim > 0 { s += " · \(store.money(lim, compact: true)) limit" }
        return s
    }
}

struct CardEditorView: View {
    @Environment(Store.self) var store
    @Environment(\.dismiss) var dismiss
    let card: Card?
    let alias: String?
    @State var draft = Card()
    @State var limit = ""
    @State var saving = false
    @State var confirmDelete = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    CardFace(card: draft, currency: store.currency).padding(.vertical, 6)
                        .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                }
                if let alias {
                    Section { Text("Apple Wallet purchases from “\(alias)” will be linked to this card.").font(.footnote).foregroundStyle(.secondary) }
                }
                Section {
                    LabeledContent("Name") { TextField("Amex Cobalt", text: $draft.name).multilineTextAlignment(.trailing) }
                    LabeledContent("Last 4") {
                        TextField("Optional", text: Binding(get: { draft.last4 ?? "" }, set: { draft.last4 = String($0.filter(\.isNumber).prefix(4)) }))
                            .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Monthly limit") { TextField("None", text: $limit).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                    Picker("Type", selection: $draft.type) { Text("Credit").tag("credit"); Text("Debit").tag("debit") }.pickerStyle(.segmented)
                }
                Section("Color") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                        ForEach(Palette.cardSwatches, id: \.self) { hex in
                            Button { draft.color = hex } label: {
                                Circle().fill(Color(hex: hex)).frame(width: 38, height: 38)
                                    .overlay { if draft.color.lowercased() == hex { Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(.white) } }
                                    .overlay(Circle().stroke(draft.color.lowercased() == hex ? Color(hex: hex) : .clear, lineWidth: 2.5).padding(-5))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Color \(hex)")
                        }
                    }
                    .padding(.vertical, 6)
                }
                if card != nil {
                    Section { Toggle("Archived", isOn: $draft.archived) } footer: { Text("Archived cards are hidden from Wallet and quick entry.") }
                    Section { Button("Delete Card", role: .destructive) { confirmDelete = true }.frame(maxWidth: .infinity) }
                }
            }
            .navigationTitle(card == nil ? "New Card" : "Card Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark") {
                        saving = true
                        var c = draft
                        c.name = c.name.trimmingCharacters(in: .whitespaces)
                        c.monthlyLimitCents = limit.isEmpty ? nil : Money.parseCents(limit).map { max(0, $0) }
                        if c.last4?.isEmpty == true { c.last4 = nil }
                        let finalCard = c
                        Task { if await store.save(card: finalCard, linkingAlias: alias) { dismiss() }; saving = false }
                    }
                    .disabled(saving || draft.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .confirmationDialog("Delete this card?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete Card", role: .destructive) { if let card { dismiss(); Task { await store.deleteCard(card) } } }
            } message: { Text("Its transactions are kept and become unassigned.") }
            .onAppear {
                if let card { draft = card; limit = card.monthlyLimitCents.map(Money.decimalString) ?? "" }
                else { draft = Card(name: alias ?? "", color: Palette.cardSwatches[store.cards.count % Palette.cardSwatches.count]) }
            }
        }
    }
}

// MARK: - Apple Wallet setup

struct WalletSetupView: View {
    @Environment(Store.self) var store
    @State var showKey = false
    @State var testing = false
    @State var result: (ok: Bool, message: String)?
    @State var confirmRegen = false

    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    SettingsIcon(symbol: "bolt.fill", color: .black).scaleEffect(2.2).frame(height: 70)
                    Text("Apple Wallet").font(.title2.bold())
                    Text("A Shortcuts automation sends every Apple Pay tap to Ledger in the background. Nothing opens when you pay.")
                        .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    if let last = store.profile.lastWalletAt {
                        Label("Receiving · last purchase \(last.formatted(.relative(presentation: .named)))", systemImage: "circle.fill")
                            .font(.footnote.weight(.semibold)).foregroundStyle(.green)
                    } else {
                        Text("Waiting for the first purchase").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity).padding(.vertical, 8)
                .listRowBackground(Color.clear)
            }
            Section("Endpoint") {
                Text(LedgerConfig.walletEndpoint.absoluteString).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                Button { copy(LedgerConfig.walletEndpoint.absoluteString) } label: { Label("Copy URL", systemImage: "doc.on.doc") }
            }
            Section("X-Api-Key") {
                Text(showKey ? store.profile.apiToken : String(repeating: "•", count: 24) + String(store.profile.apiToken.suffix(4)))
                    .font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                Button { copy(store.profile.apiToken) } label: { Label("Copy Key", systemImage: "doc.on.doc") }
                Button { showKey.toggle() } label: { Label(showKey ? "Hide Key" : "Show Key", systemImage: showKey ? "eye.slash" : "eye") }
                Button(role: .destructive) { confirmRegen = true } label: { Label("Regenerate Key", systemImage: "arrow.clockwise") }
            }
            Section {
                Button {
                    testing = true
                    Task { result = await store.testWallet(); testing = false }
                } label: { HStack { Label("Send Test Transaction", systemImage: "paperplane"); Spacer(); if testing { ProgressView() } } }
                .disabled(testing)
            } footer: {
                if let result { Text((result.ok ? "✓ " : "✕ ") + result.message).foregroundStyle(result.ok ? Color.green : Color.red) }
                else { Text("Uses your key exactly like the Shortcut does, but nothing is saved.") }
            }
            Section("Set up the automation") {
                step(1, "Open Shortcuts → Automation", "Tap ＋, then choose Transaction from the list (or search for it). Needs iOS 17 or later.")
                step(2, "Pick your cards", "Select the cards to track. Leave Category and Merchant as Any. Choose Run Immediately, then Next → New Blank Automation.")
                step(3, "Add “Get Contents of URL”", "Paste the endpoint URL. Tap › and set Method to POST. Add a header: X-Api-Key = your key.")
                step(4, "JSON body", "Request Body: JSON. Add three Text fields: amount = Shortcut Input → Amount, merchant = Shortcut Input → Merchant, card = Shortcut Input → Card or Pass.")
                step(5, "Done", "Your next Apple Pay tap appears in Ledger within seconds.")
            }
            Section {
                NavigationLink { EmailCaptureView() } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("A card never shows up?").font(.subheadline.weight(.semibold))
                        Text("Some cards (often Interac debit) don’t trigger the Transaction automation. Catch those from your bank’s alert emails instead.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Apple Wallet")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Regenerate your key?", isPresented: $confirmRegen, titleVisibility: .visible) {
            Button("Regenerate Key", role: .destructive) { Task { await store.regenerateKey(); showKey = true } }
        } message: { Text("Your Shortcut and email script stop working until you paste the new key into them.") }
    }

    private func copy(_ s: String) { UIPasteboard.general.string = s; store.show("Copied") }

    private func step(_ n: Int, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(n)").font(.subheadline.weight(.bold)).foregroundStyle(.white).frame(width: 26, height: 26).background(Color.accentColor, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(text).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Email capture

struct EmailCaptureView: View {
    @Environment(Store.self) var store
    private let scriptURL = URL(string: "https://github.com/darsh-soni/Budget-Tracker-Personal/blob/main/integrations/gmail/Code.gs")!
    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    SettingsIcon(symbol: "envelope.fill", color: .blue).scaleEffect(2.2).frame(height: 70)
                    Text("Bank Alert Emails").font(.title2.bold())
                    Text("A small Google Apps Script in your Gmail reads bank alerts every 5 minutes and logs them here. It catches purchases Apple Pay misses, like RBC debit.")
                        .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 8).listRowBackground(Color.clear)
            }
            Section("What it reads") {
                Label("RBC “Withdrawal Warning” emails (debit purchases)", systemImage: "building.columns")
                Label("Card purchase alerts that list an amount and merchant", systemImage: "creditcard")
                Label("Skips transfers between your own accounts", systemImage: "arrow.left.arrow.right")
            }
            Section("Set it up (5 minutes, on a computer)") {
                Text("1. Go to script.google.com and create a new project.")
                Text("2. Replace the code with Code.gs from the repository.")
                Link(destination: scriptURL) { Label("Open Code.gs on GitHub", systemImage: "arrow.up.right.square") }
                Text("3. Project Settings → Script Properties → add LEDGER_API_KEY with your key.")
                Button { UIPasteboard.general.string = store.profile.apiToken; store.show("Key copied") } label: { Label("Copy My Key", systemImage: "doc.on.doc") }
                Text("4. Run setup once and allow access to Gmail. It then runs by itself every 5 minutes.")
            }
            Section {
                Text("RBC alerts don’t include the store name, so they arrive as “RBC Debit purchase”. Tap one to rename it and pick a category. Purchases already logged from Apple Pay are skipped.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Bank Alert Emails")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Rules

struct RulesView: View {
    @Environment(Store.self) var store
    @State var keyword = ""
    @State var categoryId: String?
    var body: some View {
        List {
            Section {
                TextField("Keyword (e.g. farmers market)", text: $keyword).textInputAutocapitalization(.never)
                Picker("Category", selection: $categoryId) {
                    Text("Choose").tag(String?.none)
                    ForEach(store.categories) { c in Text(c.name).tag(String?.some(c.id)) }
                }
                Button("Add Rule") {
                    guard let categoryId else { return }
                    let k = keyword
                    keyword = ""
                    Task { await store.addRule(keyword: k, categoryId: categoryId) }
                }
                .disabled(keyword.trimmingCharacters(in: .whitespaces).count < 2 || categoryId == nil)
            } header: { Text("New rule") } footer: {
                Text("When a merchant name contains a keyword, it gets that category. Your rules win over the \(store.rules.filter { $0.source != "user" }.count) built-in ones.")
            }
            Section("Your rules") {
                let mine = store.rules.filter { $0.source == "user" }.sorted { $0.keyword < $1.keyword }
                if mine.isEmpty { Text("Change a transaction’s category and it’s remembered here.").foregroundStyle(.secondary) }
                ForEach(mine) { r in
                    HStack(spacing: 12) {
                        CategoryTile(category: store.category(r.categoryId))
                        VStack(alignment: .leading) {
                            Text(r.keyword)
                            Text(store.category(r.categoryId)?.name ?? "—").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions { Button("Delete", role: .destructive) { Task { await store.deleteRule(r) } } }
                }
            }
        }
        .navigationTitle("Auto-Categorize")
    }
}

// MARK: - CSV import

struct ImportView: View {
    @Environment(Store.self) var store
    @Environment(\.dismiss) var dismiss
    @State var picking = false
    @State var fileName: String?
    @State var rows: [[String]] = []
    @State var mapping = CSV.Mapping(hasHeader: true, date: 0, merchant: 1, amount: 2, debit: -1, credit: -1, split: false, expensesNegative: false, order: .mdy)
    @State var cardId: String?
    @State var importing = false

    private var columns: [String] {
        guard let first = rows.first else { return [] }
        return mapping.hasHeader ? first.enumerated().map { $0.element.isEmpty ? "Column \($0.offset + 1)" : $0.element } : first.indices.map { "Column \($0 + 1)" }
    }
    private var mapped: [CSV.Row] { rows.isEmpty ? [] : CSV.map(rows, mapping) }

    var body: some View {
        List {
            Section {
                Button { picking = true } label: { Label(fileName ?? "Choose CSV File", systemImage: "doc.badge.plus") }
            } footer: { Text("Download a CSV from your bank’s website. Rows already logged from Apple Pay or email alerts are skipped.") }
            if !rows.isEmpty {
                Section("Columns") {
                    Toggle("First row is a header", isOn: $mapping.hasHeader)
                    columnPicker("Date", $mapping.date)
                    columnPicker("Merchant", $mapping.merchant)
                    Picker("Amount", selection: $mapping.split) { Text("One column").tag(false); Text("Debit / Credit").tag(true) }.pickerStyle(.segmented)
                    if mapping.split {
                        columnPicker("Debit", $mapping.debit)
                        columnPicker("Credit", $mapping.credit)
                    } else {
                        columnPicker("Amount", $mapping.amount)
                        Toggle("Expenses are negative", isOn: $mapping.expensesNegative)
                    }
                    Picker("Dates", selection: $mapping.order) { Text("MM/DD/YYYY").tag(CSV.DateOrder.mdy); Text("DD/MM/YYYY").tag(CSV.DateOrder.dmy) }
                    Picker("Card", selection: $cardId) {
                        Text("None").tag(String?.none)
                        ForEach(store.activeCards) { c in Text(c.name).tag(String?.some(c.id)) }
                    }
                }
                Section("Preview · \(mapped.filter(\.isValid).count) of \(mapped.count) rows readable") {
                    ForEach(Array(mapped.prefix(6).enumerated()), id: \.offset) { _, r in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(r.merchant.isEmpty ? "—" : r.merchant).lineLimit(1)
                                Text(r.date?.formatted(date: .abbreviated, time: .omitted) ?? "Unreadable date").font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(r.cents.map { store.money($0) } ?? "—").monospacedDigit().foregroundStyle((r.cents ?? 0) < 0 ? Color.green : Color.primary)
                        }
                        .opacity(r.isValid ? 1 : 0.4)
                    }
                }
                Section {
                    Button {
                        importing = true
                        Task {
                            if let r = await store.importRows(mapped, cardId: cardId) {
                                store.show("Imported \(r.imported) · skipped \(r.skipped) already logged")
                                rows = []; fileName = nil
                            }
                            importing = false
                        }
                    } label: { HStack { Spacer(); if importing { ProgressView() } else { Text("Import \(mapped.filter(\.isValid).count) Transactions").bold() }; Spacer() } }
                    .disabled(importing || mapped.filter(\.isValid).isEmpty)
                } footer: { Text("Positive amounts are spending; negative ones are refunds or payments.") }
            }
        }
        .navigationTitle("Import CSV")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.commaSeparatedText, .plainText, .text]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                store.show("Couldn’t read that file.", .error); return
            }
            let parsed = CSV.parse(text)
            guard !parsed.isEmpty else { store.show("That file has no rows.", .warning); return }
            rows = parsed
            mapping = CSV.guess(parsed)
            fileName = url.lastPathComponent
        }
    }

    private func columnPicker(_ title: String, _ binding: Binding<Int>) -> some View {
        Picker(title, selection: binding) {
            Text("None").tag(-1)
            ForEach(Array(columns.enumerated()), id: \.offset) { i, name in Text(name).tag(i) }
        }
    }
}
