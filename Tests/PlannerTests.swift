import XCTest
import SwiftUI
@testable import EMSPlanner

/// The exact v1 shapes, to write data the way v1 did.
private enum V1 {
    struct Deadline: Codable {
        var id = UUID(); var title: String; var date: Date; var detail = ""; var kind = Kind.exam
        enum Kind: String, Codable { case exam = "اختبار", project = "مشروع", shift = "مناوبة", appointment = "موعد", other = "أخرى" }
    }
    struct Lecture: Codable { var id = UUID(); var subject: String; var weekday: Int; var startMinutes: Int; var endMinutes: Int; var room = "" }
}

@MainActor
final class PlannerTests: XCTestCase {
    var dir: URL!
    let now = Cal.date(2026, 12, 22, 15, 0)

    override func setUp() async throws { dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }
    func vault() -> Vault { Vault(dataDir: dir.appendingPathComponent("data"), backupsDir: dir.appendingPathComponent("backups")) }
    func write(_ s: String, _ v: Vault) { try! Data(s.utf8).write(to: v.mainURL) }

    // MARK: Data safety

    func testUpgradeFromV1KeepsEverything() throws {
        let dl = [V1.Deadline(title: "EMS 312 — خطط علم القلب", date: Cal.date(2026, 12, 24, 13), detail: "قاعة 2114"),
                  V1.Deadline(title: "مناوبة", date: Cal.date(2026, 12, 30, 7), kind: .shift)]
        let lec = [V1.Lecture(subject: "EMS 313", weekday: 1, startMinutes: 480, endMinutes: 540, room: "2114")]
        let legacy = LegacyData(deadlines: try JSONEncoder().encode(dl), lectures: try JSONEncoder().encode(lec))
        let v = vault()
        let (d, outcome) = v.load(legacy: { legacy }, now: now)
        XCTAssertEqual(outcome, .upgradedFromV1)
        XCTAssertEqual(d.deadlines.map(\.id), dl.map(\.id))
        XCTAssertEqual(d.deadlines.map(\.date), dl.map(\.date))
        XCTAssertEqual(d.deadlines.map(\.title), dl.map(\.title))
        XCTAssertEqual(d.deadlines[1].kind, .shift)
        XCTAssertEqual(d.lectures.map(\.id), lec.map(\.id))
        XCTAssertEqual(d.lectures[0].room, "2114")
        XCTAssertEqual(d.course(d.deadlines[0].courseID)?.code, "EMS 312")
        XCTAssertEqual(d.semesters[0].courses.map(\.code), ["EMS 311", "EMS 312", "EMS 313", "EMS 314", "IC 106"])

        let copy = try XCTUnwrap(v.backups().first { $0.reason == "before-v2" })
        XCTAssertEqual(try v.read(copy.url).data.deadlines.map(\.title), dl.map(\.title), "the v1 backup must be restorable")

        XCTAssertTrue(v.save(d))
        let (again, o2) = vault().load(legacy: { XCTFail("must not migrate twice"); return LegacyData() })
        XCTAssertEqual(o2, .normal)
        XCTAssertEqual(again, d)
    }

    func testReopeningNeverLosesLectures() {   // the v1 bug
        var d = Seeds.fresh()
        d.lectures = [Lecture(subject: "EMS 313", weekday: 1, startMinutes: 480, endMinutes: 540)]
        vault().save(d)
        for _ in 0..<3 {
            let s = Store(vault: vault())
            XCTAssertEqual(s.data.lectures.count, 1)
        }
    }

    func testDamagedFileIsKeptAndBackupUsed() {
        let v = vault()
        var d = Seeds.fresh(); d.deadlines[0].title = "Mine"
        v.dailyBackup(d, now: now)
        write("{ broken", v)
        let (back, outcome) = v.load(legacy: { LegacyData() }, now: now)
        XCTAssertEqual(outcome, .recovered)
        XCTAssertEqual(back.deadlines[0].title, "Mine")
        XCTAssertTrue(v.backups().contains { $0.reason == "damaged" })
    }

    func testOneBadItemDoesNotTakeTheRest() {
        let v = vault()
        write(#"{"app":"EMSPlanner","schemaVersion":2,"deadlines":[{"title":"Good","date":"2027-01-01T09:00:00Z"},{"title":"No date"}],"semesters":[{"name":"S","courses":[{"code":"A"},{"x":1}]}]}"#, v)
        let (d, outcome) = v.load(legacy: { LegacyData() }, now: now)
        XCTAssertEqual(outcome, .partlyRead(2))
        XCTAssertEqual(d.deadlines.map(\.title), ["Good"])
        XCTAssertEqual(d.allCourses.map(\.code), ["A"])
        XCTAssertEqual(v.backups().filter { $0.reason == "damaged" }.count, 1)
    }

    func testUnreadableFileIsNeverOverwritten() {
        write("{ broken", vault())
        let s = Store(vault: vault())
        XCTAssertFalse(s.vault.canSave)
        s.data.lectures.append(Lecture(subject: "X", weekday: 1, startMinutes: 0, endMinutes: 60))
        XCTAssertEqual(try? String(contentsOf: s.vault.mainURL, encoding: .utf8), "{ broken")
        s.replace(with: Demo.data(now: now), reason: "before-restore")
        XCTAssertTrue(s.vault.canSave)
        XCTAssertEqual(Store(vault: vault()).data.deadlines.count, 5, "a restore must survive reopening")
        XCTAssertTrue(s.vault.backups().contains { $0.reason == "damaged" })
    }
    func testImportStopsWhenSafetyCopyFails() throws {
        let v = vault()
        v.save(Seeds.fresh())
        try FileManager.default.removeItem(at: v.backupsURL)
        XCTAssertTrue(v.backup(PlannerData(), reason: "daily"), "a deleted Backups folder is made again")
        try FileManager.default.removeItem(at: v.backupsURL)
        try Data().write(to: v.backupsURL) // a file in the way: no copy possible
        let s = Store(vault: v)
        let before = s.data
        s.replace(with: Demo.data(now: now), reason: "before-import")
        XCTAssertEqual(s.data, before)
    }
    func testLockedV1DataIsNotAFreshInstall() {
        let v = vault()
        var locked = LegacyData(); locked.locked = true
        XCTAssertEqual(v.load(legacy: { locked }, now: now).1, .unreadable)
        XCTAssertFalse(v.canSave)
        let old = LegacyData(deadlines: try! JSONEncoder().encode([V1.Deadline(title: "Mine", date: now)]))
        XCTAssertEqual(v.load(legacy: { old }, now: now).0.deadlines.map(\.title), ["Mine"])
        XCTAssertTrue(v.canSave)
    }
    func testDeletingAnExamKeepsItsStudyTime() {
        let s = Store(vault: vault(), demo: Demo.data(now: now))
        let exam = s.data.deadlines[0], total = Stats.minutes(s.data.logs)
        s.delete(exam)
        XCTAssertEqual(Stats.minutes(s.data.logs), total)
        XCTAssertTrue(s.data.logs.allSatisfy { $0.deadlineID != exam.id && $0.courseID != nil })
    }

    func testExportImportRoundTrip() throws {
        let v = vault()
        let d = Demo.data(now: now)
        let r = try v.read(try v.exportFile(d))
        XCTAssertEqual(r.dropped, 0)
        XCTAssertEqual(r.data.deadlines.map(\.id), d.deadlines.map(\.id))
        XCTAssertEqual(r.data.deadlines.map(\.chapters.count), d.deadlines.map(\.chapters.count))
        XCTAssertEqual(r.data.logs, d.logs)
        XCTAssertEqual(r.data.lectures, d.lectures)
        XCTAssertEqual(r.data.allCourses.map(\.items.count), d.allCourses.map(\.items.count))
        let bad = dir.appendingPathComponent("x.json"); try Data("{}".utf8).write(to: bad)
        XCTAssertThrowsError(try v.read(bad))
    }

    func testDailyBackupsAreThinnedButUpgradeCopyStays() {
        let v = vault()
        _ = v.load(legacy: { LegacyData(deadlines: Data("[]".utf8)) }, now: now)
        for i in 0..<12 { v.dailyBackup(PlannerData(), now: Cal.adding(days: i, to: now)) }
        XCTAssertEqual(v.backups().filter { $0.reason == "daily" }.count, 7)
        XCTAssertEqual(v.backups().filter { $0.reason == "before-v2" }.count, 1)
    }

    // MARK: Study plan

    private func exam(days: Int, chapters: [Int]) -> Deadline {
        Deadline(title: "X", date: Cal.at(minuteOfDay: 780, on: Cal.adding(days: days, to: now)), chapters: chapters.enumerated().map { Chapter(title: "C\($0.offset + 1)", batches: $0.element) })
    }
    func testPlanCoversEveryBatchOnce() {
        for days in 0...20 {
            for list in [[1], [2, 2, 2], [3, 1, 4, 1, 5], Array(repeating: 2, count: 17)] {
                let d = exam(days: days, chapters: list)
                let p = StudyPlan(for: d, now: now)
                if d.date <= now { XCTAssertTrue(p.days.isEmpty); continue }
                let all = p.days.flatMap(\.batches)
                XCTAssertEqual(all.count, list.reduce(0, +))
                XCTAssertEqual(Set(all.map(\.id)).count, all.count)
                XCTAssertTrue(p.days.allSatisfy { $0.date < Cal.startOfDay(d.date) || days == 0 }, "nothing planned on exam day")
                XCTAssertEqual(p.days.last?.isReview, days >= 2 && list.reduce(0, +) <= 8 * (days - 1))
                let counts = p.days.filter { !$0.isReview }.map(\.batches.count)
                XCTAssertLessThanOrEqual(counts.max()! - counts.min()!, 1, "even spread")
            }
        }
    }
    func testFinishingTodayDoesNotPullTomorrow() {
        var d = exam(days: 6, chapters: [2, 2, 2, 2, 2])   // 10 batches over 5 days
        XCTAssertEqual(StudyPlan(for: d, now: now).today.count, 2)
        d.chapters[0].doneDates = [now]
        XCTAssertEqual(StudyPlan(for: d, now: now).today.count, 1)
        d.chapters[0].doneDates = [now, now]
        XCTAssertEqual(StudyPlan(for: d, now: now).today.count, 0)
        XCTAssertEqual(StudyPlan(for: d, now: Cal.adding(days: 1, to: now)).today.count, 2)
    }
    func testBreakMinutes() {
        XCTAssertEqual(StudyPlan.minutes(batches: 1, batch: 35, rest: 5), 35)
        XCTAssertEqual(StudyPlan.minutes(batches: 4, batch: 35, rest: 5), 155)
        XCTAssertEqual(StudyPlan.minutes(batches: 5, batch: 35, rest: 5), 205)
    }

    // MARK: Timer

    func testTimerSurvivesLockedPhone() {
        var t = StudyTimer()
        t.start(study: 35, rest: 5, now: now)
        let log = t.advance(now: now.addingTimeInterval(36 * 60))
        XCTAssertEqual(log?.seconds, 35 * 60)
        XCTAssertEqual(t.phase, .rest)
        XCTAssertEqual(t.remaining(at: now.addingTimeInterval(36 * 60)), 240, accuracy: 0.1)
    }
    func testAppClosedOvernightLogsOneBatch() {
        var t = StudyTimer()
        t.start(study: 35, rest: 5, now: now)
        XCTAssertEqual(t.advance(now: now.addingTimeInterval(9 * 3600))?.seconds, 35 * 60)
        XCTAssertEqual(t.phase, .idle)
        XCTAssertNil(t.advance(now: now.addingTimeInterval(10 * 3600)))
    }
    func testBreakEndsAndWaits() {
        var t = StudyTimer()
        t.start(study: 35, rest: 5, now: now)
        _ = t.advance(now: now.addingTimeInterval(35 * 60))
        _ = t.advance(now: now.addingTimeInterval(40 * 60 + 1))
        XCTAssertEqual(t.phase, .idle, "no batch may start, and be logged, without the user")
    }
    func testFourthBreakIsLong() {
        var t = StudyTimer(), clock = now, breaks: [TimeInterval] = []
        for _ in 0..<5 {
            t.start(study: 35, rest: 5, now: clock)
            clock += 35 * 60
            _ = t.advance(now: clock)
            breaks.append(t.length)
            clock += t.length
            _ = t.advance(now: clock)
        }
        XCTAssertEqual(breaks, [300, 300, 300, 900, 300])
    }
    func testPausedOvernightSplitsByDay() {
        var t = StudyTimer()
        t.start(study: 35, rest: 5, now: now)
        t.pause(now: now.addingTimeInterval(600))
        let tomorrow = Cal.adding(days: 1, to: now)
        let first = t.resume(now: tomorrow)
        XCTAssertEqual(first?.seconds, 600); XCTAssertEqual(first?.start, now)
        let second = t.advance(now: tomorrow.addingTimeInterval(25 * 60))
        XCTAssertEqual(second?.seconds, 1500); XCTAssertEqual(second?.start, tomorrow)
    }
    func testPauseAndEarlyStop() {
        var t = StudyTimer()
        t.start(study: 35, rest: 5, now: now)
        t.pause(now: now.addingTimeInterval(600))
        t.resume(now: now.addingTimeInterval(4000))
        XCTAssertEqual(t.stop(now: now.addingTimeInterval(4300))?.seconds, 900)
        t.start(study: 35, rest: 5, now: now)
        XCTAssertNil(t.stop(now: now.addingTimeInterval(30)), "under a minute is not logged")
    }

    // MARK: Statistics and grades

    func testStreak() {
        func log(_ d: Int, _ m: Int = 35) -> StudyLog { StudyLog(start: Cal.adding(days: -d, to: now), seconds: m * 60) }
        XCTAssertEqual(Stats.streak([log(1), log(2), log(4), log(5), log(6), log(7)], now: now).current, 2)
        XCTAssertEqual(Stats.streak([log(1), log(2), log(4), log(5), log(6), log(7)], now: now).best, 4)
        XCTAssertEqual(Stats.streak([log(0), log(1), log(2)], now: now).current, 3)
        XCTAssertEqual(Stats.streak([log(0, 5)], now: now).current, 0)
        XCTAssertEqual(Stats.days([log(0), log(0), log(3)], last: 7, now: now).map(\.minutes), [0, 0, 0, 35, 0, 0, 70])
    }
    func testGPA() {
        XCTAssertEqual(Letter.from(percent: 94.9), .a)
        XCTAssertEqual(Letter.from(percent: 95), .aPlus)
        XCTAssertEqual(Letter.from(percent: 59.9), .f)
        let courses = [Course(code: "A", hours: 3, finalLetter: .aPlus), Course(code: "B", hours: 2, items: [GradeItem(title: "", score: 16, outOf: 20)]),
                       Course(code: "C", items: [GradeItem(title: "", score: 9, outOf: 10)]), Course(code: "D", hours: 3)]
        let g = GPA.of(courses)!
        XCTAssertEqual(g.value, 4.6, accuracy: 0.0001)   // (5×3 + 4×2) / 5
        XCTAssertEqual(g.missingHours, ["C"])
        var d = PlannerData(); d.semesters = [Semester(name: "S", courses: courses)]
        d.settings.priorHours = 60
        XCTAssertEqual(GPA.cumulative(d)!.value, 4.6, accuracy: 0.0001, "hours without a GPA are ignored")
        d.settings.priorGPA = 4.8
        XCTAssertEqual(GPA.cumulative(d)!.value, 311.0 / 65.0, accuracy: 0.0001)   // (23 + 4.8×60) / 65
        let t = Course(code: "E", items: [GradeItem(title: "", score: 50, outOf: 60)]).target!
        XCTAssertEqual(t.letter, .a); XCTAssertEqual(t.needed, 40); XCTAssertEqual(t.left, 40)
    }
    func testArabicDigits() {
        XCTAssertEqual(NumberField.parse("١٧٫٥"), 17.5)
        XCTAssertEqual(NumberField.parse("17.5"), 17.5)
        XCTAssertNil(NumberField.parse(""))
    }

    // MARK: Notifications

    func testExamReminders() {
        let d = Deadline(title: "Final", date: Cal.date(2027, 1, 5, 10))
        let n = NotePlan.deadlines([d], AppSettings(), now).map(\.date)
        XCTAssertEqual(n, [Cal.date(2026, 12, 29, 18), Cal.date(2027, 1, 2, 18), Cal.date(2027, 1, 4, 18), Cal.date(2027, 1, 5, 6, 30), Cal.date(2027, 1, 5, 9)])
    }
    func testNeverMoreThanTheLimit() {
        var d = PlannerData()
        d.deadlines = (1...30).map { Deadline(title: "E\($0)", date: Cal.adding(days: $0 + 8, to: now)) }
        d.lectures = (0..<20).map { Lecture(subject: "L\($0)", weekday: $0 % 7 + 1, startMinutes: 480, endMinutes: 540) }
        let notes = NotePlan.make(d, expiry: now.addingTimeInterval(6 * 86400), now: now)
        XCTAssertLessThanOrEqual(notes.count, NotePlan.limit)
        XCTAssertEqual(Set(notes.map(\.id)).count, notes.count)
        XCTAssertEqual(notes.filter(\.renewal).count, 3)
        XCTAssertEqual(notes.filter { $0.id.hasPrefix("lec-") }.count, 20)
        XCTAssertGreaterThanOrEqual(notes.filter { $0.id.hasPrefix("quote-") }.count, 5)
    }
    func testLectureAtMidnightWrapsToPreviousDay() {
        let n = NotePlan.lectures([Lecture(subject: "L", weekday: 1, startMinutes: 5, endMinutes: 60)])
        XCTAssertEqual(n[0].when, .weekly(weekday: 7, minute: 1430))
    }
    func testRenewal() {
        XCTAssertEqual(Signing.expiry(profile: Cal.date(2026, 12, 20), renewedAt: Cal.date(2026, 12, 21)), Cal.date(2026, 12, 28))
        XCTAssertNil(Signing.expiry(profile: nil, renewedAt: nil))
        let ask = NotePlan.renewal(Cal.date(2026, 12, 20), AppSettings(), now)
        XCTAssertEqual(ask.map(\.id), ["renew-ask"])
        XCTAssertEqual(ask[0].date, Cal.date(2026, 12, 22, 18), "today, not pushed to tomorrow on every open")
        let xml = "junk<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>ExpirationDate</key><date>2026-12-28T10:00:00Z</date></dict></plist>junk"
        XCTAssertEqual(Profile.parse(Data(xml.utf8))?["ExpirationDate"] as? Date, ISO8601DateFormatter().date(from: "2026-12-28T10:00:00Z"))
    }
    func testDatesAreGregorian() {
        XCTAssertTrue(Fmt.date.string(from: Cal.date(2026, 12, 24, 13)).contains("2026"))
        XCTAssertEqual(DailyQuote.on(Cal.date(2027, 3, 1)), DailyQuote.quotes[0])
        XCTAssertEqual(DailyQuote.on(Cal.date(2027, 3, 31)), DailyQuote.quotes[30])
    }

    // MARK: Widget

    /// Every quote, on every iPhone large-widget size, up to the largest text the widget allows.
    func testQuoteAlwaysFits() {
        let sizes: [(CGFloat, CGFloat)] = [(321, 324), (329, 345), (338, 354), (348, 357), (360, 379), (364, 382)]
        var used: [String: Int] = [:]
        for type in [DynamicTypeSize.large, .xLarge] {
            for (w, h) in sizes {
                for day in 1...31 {
                    let date = Cal.date(2027, 1, day, 8)
                    let m = WidgetModel(WidgetSnapshot(Demo.data(now: date), now: date), chosen: nil, now: date)
                    let fit = LargeWidget.fits.first { f in
                        // fixedSize gives the natural height, otherwise the spacer stretches to whatever is offered.
                        let v = LargeLayout(m: m, p: .dark, fit: f).frame(width: w - 32).fixedSize(horizontal: false, vertical: true)
                            .environment(\.layoutDirection, .leftToRight).dynamicTypeSize(type)
                        return UIHostingController(rootView: v).sizeThatFits(in: CGSize(width: w - 32, height: 10_000)).height <= h - 32
                    }
                    XCTAssertNotNil(fit, "quote \(day) does not fit \(w)x\(h) at \(type)")
                    used["\(type) \(Int(w))x\(Int(h)): \(fit?.rows ?? 0) rows, lecture \(fit?.lecture ?? false)", default: 0] += 1
                }
            }
        }
        used.sorted { $0.key < $1.key }.forEach { print("WIDGETFIT \($0.key) -> \($0.value) quotes") }
    }
    func testWidgetContrast() {
        func lum(_ c: Color) -> Double {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            UIColor(c).getRed(&r, green: &g, blue: &b, alpha: &a)
            func lin(_ v: CGFloat) -> Double {
                let x = Double(v)
                return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
            }
            let red: Double = 0.2126 * lin(r), green: Double = 0.7152 * lin(g), blue: Double = 0.0722 * lin(b)
            return red + green + blue
        }
        for p in [WidgetPalette.light, .dark] { // mono is recoloured by iOS
            for c in [p.text, p.dim, p.green, p.red] {
                let a = lum(c), b = lum(p.bg)
                let ratio: Double = (max(a, b) + 0.05) / (min(a, b) + 0.05)
                XCTAssertGreaterThan(ratio, 4.5)
            }
        }
    }
    func testWidgetChoice() {
        var d = Demo.data(now: now)
        let ids = d.deadlines.upcoming(at: now).map(\.id)
        XCTAssertEqual(WidgetModel(WidgetSnapshot(d, now: now), chosen: nil, now: now).lead?.id, ids[0])
        d.settings.pinnedID = ids[2]
        XCTAssertEqual(WidgetModel(WidgetSnapshot(d, now: now), chosen: nil, now: now).lead?.id, ids[2])
        XCTAssertEqual(WidgetModel(WidgetSnapshot(d, now: now), chosen: ids[1], now: now).lead?.id, ids[1])
        XCTAssertEqual(WidgetModel(WidgetSnapshot(d, now: now), chosen: UUID(), now: now).lead?.id, ids[2])
    }
}
