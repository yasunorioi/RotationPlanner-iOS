import Foundation
import GRDB

/// JA受入ViewModel（NFC受信 → 受入確認 → 計量記録）
@MainActor
final class JAReceiveViewModel: ObservableObject {
    @Published var receivedPayload: LotNDEFPayload?
    @Published var receivedLots: [ReceivedLot] = []
    @Published var weightInput: String = ""
    @Published var moistureInput: String = ""
    @Published var errorMessage: String?
    @Published var statusMessage: String?

    private let db: DatabaseService

    /// 受入済みロット表示用
    struct ReceivedLot: Identifiable {
        let id: Int64
        let ownerName: String
        let truckName: String
        let fieldCodes: String
        let deliveredAt: String
        let weightKg: Double?
        let moisturePct: Double?
        let isWeighed: Bool
    }

    init(dbService: DatabaseService) {
        self.db = dbService
    }

    // MARK: - NFC受信処理

    /// NFC読み取り結果を受け取り、DBにロットを登録/更新
    func handleNFCPayload(_ payload: LotNDEFPayload) {
        receivedPayload = payload
        weightInput = ""
        moistureInput = ""

        do {
            try db.dbQueue.write { db in
                // ロットが既にローカルDBにあるか確認
                var lot = try Lot.fetchOne(db, id: payload.lotId)

                if lot == nil {
                    // JA側DBに新規登録（iPhone側で作成されたロットのコピー）
                    var newLot = Lot(
                        id: payload.lotId,
                        ownerId: 0, // JA側ではowner_idは参考値
                        truckId: 0,
                        cropType: payload.cropType,
                        cropYear: payload.cropYear,
                        status: .delivered,
                        confirmedAt: payload.confirmedAt,
                        deliveredAt: Self.nowString()
                    )
                    try newLot.insert(db)
                    lot = newLot
                } else {
                    // 既存ロットのステータスを更新
                    lot?.status = .delivered
                    lot?.deliveredAt = Self.nowString()
                    lot?.updatedAt = Self.nowString()
                    try lot?.update(db)
                }

                // NFC引渡しイベント記録
                var event = LotEvent(
                    lotId: payload.lotId,
                    eventType: .nfcHandoff,
                    nfcSessionId: payload.sessionId
                )
                try event.insert(db)
            }

            statusMessage = "ロット #\(payload.lotId) 受入完了"
            loadReceivedLots()
        } catch {
            errorMessage = "受入記録に失敗: \(error.localizedDescription)"
        }
    }

    // MARK: - 計量記録

    /// 計量値を記録
    func recordWeight(lotId: Int64) {
        guard let weight = Double(weightInput), weight > 0 else {
            errorMessage = "重量を正しく入力してください"
            return
        }
        let moisture = Double(moistureInput)

        do {
            let now = Self.nowString()
            try db.dbQueue.write { db in
                // ロット更新
                if var lot = try Lot.fetchOne(db, id: lotId) {
                    lot.weightKg = weight
                    lot.moisturePct = moisture
                    lot.updatedAt = now
                    try lot.update(db)
                }

                // 計量イベント記録
                var event = LotEvent(
                    lotId: lotId,
                    eventType: .weightRecorded,
                    weightKg: weight,
                    moisturePct: moisture
                )
                try event.insert(db)
            }

            receivedPayload = nil
            weightInput = ""
            moistureInput = ""
            statusMessage = "計量記録完了: \(String(format: "%.1f", weight))kg"
            loadReceivedLots()
        } catch {
            errorMessage = "計量記録に失敗: \(error.localizedDescription)"
        }
    }

    // MARK: - 受入済みロット一覧

    /// 本日の受入済みロット一覧
    func loadReceivedLots() {
        do {
            let today = Self.todayString()
            let lots = try db.dbQueue.read { db in
                try Lot
                    .filter(Column("status") == LotStatus.delivered.rawValue)
                    .filter(Column("deliveredAt") >= today)
                    .order(Column("deliveredAt").desc)
                    .fetchAll(db)
            }

            receivedLots = lots.map { lot in
                ReceivedLot(
                    id: lot.id ?? 0,
                    ownerName: "—", // JA側ではペイロードから取得済み
                    truckName: "—",
                    fieldCodes: "",
                    deliveredAt: lot.deliveredAt ?? "",
                    weightKg: lot.weightKg,
                    moisturePct: lot.moisturePct,
                    isWeighed: lot.weightKg != nil
                )
            }
        } catch {
            errorMessage = "一覧の読み込みに失敗: \(error.localizedDescription)"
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
