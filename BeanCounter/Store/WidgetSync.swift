import CoreData
import Foundation
import WidgetKit

enum WidgetSync {
    /// Recomputes the active household's numbers and reloads widgets only if they changed.
    static func update(_ household: Household) {
        let brews: [Brew] = HouseStore.fetch("Brew", NSPredicate(format: "household == %@", household), in: household.managedObjectContext ?? Persistence.shared.context)
        let stats = Stats.compute(
            brews: brews.map(\.fact),
            machines: household.sortedMachines.filter(\.isActive).compactMap { m in
                m.uuid.map { MachineFact(id: $0, name: m.displayName, costCents: m.totalCostCents) }
            },
            comparisons: [],
            brewers: [],
            baselineID: nil
        )
        let snap = WidgetSnapshot.make(from: stats, household: household.displayName, symbol: household.symbol,
                                       baselineLabel: household.baseline?.displayLabel ?? "buying out")
        guard WidgetSnapshot.store(snap) else { return }
        for kind in WidgetSnapshot.widgetKinds {
            WidgetCenter.shared.reloadTimelines(ofKind: kind)
        }
    }
}
