import Foundation
import GRDB

/// DB初期化・マイグレーション管理
final class DatabaseService: Sendable {
    let dbQueue: DatabaseQueue

    init(path: String? = nil) throws {
        let dbPath = path ?? DatabaseService.defaultPath()
        var config = Configuration()
        config.foreignKeysEnabled = true
        dbQueue = try DatabaseQueue(path: dbPath, configuration: config)
        try migrate()
    }

    private static func defaultPath() -> String {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("lotmanager.sqlite").path
    }

    private func migrate() throws {
        var migrator = DatabaseMigrator()

        migrator.registerMigration("v1_create_tables") { db in
            // 荷主
            try db.create(table: "owners", ifNotExists: true) { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("name", .text).notNull()
                t.column("code", .text).unique()
                t.column("phone", .text)
                t.column("notes", .text)
                t.column("createdAt", .text).notNull().defaults(sql: "(strftime('%Y-%m-%dT%H:%M:%S', 'now', 'localtime'))")
                t.column("updatedAt", .text).notNull().defaults(sql: "(strftime('%Y-%m-%dT%H:%M:%S', 'now', 'localtime'))")
            }

            // トラック
            try db.create(table: "trucks", ifNotExists: true) { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("name", .text).notNull()
                t.column("airtagUuid", .text).unique()
                t.column("capacityKg", .double)
                t.column("notes", .text)
                t.column("createdAt", .text).notNull().defaults(sql: "(strftime('%Y-%m-%dT%H:%M:%S', 'now', 'localtime'))")
                t.column("updatedAt", .text).notNull().defaults(sql: "(strftime('%Y-%m-%dT%H:%M:%S', 'now', 'localtime'))")
            }

            // ロット
            try db.create(table: "lots", ifNotExists: true) { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("ownerId", .integer).notNull().references("owners", onDelete: .restrict)
                t.column("truckId", .integer).notNull().references("trucks", onDelete: .restrict)
                t.column("cropType", .text)
                t.column("cropYear", .integer)
                t.column("status", .text).notNull().defaults(to: "draft")
                    .check(sql: "status IN ('draft', 'confirmed', 'delivered', 'cancelled')")
                t.column("confirmedAt", .text)
                t.column("deliveredAt", .text)
                t.column("weightKg", .double)
                t.column("moisturePct", .double)
                t.column("notes", .text)
                t.column("createdAt", .text).notNull().defaults(sql: "(strftime('%Y-%m-%dT%H:%M:%S', 'now', 'localtime'))")
                t.column("updatedAt", .text).notNull().defaults(sql: "(strftime('%Y-%m-%dT%H:%M:%S', 'now', 'localtime'))")
            }

            try db.create(index: "idx_lots_owner", on: "lots", columns: ["ownerId"], ifNotExists: true)
            try db.create(index: "idx_lots_status", on: "lots", columns: ["status"], ifNotExists: true)
            try db.create(index: "idx_lots_crop_year", on: "lots", columns: ["cropYear"], ifNotExists: true)

            // ロット×ほ場
            try db.create(table: "lot_fields", ifNotExists: true) { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("lotId", .integer).notNull().references("lots", onDelete: .cascade)
                t.column("fieldId", .integer)
                t.column("fieldCode", .text)
                t.column("fieldName", .text)
                t.column("areaHa", .double)
                t.column("createdAt", .text).notNull().defaults(sql: "(strftime('%Y-%m-%dT%H:%M:%S', 'now', 'localtime'))")
                t.uniqueKey(["lotId", "fieldId"])
            }

            try db.create(index: "idx_lot_fields_lot", on: "lot_fields", columns: ["lotId"], ifNotExists: true)
            try db.create(index: "idx_lot_fields_field", on: "lot_fields", columns: ["fieldId"], ifNotExists: true)

            // JA受入端末
            try db.create(table: "ja_terminals", ifNotExists: true) { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("name", .text).notNull()
                t.column("location", .text)
                t.column("deviceId", .text).unique()
                t.column("isActive", .boolean).notNull().defaults(to: true)
                t.column("createdAt", .text).notNull().defaults(sql: "(strftime('%Y-%m-%dT%H:%M:%S', 'now', 'localtime'))")
                t.column("updatedAt", .text).notNull().defaults(sql: "(strftime('%Y-%m-%dT%H:%M:%S', 'now', 'localtime'))")
            }

            // イベントログ
            try db.create(table: "lot_events", ifNotExists: true) { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("lotId", .integer).notNull().references("lots", onDelete: .cascade)
                t.column("eventType", .text).notNull()
                    .check(sql: "eventType IN ('created', 'unload', 'load_complete', 'nfc_handoff', 'weight_recorded', 'cancelled')")
                t.column("operatorId", .integer)
                t.column("lat", .double)
                t.column("lon", .double)
                t.column("fieldId", .integer)
                t.column("fieldCode", .text)
                t.column("truckId", .integer).references("trucks")
                t.column("receiverTerminalId", .integer).references("ja_terminals")
                t.column("nfcSessionId", .text)
                t.column("weightKg", .double)
                t.column("moisturePct", .double)
                t.column("notes", .text)
                t.column("createdAt", .text).notNull().defaults(sql: "(strftime('%Y-%m-%dT%H:%M:%S', 'now', 'localtime'))")
            }

            try db.create(index: "idx_lot_events_lot", on: "lot_events", columns: ["lotId"], ifNotExists: true)
            try db.create(index: "idx_lot_events_type", on: "lot_events", columns: ["eventType"], ifNotExists: true)
            try db.create(index: "idx_lot_events_time", on: "lot_events", columns: ["createdAt"], ifNotExists: true)
        }

        try migrator.migrate(dbQueue)
    }

    /// モックデータ投入（DEBUG用）
    /// 荷主・トラックが空の場合のみ投入
    func insertMockDataIfNeeded() throws {
        try dbQueue.write { db in
            let ownerCount = try Owner.fetchCount(db)
            guard ownerCount == 0 else { return }

            // 荷主3件
            var o1 = Owner(name: "田中農場", code: "T001", phone: "090-1234-5678")
            try o1.insert(db)
            var o2 = Owner(name: "鈴木ファーム", code: "S001", phone: "090-2345-6789")
            try o2.insert(db)
            var o3 = Owner(name: "佐藤農産", code: "SA01", phone: "090-3456-7890")
            try o3.insert(db)

            // トラック3台
            var t1 = Truck(name: "ダンプ1号", airtagUuid: "AIRTAG-DUMP-001", capacityKg: 4000)
            try t1.insert(db)
            var t2 = Truck(name: "ダンプ2号", airtagUuid: "AIRTAG-DUMP-002", capacityKg: 6000)
            try t2.insert(db)
            var t3 = Truck(name: "ダンプ3号", airtagUuid: "AIRTAG-DUMP-003", capacityKg: 5000)
            try t3.insert(db)

            // JA端末1台
            var ja = JATerminal(name: "○○JA 第1受入口", location: "本所倉庫前", deviceId: "IPAD-JA-001")
            try ja.insert(db)
        }
    }
}
