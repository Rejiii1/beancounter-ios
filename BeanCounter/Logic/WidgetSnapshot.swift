import Foundation

/// What the widgets show, written by the app to the shared App Group container.
/// The widget extension only reads it and never touches Core Data.
struct WidgetSnapshot: Codable, Equatable {
    struct Day: Codable, Equatable {
        var date: Date
        var cups: Int
        var savingsCents: Int
    }

    struct Machine: Codable, Equatable {
        var name: String
        var costCents: Int
        var savingsCents: Int
        var progress: Double
        var paidOff: Bool
        var cupsToGo: Int
        var projectedDate: Date?
        var paidOffDate: Date?

        var remainingCents: Int { max(0, costCents - savingsCents) }
    }

    var household: String
    var symbol: String
    var baselineLabel: String
    var totalCups: Int
    var totalSavingsCents: Int
    var avgSavingsPerCupCents: Int
    var streakWeeks: Int
    /// Most recent 14 days, oldest first. Widgets pick "today" from these by date,
    /// so the numbers stay right after midnight until the app writes again.
    var days: [Day]
    var machine: Machine?

    static let fileName = "widget-snapshot.json"
    static let widgetKinds = ["SavingsWidget", "PayoffWidget", "GlanceWidget"]

    func day(_ date: Date, calendar: Calendar = .current) -> Day {
        let start = calendar.startOfDay(for: date)
        return days.first { calendar.isDate($0.date, inSameDayAs: start) } ?? Day(date: start, cups: 0, savingsCents: 0)
    }

    /// The last 7 days ending on `date`, oldest first, filling gaps with zeros.
    func week(ending date: Date, calendar: Calendar = .current) -> [Day] {
        let today = calendar.startOfDay(for: date)
        return (0..<7).reversed().compactMap { i in
            calendar.date(byAdding: .day, value: -i, to: today).map { day($0, calendar: calendar) }
        }
    }

    static func make(from s: StatsResult, household: String, symbol: String, baselineLabel: String,
                     now: Date = Date(), calendar: Calendar = .current) -> WidgetSnapshot {
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -13, to: today) ?? today
        var byDay: [Date: Day] = [:]
        for p in s.last30 where p.date >= start {
            byDay[p.date] = Day(date: p.date, cups: p.cups, savingsCents: 0)
        }
        // last30 has cups only; savings per day come from the cumulative series.
        var previous = 0
        for p in s.series {
            let delta = p.savingsCents - previous
            previous = p.savingsCents
            if p.date >= start { byDay[p.date, default: Day(date: p.date, cups: 0, savingsCents: 0)].savingsCents = delta }
        }
        let days = (0..<14).reversed().compactMap { i -> Day? in
            guard let d = calendar.date(byAdding: .day, value: -i, to: today) else { return nil }
            return byDay[d] ?? Day(date: d, cups: 0, savingsCents: 0)
        }
        // The machine that's closest to paying off, else the newest paid-off one.
        let open = s.machines.filter { !$0.paidOff && $0.costCents > 0 }.max { $0.progress < $1.progress }
        let m = open ?? s.machines.first { $0.costCents > 0 }
        return WidgetSnapshot(
            household: household, symbol: symbol, baselineLabel: baselineLabel,
            totalCups: s.totalCups, totalSavingsCents: s.totalSavingsCents,
            avgSavingsPerCupCents: s.avgSavingsPerCupCents, streakWeeks: s.streakWeeks, days: days,
            machine: m.map {
                Machine(name: $0.name, costCents: $0.costCents, savingsCents: $0.savingsCents, progress: $0.progress,
                        paidOff: $0.paidOff, cupsToGo: $0.cupsToBreakEven, projectedDate: $0.projectedDate,
                        paidOffDate: $0.paidOffDate)
            }
        )
    }

    static var directory: URL? {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "AppGroupIdentifier") as? String,
              !id.isEmpty, !id.contains("$(") else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
    }

    static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }

    static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }

    static func load(from dir: URL? = directory) -> WidgetSnapshot? {
        guard let url = dir?.appendingPathComponent(fileName),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder().decode(WidgetSnapshot.self, from: data)
    }

    /// Returns true if the file changed.
    @discardableResult
    static func store(_ snap: WidgetSnapshot?, in dir: URL? = directory) -> Bool {
        guard let url = dir?.appendingPathComponent(fileName) else { return false }
        if load(from: dir) == snap { return false }
        guard let snap else {
            try? FileManager.default.removeItem(at: url)
            return true
        }
        guard let data = try? encoder().encode(snap) else { return false }
        return (try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
    }

    /// Placeholder data for the widget gallery. Obviously fake.
    static var sample: WidgetSnapshot {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let cups = [2, 1, 3, 2, 0, 2, 1, 2, 3, 1, 2, 2, 1, 2]
        let days = cups.enumerated().map { i, c in
            Day(date: cal.date(byAdding: .day, value: i - 13, to: today) ?? today, cups: c, savingsCents: c * 500)
        }
        return WidgetSnapshot(
            household: "Home", symbol: "$", baselineLabel: "Coffee shop latte",
            totalCups: 214, totalSavingsCents: 106_900, avgSavingsPerCupCents: 499, streakWeeks: 12, days: days,
            machine: Machine(name: "Espresso machine", costCents: 84_900, savingsCents: 62_000, progress: 0.73,
                             paidOff: false, cupsToGo: 46, projectedDate: cal.date(byAdding: .day, value: 24, to: today),
                             paidOffDate: nil)
        )
    }
}
