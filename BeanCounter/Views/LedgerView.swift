import Charts
import CoreData
import SwiftUI

/// The home screen: savings hero, period strip, machine payoff, household,
/// buy-out comparisons, fun stats and the last 30 days.
struct LedgerView: View {
    @Environment(\.persistence) private var persistence
    @Environment(\.canEdit) private var canEdit
    @EnvironmentObject private var nav: AppNav
    @ObservedObject var household: Household
    @FetchRequest private var brews: FetchedResults<Brew>
    @State private var period = 1

    init(household: Household) {
        self.household = household
        let r = NSFetchRequest<Brew>(entityName: "Brew")
        r.predicate = NSPredicate(format: "household == %@", household)
        r.sortDescriptors = [NSSortDescriptor(key: "brewedAt", ascending: true)]
        r.relationshipKeyPathsForPrefetching = ["machine", "brewer"]
        _brews = FetchRequest(fetchRequest: r)
    }

    var body: some View {
        let sym = household.symbol
        let baseline = household.baseline
        let stats = Stats.compute(
            brews: brews.map(\.fact),
            machines: household.sortedMachines.filter(\.isActive).compactMap { m in
                m.uuid.map { MachineFact(id: $0, name: m.displayName, costCents: m.totalCostCents) }
            },
            comparisons: household.sortedComparisons.compactMap { c in
                c.uuid.map { ComparisonFact(id: $0, label: c.displayLabel, priceCents: Int(c.priceCents)) }
            },
            brewers: household.sortedBrewers.compactMap { b in b.uuid.map { BrewerFact(id: $0, name: b.displayName) } },
            baselineID: baseline?.uuid
        )
        Screen {
            hero(stats, baseline: baseline, sym: sym)
            PeriodStrip(stats: stats, sym: sym, selection: $period)
            machines(stats, sym: sym, canEdit: canEdit)
            people(stats, sym: sym)
            comparisons(stats, sym: sym)
            funStats(stats, baseline: baseline)
            last30(stats, sym: sym)
            if !stats.machines.isEmpty && stats.totalCups == 0 {
                EmptyCard(systemImage: "cup.and.saucer", title: "No cups logged yet",
                          message: canEdit ? "Log your first coffee to start the ledger." : "Cups logged by the household will show up here.",
                          tint: Theme.cash, actionTitle: canEdit ? "Log a coffee" : nil) { nav.tab = .log }
            }
            Button { nav.tab = .setup } label: {
                HStack(spacing: 4) {
                    Text("Manage machines, prices & brewers")
                    Image(systemName: "chevron.right").font(.caption)
                }
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func hero(_ s: StatsResult, baseline: Comparison?, sym: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Eyebrow("Saved vs \(baseline?.displayLabel.lowercased() ?? "buying out")")
                Text(Fmt.dollars(s.totalSavingsCents, sym))
                    .font(.system(size: 56, weight: .bold).monospacedDigit())
                    .tracking(-1)
                    .foregroundStyle(s.totalSavingsCents < 0 ? Theme.red : Theme.cash)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                HStack(spacing: 10) {
                    Text("\(s.totalCups.formatted()) cups").foregroundStyle(Theme.muted)
                    if s.avgSavingsPerCupCents > 0 {
                        Text("·").foregroundStyle(Theme.line)
                        Text("\(Fmt.money(s.avgSavingsPerCupCents, sym)) saved each").foregroundStyle(Theme.cash)
                    }
                }
                .font(.subheadline.monospacedDigit())
                .padding(.top, 4)
            }
            .padding([.horizontal, .top], 20)
            SavingsCurve(series: s.series)
                .frame(height: 144)
                .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 0)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder
    private func machines(_ s: StatsResult, sym: String, canEdit: Bool) -> some View {
        if s.machines.isEmpty {
            EmptyCard(systemImage: "scalemass", title: canEdit ? "Add your machine" : "No machine yet",
                      message: canEdit ? "Enter what your machine cost and BeanCounter tracks how close each cup gets you to paying it off."
                                       : "The household's owner needs to add a machine before break-even tracking starts.",
                      actionTitle: canEdit ? "Add a machine" : nil) {
                nav.addMachine = true
                nav.tab = .setup
            }
        } else {
            ForEach(s.machines) { m in
                MachineCard(m: m, sym: sym, since: household.sortedMachines.first { $0.uuid == m.id }?.purchaseDate)
            }
        }
    }

    @ViewBuilder
    private func people(_ s: StatsResult, sym: String) -> some View {
        let active = s.brewers.filter { $0.cups > 0 }.sorted { $0.cups > $1.cups }
        let colors = Dictionary(household.sortedBrewers.compactMap { b in b.uuid.map { ($0, b.colorHex ?? "") } },
                                uniquingKeysWith: { a, _ in a })
        if active.count > 1 {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 6) {
                    Image(systemName: "person.2").font(.caption).foregroundStyle(Theme.muted)
                    Eyebrow("Household")
                }
                ForEach(active) { u in
                    let color = Color(hexString: colors[u.id])
                    HStack(spacing: 12) {
                        BrewerBadge(name: u.name, colorHex: colors[u.id])
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(u.name).font(.subheadline.weight(.medium))
                                Spacer()
                                Text("\(u.cups) cups").font(.caption.monospacedDigit()).foregroundStyle(Theme.muted)
                            }
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Theme.line)
                                    Capsule().fill(color).frame(width: g.size.width * u.share)
                                }
                            }
                            .frame(height: 6)
                        }
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(Fmt.money(u.savingsCents, sym)).font(.caption.weight(.medium).monospacedDigit()).foregroundStyle(Theme.cash)
                            Text("\(Int((u.share * 100).rounded()))%").font(.system(size: 10)).foregroundStyle(Theme.muted)
                        }
                    }
                }
            }
            .card()
        } else if let u = active.first {
            HStack(spacing: 12) {
                BrewerBadge(name: u.name, colorHex: colors[u.id])
                VStack(alignment: .leading, spacing: 2) {
                    Text(u.name).font(.subheadline.weight(.medium))
                    Text("\(u.cups) cups · \(Fmt.money(u.savingsCents, sym)) saved")
                        .font(.caption.monospacedDigit()).foregroundStyle(Theme.muted)
                }
            }
            .card(padding: 16)
        }
    }

    @ViewBuilder
    private func comparisons(_ s: StatsResult, sym: String) -> some View {
        if s.totalCups > 0 && !s.comparisons.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Eyebrow("If you'd bought \(s.totalCups.formatted()) cups out").padding(.bottom, 8)
                ForEach(Array(s.comparisons.enumerated()), id: \.element.id) { i, c in
                    if i > 0 { Rectangle().fill(Theme.line).frame(height: 1) }
                    HStack {
                        Text(c.label).font(.subheadline).lineLimit(1)
                        if c.isBaseline {
                            Text("BASE")
                                .font(.system(size: 9, weight: .semibold))
                                .tracking(1.2)
                                .foregroundStyle(Theme.crema)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.crema.opacity(0.4), lineWidth: 1))
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(Fmt.money(c.wouldHaveSpentCents, sym)).font(.subheadline.weight(.semibold).monospacedDigit())
                            Text("\(Fmt.money(c.savingsCents, sym, sign: true)) saved").font(.caption.monospacedDigit()).foregroundStyle(Theme.cash)
                        }
                    }
                    .padding(.vertical, 12)
                }
            }
            .card()
        }
    }

    @ViewBuilder
    private func funStats(_ s: StatsResult, baseline: Comparison?) -> some View {
        if s.totalCups > 0 {
            let worthNote: String = {
                guard let b = baseline else { return "cafe coffees" }
                let l = b.displayLabel.lowercased()
                return l.hasSuffix("s") ? l : l + "s"
            }()
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    MiniStat(icon: "flame", tint: Theme.crema, label: "Week streak", value: "\(s.streakWeeks)",
                             note: s.streakWeeks == 1 ? "week in a row" : "weeks in a row")
                    MiniStat(icon: "cup.and.saucer", tint: Theme.cash, label: "Cups / day",
                             value: String(format: "%.1f", s.cupsPerDay), note: "recent pace")
                }
                GridRow {
                    MiniStat(icon: "bolt", tint: Theme.crema, label: "Busiest day",
                             value: String(Fmt.weekday(s.busiestWeekday ?? 0).prefix(3)),
                             note: "peak \(Fmt.hour(s.busiestHour ?? 0))")
                    MiniStat(icon: "chart.line.uptrend.xyaxis", tint: Theme.cash, label: "Savings worth",
                             value: s.coffeesWorth(baselineCents: Int(baseline?.priceCents ?? 0)).formatted(), note: worthNote)
                }
            }
        }
    }

    @ViewBuilder
    private func last30(_ s: StatsResult, sym: String) -> some View {
        if s.totalCups > 0 {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Eyebrow("Last 30 days")
                    Spacer()
                    Text("\(Fmt.dollars(s.projectedYearSavingsCents, sym))/yr pace")
                        .font(.caption.monospacedDigit()).foregroundStyle(Theme.muted)
                }
                DailyBars(days: s.last30).frame(height: 80)
            }
            .card()
        }
    }
}

struct PeriodStrip: View {
    let stats: StatsResult
    let sym: String
    @Binding var selection: Int

    var body: some View {
        let items: [(String, PeriodTotal)] = [("Today", stats.today), ("7 days", stats.week), ("Month", stats.month), ("Year", stats.year)]
        HStack(spacing: 4) {
            ForEach(items.indices, id: \.self) { i in
                let active = i == selection
                Button { selection = i } label: {
                    VStack(spacing: 2) {
                        Text(items[i].0).font(.system(size: 10, weight: .medium))
                            .foregroundStyle(active ? Theme.paper.opacity(0.6) : Theme.muted)
                        Text("\(items[i].1.cups)").font(.system(size: 17, weight: .bold).monospacedDigit())
                        Text(Fmt.money(items[i].1.savingsCents, sym, sign: true)).font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(active ? Theme.paper.opacity(0.75) : Theme.cash)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(active ? Theme.paper : Theme.ink)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(active ? Theme.ink : Color.clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .card(padding: 8)
    }
}

struct MachineCard: View {
    let m: MachineStats
    let sym: String
    let since: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Image(systemName: "display").font(.caption).foregroundStyle(Theme.muted)
                        Text(m.name).font(.headline)
                    }
                    if let since {
                        Text("since \(since.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption).foregroundStyle(Theme.muted).padding(.leading, 22)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Fmt.dollars(m.costCents, sym)).font(.subheadline.weight(.semibold).monospacedDigit())
                    Text("\(m.cups.formatted()) cups").font(.caption.monospacedDigit()).foregroundStyle(Theme.muted)
                }
            }
            PayoffMeter(progress: m.progress, paidOff: m.paidOff)
            HStack {
                if m.paidOff {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                        Text("Paid off" + (m.paidOffDate.map { " · \($0.formatted(date: .abbreviated, time: .omitted))" } ?? ""))
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.cash)
                } else {
                    Text("\(Fmt.dollars(m.remainingCents, sym)) to go" + (m.cupsToBreakEven > 0 ? " · ~\(m.cupsToBreakEven.formatted()) cups" : ""))
                        .font(.subheadline.monospacedDigit())
                }
                Spacer()
                Text("\(Int((m.progress * 100).rounded()))%").font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.muted)
            }
            if !m.paidOff, let d = m.projectedDate {
                Text("At this pace, paid off around \(d.formatted(date: .abbreviated, time: .omitted)).")
                    .font(.caption).foregroundStyle(Theme.muted)
            } else if m.paidOff && m.cups > 0 {
                Text("Every cup since is pure savings.").font(.caption.weight(.medium)).foregroundStyle(Theme.cash)
            } else if m.costCents == 0 {
                Text("Add what it cost in Setup to track payback.").font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .card()
    }
}

struct MiniStat: View {
    let icon: String
    let tint: Color
    let label: String
    let value: String
    let note: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.caption).foregroundStyle(tint)
                Text(label.uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.5).foregroundStyle(Theme.muted)
            }
            Text(value).font(.system(size: 24, weight: .bold).monospacedDigit()).foregroundStyle(Theme.ink)
            Text(note).font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
        }
        .card(padding: 16)
    }
}

/// Cumulative savings, edge to edge, with a soft fill and an end dot.
struct SavingsCurve: View {
    let series: [DayPoint]

    var body: some View {
        if series.count < 2 {
            Text("Your savings curve appears once you have a couple of days logged.")
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let positive = (series.last?.savingsCents ?? 0) >= 0
            let color = positive ? Theme.cash : Theme.red
            let minY = min(0, series.map(\.savingsCents).min() ?? 0)
            Chart {
                ForEach(Array(series.enumerated()), id: \.offset) { i, p in
                    AreaMark(x: .value("Day", i), yStart: .value("Base", Double(minY) / 100), yEnd: .value("Saved", Double(p.savingsCents) / 100))
                        .foregroundStyle(LinearGradient(colors: [color.opacity(0.18), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Day", i), y: .value("Saved", Double(p.savingsCents) / 100))
                        .foregroundStyle(color)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                        .interpolationMethod(.monotone)
                }
                if let last = series.last {
                    PointMark(x: .value("Day", series.count - 1), y: .value("Saved", Double(last.savingsCents) / 100))
                        .foregroundStyle(color)
                        .symbolSize(60)
                }
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartLegend(.hidden)
            .chartXScale(domain: 0...(series.count - 1))
            .padding(.horizontal, 8)
            .padding(.bottom, 12)
        }
    }
}

/// 30 thin bars; today's in full crema.
struct DailyBars: View {
    let days: [DayPoint]

    var body: some View {
        let maxCups = max(1, days.map(\.cups).max() ?? 1)
        GeometryReader { g in
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                    let isToday = i == days.count - 1
                    let pct = d.cups > 0 ? max(0.1, Double(d.cups) / Double(maxCups)) : 0.03
                    RoundedRectangle(cornerRadius: 2)
                        .fill(isToday ? Theme.crema : (d.cups > 0 ? Theme.crema.opacity(0.5) : Theme.line.opacity(0.6)))
                        .frame(height: g.size.height * pct)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: g.size.height, alignment: .bottom)
        }
        .accessibilityLabel("Cups per day for the last 30 days")
    }
}
