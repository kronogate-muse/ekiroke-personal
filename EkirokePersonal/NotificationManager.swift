import Foundation
import UserNotifications

/// ローカル通知の許可申請と送信。
enum NotificationManager {
    static func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
            if let error = error {
                print("通知の許可申請でエラー: \(error)")
            } else {
                print("通知の許可: \(granted)")
            }
        }
    }

    /// 最寄り駅の切り替わりが確定したときに呼ぶ。
    static func notifyEnteredStationArea(station: Station) {
        let content = UNMutableNotificationContent()
        content.title = "駅エリア切り替わり"
        content.body = "\(station.name)駅エリアに入りました"
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "station-change-\(UUID().uuidString)",
            content: content,
            trigger: nil // 即時配信
        )
        UNUserNotificationCenter.current().add(request) { error in
            if let error = error {
                print("通知の送信に失敗: \(error)")
            }
        }
    }
}
