import CoreData
import XCTest
@testable import BeanCounter

/// Placeholder data only.
final class ImportTests: XCTestCase {
    static let webExport = #"""
    {
      "version": 2,
      "exported_at": "2026-01-01T00:00:00.000Z",
      "household": { "id": 1, "name": "Sample Home", "invite_code": "AAAAAA", "created_at": "2025-06-01 10:00:00" },
      "users": [ { "id": 1, "name": "Sample Person A", "color": "#2F7D5B", "avatar": null },
                 { "id": 2, "name": "Sample Person B", "color": "#C77D32", "avatar": null } ],
      "memberships": [],
      "settings": { "currency_symbol": "$", "default_home_cost_cents": 40, "baseline_comparison_id": 2 },
      "machines": [ { "id": 1, "household_id": 1, "name": "Sample machine", "type": "espresso", "purchase_price_cents": 50000,
                      "accessories_cents": 10000, "purchase_date": "2025-05-30", "home_cost_per_cup_cents": null,
                      "notes": null, "is_active": 1, "sort_order": 0, "created_at": "2025-06-01 10:00:00" } ],
      "grinders": [], "baskets": [],
      "beans": [ { "id": 3, "household_id": 1, "roaster": "Sample Roaster", "name": "Sample Beans", "single_origin": 1,
                   "origin": "Sampleland", "variety": null, "process": "Washed", "roast_level": "Light", "roast_date": "2025-06-10",
                   "decaf": 0, "bag_g": 250, "price_cents": 2000, "remaining_g": 200, "default_dose_g": 18,
                   "tasting_notes": null, "notes": null, "photo_path": null, "archived": 0, "created_at": "2025-06-11 08:00:00" } ],
      "comparisons": [ { "id": 1, "household_id": 1, "label": "Sample cafe drink", "price_cents": 550, "sort_order": 0 },
                       { "id": 2, "household_id": 1, "label": "Sample drip", "price_cents": 300, "sort_order": 1 } ],
      "brews": [
        { "id": 10, "household_id": 1, "user_id": 2, "machine_id": 1, "bean_id": 3, "count": 1, "drink_type": "Latte",
          "dose_g": 18, "yield_g": 36, "time_s": 28.5, "temp_c": null, "grind_setting": 2.2, "tds_pct": null, "rating": 4,
          "flavor_tags": "[\"Nutty\",\"Sweet\"]", "outcome": "keeper", "note": null, "photo_path": null,
          "cost_cents": 144, "baseline_price_cents": 300, "brewed_at": "2025-06-12T07:30:00.000Z", "preinfusion_s": 4,
          "created_at": "2025-06-12 07:31:00" },
        { "id": 11, "household_id": 1, "user_id": null, "machine_id": 1, "bean_id": null, "count": 2, "drink_type": null,
          "dose_g": null, "yield_g": null, "time_s": null, "cost_cents": 40, "baseline_price_cents": 300,
          "brewed_at": "2025-06-13T07:30:00Z", "created_at": "2025-06-13 07:31:00" }
      ]
    }
    """#

    func testConvertsWebExport() throws {
        let data = Data(Self.webExport.utf8)
        XCTAssertTrue(WebImport.isWebExport(data))
        let file = try WebImport.convert(data)
        let h = file.household
        XCTAssertEqual(h.name, "Sample Home")
        XCTAssertEqual(h.defaultHomeCostCents, 40)
        XCTAssertEqual(h.machines.first?.purchasePriceCents, 50_000)
        XCTAssertEqual(h.brewers.count, 2)
        XCTAssertEqual(h.brews.count, 2)
        let b = try XCTUnwrap(h.brews.first { $0.drink == "Latte" })
        XCTAssertEqual(b.flavors, ["Nutty", "Sweet"])
        XCTAssertEqual(b.grind, "2.2")
        XCTAssertEqual(b.costCents, 144)
        XCTAssertEqual(b.brewerID, h.brewers[1].id)
        XCTAssertEqual(h.baselineComparisonID, h.comparisons[1].id)
        let bean = try XCTUnwrap(h.beans.first)
        XCTAssertEqual(Inventory.remaining(bag: bean.bagGrams, used: 18, adjustment: bean.gramsAdjustment), 200)
        XCTAssertEqual(try WebImport.convert(data).household.brews.map(\.id), h.brews.map(\.id), "ids are stable")
    }

    func testImportIntoStoreIsIdempotent() throws {
        let p = Persistence(inMemory: true)
        let home = HouseStore.createHousehold(named: "Sample Home", in: p)
        let file = try WebImport.convert(Data(Self.webExport.utf8))
        let first = HouseStore.importFile(file, into: home, applySettings: true, in: p)
        XCTAssertEqual(first.brews, 2)
        let second = HouseStore.importFile(file, into: home, applySettings: true, in: p)
        XCTAssertEqual(second.brews, 0)
        XCTAssertEqual(second.skipped, 2)
        let bean = try XCTUnwrap(home.beans?.first { $0.name == "Sample Beans" })
        XCTAssertEqual(bean.remainingGrams ?? 0, 200, accuracy: 0.01)
    }

    func testBackupRoundTrip() throws {
        let p = Persistence(inMemory: true)
        let home = HouseStore.createHousehold(named: "Sample Home", in: p)
        let m = HouseStore.addMachine(to: home, in: p)
        m.name = "Sample machine"
        m.purchasePriceCents = 30_000
        var d = BrewDraft()
        d.machine = m
        d.count = 2
        d.drink = "Espresso"
        HouseStore.log(d, in: home, by: "sample-member", persistence: p)

        let data = try HouseStore.exportFile(home)
        let file = try BackupFile.decode(data)
        XCTAssertEqual(file.household.brews.count, 1)
        XCTAssertEqual(file.household.brews[0].costCents, 45)
        XCTAssertEqual(file.household.brews[0].baselineCents, 550)

        let other = HouseStore.createHousehold(named: "Sample Other", in: p)
        let r = HouseStore.importFile(file, into: other, applySettings: true, in: p)
        XCTAssertEqual(r.brews, 1)
        XCTAssertEqual(other.brews?.first?.machine?.name, "Sample machine")
    }

    func testLogFreezesCostFromBean() {
        let p = Persistence(inMemory: true)
        let home = HouseStore.createHousehold(in: p)
        let bean = HouseStore.addBean(to: home, in: p)
        bean.name = "Sample Beans"
        bean.bagGrams = 250
        bean.priceCents = 2_000
        bean.defaultDoseGrams = 18
        var d = BrewDraft()
        d.bean = bean
        let brew = HouseStore.log(d, in: home, by: "sample-member", persistence: p)
        XCTAssertEqual(brew.costCents, 144)
        XCTAssertEqual(brew.dose, 18)
        XCTAssertEqual(bean.remainingGrams ?? 0, 232, accuracy: 0.01)
        bean.priceCents = 4_000
        XCTAssertEqual(brew.costCents, 144, "history never shifts")
    }

    func testMergeFoldsDuplicateHouseholds() throws {
        let p = Persistence(inMemory: true)
        let first = HouseStore.createHousehold(named: "Sample Home", in: p)
        let m1 = HouseStore.addMachine(to: first, in: p)
        m1.name = "Sample machine"
        m1.purchasePriceCents = 30_000
        HouseStore.addBrewer(named: "Sample Person A", to: first, in: p).memberID = "sample-member"
        var d = BrewDraft()
        d.machine = m1
        HouseStore.log(d, in: first, by: "sample-member", persistence: p)

        let second = HouseStore.createHousehold(named: "Home", in: p)
        second.createdAt = Date().addingTimeInterval(60)
        let m2 = HouseStore.addMachine(to: second, in: p)
        m2.name = "Sample machine"
        m2.purchasePriceCents = 30_000
        HouseStore.addBrewer(named: "Sample Person A", to: second, in: p).memberID = "sample-member"
        let bean = HouseStore.addBean(to: second, in: p)
        bean.name = "Sample Beans"
        HouseStore.save(p.context)

        let kept = HouseStore.mergeDuplicates(in: p)
        XCTAssertEqual(kept, first.uuid?.uuidString)
        XCTAssertEqual(HouseStore.households(p.context).count, 1)
        XCTAssertEqual(first.machines?.count, 1, "the twin machine from setup is folded in")
        XCTAssertEqual(first.comparisons?.count, 3, "default comparisons aren't doubled")
        XCTAssertEqual(first.brewers?.count, 1)
        XCTAssertEqual(first.beans?.count, 1)
        XCTAssertEqual(first.brews?.count, 1)
        XCTAssertNil(HouseStore.mergeDuplicates(in: p))
    }

    func testRejectsOtherFiles() {
        XCTAssertThrowsError(try BackupFile.decode(Data(#"{"format":"something-else"}"#.utf8)))
        XCTAssertFalse(WebImport.isWebExport(Data("{}".utf8)))
    }
}
