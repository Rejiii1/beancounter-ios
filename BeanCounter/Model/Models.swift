import CoreData
import Foundation

// Core Data + NSPersistentCloudKitContainer, so a household can be shared with
// CKShare. CloudKit rules: every attribute optional or defaulted, every
// relationship optional with an inverse, no unique constraints. Adding
// attributes/entities is fine later; renaming, removing or changing a type
// breaks sync (and schema/cloudkit.ckdb must match).

@objc(Household)
final class Household: NSManagedObject {
    @NSManaged var uuid: UUID?
    @NSManaged var name: String?
    @NSManaged var createdAt: Date?
    @NSManaged var currencySymbol: String?
    @NSManaged var defaultHomeCostCents: Int64
    @NSManaged var baselineComparisonID: String?
    @NSManaged var machines: Set<Machine>?
    @NSManaged var comparisons: Set<Comparison>?
    @NSManaged var beans: Set<Bean>?
    @NSManaged var brewers: Set<Brewer>?
    @NSManaged var brews: Set<Brew>?

    var displayName: String { (name ?? "").isEmpty ? "Home" : (name ?? "") }
    var symbol: String { (currencySymbol ?? "").isEmpty ? "$" : (currencySymbol ?? "$") }
    var created: Date { createdAt ?? .distantPast }

    var sortedMachines: [Machine] {
        (machines ?? []).sorted { ($0.sortOrder, $0.created) < ($1.sortOrder, $1.created) }
    }
    var activeMachines: [Machine] { sortedMachines.filter(\.isActive) }

    var sortedComparisons: [Comparison] {
        (comparisons ?? []).sorted { ($0.sortOrder, $0.created) < ($1.sortOrder, $1.created) }
    }

    var sortedBrewers: [Brewer] {
        (brewers ?? []).sorted { ($0.sortOrder, $0.created) < ($1.sortOrder, $1.created) }
    }
    var activeBrewers: [Brewer] { sortedBrewers.filter(\.isActive) }

    var sortedBeans: [Bean] {
        (beans ?? []).sorted { $0.created > $1.created }
    }

    /// The comparison savings are measured against: the chosen one, else the first.
    var baseline: Comparison? {
        let list = sortedComparisons
        if let id = baselineComparisonID, !id.isEmpty, let c = list.first(where: { $0.uuid?.uuidString == id }) { return c }
        return list.first
    }

    var hasData: Bool {
        !(brews ?? []).isEmpty || !(machines ?? []).isEmpty || !(beans ?? []).isEmpty
    }
}

@objc(Machine)
final class Machine: NSManagedObject {
    @NSManaged var uuid: UUID?
    @NSManaged var name: String?
    @NSManaged var kind: String?
    @NSManaged var purchasePriceCents: Int64
    @NSManaged var accessoriesCents: Int64
    @NSManaged var purchaseDate: Date?
    /// Per-cup home cost for this machine; nil means the household default.
    @NSManaged var homeCostCents: NSNumber?
    @NSManaged var notes: String?
    @NSManaged var isActive: Bool
    @NSManaged var sortOrder: Int64
    @NSManaged var createdAt: Date?
    @NSManaged var household: Household?
    @NSManaged var brews: Set<Brew>?

    var displayName: String { (name ?? "").isEmpty ? "Machine" : (name ?? "") }
    var created: Date { createdAt ?? .distantPast }
    var totalCostCents: Int { Int(purchasePriceCents + accessoriesCents) }
}

@objc(Comparison)
final class Comparison: NSManagedObject {
    @NSManaged var uuid: UUID?
    @NSManaged var label: String?
    @NSManaged var priceCents: Int64
    @NSManaged var sortOrder: Int64
    @NSManaged var createdAt: Date?
    @NSManaged var household: Household?

    var displayLabel: String { (label ?? "").isEmpty ? "Comparison" : (label ?? "") }
    var created: Date { createdAt ?? .distantPast }
}

@objc(Bean)
final class Bean: NSManagedObject {
    @NSManaged var uuid: UUID?
    @NSManaged var roaster: String?
    @NSManaged var name: String?
    @NSManaged var origin: String?
    @NSManaged var process: String?
    @NSManaged var roastLevel: String?
    @NSManaged var roastDate: Date?
    @NSManaged var decaf: Bool
    @NSManaged var bagGrams: Double
    @NSManaged var priceCents: NSNumber?
    @NSManaged var defaultDoseGrams: Double
    /// Manual correction to grams left. Grams left is otherwise derived from
    /// the brews that used this bag, so two people logging at once never conflict.
    @NSManaged var gramsAdjustment: Double
    @NSManaged var tastingNotes: String?
    @NSManaged var notes: String?
    @NSManaged var photo: Data?
    @NSManaged var thumbnail: Data?
    @NSManaged var archived: Bool
    @NSManaged var createdAt: Date?
    @NSManaged var household: Household?
    @NSManaged var brews: Set<Brew>?

    var displayName: String { (name ?? "").isEmpty ? "Beans" : (name ?? "") }
    var created: Date { createdAt ?? .distantPast }
    var price: Int? { priceCents?.intValue }
    var dose: Double? { defaultDoseGrams > 0 ? defaultDoseGrams : nil }

    var usedGrams: Double {
        (brews ?? []).reduce(0) { $0 + ($1.dose ?? 0) * Double(max(1, $1.count)) }
    }

    /// nil when the bag size isn't known.
    var remainingGrams: Double? {
        guard bagGrams > 0 else { return nil }
        return Inventory.remaining(bag: bagGrams, used: usedGrams, adjustment: gramsAdjustment)
    }

    var centsPerGram: Double? { Cost.centsPerGram(priceCents: price, bagGrams: bagGrams) }
}

@objc(Brewer)
final class Brewer: NSManagedObject {
    @NSManaged var uuid: UUID?
    @NSManaged var name: String?
    @NSManaged var colorHex: String?
    /// iCloud user record name of the person, when this brewer is someone's "me".
    @NSManaged var memberID: String?
    @NSManaged var isActive: Bool
    @NSManaged var sortOrder: Int64
    @NSManaged var createdAt: Date?
    @NSManaged var household: Household?
    @NSManaged var brews: Set<Brew>?

    var displayName: String { (name ?? "").isEmpty ? "Someone" : (name ?? "") }
    var created: Date { createdAt ?? .distantPast }
}

@objc(Brew)
final class Brew: NSManagedObject {
    @NSManaged var uuid: UUID?
    @NSManaged var brewedAt: Date?
    @NSManaged var createdAt: Date?
    @NSManaged var count: Int64
    @NSManaged var drink: String?
    @NSManaged var method: String?
    @NSManaged var note: String?
    @NSManaged var doseGrams: NSNumber?
    @NSManaged var yieldGrams: NSNumber?
    @NSManaged var seconds: NSNumber?
    @NSManaged var preinfusionSeconds: NSNumber?
    @NSManaged var tempC: NSNumber?
    @NSManaged var grind: String?
    @NSManaged var tdsPercent: NSNumber?
    @NSManaged var rating: Int64
    @NSManaged var flavors: String?
    @NSManaged var outcome: String?
    @NSManaged var milk: String?
    @NSManaged var milkMl: NSNumber?
    @NSManaged var pressureNote: String?
    /// Taste sliders (0–5) as JSON, e.g. {"acidity":3,"body":4}.
    @NSManaged var tasting: String?
    /// Per-cup home cost and baseline, frozen at log time so history never shifts.
    @NSManaged var costCents: Int64
    @NSManaged var baselineCents: Int64
    @NSManaged var loggedByID: String?
    @NSManaged var photo: Data?
    @NSManaged var thumbnail: Data?
    @NSManaged var household: Household?
    @NSManaged var machine: Machine?
    @NSManaged var bean: Bean?
    @NSManaged var brewer: Brewer?

    var date: Date { brewedAt ?? createdAt ?? .distantPast }
    var cups: Int { Int(max(1, count)) }
    var dose: Double? { doseGrams?.doubleValue }
    var yield: Double? { yieldGrams?.doubleValue }
    var time: Double? { seconds?.doubleValue }
    var isDumped: Bool { Shot.isDumped(outcome) }
    var flavorList: [String] { Shot.splitFlavors(flavors) }
    var tasteScores: [String: Int] { Shot.decodeTasting(tasting) }
    var isDetailed: Bool { dose != nil || yield != nil || time != nil || rating > 0 || !(outcome ?? "").isEmpty }
    var savingsCents: Int { isDumped ? 0 : cups * Int(baselineCents - costCents) }

    var fact: BrewFact {
        BrewFact(date: date, cups: cups, costCents: Int(costCents), baselineCents: Int(baselineCents),
                 machineID: machine?.uuid, brewerID: brewer?.uuid, dumped: isDumped)
    }
}

extension Brew: Identifiable {
    public var id: NSManagedObjectID { objectID }
}

enum CoreDataModel {
    /// Built in code (no .xcdatamodeld to keep in sync with XcodeGen). One shared
    /// instance, so every container in the process uses the same entities.
    static let model: NSManagedObjectModel = {
        func attr(_ name: String, _ type: NSAttributeType, default value: Any? = nil, external: Bool = false) -> NSAttributeDescription {
            let a = NSAttributeDescription()
            a.name = name
            a.attributeType = type
            a.isOptional = true
            a.defaultValue = value
            a.allowsExternalBinaryDataStorage = external
            return a
        }
        func entity(_ name: String, _ cls: AnyClass, _ attrs: [NSAttributeDescription]) -> NSEntityDescription {
            let e = NSEntityDescription()
            e.name = name
            e.managedObjectClassName = NSStringFromClass(cls)
            e.properties = attrs
            return e
        }
        func relate(_ a: NSEntityDescription, _ aName: String, toMany aMany: Bool, _ aRule: NSDeleteRule,
                    _ b: NSEntityDescription, _ bName: String, toMany bMany: Bool, _ bRule: NSDeleteRule) {
            let ra = NSRelationshipDescription()
            ra.name = aName
            ra.destinationEntity = b
            ra.minCount = 0
            ra.maxCount = aMany ? 0 : 1
            ra.isOptional = true
            ra.deleteRule = aRule
            let rb = NSRelationshipDescription()
            rb.name = bName
            rb.destinationEntity = a
            rb.minCount = 0
            rb.maxCount = bMany ? 0 : 1
            rb.isOptional = true
            rb.deleteRule = bRule
            ra.inverseRelationship = rb
            rb.inverseRelationship = ra
            a.properties.append(ra)
            b.properties.append(rb)
        }

        let household = entity("Household", Household.self, [
            attr("uuid", .UUIDAttributeType),
            attr("name", .stringAttributeType, default: ""),
            attr("createdAt", .dateAttributeType),
            attr("currencySymbol", .stringAttributeType, default: "$"),
            attr("defaultHomeCostCents", .integer64AttributeType, default: 45),
            attr("baselineComparisonID", .stringAttributeType, default: ""),
        ])
        let machine = entity("Machine", Machine.self, [
            attr("uuid", .UUIDAttributeType),
            attr("name", .stringAttributeType, default: ""),
            attr("kind", .stringAttributeType, default: ""),
            attr("purchasePriceCents", .integer64AttributeType, default: 0),
            attr("accessoriesCents", .integer64AttributeType, default: 0),
            attr("purchaseDate", .dateAttributeType),
            attr("homeCostCents", .integer64AttributeType),
            attr("notes", .stringAttributeType, default: ""),
            attr("isActive", .booleanAttributeType, default: true),
            attr("sortOrder", .integer64AttributeType, default: 0),
            attr("createdAt", .dateAttributeType),
        ])
        let comparison = entity("Comparison", Comparison.self, [
            attr("uuid", .UUIDAttributeType),
            attr("label", .stringAttributeType, default: ""),
            attr("priceCents", .integer64AttributeType, default: 0),
            attr("sortOrder", .integer64AttributeType, default: 0),
            attr("createdAt", .dateAttributeType),
        ])
        let bean = entity("Bean", Bean.self, [
            attr("uuid", .UUIDAttributeType),
            attr("roaster", .stringAttributeType, default: ""),
            attr("name", .stringAttributeType, default: ""),
            attr("origin", .stringAttributeType, default: ""),
            attr("process", .stringAttributeType, default: ""),
            attr("roastLevel", .stringAttributeType, default: ""),
            attr("roastDate", .dateAttributeType),
            attr("decaf", .booleanAttributeType, default: false),
            attr("bagGrams", .doubleAttributeType, default: 0.0),
            attr("priceCents", .integer64AttributeType),
            attr("defaultDoseGrams", .doubleAttributeType, default: 0.0),
            attr("gramsAdjustment", .doubleAttributeType, default: 0.0),
            attr("tastingNotes", .stringAttributeType, default: ""),
            attr("notes", .stringAttributeType, default: ""),
            attr("photo", .binaryDataAttributeType, external: true),
            attr("thumbnail", .binaryDataAttributeType, external: true),
            attr("archived", .booleanAttributeType, default: false),
            attr("createdAt", .dateAttributeType),
        ])
        let brewer = entity("Brewer", Brewer.self, [
            attr("uuid", .UUIDAttributeType),
            attr("name", .stringAttributeType, default: ""),
            attr("colorHex", .stringAttributeType, default: ""),
            attr("memberID", .stringAttributeType, default: ""),
            attr("isActive", .booleanAttributeType, default: true),
            attr("sortOrder", .integer64AttributeType, default: 0),
            attr("createdAt", .dateAttributeType),
        ])
        let brew = entity("Brew", Brew.self, [
            attr("uuid", .UUIDAttributeType),
            attr("brewedAt", .dateAttributeType),
            attr("createdAt", .dateAttributeType),
            attr("count", .integer64AttributeType, default: 1),
            attr("drink", .stringAttributeType, default: ""),
            attr("method", .stringAttributeType, default: ""),
            attr("note", .stringAttributeType, default: ""),
            attr("doseGrams", .doubleAttributeType),
            attr("yieldGrams", .doubleAttributeType),
            attr("seconds", .doubleAttributeType),
            attr("preinfusionSeconds", .doubleAttributeType),
            attr("tempC", .doubleAttributeType),
            attr("grind", .stringAttributeType, default: ""),
            attr("tdsPercent", .doubleAttributeType),
            attr("rating", .integer64AttributeType, default: 0),
            attr("flavors", .stringAttributeType, default: ""),
            attr("outcome", .stringAttributeType, default: ""),
            attr("milk", .stringAttributeType, default: ""),
            attr("milkMl", .doubleAttributeType),
            attr("pressureNote", .stringAttributeType, default: ""),
            attr("tasting", .stringAttributeType, default: ""),
            attr("costCents", .integer64AttributeType, default: 0),
            attr("baselineCents", .integer64AttributeType, default: 0),
            attr("loggedByID", .stringAttributeType, default: ""),
            attr("photo", .binaryDataAttributeType, external: true),
            attr("thumbnail", .binaryDataAttributeType, external: true),
        ])

        relate(household, "machines", toMany: true, .cascadeDeleteRule, machine, "household", toMany: false, .nullifyDeleteRule)
        relate(household, "comparisons", toMany: true, .cascadeDeleteRule, comparison, "household", toMany: false, .nullifyDeleteRule)
        relate(household, "beans", toMany: true, .cascadeDeleteRule, bean, "household", toMany: false, .nullifyDeleteRule)
        relate(household, "brewers", toMany: true, .cascadeDeleteRule, brewer, "household", toMany: false, .nullifyDeleteRule)
        relate(household, "brews", toMany: true, .cascadeDeleteRule, brew, "household", toMany: false, .nullifyDeleteRule)
        relate(machine, "brews", toMany: true, .nullifyDeleteRule, brew, "machine", toMany: false, .nullifyDeleteRule)
        relate(bean, "brews", toMany: true, .nullifyDeleteRule, brew, "bean", toMany: false, .nullifyDeleteRule)
        relate(brewer, "brews", toMany: true, .nullifyDeleteRule, brew, "brewer", toMany: false, .nullifyDeleteRule)

        let model = NSManagedObjectModel()
        model.entities = [household, machine, comparison, bean, brewer, brew]
        return model
    }()
}
