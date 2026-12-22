import Foundation

// Every type decodes field by field with a default, so adding a field in a later
// version can never make older saved data unreadable (that was the main risk in v1).

extension KeyedDecodingContainer {
    func value<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        ((try? decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
    }
    func optional<T: Decodable>(_ key: Key) -> T? {
        (try? decodeIfPresent(T.self, forKey: key)) ?? nil
    }
    /// Decodes a list item by item. A damaged item is skipped and counted, not fatal.
    func list<T: Decodable>(_ key: Key, _ decoder: Decoder) -> [T] {
        guard contains(key), (try? decodeNil(forKey: key)) != true else { return [] }
        let counter = decoder.userInfo[DropCounter.key] as? DropCounter
        guard let l = try? decode(LossyList<T>.self, forKey: key) else { counter?.count += 1; return [] }
        counter?.count += l.dropped
        return l.items
    }
}

/// Counts unreadable items at any depth, so the original file is kept when something was skipped.
final class DropCounter {
    static let key = CodingUserInfoKey(rawValue: "dropCounter")!
    var count = 0
}

struct LossyList<T: Decodable>: Decodable {
    var items: [T] = []
    var dropped = 0
    private struct Skip: Decodable { init(from decoder: Decoder) throws {} }
    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        while !c.isAtEnd {
            if let v = try? c.decode(T.self) { items.append(v) } else { _ = try c.decode(Skip.self); dropped += 1 }
        }
    }
}

// MARK: - Countdowns

struct Chapter: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String
    var batches = 2             // study batches needed for this chapter
    var doneDates: [Date] = []  // one entry per finished batch

    init(title: String, batches: Int = 2, doneDates: [Date] = []) {
        self.title = title; self.batches = batches; self.doneDates = doneDates
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, UUID())
        title = try c.decode(String.self, forKey: .title)
        batches = max(1, c.value(.batches, 2))
        doneDates = c.value(.doneDates, [])
    }
    var remaining: Int { max(0, batches - doneDates.count) }
    var isDone: Bool { remaining == 0 }
}

struct Deadline: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String
    var date: Date
    var detail: String = ""
    var kind: Kind = .exam
    // v2
    var startDate: Date?
    var priority: Priority = .normal
    var courseID: UUID?
    var chapters: [Chapter] = []
    var reviewDay = true

    enum Kind: String, Codable, CaseIterable {
        case exam = "اختبار"
        case project = "مشروع"
        case shift = "مناوبة"
        case appointment = "موعد"
        case other = "أخرى"
    }
    enum Priority: Int, Codable, CaseIterable {
        case high = 2, normal = 1, low = 0
        var name: String { self == .high ? "عالية" : self == .normal ? "عادية" : "منخفضة" }
    }

    init(id: UUID = UUID(), title: String, date: Date, detail: String = "", kind: Kind = .exam,
         startDate: Date? = nil, priority: Priority = .normal, courseID: UUID? = nil,
         chapters: [Chapter] = [], reviewDay: Bool = true) {
        self.id = id; self.title = title; self.date = date; self.detail = detail; self.kind = kind
        self.startDate = startDate; self.priority = priority; self.courseID = courseID
        self.chapters = chapters; self.reviewDay = reviewDay
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, UUID())
        title = try c.decode(String.self, forKey: .title)
        date = try c.decode(Date.self, forKey: .date)
        detail = c.value(.detail, "")
        kind = c.value(.kind, .other)
        startDate = c.optional(.startDate)
        priority = c.value(.priority, .normal)
        courseID = c.optional(.courseID)
        chapters = c.list(.chapters, decoder)
        reviewDay = c.value(.reviewDay, true)
    }

    /// "EMS 311 — خطط الطوارئ" -> "EMS 311"
    var shortTitle: String {
        for sep in [" — ", " – ", " - "] {
            if let first = title.components(separatedBy: sep).first, first != title, !first.isEmpty { return first }
        }
        return title
    }
    /// Without a start date the bar covers the last 30 days, as in v1.
    var effectiveStart: Date {
        let s = startDate ?? date.addingTimeInterval(-30 * 86400)
        return s < date ? s : date.addingTimeInterval(-86400)
    }
    func progress(at now: Date) -> Double {
        let total = date.timeIntervalSince(effectiveStart)
        return max(0, min(1, now.timeIntervalSince(effectiveStart) / total))
    }
}

extension Array where Element == Deadline {
    func upcoming(at now: Date) -> [Deadline] {
        filter { $0.date > now }.sorted { ($0.date, $1.priority.rawValue) < ($1.date, $0.priority.rawValue) }
    }
}

// MARK: - Lectures

struct Lecture: Identifiable, Codable, Hashable {
    var id = UUID()
    var subject: String
    var weekday: Int          // 1 = الأحد ... 7 = السبت
    var startMinutes: Int     // دقائق من منتصف الليل
    var endMinutes: Int
    var room: String = ""

    init(id: UUID = UUID(), subject: String, weekday: Int, startMinutes: Int, endMinutes: Int, room: String = "") {
        self.id = id; self.subject = subject; self.weekday = weekday
        self.startMinutes = startMinutes; self.endMinutes = endMinutes; self.room = room
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, UUID())
        subject = try c.decode(String.self, forKey: .subject)
        weekday = max(1, min(7, try c.decode(Int.self, forKey: .weekday)))
        startMinutes = max(0, min(1439, try c.decode(Int.self, forKey: .startMinutes)))
        endMinutes = c.value(.endMinutes, startMinutes + 60)
        room = c.value(.room, "")
    }

    var startText: String { Self.timeText(startMinutes) }
    var endText: String { Self.timeText(endMinutes) }
    static func timeText(_ m: Int) -> String {
        let h = m / 60, min = m % 60
        let h12 = h % 12 == 0 ? 12 : h % 12
        return "\(h12):" + (min < 10 ? "0\(min)" : "\(min)") + (h < 12 ? " ص" : " م")
    }
    static let weekdayNames = ["الأحد", "الاثنين", "الثلاثاء", "الأربعاء", "الخميس", "الجمعة", "السبت"]
    var weekdayName: String { Self.weekdayNames[max(0, min(6, weekday - 1))] }

    func nextOccurrence(from now: Date = Date()) -> Date {
        let today = Cal.startOfDay(now)
        for offset in 0...7 {
            let day = Cal.adding(days: offset, to: today)
            guard Cal.g.component(.weekday, from: day) == weekday else { continue }
            let start = Cal.at(minuteOfDay: startMinutes, on: day)
            if start > now { return start }
        }
        return now
    }
}

// MARK: - Grades

struct GradeItem: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String
    var score: Double
    var outOf: Double
    var date = Date()
    init(title: String, score: Double, outOf: Double, date: Date = Date()) {
        self.title = title; self.score = score; self.outOf = outOf; self.date = date
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, UUID())
        title = c.value(.title, "")
        score = try c.decode(Double.self, forKey: .score)
        outOf = try c.decode(Double.self, forKey: .outOf)
        date = c.value(.date, Date())
    }
}

/// KSU 5-point scale.
enum Letter: String, Codable, CaseIterable {
    case aPlus = "A+", a = "A", bPlus = "B+", b = "B", cPlus = "C+", c = "C", dPlus = "D+", d = "D", f = "F"
    var points: Double {
        switch self {
        case .aPlus: return 5
        case .a: return 4.75
        case .bPlus: return 4.5
        case .b: return 4
        case .cPlus: return 3.5
        case .c: return 3
        case .dPlus: return 2.5
        case .d: return 2
        case .f: return 1
        }
    }
    var minPercent: Double {
        switch self {
        case .aPlus: return 95
        case .a: return 90
        case .bPlus: return 85
        case .b: return 80
        case .cPlus: return 75
        case .c: return 70
        case .dPlus: return 65
        case .d: return 60
        case .f: return 0
        }
    }
    static func from(percent: Double) -> Letter { allCases.first { percent >= $0.minPercent } ?? .f }
}

struct Course: Identifiable, Codable, Hashable {
    var id = UUID()
    var code: String
    var name: String = ""
    var hours: Double?          // credit hours, entered by the user
    var items: [GradeItem] = []
    var finalLetter: Letter?    // once the official grade is posted

    init(id: UUID = UUID(), code: String, name: String = "", hours: Double? = nil, items: [GradeItem] = [], finalLetter: Letter? = nil) {
        self.id = id; self.code = code; self.name = name; self.hours = hours; self.items = items; self.finalLetter = finalLetter
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, UUID())
        code = try c.decode(String.self, forKey: .code)
        name = c.value(.name, "")
        hours = c.optional(.hours)
        items = c.list(.items, decoder)
        finalLetter = c.optional(.finalLetter)
    }
    var earned: Double { items.reduce(0) { $0 + $1.score } }
    var possible: Double { items.reduce(0) { $0 + $1.outOf } }
    var percent: Double? { possible > 0 ? earned / possible * 100 : nil }
    var letter: Letter? { finalLetter ?? percent.map(Letter.from(percent:)) }

    /// Best letter still reachable, and the marks needed for it, if the course is out of 100.
    var target: (letter: Letter, needed: Double, left: Double)? {
        let left = 100 - possible
        guard finalLetter == nil, possible > 0, left > 0.01 else { return nil }
        guard let best = Letter.allCases.first(where: { $0.minPercent - earned <= left }) else { return nil }
        return (best, max(0, best.minPercent - earned), left)
    }
}

struct Semester: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var courses: [Course] = []
    init(id: UUID = UUID(), name: String, courses: [Course] = []) { self.id = id; self.name = name; self.courses = courses }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, UUID())
        name = try c.decode(String.self, forKey: .name)
        courses = c.list(.courses, decoder)
    }
}

// MARK: - Study log

struct StudyLog: Identifiable, Codable, Hashable {
    var id = UUID()
    var start: Date
    var seconds: Int
    var deadlineID: UUID?
    var courseID: UUID?
    var label: String = ""      // name at the time, survives deleting the exam or course
    init(id: UUID = UUID(), start: Date, seconds: Int, deadlineID: UUID? = nil, courseID: UUID? = nil, label: String = "") {
        self.id = id; self.start = start; self.seconds = seconds
        self.deadlineID = deadlineID; self.courseID = courseID; self.label = label
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, UUID())
        start = try c.decode(Date.self, forKey: .start)
        seconds = try c.decode(Int.self, forKey: .seconds)
        deadlineID = c.optional(.deadlineID)
        courseID = c.optional(.courseID)
        label = c.value(.label, "")
    }
    var minutes: Int { Int((Double(seconds) / 60).rounded()) }
}

// MARK: - Settings and root

struct AppSettings: Codable, Hashable {
    var batchMinutes = 35
    var breakMinutes = 5
    var examReminders = true
    var reminderMinute = 18 * 60        // 7 / 3 / 1 days before
    var morningMinute = 6 * 60 + 30     // morning of the exam
    var lectureReminders = true
    var quoteNotification = true
    var quoteMinute = 7 * 60
    var renewalReminder = true
    var renewedAt: Date?
    var pinnedID: UUID?
    var priorGPA: Double?
    var priorHours: Double?

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        batchMinutes = c.value(.batchMinutes, d.batchMinutes)
        breakMinutes = c.value(.breakMinutes, d.breakMinutes)
        examReminders = c.value(.examReminders, d.examReminders)
        reminderMinute = c.value(.reminderMinute, d.reminderMinute)
        morningMinute = c.value(.morningMinute, d.morningMinute)
        lectureReminders = c.value(.lectureReminders, d.lectureReminders)
        quoteNotification = c.value(.quoteNotification, d.quoteNotification)
        quoteMinute = c.value(.quoteMinute, d.quoteMinute)
        renewalReminder = c.value(.renewalReminder, d.renewalReminder)
        renewedAt = c.optional(.renewedAt)
        pinnedID = c.optional(.pinnedID)
        priorGPA = c.optional(.priorGPA)
        priorHours = c.optional(.priorHours)
    }
}

struct PlannerData: Codable, Equatable {
    static let currentSchema = 2
    var app = "EMSPlanner"
    var schemaVersion = PlannerData.currentSchema
    var deadlines: [Deadline] = []
    var lectures: [Lecture] = []
    var semesters: [Semester] = []
    var currentSemesterID: UUID?
    var logs: [StudyLog] = []
    var settings = AppSettings()

    enum CodingKeys: String, CodingKey {
        case app, schemaVersion, deadlines, lectures, semesters, currentSemesterID, logs, settings
    }
    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        app = c.value(.app, "EMSPlanner")
        schemaVersion = c.value(.schemaVersion, 1)
        deadlines = c.list(.deadlines, decoder)
        lectures = c.list(.lectures, decoder)
        semesters = c.list(.semesters, decoder)
        logs = c.list(.logs, decoder)
        currentSemesterID = c.optional(.currentSemesterID)
        settings = c.value(.settings, AppSettings())
    }

    var allCourses: [Course] { semesters.flatMap(\.courses) }
    var currentSemester: Semester? { semesters.first { $0.id == currentSemesterID } ?? semesters.last }
    func course(_ id: UUID?) -> Course? { id.flatMap { i in allCourses.first { $0.id == i } } }

    /// Pinned countdown first when it is still ahead, otherwise the nearest one.
    func leading(at now: Date) -> Deadline? {
        let up = deadlines.upcoming(at: now)
        return up.first { $0.id == settings.pinnedID } ?? up.first
    }
}
