import Foundation
import GRDB

/// ロットステータス
/// draft → confirmed → delivered
enum LotStatus: String, Codable, Sendable, DatabaseValueConvertible {
    case draft
    case confirmed
    case delivered
    case cancelled
}

/// ロット = ダンプトラック1台分
struct Lot: Identifiable, Codable, Sendable {
    var id: Int64?
    var ownerId: Int64
    var truckId: Int64
    var cropType: String?
    var cropYear: Int?
    var status: LotStatus = .draft
    var confirmedAt: String?
    var deliveredAt: String?
    var weightKg: Double?
    var moisturePct: Double?
    var notes: String?
    var createdAt: String?
    var updatedAt: String?
}

extension Lot: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "lots"

    static let owner = belongsTo(Owner.self)
    static let truck = belongsTo(Truck.self)
    static let fields = hasMany(LotField.self)
    static let events = hasMany(LotEvent.self)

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
