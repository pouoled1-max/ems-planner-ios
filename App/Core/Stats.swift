import Foundation

struct Bar: Identifiable, Hashable {
    var date: Date
    var minutes: Int
    var id: Date { date }
}
struct Share: Identifiable, Hashable {
    var name: String
    var minutes: Int
    var id: String { name }
}

enum Stats {
    static func minutes(_ logs: [StudyLog], from a: Date, to b: Date) -> Int {
        minutes(logs.filter { $0.start >= a && $0.start < b })
    }
    static func minutes(_ logs: [StudyLog]) -> Int { Int((Double(logs.reduce(0) { $0 + $1.seconds }) / 60).rounded()) }

    static func today(_ logs: [StudyLog], now: Date) -> Int {
        let t = Cal.startOfDay(now)
        return minutes(logs, from: t, to: Cal.adding(days: 1, to: t))
    }
    static func thisWeek(_ logs: [StudyLog], now: Date) -> Int {
        let w = Cal.startOfWeek(now)
        return minutes(logs, from: w, to: Cal.adding(days: 7, to: w))
    }
    static func days(_ logs: [StudyLog], last n: Int, now: Date) -> [Bar] {
        let t = Cal.startOfDay(now)
        return (0..<n).reversed().map { i in
            let d = Cal.adding(days: -i, to: t)
            return Bar(date: d, minutes: minutes(logs, from: d, to: Cal.adding(days: 1, to: d)))
        }
    }
    static func weeks(_ logs: [StudyLog], last n: Int, now: Date) -> [Bar] {
        let w = Cal.startOfWeek(now)
        return (0..<n).reversed().map { i in
            let d = Cal.adding(days: -7 * i, to: w)
            return Bar(date: d, minutes: minutes(logs, from: d, to: Cal.adding(days: 7, to: d)))
        }
    }

    /// Days in a row with at least 10 minutes. Today only counts once done, but never breaks the streak.
    static func streak(_ logs: [StudyLog], now: Date) -> (current: Int, best: Int) {
        var perDay: [Date: Int] = [:]
        for l in logs { perDay[Cal.startOfDay(l.start), default: 0] += l.seconds }
        let good = Set(perDay.filter { $0.value >= 600 }.keys)
        var day = Cal.startOfDay(now)
        if !good.contains(day) { day = Cal.adding(days: -1, to: day) }
        var current = 0
        while good.contains(day) { current += 1; day = Cal.adding(days: -1, to: day) }
        var best = 0, run = 0
        var last: Date?
        for d in good.sorted() {
            run = last.map { Cal.days(from: $0, to: d) == 1 } == true ? run + 1 : 1
            best = max(best, run); last = d
        }
        return (current, best)
    }

    static func bySubject(_ logs: [StudyLog], in data: PlannerData) -> [Share] {
        var sum: [String: Int] = [:]
        for l in logs { sum[name(l, in: data), default: 0] += l.seconds }
        return sum.map { Share(name: $0.key, minutes: Int((Double($0.value) / 60).rounded())) }
            .sorted { ($0.minutes, $1.name) > ($1.minutes, $0.name) }
    }
    static func name(_ l: StudyLog, in data: PlannerData) -> String {
        if let c = data.course(l.courseID) { return c.code }
        if let d = data.deadlines.first(where: { $0.id == l.deadlineID }) { return data.course(d.courseID)?.code ?? d.shortTitle }
        return l.label.isEmpty ? "بدون مادة" : l.label
    }

    /// Time that went into one exam: batches linked to it, plus its course's batches since the start date.
    static func minutes(for d: Deadline, logs: [StudyLog]) -> Int {
        minutes(logs.filter { l in
            if let id = l.deadlineID { return id == d.id }
            return d.courseID != nil && l.courseID == d.courseID && l.start >= d.effectiveStart && l.start < d.date
        })
    }
}

struct GPA: Equatable {
    var value: Double
    var hours: Double
    /// Graded courses left out because their credit hours are missing.
    var missingHours: [String] = []

    static func of(_ courses: [Course]) -> GPA? {
        var points = 0.0, hours = 0.0
        var missing: [String] = []
        for c in courses {
            guard let l = c.letter else { continue }
            guard let h = c.hours, h > 0 else { missing.append(c.code); continue }
            points += l.points * h; hours += h
        }
        if hours == 0 { return missing.isEmpty ? nil : GPA(value: 0, hours: 0, missingHours: missing) }
        return GPA(value: points / hours, hours: hours, missingHours: missing)
    }
    /// Everything in the app plus the GPA and hours earned before it.
    static func cumulative(_ data: PlannerData) -> GPA? {
        let now = of(data.allCourses)
        let pg = data.settings.priorGPA ?? 0, ph = data.settings.priorHours ?? 0
        guard ph > 0 else { return now }
        let h = (now?.hours ?? 0) + ph
        return GPA(value: ((now?.value ?? 0) * (now?.hours ?? 0) + pg * ph) / h, hours: h, missingHours: now?.missingHours ?? [])
    }
}
