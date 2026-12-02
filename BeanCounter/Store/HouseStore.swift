import CoreData
import Foundation

/// What the log screen and the brew editor fill in before saving.
struct BrewDraft {
    var date = Date()
    var count = 1
    var drink = ""
    var method = ""
    var note = ""
    var dose: Double?
    var yield: Double?
    var seconds: Double?
    var preinfusion: Double?
    var tempC: Double?
    var grind = ""
    var tds: Double?
    var rating = 0
    var flavors: [String] = []
    var outcome = ""
    var milk = ""
    var milkMl: Double?
    var pressureNote = ""
    var tasting: [String: Int] = [:]
    var costOverride: Int?
    var machine: Machine?
    var bean: Bean?
    var brewer: Brewer?
    var photo: ImageTools.Encoded?
    var removePhoto = false

    init() {}

    init(_ b: Brew) {
        date = b.date
        count = b.cups
        drink = b.drink ?? ""
        method = b.method ?? ""
        note = b.note ?? ""
        dose = b.dose
        yield = b.yield
        seconds = b.time
        preinfusion = b.preinfusionSeconds?.doubleValue
        tempC = b.tempC?.doubleValue
        grind = b.grind ?? ""
        tds = b.tdsPercent?.doubleValue
        rating = Int(b.rating)
        flavors = b.flavorList
        outcome = b.outcome ?? ""
        milk = b.milk ?? ""
        milkMl = b.milkMl?.doubleValue
        pressureNote = b.pressureNote ?? ""
        tasting = b.tasteScores
        machine = b.machine
        bean = b.bean
        brewer = b.brewer
    }
}

/// All writes go through here. New objects are assigned to the same store as
/// their household: objects can't span the private and shared stores.
enum HouseStore {
    static let switchToSharedKey = "household.switchToSharedOnArrival"

    static func fetch<T: NSManagedObject>(_ entity: String, _ predicate: NSPredicate? = nil, in context: NSManagedObjectContext) -> [T] {
        let r = NSFetchRequest<T>(entityName: entity)
        r.predicate = predicate
        return (try? context.fetch(r)) ?? []
    }

    static var householdsRequest: NSFetchRequest<Household> {
        let r = NSFetchRequest<Household>(entityName: "Household")
        r.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: true)]
        return r
    }

    static func households(_ context: NSManagedObjectContext) -> [Household] {
        let list: [Household] = fetch("Household", in: context)
        return list.sorted { $0.created < $1.created }
    }

    /// The household the app shows: the chosen one, else my oldest private one, else any.
    static func active(_ id: String, in persistence: Persistence) -> Household? {
        let all = households(persistence.context)
        if let h = all.first(where: { $0.uuid?.uuidString == id }) { return h }
        return all.first { !persistence.isInSharedStore($0) } ?? all.first
    }

    private static func insert<T: NSManagedObject>(_ entity: String, near store: NSPersistentStore?, in context: NSManagedObjectContext) -> T {
        let obj = NSEntityDescription.insertNewObject(forEntityName: entity, into: context) as! T
        if let store { context.assign(obj, to: store) }
        return obj
    }

    private static func insert<T: NSManagedObject>(_ entity: String, in household: Household, _ persistence: Persistence) -> T {
        insert(entity, near: persistence.store(of: household), in: persistence.context)
    }

    @discardableResult
    static func createHousehold(named name: String = "Home", in persistence: Persistence) -> Household {
        let ctx = persistence.context
        let h: Household = insert("Household", near: persistence.privateStore, in: ctx)
        h.uuid = UUID()
        h.name = Clean.text(name, max: Limits.nameChars)
        h.createdAt = Date()
        h.currencySymbol = Locale.current.currencySymbol ?? "$"
        h.defaultHomeCostCents = 45
        let defaults: [(String, Int64)] = [("Coffee shop latte", 550), ("Drip coffee out", 300), ("Gas station cup", 225)]
        for (i, d) in defaults.enumerated() {
            let c: Comparison = insert("Comparison", in: h, persistence)
            c.uuid = UUID()
            c.label = d.0
            c.priceCents = d.1
            c.sortOrder = Int64(i)
            c.createdAt = Date()
            c.household = h
            if i == 0 { h.baselineComparisonID = c.uuid?.uuidString }
        }
        save(ctx)
        return h
    }

    /// Two devices signing in for the first time can each make a household
    /// (and add a machine during setup) before sync catches up. Folds my newer
    /// private households into the oldest one, so nothing is lost or doubled.
    /// Returns the id of the household that was kept, if any merge happened.
    @discardableResult
    static func mergeDuplicates(in persistence: Persistence) -> String? {
        let mine = households(persistence.context).filter { !persistence.isInSharedStore($0) }
        guard mine.count > 1, let keep = mine.first else { return nil }
        for extra in mine.dropFirst() { merge(extra, into: keep, in: persistence.context) }
        save(persistence.context)
        return keep.uuid?.uuidString
    }

    static func merge(_ extra: Household, into keep: Household, in context: NSManagedObjectContext) {
        for m in extra.machines ?? [] {
            let twin = keep.sortedMachines.first {
                $0.displayName == m.displayName && $0.purchasePriceCents == m.purchasePriceCents && (m.brews ?? []).isEmpty
            }
            if let twin {
                for b in m.brews ?? [] { b.machine = twin }
                context.delete(m)
            } else {
                m.household = keep
            }
        }
        for c in extra.comparisons ?? [] {
            if keep.sortedComparisons.contains(where: { $0.displayLabel == c.displayLabel && $0.priceCents == c.priceCents }) {
                context.delete(c)
            } else {
                c.household = keep
            }
        }
        for u in extra.brewers ?? [] {
            let twin = keep.sortedBrewers.first {
                (!($0.memberID ?? "").isEmpty && $0.memberID == u.memberID) || $0.displayName == u.displayName
            }
            if let twin {
                for b in u.brews ?? [] { b.brewer = twin }
                context.delete(u)
            } else {
                u.household = keep
            }
        }
        for b in extra.beans ?? [] { b.household = keep }
        for b in extra.brews ?? [] { b.household = keep }
        context.delete(extra)
    }

    /// Deletes every household in my private store (and so from my iCloud).
    /// Households others shared with me are left alone.
    static func eraseMyData(in persistence: Persistence) {
        for h in households(persistence.context) where !persistence.isInSharedStore(h) {
            persistence.context.delete(h)
        }
        save(persistence.context)
    }

    // MARK: Brewers

    static func me(in household: Household, memberID: String) -> Brewer? {
        household.sortedBrewers.first { $0.memberID == memberID }
    }

    /// Makes sure the household has a brewer for me, so cups default to "me".
    @discardableResult
    static func ensureMe(in household: Household, memberID: String, name: String, persistence: Persistence) -> Brewer? {
        if let b = me(in: household, memberID: memberID) { return b }
        guard persistence.canEdit(household) else { return nil }
        let b = addBrewer(named: name, to: household, in: persistence)
        b.memberID = memberID
        save(persistence.context)
        return b
    }

    @discardableResult
    static func addBrewer(named name: String, to household: Household, in persistence: Persistence) -> Brewer {
        let b: Brewer = insert("Brewer", in: household, persistence)
        b.uuid = UUID()
        b.name = Clean.text(name, max: Limits.nameChars)
        b.colorHex = Theme.brewerColors[(household.brewers?.count ?? 0) % Theme.brewerColors.count]
        b.isActive = true
        b.sortOrder = Int64(household.brewers?.count ?? 0)
        b.createdAt = Date()
        b.household = household
        save(persistence.context)
        return b
    }

    static func reassignMember(from old: String, to new: String, in context: NSManagedObjectContext) {
        let list: [Brewer] = fetch("Brewer", NSPredicate(format: "memberID == %@", old), in: context)
        let brews: [Brew] = fetch("Brew", NSPredicate(format: "loggedByID == %@", old), in: context)
        guard !list.isEmpty || !brews.isEmpty else { return }
        for b in list { b.memberID = new }
        for b in brews { b.loggedByID = new }
        save(context)
    }

    static func rename(_ brewer: Brewer, to name: String, in context: NSManagedObjectContext) {
        brewer.name = Clean.text(name, max: Limits.nameChars)
        save(context)
    }

    // MARK: Brews

    /// Cost and baseline are frozen on the brew now, so later price changes
    /// never rewrite history.
    @discardableResult
    static func log(_ d: BrewDraft, in household: Household, by memberID: String, persistence: Persistence) -> Brew {
        let b: Brew = insert("Brew", in: household, persistence)
        b.uuid = UUID()
        b.createdAt = Date()
        b.loggedByID = memberID
        b.household = household
        let dose = d.dose ?? d.bean?.dose
        b.costCents = Int64(Cost.perCup(override: d.costOverride, beanPriceCents: d.bean?.price,
                                         beanBagGrams: d.bean?.bagGrams, dose: dose,
                                         machineCents: d.machine?.homeCostCents?.intValue,
                                         householdDefault: Int(household.defaultHomeCostCents)))
        b.baselineCents = household.baseline?.priceCents ?? 0
        apply(d, to: b, dose: dose)
        save(persistence.context)
        return b
    }

    /// Edits keep the frozen per-cup cost and baseline.
    static func update(_ b: Brew, with d: BrewDraft, in context: NSManagedObjectContext) {
        apply(d, to: b, dose: d.dose)
        save(context)
    }

    private static func apply(_ d: BrewDraft, to b: Brew, dose: Double?) {
        b.brewedAt = d.date
        b.count = Int64(min(Limits.maxCups, max(1, d.count)))
        b.drink = Clean.text(d.drink, max: Limits.nameChars)
        b.method = Clean.text(d.method, max: Limits.nameChars)
        b.note = Clean.text(d.note, max: Limits.noteChars, multiline: true)
        b.doseGrams = Clean.grams(dose).map { NSNumber(value: $0) }
        b.yieldGrams = Clean.grams(d.yield).map { NSNumber(value: $0) }
        b.seconds = Clean.grams(d.seconds).map { NSNumber(value: $0) }
        b.preinfusionSeconds = Clean.grams(d.preinfusion).map { NSNumber(value: $0) }
        b.tempC = Clean.grams(d.tempC).map { NSNumber(value: $0) }
        b.tdsPercent = Clean.grams(d.tds).map { NSNumber(value: $0) }
        b.grind = Clean.text(d.grind, max: Limits.nameChars)
        b.rating = Int64(min(5, max(0, d.rating)))
        b.flavors = Shot.joinFlavors(d.flavors)
        b.outcome = d.outcome
        b.milk = d.milk == "None" ? "" : Clean.text(d.milk, max: 30)
        b.milkMl = (b.milk ?? "").isEmpty ? nil : Clean.grams(d.milkMl).map { NSNumber(value: $0) }
        b.pressureNote = Clean.text(d.pressureNote, max: Limits.nameChars)
        b.tasting = Shot.encodeTasting(d.tasting)
        b.machine = d.machine
        b.bean = d.bean
        b.brewer = d.brewer
        if let p = d.photo {
            b.photo = p.photo
            b.thumbnail = p.thumbnail
        } else if d.removePhoto {
            b.photo = nil
            b.thumbnail = nil
        }
    }

    // MARK: Machines, comparisons, settings

    @discardableResult
    static func addMachine(to household: Household, in persistence: Persistence) -> Machine {
        let m: Machine = insert("Machine", in: household, persistence)
        m.uuid = UUID()
        m.isActive = true
        m.sortOrder = Int64(household.machines?.count ?? 0)
        m.createdAt = Date()
        m.household = household
        return m
    }

    @discardableResult
    static func addComparison(to household: Household, in persistence: Persistence) -> Comparison {
        let c: Comparison = insert("Comparison", in: household, persistence)
        c.uuid = UUID()
        c.sortOrder = Int64(household.comparisons?.count ?? 0)
        c.createdAt = Date()
        c.household = household
        return c
    }

    @discardableResult
    static func addBean(to household: Household, in persistence: Persistence) -> Bean {
        let b: Bean = insert("Bean", in: household, persistence)
        b.uuid = UUID()
        b.createdAt = Date()
        b.household = household
        return b
    }

    /// A fresh bag of the same beans. The old bag stays for history.
    @discardableResult
    static func restock(_ old: Bean, in persistence: Persistence) -> Bean? {
        guard let h = old.household else { return nil }
        let b = addBean(to: h, in: persistence)
        b.roaster = old.roaster
        b.name = old.name
        b.origin = old.origin
        b.process = old.process
        b.roastLevel = old.roastLevel
        b.decaf = old.decaf
        b.bagGrams = old.bagGrams
        b.priceCents = old.priceCents
        b.defaultDoseGrams = old.defaultDoseGrams
        b.tastingNotes = old.tastingNotes
        b.notes = old.notes
        b.photo = old.photo
        b.thumbnail = old.thumbnail
        old.archived = true
        save(persistence.context)
        return b
    }

    static func setRemaining(_ grams: Double, for bean: Bean, in context: NSManagedObjectContext) {
        bean.gramsAdjustment = Inventory.adjustment(toReach: max(0, grams), bag: bean.bagGrams, used: bean.usedGrams)
        save(context)
    }

    static func delete(_ object: NSManagedObject, in context: NSManagedObjectContext) {
        context.delete(object)
        save(context)
    }

    static func save(_ context: NSManagedObjectContext) {
        guard context.hasChanges else { return }
        do { try context.save() } catch {
            SyncLog.shared.add("Save", ok: false, error: error)
            context.rollback()
        }
    }

    // MARK: Export / import

    static func exportFile(_ h: Household) throws -> Data {
        var dto = BackupFile.HouseholdDTO(
            id: h.uuid ?? UUID(), name: h.name ?? "", currencySymbol: h.symbol,
            defaultHomeCostCents: Int(h.defaultHomeCostCents),
            baselineComparisonID: h.baselineComparisonID.flatMap(UUID.init(uuidString:))
        )
        dto.machines = h.sortedMachines.map {
            BackupFile.MachineDTO(id: $0.uuid ?? UUID(), name: $0.name ?? "", kind: $0.kind ?? "",
                                  purchasePriceCents: Int($0.purchasePriceCents), accessoriesCents: Int($0.accessoriesCents),
                                  purchaseDate: $0.purchaseDate, homeCostCents: $0.homeCostCents?.intValue,
                                  notes: $0.notes ?? "", isActive: $0.isActive, sortOrder: Int($0.sortOrder), createdAt: $0.created)
        }
        dto.comparisons = h.sortedComparisons.map {
            BackupFile.ComparisonDTO(id: $0.uuid ?? UUID(), label: $0.label ?? "", priceCents: Int($0.priceCents), sortOrder: Int($0.sortOrder))
        }
        dto.beans = h.sortedBeans.map {
            BackupFile.BeanDTO(id: $0.uuid ?? UUID(), roaster: $0.roaster ?? "", name: $0.name ?? "", origin: $0.origin ?? "",
                               process: $0.process ?? "", roastLevel: $0.roastLevel ?? "", roastDate: $0.roastDate,
                               decaf: $0.decaf, bagGrams: $0.bagGrams, priceCents: $0.price,
                               defaultDoseGrams: $0.defaultDoseGrams, gramsAdjustment: $0.gramsAdjustment,
                               tastingNotes: $0.tastingNotes ?? "", notes: $0.notes ?? "", photo: $0.photo,
                               archived: $0.archived, createdAt: $0.created)
        }
        dto.brewers = h.sortedBrewers.map {
            BackupFile.BrewerDTO(id: $0.uuid ?? UUID(), name: $0.name ?? "", colorHex: $0.colorHex ?? "",
                                 isActive: $0.isActive, sortOrder: Int($0.sortOrder))
        }
        dto.brews = (h.brews ?? []).sorted { $0.date < $1.date }.map {
            BackupFile.BrewDTO(id: $0.uuid ?? UUID(), brewedAt: $0.date, count: $0.cups, drink: $0.drink ?? "",
                               method: $0.method ?? "", note: $0.note ?? "", doseGrams: $0.dose, yieldGrams: $0.yield,
                               seconds: $0.time, preinfusionSeconds: $0.preinfusionSeconds?.doubleValue,
                               tempC: $0.tempC?.doubleValue, grind: $0.grind ?? "", tdsPercent: $0.tdsPercent?.doubleValue,
                               rating: Int($0.rating), flavors: $0.flavorList, outcome: $0.outcome ?? "",
                               costCents: Int($0.costCents), baselineCents: Int($0.baselineCents), photo: $0.photo,
                               machineID: $0.machine?.uuid, beanID: $0.bean?.uuid, brewerID: $0.brewer?.uuid,
                               milk: $0.milk, milkMl: $0.milkMl?.doubleValue, pressureNote: $0.pressureNote,
                               tasting: $0.tasteScores.isEmpty ? nil : $0.tasteScores)
        }
        return try BackupFile(household: dto).encoded()
    }

    struct ImportResult: Equatable {
        var brews = 0
        var beans = 0
        var machines = 0
        var skipped = 0
    }

    /// Merges a backup (or a converted web export) into a household. Anything
    /// whose id already exists is left alone, so importing twice is harmless.
    @discardableResult
    static func importFile(_ file: BackupFile, into h: Household, applySettings: Bool, in persistence: Persistence) -> ImportResult {
        let ctx = persistence.context
        var result = ImportResult()
        let src = file.household

        func existing<T: NSManagedObject>(_ entity: String) -> [UUID: T] {
            let list: [T] = fetch(entity, NSPredicate(format: "household == %@", h), in: ctx)
            var out: [UUID: T] = [:]
            for o in list { if let id = o.value(forKey: "uuid") as? UUID { out[id] = o } }
            return out
        }

        var comparisons: [UUID: Comparison] = existing("Comparison")
        for c in src.comparisons where comparisons[c.id] == nil {
            let o = addComparison(to: h, in: persistence)
            o.uuid = c.id
            o.label = c.label
            o.priceCents = Int64(c.priceCents)
            o.sortOrder = Int64(c.sortOrder)
            comparisons[c.id] = o
        }
        if applySettings {
            h.currencySymbol = src.currencySymbol
            h.defaultHomeCostCents = Int64(src.defaultHomeCostCents)
            if let b = src.baselineComparisonID, comparisons[b] != nil { h.baselineComparisonID = b.uuidString }
        }

        var machines: [UUID: Machine] = existing("Machine")
        for m in src.machines where machines[m.id] == nil {
            let o = addMachine(to: h, in: persistence)
            o.uuid = m.id
            o.name = m.name
            o.kind = m.kind
            o.purchasePriceCents = Int64(m.purchasePriceCents)
            o.accessoriesCents = Int64(m.accessoriesCents)
            o.purchaseDate = m.purchaseDate
            o.homeCostCents = m.homeCostCents.map { NSNumber(value: $0) }
            o.notes = m.notes
            o.isActive = m.isActive
            o.sortOrder = Int64(m.sortOrder)
            o.createdAt = m.createdAt
            machines[m.id] = o
            result.machines += 1
        }

        var brewers: [UUID: Brewer] = existing("Brewer")
        for u in src.brewers where brewers[u.id] == nil {
            let o = addBrewer(named: u.name, to: h, in: persistence)
            o.uuid = u.id
            if !u.colorHex.isEmpty { o.colorHex = u.colorHex }
            o.isActive = u.isActive
            o.sortOrder = Int64(u.sortOrder)
            brewers[u.id] = o
        }

        var beans: [UUID: Bean] = existing("Bean")
        for b in src.beans where beans[b.id] == nil {
            let o = addBean(to: h, in: persistence)
            o.uuid = b.id
            o.roaster = b.roaster
            o.name = b.name
            o.origin = b.origin
            o.process = b.process
            o.roastLevel = b.roastLevel
            o.roastDate = b.roastDate
            o.decaf = b.decaf
            o.bagGrams = b.bagGrams
            o.priceCents = b.priceCents.map { NSNumber(value: $0) }
            o.defaultDoseGrams = b.defaultDoseGrams
            o.gramsAdjustment = b.gramsAdjustment
            o.tastingNotes = b.tastingNotes
            o.notes = b.notes
            if let p = b.photo, let e = ImageTools.encode(p) {
                o.photo = e.photo
                o.thumbnail = e.thumbnail
            }
            o.archived = b.archived
            o.createdAt = b.createdAt
            beans[b.id] = o
            result.beans += 1
        }

        let brews: [UUID: Brew] = existing("Brew")
        for b in src.brews {
            if brews[b.id] != nil { result.skipped += 1; continue }
            let o: Brew = insert("Brew", in: h, persistence)
            o.uuid = b.id
            o.household = h
            o.createdAt = Date()
            o.brewedAt = b.brewedAt
            o.count = Int64(b.count)
            o.drink = b.drink
            o.method = b.method
            o.note = b.note
            o.doseGrams = b.doseGrams.map { NSNumber(value: $0) }
            o.yieldGrams = b.yieldGrams.map { NSNumber(value: $0) }
            o.seconds = b.seconds.map { NSNumber(value: $0) }
            o.preinfusionSeconds = b.preinfusionSeconds.map { NSNumber(value: $0) }
            o.tempC = b.tempC.map { NSNumber(value: $0) }
            o.grind = b.grind
            o.tdsPercent = b.tdsPercent.map { NSNumber(value: $0) }
            o.rating = Int64(b.rating)
            o.flavors = Shot.joinFlavors(b.flavors)
            o.outcome = b.outcome
            o.milk = b.milk ?? ""
            o.milkMl = b.milkMl.map { NSNumber(value: $0) }
            o.pressureNote = b.pressureNote ?? ""
            o.tasting = Shot.encodeTasting(b.tasting ?? [:])
            o.costCents = Int64(b.costCents)
            o.baselineCents = Int64(b.baselineCents)
            if let p = b.photo, let e = ImageTools.encode(p) {
                o.photo = e.photo
                o.thumbnail = e.thumbnail
            }
            o.machine = b.machineID.flatMap { machines[$0] }
            o.bean = b.beanID.flatMap { beans[$0] }
            o.brewer = b.brewerID.flatMap { brewers[$0] }
            result.brews += 1
        }
        save(ctx)
        return result
    }
}
