import SwiftUI
import WidgetKit

@main
struct BeanCounterWidgetBundle: WidgetBundle {
    var body: some Widget {
        SavingsWidget()
        PayoffWidget()
        GlanceWidget()
    }
}

struct Entry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

/// The app rewrites the snapshot and reloads widgets whenever data changes.
/// A second entry at midnight rolls "today" over without the app.
struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: Date(), snapshot: .sample) }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        let snap = WidgetSnapshot.load()
        completion(Entry(date: Date(), snapshot: context.isPreview ? (snap ?? .sample) : snap))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let snap = WidgetSnapshot.load()
        let now = Date()
        let midnight = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now)) ?? now
        let entries = [Entry(date: now, snapshot: snap), Entry(date: midnight, snapshot: snap)]
        let next = Calendar.current.date(byAdding: .day, value: 1, to: midnight) ?? midnight
        completion(Timeline(entries: entries, policy: .after(next)))
    }
}

private let ledgerURL = URL(string: "beancounter://ledger")!
private let logURL = URL(string: "beancounter://log")!

// MARK: Widgets

struct SavingsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SavingsWidget", provider: Provider()) { entry in
            SavingsView(entry: entry)
                .containerBackground(Theme.paper, for: .widget)
                .widgetURL(ledgerURL)
        }
        .configurationDisplayName("Savings")
        .description("What your home coffee has saved, and today's cups.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct PayoffWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PayoffWidget", provider: Provider()) { entry in
            PayoffView(entry: entry)
                .containerBackground(for: .widget) { Theme.paper }
                .widgetURL(ledgerURL)
        }
        .configurationDisplayName("Machine payoff")
        .description("How close your machine is to paying for itself.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

struct GlanceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GlanceWidget", provider: Provider()) { entry in
            GlanceView(entry: entry)
                .containerBackground(for: .widget) { Color.clear }
                .widgetURL(logURL)
        }
        .configurationDisplayName("Today")
        .description("Cups today and total saved, on the Lock Screen.")
        .supportedFamilies([.accessoryInline, .accessoryRectangular])
    }
}

// MARK: Views

private struct Eyebrow: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 9, weight: .bold))
            .tracking(1.2)
            .foregroundStyle(Theme.muted)
            .lineLimit(1)
    }
}

private struct EmptyWidget: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "cup.and.saucer.fill").font(.title2).foregroundStyle(Theme.crema)
            Text("Log a coffee in BeanCounter").font(.caption.weight(.semibold)).multilineTextAlignment(.center)
                .foregroundStyle(Theme.ink)
        }
    }
}

struct SavingsView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    var body: some View {
        if let s = entry.snapshot {
            switch family {
            case .systemMedium: medium(s)
            default: small(s)
            }
        } else {
            EmptyWidget()
        }
    }

    private func small(_ s: WidgetSnapshot) -> some View {
        let today = s.day(entry.date)
        return VStack(alignment: .leading, spacing: 2) {
            Eyebrow(text: "Saved")
            Text(Fmt.dollars(s.totalSavingsCents, s.symbol))
                .font(.system(size: 34, weight: .bold).monospacedDigit())
                .foregroundStyle(s.totalSavingsCents < 0 ? Theme.red : Theme.cash)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            Text("\(s.totalCups.formatted()) cups").font(.caption.monospacedDigit()).foregroundStyle(Theme.muted)
            Spacer(minLength: 0)
            WeekBars(days: s.week(ending: entry.date)).frame(height: 26)
            HStack {
                Text("Today").foregroundStyle(Theme.muted)
                Spacer()
                Text("\(today.cups) · \(Fmt.money(today.savingsCents, s.symbol, sign: true))")
                    .foregroundStyle(Theme.ink)
            }
            .font(.caption2.weight(.medium).monospacedDigit())
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func medium(_ s: WidgetSnapshot) -> some View {
        let today = s.day(entry.date)
        let week = s.week(ending: entry.date)
        let weekCups = week.reduce(0) { $0 + $1.cups }
        let weekSaved = week.reduce(0) { $0 + $1.savingsCents }
        return HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Eyebrow(text: "Saved vs \(s.baselineLabel.lowercased())")
                Text(Fmt.dollars(s.totalSavingsCents, s.symbol))
                    .font(.system(size: 38, weight: .bold).monospacedDigit())
                    .foregroundStyle(s.totalSavingsCents < 0 ? Theme.red : Theme.cash)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                Text("\(s.totalCups.formatted()) cups · \(Fmt.money(s.avgSavingsPerCupCents, s.symbol)) each")
                    .font(.caption.monospacedDigit()).foregroundStyle(Theme.muted).lineLimit(1)
                Spacer(minLength: 0)
                if let m = s.machine {
                    MachineMeter(machine: m, symbol: s.symbol, compact: true)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Stat(label: "Today", value: "\(today.cups)", note: Fmt.money(today.savingsCents, s.symbol, sign: true))
                    Stat(label: "7 days", value: "\(weekCups)", note: Fmt.money(weekSaved, s.symbol, sign: true))
                }
                WeekBars(days: week).frame(maxHeight: .infinity)
                Link(destination: logURL) {
                    Label("Log", systemImage: "plus")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(Theme.cash, in: Capsule())
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 120)
        }
    }
}

private struct Stat: View {
    let label: String
    let value: String
    let note: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.system(size: 9, weight: .medium)).foregroundStyle(Theme.muted)
            Text(value).font(.system(size: 17, weight: .bold).monospacedDigit()).foregroundStyle(Theme.ink)
            Text(note).font(.system(size: 9).monospacedDigit()).foregroundStyle(Theme.cash).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Seven thin bars, today's in full crema, like the app's last-30-days chart.
private struct WeekBars: View {
    let days: [WidgetSnapshot.Day]

    var body: some View {
        let top = max(1, days.map(\.cups).max() ?? 1)
        GeometryReader { g in
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                    let isToday = i == days.count - 1
                    let pct = d.cups > 0 ? max(0.12, Double(d.cups) / Double(top)) : 0.05
                    RoundedRectangle(cornerRadius: 2)
                        .fill(isToday ? Theme.crema : (d.cups > 0 ? Theme.crema.opacity(0.5) : Theme.line))
                        .frame(height: g.size.height * pct)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: g.size.height, alignment: .bottom)
        }
    }
}

private struct MachineMeter: View {
    let machine: WidgetSnapshot.Machine
    let symbol: String
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(machine.name).font(.caption2.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                Spacer()
                if machine.paidOff {
                    Image(systemName: "checkmark.circle.fill").font(.caption2).foregroundStyle(Theme.cash)
                } else {
                    Text("\(Int((machine.progress * 100).rounded(.down)))%")
                        .font(.caption2.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.muted)
                }
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.line)
                    Capsule().fill(machine.paidOff ? Theme.cash : Theme.crema)
                        .frame(width: g.size.width * min(1, max(0, machine.progress)))
                }
            }
            .frame(height: compact ? 6 : 8)
            if !compact {
                Text(machine.paidOff
                     ? "+\(Fmt.dollars(machine.savingsCents - machine.costCents, symbol)) past payoff"
                     : "\(Fmt.dollars(machine.remainingCents, symbol)) to go")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(machine.paidOff ? Theme.cash : Theme.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }
}

struct PayoffView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    var body: some View {
        if let s = entry.snapshot, let m = s.machine {
            switch family {
            case .accessoryCircular:
                Gauge(value: min(1, max(0, m.progress))) {
                    Image(systemName: "cup.and.saucer.fill")
                } currentValueLabel: {
                    Text("\(Int((m.progress * 100).rounded(.down)))")
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .widgetAccentable()
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 2) {
                    Text(m.name).font(.headline).lineLimit(1).widgetAccentable()
                    Gauge(value: min(1, max(0, m.progress))) { EmptyView() }
                        .gaugeStyle(.accessoryLinearCapacity)
                    Text(m.paidOff ? "Paid off" : "\(Fmt.dollars(m.remainingCents, s.symbol)) to go · \(Int((m.progress * 100).rounded(.down)))%")
                        .font(.caption)
                }
            default:
                VStack(alignment: .leading, spacing: 4) {
                    Eyebrow(text: "Payoff")
                    Text(m.paidOff ? "Paid off" : "\(Int((m.progress * 100).rounded(.down)))%")
                        .font(.system(size: 34, weight: .bold).monospacedDigit())
                        .foregroundStyle(m.paidOff ? Theme.cash : Theme.ink)
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    MachineMeter(machine: m, symbol: s.symbol)
                    if !m.paidOff, let d = m.projectedDate {
                        Text("around \(d.formatted(.dateTime.month(.abbreviated).day()))")
                            .font(.caption2).foregroundStyle(Theme.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else if family == .accessoryCircular || family == .accessoryRectangular {
            Image(systemName: "cup.and.saucer")
        } else {
            VStack(spacing: 6) {
                Image(systemName: "scalemass").font(.title2).foregroundStyle(Theme.crema)
                Text("Add your machine's price in BeanCounter").font(.caption.weight(.semibold))
                    .multilineTextAlignment(.center).foregroundStyle(Theme.ink)
            }
        }
    }
}

struct GlanceView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    var body: some View {
        let s = entry.snapshot
        let today = s?.day(entry.date)
        switch family {
        case .accessoryInline:
            if let s, let today {
                Label("\(today.cups) today · \(Fmt.dollars(s.totalSavingsCents, s.symbol)) saved", systemImage: "cup.and.saucer.fill")
            } else {
                Label("BeanCounter", systemImage: "cup.and.saucer.fill")
            }
        default:
            if let s, let today {
                VStack(alignment: .leading, spacing: 1) {
                    Label("BeanCounter", systemImage: "cup.and.saucer.fill").font(.caption2).widgetAccentable()
                    Text("\(Fmt.dollars(s.totalSavingsCents, s.symbol)) saved").font(.headline.monospacedDigit())
                    Text("\(today.cups) \(today.cups == 1 ? "cup" : "cups") today · \(s.streakWeeks)-week streak")
                        .font(.caption.monospacedDigit())
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text("Log a coffee to start").font(.caption)
            }
        }
    }
}
