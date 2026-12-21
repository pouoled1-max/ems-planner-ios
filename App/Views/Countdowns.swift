import SwiftUI

struct CountdownCard: View {
    @Environment(\.dynamicTypeSize) private var size
    let deadline: Deadline
    var now: Date
    var big = false
    var pinned = false
    var body: some View {
        let progress = deadline.progress(at: now)
        Card(tint: deadline.priority == .high ? Theme.red : Theme.line) {
            VStack(alignment: .leading, spacing: 8) {
                Adaptive(spacing: 6) {
                    Tag(text: deadline.kind.rawValue)
                    if deadline.priority == .high { Tag(text: "أولوية عالية", fill: Theme.amber, ink: .black) }
                    if pinned { Image(systemName: "pin.fill").font(.caption).foregroundStyle(Theme.amber).accessibilityLabel("مثبت") }
                    if !size.isAccessibilitySize { Spacer() }
                    Text(Fmt.short.string(from: deadline.date)).foregroundStyle(Theme.dim)
                }
                Text(Fmt.rtl(deadline.title)).font(big ? .title2.bold() : .headline)
                if !deadline.detail.isEmpty { Text(deadline.detail).foregroundStyle(Theme.dim) }
                Text(deadline.date > now ? "باقي \(Fmt.remaining(to: deadline.date, from: now))" : "وصل الموعد")
                    .font(big ? .title.bold() : .title3.bold()).foregroundStyle(Theme.green)
                    .monospacedDigit().minimumScaleFactor(0.6).lineLimit(2)
                ProgressView(value: progress).tint(Theme.red)
                    .accessibilityLabel("الوقت المنقضي").accessibilityValue("\(Int(progress * 100)) بالمئة")
                Adaptive(spacing: 4) {
                    Text("من \(Fmt.short.string(from: deadline.effectiveStart))")
                    if !size.isAccessibilitySize { Spacer() }
                    if !deadline.chapters.isEmpty {
                        Text("الفصول: \(deadline.chapters.filter(\.isDone).count) من \(deadline.chapters.count)")
                        if !size.isAccessibilitySize { Spacer() }
                    }
                    Text("مضى \(Int(progress * 100))%")
                }.font(.caption).foregroundStyle(Theme.dim)
            }.accessibilityElement(children: .combine)
        }
    }
}

struct DeadlinesView: View {
    @EnvironmentObject var store: Store
    @AppStorage("countdownSort") private var byPriority = false
    @State private var adding = false
    var body: some View {
        NavigationStack {
            TimelineView(.everyMinute) { ctx in
                let now = ctx.date
                let past = store.data.deadlines.filter { $0.date <= now }.sorted { $0.date > $1.date }
                List {
                    Picker("الترتيب", selection: $byPriority) {
                        Text("الأقرب").tag(false)
                        Text("الأهم").tag(true)
                    }.pickerStyle(.segmented).listRowBackground(Color.clear).listRowSeparator(.hidden)
                    ForEach(upcoming(now)) { d in
                        ZStack {
                            CountdownCard(deadline: d, now: now, pinned: store.data.settings.pinnedID == d.id)
                            NavigationLink { DeadlineDetailView(deadline: d) } label: { EmptyView() }.opacity(0)
                        }
                        .listRowBackground(Color.clear).listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                        .swipeActions(edge: .leading) {
                            Button { store.togglePin(d) } label: { Label(store.data.settings.pinnedID == d.id ? "إلغاء التثبيت" : "تثبيت", systemImage: "pin") }.tint(.orange)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { store.delete(d) } label: { Label("حذف", systemImage: "trash") }.tint(.red)
                        }
                    }
                    if upcoming(now).isEmpty {
                        ContentUnavailableView("ما عندك مواعيد قادمة", systemImage: "timer", description: Text("أضف اختبارًا أو موعدًا من زر +"))
                            .listRowBackground(Color.clear)
                    }
                    if !past.isEmpty {
                        Section("انتهت") {
                            ForEach(past) { d in
                                NavigationLink { DeadlineDetailView(deadline: d) } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(Fmt.rtl(d.title))
                                        Text(Fmt.date.string(from: d.date)).font(.caption).foregroundStyle(Theme.dim)
                                    }
                                }
                                .listRowBackground(Theme.card)
                                .swipeActions {
                                    Button(role: .destructive) { store.delete(d) } label: { Label("حذف", systemImage: "trash") }.tint(.red)
                                }
                            }
                        }
                    }
                }
                .listStyle(.plain).plannerList()
            }
            .navigationTitle("العدّاد التنازلي")
            .toolbar {
                Button { adding = true } label: { Image(systemName: "plus.circle.fill") }.accessibilityLabel("موعد جديد")
            }
            .sheet(isPresented: $adding) { DeadlineEditor() }
            .sensoryFeedback(.selection, trigger: store.data.settings.pinnedID)
        }
    }
    private func upcoming(_ now: Date) -> [Deadline] {
        let list = store.data.deadlines.upcoming(at: now)
        guard byPriority else { return list }
        return list.sorted { ($1.priority.rawValue, $0.date) < ($0.priority.rawValue, $1.date) }
    }
}

struct DeadlineEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var d: Deadline
    @State private var start: Date
    @State private var courseTouched = false
    private let isNew: Bool

    init(_ existing: Deadline? = nil) {
        isNew = existing == nil
        let tomorrow = Cal.at(minuteOfDay: 9 * 60, on: Cal.adding(days: 1, to: Date()))
        let base = existing ?? Deadline(title: "", date: tomorrow, startDate: Cal.startOfDay(Date()))
        _d = State(initialValue: base)
        _start = State(initialValue: base.effectiveStart)
    }
    private var title: String { d.title.trimmingCharacters(in: .whitespaces) }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("العنوان", text: $d.title)
                    TextField("تفاصيل (قاعة، مكان…)", text: $d.detail)
                    Picker("النوع", selection: $d.kind) {
                        ForEach(Deadline.Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    Picker("المادة", selection: Binding { d.courseID } set: { d.courseID = $0; courseTouched = true }) {
                        Text("بدون").tag(UUID?.none)
                        ForEach(store.data.currentSemester?.courses ?? []) { Text($0.code).tag(UUID?.some($0.id)) }
                    }
                }
                Section {
                    DatePicker("الموعد", selection: $d.date)
                    DatePicker("بداية العد", selection: $start, in: ...d.date, displayedComponents: .date)
                    Picker("الأولوية", selection: $d.priority) {
                        ForEach(Deadline.Priority.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                } footer: { Text("شريط التقدم يمتلئ من بداية العد إلى الموعد.") }
            }
            .plannerList()
            .navigationTitle(isNew ? "موعد جديد" : "تعديل الموعد").navigationBarTitleDisplayMode(.inline)
            .onChange(of: d.title) { _, new in
                if isNew && !courseTouched { d.courseID = store.data.currentSemester?.courses.first { new.localizedCaseInsensitiveContains($0.code) }?.id }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("حفظ") {
                        d.title = title
                        d.startDate = start
                        store.save(d); dismiss()
                    }.disabled(title.isEmpty)
                }
            }
        }
    }
}

struct DeadlineDetailView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    private let original: Deadline
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var newChapters = 5
    @State private var done = 0
    init(deadline: Deadline) { original = deadline }

    var body: some View {
        let binding = store.binding(original)
        let d = binding.wrappedValue
        TimelineView(.everyMinute) { ctx in
            let plan = StudyPlan(for: d, now: ctx.date)
            List {
                CountdownCard(deadline: d, now: ctx.date, big: true, pinned: store.data.settings.pinnedID == d.id)
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                Section {
                    LabeledContent("ذاكرت له") {
                        let m = Stats.minutes(for: d, logs: store.data.logs)
                        Text(Fmt.duration(minutes: m)).foregroundStyle(Theme.green).bold().accessibilityLabel(Fmt.spoken(minutes: m))
                    }
                    Button { startTimer(d) } label: { Label("ابدأ دفعة مذاكرة", systemImage: "play.fill") }
                        .disabled(store.timer.phase != .idle)
                    Button { store.togglePin(d) } label: {
                        Label(store.data.settings.pinnedID == d.id ? "إلغاء التثبيت" : "ثبّته أول عدّاد في التطبيق والودجت", systemImage: "pin.fill")
                    }
                }.listRowBackground(Theme.card)

                if d.date > ctx.date { chapters(binding); if !d.chapters.isEmpty { planSection(plan, binding) } }
            }
            .plannerList()
        }
        .navigationTitle(d.shortTitle).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu {
                Button { editing = true } label: { Label("تعديل", systemImage: "pencil") }
                Button(role: .destructive) { confirmDelete = true } label: { Label("حذف", systemImage: "trash") }
            } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("خيارات")
        }
        .sheet(isPresented: $editing) { DeadlineEditor(d) }
        .confirmationDialog("حذف \(d.title)؟", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("حذف", role: .destructive) { dismiss(); store.delete(d) }
        }
        .sensoryFeedback(.impact, trigger: done)
    }

    private func startTimer(_ d: Deadline) {
        store.timer.deadlineID = d.id
        store.timer.courseID = d.courseID
        store.startStudy()
        store.tab = .study
    }

    @ViewBuilder private func chapters(_ d: Binding<Deadline>) -> some View {
        Section {
            ForEach(d.wrappedValue.chapters) { chapter in
                let binding = store.chapter(chapter, in: d.wrappedValue.id)
                let ch = binding.wrappedValue
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: ch.isDone ? "checkmark.circle.fill" : "book.closed").foregroundStyle(ch.isDone ? Theme.green : Theme.dim)
                            .accessibilityLabel(ch.isDone ? "مكتمل" : "غير مكتمل")
                        TextField("اسم الفصل", text: binding.title)
                        Text("\(min(ch.doneDates.count, ch.batches))/\(ch.batches)").foregroundStyle(Theme.dim).monospacedDigit()
                            .accessibilityLabel("\(ch.doneDates.count) من \(ch.batches) دفعات")
                    }
                    HStack {
                        Stepper("الدفعات", value: binding.batches, in: max(1, ch.doneDates.count)...10).font(.caption).foregroundStyle(Theme.dim)
                        if !ch.doneDates.isEmpty {
                            Button { store.undoBatch(ch.id, in: d.wrappedValue.id) } label: { Image(systemName: "arrow.uturn.backward") }
                                .buttonStyle(.borderless).accessibilityLabel("تراجع عن آخر دفعة")
                        }
                    }
                }
            }
            .onDelete { idx in
                let ids = Set(idx.map { d.wrappedValue.chapters[$0].id })
                d.wrappedValue.chapters.removeAll { ids.contains($0.id) }
            }
            Stepper("أضف \(Ar.chapters(newChapters))", value: $newChapters, in: 1...30)
            Button {
                let n = d.wrappedValue.chapters.count
                d.wrappedValue.chapters += (1...newChapters).map { Chapter(title: "الفصل \(n + $0)") }
                done += 1
            } label: { Label("إضافة", systemImage: "plus") }
        } header: { Text("الفصول") } footer: {
            Text("عدّل اسم كل فصل وعدد الدفعات التي يحتاجها. الدفعة \(Ar.minutes(store.data.settings.batchMinutes)).")
        }.listRowBackground(Theme.card)
    }

    @ViewBuilder private func planSection(_ plan: StudyPlan, _ d: Binding<Deadline>) -> some View {
        let s = store.data.settings
        Section {
            if plan.isTight {
                Label("الوقت ضيق: فيه يوم يحتاج \(Ar.batches(plan.busiest)). قلل الدفعات وابدأ بالأهم.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(Theme.amber)
            }
            if plan.totalLeft == 0 { Label("خلصت كل الفصول", systemImage: "checkmark.seal.fill").foregroundStyle(Theme.green) }
            Toggle("آخر يوم للمراجعة", isOn: d.reviewDay).tint(Theme.onGreen)
            ForEach(plan.days.filter { !$0.batches.isEmpty || $0.isReview }) { day in
                VStack(alignment: .leading, spacing: 6) {
                    Adaptive {
                        Text(Cal.g.isDateInToday(day.date) ? "اليوم" : Fmt.weekday.string(from: day.date)).font(.subheadline.bold())
                            .frame(maxWidth: .infinity, alignment: .leading)
                        let m = StudyPlan.minutes(batches: day.batches.count, batch: s.batchMinutes, rest: s.breakMinutes)
                        Text(Fmt.rtl(day.isReview ? "مراجعة شاملة" : Ar.batches(day.batches.count) + " · " + Fmt.duration(minutes: m)))
                            .accessibilityLabel(day.isReview ? "مراجعة شاملة" : Ar.batches(day.batches.count) + "، " + Fmt.spoken(minutes: m))
                            .font(.caption).foregroundStyle(Theme.green)
                    }
                    if Cal.g.isDateInToday(day.date) {
                        ForEach(day.batches) { b in BatchRow(batch: b, enabled: plan.isNext(b)) { store.finish(b, in: d.wrappedValue.id); done += 1 } }
                    } else if !day.isReview {
                        Text(summary(day.batches)).font(.subheadline).foregroundStyle(Theme.dim)
                    }
                }
            }
        } header: { Text("الخطة المقترحة") } footer: {
            Text("كل دفعة \(Ar.minutes(s.batchMinutes))، وبعدها فاصل \(Ar.minutes(s.breakMinutes))، وفاصل \(Ar.minutes(max(s.breakMinutes, StudyPlan.longBreak))) بعد كل 4 دفعات. ويوم المراجعة يُلغى إذا صار الجدول ثقيلًا بدونه. الخطة تنحسب من جديد حسب المتبقي كل يوم.")
        }.listRowBackground(Theme.card)
    }
    private func summary(_ list: [PlanBatch]) -> String {
        var out: [(String, Int)] = []
        for b in list { if out.last?.0 == b.chapter { out[out.count - 1].1 += 1 } else { out.append((b.chapter, 1)) } }
        return out.map { $0.1 > 1 ? "\($0.0) ×\($0.1)" : $0.0 }.joined(separator: "، ")
    }
}
