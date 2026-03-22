import Foundation
#if canImport(CoreNFC)
import CoreNFC
#endif

/// NFC書き込みサービス（iPhone農家側）
/// ロット情報をNDEFフォーマットでNFCタグに書き込み
@MainActor
final class NFCService: NSObject, ObservableObject {
    @Published var isWriting = false
    @Published var writeSuccess = false
    @Published var errorMessage: String?

    #if canImport(CoreNFC)
    private var session: NFCNDEFReaderSession?
    #endif
    private var pendingPayload: LotNDEFPayload?
    private var completion: ((Result<String, Error>) -> Void)?

    /// ロット情報をNFCタグに書き込み
    func writeLotToTag(payload: LotNDEFPayload, completion: @escaping (Result<String, Error>) -> Void) {
        #if canImport(CoreNFC)
        guard NFCNDEFReaderSession.readingAvailable else {
            completion(.failure(NFCWriteError.notAvailable))
            return
        }

        self.pendingPayload = payload
        self.completion = completion
        self.isWriting = true
        self.writeSuccess = false
        self.errorMessage = nil

        session = NFCNDEFReaderSession(delegate: self, queue: nil, invalidateAfterFirstRead: false)
        session?.alertMessage = "JA受入端末にタッチしてください"
        session?.begin()
        #else
        completion(.failure(NFCWriteError.notAvailable))
        #endif
    }
}

#if canImport(CoreNFC)
// MARK: - NFCNDEFReaderSessionDelegate

extension NFCService: NFCNDEFReaderSessionDelegate {
    nonisolated func readerSession(_ session: NFCNDEFReaderSession, didDetectNDEFs messages: [NFCNDEFMessage]) {
        // 書き込みモードでは使用しない
    }

    nonisolated func readerSession(_ session: NFCNDEFReaderSession, didDetect tags: [any NFCNDEFTag]) {
        guard let tag = tags.first else {
            session.invalidate(errorMessage: "NFCタグが見つかりません")
            return
        }

        session.connect(to: tag) { error in
            if let error {
                session.invalidate(errorMessage: "接続エラー: \(error.localizedDescription)")
                Task { @MainActor in
                    self.handleError(NFCWriteError.connectionFailed)
                }
                return
            }

            tag.queryNDEFStatus { status, _, error in
                if let error {
                    session.invalidate(errorMessage: "ステータス取得エラー: \(error.localizedDescription)")
                    Task { @MainActor in
                        self.handleError(NFCWriteError.queryFailed)
                    }
                    return
                }

                guard status == .readWrite else {
                    session.invalidate(errorMessage: "このタグは書き込みできません")
                    Task { @MainActor in
                        self.handleError(NFCWriteError.notWritable)
                    }
                    return
                }

                guard let payload = self.pendingPayload,
                      let jsonData = try? payload.encode() else {
                    session.invalidate(errorMessage: "データ準備エラー")
                    Task { @MainActor in
                        self.handleError(NFCWriteError.encodingFailed)
                    }
                    return
                }

                // NDEFメッセージ作成: MIMEタイプでJSON格納
                let ndefPayload = NFCNDEFPayload(
                    format: .media,
                    type: "application/json".data(using: .utf8)!,
                    identifier: "lotmanager".data(using: .utf8)!,
                    payload: jsonData
                )
                let message = NFCNDEFMessage(records: [ndefPayload])

                tag.writeNDEF(message) { error in
                    if let error {
                        session.invalidate(errorMessage: "書き込みエラー: \(error.localizedDescription)")
                        Task { @MainActor in
                            self.handleError(NFCWriteError.writeFailed)
                        }
                    } else {
                        session.alertMessage = "引渡し完了"
                        session.invalidate()
                        Task { @MainActor in
                            self.isWriting = false
                            self.writeSuccess = true
                            self.completion?(.success(payload.sessionId))
                        }
                    }
                }
            }
        }
    }

    nonisolated func readerSession(_ session: NFCNDEFReaderSession, didInvalidateWithError error: Error) {
        let nfcError = error as? NFCReaderError
        // ユーザーキャンセルはエラー扱いしない
        if nfcError?.code == .readerSessionInvalidationErrorUserCanceled {
            Task { @MainActor in
                self.isWriting = false
            }
            return
        }
        if nfcError?.code != .readerSessionInvalidationErrorFirstNDEFTagRead {
            Task { @MainActor in
                self.handleError(NFCWriteError.sessionInvalidated)
            }
        }
    }
}
#endif

extension NFCService {
    @MainActor
    fileprivate func handleError(_ error: NFCWriteError) {
        isWriting = false
        errorMessage = error.localizedDescription
        completion?(.failure(error))
        completion = nil
    }
}

// MARK: - エラー定義

enum NFCWriteError: LocalizedError {
    case notAvailable
    case connectionFailed
    case queryFailed
    case notWritable
    case encodingFailed
    case writeFailed
    case sessionInvalidated
    case invalidPayload

    var errorDescription: String? {
        switch self {
        case .notAvailable: "このデバイスはNFCに対応していません"
        case .connectionFailed: "NFCタグへの接続に失敗しました"
        case .queryFailed: "NFCタグの状態を確認できません"
        case .notWritable: "このNFCタグは書き込みできません"
        case .encodingFailed: "データの準備に失敗しました"
        case .writeFailed: "NFCタグへの書き込みに失敗しました"
        case .sessionInvalidated: "NFCセッションが終了しました"
        case .invalidPayload: "NFCタグのデータが不正です"
        }
    }
}
