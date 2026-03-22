import SwiftUI

/// 出荷管理ロット管理 - 農家用（iPhone）
/// ボタン3つ: 積み下ろし / 積み込み完了 / JA到着
@main
struct LotManagerApp: App {
    @State private var dbService: DatabaseService?
    @State private var errorMessage: String?

    var body: some Scene {
        WindowGroup {
            if let dbService {
                ContentView(dbService: dbService)
            } else if let errorMessage {
                VStack(spacing: 16) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.largeTitle)
                        .foregroundStyle(.red)
                    Text("DB初期化エラー")
                        .font(.headline)
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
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
