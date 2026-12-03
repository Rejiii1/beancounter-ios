import CoreData
import Foundation
import SwiftUI

/// Launch with `-demo` (and optionally `-tab log`, `-detailed`) to run on an
/// in-memory store filled with placeholder data. CI uses it for screenshots.
enum Demo {
    static var isOn: Bool { ProcessInfo.processInfo.arguments.contains("-demo") }
    /// App Store screenshots: friendlier placeholder names and a machine still paying off.
    static var isStore: Bool { ProcessInfo.processInfo.arguments.contains("-store") }

    /// `-appearance light|dark` forces a color scheme for screenshots.
    static var appearance: ColorScheme? {
        let args = ProcessInfo.processInfo.arguments
        guard isOn, let i = args.firstIndex(of: "-appearance"), i + 1 < args.count else { return nil }
        return args[i + 1] == "dark" ? .dark : .light
    }

    static var tab: AppTab? {
        let args = ProcessInfo.processInfo.arguments
        guard isOn, let i = args.firstIndex(of: "-tab"), i + 1 < args.count else { return nil }
        return AppTab(rawValue: args[i + 1])
    }

    /// `-demo -onboarding`: an empty in-memory app at first launch, for UI tests.
    static var isFirstRun: Bool { ProcessInfo.processInfo.arguments.contains("-onboarding") }

    static func seed(_ p: Persistence, identity: Identity) {
        let defaults = UserDefaults.standard
        if isFirstRun {
            defaults.set(false, forKey: OnboardingView.doneKey)
            identity.activeHouseholdID = ""
            return
        }
        defaults.set(true, forKey: OnboardingView.doneKey)
        defaults.set(ProcessInfo.processInfo.arguments.contains("-detailed"), forKey: "log.detailed")
        identity.displayName = isStore ? "Alex" : "Sample Person"
        let h = HouseStore.createHousehold(named: "Home", in: p)
        identity.activeHouseholdID = h.uuid?.uuidString ?? ""
        let me = HouseStore.ensureMe(in: h, memberID: identity.userID, name: isStore ? "Alex" : "Sample Person", persistence: p)
        let other = HouseStore.addBrewer(named: isStore ? "Sam" : "Sample Partner", to: h, in: p)
        let m = HouseStore.addMachine(to: h, in: p)
        m.name = isStore ? "Espresso machine" : "Sample Espresso Machine"
        m.purchasePriceCents = isStore ? 149_900 : 69_900
        m.accessoriesCents = isStore ? 25_000 : 15_000
        m.purchaseDate = Calendar.current.date(byAdding: .day, value: -180, to: Date())
        let bean = HouseStore.addBean(to: h, in: p)
        bean.roaster = isStore ? "Local Roastery" : "Sample Roaster"
        bean.name = isStore ? "Ethiopia Guji" : "Sample Ethiopia"
        bean.origin = "Ethiopia"
        bean.process = "Washed"
        bean.roastLevel = "Light"
        bean.roastDate = Calendar.current.date(byAdding: .day, value: -11, to: Date())
        bean.bagGrams = isStore ? 1_000 : 340
        bean.priceCents = 2_200
        bean.defaultDoseGrams = 18

        var rng = SeededRandom(seed: 7)
        let drinks = ["Latte", "Espresso", "Cappuccino"]
        for day in 0..<120 {
            let cups = [1, 1, 2, 2, 3][Int(rng.next() % 5)]
            for k in 0..<cups {
                var d = BrewDraft()
                d.machine = m
                d.brewer = rng.next() % 3 == 0 ? other : me
                d.drink = drinks[Int(rng.next() % 3)]
                // Morning and afternoon clock times, so screenshots never show 1 AM coffee.
                let cal = Calendar.current
                let dayStart = cal.date(byAdding: .day, value: -day, to: cal.startOfDay(for: Date())) ?? Date()
                let minute = [7 * 60 + 10, 8 * 60 + 5, 14 * 60 + 20][min(k, 2)] + Int(rng.next() % 25)
                d.date = cal.date(byAdding: .minute, value: minute, to: dayStart) ?? Date()
                if day < 8 { d.bean = bean }
                if day < 5 && k == 0 {
                    d.method = "Espresso"
                    d.dose = 18
                    d.yield = 38
                    d.seconds = 29
                    d.rating = 4
                    d.outcome = "keeper"
                    d.grind = "2.2"
                }
                HouseStore.log(d, in: h, by: identity.userID, persistence: p)
            }
        }
    }
}

/// Deterministic numbers so demo screenshots don't change between runs.
struct SeededRandom {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state >> 33
    }
}
