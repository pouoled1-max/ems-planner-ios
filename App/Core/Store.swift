import SwiftUI
import WidgetKit

@MainActor
final class Store: ObservableObject {
    static let shared = Store()
    enum Tab: Hashable { case today, countdown, study, schedule, grades }

    @Published var data: PlannerData { didSet { if data != oldValue { changed() } } }
    @Published var timer: StudyTimer { didSet { if timer != oldValue { timerChanged(oldValue) } } }
    @Published var tab: Tab = .today
    @Published var message: String?
    @Published private(set) var widgetShared = false

    let vault: Vault
    let isDemo: Bool
    private var sideEffects: Task<Void, Never>?
    private static let timerKey = "studyTimer.v2"

    init(vault: Vault = .standard(), demo: PlannerData? = nil) {
        self.vault = vault
        isDemo = demo != nil
        if let demo {
            data = demo; timer = StudyTimer()
            return
        }
        // Nothing here writes: property observers do not run inside init, and the first save
        // happens in `begin()` after everything has been read. v1 saved while still loading.
        let (loaded, outcome) = vault.load(legacy: LegacyData.find)
        data = loaded
        timer = UserDefaults.standard.data(forKey: Self.timerKey).flatMap { try? JSONDecoder().decode(StudyTimer.self, from: $0) } ?? StudyTimer()
        switch outcome {
        case .normal, .fresh: break
        case .upgradedFromV1:
            message = "تم نقل بياناتك إلى الإصدار 2 (المواعيد: \(loaded.deadlines.count)، المحاضرات: \(loaded.lectures.count)). حُفظت نسخة من بيانات الإصدار 1 قبل النقل."
        case .recovered: message = "تعذرت قراءة ملف البيانات، فاسترجعت آخر نسخة احتياطية. الملف الأصلي محفوظ في مجلد Backups."
        case .partlyRead(let n): message = "تعذرت قراءة عناصر عددها \(n). الملف الأصلي محفوظ في مجلد Backups."
        case .unreadable: message = Self.unreadable
        }
        vault.save(loaded)
    }

    private static let unreadable = "تعذرت قراءة بياناتك، ولم يُحذف شيء. أغلق التطبيق وافتحه مرة ثانية، أو استرجع نسخة من الإعدادات."

    /// Called when the app comes to the front.
    func begin() {
        guard !isDemo else { return }
        if !vault.canSave {
            // The file may only have been locked. Try again before anything else touches it.
            let (loaded, _) = vault.load(legacy: LegacyData.find)
            guard vault.canSave else { message = Self.unreadable; return }
            message = nil
            data = loaded
            vault.save(loaded)
        }
        tick()
        vault.dailyBackup(data)
        runSideEffects(delay: 0)
    }

    private func changed() {
        guard !isDemo else { return }
        if !vault.save(data) { message = vault.canSave ? "تعذر حفظ آخر تعديل. تأكد من وجود مساحة في الجهاز." : Self.unreadable }
        runSideEffects(delay: 0.6)
    }
    private func runSideEffects(delay: Double) {
        // Without readable data, leave the reminders and the widget as they are.
        guard vault.canSave else { return }
        let previous = sideEffects
        previous?.cancel()
        sideEffects = Task {
            await previous?.value // one at a time, so an older pass cannot bring back removed reminders
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            if Task.isCancelled { return }
            flush()
            await reschedule()
        }
    }
    func reschedule() async { await Notifier.shared.apply(NotePlan.make(data, expiry: expiry, now: Date())) }
    func flush() {
        guard !isDemo, vault.canSave else { return }
        widgetShared = WidgetSnapshot(data, now: Date()).write()
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: Renewal
    var expiry: Date? { Signing.expiry(profile: Profile.expiry, renewedAt: data.settings.renewedAt) }
    func confirmRenewed() { data.settings.renewedAt = Date() }

    // MARK: Countdowns
    func save(_ d: Deadline) {
        if let i = data.deadlines.firstIndex(where: { $0.id == d.id }) { data.deadlines[i] = d } else { data.deadlines.append(d) }
    }
    func delete(_ d: Deadline) {
        // Its study time stays, under the course.
        for i in data.logs.indices where data.logs[i].deadlineID == d.id {
            data.logs[i].deadlineID = nil
            if data.logs[i].courseID == nil { data.logs[i].courseID = d.courseID }
        }
        if timer.deadlineID == d.id { timer.deadlineID = nil }
        data.deadlines.removeAll { $0.id == d.id }
        if data.settings.pinnedID == d.id { data.settings.pinnedID = nil }
    }
    func togglePin(_ d: Deadline) { data.settings.pinnedID = data.settings.pinnedID == d.id ? nil : d.id }
    func finish(_ b: PlanBatch, in id: UUID) { edit(b.chapterID, in: id) { $0.doneDates.append(Date()) } }
    func undoBatch(_ chapter: UUID, in id: UUID) { edit(chapter, in: id) { if !$0.doneDates.isEmpty { $0.doneDates.removeLast() } } }
    private func edit(_ chapter: UUID, in id: UUID, _ change: (inout Chapter) -> Void) {
        guard let i = data.deadlines.firstIndex(where: { $0.id == id }),
              let c = data.deadlines[i].chapters.firstIndex(where: { $0.id == chapter }) else { return }
        change(&data.deadlines[i].chapters[c])
    }
    func binding(_ d: Deadline) -> Binding<Deadline> {
        Binding { self.data.deadlines.first { $0.id == d.id } ?? d } set: { new in
            if let i = self.data.deadlines.firstIndex(where: { $0.id == d.id }) { self.data.deadlines[i] = new }
        }
    }

    /// Bound by id, not by position, so a row that is being removed never points at a missing index.
    func chapter(_ c: Chapter, in id: UUID) -> Binding<Chapter> {
        Binding { self.data.deadlines.first { $0.id == id }?.chapters.first { $0.id == c.id } ?? c } set: { new in
            self.edit(c.id, in: id) { $0 = new }
        }
    }

    // MARK: Courses
    func binding(_ c: Course) -> Binding<Course> {
        Binding { self.data.course(c.id) ?? c } set: { new in
            for s in self.data.semesters.indices {
                if let i = self.data.semesters[s].courses.firstIndex(where: { $0.id == c.id }) { self.data.semesters[s].courses[i] = new }
            }
        }
    }

    // MARK: Study timer
    func tick(_ now: Date = Date()) {
        var t = timer
        let log = t.advance(now: now)
        if t != timer { timer = t }
        if let log { add(log) }
    }
    func startStudy(now: Date = Date()) {
        timer.start(study: data.settings.batchMinutes, rest: data.settings.breakMinutes, now: now)
    }
    func pauseOrResume() {
        let phase = timer.phase
        tick() // if the time just ran out, finish the batch instead of freezing it at 00:00
        guard timer.phase == phase else { return }
        if timer.isRunning { timer.pause(now: Date()) } else {
            var t = timer
            let log = t.resume(now: Date())
            timer = t
            if let log { add(log) }
        }
    }
    /// Drops the batch without logging it (v1's reset button).
    func resetStudy() {
        var t = timer
        _ = t.stop(now: Date())
        timer = t
    }
    func stopStudy() {
        var t = timer
        let log = t.stop(now: Date())
        timer = t
        if let log { add(log) }
    }
    func add(_ log: StudyLog) {
        var l = log
        if l.label.isEmpty { l.label = subjectName(deadline: l.deadlineID, course: l.courseID) ?? "" }
        data.logs.append(l)
    }
    func subjectName(deadline: UUID?, course: UUID?) -> String? {
        if let d = data.deadlines.first(where: { $0.id == deadline }) { return d.shortTitle }
        return data.course(course)?.code
    }
    private func timerChanged(_ old: StudyTimer) {
        guard !isDemo else { return }
        UserDefaults.standard.set(try? JSONEncoder().encode(timer), forKey: Self.timerKey)
        if old.endsAt != timer.endsAt { Notifier.shared.syncTimer(timer) }
    }

    // MARK: Import
    func replace(with new: PlannerData, reason: String) {
        guard vault.canSave ? vault.backup(data, reason: reason) : vault.setAside() else {
            message = "تعذر حفظ نسخة من بياناتك الحالية، فلم يُستبدل شيء. تأكد من وجود مساحة في الجهاز."
            return
        }
        data = new
        vault.save(new)
    }
}
