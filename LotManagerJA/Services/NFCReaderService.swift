import Foundation
#if canImport(CoreNFC)
import CoreNFC
#endif

/// NFC読み取りサービス（JA iPad側）
/// NFCタグからロット引渡しデータを読み取り
@MainActor
final class NFCReaderService: NSObject, ObservableObject {
    @Published var isReading = false
    @Published var lastPayload: LotNDEFPayload?
    @Published var errorMessage: String?

    #if canImport(CoreNFC)
    private var session: NFCNDEFReaderSession?
    #endif
    private var completion: ((Result<LotNDEFPayload, Error>) -> Void)?

    /// NFCタグ読み取り開始
    func startReading(completion: @escaping (Result<LotNDEFPayload, Error>) -> Void) {
        #if canImport(CoreNFC)
        guard NFCNDEFReaderSession.readingAvailable else {
            completion(.failure(NFCReadError.notAvailable))
            return
        }

        self.completion = completion
        self.isReading = true
        self.errorMessage = nil

        session = NFCNDEFReaderSession(delegate: self, queue: nil, invalidateAfterFirstRead: true)
        session?.alertMessage = "農家のiPhoneをタッチしてください"
        session?.begin()
        #else
        completion(.failure(NFCReadError.notAvailable))
        #endif
    }
}

#if canImport(CoreNFC)
// MARK: - NFCNDEFReaderSessionDelegate

extension NFCReaderService: NFCNDEFReaderSessionDelegate {
    nonisolated func readerSession(_ session: NFCNDEFReaderSession, didDetectNDEFs messages: [NFCNDEFMessage]) {
        guard let message = messages.first,
              let record = message.records.first else {
            session.invalidate(errorMessage: "NDEFデータが見つかりません")
            Task { @MainActor in
                self.handleError(NFCReadError.noData)
            }
            return
        }

        // MIMEタイプ確認
        let typeString = String(data: record.type, encoding: .utf8)
        guard typeString == "application/json" else {
            session.invalidate(errorMessage: "対応していないNFCタグです")
            Task { @MainActor in
                self.handleError(NFCReadError.invalidFormat)
            }
            return
        }

        do {
            let payload = try LotNDEFPayload.decode(from: record.payload)
            session.alertMessage = "ロット #\(payload.lotId) 読み取り完了"
            Task { @MainActor in
                self.isReading = false
                self.lastPayload = payload
                self.completion?(.success(payload))
                self.completion = nil
            }
        } catch {
            session.invalidate(errorMessage: "データの読み取りに失敗しました")
            Task { @MainActor in
                self.handleError(NFCReadError.decodeFailed)
            }
        }
    }

    nonisolated func readerSession(_ session: NFCNDEFReaderSession, didInvalidateWithError error: Error) {
        let nsError = error as NSError
        // ユーザーキャンセル
        if nsError.code == NFCReaderError.readerSessionInvalidationErrorUserCanceled.rawValue {
            Task { @MainActor in
                self.isReading = false
            }
            return
        }
        // 正常終了（最初のタグ読み取り後）
        if nsError.code == NFCReaderError.readerSessionInvalidationErrorFirstNDEFTagRead.rawValue {
            return
        }
        Task { @MainActor in
            self.isReading = false
            if self.lastPayload == nil {
                self.errorMessage = "NFCセッションが終了しました"
                self.completion?(.failure(NFCReadError.sessionInvalidated))
                self.completion = nil
            }
        }
    }

    nonisolated func readerSession(_ session: NFCNDEFReaderSession, didDetect tags: [any NFCNDEFTag]) {
        // invalidateAfterFirstRead=true の場合は didDetectNDEFs が使われる
    }
}
#endif

extension NFCReaderService {
    @MainActor
    fileprivate func handleError(_ error: NFCReadError) {
        isReading = false
        errorMessage = error.localizedDescription
        completion?(.failure(error))
        completion = nil
    }
}

// MARK: - エラー定義

enum NFCReadError: LocalizedError {
    case notAvailable
    case noData
    case invalidFormat
    case decodeFailed
    case sessionInvalidated

    var errorDescription: String? {
        switch self {
        case .notAvailable: "このデバイスはNFCに対応していません"
        case .noData: "NFCタグにデータがありません"
        case .invalidFormat: "対応していないNFCタグです"
        case .decodeFailed: "ロットデータの読み取りに失敗しました"
        case .sessionInvalidated: "NFCセッションが終了しました"
        }
    }
}
