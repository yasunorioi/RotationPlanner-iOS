import SwiftUI

/// 出荷管理ロット管理 - JA受入用（iPad）
/// NFC受信 + 受入確認 + 計量入力
@main
struct LotManagerJAApp: App {
    @State private var dbService: DatabaseService?
    @State private var errorMessage: String?

    var body: some Scene {
        WindowGroup {
            if let dbService {
                JAContentView(dbService: dbService)
            } else if let errorMessage {
                Text("DB初期化エラー: \(errorMessage)")
                    .foregroundStyle(.red)
                    .padding()
            } else {
                ProgressView("初期化中…")
                    .task {
                        do {
                            let service = try DatabaseService()
                            #if DEBUG
                            try service.insertMockDataIfNeeded()
                            #endif
                            dbService = service
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    }
            }
        }
    }
}
