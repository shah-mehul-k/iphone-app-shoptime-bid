import Foundation

/// Parses display prices like "$1,790.00", "US $12", "1.234,50 €" into Decimal values,
/// and formats amounts for display and for the bid API.
public enum PriceParser {
    public static func parse(_ text: String) -> Decimal? {
        // Take the first price if the string holds a range such as "$10.00 - $20.00".
        let firstPart = text.components(separatedBy: CharacterSet(charactersIn: "-–")).first ?? text
        let allowed = CharacterSet(charactersIn: "0123456789.,")
        let raw = String(firstPart.unicodeScalars.filter { allowed.contains($0) })
        guard raw.contains(where: { $0.isNumber }) else { return nil }

        var normalized = raw
        let lastDot = raw.lastIndex(of: ".")
        let lastComma = raw.lastIndex(of: ",")
        switch (lastDot, lastComma) {
        case let (dot?, comma?):
            if dot > comma {
                normalized = raw.replacingOccurrences(of: ",", with: "")            // 1,234.50
            } else {
                normalized = raw.replacingOccurrences(of: ".", with: "")             // 1.234,50
                    .replacingOccurrences(of: ",", with: ".")
            }
        case (nil, let comma?):
            // "1,234" (thousands) versus "12,50" (decimal comma)
            let digitsAfter = raw.distance(from: comma, to: raw.endIndex) - 1
            if digitsAfter == 3 && raw.filter({ $0 == "," }).count >= 1 {
                normalized = raw.replacingOccurrences(of: ",", with: "")
            } else {
                normalized = raw.replacingOccurrences(of: ",", with: ".")
            }
        case (let dot?, nil):
            // "1.234.567" (dots as thousands) when there are several dots.
            if raw.filter({ $0 == "." }).count > 1 {
                normalized = raw.replacingOccurrences(of: ".", with: "")
            } else {
                _ = dot
            }
        default:
            break
        }
        normalized = normalized.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX"))
    }

    /// "$12.50" style text for an amount, in US dollars (the site lists USD).
    public static func format(_ amount: Decimal, currencyCode: String = "USD", locale: Locale = Locale(identifier: "en_US")) -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = currencyCode
        f.locale = locale
        return f.string(from: amount as NSDecimalNumber) ?? "$\(amount)"
    }

    /// Rounds to cents with banker-safe "plain" rounding.
    public static func roundToCents(_ amount: Decimal) -> Decimal {
        var input = amount
        var result = Decimal()
        NSDecimalRound(&result, &input, 2, .plain)
        return result
    }
}
