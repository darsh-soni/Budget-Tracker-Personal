import SwiftUI
import LedgerCore

struct RGB {
    var r: Double, g: Double, b: Double
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        let v = UInt64(s, radix: 16) ?? 0x8E8E93
        r = Double((v >> 16) & 0xFF) / 255; g = Double((v >> 8) & 0xFF) / 255; b = Double(v & 0xFF) / 255
    }
    /// Blend toward white (amount > 0) or black (amount < 0).
    func adjusted(_ amount: Double) -> Color {
        let t: Double = amount >= 0 ? 1 : 0
        let a = abs(amount)
        return Color(red: r + (t - r) * a, green: g + (t - g) * a, blue: b + (t - b) * a)
    }
    var color: Color { Color(red: r, green: g, blue: b) }
}

extension Color {
    init(hex: String) { self = RGB(hex: hex).color }
}

enum Palette {
    /// Built-in category colors from the database map to iOS system colors.
    static let systemMap: [String: Color] = [
        "#1baf7a": .green, "#eb6834": .orange, "#2a78d6": .blue, "#6250d6": .purple, "#e87ba4": .pink, "#8a8984": .gray,
    ]
    static let cardSwatches = ["#1c1c1e", "#007aff", "#34c759", "#ff9500", "#ff2d55", "#af52de", "#5856d6", "#ff3b30", "#30b0c7", "#a2845e", "#8e8e93", "#c7a046"]

    static func color(_ category: LedgerCore.Category?) -> Color {
        guard let c = category else { return .gray }
        return systemMap[c.color.lowercased()] ?? Color(hex: c.color)
    }

    static func symbol(_ category: LedgerCore.Category?) -> String? {
        switch category?.name.lowercased() {
        case "groceries": return "cart.fill"
        case "dining": return "fork.knife"
        case "transport": return "tram.fill"
        case "bills": return "doc.text.fill"
        case "shopping": return "bag.fill"
        case "other": return "shippingbox.fill"
        case nil: return "sparkles"
        default: return nil
        }
    }

    static func cardGradient(_ hex: String) -> LinearGradient {
        let rgb = RGB(hex: hex)
        return LinearGradient(colors: [rgb.adjusted(0.22), rgb.color, rgb.adjusted(-0.28)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

extension View {
    /// Inset-grouped card surface.
    func groupedSurface(padding: CGFloat = 16) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
