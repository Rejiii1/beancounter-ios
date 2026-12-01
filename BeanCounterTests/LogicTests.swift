import XCTest
@testable import BeanCounter

/// Placeholder data only. Never put real households, names or exports in tests.
final class StatsTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    let now = ISO8601DateFormatter().date(from: "2026-03-18T15:00:00Z")!
    let machine = UUID()

    func day(_ offset: Int, hour: Int = 8) -> Date {
        let start = cal.startOfDay(for: now)
        return cal.date(byAdding: .hour, value: hour, to: cal.date(byAdding: .day, value: offset, to: start)!)!
    }

    func brew(_ offset: Int, cups: Int = 1, cost: Int = 50, baseline: Int = 550, dumped: Bool = false) -> BrewFact {
        BrewFact(date: day(offset), cups: cups, costCents: cost, baselineCents: baseline, machineID: machine, brewerID: nil, dumped: dumped)
    }

    func compute(_ brews: [BrewFact], machineCost: Int = 100_000) -> StatsResult {
        Stats.compute(brews: brews, machines: [MachineFact(id: machine, name: "Sample machine", costCents: machineCost)],
                      comparisons: [], brewers: [], baselineID: nil, now: now, calendar: cal)
    }

    func testSavingsAndPeriods() {
        let r = compute([brew(0, cups: 2), brew(-1), brew(-10), brew(-40)])
        XCTAssertEqual(r.totalCups, 5)
        XCTAssertEqual(r.totalSavingsCents, 5 * 500)
        XCTAssertEqual(r.today.cups, 2)
        XCTAssertEqual(r.week.cups, 3)
        XCTAssertEqual(r.month.cups, 4)
        XCTAssertEqual(r.year.cups, 5)
    }

    func testDumpedShotsCountForNothing() {
        let r = compute([brew(0), brew(0, dumped: true)])
        XCTAssertEqual(r.totalCups, 1)
        XCTAssertEqual(r.dumpedShots, 1)
        XCTAssertEqual(r.totalSavingsCents, 500)
    }

    func testStreaks() {
        let r = compute([brew(-1), brew(-2), brew(-3), brew(-5)])
        XCTAssertEqual(r.streakDays, 3, "today not logged yet keeps yesterday's streak")
        XCTAssertEqual(compute([brew(-2)]).streakDays, 0)
        XCTAssertGreaterThanOrEqual(r.streakWeeks, 1)
    }

    func testBreakEven() {
        let r = compute((0..<10).map { brew(-$0) }, machineCost: 3_000)
        let m = r.machines[0]
        XCTAssertTrue(m.paidOff)
        XCTAssertEqual(m.remainingCents, 0)
        XCTAssertEqual(m.paidOffDate, day(-4), "the 6th cup clears 3,000 at 500 a cup")

        let open = compute([brew(0)], machineCost: 2_000).machines[0]
        XCTAssertFalse(open.paidOff)
        XCTAssertEqual(open.remainingCents, 1_500)
        XCTAssertEqual(open.cupsToBreakEven, 3)
        XCTAssertNotNil(open.projectedDate)
        XCTAssertEqual(open.progress, 0.25, accuracy: 0.0001)
    }

    func testComparisonsUseTodaysPrices() {
        let c = UUID()
        let r = Stats.compute(brews: [brew(0, cups: 2, cost: 100)], machines: [],
                              comparisons: [ComparisonFact(id: c, label: "Sample comparison", priceCents: 300)],
                              brewers: [], baselineID: c, now: now, calendar: cal)
        XCTAssertEqual(r.comparisons[0].wouldHaveSpentCents, 600)
        XCTAssertEqual(r.comparisons[0].savingsCents, 400)
        XCTAssertTrue(r.comparisons[0].isBaseline)
    }

    func testWidgetSnapshot() throws {
        let r = compute([brew(0, cups: 2), brew(-1), brew(-3)], machineCost: 3_000)
        let snap = WidgetSnapshot.make(from: r, household: "Sample Home", symbol: "$", baselineLabel: "Sample comparison",
                                       now: now, calendar: cal)
        XCTAssertEqual(snap.days.count, 14)
        XCTAssertEqual(snap.day(now, calendar: cal).cups, 2)
        XCTAssertEqual(snap.day(now, calendar: cal).savingsCents, 1_000)
        XCTAssertEqual(snap.week(ending: now, calendar: cal).map(\.cups), [0, 0, 0, 1, 0, 1, 2])
        let tomorrow = cal.date(byAdding: .day, value: 1, to: now)!
        XCTAssertEqual(snap.day(tomorrow, calendar: cal).cups, 0, "today rolls over at midnight")
        XCTAssertEqual(snap.machine?.costCents, 3_000)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        XCTAssertTrue(WidgetSnapshot.store(snap, in: dir))
        XCTAssertFalse(WidgetSnapshot.store(snap, in: dir), "unchanged snapshot doesn't reload widgets")
        XCTAssertEqual(WidgetSnapshot.load(from: dir), snap)
    }

    func testLast30HasThirtyDays() {
        let r = compute([brew(0)])
        XCTAssertEqual(r.last30.count, 30)
        XCTAssertEqual(r.last30.last?.cups, 1)
    }
}

final class ShotTests: XCTestCase {
    func testDumped() {
        XCTAssertFalse(Shot.isDumped(nil))
        XCTAssertFalse(Shot.isDumped(""))
        XCTAssertFalse(Shot.isDumped("keeper"))
        XCTAssertTrue(Shot.isDumped("sour"))
    }

    func testRatioAndExtraction() {
        XCTAssertEqual(Shot.ratio(dose: 18, yield: 36), 2)
        XCTAssertNil(Shot.ratio(dose: 0, yield: 36))
        XCTAssertEqual(Shot.extractionYield(tds: 9, dose: 18, yield: 40)!, 20, accuracy: 0.001)
    }

    func testTips() {
        XCTAssertEqual(Shot.tip(method: "Espresso", dose: 18, yield: 36, seconds: 18, rating: 0, outcome: nil)?.tone, .adjust)
        XCTAssertEqual(Shot.tip(method: "Espresso", dose: 18, yield: 36, seconds: 28, rating: 5, outcome: "keeper")?.tone, .good)
        XCTAssertNil(Shot.tip(method: "Espresso", dose: 18, yield: 36, seconds: 28, rating: 0, outcome: nil))
    }

    func testFlavorsRoundTrip() {
        XCTAssertEqual(Shot.splitFlavors(Shot.joinFlavors(["Nutty", "Choc, dark"])), ["Nutty", "Choc  dark"])
    }

    func testTastingRoundTrip() {
        let s = Shot.encodeTasting(["acidity": 3, "body": 0, "balance": 9])
        XCTAssertEqual(Shot.decodeTasting(s), ["acidity": 3, "balance": 5])
        XCTAssertEqual(Shot.encodeTasting([:]), "")
        XCTAssertEqual(Shot.decodeTasting("not json"), [:])
    }

    func testBestRecipePrefersRatingThenKeeper() {
        let now = Date()
        let shots = [
            Shot.RecipeShot(dose: 18, yield: 40, seconds: 25, grind: "3", tempC: nil, rating: 3, outcome: "keeper", date: now),
            Shot.RecipeShot(dose: 18, yield: 36, seconds: 29, grind: "2.2", tempC: 93, rating: 5, outcome: "sour", date: now.addingTimeInterval(-60)),
            Shot.RecipeShot(dose: 18.5, yield: 38, seconds: 28, grind: "2.4", tempC: 94, rating: 5, outcome: "", date: now.addingTimeInterval(-120)),
            Shot.RecipeShot(dose: nil, yield: 38, seconds: 28, grind: "1", tempC: nil, rating: 5, outcome: "", date: now),
        ]
        XCTAssertEqual(Shot.bestRecipe(shots)?.grind, "2.4")
        XCTAssertNil(Shot.bestRecipe([]))
    }

    func testCostOrder() {
        XCTAssertEqual(Cost.perCup(override: 10, beanPriceCents: 2000, beanBagGrams: 250, dose: 18, machineCents: 30, householdDefault: 45), 10)
        XCTAssertEqual(Cost.perCup(override: nil, beanPriceCents: 2000, beanBagGrams: 250, dose: 18, machineCents: 30, householdDefault: 45), 144)
        XCTAssertEqual(Cost.perCup(override: nil, beanPriceCents: nil, beanBagGrams: 250, dose: 18, machineCents: 30, householdDefault: 45), 30)
        XCTAssertEqual(Cost.perCup(override: nil, beanPriceCents: nil, beanBagGrams: nil, dose: nil, machineCents: nil, householdDefault: 45), 45)
    }

    func testInventory() {
        XCTAssertEqual(Inventory.remaining(bag: 250, used: 36, adjustment: 0), 214)
        let adj = Inventory.adjustment(toReach: 100, bag: 250, used: 36)
        XCTAssertEqual(Inventory.remaining(bag: 250, used: 36, adjustment: adj), 100)
        XCTAssertTrue(Inventory.isLow(remaining: 30, dose: 18))
        XCTAssertFalse(Inventory.isLow(remaining: 40, dose: 18))
    }

    func testFreshness() {
        XCTAssertEqual(Freshness.stage(days: 2), .resting)
        XCTAssertEqual(Freshness.stage(days: 10), .peak)
        XCTAssertEqual(Freshness.stage(days: 30), .fading)
        XCTAssertEqual(Freshness.stage(days: 60), .stale)
        XCTAssertEqual(Freshness.stage(days: -1), .future)
    }

    func testMoneyParsing() {
        XCTAssertEqual(Fmt.cents(from: "4.50"), 450)
        XCTAssertEqual(Fmt.cents(from: "$1,299.99"), 129_999)
        XCTAssertEqual(Fmt.cents(from: "4,5"), 450)
        XCTAssertNil(Fmt.cents(from: ""))
        XCTAssertEqual(Fmt.money(-120, "$"), "\u{2212}$1.20")
    }
}
