import SwiftUI

/// JA受入メイン画面（iPad）
/// NFC受信 → ロット情報表示 → 受入確認 → 計量入力
struct JAContentView: View {
    let dbService: DatabaseService

    @StateObject private var viewModel: JAReceiveViewModel
    @StateObject private var nfcReader = NFCReaderService()

    init(dbService: DatabaseService) {
        self.dbService = dbService
        _viewModel = StateObject(wrappedValue: JAReceiveViewModel(dbService: dbService))
    }

    var body: some View {
        NavigationStack {
            HStack(spacing: 0) {
                // 左ペイン: NFC受信 + 計量入力
                leftPane
                    .frame(maxWidth: .infinity)

                Divider()

                // 右ペイン: 受入済みロット一覧
                rightPane
                    .frame(maxWidth: .infinity)
            }
            .navigationTitle("JA受入管理")
        }
        .task {
            viewModel.loadReceivedLots()
        }
        .alert("エラー", isPresented: .init(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("OK") { viewModel.errorMessage = nil }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    // MARK: - 左ペイン（NFC受信 + 計量）

    private var leftPane: some View {
        VStack(spacing: 24) {
            // NFC受信ボタン
            Button {
                nfcReader.startReading { result in
                    switch result {
                    case .success(let payload):
                        viewModel.handleNFCPayload(payload)
                    case .failure(let error):
                        viewModel.errorMessage = error.localizedDescription
                    }
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "wave.3.right")
                        .font(.title)
                    VStack(alignment: .leading) {
                        Text("NFC受信")
                            .font(.title2)
                            .fontWeight(.bold)
                        Text(nfcReader.isReading ? "タッチ待機中…" : "タップして受信開始")
                            .font(.caption)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            }
            .buttonStyle(.borderedProminent)
            .tint(.blue)
            .disabled(nfcReader.isReading)
            .padding(.horizontal)

            // NFC読み取りエラー
            if let err = nfcReader.errorMessage {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal)
            }

            // ステータスメッセージ
            if let msg = viewModel.statusMessage {
                Text(msg)
                    .font(.subheadline)
                    .foregroundStyle(.green)
                    .fontWeight(.semibold)
                    .padding(.horizontal)
            }

            // 受信したロット情報 + 計量入力
            if let payload = viewModel.receivedPayload {
                receivedLotCard(payload)
                    .padding(.horizontal)

                weighingForm(lotId: payload.lotId)
                    .padding(.horizontal)
            } else {
                Spacer()
                VStack(spacing: 12) {
                    Image(systemName: "iphone.radiowaves.left.and.right")
                        .font(.system(size: 60))
                        .foregroundStyle(.secondary)
                    Text("NFCタグをタッチして\nロットを受入")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                Spacer()
            }

            Spacer()
        }
        .padding(.top)
    }

    // MARK: - 受信ロット情報カード

    private func receivedLotCard(_ payload: LotNDEFPayload) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("ロット #\(payload.lotId)")
                    .font(.title2)
                    .fontWeight(.bold)
                Spacer()
                Text("受入済")
                    .font(.caption)
                    .fontWeight(.bold)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.green.opacity(0.2))
                    .foregroundStyle(.green)
                    .clipShape(Capsule())
            }

            Divider()

            infoRow(icon: "person.fill", label: "荷主", value: payload.ownerName)
            infoRow(icon: "truck.box.fill", label: "トラック", value: payload.truckName)
            if let crop = payload.cropType {
                infoRow(icon: "leaf.fill", label: "品目", value: crop)
            }
            if !payload.fields.isEmpty {
                let fieldNames = payload.fields.compactMap(\.fieldName).joined(separator: "、")
                infoRow(icon: "map.fill", label: "ほ場", value: fieldNames)
            }
            if let confirmed = payload.confirmedAt {
                infoRow(icon: "clock.fill", label: "積込完了", value: confirmed)
            }
        }
        .padding()
        .background(Color.secondary.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func infoRow(icon: String, label: String, value: String) -> some View {
        HStack {
            Image(systemName: icon)
                .frame(width: 24)
                .foregroundStyle(.blue)
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: 80, alignment: .leading)
            Text(value)
                .fontWeight(.medium)
        }
        .font(.subheadline)
    }

    // MARK: - 計量入力フォーム

    private func weighingForm(lotId: Int64) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("計量入力")
                .font(.headline)

            HStack(spacing: 16) {
                VStack(alignment: .leading) {
                    Text("重量 (kg)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("0.0", text: $viewModel.weightInput)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                        .textFieldStyle(.roundedBorder)
                        .font(.title3)
                }

                VStack(alignment: .leading) {
                    Text("水分率 (%)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("0.0", text: $viewModel.moistureInput)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                        .textFieldStyle(.roundedBorder)
                        .font(.title3)
                }
            }

            Button {
                viewModel.recordWeight(lotId: lotId)
            } label: {
                Label("計量記録", systemImage: "scalemass.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
            .disabled(viewModel.weightInput.isEmpty)
        }
        .padding()
        .background(Color.secondary.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 右ペイン（受入済みロット一覧）

    private var rightPane: some View {
        VStack(alignment: .leading) {
            Text("本日の受入")
                .font(.title2)
                .fontWeight(.bold)
                .padding()

            if viewModel.receivedLots.isEmpty {
                Spacer()
                HStack {
                    Spacer()
                    Text("受入済みロットなし")
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                Spacer()
            } else {
                List(viewModel.receivedLots) { lot in
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("ロット #\(lot.id)")
                                .font(.headline)
                            Text(lot.deliveredAt)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if lot.isWeighed {
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("\(String(format: "%.1f", lot.weightKg ?? 0))kg")
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                                if let moisture = lot.moisturePct {
                                    Text("水分 \(String(format: "%.1f", moisture))%")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        } else {
                            Text("計量待ち")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }
        }
    }
}
