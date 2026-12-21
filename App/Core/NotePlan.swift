import Foundation

struct Note: Equatable {
    enum When: Equatable {
        case at(Date)
        case weekly(weekday: Int, minute: Int)
    }
    var id: String
    var title: String
    var body: String
    var when: When
    var renewal = false
    var date: Date? { if case .at(let d) = when { return d }; return nil }
}

/// Decides which notifications should exist. Pure, so it can be tested.
enum NotePlan {
    /// iOS keeps at most 64 pending notifications per app. A few are left for the study timer.
    static let limit = 60

    static func make(_ data: PlannerData, expiry: Date?, now: Date) -> [Note] {
        let s = data.settings
        let fixed = (s.renewalReminder ? renewal(expiry, s, now) : []) + (s.lectureReminders ? lectures(data.lectures) : [])
        let room = limit - fixed.count
        var quotes = s.quoteNotification ? self.quotes(s, now) : []
        let exams = Array(deadlines(data.deadlines, s, now).prefix(max(0, room - min(5, quotes.count))))
        quotes = Array(quotes.prefix(max(0, room - exams.count)))
        return fixed + exams + quotes
    }

    static func deadlines(_ list: [Deadline], _ s: AppSettings, _ now: Date) -> [Note] {
        guard s.examReminders else { return [] }
        var out: [Note] = []
        for d in list where d.date > now {
            let when = Fmt.dayTime(d.date)
            let body = d.detail.isEmpty ? when : "\(when) — \(d.detail)"
            func add(_ key: String, _ title: String, _ date: Date) {
                if date > now && date < d.date { out.append(Note(id: "dl-\(key)-\(d.id)", title: title, body: body, when: .at(date))) }
            }
            let steps = d.kind == .exam ? [(7, "بعد 7 أيام"), (3, "بعد 3 أيام"), (1, "بكره")] : [(1, "بكره")]
            for (n, text) in steps {
                add("\(n)d", "\(text): \(d.title)", Cal.at(minuteOfDay: s.reminderMinute, on: Cal.adding(days: -n, to: d.date)))
            }
            if d.kind == .exam {
                // For an exam right after dawn, come 90 minutes before it instead of too late.
                let morning = min(Cal.at(minuteOfDay: s.morningMinute, on: d.date), d.date.addingTimeInterval(-90 * 60))
                add("morning", "اليوم: \(d.title)", morning)
            }
            add("hour", "بعد ساعة: \(d.title)", d.date.addingTimeInterval(-3600))
        }
        return out.sorted { $0.date! < $1.date! }
    }

    /// Weekly repeats, so they keep coming without opening the app (v1 sent each one once).
    static func lectures(_ list: [Lecture]) -> [Note] {
        list.sorted { ($0.weekday, $0.startMinutes) < ($1.weekday, $1.startMinutes) }.prefix(35).map { l in
            var minute = l.startMinutes - 15, day = l.weekday
            if minute < 0 { minute += 1440; day = day == 1 ? 7 : day - 1 }
            return Note(id: "lec-\(l.id)", title: "محاضرة \(l.subject) بعد 15 دقيقة",
                        body: l.room.isEmpty ? l.startText : "قاعة \(l.room) — \(l.startText)",
                        when: .weekly(weekday: day, minute: minute))
        }
    }

    static func quotes(_ s: AppSettings, _ now: Date) -> [Note] {
        (0..<15).map { Cal.at(minuteOfDay: s.quoteMinute, on: Cal.adding(days: $0, to: now)) }
            .filter { $0 > now }.prefix(14)
            .map { Note(id: "quote-\(Fmt.stamp.string(from: $0))", title: "عبارة اليوم", body: DailyQuote.on($0), when: .at($0)) }
    }

    static func renewal(_ expiry: Date?, _ s: AppSettings, _ now: Date) -> [Note] {
        guard let expiry else { return [] }
        let title = "جدّد توقيع EMSPlanner"
        if expiry <= now {
            // Opened after the known date, so it was renewed but we were not told when.
            // The next reminder time, today included. Always using tomorrow would push it back on every open.
            let today = Cal.at(minuteOfDay: s.reminderMinute, on: now)
            let next = today > now ? today : Cal.at(minuteOfDay: s.reminderMinute, on: Cal.adding(days: 1, to: now))
            return [Note(id: "renew-ask", title: title, body: "افتح SideStore واضغط Refresh، ثم أكّد التجديد هنا.",
                         when: .at(next), renewal: true)]
        }
        let body = "ينتهي التوقيع \(Fmt.dayTime(expiry)). افتح SideStore واضغط Refresh."
        var times = [2, 1].map { Cal.at(minuteOfDay: s.reminderMinute, on: Cal.adding(days: -$0, to: expiry)) }
        times.append(expiry.addingTimeInterval(-3 * 3600))
        return times.enumerated().filter { $0.element > now && $0.element < expiry }
            .map { Note(id: "renew-\($0.offset)", title: title, body: body, when: .at($0.element), renewal: true) }
    }
}

/// When the 7-day signature ends.
enum Signing {
    /// The profile inside the app gives the date of the last full install. A SideStore refresh may
    /// not rewrite that file, so a renewal the user confirms counts too, and the later date wins.
    static func expiry(profile: Date?, renewedAt: Date?) -> Date? {
        [profile, renewedAt?.addingTimeInterval(7 * 86400)].compactMap { $0 }.max()
    }
}
