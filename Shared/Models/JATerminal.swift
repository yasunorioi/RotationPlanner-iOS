import Foundation
import GRDB

/// JA受入端末（iPad）
struct JATerminal: Identifiable, Codable, Sendable {
    var id: Int64?
    var name: String
    var location: String?
    var deviceId: String?
    var isActive: Bool = true
    var createdAt: String?
    var updatedAt: String?
}

extension JATerminal: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "ja_terminals"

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
