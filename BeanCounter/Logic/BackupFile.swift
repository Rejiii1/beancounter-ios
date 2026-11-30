import Foundation

/// The app's own export format: one household as JSON, photos inside as base64.
/// Saved through the share sheet; importing it on any device merges by id.
struct BackupFile: Codable, Equatable {
    static let currentVersion = 1
    static let formatName = "beancounter-backup"

    var format: String = BackupFile.formatName
    var version: Int = BackupFile.currentVersion
    var exportedAt: Date = Date()
    var household: HouseholdDTO

    struct HouseholdDTO: Codable, Equatable {
        var id: UUID
        var name: String
        var currencySymbol: String
        var defaultHomeCostCents: Int
        var baselineComparisonID: UUID?
        var machines: [MachineDTO] = []
        var comparisons: [ComparisonDTO] = []
        var beans: [BeanDTO] = []
        var brewers: [BrewerDTO] = []
        var brews: [BrewDTO] = []
    }

    struct MachineDTO: Codable, Equatable {
        var id: UUID
        var name: String
        var kind: String = ""
        var purchasePriceCents: Int
        var accessoriesCents: Int
        var purchaseDate: Date?
        var homeCostCents: Int?
        var notes: String = ""
        var isActive: Bool = true
        var sortOrder: Int = 0
        var createdAt: Date
    }

    struct ComparisonDTO: Codable, Equatable {
        var id: UUID
        var label: String
        var priceCents: Int
        var sortOrder: Int = 0
    }

    struct BeanDTO: Codable, Equatable {
        var id: UUID
        var roaster: String = ""
        var name: String
        var origin: String = ""
        var process: String = ""
        var roastLevel: String = ""
        var roastDate: Date?
        var decaf: Bool = false
        var bagGrams: Double = 0
        var priceCents: Int?
        var defaultDoseGrams: Double = 0
        var gramsAdjustment: Double = 0
        var tastingNotes: String = ""
        var notes: String = ""
        var photo: Data?
        var archived: Bool = false
        var createdAt: Date
    }

    struct BrewerDTO: Codable, Equatable {
        var id: UUID
        var name: String
        var colorHex: String = ""
        var isActive: Bool = true
        var sortOrder: Int = 0
    }

    struct BrewDTO: Codable, Equatable {
        var id: UUID
        var brewedAt: Date
        var count: Int = 1
        var drink: String = ""
        var method: String = ""
        var note: String = ""
        var doseGrams: Double?
        var yieldGrams: Double?
        var seconds: Double?
        var preinfusionSeconds: Double?
        var tempC: Double?
        var grind: String = ""
        var tdsPercent: Double?
        var rating: Int = 0
        var flavors: [String] = []
        var outcome: String = ""
        var costCents: Int
        var baselineCents: Int
        var photo: Data?
        var machineID: UUID?
        var beanID: UUID?
        var brewerID: UUID?
        var milk: String? = nil
        var milkMl: Double? = nil
        var pressureNote: String? = nil
        var tasting: [String: Int]? = nil
    }

    enum ImportError: LocalizedError, Equatable {
        case tooLarge, unreadable, newerVersion

        var errorDescription: String? {
            switch self {
            case .tooLarge: "That file is too large to import."
            case .unreadable: "That file isn't a BeanCounter backup or a BeanCounter web export."
            case .newerVersion: "This backup was made by a newer version of the app. Update the app and try again."
            }
        }
    }

    static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }

    static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    func encoded() throws -> Data { try BackupFile.encoder().encode(self) }

    /// Decodes and cleans a file from outside the app. Photos are still raw here;
    /// the store re-encodes them through ImageTools before saving.
    static func decode(_ data: Data) throws -> BackupFile {
        guard data.count <= Limits.fileBytes else { throw ImportError.tooLarge }
        struct Header: Decodable { var format: String?; var version: Int? }
        guard let header = try? JSONDecoder().decode(Header.self, from: data), header.format == formatName else {
            throw ImportError.unreadable
        }
        guard (header.version ?? 0) <= currentVersion else { throw ImportError.newerVersion }
        guard let file = try? decoder().decode(BackupFile.self, from: data) else { throw ImportError.unreadable }
        return file.sanitized()
    }

    func sanitized() -> BackupFile {
        var f = self
        var h = f.household
        h.name = Clean.text(h.name, max: Limits.nameChars)
        h.currencySymbol = Clean.text(h.currencySymbol, max: Limits.symbolChars)
        h.defaultHomeCostCents = Clean.cents(h.defaultHomeCostCents) ?? 0
        h.machines = h.machines.map { m in
            var m = m
            m.name = Clean.text(m.name, max: Limits.nameChars)
            m.kind = Clean.text(m.kind, max: Limits.nameChars)
            m.notes = Clean.text(m.notes, max: Limits.noteChars, multiline: true)
            m.purchasePriceCents = Clean.cents(m.purchasePriceCents) ?? 0
            m.accessoriesCents = Clean.cents(m.accessoriesCents) ?? 0
            m.homeCostCents = Clean.cents(m.homeCostCents)
            return m
        }
        h.comparisons = h.comparisons.map { c in
            var c = c
            c.label = Clean.text(c.label, max: Limits.nameChars)
            c.priceCents = Clean.cents(c.priceCents) ?? 0
            return c
        }
        h.beans = h.beans.map { b in
            var b = b
            b.roaster = Clean.text(b.roaster, max: Limits.nameChars)
            b.name = Clean.text(b.name, max: Limits.nameChars)
            b.origin = Clean.text(b.origin, max: Limits.nameChars)
            b.process = Clean.text(b.process, max: Limits.nameChars)
            b.roastLevel = Clean.text(b.roastLevel, max: Limits.nameChars)
            b.tastingNotes = Clean.text(b.tastingNotes, max: Limits.noteChars, multiline: true)
            b.notes = Clean.text(b.notes, max: Limits.noteChars, multiline: true)
            b.bagGrams = Clean.grams(b.bagGrams) ?? 0
            b.defaultDoseGrams = Clean.grams(b.defaultDoseGrams) ?? 0
            b.gramsAdjustment = b.gramsAdjustment.isFinite ? max(-100_000, min(100_000, b.gramsAdjustment)) : 0
            b.priceCents = Clean.cents(b.priceCents)
            return b
        }
        h.brewers = h.brewers.map { u in
            var u = u
            u.name = Clean.text(u.name, max: Limits.nameChars)
            u.colorHex = Clean.text(u.colorHex, max: 9)
            return u
        }
        h.brews = h.brews.map { b in
            var b = b
            b.count = min(Limits.maxCups, max(1, b.count))
            b.drink = Clean.text(b.drink, max: Limits.nameChars)
            b.method = Clean.text(b.method, max: Limits.nameChars)
            b.note = Clean.text(b.note, max: Limits.noteChars, multiline: true)
            b.grind = Clean.text(b.grind, max: Limits.nameChars)
            b.outcome = Clean.text(b.outcome, max: 20)
            b.flavors = b.flavors.prefix(20).map { Clean.text($0, max: 30) }.filter { !$0.isEmpty }
            b.rating = min(5, max(0, b.rating))
            b.costCents = Clean.cents(b.costCents) ?? 0
            b.baselineCents = Clean.cents(b.baselineCents) ?? 0
            b.doseGrams = Clean.grams(b.doseGrams)
            b.yieldGrams = Clean.grams(b.yieldGrams)
            b.seconds = Clean.grams(b.seconds)
            b.preinfusionSeconds = Clean.grams(b.preinfusionSeconds)
            b.tempC = Clean.grams(b.tempC)
            b.tdsPercent = Clean.grams(b.tdsPercent)
            b.milk = b.milk.map { Clean.text($0, max: 30) }
            b.milkMl = Clean.grams(b.milkMl)
            b.pressureNote = b.pressureNote.map { Clean.text($0, max: Limits.nameChars) }
            b.tasting = b.tasting.map { Shot.decodeTasting(Shot.encodeTasting($0)) }
            return b
        }
        f.household = h
        return f
    }
}
