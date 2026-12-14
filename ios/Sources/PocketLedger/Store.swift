import Foundation
import SwiftUI
import Observation
import LedgerCore

struct Toast: Identifiable, Equatable {
    enum Kind { case success, warning, error }
    let id = UUID()
    var message: String
    var kind: Kind = .success
}

struct UnknownCard: Identifiable, Hashable { var id: String { raw }; let raw: String; let count: Int }

@Observable
@MainActor
final class Store {
    static let shared = Store()

    let client = SupabaseClient(storage: KeychainSessionStorage())
    var session: AuthSession?
    var profile = Profile()
    var cards: [Card] = []
    var categories: [LedgerCore.Category] = []
    var budgets: [String: Int] = [:]
    var rules: [MerchantRule] = []
    var aliases: [CardAlias] = []
    var month: Date = MonthMath.start(of: Date())
    var expenses: [Expense] = []
    var isLoading = false
    var hasLoaded = false
    var toast: Toast?

    // Notification preferences (stored on this iPhone; SettingsView saves changes)
    var notifyPurchases: Bool
    var notifyBudgets: Bool

    init() {
        session = client.session
        notifyPurchases = UserDefaults.standard.object(forKey: "notifyPurchases") as? Bool ?? true
        notifyBudgets = UserDefaults.standard.object(forKey: "notifyBudgets") as? Bool ?? true
    }

    // MARK: Lookups

    var activeCards: [Card] { cards.filter { !$0.archived } }
    var currency: String { profile.currency }
    var userId: String { session?.userId ?? "" }
    func category(_ id: String?) -> LedgerCore.Category? { categories.first { $0.id == id } }
    func card(_ id: String?) -> Card? { cards.first { $0.id == id } }
    func money(_ cents: Int, compact: Bool = false, signed: Bool = false) -> String { Money.format(cents, currency: currency, compact: compact, signed: signed) }
    var isCurrentMonth: Bool { Calendar.current.isDate(month, equalTo: Date(), toGranularity: .month) }
    var monthTotal: Int { expenses.reduce(0) { $0 + $1.amountCents } }
    var budgetTotal: Int { categories.reduce(0) { $0 + (budgets[$1.id] ?? 0) } }
    func spent(category id: String?) -> Int { expenses.filter { $0.categoryId == id }.reduce(0) { $0 + $1.amountCents } }
    func spent(card id: String?) -> Int { expenses.filter { $0.cardId == id }.reduce(0) { $0 + $1.amountCents } }

    var unknownCards: [UnknownCard] {
        var counts: [String: (String, Int)] = [:]
        for e in expenses where e.cardId == nil { if let raw = e.rawCard, !raw.isEmpty { let k = raw.lowercased(); counts[k] = (raw, (counts[k]?.1 ?? 0) + 1) } }
        return counts.values.map { UnknownCard(raw: $0.0, count: $0.1) }.sorted { $0.count > $1.count }
    }

    var recentMerchants: [(merchant: String, categoryId: String?)] {
        var seen: [String: (String, String?, Int)] = [:]
        for e in expenses { let c = seen[e.merchantKey]; seen[e.merchantKey] = (e.merchant, e.categoryId, (c?.2 ?? 0) + 1) }
        return seen.values.sorted { $0.2 > $1.2 }.prefix(8).map { ($0.0, $0.1) }
    }

    func categorize(_ merchant: String) -> String? {
        Merchant.categorize(merchant, rules: rules) ?? categories.first(where: { $0.isFallback })?.id
    }

    func show(_ message: String, _ kind: Toast.Kind = .success) { toast = Toast(message: message, kind: kind) }
    func showError(_ error: Error) {
        if let e = error as? SupabaseError, e.isAuth, client.session == nil { session = nil }
        show(error.localizedDescription, .error)
    }

    // MARK: Auth

    func signIn(email: String, password: String) async throws {
        session = try await client.signIn(email: email, password: password)
        hasLoaded = false
        await refresh()
        if await Notifier.isAuthorized() == false { _ = await Notifier.requestPermission() }
    }

    func signUp(email: String, password: String) async throws -> Bool {
        let ready = try await client.signUp(email: email, password: password)
        if ready { session = client.session; await refresh() }
        return ready
    }

    func resetPassword(email: String) async throws { try await client.resetPassword(email: email) }

    func signOut() {
        client.signOut()
        session = nil
        cards = []; categories = []; expenses = []; rules = []; aliases = []; budgets = [:]; profile = Profile()
        hasLoaded = false
        UserDefaults.standard.removeObject(forKey: "seenExpenseIDs")
    }

    // MARK: Loading

    private func monthQuery(_ start: Date) -> [URLQueryItem] {
        [sel(), gte("occurred_at", PGDate.string(start)), lt("occurred_at", PGDate.string(MonthMath.add(1, to: start))), order("occurred_at.desc"), limit(2000)]
    }

    func refresh(notify: Bool = true) async {
        guard session != nil else { return }
        isLoading = true
        defer { isLoading = false }
        let client = self.client, uid = userId, monthQ = monthQuery(month)
        do {
            async let p: Profile = client.selectOne("users", [sel("currency,api_token,last_wallet_at,email"), eq("id", uid)])
            async let c: [Card] = client.select("cards", [sel(), order("sort.asc,created_at.asc")])
            async let cat: [LedgerCore.Category] = client.select("categories", [sel("id,name,icon,color,sort,is_fallback"), order("sort.asc,name.asc")])
            async let b: [Budget] = client.select("budgets", [sel("category_id,amount_cents")])
            async let r: [MerchantRule] = client.select("merchant_rules", [sel("id,keyword,category_id,source")])
            async let a: [CardAlias] = client.select("card_aliases", [sel("alias,card_id")])
            async let e: [Expense] = client.select("transactions", monthQ)
            let (profile, cards, cats, budgets, rules, aliases, expenses) = try await (p, c, cat, b, r, a, e)
            self.profile = profile; self.cards = cards; self.categories = cats; self.rules = rules; self.aliases = aliases
            self.budgets = Dictionary(budgets.map { ($0.categoryId, $0.amountCents) }, uniquingKeysWith: { $1 })
            self.expenses = expenses
            if notify { await notifyNewActivity() }
            hasLoaded = true
        } catch {
            hasLoaded = true
            showError(error)
        }
    }

    func reloadMonth() async {
        do { expenses = try await client.select("transactions", monthQuery(month)) } catch { showError(error) }
    }

    func changeMonth(by delta: Int) async {
        let next = MonthMath.add(delta, to: month)
        if delta > 0 && next > Date() { return }
        month = next
        await reloadMonth()
    }

    // MARK: Notifications

    /// Notifies about purchases that arrived since last time (Apple Pay or email), and budget thresholds.
    func notifyNewActivity() async {
        let defaults = UserDefaults.standard
        var current: [Expense] = expenses
        if !isCurrentMonth {
            let fetched: [Expense]? = try? await client.select("transactions", monthQuery(MonthMath.start(of: Date())))
            current = fetched ?? []
        }
        let ids = current.map(\.id)
        if let seen = defaults.stringArray(forKey: "seenExpenseIDs") {
            let seenSet = Set(seen)
            if notifyPurchases {
                for e in current where !seenSet.contains(e.id) && e.source != "manual" && e.source != "import" {
                    let via = e.source == "email" ? "Bank alert" : "Apple Pay"
                    let cat = category(e.categoryId)?.name ?? "Uncategorized"
                    Notifier.post(id: "tx-\(e.id)", title: "\(money(e.amountCents)) at \(e.merchant)", body: "\(via) · \(card(e.cardId)?.name ?? e.rawCard ?? "No card") · \(cat)")
                }
            }
        }
        defaults.set(Array((ids + (defaults.stringArray(forKey: "seenExpenseIDs") ?? [])).prefix(600)), forKey: "seenExpenseIDs")
        if notifyBudgets { checkBudgets(current) }
    }

    private func checkBudgets(_ list: [Expense]) {
        let defaults = UserDefaults.standard
        var sent = defaults.dictionary(forKey: "budgetAlerts") as? [String: Int] ?? [:]
        let monthKey = String(Calendar.current.component(.year, from: Date())) + "-" + String(Calendar.current.component(.month, from: Date()))
        func check(_ key: String, label: String, limit: Int, spent: Int) {
            guard limit > 0 else { return }
            let pct = Double(spent) / Double(limit) * 100
            let hit = pct >= 100 ? 100 : pct >= 80 ? 80 : 0
            let k = "\(monthKey):\(key)"
            guard hit > 0, (sent[k] ?? 0) < hit else { return }
            sent[k] = hit
            Notifier.post(id: "budget-\(k)-\(hit)",
                          title: hit == 100 ? "\(label) exceeded" : "\(Int(pct))% of \(label) used",
                          body: hit == 100 ? "You're \(money(spent - limit)) over this month." : "\(money(limit - spent)) left of \(money(limit)) this month.")
        }
        for c in categories { check("cat-\(c.id)", label: "\(c.name) budget", limit: budgets[c.id] ?? 0, spent: list.filter { $0.categoryId == c.id }.reduce(0) { $0 + $1.amountCents }) }
        for c in activeCards { if let l = c.monthlyLimitCents { check("card-\(c.id)", label: "\(c.name) limit", limit: l, spent: list.filter { $0.cardId == c.id }.reduce(0) { $0 + $1.amountCents }) } }
        defaults.set(sent, forKey: "budgetAlerts")
    }

    func backgroundRefresh() async {
        Notifier.scheduleRefresh()
        guard session != nil else { return }
        await refresh(notify: true)
    }

    // MARK: Expenses

    func addExpense(cents: Int, merchant: String, cardId: String?, categoryId: String?, date: Date, note: String) async {
        let id = UUID().uuidString.lowercased()
        let e = Expense(id: id, amountCents: cents, currency: currency, merchant: merchant, merchantKey: Merchant.key(merchant),
                        cardId: cardId, rawCard: nil, categoryId: categoryId ?? categorize(merchant), occurredAt: date,
                        note: note.isEmpty ? nil : note, source: "manual", clientId: id)
        if Calendar.current.isDate(date, equalTo: month, toGranularity: .month) { expenses.insert(e, at: 0); expenses.sort { $0.occurredAt > $1.occurredAt } }
        do {
            try await client.insert("transactions", [e.row(userId: userId)])
            show("\(money(cents)) at \(merchant)")
            await notifyNewActivity()
        } catch {
            expenses.removeAll { $0.id == id }
            showError(error)
        }
    }

    /// Saves edits. A category change is remembered as a rule; `applyToSimilar` also updates past purchases from that merchant.
    func save(_ e: Expense, original: Expense, applyToSimilar: Bool) async {
        if let i = expenses.firstIndex(where: { $0.id == e.id }) { expenses[i] = e }
        do {
            try await client.update("transactions", filter: [eq("id", e.id)], set: [
                "amount_cents": .int(e.amountCents), "merchant": .string(e.merchant), "merchant_key": .string(e.merchantKey),
                "card_id": .opt(e.cardId), "category_id": .opt(e.categoryId), "occurred_at": .string(PGDate.string(e.occurredAt)), "note": .opt(e.note),
            ])
            var message = "Saved"
            if let cat = e.categoryId, cat != original.categoryId {
                let keyword = String(e.merchantKey.prefix(100))
                if keyword.count >= 2 {
                    let saved = try await client.upsert("merchant_rules", [["user_id": .string(userId), "keyword": .string(keyword), "category_id": .string(cat), "source": .string("user")]],
                                                        onConflict: "user_id,keyword", returning: MerchantRule.self)
                    rules.removeAll { $0.keyword == keyword }
                    rules.append(contentsOf: saved)
                    message = "\(e.merchant) will be \(category(cat)?.name ?? "this category") from now on"
                }
                if applyToSimilar {
                    let n = try await client.update("transactions", filter: [eq("merchant_key", e.merchantKey), neq("id", e.id)], set: ["category_id": .string(cat)])
                    if n > 0 { message += " · \(n) more updated"; await reloadMonth() }
                }
            }
            show(message)
            if !Calendar.current.isDate(e.occurredAt, equalTo: month, toGranularity: .month) { await reloadMonth() }
        } catch { showError(error); await reloadMonth() }
    }

    func delete(_ e: Expense) async {
        expenses.removeAll { $0.id == e.id }
        do { try await client.delete("transactions", filter: [eq("id", e.id)]); show("Deleted") } catch { showError(error); await reloadMonth() }
    }

    func search(text: String, cardId: String?, categoryId: String?, noCard: Bool) async -> [Expense] {
        var q: [URLQueryItem] = [sel(), order("occurred_at.desc"), limit(300)]
        let t = text.trimmingCharacters(in: .whitespaces)
        if !t.isEmpty { q.append(ilike("merchant", "*\(likeEscape(t))*")) }
        if noCard { q.append(isNull("card_id")) } else if let cardId { q.append(eq("card_id", cardId)) }
        if let categoryId { q.append(eq("category_id", categoryId)) }
        do { return try await client.select("transactions", q) } catch { showError(error); return [] }
    }

    // MARK: Cards

    func save(card: Card, linkingAlias alias: String?) async -> Bool {
        let row: [String: JSON] = [
            "name": .string(String(card.name.prefix(60))), "last4": .opt(card.last4?.isEmpty == true ? nil : card.last4), "color": .string(card.color),
            "type": .string(card.type), "monthly_limit_cents": .opt(card.monthlyLimitCents), "archived": .bool(card.archived),
        ]
        do {
            var saved: Card
            if card.id.isEmpty {
                var r = row; r["user_id"] = .string(userId); r["sort"] = .int(cards.count)
                saved = try await client.insert("cards", [r], returning: Card.self)[0]
                cards.append(saved)
            } else {
                try await client.update("cards", filter: [eq("id", card.id)], set: row)
                saved = card
                if let i = cards.firstIndex(where: { $0.id == card.id }) { cards[i] = saved }
            }
            var linked = 0
            if let alias { linked += await link(alias: alias, to: saved.id, quiet: true) }
            if card.id.isEmpty {
                struct Orphan: Decodable { let id: String; let raw_card: String? }
                let orphans: [Orphan] = try await client.select("transactions", [sel("id,raw_card"), isNull("card_id"), notNull("raw_card"), limit(1000)])
                let ids = orphans.filter { CardMatcher.match($0.raw_card, cards: cards, aliases: aliases) == saved.id }.map(\.id)
                if !ids.isEmpty {
                    linked += try await client.update("transactions", filter: [URLQueryItem(name: "id", value: "in.(\(ids.joined(separator: ",")))")], set: ["card_id": .string(saved.id)])
                }
            }
            if linked > 0 { await reloadMonth() }
            show(card.id.isEmpty ? "\(saved.name) added\(linked > 0 ? " · \(linked) purchase\(linked == 1 ? "" : "s") linked" : "")" : "Card saved")
            return true
        } catch { showError(error); return false }
    }

    func deleteCard(_ card: Card) async {
        do {
            try await client.delete("cards", filter: [eq("id", card.id)])
            cards.removeAll { $0.id == card.id }
            aliases.removeAll { $0.cardId == card.id }
            await reloadMonth()
            show("Card deleted")
        } catch { showError(error) }
    }

    @discardableResult
    func link(alias: String, to cardId: String, quiet: Bool = false) async -> Int {
        do {
            let pattern = likeEscape(alias)
            try await client.delete("card_aliases", filter: [ilike("alias", pattern)])
            try await client.insert("card_aliases", [["user_id": .string(userId), "alias": .string(alias), "card_id": .string(cardId)]])
            aliases.removeAll { $0.alias.lowercased() == alias.lowercased() }
            aliases.append(CardAlias(alias: alias, cardId: cardId))
            let n = try await client.update("transactions", filter: [isNull("card_id"), ilike("raw_card", pattern)], set: ["card_id": .string(cardId)])
            if !quiet { await reloadMonth(); show("Linked “\(alias)” · \(n) purchase\(n == 1 ? "" : "s") updated") }
            return n
        } catch { showError(error); return 0 }
    }

    // MARK: Budgets, categories, rules, settings

    func saveBudgets(_ values: [String: Int], newCategory: (name: String, icon: String, cents: Int)?) async -> Bool {
        do {
            let rows: [[String: JSON]] = values.map { ["user_id": .string(userId), "category_id": .string($0.key), "amount_cents": .int(max(0, $0.value))] }
            if !rows.isEmpty { try await client.upsert("budgets", rows, onConflict: "category_id", returning: Budget.self) }
            for (k, v) in values { budgets[k] = max(0, v) }
            if let n = newCategory, !n.name.isEmpty {
                let palette = ["#30b0c7", "#5856d6", "#a2845e", "#ff3b30", "#34c759", "#ff9500"]
                let cat = try await client.insert("categories", [[
                    "user_id": .string(userId), "name": .string(String(n.name.prefix(40))), "icon": .string(n.icon.isEmpty ? "•" : n.icon),
                    "color": .string(palette[categories.count % palette.count]), "sort": .int(categories.count + 1),
                ]], returning: LedgerCore.Category.self)[0]
                try await client.insert("budgets", [["user_id": .string(userId), "category_id": .string(cat.id), "amount_cents": .int(max(0, n.cents))]])
                categories.append(cat)
                budgets[cat.id] = max(0, n.cents)
            }
            show("Budgets saved")
            return true
        } catch { showError(error); return false }
    }

    func addRule(keyword: String, categoryId: String) async {
        let k = String(Merchant.normalize(keyword).prefix(100))
        guard k.count >= 2 else { show("Enter a keyword of 2 or more letters.", .warning); return }
        do {
            let saved = try await client.upsert("merchant_rules", [["user_id": .string(userId), "keyword": .string(k), "category_id": .string(categoryId), "source": .string("user")]],
                                                onConflict: "user_id,keyword", returning: MerchantRule.self)
            rules.removeAll { $0.keyword == k }
            rules.append(contentsOf: saved)
            show("Rule added")
        } catch { showError(error) }
    }

    func deleteRule(_ rule: MerchantRule) async {
        rules.removeAll { $0.id == rule.id }
        do { try await client.delete("merchant_rules", filter: [eq("id", rule.id)]) } catch { showError(error) }
    }

    func setCurrency(_ code: String) async {
        do { try await client.update("users", filter: [eq("id", userId)], set: ["currency": .string(code)]); profile.currency = code } catch { showError(error) }
    }

    func regenerateKey() async {
        do { profile.apiToken = try await client.rpc("regenerate_api_token", returning: String.self); show("New key ready. Update your Shortcut.") } catch { showError(error) }
    }

    func testWallet() async -> (ok: Bool, message: String) {
        do {
            let r = try await client.testWalletEndpoint(apiKey: profile.apiToken, cardName: activeCards.first?.name ?? "My Visa")
            let p = r.parsed
            return (true, "Connection works. \(money(p?.amount_cents ?? 0)) at \(p?.merchant ?? "?") → \((p?.card_matched ?? false) ? "matched “\(p?.card ?? "")”" : "“\(p?.card ?? "")” not matched yet").")
        } catch let e as SupabaseError {
            if e.status == 401 && !e.message.lowercased().contains("api key") { return (false, "401 \(e.message): turn off “Verify JWT” for the wallet function in Supabase.") }
            return (false, e.message)
        } catch { return (false, "Couldn’t reach the endpoint. \(error.localizedDescription)") }
    }

    // MARK: Import & export

    func importRows(_ rows: [CSV.Row], cardId: String?) async -> (imported: Int, skipped: Int)? {
        let valid = rows.filter(\.isValid)
        guard let minD = valid.compactMap(\.date).min(), let maxD = valid.compactMap(\.date).max() else { return (0, 0) }
        do {
            struct Existing: Decodable { let amount_cents: Int; let merchant_key: String; let card_id: String?; let occurred_at: String }
            let existing: [Existing] = try await client.select("transactions", [sel("amount_cents,merchant_key,card_id,occurred_at"),
                gte("occurred_at", PGDate.string(minD.addingTimeInterval(-3 * 86400))), lt("occurred_at", PGDate.string(maxD.addingTimeInterval(3 * 86400))), limit(10000)])
            var pool = existing.map { (e: $0, t: PGDate.parse($0.occurred_at) ?? .distantPast, used: false) }
            func similar(_ a: String, _ b: String) -> Bool {
                if a == b || a.contains(b) || b.contains(a) { return true }
                let fa = a.split(separator: " ").first.map(String.init) ?? "", fb = b.split(separator: " ").first.map(String.init) ?? ""
                return fa.count >= 3 && fa == fb
            }
            var toInsert: [[String: JSON]] = []
            var skipped = 0
            for r in valid {
                let key = Merchant.key(r.merchant), cents = r.cents!, date = r.date!
                if let i = pool.firstIndex(where: { !$0.used && $0.e.amount_cents == cents && (cardId == nil || $0.e.card_id == nil || $0.e.card_id == cardId)
                    && abs($0.t.timeIntervalSince(date)) <= 3 * 86400 && similar($0.e.merchant_key, key) }) {
                    pool[i].used = true; skipped += 1; continue
                }
                let id = UUID().uuidString.lowercased()
                toInsert.append(Expense(id: id, amountCents: cents, currency: currency, merchant: String(r.merchant.prefix(200)), merchantKey: key, cardId: cardId,
                                        rawCard: nil, categoryId: categorize(r.merchant), occurredAt: date, note: nil, source: "import").row(userId: userId))
            }
            var i = 0
            while i < toInsert.count { try await client.insert("transactions", Array(toInsert[i..<min(i + 500, toInsert.count)])); i += 500 }
            await reloadMonth()
            return (toInsert.count, skipped)
        } catch { showError(error); return nil }
    }

    func exportCSV() async -> URL? {
        do {
            var all: [Expense] = []
            var from = 0
            while true {
                let page: [Expense] = try await client.select("transactions", [sel(), order("occurred_at.desc"), limit(1000), offset(from)])
                all += page
                if page.count < 1000 { break }
                from += 1000
            }
            let rows = all.map { e in [PGDate.string(e.occurredAt), Money.decimalString(e.amountCents), e.currency, e.merchant, card(e.cardId)?.name ?? "",
                                       e.rawCard ?? "", category(e.categoryId)?.name ?? "", e.note ?? "", e.source] }
            let csv = CSV.write(header: ["date", "amount", "currency", "merchant", "card", "wallet_card_name", "category", "note", "source"], rows: rows)
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("pocket-ledger-\(f.string(from: Date())).csv")
            try csv.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch { showError(error); return nil }
    }
}
