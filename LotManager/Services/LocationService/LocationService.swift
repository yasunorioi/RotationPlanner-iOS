import Foundation
#if canImport(CoreLocation)
import CoreLocation
#endif

/// GPS位置情報 + ほ場自動判定サービス
@MainActor
final class LocationService: NSObject, ObservableObject {
    #if canImport(CoreLocation)
    @Published var currentLocation: CLLocationCoordinate2D?
    #else
    /// macOSビルド用スタブ
    struct Coordinate {
        var latitude: Double
        var longitude: Double
    }
    @Published var currentLocation: Coordinate?
    #endif
    @Published var matchedFieldName: String?
    @Published var matchedFieldCode: String?
    @Published var matchedFieldId: Int?
    @Published var isLocating = false
    @Published var errorMessage: String?

    #if canImport(CoreLocation)
    private var locationManager: CLLocationManager?
    #endif
    private let apiService = APIService.shared
    private let isMockMode: Bool

    override init() {
        #if DEBUG
        isMockMode = ProcessInfo.processInfo.arguments.contains("-autoSelectOwner")
        #else
        isMockMode = false
        #endif
        super.init()
        #if canImport(CoreLocation)
        if !isMockMode {
            let manager = CLLocationManager()
            manager.delegate = self
            manager.desiredAccuracy = kCLLocationAccuracyBest
            manager.distanceFilter = 10
            locationManager = manager
        }
        #endif
    }

    /// 位置情報取得開始
    func startUpdating() {
        #if DEBUG
        // Simulator動作確認用: モックほ場をセット
        if ProcessInfo.processInfo.arguments.contains("-autoSelectOwner") {
            matchedFieldName = "本田3番"
            matchedFieldCode = "F003"
            matchedFieldId = 3
            isLocating = true
            return
        }
        #endif
        #if canImport(CoreLocation)
        guard let manager = locationManager else { return }
        let status = manager.authorizationStatus
        if status == .notDetermined {
            #if os(iOS)
            manager.requestWhenInUseAuthorization()
            #else
            manager.requestAlwaysAuthorization()
            #endif
        } else if isAuthorized(status) {
            isLocating = true
            manager.startUpdatingLocation()
        } else {
            errorMessage = "位置情報の使用が許可されていません"
        }
        #else
        errorMessage = "このプラットフォームでは位置情報を使用できません"
        #endif
    }

    #if canImport(CoreLocation)
    private func isAuthorized(_ status: CLAuthorizationStatus) -> Bool {
        #if os(iOS)
        return status == .authorizedWhenInUse || status == .authorizedAlways
        #else
        return status == .authorized || status == .authorizedAlways
        #endif
    }
    #endif

    /// 位置情報取得停止
    func stopUpdating() {
        #if canImport(CoreLocation)
        locationManager?.stopUpdatingLocation()
        #endif
        isLocating = false
    }

    /// 現在地でほ場マッチング実行
    func matchCurrentField() async {
        guard let location = currentLocation else {
            errorMessage = "位置情報が取得できていません"
            return
        }
        do {
            let result = try await apiService.matchField(lat: location.latitude, lon: location.longitude)
            matchedFieldId = result.fieldId
            matchedFieldCode = result.fieldCode
            matchedFieldName = result.fieldName
            errorMessage = nil
        } catch {
            errorMessage = "ほ場判定失敗: \(error.localizedDescription)"
            matchedFieldId = nil
            matchedFieldCode = nil
            matchedFieldName = nil
        }
    }
}

#if canImport(CoreLocation)
extension LocationService: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        let coord = location.coordinate
        Task { @MainActor in
            self.currentLocation = coord
            await self.matchCurrentField()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.errorMessage = "GPS取得エラー: \(error.localizedDescription)"
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            if self.isAuthorized(status) {
                self.isLocating = true
                self.locationManager?.startUpdatingLocation()
            }
        }
    }
}
#endif
