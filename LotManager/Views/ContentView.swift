import SwiftUI

/// メイン画面 - 農家用
/// 荷主未選択時: 荷主選択画面
/// 荷主選択済: メイン操作画面（ほ場表示 + 3ボタン）
struct ContentView: View {
    let dbService: DatabaseService

    @StateObject private var viewModel: LotViewModel
    @StateObject private var locationService = LocationService()
    @StateObject private var nfcService = NFCService()
    @StateObject private var airTagService = AirTagService()
    @State private var showOwnerPicker = true
    @State private var showTruckPicker = false
    @State private var showLotHistory = false

    init(dbService: DatabaseService) {
        self.dbService = dbService
        _viewModel = StateObject(wrappedValue: LotViewModel(dbService: dbService))
    }

    var body: some View {
        NavigationStack {
            if showOwnerPicker {
                ownerPickerView
            } else {
                mainOperationView
            }
        }
        .task {
            viewModel.loadOwners()
            viewModel.loadTrucks()
            viewModel.loadTodayLots()
            // AirTag検知用にトラック情報を設定
            airTagService.configure(trucks: viewModel.trucks)
            airTagService.startScanning()
            // DEBUG: 自動荷主選択 + 自動操作
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-autoSelectOwner"),
               let firstOwner = viewModel.owners.first {
                viewModel.selectedOwner = firstOwner
                viewModel.selectedTruck = viewModel.trucks.first
                showOwnerPicker = false
                locationService.startUpdating()

                // 自動積み下ろし→積み込み完了のデモ
                if ProcessInfo.processInfo.arguments.contains("-autoDemo") {
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        performUnload()
                        try? await Task.sleep(for: .seconds(2))
                        viewModel.confirmLoad()
                    }
                }
            }
            #endif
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

    // MARK: - 荷主選択画面

    private var ownerPickerView: some View {
        VStack(spacing: 24) {
            Text("荷主を選択")
                .font(.largeTitle)
                .fontWeight(.bold)
                .padding(.top, 40)

            if viewModel.owners.isEmpty {
                Text("荷主が登録されていません")
                    .foregroundStyle(.secondary)
                    .padding()
            } else {
                List(viewModel.owners) { owner in
                    Button {
                        viewModel.selectedOwner = owner
                        showOwnerPicker = false
                        locationService.startUpdating()
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(owner.name)
                                    .font(.headline)
                                if let code = owner.code {
                                    Text(code)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
        .navigationTitle("出荷管理")
    }

    // MARK: - メイン操作画面

    private var mainOperationView: some View {
        VStack(spacing: 0) {
            // ヘッダー: 荷主情報 + 現在ほ場
            headerSection
                .padding()
                .background(Color.secondary.opacity(0.1))

            Divider()

            // 現在ロット情報
            if let lot = viewModel.currentLot {
                currentLotSection(lot)
                    .padding()
            }

            Spacer()

            // 3ボタン
            buttonSection
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
        }
        .navigationTitle("ロット管理")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("荷主変更") {
                    locationService.stopUpdating()
                    showOwnerPicker = true
                    viewModel.selectedOwner = nil
                    viewModel.currentLot = nil
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showLotHistory = true
                } label: {
                    Image(systemName: "list.bullet.clipboard")
                }
            }
        }
        .sheet(isPresented: $showTruckPicker) {
            truckPickerSheet
        }
        .sheet(isPresented: $showLotHistory) {
            lotHistorySheet
        }
    }

    // MARK: - ヘッダー（荷主 + ほ場表示）

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 荷主
            HStack {
                Image(systemName: "person.fill")
                    .foregroundStyle(.blue)
                Text(viewModel.selectedOwner?.name ?? "—")
                    .font(.headline)
                if let code = viewModel.selectedOwner?.code {
                    Text("(\(code))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            // 現在地ほ場
            HStack {
                Image(systemName: "mappin.and.ellipse")
                    .foregroundStyle(.green)
                if locationService.isLocating {
                    if let fieldName = locationService.matchedFieldName {
                        Text(fieldName)
                            .font(.headline)
                            .foregroundStyle(.green)
                        if let fieldCode = locationService.matchedFieldCode {
                            Text("(\(fieldCode))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("ほ場判定中…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("GPS停止中")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            // AirTag検知トラック
            if let truckName = airTagService.detectedTruckName {
                HStack {
                    Image(systemName: "airtag.fill")
                        .foregroundStyle(.purple)
                    Text(truckName)
                        .font(.headline)
                        .foregroundStyle(.purple)
                    Text("(自動検知)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            // ステータスメッセージ
            if let msg = viewModel.statusMessage {
                Text(msg)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .padding(.top, 4)
            }

            if let err = locationService.errorMessage {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    // MARK: - 現在ロット情報

    private func currentLotSection(_ lot: Lot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("現在のロット #\(lot.id ?? 0)")
                    .font(.headline)
                Spacer()
                statusBadge(lot.status)
            }

            if !viewModel.currentLotFields.isEmpty {
                Text("ほ場: " + viewModel.currentLotFields.compactMap(\.fieldName).joined(separator: "、"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(Color.secondary.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func statusBadge(_ status: LotStatus) -> some View {
        let (text, color): (String, Color) = switch status {
        case .draft: ("積載中", .orange)
        case .confirmed: ("出発済", .blue)
        case .delivered: ("引渡済", .green)
        case .cancelled: ("取消", .gray)
        }
        return Text(text)
            .font(.caption)
            .fontWeight(.bold)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.2))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }

    // MARK: - 3ボタン

    private var buttonSection: some View {
        VStack(spacing: 20) {
            // 積み下ろしボタン
            Button {
                handleUnload()
            } label: {
                Label("積み下ろし", systemImage: "arrow.down.to.line")
                    .font(.title2)
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
            .disabled(viewModel.selectedOwner == nil)

            // 積み込み完了ボタン
            Button {
                viewModel.confirmLoad()
            } label: {
                Label("積み込み完了", systemImage: "truck.box.fill")
                    .font(.title2)
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
            }
            .buttonStyle(.borderedProminent)
            .tint(.blue)
            .disabled(viewModel.currentLot?.status != .draft)

            // JA到着ボタン（NFC書き込み → 引渡し）
            Button {
                handleJADelivery()
            } label: {
                HStack {
                    Label("JA到着", systemImage: "building.2.fill")
                    if nfcService.isWriting {
                        ProgressView()
                            .padding(.leading, 4)
                    }
                }
                .font(.title2)
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            }
            .buttonStyle(.borderedProminent)
            .tint(.green)
            .disabled(viewModel.currentLot?.status != .confirmed || nfcService.isWriting)
        }
    }

    // MARK: - 積み下ろし処理

    private func handleUnload() {
        // トラック未選択ならAirTag検知 or 手動選択
        if viewModel.selectedTruck == nil {
            // AirTagで自動検知されたトラックがあれば使用
            if let detectedId = airTagService.detectedTruckId {
                viewModel.selectedTruck = viewModel.trucks.first { $0.id == detectedId }
                performUnload()
            } else if viewModel.trucks.count == 1 {
                viewModel.selectedTruck = viewModel.trucks.first
                performUnload()
            } else {
                showTruckPicker = true
            }
        } else {
            performUnload()
        }
    }

    private func performUnload() {
        guard let truckId = viewModel.selectedTruck?.id else { return }
        viewModel.unload(
            truckId: truckId,
            fieldId: locationService.matchedFieldId,
            fieldCode: locationService.matchedFieldCode,
            fieldName: locationService.matchedFieldName,
            lat: locationService.currentLocation?.latitude,
            lon: locationService.currentLocation?.longitude
        )
    }

    // MARK: - JA引渡し（NFC書き込み）

    private func handleJADelivery() {
        guard let lot = viewModel.currentLot,
              let lotId = lot.id,
              let owner = viewModel.selectedOwner else { return }

        let sessionId = UUID().uuidString
        let payload = LotNDEFPayload(
            lotId: lotId,
            ownerName: owner.name,
            ownerCode: owner.code,
            truckName: viewModel.selectedTruck?.name ?? "—",
            cropType: lot.cropType,
            cropYear: lot.cropYear,
            fields: viewModel.currentLotFields.map { f in
                LotNDEFPayload.FieldInfo(
                    fieldId: f.fieldId,
                    fieldCode: f.fieldCode,
                    fieldName: f.fieldName
                )
            },
            confirmedAt: lot.confirmedAt,
            sessionId: sessionId
        )

        nfcService.writeLotToTag(payload: payload) { result in
            switch result {
            case .success(let sid):
                viewModel.deliverToJA(nfcSessionId: sid)
            case .failure(let error):
                viewModel.errorMessage = "NFC引渡し失敗: \(error.localizedDescription)"
            }
        }
    }

    // MARK: - トラック選択シート

    private var truckPickerSheet: some View {
        NavigationStack {
            List(viewModel.trucks) { truck in
                Button {
                    viewModel.selectedTruck = truck
                    showTruckPicker = false
                    performUnload()
                } label: {
                    VStack(alignment: .leading) {
                        Text(truck.name)
                            .font(.headline)
                        if let cap = truck.capacityKg {
                            Text("最大積載: \(Int(cap))kg")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("トラック選択")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { showTruckPicker = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    // MARK: - ロット履歴シート

    private var lotHistorySheet: some View {
        NavigationStack {
            List(viewModel.todayLots) { lot in
                HStack {
                    VStack(alignment: .leading) {
                        Text("ロット #\(lot.id ?? 0)")
                            .font(.headline)
                        Text(lot.createdAt ?? "")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    statusBadge(lot.status)
                }
            }
            .navigationTitle("本日のロット")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { showLotHistory = false }
                }
            }
        }
        .presentationDetents([.large])
    }
}
