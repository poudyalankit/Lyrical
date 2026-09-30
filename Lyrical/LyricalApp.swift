import SwiftUI

@main
struct LyricalApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var store = ProjectStore()
    @StateObject private var fitnessStore = FitnessStore()
    @StateObject private var reminders = FitnessReminders()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(fitnessStore)
                .environmentObject(reminders)
                .task { await reminders.refresh(requestPermission: true) }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        Task { await reminders.refresh(requestPermission: true) }
                    }
                }
        }
    }
}
