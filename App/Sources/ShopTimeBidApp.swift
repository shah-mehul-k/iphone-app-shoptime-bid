import SwiftUI
import UserNotifications
import ShopTimeBidKit

@main
struct ShopTimeBidApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel.makeDefault()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .tint(Theme.accent)
                .onOpenURL { url in model.handle(url: url) }
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    if let url = activity.webpageURL { model.handle(url: url) }
                }
                .onReceive(NotificationCenter.default.publisher(for: .openDeepLink)) { note in
                    if let url = note.object as? URL { model.handle(url: url) }
                }
                .task { await model.restoreSession() }
        }
    }
}

extension Notification.Name {
    static let openDeepLink = Notification.Name("ShopTimeBid.openDeepLink")
}

/// Handles taps on local reminder notifications.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        if let link = response.notification.request.content.userInfo["link"] as? String, let url = URL(string: link) {
            await MainActor.run { NotificationCenter.default.post(name: .openDeepLink, object: url) }
        }
    }
}
