import CoreData
import Charts
import SwiftUI

struct StatsView: View {
    @ObservedObject var household: Household
    @FetchRequest private var brews: FetchedResults<Brew>

    init(household: Household) {
        self.household = household
        let r = NSFetchRequest<Brew>(entityName: "Brew")
        r.predicate = NSPredicate(format: "household == %@", household)
        r.sortDescriptors = [NSSortDescriptor(key: "brewedAt", ascending: true)]
        _brews = FetchRequest(fetchRequest: r)
    }

    var body: some View {
        let sym = household.symbol
        let baseline = household.baseline
        let stats = Stats.compute(
            brews: brews.map(\.fact),
            machines: household.sortedMachines.compactMap { m in m.uuid.map { MachineFact(id: $0, name: m.displayName, costCents: m.totalCostCents) } },
            comparisons: household.sortedComparisons.compactMap { c in c.uuid.map { ComparisonFact(id: $0, label: c.displayLabel, priceCents: Int(c.priceCents)) } },
            brewers: household.sortedBrewers.compactMap { b in b.uuid.map { BrewerFact(id: $0, name: b.displayName) } },
            baselineID: baseline?.uuid
        )
        NavigationStack {
            List {
                hero(stats, baseline: baseline, sym: sym)
                machines(stats, sym: sym)
                charts(stats, sym: sym)
                comparisons(stats, sym: sym)
                brewers(stats)
                habits(stats, sym: sym)
            }
            .navigationTitle("Savings")
        }
    }

    @ViewBuilder
    private func hero(_ stats: StatsResult, baseline: Comparison?, sym: String) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text("Saved so far").font(.subheadline).foregroundStyle(.secondary)
                Text(Fmt.money(stats.totalSavingsCents, sym))
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .foregroundStyle(stats.totalSavingsCents >= 0 ? Theme.cash : Theme.red)
                Text(summaryLine(stats, baseline: baseline, sym: sym))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 6)
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    PeriodTile(title: "Today", total: stats.today, sym: sym)
                    PeriodTile(title: "7 days", total: stats.week, sym: sym)
                }
                GridRow {
                    PeriodTile(title: "This month", total: stats.month, sym: sym)
                    PeriodTile(title: "This year", total: stats.year, sym: sym)
                }
            }
            .padding(.vertical, 4)
        }
        if stats.totalCups == 0 {
            Section {
                ContentUnavailableView("No cups yet", systemImage: "cup.and.saucer",
                                       description: Text("Log a coffee and your savings start here."))
            }
        }
    }

    @ViewBuilder
    private func machines(_ stats: StatsResult, sym: String) -> some View {
        if !stats.machines.isEmpty {
            Section("Paying off the machine") {
                ForEach(stats.machines) { m in MachineRow(m: m, sym: sym) }
            }
        }
    }

    @ViewBuilder
    private func charts(_ stats: StatsResult, sym: String) -> some View {
        if stats.series.count > 1 {
            Section("Savings over time") {
                SavingsChart(series: stats.series, sym: sym)
            }
        }
        if stats.totalCups > 0 {
            Section("Last 30 days") {
                Chart(stats.last30) { p in
                    BarMark(x: .value("Day", p.date, unit: .day), y: .value("Cups", p.cups))
                        .foregroundStyle(Theme.crema)
                }
                .frame(height: 140)
                .padding(.vertical, 6)
            }
        }
    }

    @ViewBuilder
    private func comparisons(_ stats: StatsResult, sym: String) -> some View {
        if !stats.comparisons.isEmpty && stats.totalCups > 0 {
            Section {
                ForEach(stats.comparisons) { c in ComparisonRow(c: c, sym: sym) }
            } header: {
                Text("If you'd bought them out")
            } footer: {
                Text("At today's prices, against what your cups actually cost (\(Fmt.dollars(stats.totalHomeCostCents, sym))).")
            }
        }
    }

    @ViewBuilder
    private func brewers(_ stats: StatsResult) -> some View {
        let active = stats.brewers.filter { $0.cups > 0 }
        if active.count > 1 {
            Section("Who's brewing") {
                ForEach(active) { b in
                    LabeledContent(b.name, value: "\(b.cups) cups · \(Int((b.share * 100).rounded()))%")
                }
            }
        }
    }

    @ViewBuilder
    private func habits(_ stats: StatsResult, sym: String) -> some View {
        if stats.totalCups > 0 {
            Section("Habits") {
                LabeledContent("Streak", value: streakText(stats))
                LabeledContent("Cups a day", value: String(format: "%.1f", stats.cupsPerDay))
                if let d = stats.busiestWeekday { LabeledContent("Busiest day", value: Fmt.weekday(d)) }
                if let h = stats.busiestHour { LabeledContent("Busiest hour", value: Fmt.hour(h)) }
                LabeledContent("Saving per cup", value: Fmt.money(stats.avgSavingsPerCupCents, sym))
                LabeledContent("On pace for", value: "\(Fmt.dollars(stats.projectedYearSavingsCents, sym)) a year")
                if stats.dumpedShots > 0 {
                    LabeledContent("Dumped shots", value: "\(stats.dumpedShots)")
                }
            }
        }
    }

    private func summaryLine(_ s: StatsResult, baseline: Comparison?, sym: String) -> String {
        var parts = ["\(s.totalCups) \(s.totalCups == 1 ? "cup" : "cups")"]
        if let b = baseline {
            parts.append("vs. \(b.displayLabel.lowercased())")
            let worth = s.coffeesWorth(baselineCents: Int(b.priceCents))
            if worth > 0 { parts.append("that's \(worth) on the house") }
        }
        return parts.joined(separator: " · ")
    }

    private func streakText(_ s: StatsResult) -> String {
        let days = s.streakDays == 1 ? "1 day" : "\(s.streakDays) days"
        let weeks = s.streakWeeks == 1 ? "1 week" : "\(s.streakWeeks) weeks"
        return "\(days) · \(weeks)"
    }
}

private struct SavingsChart: View {
    let series: [DayPoint]
    let sym: String

    var body: some View {
        Chart(series) { p in
            AreaMark(x: .value("Day", p.date), y: .value("Saved", Double(p.savingsCents) / 100))
                .foregroundStyle(Theme.cash.opacity(0.2))
            LineMark(x: .value("Day", p.date), y: .value("Saved", Double(p.savingsCents) / 100))
                .foregroundStyle(Theme.cash)
        }
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel {
                    if let d = value.as(Double.self) { Text("\(sym)\(Int(d))") }
                }
            }
        }
        .frame(height: 180)
        .padding(.vertical, 6)
    }
}

private struct ComparisonRow: View {
    let c: ComparisonStats
    let sym: String

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(c.label)
                    if c.isBaseline {
                        Text("baseline")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Theme.crema.opacity(0.15), in: Capsule())
                    }
                }
                Text("\(Fmt.money(c.priceCents, sym)) a cup · would have cost \(Fmt.dollars(c.wouldHaveSpentCents, sym))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(Fmt.dollars(c.savingsCents, sym))
                .font(.headline)
                .foregroundStyle(c.savingsCents >= 0 ? Theme.cash : Theme.red)
        }
    }
}

private struct PeriodTile: View {
    let title: String
    let total: PeriodTotal
    let sym: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(Fmt.money(total.savingsCents, sym)).font(.headline).foregroundStyle(Theme.cash)
            Text(total.cups == 1 ? "1 cup" : "\(total.cups) cups").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct MachineRow: View {
    let m: MachineStats
    let sym: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(m.name).font(.headline)
                Spacer()
                if m.paidOff {
                    Label("Paid off", systemImage: "checkmark.seal.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.cash)
                } else {
                    Text("\(Int((m.progress * 100).rounded(.down)))%").font(.subheadline.weight(.semibold))
                }
            }
            ProgressView(value: m.progress)
                .tint(m.paidOff ? Theme.cash : Theme.crema)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private var detail: String {
        if m.costCents == 0 { return "\(m.cups) cups · add its price in Settings to track payoff" }
        if m.paidOff {
            let when = m.paidOffDate.map { " on \($0.formatted(date: .abbreviated, time: .omitted))" } ?? ""
            return "Paid for itself\(when). \(Fmt.dollars(m.savingsCents - m.costCents, sym)) of pure gravy since."
        }
        var s = "\(Fmt.dollars(m.savingsCents, sym)) of \(Fmt.dollars(m.costCents, sym))"
        if m.cupsToBreakEven > 0 { s += " · \(m.cupsToBreakEven) cups to go" }
        if let d = m.projectedDate { s += " · around \(d.formatted(date: .abbreviated, time: .omitted))" }
        return s
    }
}
