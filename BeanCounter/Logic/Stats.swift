import Foundation

/// One logged brew, reduced to what the numbers need. Pure value type so the
/// stats can be tested without Core Data.
struct BrewFact: Equatable {
    var date: Date
    var cups: Int
    var costCents: Int
    var baselineCents: Int
    var machineID: UUID?
    var brewerID: UUID?
    var dumped: Bool = false

    var savingsCents: Int { cups * (baselineCents - costCents) }
}

struct MachineFact: Equatable {
    var id: UUID
    var name: String
    var costCents: Int
}

struct ComparisonFact: Equatable {
    var id: UUID
    var label: String
    var priceCents: Int
}

struct BrewerFact: Equatable {
    var id: UUID
    var name: String
}

struct PeriodTotal: Equatable {
    var cups = 0
    var savingsCents = 0
}

struct MachineStats: Equatable, Identifiable {
    var id: UUID
    var name: String
    var costCents: Int
    var cups: Int
    var savingsCents: Int
    var progress: Double
    var paidOff: Bool
    var remainingCents: Int
    var cupsToBreakEven: Int
    var paidOffDate: Date?
    var projectedDate: Date?
}

struct ComparisonStats: Equatable, Identifiable {
    var id: UUID
    var label: String
    var priceCents: Int
    var wouldHaveSpentCents: Int
    var savingsCents: Int
    var isBaseline: Bool
}

struct BrewerStats: Equatable, Identifiable {
    var id: UUID
    var name: String
    var cups: Int
    var savingsCents: Int
    var share: Double
}

struct DayPoint: Equatable, Identifiable {
    var date: Date
    var cups: Int
    var savingsCents: Int
    var id: Date { date }
}

struct StatsResult: Equatable {
    var totalCups = 0
    var totalSavingsCents = 0
    var totalHomeCostCents = 0
    var cupsPerDay = 0.0
    var today = PeriodTotal()
    var week = PeriodTotal()
    var month = PeriodTotal()
    var year = PeriodTotal()
    var machines: [MachineStats] = []
    var comparisons: [ComparisonStats] = []
    var brewers: [BrewerStats] = []
    var streakDays = 0
    var streakWeeks = 0
    var busiestWeekday: Int? = nil
    var busiestHour: Int? = nil
    var last30: [DayPoint] = []
    var series: [DayPoint] = []
    var dumpedShots = 0

    var avgSavingsPerCupCents: Int { totalCups > 0 ? Int((Double(totalSavingsCents) / Double(totalCups)).rounded()) : 0 }
    var projectedYearSavingsCents: Int {
        totalCups > 0 ? Int((cupsPerDay * 365 * Double(totalSavingsCents) / Double(totalCups)).rounded()) : 0
    }
    func coffeesWorth(baselineCents: Int) -> Int { baselineCents > 0 ? max(0, totalSavingsCents / baselineCents) : 0 }
}

/// Port of the web app's stats engine. Cost and baseline are frozen on each
/// brew, so changing a price later never rewrites history. Dumped shots count
/// for nothing (no cups, no savings) but still show in history.
enum Stats {
    static func compute(brews all: [BrewFact], machines: [MachineFact], comparisons: [ComparisonFact],
                        brewers: [BrewerFact], baselineID: UUID?, now: Date = Date(),
                        calendar: Calendar = .current) -> StatsResult {
        var r = StatsResult()
        let brews = all.filter { !$0.dumped }.sorted { $0.date < $1.date }
        r.dumpedShots = all.count - brews.count

        let today = calendar.startOfDay(for: now)
        let weekStart = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        let monthComps = calendar.dateComponents([.year, .month], from: now)
        let yearComp = calendar.component(.year, from: now)

        var perMachine: [UUID: (cups: Int, savings: Int)] = [:]
        var perBrewer: [UUID: (cups: Int, savings: Int)] = [:]
        var daily: [Date: Int] = [:]
        var byWeekday = [Int](repeating: 0, count: 7)
        var byHour = [Int](repeating: 0, count: 24)
        var series: [DayPoint] = []

        for b in brews {
            let s = b.savingsCents
            r.totalCups += b.cups
            r.totalHomeCostCents += b.cups * b.costCents
            r.totalSavingsCents += s
            if let m = b.machineID {
                perMachine[m, default: (0, 0)].cups += b.cups
                perMachine[m, default: (0, 0)].savings += s
            }
            if let u = b.brewerID {
                perBrewer[u, default: (0, 0)].cups += b.cups
                perBrewer[u, default: (0, 0)].savings += s
            }
            let day = calendar.startOfDay(for: b.date)
            daily[day, default: 0] += b.cups
            byWeekday[calendar.component(.weekday, from: b.date) - 1] += b.cups
            byHour[calendar.component(.hour, from: b.date)] += b.cups

            if day == today { r.today.cups += b.cups; r.today.savingsCents += s }
            if day >= weekStart && day <= today { r.week.cups += b.cups; r.week.savingsCents += s }
            let c = calendar.dateComponents([.year, .month], from: b.date)
            if c.year == monthComps.year && c.month == monthComps.month { r.month.cups += b.cups; r.month.savingsCents += s }
            if c.year == yearComp { r.year.cups += b.cups; r.year.savingsCents += s }

            if let last = series.last, last.date == day {
                series[series.count - 1].cups = r.totalCups
                series[series.count - 1].savingsCents = r.totalSavingsCents
            } else {
                series.append(DayPoint(date: day, cups: r.totalCups, savingsCents: r.totalSavingsCents))
            }
        }
        r.series = series

        // Pace: rolling 30-day rate, else the lifetime average.
        let start30 = now.addingTimeInterval(-30 * 86_400)
        let cups30 = brews.filter { $0.date >= start30 }.reduce(0) { $0 + $1.cups }
        if cups30 > 0 {
            r.cupsPerDay = Double(cups30) / 30
        } else if let first = brews.first, r.totalCups > 0 {
            r.cupsPerDay = Double(r.totalCups) / max(1, now.timeIntervalSince(first.date) / 86_400)
        }

        r.machines = machines.map { m in
            let agg = perMachine[m.id] ?? (0, 0)
            let paidOff = m.costCents > 0 && agg.savings >= m.costCents
            let remaining = max(0, m.costCents - agg.savings)
            let perCup = agg.cups > 0 ? Double(agg.savings) / Double(agg.cups) : 0
            let cupsLeft = remaining > 0 && perCup > 0 ? Int((Double(remaining) / perCup).rounded(.up)) : 0
            var paidOffDate: Date?
            if paidOff {
                var run = 0
                for b in brews where b.machineID == m.id {
                    run += b.savingsCents
                    if run >= m.costCents { paidOffDate = b.date; break }
                }
            }
            var projected: Date?
            let perDay = r.cupsPerDay * perCup
            if !paidOff && perDay > 0 && remaining > 0 {
                projected = calendar.startOfDay(for: now.addingTimeInterval(Double(remaining) / perDay * 86_400))
            }
            return MachineStats(id: m.id, name: m.name, costCents: m.costCents, cups: agg.cups, savingsCents: agg.savings,
                                progress: m.costCents > 0 ? min(1, max(0, Double(agg.savings) / Double(m.costCents))) : 1,
                                paidOff: paidOff, remainingCents: remaining, cupsToBreakEven: cupsLeft,
                                paidOffDate: paidOffDate, projectedDate: projected)
        }

        // "If you'd bought these out instead", at today's prices on purpose.
        let baseline = comparisons.first { $0.id == baselineID } ?? comparisons.first
        r.comparisons = comparisons.map { c in
            ComparisonStats(id: c.id, label: c.label, priceCents: c.priceCents,
                            wouldHaveSpentCents: r.totalCups * c.priceCents,
                            savingsCents: r.totalCups * c.priceCents - r.totalHomeCostCents,
                            isBaseline: c.id == baseline?.id)
        }

        r.brewers = brewers.map { u in
            let agg = perBrewer[u.id] ?? (0, 0)
            return BrewerStats(id: u.id, name: u.name, cups: agg.cups, savingsCents: agg.savings,
                               share: r.totalCups > 0 ? Double(agg.cups) / Double(r.totalCups) : 0)
        }

        if r.totalCups > 0 {
            r.busiestWeekday = byWeekday.indices.max { byWeekday[$0] < byWeekday[$1] || (byWeekday[$0] == byWeekday[$1] && $0 > $1) }
            r.busiestHour = byHour.indices.max { byHour[$0] < byHour[$1] || (byHour[$0] == byHour[$1] && $0 > $1) }
        }

        r.streakDays = streakDays(Set(daily.keys), today: today, calendar: calendar)
        r.streakWeeks = streakWeeks(Set(daily.keys), today: today, calendar: calendar)

        r.last30 = (0..<30).reversed().compactMap { i in
            guard let d = calendar.date(byAdding: .day, value: -i, to: today) else { return nil }
            return DayPoint(date: d, cups: daily[d] ?? 0, savingsCents: 0)
        }
        return r
    }

    /// Consecutive days with a brew, ending today (or yesterday, if today isn't logged yet).
    static func streakDays(_ days: Set<Date>, today: Date, calendar: Calendar) -> Int {
        var cursor = days.contains(today) ? today : (calendar.date(byAdding: .day, value: -1, to: today) ?? today)
        var n = 0
        while days.contains(cursor) {
            n += 1
            guard let prev = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = prev
        }
        return n
    }

    /// Consecutive Monday-to-Sunday weeks with a brew. Weeks are the honest unit
    /// for a "most days" habit; a weekend away shouldn't end the streak.
    static func streakWeeks(_ days: Set<Date>, today: Date, calendar: Calendar) -> Int {
        var iso = Calendar(identifier: .iso8601)
        iso.timeZone = calendar.timeZone
        func weekStart(_ d: Date) -> Date {
            iso.dateInterval(of: .weekOfYear, for: d)?.start ?? d
        }
        let weeks = Set(days.map(weekStart))
        let thisWeek = weekStart(today)
        var cursor = weeks.contains(thisWeek) ? thisWeek : (iso.date(byAdding: .weekOfYear, value: -1, to: thisWeek) ?? thisWeek)
        var n = 0
        while weeks.contains(cursor) {
            n += 1
            guard let prev = iso.date(byAdding: .weekOfYear, value: -1, to: cursor) else { break }
            cursor = prev
        }
        return n
    }
}
