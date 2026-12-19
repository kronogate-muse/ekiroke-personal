import Foundation

/// 最寄り駅が切り替わった記録1件。
struct SwitchRecord: Codable, Identifiable {
    var id: Date { date }
    let stationName: String
    let date: Date
    let latitude: Double
    let longitude: Double
}

/// 切り替わり履歴を Documents/history.json に保存する。
/// StationMonitor と ContentView の両方から使うため共有インスタンスを持つ。
final class HistoryStore: ObservableObject {
    static let shared = HistoryStore()

    @Published private(set) var records: [SwitchRecord] = []

    private let maxRecords = 1000

    private var fileURL: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("history.json")
    }

    init() {
        load()
    }

    func add(_ record: SwitchRecord) {
        records.insert(record, at: 0)
        if records.count > maxRecords {
            records = Array(records.prefix(maxRecords))
        }
        save()
    }

    func clear() {
        records = []
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([SwitchRecord].self, from: data) else {
            records = []
            return
        }
        records = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(records) else { return }
        try? data.write(to: fileURL, options: [.atomic])
    }
}
