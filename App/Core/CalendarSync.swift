import Foundation
import EventKit

/// Reads Apple Calendar. Never writes to it.
@MainActor
final class CalendarSync: ObservableObject {
    struct Event: Identifiable, Hashable {
        var id: String
        var title: String
        var start: Date
        var allDay: Bool
        var calendar: String
    }
    enum Access { case unknown, allowed, denied }

    @Published var events: [Event] = []
    @Published var access: Access = .unknown
    private let store = EKEventStore()
    private var observer: NSObjectProtocol?

    func requestAndLoad() async {
        let granted = (try? await store.requestFullAccessToEvents()) ?? false
        access = granted ? .allowed : .denied
        guard granted else { return }
        load()
        if observer == nil {
            // Stay in step when an appointment changes in Apple Calendar.
            observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.load() }
            }
        }
    }
    func load() {
        let start = Cal.startOfDay(Date())
        let predicate = store.predicateForEvents(withStart: start, end: Cal.adding(days: 60, to: start), calendars: nil)
        events = store.events(matching: predicate).sorted { $0.startDate < $1.startDate }.prefix(40).map {
            // Repeating events share one identifier, so the date is part of the id.
            Event(id: "\($0.eventIdentifier ?? $0.title ?? "")-\($0.startDate.timeIntervalSince1970)",
                  title: $0.title ?? "حدث", start: $0.startDate, allDay: $0.isAllDay, calendar: $0.calendar?.title ?? "")
        }
    }
}
