import CryptoKit
import Foundation

/// One-time import of the self-hosted web app's `/api/export` JSON (version 2),
/// so a household keeps its history when moving to the app. Ids are derived
/// from the export, so importing the same file twice doesn't duplicate anything.
enum WebImport {
    struct Export: Decodable {
        var version: Int?
        var household: HouseholdRow?
        var users: [UserRow]?
        var settings: SettingsRow?
        var machines: [MachineRow]?
        var beans: [BeanRow]?
        var comparisons: [ComparisonRow]?
        var brews: [BrewRow]?
    }

    struct HouseholdRow: Decodable { var id: Int?; var name: Flex?; var created_at: Flex? }
    struct UserRow: Decodable { var id: Int; var name: Flex?; var color: Flex? }
    struct SettingsRow: Decodable {
        var currency_symbol: Flex?
        var default_home_cost_cents: Double?
        var baseline_comparison_id: Int?
    }
    struct MachineRow: Decodable {
        var id: Int
        var name: Flex?
        var type: Flex?
        var purchase_price_cents: Double?
        var accessories_cents: Double?
        var purchase_date: Flex?
        var home_cost_per_cup_cents: Double?
        var notes: Flex?
        var is_active: Double?
        var sort_order: Double?
        var created_at: Flex?
    }
    struct BeanRow: Decodable {
        var id: Int
        var roaster: Flex?
        var name: Flex?
        var origin: Flex?
        var process: Flex?
        var roast_level: Flex?
        var roast_date: Flex?
        var decaf: Double?
        var bag_g: Double?
        var price_cents: Double?
        var remaining_g: Double?
        var default_dose_g: Double?
        var tasting_notes: Flex?
        var notes: Flex?
        var archived: Double?
        var created_at: Flex?
    }
    struct ComparisonRow: Decodable { var id: Int; var label: Flex?; var price_cents: Double?; var sort_order: Double? }
    struct BrewRow: Decodable {
        var id: Int
        var user_id: Int?
        var machine_id: Int?
        var bean_id: Int?
        var count: Double?
        var drink_type: Flex?
        var method: Flex?
        var dose_g: Double?
        var yield_g: Double?
        var time_s: Double?
        var preinfusion_s: Double?
        var temp_c: Double?
        var grind_setting: Flex?
        var tds_pct: Double?
        var milk_type: Flex?
        var milk_ml: Double?
        var pressure_note: Flex?
        var tasting: Flex?
        var rating: Double?
        var flavor_tags: Flex?
        var outcome: Flex?
        var note: Flex?
        var cost_cents: Double?
        var baseline_price_cents: Double?
        var brewed_at: Flex?
        var created_at: Flex?
    }

    /// A JSON value that should be text but might arrive as a number.
    struct Flex: Decodable, Equatable {
        var value: String
        init(_ v: String) { value = v }
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let s = try? c.decode(String.self) { value = s }
            else if let i = try? c.decode(Int.self) { value = String(i) }
            else if let d = try? c.decode(Double.self) { value = String(d) }
            else { value = "" }
        }
    }

    static func isWebExport(_ data: Data) -> Bool {
        struct Probe: Decodable { var version: Int?; var household: HouseholdRow?; var brews: [BrewRow]? }
        guard let p = try? JSONDecoder().decode(Probe.self, from: data) else { return false }
        return p.household != nil && p.brews != nil
    }

    static func convert(_ data: Data) throws -> BackupFile {
        guard data.count <= Limits.fileBytes else { throw BackupFile.ImportError.tooLarge }
        guard let e = try? JSONDecoder().decode(Export.self, from: data), e.household != nil else {
            throw BackupFile.ImportError.unreadable
        }
        guard (e.version ?? 2) <= 2 else { throw BackupFile.ImportError.newerVersion }

        let seed = "web:\(e.household?.id ?? 0):\(e.household?.created_at?.value ?? "")"
        func id(_ table: String, _ n: Int) -> UUID { stableUUID("\(seed):\(table):\(n)") }
        let s = e.settings
        let now = Date()

        var h = BackupFile.HouseholdDTO(
            id: id("household", e.household?.id ?? 0),
            name: e.household?.name?.value ?? "Home",
            currencySymbol: s?.currency_symbol?.value ?? "$",
            defaultHomeCostCents: int(s?.default_home_cost_cents) ?? 45,
            baselineComparisonID: s?.baseline_comparison_id.map { id("comparison", $0) }
        )
        h.comparisons = (e.comparisons ?? []).map {
            BackupFile.ComparisonDTO(id: id("comparison", $0.id), label: $0.label?.value ?? "", priceCents: int($0.price_cents) ?? 0,
                  sortOrder: int($0.sort_order) ?? 0)
        }
        h.machines = (e.machines ?? []).map {
            BackupFile.MachineDTO(id: id("machine", $0.id), name: $0.name?.value ?? "", kind: $0.type?.value ?? "",
                  purchasePriceCents: int($0.purchase_price_cents) ?? 0, accessoriesCents: int($0.accessories_cents) ?? 0,
                  purchaseDate: date($0.purchase_date?.value), homeCostCents: int($0.home_cost_per_cup_cents),
                  notes: $0.notes?.value ?? "", isActive: ($0.is_active ?? 1) != 0, sortOrder: int($0.sort_order) ?? 0,
                  createdAt: date($0.created_at?.value) ?? now)
        }
        h.brewers = (e.users ?? []).enumerated().map { i, u in
            BackupFile.BrewerDTO(id: id("user", u.id), name: u.name?.value ?? "", colorHex: u.color?.value ?? "", isActive: true, sortOrder: i)
        }
        h.brews = (e.brews ?? []).compactMap { b -> BackupFile.BrewDTO? in
            guard let when = date(b.brewed_at?.value) ?? date(b.created_at?.value) else { return nil }
            return BackupFile.BrewDTO(
                id: id("brew", b.id), brewedAt: when, count: int(b.count) ?? 1,
                drink: b.drink_type?.value ?? "", method: b.method?.value ?? "", note: b.note?.value ?? "",
                doseGrams: b.dose_g, yieldGrams: b.yield_g, seconds: b.time_s, preinfusionSeconds: b.preinfusion_s,
                tempC: b.temp_c, grind: b.grind_setting?.value ?? "", tdsPercent: b.tds_pct, rating: int(b.rating) ?? 0,
                flavors: flavors(b.flavor_tags?.value), outcome: b.outcome?.value ?? "",
                costCents: int(b.cost_cents) ?? 0, baselineCents: int(b.baseline_price_cents) ?? 0, photo: nil,
                machineID: b.machine_id.map { id("machine", $0) }, beanID: b.bean_id.map { id("bean", $0) },
                brewerID: b.user_id.map { id("user", $0) },
                milk: b.milk_type?.value, milkMl: b.milk_ml, pressureNote: b.pressure_note?.value,
                tasting: b.tasting.map { Shot.decodeTasting($0.value) }
            )
        }
        h.beans = (e.beans ?? []).map { b -> BackupFile.BeanDTO in
            let bag = b.bag_g ?? 0
            let used = (e.brews ?? []).filter { $0.bean_id == b.id }
                .reduce(0.0) { $0 + ($1.dose_g ?? 0) * Double(max(1, int($1.count) ?? 1)) }
            let adjustment = (bag > 0 && b.remaining_g != nil)
                ? Inventory.adjustment(toReach: b.remaining_g ?? 0, bag: bag, used: used) : 0
            return BackupFile.BeanDTO(
                id: id("bean", b.id), roaster: b.roaster?.value ?? "", name: b.name?.value ?? "",
                origin: b.origin?.value ?? "", process: b.process?.value ?? "", roastLevel: b.roast_level?.value ?? "",
                roastDate: date(b.roast_date?.value), decaf: (b.decaf ?? 0) != 0, bagGrams: bag,
                priceCents: int(b.price_cents), defaultDoseGrams: b.default_dose_g ?? 0, gramsAdjustment: adjustment,
                tastingNotes: b.tasting_notes?.value ?? "", notes: b.notes?.value ?? "", photo: nil,
                archived: (b.archived ?? 0) != 0, createdAt: date(b.created_at?.value) ?? now
            )
        }
        return BackupFile(household: h).sanitized()
    }

    static func int(_ d: Double?) -> Int? {
        guard let d, d.isFinite else { return nil }
        return Int(d.rounded())
    }

    /// "2025-06-23T12:34:56.789Z", "2025-06-23T12:34:56Z", "2025-06-23 12:34:56" (UTC) or "2025-06-23" (local day).
    static func date(_ s: String?) -> Date? {
        guard let s = s?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: s) { return d }
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: s) { return d }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        if let d = f.date(from: s) { return d }
        f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        f.timeZone = .current
        if let d = f.date(from: s) { return d }
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: String(s.prefix(10)))
    }

    /// Flavor tags were stored as a JSON array string.
    static func flavors(_ s: String?) -> [String] {
        guard let s, !s.isEmpty else { return [] }
        if let data = s.data(using: .utf8), let list = try? JSONDecoder().decode([String].self, from: data) { return list }
        return Shot.splitFlavors(s)
    }

    static func stableUUID(_ s: String) -> UUID {
        var bytes = Array(SHA256.hash(data: Data(s.utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}
