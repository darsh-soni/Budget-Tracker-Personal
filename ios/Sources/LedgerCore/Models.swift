import Foundation

public struct Profile: Codable, Hashable, Sendable {
    public var currency: String
    public var apiToken: String
    public var lastWalletAt: Date?
    public var email: String?
    enum CodingKeys: String, CodingKey { case currency, email; case apiToken = "api_token"; case lastWalletAt = "last_wallet_at" }
    public init(currency: String = "CAD", apiToken: String = "", lastWalletAt: Date? = nil, email: String? = nil) {
        self.currency = currency; self.apiToken = apiToken; self.lastWalletAt = lastWalletAt; self.email = email
    }
}

public struct Card: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var last4: String?
    public var color: String
    public var type: String
    public var monthlyLimitCents: Int?
    public var sort: Int
    public var archived: Bool
    enum CodingKeys: String, CodingKey { case id, name, last4, color, type, sort, archived; case monthlyLimitCents = "monthly_limit_cents" }
    public init(id: String = "", name: String = "", last4: String? = nil, color: String = "#007aff", type: String = "credit", monthlyLimitCents: Int? = nil, sort: Int = 0, archived: Bool = false) {
        self.id = id; self.name = name; self.last4 = last4; self.color = color; self.type = type
        self.monthlyLimitCents = monthlyLimitCents; self.sort = sort; self.archived = archived
    }
}

public struct Category: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var icon: String
    public var color: String
    public var sort: Int
    public var isFallback: Bool
    enum CodingKeys: String, CodingKey { case id, name, icon, color, sort; case isFallback = "is_fallback" }
    public init(id: String, name: String, icon: String = "•", color: String = "#8e8e93", sort: Int = 0, isFallback: Bool = false) {
        self.id = id; self.name = name; self.icon = icon; self.color = color; self.sort = sort; self.isFallback = isFallback
    }
}

public struct Budget: Codable, Hashable, Sendable {
    public var categoryId: String
    public var amountCents: Int
    enum CodingKeys: String, CodingKey { case categoryId = "category_id"; case amountCents = "amount_cents" }
}

public struct Expense: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var amountCents: Int
    public var currency: String
    public var merchant: String
    public var merchantKey: String
    public var cardId: String?
    public var rawCard: String?
    public var categoryId: String?
    public var occurredAt: Date
    public var note: String?
    public var source: String
    public var clientId: String?
    public var createdAt: Date?
    enum CodingKeys: String, CodingKey {
        case id, currency, merchant, note, source
        case amountCents = "amount_cents", merchantKey = "merchant_key", cardId = "card_id", rawCard = "raw_card"
        case categoryId = "category_id", occurredAt = "occurred_at", clientId = "client_id", createdAt = "created_at"
    }
    public init(id: String, amountCents: Int, currency: String, merchant: String, merchantKey: String, cardId: String?, rawCard: String?, categoryId: String?, occurredAt: Date, note: String?, source: String, clientId: String? = nil, createdAt: Date? = nil) {
        self.id = id; self.amountCents = amountCents; self.currency = currency; self.merchant = merchant; self.merchantKey = merchantKey
        self.cardId = cardId; self.rawCard = rawCard; self.categoryId = categoryId; self.occurredAt = occurredAt
        self.note = note; self.source = source; self.clientId = clientId; self.createdAt = createdAt
    }

    /// Row for an insert (explicit nulls so PATCHes can clear fields too).
    public func row(userId: String) -> [String: JSON] {
        [
            "id": .string(id), "user_id": .string(userId), "amount_cents": .int(amountCents), "currency": .string(currency),
            "merchant": .string(merchant), "merchant_key": .string(merchantKey), "card_id": .opt(cardId), "raw_card": .opt(rawCard),
            "category_id": .opt(categoryId), "occurred_at": .string(PGDate.string(occurredAt)), "note": .opt(note),
            "source": .string(source), "client_id": .opt(clientId),
        ]
    }
}

public struct MerchantRule: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var keyword: String
    public var categoryId: String
    public var source: String
    enum CodingKeys: String, CodingKey { case id, keyword, source; case categoryId = "category_id" }
    public init(id: String = UUID().uuidString.lowercased(), keyword: String, categoryId: String, source: String) {
        self.id = id; self.keyword = keyword; self.categoryId = categoryId; self.source = source
    }
}

public struct CardAlias: Codable, Hashable, Sendable {
    public var alias: String
    public var cardId: String
    enum CodingKeys: String, CodingKey { case alias; case cardId = "card_id" }
    public init(alias: String, cardId: String) { self.alias = alias; self.cardId = cardId }
}

/// Minimal JSON value for request bodies, with explicit null.
public enum JSON: Encodable, Hashable, Sendable {
    case string(String), int(Int), bool(Bool), null
    case object([String: JSON]), array([JSON])
    public static func opt(_ s: String?) -> JSON { s.map { .string($0) } ?? .null }
    public static func opt(_ i: Int?) -> JSON { i.map { .int($0) } ?? .null }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .int(let i): try c.encode(i)
        case .bool(let b): try c.encode(b)
        case .null: try c.encodeNil()
        case .object(let o): try c.encode(o)
        case .array(let a): try c.encode(a)
        }
    }
}
