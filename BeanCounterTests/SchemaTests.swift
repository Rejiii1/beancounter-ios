import CoreData
import XCTest
@testable import BeanCounter

/// schema/cloudkit.ckdb is what gets imported with cktool and deployed to
/// Production, where a field's type can never change. These check it matches
/// what NSPersistentCloudKitContainer writes for the Core Data model.
final class SchemaTests: XCTestCase {
    func schemaText() throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("schema/cloudkit.ckdb")
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// Record type → field name → type.
    func parse(_ text: String) -> [String: [String: String]] {
        var out: [String: [String: String]] = [:]
        var current: String?
        for raw in text.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("RECORD TYPE ") {
                let name = line.dropFirst("RECORD TYPE ".count)
                    .split(separator: " ").first.map(String.init)?
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"")) ?? ""
                current = name
                out[name] = [:]
            } else if line.hasPrefix(")") {
                current = nil
            } else if let c = current, line.hasPrefix("CD_") {
                let parts = line.trimmingCharacters(in: CharacterSet(charactersIn: ",")).split(separator: " ")
                if parts.count >= 2 { out[c]?[String(parts[0])] = String(parts[1]) }
            }
        }
        return out
    }

    func expectedType(_ a: NSAttributeDescription) -> String {
        switch a.attributeType {
        case .stringAttributeType, .UUIDAttributeType: return "STRING"
        case .integer16AttributeType, .integer32AttributeType, .integer64AttributeType, .booleanAttributeType: return "INT64"
        case .doubleAttributeType, .floatAttributeType: return "DOUBLE"
        case .dateAttributeType: return "TIMESTAMP"
        case .binaryDataAttributeType: return "BYTES"
        default: return "UNSUPPORTED"
        }
    }

    func testSchemaMatchesModel() throws {
        let schema = parse(try schemaText())
        XCTAssertNotNil(schema["cloudkit.share"], "sharing needs the cloudkit.share record type")
        XCTAssertNotNil(schema["CDMR"])
        for entity in CoreDataModel.model.entities {
            let name = "CD_" + (entity.name ?? "")
            let fields = try XCTUnwrap(schema[name], "\(name) missing from schema")
            var expected: [String: String] = ["CD_entityName": "STRING", "CD_moveReceipt": "BYTES"]
            for a in entity.attributesByName.values {
                expected["CD_" + a.name] = expectedType(a)
                if a.allowsExternalBinaryDataStorage { expected["CD_" + a.name + "_ckAsset"] = "ASSET" }
            }
            for r in entity.relationshipsByName.values where !r.isToMany {
                expected["CD_" + r.name] = "STRING"
            }
            XCTAssertEqual(fields, expected, name)
        }
        let modelTypes = Set(CoreDataModel.model.entities.map { "CD_" + ($0.name ?? "") })
        let schemaTypes = Set(schema.keys.filter { $0.hasPrefix("CD_") })
        XCTAssertEqual(modelTypes, schemaTypes)
    }

    func testModelIsCloudKitCompatible() {
        for entity in CoreDataModel.model.entities {
            XCTAssertTrue(entity.uniquenessConstraints.isEmpty)
            for p in entity.properties {
                XCTAssertTrue(p.isOptional, "\(entity.name ?? "").\(p.name) must be optional")
                if let r = p as? NSRelationshipDescription {
                    XCTAssertNotNil(r.inverseRelationship, "\(entity.name ?? "").\(r.name) needs an inverse")
                    XCTAssertNotEqual(r.deleteRule, .denyDeleteRule)
                }
            }
        }
    }
}
