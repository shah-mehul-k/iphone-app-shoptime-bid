import Foundation
import UserNotifications
import ShopTimeBidKit

/// Schedules on-device reminders before an offer clock ends. No server or push certificate needed.
final class ReminderScheduler {
    static let leadTime: TimeInterval = 5 * 60
    private let enabled: Bool
    private var center: UNUserNotificationCenter? { enabled ? .current() : nil }

    init(enabled: Bool) { self.enabled = enabled }

    enum Outcome: Equatable { case scheduled(Date), denied, tooLate }

    /// Asks for permission the first time it's needed (not at launch, per Apple's guidance).
    func requestPermission() async -> Bool {
        guard let center else { return true }
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        case .denied: return false
        default: return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        }
    }

    /// Reminds the shopper `leadTime` before `endsAt`, or after `fallback` when the end time is unknown.
    func schedule(product: Product, endsAt: Date?, fallback: TimeInterval = 3600, now: Date = Date()) async -> Outcome {
        guard await requestPermission() else { return .denied }
        let fireDate: Date
        let body: String
        if let endsAt {
            let target = endsAt.addingTimeInterval(-Self.leadTime)
            guard target > now.addingTimeInterval(5) else { return .tooLate }
            fireDate = target
            body = "About 5 minutes left on \(product.displayTitle). Make your final offer."
        } else {
            fireDate = now.addingTimeInterval(fallback)
            body = "Check back on \(product.displayTitle) before the clock runs out."
        }
        let content = UNMutableNotificationContent()
        content.title = "Offer clock reminder"
        content.body = body
        content.sound = .default
        content.userInfo = ["link": "shoptimebid://item/\(product.itemId)"]
        content.threadIdentifier = "reminders"
        let interval = max(1, fireDate.timeIntervalSince(now))
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        let request = UNNotificationRequest(identifier: identifier(product.itemId), content: content, trigger: trigger)
        try? await center?.add(request)
        return .scheduled(fireDate)
    }

    func cancel(itemId: String) {
        center?.removePendingNotificationRequests(withIdentifiers: [identifier(itemId)])
    }

    private func identifier(_ itemId: String) -> String { "reminder.\(itemId)" }
}
