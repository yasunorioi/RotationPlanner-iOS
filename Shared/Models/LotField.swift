import Foundation
import GRDB

/// ロット×ほ場（どのほ場の穀物がこのロットに入っているか）
/// field_id, field_code は rotation-planner の値を冗長保存
struct LotField: Identifiable, Codable, Sendable {
    var id: Int64?
    var lotId: Int64
    var fieldId: Int?
    var fieldCode: String?
    var fieldName: String?
    var areaHa: Double?
    var createdAt: String?
}

extension LotField: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "lot_fields"

    static let lot = belongsTo(Lot.self)

    mutating func willInsert(_ db: Database) throws {
        if createdAt == nil { createdAt = Timestamp.now() }
    }

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}
