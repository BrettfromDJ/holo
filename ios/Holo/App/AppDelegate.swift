import Supabase
import SwiftUI
import UIKit
import UserNotifications

/// Push notifications: registers the phone with Apple, saves its token to your account
/// (so the server can send price alerts), and opens the right card when you tap one.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        Task { await PushRegistration.save(token: token) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        print("Push registration failed: \(error.localizedDescription)")
    }

    /// Show alerts even while the app is open.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    /// Tapping a notification: a card's (price alert, big move) opens that card; the weekly
    /// recap opens the recap; a nearly finished set opens Master Sets; a milestone opens Overview.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        await MainActor.run {
            if let id = info["productId"] as? String {
                Router.shared.product = id
            } else if info["recap"] != nil {
                Router.shared.tabRequest = "collection-summary"
                Router.shared.recapRequest += 1
            } else if info["masterSet"] != nil {
                Router.shared.tabRequest = "collection-summary"
                Router.shared.openMasterSets = true
            } else {
                Router.shared.tabRequest = "collection-summary"
            }
        }
    }
}

/// Where a tapped notification wants to go.
@Observable
final class Router {
    static let shared = Router()
    /// A card held down anywhere: its quick actions (MainTabView shows them in a small sheet).
    var quickCard: Product?
    /// A card to open (from a tapped notification).
    var product: String?
    /// The card page opened by `product` goes straight to its Add to collection form (the hold
    /// menu's Add to collection).
    var addOnOpen = false
    /// A tab another screen asked to switch to ("collection").
    var tabRequest: String?
    /// The last tab-bar tap ("home", "collection", "explore", "deal") and a counter so tapping
    /// the same tab again still registers. Each tab goes back to its top (see TabTopReset).
    var tabTap = TabTap(name: "", count: 0)
    /// Hides the tab bar while a page shows its own bar in its place (Collection's select mode).
    var tabBarHidden = false
    /// A search box's scan icon asking for the scanner; the root opens it, like the + button does.
    var scanRequest = 0
    /// Another screen asked for the add search; the root opens it.
    var searchRequest = 0
    /// The Deal page's deal bar sits in the tab bar's place (a deal with items, until "Show tabs").
    /// Only hides the tab bar while the Deal tab is the one showing.
    var dealDocked = false
    /// The category the Collection tab should show (from Home's "View sealed" and friends).
    var collectionCategory: HoldingCategory?
    /// Something just added to the collection, for the "pack pull" reveal.
    var pull: PullEvent?
    /// Another screen (Home's "Add to Collection") asked for the add menu.
    var addMenu = false
    /// A card you own, tapped anywhere: opens Your copy (MainTabView shows it).
    var holding: HoldingIdentity?
    /// The last change that can be undone for a few seconds (a delete, a sale).
    var undo: UndoItem?
    /// A tapped notification asking for the weekly recap (Overview opens it).
    var recapRequest = 0
    /// A tapped notification asking for Master Sets: Summary opens it (and clears this).
    var openMasterSets = false
}

/// Something that can be undone: what happened, and how to put it back.
struct UndoItem: Identifiable {
    let id = UUID()
    var message: String
    /// Nil: just a confirmation (a check mark, no Undo), e.g. "Added to your watchlist".
    var action: (@MainActor () async -> Void)? = nil
}

/// A purchase just saved: what it was, how many, and the collection's value just before.
struct PullEvent: Identifiable, Equatable {
    var id = UUID()
    var product: Product
    var quantity: Double
    var before: Double
    /// The copy added, when it's a slab: the reveal shows it in its slab.
    var identity: HoldingIdentity? = nil
    /// Pulled from a pack (not bought): the reveal celebrates the pull.
    var pulled = false
}

enum PushRegistration {
    /// Ask for permission (once) and register with Apple; the token arrives in the AppDelegate.
    @MainActor
    static func enable() async {
        guard await Notifications.requestPermission() else { return }
        UIApplication.shared.registerForRemoteNotifications()
        await Notifications.scheduleWeeklyRecap()
    }

    /// Re-register on launch when permission was already given, so a changed token is saved.
    @MainActor
    static func refreshIfAllowed() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        if settings.authorizationStatus == .authorized {
            UIApplication.shared.registerForRemoteNotifications()
            await Notifications.scheduleWeeklyRecap()
        }
    }

    struct Row: Codable {
        var token: String
        var user_id: String
        var environment: String
        var updated_at: String
    }

    static func save(token: String) async {
        let client = Backend.shared.supabase
        guard let user = try? await client.auth.session.user else { return }
        // Builds run from Xcode talk to Apple's sandbox; TestFlight and the App Store use production.
        #if DEBUG
        let environment = "sandbox"
        #else
        let environment = "production"
        #endif
        let row = Row(token: token, user_id: user.id.uuidString.lowercased(), environment: environment, updated_at: ISO8601DateFormatter().string(from: Date()))
        do {
            try await client.from("device_tokens").upsert(row).execute()
        } catch {
            print("Couldn't save push token: \(error.localizedDescription)")
        }
    }
}

struct TabTap: Equatable {
    var name: String
    var count: Int
}
