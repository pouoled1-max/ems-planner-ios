import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: Store
    private let clock = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    var body: some View {
        TabView(selection: $store.tab) {
            TodayView().tabItem { Label("اليوم", systemImage: "sun.max.fill") }.tag(Store.Tab.today)
            DeadlinesView().tabItem { Label("العدّاد", systemImage: "timer") }.tag(Store.Tab.countdown)
            StudyView().tabItem { Label("مذاكرة", systemImage: "brain.head.profile") }.tag(Store.Tab.study)
            ScheduleView().tabItem { Label("الجدول", systemImage: "calendar") }.tag(Store.Tab.schedule)
            GradesView().tabItem { Label("الدرجات", systemImage: "graduationcap.fill") }.tag(Store.Tab.grades)
        }
        .onReceive(clock) { if store.timer.isRunning { store.tick($0) } }
        .sensoryFeedback(.success, trigger: store.data.logs.count)
        .alert("EMSPlanner", isPresented: Binding { store.message != nil } set: { if !$0 { store.message = nil } }) {
            Button("حسنًا") {}
        } message: { Text(store.message ?? "") }
        .task {
            guard !store.isDemo, ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
            // Permission may arrive after the first scheduling pass, so schedule again.
            if await Notifier.shared.requestPermission() { store.begin() }
        }
    }
}

// MARK: - اليوم
struct TodayView: View {
    @EnvironmentObject var store: Store
    @State private var showSettings = false
    var body: some View {
        NavigationStack {
            TimelineView(.everyMinute) { ctx in
                ScrollView {
                    VStack(spacing: 16) {
                        ECGLine().frame(height: 60)
                        QuoteCard(date: ctx.date)
                        RenewalCard(now: ctx.date)
                        if let next = store.data.leading(at: ctx.date) {
                            NavigationLink(value: next.id) {
                                CountdownCard(deadline: next, now: ctx.date, big: true, pinned: store.data.settings.pinnedID == next.id)
                            }.buttonStyle(.plain)
                        }
                        TodayPlanCard(now: ctx.date)
                        lecturesCard(ctx.date)
                        if let uni = UniversityEvent.all.first(where: { $0.start > ctx.date }) { universityCard(uni, ctx.date) }
                    }.padding()
                }
            }
            .background(Theme.bg)
            // Opened by id, so the page stays on this exam even if another one becomes first.
            .navigationDestination(for: UUID.self) { id in
                if let d = store.data.deadlines.first(where: { $0.id == id }) { DeadlineDetailView(deadline: d) }
            }
            .navigationTitle("مواعيدي")
            .toolbar {
                Button { showSettings = true } label: { Image(systemName: "gearshape.fill") }.accessibilityLabel("الإعدادات")
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
    }

    private func lecturesCard(_ now: Date) -> some View {
        let weekday = Cal.g.component(.weekday, from: now)
        let today = store.data.lectures.filter { $0.weekday == weekday }.sorted { $0.startMinutes < $1.startMinutes }
        let next = store.data.lectures.map { ($0, $0.nextOccurrence(from: now)) }.min { $0.1 < $1.1 }
        return Card {
            VStack(alignment: .leading, spacing: 10) {
                Text("محاضرات اليوم").font(.headline)
                if today.isEmpty { Text("ما عندك محاضرات اليوم").foregroundStyle(Theme.dim) }
                ForEach(today) { LectureRow(lecture: $0) }
                if let next {
                    Divider()
                    Text("المحاضرة الجاية: \(next.0.subject) — بعد \(Fmt.remaining(to: next.1, from: now))").foregroundStyle(Theme.green)
                }
            }
        }
    }
    private func universityCard(_ uni: UniversityEvent, _ now: Date) -> some View {
        Card {
            HStack(spacing: 12) {
                Image(systemName: uni.icon).foregroundStyle(Theme.redText).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(uni.title).font(.headline)
                    Text("\(Fmt.date.string(from: uni.start)) — بعد \(Fmt.remaining(to: uni.start, from: now))").font(.subheadline).foregroundStyle(Theme.dim)
                }
            }.accessibilityElement(children: .combine)
        }
    }
}

struct QuoteCard: View {
    var date: Date
    var body: some View {
        let quote = DailyQuote.on(date)
        Card {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "quote.opening").foregroundStyle(Theme.redText).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("عبارة اليوم").font(.caption.bold()).foregroundStyle(Theme.dim)
                    Text(quote).font(.headline).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .environment(\.layoutDirection, DailyQuote.isArabic(quote) ? .rightToLeft : .leftToRight)
                }
            }.accessibilityElement(children: .combine)
        }
    }
}

struct RenewalCard: View {
    @EnvironmentObject var store: Store
    var now: Date
    var body: some View {
        if store.data.settings.renewalReminder, let expiry = store.expiry, expiry.timeIntervalSince(now) < 2 * 86400 {
            Card(tint: Theme.amber) {
                VStack(alignment: .leading, spacing: 10) {
                    Label(expiry > now ? "ينتهي التوقيع بعد \(Fmt.remaining(to: expiry, from: now))" : "متى جددت التوقيع؟",
                          systemImage: "exclamationmark.triangle.fill").font(.headline).foregroundStyle(Theme.amber)
                    Text(expiry > now ? "افتح SideStore واضغط Refresh، ثم أكّد هنا عشان ينضبط التذكير الجاي."
                                      : "التاريخ المعروف انتهى والتطبيق شغال، يعني تجدد. جدّده الآن من SideStore ثم أكّد.")
                        .font(.subheadline).foregroundStyle(Theme.dim)
                    Button("جددت اليوم") { store.confirmRenewed() }.buttonStyle(.borderedProminent).tint(Theme.red)
                }
            }
        }
    }
}

/// Today's batches from every exam that has chapters.
struct TodayPlanCard: View {
    @EnvironmentObject var store: Store
    var now: Date
    @State private var done = 0
    var body: some View {
        let plans = store.data.deadlines.upcoming(at: now)
            .filter { !$0.chapters.isEmpty }
            .map { ($0, StudyPlan(for: $0, now: now)) }
            .filter { !$0.1.today.isEmpty || $0.1.reviewToday }
        if !plans.isEmpty {
            let n = plans.reduce(0) { $0 + $1.1.today.count }
            let s = store.data.settings
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    Adaptive {
                        Text("خطة اليوم").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                        if n > 0 {
                            let m = StudyPlan.minutes(batches: n, batch: s.batchMinutes, rest: s.breakMinutes)
                            Text(Fmt.rtl(Ar.batches(n) + " · " + Fmt.duration(minutes: m))).font(.subheadline).foregroundStyle(Theme.dim)
                                .accessibilityLabel(Ar.batches(n) + "، " + Fmt.spoken(minutes: m))
                        }
                    }
                    if n > StudyPlan.heavyDay {
                        Label("اليوم ثقيل. ابدأ بالأقرب، أو قلل دفعات بعض الفصول.", systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline).foregroundStyle(Theme.amber)
                    }
                    ForEach(plans, id: \.0.id) { d, plan in
                        Text(d.shortTitle).font(.subheadline.bold()).foregroundStyle(Theme.redText)
                        ForEach(plan.today) { b in
                            BatchRow(batch: b, enabled: plan.isNext(b)) { store.finish(b, in: d.id); done += 1 }
                        }
                        if plan.reviewToday { Label("مراجعة شاملة", systemImage: "arrow.triangle.2.circlepath").foregroundStyle(Theme.green) }
                    }
                }
            }.sensoryFeedback(.impact, trigger: done)
        }
    }
}

struct BatchRow: View {
    var batch: PlanBatch
    var enabled = true
    var finish: () -> Void
    var body: some View {
        Button(action: finish) {
            HStack(spacing: 10) {
                Image(systemName: "circle").foregroundStyle(enabled ? Theme.green : Theme.dim)
                Text(batch.chapter).frame(maxWidth: .infinity, alignment: .leading)
                if batch.of > 1 { Text("\(batch.part) من \(batch.of)").font(.caption).foregroundStyle(Theme.dim) }
            }.contentShape(Rectangle()).frame(minHeight: 32)
        }
        .buttonStyle(.plain).disabled(!enabled)
        .accessibilityLabel("\(batch.chapter)، دفعة \(batch.part) من \(batch.of)")
        .accessibilityHint("اضغط مرتين إذا خلصتها")
    }
}
