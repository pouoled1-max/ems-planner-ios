import SwiftUI
import Charts

struct StudyView: View {
    @EnvironmentObject var store: Store
    @ScaledMetric(relativeTo: .largeTitle) private var clockSize = 68

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    timerBlock
                    subject
                    lengths
                    NavigationLink { StatsView() } label: { summary }.buttonStyle(.plain)
                }.padding()
            }
            .background(Theme.bg)
            .navigationTitle("المذاكرة")
            .toolbar {
                NavigationLink { StatsView() } label: { Image(systemName: "chart.bar.fill") }.accessibilityLabel("الإحصائيات")
            }
        }
    }

    private var timerBlock: some View {
        let t = store.timer
        return TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let left = t.phase == .idle ? Double(store.data.settings.batchMinutes * 60) : t.remaining(at: ctx.date)
            VStack(spacing: 14) {
                ECGLine(color: t.phase == .rest ? .cyan : Theme.green).frame(height: 60)
                Text(t.phase == .rest ? "فاصل" : "دفعة مذاكرة").font(.headline).foregroundStyle(Theme.dim)
                Text(clock(left)).font(.system(size: clockSize, weight: .bold, design: .rounded)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .environment(\.layoutDirection, .leftToRight)
                    .accessibilityLabel("باقي \(Ar.minutes(Int(left) / 60))")
                ProgressView(value: t.phase == .idle ? 0 : max(0, min(1, 1 - left / max(1, t.length)))).tint(Theme.red).accessibilityHidden(true)
                Adaptive(spacing: 14) {
                    Button(t.phase == .idle ? "ابدأ" : t.isRunning ? "إيقاف مؤقت" : "كمّل") {
                        if t.phase == .idle { store.startStudy() } else { store.pauseOrResume() }
                    }.buttonStyle(.borderedProminent).tint(Theme.red).foregroundStyle(.white)
                    if t.phase != .idle {
                        Button(t.phase == .study ? "إنهاء وحفظ" : "إنهاء الفاصل") { store.stopStudy() }.buttonStyle(.bordered).tint(.white)
                    }
                    if t.phase == .study {
                        Button("تصفير") { store.resetStudy() }.buttonStyle(.bordered).tint(.white).accessibilityHint("يلغي الدفعة بدون حفظ وقتها")
                    }
                }.controlSize(.large).font(.headline)
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: store.timer.isRunning)
    }

    /// What this batch is for, so the statistics know where the time went.
    private var subject: some View {
        Card {
            Adaptive {
                Text("أذاكر لـ").frame(maxWidth: .infinity, alignment: .leading)
                Menu {
                    Button("بدون مادة") { pick(nil, nil) }
                    Section("الاختبارات والمواعيد") {
                        ForEach(store.data.deadlines.upcoming(at: Date())) { d in Button(d.shortTitle) { pick(d.id, d.courseID) } }
                    }
                    Section("المواد") {
                        ForEach(store.data.currentSemester?.courses ?? []) { c in Button(c.code) { pick(nil, c.id) } }
                    }
                } label: {
                    Label(store.subjectName(deadline: store.timer.deadlineID, course: store.timer.courseID) ?? "اختر", systemImage: "chevron.up.chevron.down")
                        .font(.headline).foregroundStyle(Theme.green)
                }
                // Changing the subject halfway would move the whole batch to the new one.
                .disabled(store.timer.phase == .study && (store.timer.courseID != nil || store.timer.deadlineID != nil))
            }
        }
    }
    private func pick(_ d: UUID?, _ c: UUID?) { store.timer.deadlineID = d; store.timer.courseID = c }

    private var lengths: some View {
        Card {
            VStack(spacing: 10) {
                Stepper("مدة الدفعة: \(Ar.minutes(store.data.settings.batchMinutes))", value: $store.data.settings.batchMinutes, in: 15...60, step: 5)
                Stepper("الفاصل: \(Ar.minutes(store.data.settings.breakMinutes))", value: $store.data.settings.breakMinutes, in: 5...20, step: 5)
                Text("المؤقت يكمل صح حتى لو قفلت الجوال، ويوصلك تنبيه عند نهاية الدفعة والفاصل.")
                    .font(.caption).foregroundStyle(Theme.dim).frame(maxWidth: .infinity, alignment: .leading)
            }.disabled(store.timer.phase != .idle)
        }
    }
    private var summary: some View {
        let logs = store.data.logs, now = Date()
        return Adaptive {
            Tile(title: "اليوم", minutes: Stats.today(logs, now: now))
            Tile(title: "هذا الأسبوع", minutes: Stats.thisWeek(logs, now: now))
            Tile(title: "أيام متتالية", value: "\(Stats.streak(logs, now: now).current)", color: Theme.amber)
        }
    }
    private func clock(_ s: Double) -> String {
        let n = Int(s.rounded(.up))
        return "\(n / 60 < 10 ? "0" : "")\(n / 60):\(n % 60 < 10 ? "0" : "")\(n % 60)"
    }
}

struct StatsView: View {
    @EnvironmentObject var store: Store
    enum Range: String, CaseIterable { case week = "7 أيام", weeks = "8 أسابيع" }
    @State private var range: Range = .week
    @State private var adding = false

    var body: some View {
        let logs = store.data.logs, now = Date()
        let bars = range == .week ? Stats.days(logs, last: 7, now: now) : Stats.weeks(logs, last: 8, now: now)
        let from = bars.first?.date ?? now
        let streak = Stats.streak(logs, now: now)
        let shares = Stats.bySubject(logs.filter { $0.start >= from }, in: store.data)
        List {
            Group {
                Adaptive {
                    Tile(title: "اليوم", minutes: Stats.today(logs, now: now))
                    Tile(title: "هذا الأسبوع", minutes: Stats.thisWeek(logs, now: now))
                }
                Adaptive {
                    Tile(title: "أيام متتالية", value: Ar.days(streak.current), color: Theme.amber)
                    Tile(title: "أطول سلسلة", value: Ar.days(streak.best), color: Theme.amber)
                }
            }.listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0)).listRowBackground(Color.clear).listRowSeparator(.hidden)

            Section {
                Picker("المدة", selection: $range) { ForEach(Range.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                chart(bars)
            } footer: { Text("يوم السلسلة ينحسب إذا ذاكرت 10 دقائق أو أكثر.") }
            .listRowBackground(Theme.card)

            Section("حسب المادة (\(range.rawValue))") {
                if shares.isEmpty { Text("ما فيه مذاكرة مسجلة في هذي المدة").foregroundStyle(Theme.dim) }
                let top = max(1, shares.first?.minutes ?? 1)
                ForEach(shares) { s in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack { Text(s.name).bold(); Spacer(); Text(Fmt.duration(minutes: s.minutes)).foregroundStyle(Theme.green).accessibilityLabel(Fmt.spoken(minutes: s.minutes)) }
                        ProgressView(value: Double(s.minutes), total: Double(top)).tint(Theme.green).accessibilityHidden(true)
                    }.accessibilityElement(children: .combine)
                }
            }.listRowBackground(Theme.card)

            exams

            Section("السجل") {
                if logs.isEmpty { Text("أول دفعة تخلصها بتظهر هنا").foregroundStyle(Theme.dim) }
                let recent = Array(logs.sorted { $0.start > $1.start }.prefix(50))
                ForEach(recent) { l in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(Stats.name(l, in: store.data))
                            Text(Fmt.dayTime(l.start)).font(.caption).foregroundStyle(Theme.dim)
                        }
                        Spacer()
                        Text(Fmt.duration(minutes: l.minutes)).accessibilityLabel(Fmt.spoken(minutes: l.minutes))
                    }.accessibilityElement(children: .combine)
                }
                .onDelete { idx in
                    let ids = Set(idx.map { recent[$0].id })
                    store.data.logs.removeAll { ids.contains($0.id) }
                }
            }.listRowBackground(Theme.card)
        }
        .plannerList()
        .navigationTitle("إحصائيات المذاكرة").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button { adding = true } label: { Image(systemName: "plus.circle.fill") }.accessibilityLabel("إضافة وقت يدويًا") }
        .sheet(isPresented: $adding) { AddLogView() }
    }

    private func chart(_ bars: [Bar]) -> some View {
        Chart(bars) { b in
            BarMark(x: .value("التاريخ", label(b.date)), y: .value("الدقائق", b.minutes))
                .foregroundStyle(Theme.green).cornerRadius(4)
                .annotation(position: .top) {
                    if b.minutes > 0 { Text("\(b.minutes)").font(.caption2.bold()).foregroundStyle(.white) }
                }
                .accessibilityLabel(label(b.date)).accessibilityValue(Ar.minutes(b.minutes))
        }
        .chartYAxis { AxisMarks { AxisGridLine().foregroundStyle(Theme.line); AxisValueLabel().foregroundStyle(Theme.dim) } }
        .chartXAxis { AxisMarks { AxisValueLabel().foregroundStyle(Theme.dim) } }
        .chartYAxisLabel("دقيقة")
        .frame(height: 200).padding(.vertical, 8)
        .dynamicTypeSize(...DynamicTypeSize.xLarge) // seven day names have to share one row
    }
    private func label(_ d: Date) -> String { (range == .week ? Fmt.dayShort : Fmt.dayMonth).string(from: d) }

    @ViewBuilder private var exams: some View {
        let list = store.data.deadlines.filter { $0.kind == .exam }.sorted { $0.date < $1.date }
            .map { ($0, Stats.minutes(for: $0, logs: store.data.logs)) }.filter { $0.1 > 0 || $0.0.date > Date() }
        if !list.isEmpty {
            Section("وقتك لكل اختبار") {
                ForEach(list, id: \.0.id) { d, m in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(d.shortTitle)
                            Text(d.date > Date() ? "بعد \(Fmt.remaining(to: d.date))" : "انتهى").font(.caption).foregroundStyle(Theme.dim)
                        }
                        Spacer()
                        Text(Fmt.duration(minutes: m)).bold().foregroundStyle(m > 0 ? Theme.green : Theme.amber).accessibilityLabel(Fmt.spoken(minutes: m))
                    }.accessibilityElement(children: .combine)
                }
            }.listRowBackground(Theme.card)
        }
    }
}

/// For time studied without the timer.
struct AddLogView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var start = Date().addingTimeInterval(-3600)
    @State private var minutes = 35
    @State private var course: UUID?
    var body: some View {
        NavigationStack {
            Form {
                Picker("المادة", selection: $course) {
                    Text("بدون").tag(UUID?.none)
                    ForEach(store.data.currentSemester?.courses ?? []) { Text($0.code).tag(UUID?.some($0.id)) }
                }
                DatePicker("البداية", selection: $start, in: ...Date())
                Stepper(Ar.minutes(minutes), value: $minutes, in: 5...300, step: 5)
            }
            .plannerList().navigationTitle("إضافة وقت مذاكرة").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("حفظ") { store.add(StudyLog(start: start, seconds: minutes * 60, courseID: course)); dismiss() }
                }
            }
        }
    }
}
