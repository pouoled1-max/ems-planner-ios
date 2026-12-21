import Foundation
import UserNotifications

final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()
    private var center: UNUserNotificationCenter { .current() }
    private static let renewCategory = "RENEW"

    func setUp() {
        center.delegate = self
        let done = UNNotificationAction(identifier: "RENEWED", title: "جددت التوقيع")
        center.setNotificationCategories([UNNotificationCategory(identifier: Self.renewCategory, actions: [done], intentIdentifiers: [])])
    }
    func requestPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }
    func status() async -> UNAuthorizationStatus { await center.notificationSettings().authorizationStatus }
    func pendingCount() async -> Int { await center.pendingNotificationRequests().count }

    /// Makes the pending list match `notes`. Timer notifications are left alone.
    func apply(_ notes: [Note]) async {
        let wanted = Set(notes.map(\.id))
        let stale = await center.pendingNotificationRequests().map(\.identifier)
            .filter { !$0.hasPrefix("timer-") && !$0.hasPrefix("test-") && !wanted.contains($0) }
        center.removePendingNotificationRequests(withIdentifiers: stale)
        for n in notes { await add(n) }
    }

    private func add(_ n: Note) async {
        let trigger: UNCalendarNotificationTrigger
        switch n.when {
        case .at(let date):
            var c = Cal.g.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
            c.calendar = Cal.g
            trigger = UNCalendarNotificationTrigger(dateMatching: c, repeats: false)
        case .weekly(let weekday, let minute):
            var c = DateComponents(hour: minute / 60, minute: minute % 60, weekday: weekday)
            c.calendar = Cal.g
            trigger = UNCalendarNotificationTrigger(dateMatching: c, repeats: true)
        }
        let content = UNMutableNotificationContent()
        content.title = n.title
        content.body = n.body
        content.sound = .default
        if n.renewal { content.categoryIdentifier = Self.renewCategory }
        try? await center.add(UNNotificationRequest(identifier: n.id, content: content, trigger: trigger))
    }

    func syncTimer(_ t: StudyTimer) {
        center.removePendingNotificationRequests(withIdentifiers: ["timer-study", "timer-rest"])
        guard let end = t.endsAt else { return }
        let restEnd = t.phase == .study ? end.addingTimeInterval(t.restLength) : end
        Task {
            if t.phase == .study {
                await add(Note(id: "timer-study", title: "خلصت الدفعة", body: "خذ فاصل \(Ar.minutes(Int(t.restLength / 60))).", when: .at(end)))
            }
            await add(Note(id: "timer-rest", title: "انتهى الفاصل", body: "ابدأ الدفعة الجاية متى ما كنت جاهز.", when: .at(restEnd)))
        }
    }
    func sendTest() async {
        await add(Note(id: "test-1", title: "التنبيهات تعمل", body: DailyQuote.on(Date()), when: .at(Date().addingTimeInterval(5))))
    }

    // Without this, iOS hides notifications while the app is open.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        if response.actionIdentifier == "RENEWED" { await MainActor.run { Store.shared.confirmRenewed() } }
    }
}
