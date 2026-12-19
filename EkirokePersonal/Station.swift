import Foundation

/// 1駅分のデータ。stations.json の1要素に対応する。
/// 乗り換え駅は駅データ生成時に駅名単位で1点に集約済み（駅メモ式のグループ化）。
struct Station: Codable, Identifiable, Equatable {
    // 同名の別駅（例：他県の同名駅）もあるため、座標込みで一意にする
    var id: String { "\(name)-\(lat)-\(lon)" }
    let name: String
    /// 代表路線名（複数路線がある場合は最初に見つかった路線）
    let line: String?
    /// 代表事業者名
    let company: String?
    let lat: Double
    let lon: Double
}

/// stations.json をバンドルから読み込む。
final class StationStore {
    static let shared = StationStore()

    private(set) var stations: [Station] = []

    private init() {
        load()
    }

    private func load() {
        guard let url = Bundle.main.url(forResource: "stations", withExtension: "json") else {
            assertionFailure("stations.json がバンドルに見つかりません")
            stations = []
            return
        }
        do {
            let data = try Data(contentsOf: url)
            stations = try JSONDecoder().decode([Station].self, from: data)
        } catch {
            assertionFailure("stations.json の読み込みに失敗: \(error)")
            stations = []
        }
    }
}

/// 駅メモの「簡易」計算に合わせた、緯度経度だけの平面（2次元）距離計算。
/// 高度（3次元）は使わない。厳密な測地線計算も使わない。
/// 等距円筒図法（equirectangular approximation）による近似で、
/// 駅同士の距離はせいぜい数kmなので実用上十分な精度になる。
enum PlanarDistance {
    /// 地球半径 (m)
    static let earthRadius: Double = 6_371_000

    static func meters(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let dLat = (lat2 - lat1) * .pi / 180.0
        let dLon = (lon2 - lon1) * .pi / 180.0
        let meanLat = (lat1 + lat2) / 2.0 * .pi / 180.0
        let x = dLon * cos(meanLat)
        let y = dLat
        return sqrt(x * x + y * y) * earthRadius
    }

    static func meters(fromLat lat: Double, lon: Double, to station: Station) -> Double {
        meters(lat1: lat, lon1: lon, lat2: station.lat, lon2: station.lon)
    }
}

struct NearbyStation: Identifiable {
    var id: String { station.id }
    let station: Station
    let distanceMeters: Double
}

/// 最寄り駅エンジン。全駅に対して平面距離を計算し、近い順に返す。
/// 全駅でも約1万件なので、更新のたびに総当たりしても問題ない軽さ。
/// ただし無駄を減らすため、緯度差での大まかな事前フィルタを入れている。
enum NearestEngine {
    static func nearest(lat: Double, lon: Double, stations: [Station], limit: Int = 10) -> [NearbyStation] {
        // 緯度0.5度（約55km）以内の候補に絞ってから精密計算する
        let candidates = stations.filter { abs($0.lat - lat) < 0.5 && abs($0.lon - lon) < 0.7 }
        let pool = candidates.isEmpty ? stations : candidates
        let results = pool.map { station in
            NearbyStation(station: station, distanceMeters: PlanarDistance.meters(fromLat: lat, lon: lon, to: station))
        }
        return Array(results.sorted { $0.distanceMeters < $1.distanceMeters }.prefix(limit))
    }
}
