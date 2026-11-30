import Foundation

enum Shot {
    static let drinks = ["Espresso", "Latte", "Cappuccino", "Drip", "Americano", "Cold brew", "Other"]
    static let milks = ["None", "Whole", "Skim", "Oat", "Almond", "Soy"]
    static let tastingKeys: [(key: String, label: String)] = [
        ("acidity", "Acidity"), ("sweetness", "Sweetness"), ("body", "Body"),
        ("bitterness", "Bitterness"), ("aftertaste", "Aftertaste"), ("balance", "Balance"),
    ]
    static let methods = ["Espresso", "Pour-over", "AeroPress", "French press", "Moka", "Cold brew", "Drip", "Other"]
    static let flavors = ["Fruity", "Berry", "Citrus", "Floral", "Chocolate", "Nutty", "Caramel", "Sweet", "Spice", "Winey", "Earthy", "Roasty"]

    enum Outcome: String, CaseIterable, Identifiable {
        case keeper, sour, bitter, channeled
        var id: String { rawValue }
        var label: String {
            switch self {
            case .keeper: "Keeper"
            case .sour: "Dump · sour"
            case .bitter: "Dump · bitter"
            case .channeled: "Dump · channeled"
            }
        }
    }

    /// Any outcome other than keeper is a dumped shot: it never counts as a cup.
    static func isDumped(_ outcome: String?) -> Bool {
        guard let o = outcome, !o.isEmpty else { return false }
        return o != Outcome.keeper.rawValue
    }

    static func ratio(dose: Double?, yield: Double?) -> Double? {
        guard let d = dose, let y = yield, d > 0, y > 0 else { return nil }
        return y / d
    }

    /// Extraction yield (%) from a refractometer reading: TDS% × beverage ÷ dose.
    static func extractionYield(tds: Double?, dose: Double?, yield: Double?) -> Double? {
        guard let t = tds, let d = dose, let y = yield, t > 0, d > 0, y > 0 else { return nil }
        return t * y / d
    }

    static func splitFlavors(_ s: String?) -> [String] {
        (s ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static func decodeTasting(_ s: String?) -> [String: Int] {
        guard let s, !s.isEmpty, let data = s.data(using: .utf8),
              let raw = try? JSONDecoder().decode([String: Double].self, from: data) else { return [:] }
        var out: [String: Int] = [:]
        for (k, v) in raw where v.isFinite { out[String(k.prefix(20))] = min(5, max(0, Int(v.rounded()))) }
        return out
    }

    static func encodeTasting(_ scores: [String: Int]) -> String {
        let kept = scores.filter { $0.value > 0 }
        guard !kept.isEmpty, let data = try? JSONEncoder().encode(kept) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    struct Recipe: Equatable {
        var dose: Double
        var yield: Double?
        var seconds: Double?
        var grind: String
        var tempC: Double?
    }

    struct RecipeShot {
        var dose: Double?
        var yield: Double?
        var seconds: Double?
        var grind: String
        var tempC: Double?
        var rating: Int
        var outcome: String
        var date: Date
    }

    /// The shot to start from next time: highest rating, then a keeper, then the newest. Needs a dose.
    static func bestRecipe(_ shots: [RecipeShot]) -> Recipe? {
        let best = shots.filter { ($0.dose ?? 0) > 0 }.sorted { a, b in
            if a.rating != b.rating { return a.rating > b.rating }
            let ka = a.outcome.isEmpty || a.outcome == Outcome.keeper.rawValue
            let kb = b.outcome.isEmpty || b.outcome == Outcome.keeper.rawValue
            if ka != kb { return ka }
            return a.date > b.date
        }.first
        guard let b = best, let d = b.dose else { return nil }
        return Recipe(dose: d, yield: b.yield, seconds: b.seconds, grind: b.grind, tempC: b.tempC)
    }

    static func joinFlavors(_ list: [String]) -> String {
        list.map { $0.replacingOccurrences(of: ",", with: " ") }.joined(separator: ",")
    }

    enum Tone: Equatable { case good, adjust }

    struct Tip: Equatable {
        var tone: Tone
        var text: String
    }

    static let espressoLow = 25.0
    static let espressoHigh = 32.0

    /// A single dial-in suggestion. Heuristics only, espresso-focused.
    static func tip(method: String?, dose: Double?, yield: Double?, seconds: Double?, rating: Int, outcome: String?) -> Tip? {
        let espresso = (method ?? "").isEmpty || method == "Espresso" || method == "Moka"
        switch outcome {
        case Outcome.channeled.rawValue:
            return Tip(tone: .adjust, text: "Channeling: redistribute the grounds and tamp level, then pull again.")
        case Outcome.sour.rawValue:
            return Tip(tone: .adjust, text: "Sour means under-extracted. Grind finer, or pull a little longer.")
        case Outcome.bitter.rawValue:
            return Tip(tone: .adjust, text: "Bitter means over-extracted. Grind coarser, or pull shorter.")
        default: break
        }
        if espresso, let t = seconds, t > 0 {
            if t < espressoLow {
                return Tip(tone: .adjust, text: "Ran \(Int(t))s, which is fast. Grind finer to aim for \(Int(espressoLow))–\(Int(espressoHigh))s.")
            }
            if t > espressoHigh + 6 {
                return Tip(tone: .adjust, text: "Ran \(Int(t))s, which is slow. Grind a touch coarser.")
            }
        }
        if espresso, let r = ratio(dose: dose, yield: yield) {
            if r > 3 { return Tip(tone: .adjust, text: "1:\(String(format: "%.1f", r)) is a long shot. Pull less for more body.") }
            if r < 1.5 { return Tip(tone: .adjust, text: "1:\(String(format: "%.1f", r)) is tight. Pull a bit longer if it tastes harsh.") }
        }
        if rating >= 4 && ((outcome ?? "").isEmpty || outcome == Outcome.keeper.rawValue) {
            return Tip(tone: .good, text: "Dialed in. Use this as the bag's recipe.")
        }
        return nil
    }

    /// e.g. "18g → 36g · 29s · grind 2.2"
    static func summary(dose: Double?, yield: Double?, seconds: Double?, grind: String?) -> String {
        var parts: [String] = []
        if let d = dose, let y = yield { parts.append("\(Fmt.grams(d)) → \(Fmt.grams(y))") }
        else if let d = dose { parts.append(Fmt.grams(d)) }
        if let s = seconds { parts.append("\(Int(s.rounded()))s") }
        if let g = grind, !g.isEmpty { parts.append("grind \(g)") }
        return parts.joined(separator: " · ")
    }
}

enum Cost {
    static func centsPerGram(priceCents: Int?, bagGrams: Double) -> Double? {
        guard let p = priceCents, bagGrams > 0 else { return nil }
        return Double(p) / bagGrams
    }

    /// Per-cup home cost frozen on a brew at log time. Order: explicit override,
    /// then the bean's real cost (dose × price per gram), then the machine's
    /// per-cup cost, then the household default.
    static func perCup(override: Int?, beanPriceCents: Int?, beanBagGrams: Double?, dose: Double?,
                       machineCents: Int?, householdDefault: Int) -> Int {
        if let o = override { return max(0, o) }
        if let d = dose, d > 0, let cpg = centsPerGram(priceCents: beanPriceCents, bagGrams: beanBagGrams ?? 0) {
            return Int((d * cpg).rounded())
        }
        if let m = machineCents { return max(0, m) }
        return max(0, householdDefault)
    }
}

enum Inventory {
    static func remaining(bag: Double, used: Double, adjustment: Double) -> Double {
        max(0, bag - used + adjustment)
    }

    /// The adjustment that makes grams left equal `target`.
    static func adjustment(toReach target: Double, bag: Double, used: Double) -> Double {
        target - (bag - used)
    }

    static func isLow(remaining: Double?, dose: Double?) -> Bool {
        guard let r = remaining else { return false }
        if r <= 0 { return true }
        if let d = dose, d > 0 { return r < d * 2 }
        return false
    }
}

enum Freshness {
    enum Stage: Equatable { case future, resting, peak, fading, stale }

    static func days(since roast: Date?, now: Date = Date(), calendar: Calendar = .current) -> Int? {
        guard let roast else { return nil }
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: roast), to: calendar.startOfDay(for: now)).day
    }

    /// Espresso-leaning rest window.
    static func stage(days: Int?) -> Stage? {
        guard let d = days else { return nil }
        if d < 0 { return .future }
        if d < 5 { return .resting }
        if d <= 21 { return .peak }
        if d <= 40 { return .fading }
        return .stale
    }

    static func label(_ s: Stage) -> String {
        switch s {
        case .future: "future roast"
        case .resting: "resting"
        case .peak: "in the window"
        case .fading: "fading"
        case .stale: "past peak"
        }
    }
}
