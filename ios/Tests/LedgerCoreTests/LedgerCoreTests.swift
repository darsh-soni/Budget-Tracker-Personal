import XCTest
@testable import LedgerCore

final class LedgerCoreTests: XCTestCase {
    func testParseCents() {
        XCTAssertEqual(Money.parseCents("$12.34"), 1234)
        XCTAssertEqual(Money.parseCents("CA$1,234.50"), 123450)
        XCTAssertEqual(Money.parseCents("12,34"), 1234)
        XCTAssertEqual(Money.parseCents("1.234,56"), 123456)
        XCTAssertEqual(Money.parseCents("-4.00"), -400)
        XCTAssertEqual(Money.parseCents("(4.00)"), -400)
        XCTAssertEqual(Money.parseCents("1,000"), 100000)
        XCTAssertEqual(Money.parseCents("12.5"), 1250)
        XCTAssertEqual(Money.parseCents(".5"), 50)
        XCTAssertNil(Money.parseCents("abc"))
        XCTAssertEqual(Money.decimalString(-1205), "-12.05")
        XCTAssertEqual(Money.format(123456, compact: true), "$1,235")
        XCTAssertEqual(Money.format(645), "$6.45")
    }

    func testMerchantRules() {
        XCTAssertEqual(Merchant.key("STARBUCKS #4521 TORONTO"), "starbucks toronto")
        XCTAssertEqual(Merchant.normalize("Café Olimpico"), "cafe olimpico")
        let rules = [
            MerchantRule(keyword: "uber", categoryId: "transport", source: "default"),
            MerchantRule(keyword: "uber eats", categoryId: "dining", source: "default"),
            MerchantRule(keyword: "walmart", categoryId: "groceries", source: "default"),
            MerchantRule(keyword: "bar", categoryId: "dining", source: "default"),
            MerchantRule(keyword: "mcdonald", categoryId: "dining", source: "default"),
            MerchantRule(keyword: "costco gas", categoryId: "transport", source: "user"),
            MerchantRule(keyword: "costco", categoryId: "groceries", source: "default"),
        ]
        XCTAssertEqual(Merchant.categorize("UBER* TRIP", rules: rules), "transport")
        XCTAssertEqual(Merchant.categorize("Uber Eats", rules: rules), "dining")
        for m in ["Walmart", "WAL-MART #1234", "Walmart.ca", "Walmart Supercentre"] { XCTAssertEqual(Merchant.categorize(m, rules: rules), "groceries", m) }
        XCTAssertNil(Merchant.categorize("Barbershop", rules: rules))
        XCTAssertEqual(Merchant.categorize("McDonald's", rules: rules), "dining")
        XCTAssertEqual(Merchant.categorize("Costco Gas", rules: rules), "transport")
    }

    func testCardMatch() {
        let cards = [Card(id: "a", name: "Amex Cobalt", last4: "1001"), Card(id: "b", name: "TD Visa", last4: "2002"), Card(id: "c", name: "TD Debit", last4: "3003")]
        let aliases = [CardAlias(alias: "Everyday Card", cardId: "c")]
        XCTAssertEqual(CardMatcher.match("amex cobalt", cards: cards, aliases: aliases), "a")
        XCTAssertEqual(CardMatcher.match("Everyday Card", cards: cards, aliases: aliases), "c")
        XCTAssertEqual(CardMatcher.match("Visa •••• 2002", cards: cards, aliases: aliases), "b")
        XCTAssertEqual(CardMatcher.match("TD Aeroplan TD Visa Infinite", cards: cards, aliases: aliases), "b")
        XCTAssertNil(CardMatcher.match("TD", cards: cards, aliases: aliases))
    }

    func testDates() {
        XCTAssertEqual(PGDate.parse("2026-12-13T23:48:36.123456+00:00")?.timeIntervalSince1970 ?? 0, 1797205716.123, accuracy: 0.001)
        XCTAssertEqual(PGDate.parse("2026-12-13 23:48:36+00")?.timeIntervalSince1970, 1797205716)
        XCTAssertEqual(PGDate.parse("2026-12-13T23:48:36Z")?.timeIntervalSince1970, 1797205716)
        XCTAssertNotNil(PGDate.parse(PGDate.string(Date())))
    }

    func testCSV() {
        let rows = CSV.parse("\u{FEFF}Date,Description,Amount\r\n2026-11-01,\"Loblaws, \"\"Queen\"\"\",-45.10\n\n2026-11-02,Uber,12.00\n")
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows[1][1], "Loblaws, \"Queen\"")
        var m = CSV.guess(rows)
        XCTAssertTrue(m.hasHeader)
        XCTAssertEqual(m.amount, 2)
        m.expensesNegative = true
        let mapped = CSV.map(rows, m)
        XCTAssertEqual(mapped[0].cents, 4510)
        XCTAssertEqual(mapped[1].cents, -1200)
        let td = CSV.parse("11/03/2026,TIM HORTONS #12,4.50,\n25/03/2026,PAYMENT,,100.00\n")
        let g = CSV.guess(td)
        XCTAssertFalse(g.hasHeader); XCTAssertTrue(g.split); XCTAssertEqual(g.order, .dmy)
        let tdRows = CSV.map(td, g)
        XCTAssertEqual(tdRows[0].cents, 450); XCTAssertEqual(tdRows[1].cents, -10000)
        XCTAssertEqual(CSV.write(header: ["a"], rows: [["=SUM(1)"], ["-4.5"]]), "a\r\n'=SUM(1)\r\n-4.5\r\n")
    }

    func testSupabaseErrorMessage() {
        XCTAssertEqual(SupabaseClient.errorMessage(Data(#"{"code":"x","message":"duplicate key"}"#.utf8), status: 409), "duplicate key")
        XCTAssertEqual(SupabaseClient.errorMessage(Data(#"{"error":"invalid_grant","error_description":"Invalid login credentials"}"#.utf8), status: 400), "Invalid login credentials")
    }

    func testDecodeTransaction() throws {
        let json = #"[{"id":"t1","user_id":"u","amount_cents":2326,"currency":"CAD","merchant":"Walmart","merchant_key":"walmart","card_id":null,"raw_card":"RBC Debit","category_id":"c1","occurred_at":"2026-12-13T23:48:36.5+00:00","note":null,"source":"email","client_id":null,"created_at":"2026-12-13T23:48:37.123456+00:00"}]"#
        let client = SupabaseClient(storage: MemorySessionStorage())
        let tx = try client.decode([Expense].self, from: Data(json.utf8))
        XCTAssertEqual(tx[0].amountCents, 2326)
        XCTAssertEqual(tx[0].source, "email")
        XCTAssertNil(tx[0].cardId)
    }
}
