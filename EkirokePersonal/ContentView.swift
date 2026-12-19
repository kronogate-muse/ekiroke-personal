import SwiftUI
import CoreLocation

struct ContentView: View {
    @StateObject private var monitor = StationMonitor()
    @ObservedObject private var history = HistoryStore.shared

    var body: some View {
        NavigationStack {
            List {
                monitoringSection
                nearestSection
                nearbySection
                historySection
            }
            .navigationTitle("駅ろけ（個人用）")
        }
    }

    // MARK: - 監視ON/OFF

    private var monitoringSection: some View {
        Section {
            Toggle("駅境界の監視", isOn: Binding(
                get: { monitor.isMonitoring },
                set: { newValue in
                    if newValue {
                        monitor.startMonitoring()
                    } else {
                        monitor.stopMonitoring()
                    }
                }
            ))
            if monitor.authorizationStatus != .authorizedAlways {
                Text(authorizationHint)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Text("監視中は約1秒ごとに位置情報を取得します（電池消費が大きくなります）。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } header: {
            Text("監視")
        }
    }

    private var authorizationHint: String {
        switch monitor.authorizationStatus {
        case .notDetermined:
            return "位置情報の許可が必要です。"
        case .authorizedWhenInUse:
            return "アプリを閉じても通知するには、設定アプリで位置情報を「常に」にしてください。"
        case .denied, .restricted:
            return "位置情報が許可されていません。設定アプリから許可してください。"
        default:
            return ""
        }
    }

    // MARK: - 現在の最寄り駅

    private var nearestSection: some View {
        Section {
            if let nearest = monitor.currentNearest {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(nearest.station.name)駅")
                        .font(.title2)
                        .bold()
                    Text(distanceText(nearest.distanceMeters))
                        .foregroundStyle(.secondary)
                    if let line = nearest.station.line {
                        Text(line)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Text(monitor.isMonitoring ? "位置情報を取得中…" : "監視を開始すると最寄り駅が表示されます")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("現在の最寄り駅")
        }
    }

    // MARK: - 周辺駅

    private var nearbySection: some View {
        Section {
            if monitor.nearbyStations.isEmpty {
                Text("—")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(monitor.nearbyStations) { item in
                    HStack {
                        Text("\(item.station.name)駅")
                        Spacer()
                        Text(distanceText(item.distanceMeters))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("周辺の駅（近い順）")
        }
    }

    // MARK: - 履歴

    private var historySection: some View {
        Section {
            if history.records.isEmpty {
                Text("まだ切り替わり記録がありません")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(history.records) { record in
                    HStack {
                        Text("\(record.stationName)駅")
                        Spacer()
                        Text(record.date, format: .dateTime.month().day().hour().minute().second())
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Button("履歴を消去", role: .destructive) {
                    history.clear()
                }
            }
        } header: {
            Text("切り替わり履歴")
        }
    }

    private func distanceText(_ meters: Double) -> String {
        if meters < 1000 {
            return String(format: "%.0f m", meters)
        } else {
            return String(format: "%.2f km", meters / 1000)
        }
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
    }
}
