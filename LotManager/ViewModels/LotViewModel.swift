import Foundation
import GRDB

/// ロット管理ViewModel（CRUD + 状態遷移 + イベントログ）
@MainActor
final class LotViewModel: ObservableObject {
    @Published var currentLot: Lot?
    @Published var todayLots: [Lot] = []
    @Published var owners: [Owner] = []
    @Published var trucks: [Truck] = []
    @Published var currentLotFields: [LotField] = []
    @Published var selectedOwner: Owner?
    @Published var selectedTruck: Truck?
    @Published var errorMessage: String?
    @Published var statusMessage: String?

    private let db: DatabaseService

    init(dbService: DatabaseService) {
        self.db = dbService
    }

    // MARK: - データ読み込み

    /// 荷主一覧読み込み
    func loadOwners() {
        do {
            owners = try db.dbQueue.read { db in
                try Owner.order(Column("name")).fetchAll(db)
            }
        } catch {
            errorMessage = "荷主一覧の読み込みに失敗: \(error.localizedDescription)"
        }
    }

    /// トラック一覧読み込み
    func loadTrucks() {
        do {
            trucks = try db.dbQueue.read { db in
                try Truck.order(Column("name")).fetchAll(db)
            }
        } catch {
            errorMessage = "トラック一覧の読み込みに失敗: \(error.localizedDescription)"
        }
    }

    /// 本日のロット一覧読み込み
    func loadTodayLots() {
        do {
            let today = Self.todayString()
            todayLots = try db.dbQueue.read { db in
                try Lot
                    .filter(Column("createdAt") >= today)
                    .order(Column("createdAt").desc)
                    .fetchAll(db)
            }
        } catch {
            errorMessage = "ロット一覧の読み込みに失敗: \(error.localizedDescription)"
        }
    }

    /// 現在ロットのほ場一覧読み込み
    func loadCurrentLotFields() {
        guard let lotId = currentLot?.id else {
            currentLotFields = []
            return
        }
        do {
            currentLotFields = try db.dbQueue.read { db in
                try LotField
                    .filter(Column("lotId") == lotId)
                    .order(Column("createdAt"))
                    .fetchAll(db)
            }
        } catch {
            errorMessage = "ほ場一覧の読み込みに失敗: \(error.localizedDescription)"
        }
    }

    // MARK: - 積み下ろし（unload）

    /// 積み下ろし: コンバイン→ダンプへ穀物移送
    /// - draftロットがなければ新規作成、あれば既存に追加
    func unload(
        truckId: Int64,
        fieldId: Int?,
        fieldCode: String?,
        fieldName: String?,
        lat: Double?,
        lon: Double?
    ) {
        guard let owner = selectedOwner else {
            errorMessage = "荷主が選択されていません"
            return
        }
        guard let ownerId = owner.id else { return }

        do {
            try db.dbQueue.write { db in
                // 同一荷主・同一トラックのdraftロットを検索
                var lot = try Lot
                    .filter(Column("ownerId") == ownerId)
                    .filter(Column("truckId") == truckId)
                    .filter(Column("status") == LotStatus.draft.rawValue)
                    .fetchOne(db)

                if lot == nil {
                    // 新規ロット作成
                    lot = Lot(
                        ownerId: ownerId,
                        truckId: truckId,
                        cropYear: Calendar.current.component(.year, from: Date())
                    )
                    try lot!.insert(db)

                    // createdイベント
                    var createdEvent = LotEvent(
                        lotId: lot!.id!,
                        eventType: .created,
                        lat: lat,
                        lon: lon,
                        truckId: truckId
                    )
                    try createdEvent.insert(db)
                }

                let lotId = lot!.id!

                // ほ場をロットに追加（重複チェック）
                if let fieldId {
                    let exists = try LotField
                        .filter(Column("lotId") == lotId)
                        .filter(Column("fieldId") == fieldId)
                        .fetchOne(db)
                    if exists == nil {
                        var lotField = LotField(
                            lotId: lotId,
                            fieldId: fieldId,
                            fieldCode: fieldCode,
                            fieldName: fieldName
                        )
                        try lotField.insert(db)
                    }
                }

                // unloadイベント記録
                var event = LotEvent(
                    lotId: lotId,
                    eventType: .unload,
                    lat: lat,
                    lon: lon,
                    fieldId: fieldId,
                    fieldCode: fieldCode,
                    truckId: truckId
                )
                try event.insert(db)

                self.currentLot = lot
            }

            loadCurrentLotFields()
            loadTodayLots()
            statusMessage = "積み下ろし記録完了"
        } catch {
            errorMessage = "積み下ろし記録失敗: \(error.localizedDescription)"
        }
    }

    // MARK: - 積み込み完了（load_complete）

    /// 積み込み完了: draft → confirmed
    func confirmLoad() {
        guard var lot = currentLot, lot.status == .draft else {
            errorMessage = "確定可能なロットがありません"
            return
        }
        guard let lotId = lot.id else { return }

        do {
            let now = Self.nowString()
            try db.dbQueue.write { db in
                lot.status = .confirmed
                lot.confirmedAt = now
                lot.updatedAt = now
                try lot.update(db)

                var event = LotEvent(
                    lotId: lotId,
                    eventType: .loadComplete,
                    truckId: lot.truckId
                )
                try event.insert(db)
            }

            currentLot = lot
            loadTodayLots()
            statusMessage = "積み込み完了 → トラック出発"
        } catch {
            errorMessage = "積み込み完了の記録に失敗: \(error.localizedDescription)"
        }
    }

    // MARK: - JA到着（nfc_handoff）

    /// JA到着: confirmed → delivered（NFC引渡し）
    func deliverToJA(nfcSessionId: String?, receiverTerminalId: Int64? = nil) {
        guard var lot = currentLot, lot.status == .confirmed else {
            errorMessage = "引渡し可能なロットがありません（積み込み完了済みのロットが必要）"
            return
        }
        guard let lotId = lot.id else { return }

        do {
            let now = Self.nowString()
            try db.dbQueue.write { db in
                lot.status = .delivered
                lot.deliveredAt = now
                lot.updatedAt = now
                try lot.update(db)

                var event = LotEvent(
                    lotId: lotId,
                    eventType: .nfcHandoff,
                    truckId: lot.truckId,
                    receiverTerminalId: receiverTerminalId,
                    nfcSessionId: nfcSessionId
                )
                try event.insert(db)
            }

            currentLot = lot
            loadTodayLots()
            statusMessage = "JA引渡し完了"
        } catch {
            errorMessage = "JA引渡しの記録に失敗: \(error.localizedDescription)"
        }
    }

    // MARK: - キャンセル

    /// ロットキャンセル
    func cancelLot() {
        guard var lot = currentLot, lot.status == .draft else {
            errorMessage = "キャンセル可能なロットがありません"
            return
        }
        guard let lotId = lot.id else { return }

        do {
            let now = Self.nowString()
            try db.dbQueue.write { db in
                lot.status = .cancelled
                lot.updatedAt = now
                try lot.update(db)

                var event = LotEvent(
                    lotId: lotId,
                    eventType: .cancelled
                )
                try event.insert(db)
            }

            currentLot = nil
            loadTodayLots()
            statusMessage = "ロットをキャンセルしました"
        } catch {
            errorMessage = "キャンセル失敗: \(error.localizedDescription)"
        }
    }

    // MARK: - ヘルパー

    private static func nowString() -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withFullDate, .withFullTime, .withDashSeparatorInDate, .withColonSeparatorInTime]
        f.timeZone = .current
        return f.string(from: Date())
    }

    private static func todayString() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }
}
