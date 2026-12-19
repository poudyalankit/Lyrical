import SwiftUI
import UserNotifications

@main
struct LyricalApp: App {
    @StateObject private var store = ProjectStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .task {
                    // Retire check-ins queued by earlier builds without asking for permission.
                    let center = UNUserNotificationCenter.current()
                    let ids = await center.pendingNotificationRequests()
                        .map(\.identifier).filter { $0.hasPrefix("fitness.checkin.") }
                    if !ids.isEmpty {
                        center.removePendingNotificationRequests(withIdentifiers: ids)
                    }
                }
        }
    }
}
