import UIKit
import UserNotifications

/// Thin `UIApplicationDelegate` shim, wired in via `@UIApplicationDelegateAdaptor`
/// in `StevarisApp` -- SwiftUI's own lifecycle has no equivalent for the two
/// APNs registration callbacks below, so this is the minimum UIKit surface
/// area needed. All actual logic lives in `PushManager`; this file only
/// relays.
///
/// Also the notification-center delegate. Without it, tapping a charging
/// alert only foregrounds the app onto whatever screen was already showing
/// (often the pre-charge quote). The delegate has to be set before launch
/// finishes or a tap that cold-starts the app is dropped.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // A banner while the app is open is not a navigation. Only the tap
        // (`didReceive`) opens the session.
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let request = SessionLink.parse(userInfo: response.notification.request.content.userInfo)
        if let request {
            Task { @MainActor in
                PushManager.shared.sessionOpenRequest = request
            }
        }
        completionHandler()
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        Task { @MainActor in
            PushManager.shared.didRegister(deviceToken: deviceToken)
        }
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        Task { @MainActor in
            PushManager.shared.didFailToRegister(error: error)
        }
    }
}
