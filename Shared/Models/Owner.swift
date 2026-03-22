import Foundation
import GRDB

/// 荷主（農家・地主）
struct Owner: Identifiable, Codable, Sendable {
    var id: Int64?
    var name: String
    var code: String?
    var phone: String?
    var notes: String?
    var createdAt: String?
    var updatedAt: String?
}

extension Owner: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "owners"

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
