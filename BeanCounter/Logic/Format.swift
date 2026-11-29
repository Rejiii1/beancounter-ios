import Foundation

enum Fmt {
    /// "$4.50", "−$1.20", "+$3.00" with sign. Cents are always integers.
    static func money(_ cents: Int, _ symbol: String = "$", sign: Bool = false) -> String {
        let v = Double(abs(cents)) / 100
        let body = v.formatted(.number.precision(.fractionLength(2)))
        let prefix = cents < 0 ? "\u{2212}" : (sign && cents > 0 ? "+" : "")
        return "\(prefix)\(symbol)\(body)"
    }

    /// Whole units for big figures: "$1,234".
    static func dollars(_ cents: Int, _ symbol: String = "$") -> String {
        let whole = Int((Double(abs(cents)) / 100).rounded())
        return "\(cents < 0 ? "\u{2212}" : "")\(symbol)\(whole.formatted())"
    }

    /// Parses "4.50", "$4.5", "4" into cents. nil for empty or unreadable text.
    static func cents(from text: String) -> Int? {
        let cleaned = text.filter { $0.isNumber || $0 == "." || $0 == "," }
            .replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty else { return nil }
        let parts = cleaned.split(separator: ".", omittingEmptySubsequences: false)
        let normalized = parts.count > 2 ? parts.dropLast().joined() + "." + String(parts.last!) : cleaned
        guard let v = Double(normalized), v.isFinite, v >= 0, v < 10_000_000 else { return nil }
        return Int((v * 100).rounded())
    }

    /// Cents as an editable string: "4.50", or "" for nil.
    static func centsText(_ cents: Int?) -> String {
        guard let c = cents else { return "" }
        return String(format: "%.2f", Double(c) / 100)
    }

    static func grams(_ g: Double) -> String {
        g == g.rounded() ? "\(Int(g))g" : String(format: "%.1fg", g)
    }

    static func number(_ v: Double?) -> String {
        guard let v else { return "" }
        return v == v.rounded() ? "\(Int(v))" : String(format: "%.1f", v)
    }

    static func parseNumber(_ s: String) -> Double? {
        let t = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let v = Double(t), v.isFinite else { return nil }
        return v
    }

    static func hour(_ h: Int) -> String {
        let hr = h % 12 == 0 ? 12 : h % 12
        return "\(hr)\(h < 12 ? "am" : "pm")"
    }

    static func weekday(_ i: Int) -> String {
        let names = Calendar.current.weekdaySymbols
        return names.indices.contains(i) ? names[i] : ""
    }
}

enum Limits {
    static let nameChars = 80
    static let noteChars = 1_000
    static let symbolChars = 4
    static let maxCups = 50
    static let maxPriceCents = 10_000_000
    static let fileBytes = 400 * 1024 * 1024
    static let photoInputBytes = 40 * 1024 * 1024
    static let photoPixels = 1_600
    static let thumbPixels = 360
}

enum Clean {
    /// Trims, drops control characters (keeps newlines where allowed) and caps length.
    static func text(_ s: String, max: Int, multiline: Bool = false) -> String {
        let filtered = s.unicodeScalars.filter { u in
            if multiline && u == "\n" { return true }
            return !CharacterSet.controlCharacters.contains(u)
        }
        let out = String(String.UnicodeScalarView(filtered)).trimmingCharacters(in: .whitespacesAndNewlines)
        return String(out.prefix(max))
    }

    static func cents(_ v: Int?) -> Int? {
        guard let v else { return nil }
        return min(Limits.maxPriceCents, max(0, v))
    }

    static func grams(_ v: Double?) -> Double? {
        guard let v, v.isFinite, v > 0 else { return nil }
        return min(v, 100_000)
    }
}
