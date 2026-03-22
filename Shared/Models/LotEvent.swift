import Foundation
import GRDB

/// イベントタイプ
enum LotEventType: String, Codable, Sendable, DatabaseValueConvertible {
    case created
    case unload
    case loadComplete = "load_complete"
    case nfcHandoff = "nfc_handoff"
    case weightRecorded = "weight_recorded"
    case cancelled
}

/// イベントログ（全操作の時系列記録）
struct LotEvent: Identifiable, Codable, Sendable {
    var id: Int64?
    var lotId: Int64
    var eventType: LotEventType
    var operatorId: Int?
    var lat: Double?
    var lon: Double?
    var fieldId: Int?
    var fieldCode: String?
    var truckId: Int64?
    var receiverTerminalId: Int64?
    var nfcSessionId: String?
    var weightKg: Double?
    var moisturePct: Double?
    var notes: String?
    var createdAt: String?
}

extension LotEvent: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "lot_events"

    static let lot = belongsTo(Lot.self)
    static let truck = belongsTo(Truck.self, using: ForeignKey(["truckId"]))
    static let receiverTerminal = belongsTo(JATerminal.self, using: ForeignKey(["receiverTerminalId"]))

    mutating func willInsert(_ db: Database) throws {
        if createdAt == nil { createdAt = Timestamp.now() }
    }

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}
