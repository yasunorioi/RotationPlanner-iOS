import Foundation
import GRDB

/// トラック（ダンプ） - AirTag UUIDで物理紐付け
struct Truck: Identifiable, Codable, Sendable {
    var id: Int64?
    var name: String
    var airtagUuid: String?
    var capacityKg: Double?
    var notes: String?
    var createdAt: String?
    var updatedAt: String?
}

extension Truck: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "trucks"

    static let lots = hasMany(Lot.self)

    mutating func willInsert(_ db: Database) throws {
        let now = Timestamp.now()
        if createdAt == nil { createdAt = now }
        if updatedAt == nil { updatedAt = now }
    }

    mutating func willUpdate(_ db: Database, columns: Set<String>) throws {
        updatedAt = Timestamp.now()
    }

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}
