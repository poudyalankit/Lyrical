import Foundation
import Combine
import UserNotifications

@MainActor
final class FitnessReminders: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    @Published private(set) var enabled = UserDefaults.standard.object(forKey: "fitnessReminders.enabled") as? Bool ?? true
    @Published private(set) var isUpdating = false
    @Published private(set) var denied = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var navigationRequest: UUID?

    private let center = UNUserNotificationCenter.current()
    private let prefix = FitnessReminderSchedule.prefix

    override init() {
        super.init()
        center.delegate = self
    }

    func setEnabled(_ value: Bool) async {
        guard !isUpdating else { return }
        enabled = value
        UserDefaults.standard.set(value, forKey: "fitnessReminders.enabled")
        await refresh(requestPermission: value)
    }

    func refresh(requestPermission: Bool = false) async {
        guard !isUpdating else { return }
        isUpdating = true
        defer { isUpdating = false }
        errorMessage = nil

        var settings = await center.notificationSettings()
        if enabled && requestPermission && settings.authorizationStatus == .notDetermined {
            do {
                _ = try await center.requestAuthorization(options: [.alert, .sound])
                settings = await center.notificationSettings()
            } catch {
                errorMessage = error.localizedDescription
                return
            }
        }
        denied = settings.authorizationStatus == .denied
        let pending = await center.pendingNotificationRequests()
        let ownRequests = pending.filter { $0.identifier.hasPrefix(prefix) }
        guard enabled else {
            center.removePendingNotificationRequests(withIdentifiers: ownRequests.map(\.identifier))
            return
        }
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }

        let calendar = Calendar.current
        let existing = Set(ownRequests.map(\.identifier))
        let defaults = UserDefaults.standard
        let savedTimes = defaults.dictionary(forKey: "fitnessReminders.times") as? [String: Int] ?? [:]
        let schedule = FitnessReminderSchedule(now: Date(), calendar: calendar, savedTimes: savedTimes)
        let requests = schedule.upcoming.map { item in
            let content = UNMutableNotificationContent()
            content.title = "Fitness check-in"
            content.body = "Had anything to eat or finished a workout? Take a moment to log it."
            content.sound = .default
            content.threadIdentifier = "fitness-checkin"
            let trigger = UNCalendarNotificationTrigger(
                dateMatching: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: item.date),
                repeats: false
            )
            return UNNotificationRequest(identifier: item.id, content: content, trigger: trigger)
        }
        defaults.set(schedule.times, forKey: "fitnessReminders.times")
        let planned = Set(requests.map(\.identifier))
        center.removePendingNotificationRequests(withIdentifiers: ownRequests.map(\.identifier).filter { !planned.contains($0) })
        let available = max(0, 64 - pending.filter { !$0.identifier.hasPrefix(prefix) }.count)
        do {
            for request in requests.prefix(available) where !existing.contains(request.identifier) {
                try await center.add(request)
            }
        } catch {
            errorMessage = "Could not schedule all reminders: \(error.localizedDescription)"
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard response.notification.request.identifier.hasPrefix(FitnessReminderSchedule.prefix) else { return }
        await MainActor.run { navigationRequest = UUID() }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

struct FitnessReminderSchedule {
    static let prefix = "fitness.checkin."
    var times: [String: Int] = [:]
    var upcoming: [(id: String, date: Date)] = []

    init(now: Date, calendar: Calendar, savedTimes: [String: Int]) {
        let today = calendar.startOfDay(for: now)
        let windows = [720..<840, 1020..<1200, 1260..<1440]
        // Keep delivered slots too, so reopening cannot repeat today's reminder.
        // Twenty days leave room below iOS's pending-notification limit.
        for dayOffset in 0..<20 {
            guard let day = calendar.date(byAdding: .day, value: dayOffset, to: today) else { continue }
            let components = calendar.dateComponents([.year, .month, .day], from: day)
            for (slot, window) in windows.enumerated() {
                let id = "\(Self.prefix)\(components.year!)-\(components.month!)-\(components.day!).\(slot)"
                let minute = savedTimes[id].flatMap { window.contains($0) ? $0 : nil } ?? Int.random(in: window)
                times[id] = minute
                guard let date = calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day), date > now else { continue }
                upcoming.append((id, date))
            }
        }
    }
}
