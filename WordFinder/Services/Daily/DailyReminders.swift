import Foundation
import UserNotifications

/// One local notification to schedule.
struct PlannedReminder: Equatable, Sendable {
    enum Kind: String, Sendable {
        /// "Daily is ready": every morning.
        case ready = "daily.ready"
        /// "Keep your N-day streak": the evening of the next day that isn't played yet.
        case streak = "daily.streak"
    }

    let kind: Kind
    /// Hour and minute (repeating) or a full date (one-off).
    let components: DateComponents
    let repeats: Bool
    let title: String
    let body: String
}

/// What to schedule (local notifications only). Pure, so tests can check it.
enum DailyReminderPlan {
    /// "Daily is ready" at 9:00 every day.
    static let readyHour = 9
    /// "Keep your streak" at 20:00.
    static let streakHour = 20

    static func make(now: Date, calendar: Calendar, isTodayDone: Bool, streak: Int) -> [PlannedReminder] {
        var plan = [PlannedReminder(kind: .ready, components: DateComponents(hour: readyHour, minute: 0), repeats: true,
                                    title: L10n.dailyReminderReadyTitle, body: L10n.dailyReminderReadyBody)]
        guard streak > 0 else { return plan }
        let day = calendar.startOfDay(for: now)
        let target = isTodayDone ? (calendar.date(byAdding: .day, value: 1, to: day) ?? day) : day
        guard let fire = calendar.date(bySettingHour: streakHour, minute: 0, second: 0, of: target), fire > now else {
            return plan
        }
        plan.append(PlannedReminder(kind: .streak,
                                    components: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire),
                                    repeats: false,
                                    title: L10n.dailyReminderStreakTitle(streak), body: L10n.dailyReminderStreakBody))
        return plan
    }
}

enum ReminderAuthorization: Sendable {
    case notDetermined, denied, authorized
}

/// The system notification center (`UNUserNotificationCenter` in the app, a fake in tests).
protocol ReminderScheduling: AnyObject {
    func authorizationStatus() async -> ReminderAuthorization
    func requestAuthorization() async -> Bool
    /// Removes the daily reminders and schedules `plan` instead.
    func replace(with plan: [PlannedReminder]) async
}

final class SystemReminderScheduler: ReminderScheduling {
    private var center: UNUserNotificationCenter { .current() }

    func authorizationStatus() async -> ReminderAuthorization {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: .notDetermined
        case .denied: .denied
        default: .authorized
        }
    }

    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    func replace(with plan: [PlannedReminder]) async {
        let ids = [PlannedReminder.Kind.ready, .streak].map(\.rawValue)
        center.removePendingNotificationRequests(withIdentifiers: ids)
        for reminder in plan {
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = reminder.body
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(dateMatching: reminder.components, repeats: reminder.repeats)
            try? await center.add(UNNotificationRequest(identifier: reminder.kind.rawValue, content: content, trigger: trigger))
        }
    }
}
