import Foundation
#if canImport(CoreBluetooth)
import CoreBluetooth
#endif

/// AirTag近接検知サービス
/// BLE スキャンでAirTag UUIDを検出し、対応するトラックを自動特定
@MainActor
final class AirTagService: NSObject, ObservableObject {
    @Published var detectedTruckId: Int64?
    @Published var detectedTruckName: String?
    @Published var isScanning = false
    @Published var nearbyAirTagUUIDs: [String] = []
    @Published var errorMessage: String?

    #if canImport(CoreBluetooth)
    private var centralManager: CBCentralManager?
    #endif
    private var knownTrucks: [String: Truck] = [:] // airtagUuid → Truck

    /// 既知のトラック一覧を設定（DB読み込み後に呼ぶ）
    func configure(trucks: [Truck]) {
        knownTrucks = [:]
        for truck in trucks {
            if let uuid = truck.airtagUuid {
                knownTrucks[uuid.uppercased()] = truck
            }
        }
    }

    /// BLEスキャン開始
    func startScanning() {
        #if canImport(CoreBluetooth)
        guard centralManager == nil else { return }
        centralManager = CBCentralManager(delegate: self, queue: nil)
        #endif
    }

    /// BLEスキャン停止
    func stopScanning() {
        #if canImport(CoreBluetooth)
        centralManager?.stopScan()
        centralManager = nil
        #endif
        isScanning = false
    }

    /// 検出されたUUIDからトラックを特定
    private func matchTruck(uuid: String) {
        let normalized = uuid.uppercased()
        if !nearbyAirTagUUIDs.contains(normalized) {
            nearbyAirTagUUIDs.append(normalized)
        }
        if let truck = knownTrucks[normalized] {
            detectedTruckId = truck.id
            detectedTruckName = truck.name
        }
    }
}

#if canImport(CoreBluetooth)
// MARK: - CBCentralManagerDelegate

extension AirTagService: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        Task { @MainActor in
            switch state {
            case .poweredOn:
                self.isScanning = true
                self.centralManager?.scanForPeripherals(withServices: nil, options: [
                    CBCentralManagerScanOptionAllowDuplicatesKey: false
                ])
            case .poweredOff:
                self.errorMessage = "Bluetoothがオフです"
                self.isScanning = false
            case .unauthorized:
                self.errorMessage = "Bluetoothの使用が許可されていません"
                self.isScanning = false
            default:
                break
            }
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        guard RSSI.intValue > -60 else { return }

        let uuid = peripheral.identifier.uuidString
        Task { @MainActor in
            self.matchTruck(uuid: uuid)
        }
    }
}
#endif
