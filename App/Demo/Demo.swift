#if DEBUG
import SwiftUI

/// Sample data for simulator screenshots only ("-screenshot today"). Not part of the Release app.
enum Demo {
    static var screen: String? { UserDefaults.standard.string(forKey: "screenshot") }
    @MainActor static var requested: Store? {
        guard screen != nil else { return nil }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("demo")
        return Store(vault: Vault(dataDir: tmp, backupsDir: tmp.appendingPathComponent("Backups")), demo: data())
    }
    static func data(now: Date = Date()) -> PlannerData {
        var d = Seeds.fresh()
        let c = d.semesters[0].courses
        func at(_ days: Int, _ h: Int) -> Date { Cal.at(minuteOfDay: h * 60, on: Cal.adding(days: days, to: now)) }
        var cardio = Deadline(title: "EMS 312 — خطط علم القلب", date: at(6, 13), detail: "قاعة 2114", startDate: at(-14, 8), priority: .high, courseID: c[1].id)
        cardio.chapters = (1...7).map { Chapter(title: "الفصل \($0)", batches: $0 % 3 + 1, doneDates: $0 == 1 ? [at(-2, 18), at(-1, 18)] : []) }
        d.deadlines = [
            cardio,
            Deadline(title: "EMS 313 — نهائي تجريبي", date: at(9, 10), detail: "قاعة 2116", startDate: at(-5, 8), courseID: c[2].id),
            Deadline(title: "Poster", date: at(2, 16), kind: .project, startDate: at(-3, 8)),
            Deadline(title: "IC 106", date: at(12, 10), startDate: at(-1, 8), priority: .low, courseID: c[4].id),
            Deadline(title: "EMS 311 — خطط الطوارئ الطبية", date: at(-1, 10), courseID: c[0].id),
        ]
        d.lectures = [
            Lecture(subject: "EMS 313", weekday: Cal.g.component(.weekday, from: now), startMinutes: 480, endMinutes: 590, room: "2114"),
            Lecture(subject: "EMS 314", weekday: Cal.g.component(.weekday, from: now) % 7 + 1, startMinutes: 780, endMinutes: 890, room: "1102"),
        ]
        for (day, minutes, i) in [(0, 70, 1), (1, 105, 1), (2, 35, 2), (3, 140, 0), (4, 70, 0), (6, 35, 4), (9, 175, 0), (16, 210, 1), (24, 140, 2)] {
            d.logs.append(StudyLog(start: at(-day, 0).addingTimeInterval(60), seconds: minutes * 60, deadlineID: i == 1 ? cardio.id : nil, courseID: c[i].id))
        }
        d.semesters[0].courses[0].hours = 3
        d.semesters[0].courses[0].items = [GradeItem(title: "ميد", score: 18.5, outOf: 20), GradeItem(title: "كويز 1", score: 9, outOf: 10)]
        d.semesters[0].courses[1].hours = 4
        d.semesters[0].courses[1].items = [GradeItem(title: "ميد", score: 26, outOf: 30)]
        d.semesters[0].courses[4].finalLetter = .aPlus
        d.settings.renewedAt = now.addingTimeInterval(-5.5 * 86400)
        return d
    }
}

struct DemoRoot: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let d = store.data.deadlines[0]
        switch Demo.screen ?? "" {
        case "detail": NavigationStack { DeadlineDetailView(deadline: d) }
        case "plan":
            NavigationStack { DeadlineDetailView(deadline: d) }.onAppear {
                store.data.deadlines[0].chapters = [Chapter(title: "الفصل 1", batches: 10, doneDates: [Date()])]
            }
        case "editor": DeadlineEditor(d)
        case "stats": NavigationStack { StatsView() }
        case "settings": SettingsView()
        case "data": NavigationStack { DataView() }
        case "course": NavigationStack { CourseView(course: store.data.allCourses[0]) }
        case "university": ScheduleView(page: 1)
        case "widgets", "tinted": WidgetSheet()
        case "timer": ContentView().onAppear { store.tab = .study; store.timer.courseID = store.data.allCourses[1].id; store.startStudy(now: Date().addingTimeInterval(-700)) }
        case let s: ContentView().onAppear { store.tab = ["countdown": .countdown, "study": .study, "schedule": .schedule, "grades": .grades][s] ?? .today }
        }
    }
}

struct WidgetSheet: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let m = WidgetModel(WidgetSnapshot(store.data, now: Date()), chosen: nil, now: Date())
        VStack(spacing: 14) {
            ForEach([0, 1], id: \.self) { i in
                let mono = Demo.screen == "tinted"
                let p = i == 0 ? (mono ? WidgetPalette.mono : .light) : .dark
                if mono && i == 1 {
                    HStack(spacing: 14) { box(SmallWidget(m: m, p: .light), .light, 158, 158); box(SmallWidget(m: m, p: .dark), .dark, 158, 158) }
                    box(SmallWidget(m: m, p: .light, wide: true), .light, 338, 158)
                } else { box(LargeWidget(m: m, p: p), p, 338, 354) }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(white: 0.4)).ignoresSafeArea()
    }
    private func box(_ v: some View, _ p: WidgetPalette, _ w: CGFloat, _ h: CGFloat) -> some View {
        v.padding(16).frame(width: w, height: h).background(p.bg).clipShape(RoundedRectangle(cornerRadius: 22))
    }
}
#endif
