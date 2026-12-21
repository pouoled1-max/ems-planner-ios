import Foundation

struct PlanBatch: Identifiable, Hashable {
    var chapterID: UUID
    var chapter: String
    var part: Int
    var of: Int
    var id: String { "\(chapterID)-\(part)" }
}

struct PlanDay: Identifiable, Hashable {
    var date: Date
    var batches: [PlanBatch] = []
    var isReview = false
    var id: Date { date }
}

/// Spreads the unfinished chapters over the days left before the exam.
/// Rebuilt from what is really left every time, so a missed day never leaves a stale plan.
struct StudyPlan {
    static let heavyDay = 8
    static let longBreak = 15   // after every 4 batches

    var days: [PlanDay] = []
    var doneToday = 0
    var totalLeft: Int { days.reduce(0) { $0 + $1.batches.count } }
    var busiest: Int { days.map(\.batches.count).max() ?? 0 }
    var isTight: Bool { busiest > Self.heavyDay }

    init(for d: Deadline, now: Date) {
        let left = d.chapters.flatMap { ch in
            (0..<ch.remaining).map { i in
                PlanBatch(chapterID: ch.id, chapter: ch.title, part: ch.batches - ch.remaining + i + 1, of: ch.batches)
            }
        }
        doneToday = d.chapters.flatMap(\.doneDates).filter { Cal.g.isDate($0, inSameDayAs: now) }.count
        guard !d.chapters.isEmpty, d.date > now else { return }

        let today = Cal.startOfDay(now)
        let daysLeft = Cal.days(from: today, to: d.date)
        // The exam day itself is not a study day, unless the exam is today.
        var dates = (0..<max(1, daysLeft)).map { Cal.adding(days: $0, to: today) }
        // Count what was finished today, so ticking a batch does not pull tomorrow's work into today.
        let total = left.count + doneToday
        // The last day is for review, as long as that does not overload the other days.
        var review: Date?
        if d.reviewDay, daysLeft >= 2, total <= Self.heavyDay * (dates.count - 1) { review = dates.removeLast() }
        let base = total / dates.count, extra = total % dates.count
        let todayQuota = max(0, base + (extra > 0 ? 1 : 0) - doneToday)
        var quotas = [dates.count == 1 ? left.count : min(todayQuota, left.count)]
        if dates.count > 1 {
            let rest = left.count - quotas[0], n = dates.count - 1
            quotas += (0..<n).map { rest / n + ($0 < rest % n ? 1 : 0) }
        }
        var next = 0
        for (date, q) in zip(dates, quotas) {
            days.append(PlanDay(date: date, batches: Array(left[next..<(next + q)])))
            next += q
        }
        if let review { days.append(PlanDay(date: review, isReview: true)) }
        if d.reviewDay, daysLeft == 1, left.isEmpty { days[0].isReview = true }
    }

    /// Batches of a chapter are finished in order, so only its first open one can be ticked.
    func isNext(_ b: PlanBatch) -> Bool { today.first { $0.chapterID == b.chapterID }?.id == b.id }
    var reviewToday: Bool { days.first?.isReview == true }

    var today: [PlanBatch] { days.first?.batches ?? [] }

    /// Study time plus breaks: a short break between batches, a long one after every 4.
    static func minutes(batches n: Int, batch: Int, rest: Int) -> Int {
        guard n > 0 else { return 0 }
        let long = (n - 1) / 4
        return n * batch + (n - 1 - long) * rest + long * max(rest, longBreak)
    }
}
