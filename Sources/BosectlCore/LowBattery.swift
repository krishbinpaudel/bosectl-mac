import BoseKit
import Foundation
import UserNotifications

/// When to warn about a low battery, like AirPods: once at 20%, once at 10%.
/// An alert isn't repeated until the level has climbed back 5 points above
/// it (a charge), so a reading that wobbles between 20 and 21 stays quiet.
public enum LowBatteryAlerts {
    public static let thresholds = [20, 10]
    static let rearmMargin = 5

    /// `alerted` is the lowest threshold already notified this discharge.
    /// Returns the threshold to notify now, if any, and the new `alerted`.
    public static func next(percent: Int, charging: Bool, alerted: Int?) -> (alert: Int?, alerted: Int?) {
        // Thresholds the level has climbed well above are armed again.
        var alerted = alerted.flatMap { lowest in
            thresholds.filter { $0 >= lowest && percent < $0 + rearmMargin }.min()
        }
        guard !charging, let crossed = thresholds.filter({ percent <= $0 }).min() else {
            return (nil, alerted)
        }
        if let previous = alerted, previous <= crossed { return (nil, alerted) }
        alerted = crossed
        return (crossed, alerted)
    }
}

/// Posts the low-battery notification.
@MainActor public protocol BatteryNotifier: AnyObject {
    func post(title: String, body: String) async
}

/// Notification Center. Asks for permission the first time it's needed.
@MainActor public final class SystemBatteryNotifier: BatteryNotifier {
    public init() {}

    public func post(title: String, body: String) async {
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        // One at a time: the 10% alert replaces the 20% one.
        let request = UNNotificationRequest(identifier: "lowBattery", content: content, trigger: nil)
        try? await center.add(request)
    }
}
