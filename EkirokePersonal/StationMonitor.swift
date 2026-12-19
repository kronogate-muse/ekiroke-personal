import Foundation
import CoreLocation

/// 位置情報を常時取得し、最寄り駅の切り替わりを検知して通知する中核クラス。
///
/// 仕様（ユーザー指定）:
/// - 位置情報は約1秒間隔（~1Hz）で連続取得する。
///   desiredAccuracy = 最高精度、distanceFilter = なし、
///   pausesLocationUpdatesAutomatically = false、
///   allowsBackgroundLocationUpdates = true。
///   → 電池消費は大きいが、ユーザーが明示的に選択した仕様。
/// - 位置情報が更新されるたびに最寄り駅を再評価する。
/// - 最寄り駅が前回通知した駅と変わったら、その場で即座にローカル通知する。
///   確認待ち（ヒステリシス）のような遅延は入れない。
///   唯一の重複防止は「最寄り駅が同じ間は再通知しない」ことだけ。
final class StationMonitor: NSObject, ObservableObject {
    @Published var isMonitoring = false
    @Published var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published var currentNearest: NearbyStation?
    @Published var nearbyStations: [NearbyStation] = []
    @Published var lastLocation: CLLocation?

    let history = HistoryStore.shared

    private let locationManager = CLLocationManager()
    private let stations = StationStore.shared.stations

    /// 最後に通知した（＝現在の）最寄り駅。これと違う駅が最寄りになったら即通知する。
    private var lastReportedStationName: String?

    override init() {
        super.init()
        locationManager.delegate = self
        authorizationStatus = locationManager.authorizationStatus

        // 約1秒間隔の連続取得のための設定（ユーザー指定の仕様）
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = kCLDistanceFilterNone
        locationManager.pausesLocationUpdatesAutomatically = false
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.showsBackgroundLocationIndicator = true
        locationManager.activityType = .otherNavigation
    }

    func startMonitoring() {
        NotificationManager.requestAuthorization()
        switch locationManager.authorizationStatus {
        case .notDetermined:
            // まず WhenInUse を取り、昇格は OS のダイアログ/設定に委ねる
            locationManager.requestWhenInUseAuthorization()
            locationManager.requestAlwaysAuthorization()
        case .authorizedWhenInUse:
            locationManager.requestAlwaysAuthorization()
        default:
            break
        }
        locationManager.startUpdatingLocation()
        isMonitoring = true
    }

    func stopMonitoring() {
        locationManager.stopUpdatingLocation()
        isMonitoring = false
    }

    /// 位置情報の更新ごとに呼ばれる。最寄り駅を再評価し、
    /// 前回通知した駅と変わっていれば即座に通知する。
    private func evaluate(location: CLLocation) {
        lastLocation = location
        let lat = location.coordinate.latitude
        let lon = location.coordinate.longitude

        let results = NearestEngine.nearest(lat: lat, lon: lon, stations: stations, limit: 10)
        nearbyStations = results
        guard let nearest = results.first else { return }
        currentNearest = nearest

        if nearest.station.name != lastReportedStationName {
            let isFirstFix = (lastReportedStationName == nil)
            lastReportedStationName = nearest.station.name
            // 起動直後の最初の確定では通知せず、履歴にも残さない
            // （監視を始めた地点の駅は「切り替わり」ではないため）
            if !isFirstFix {
                NotificationManager.notifyEnteredStationArea(station: nearest.station)
                history.add(SwitchRecord(
                    stationName: nearest.station.name,
                    date: Date(),
                    latitude: lat,
                    longitude: lon
                ))
            }
        }
    }
}

extension StationMonitor: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus
        // WhenInUse が取れたら「常に」への昇格を依頼する
        // （バックグラウンド検知には authorizedAlways が必要）
        if manager.authorizationStatus == .authorizedWhenInUse && isMonitoring {
            manager.requestAlwaysAuthorization()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // distanceFilter = なし のため約1秒ごとに届く。全件ではなく最新を使う。
        guard let location = locations.last else { return }
        // 精度が極端に悪い測位（マイナス値 = 無効）は捨てる
        guard location.horizontalAccuracy >= 0 else { return }
        evaluate(location: location)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        print("位置情報の取得に失敗: \(error)")
    }
}
