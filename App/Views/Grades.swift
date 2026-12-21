import SwiftUI

struct GradesView: View {
    @EnvironmentObject var store: Store
    @State private var addingSemester = false
    @State private var name = ""
    var body: some View {
        NavigationStack {
            List {
                let current = store.data.currentSemester
                Group {
                    Adaptive {
                        Tile(title: "معدل الفصل التقديري", value: text(GPA.of(current?.courses ?? [])))
                        Tile(title: "التراكمي التقديري", value: hasHistory ? text(GPA.cumulative(store.data)) : "أدخل السابق", color: Theme.amber)
                    }
                    let missing = GPA.of(current?.courses ?? [])?.missingHours ?? []
                    if !missing.isEmpty {
                        Label("أدخل ساعات \(missing.joined(separator: "، ")) عشان تدخل في المعدل.", systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline).foregroundStyle(Theme.amber)
                    }
                }.listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0)).listRowBackground(Color.clear).listRowSeparator(.hidden)
                if let current { SemesterSection(id: current.id) }
                let old = store.data.semesters.filter { $0.id != current?.id }
                if !old.isEmpty {
                    Section("الفصول السابقة") {
                        ForEach(old.reversed()) { s in
                            NavigationLink { SemesterView(id: s.id) } label: {
                                HStack { Text(s.name); Spacer(); Text(text(GPA.of(s.courses))).bold().foregroundStyle(Theme.green) }
                            }
                        }
                    }.listRowBackground(Theme.card)
                }
                Section {
                    Button { name = ""; addingSemester = true } label: { Label("فصل دراسي جديد", systemImage: "plus") }
                    NavigationLink("المعدل قبل هذي الفصول") { PriorGPAView() }
                } footer: { Text("المعدل من 5 على سلم الجامعة: ‎A+‎ من 95، ‎A‎ من 90، ‎B+‎ من 85. وهو تقديري حتى تنزل الدرجات الرسمية.") }
                .listRowBackground(Theme.card)
            }
            .plannerList()
            .navigationTitle("الدرجات")
            .alert("فصل دراسي جديد", isPresented: $addingSemester) {
                TextField("مثال: الفصل الثاني 2026/27", text: $name)
                Button("إضافة") {
                    guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                    let s = Semester(name: name)
                    store.data.semesters.append(s)
                    store.data.currentSemesterID = s.id
                }
                Button("إلغاء", role: .cancel) {}
            } message: { Text("يصير هو الفصل الحالي، والفصل السابق يبقى في السجل.") }
        }
    }
    /// One semester alone is not a cumulative GPA, so ask for the earlier one instead of showing it.
    private var hasHistory: Bool { ((store.data.settings.priorHours ?? 0) > 0 && store.data.settings.priorGPA != nil) || store.data.semesters.filter { (GPA.of($0.courses)?.hours ?? 0) > 0 }.count > 1 }
    private func text(_ g: GPA?) -> String {
        guard let g, g.hours > 0 else { return "—" }
        return String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), g.value)
    }
}

struct SemesterView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @State private var confirm = false
    var body: some View {
        List {
            SemesterSection(id: id)
            Section {
                Button("اجعله الفصل الحالي") { store.data.currentSemesterID = id; dismiss() }
                Button("حذف الفصل", role: .destructive) { confirm = true }.tint(Theme.redText)
            }.listRowBackground(Theme.card)
        }
        .plannerList()
        .navigationTitle(store.data.semesters.first { $0.id == id }?.name ?? "").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("حذف الفصل مع كل درجاته؟", isPresented: $confirm, titleVisibility: .visible) {
            Button("حذف", role: .destructive) { dismiss(); store.data.semesters.removeAll { $0.id == id } }
        }
    }
}

struct SemesterSection: View {
    @EnvironmentObject var store: Store
    let id: UUID
    @State private var adding = false
    @State private var code = ""
    var body: some View {
        if let i = store.data.semesters.firstIndex(where: { $0.id == id }) {
            Section(store.data.semesters[i].name) {
                ForEach(store.data.semesters[i].courses) { c in
                    NavigationLink { CourseView(course: c) } label: { CourseRow(course: c) }
                }
                .onDelete { idx in
                    if let i = store.data.semesters.firstIndex(where: { $0.id == id }) { store.data.semesters[i].courses.remove(atOffsets: idx) }
                }
                Button { code = ""; adding = true } label: { Label("إضافة مادة", systemImage: "plus") }
            .alert("مادة جديدة", isPresented: $adding) {
                TextField("رمز المادة", text: $code)
                Button("إضافة") {
                    let c = code.trimmingCharacters(in: .whitespaces)
                    if !c.isEmpty, let i = store.data.semesters.firstIndex(where: { $0.id == id }) { store.data.semesters[i].courses.append(Course(code: c)) }
                }
                Button("إلغاء", role: .cancel) {}
            }
            }.listRowBackground(Theme.card)
        }
    }
}

struct CourseRow: View {
    let course: Course
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(course.code).font(.headline)
                if !course.name.isEmpty { Text(course.name).font(.caption).foregroundStyle(Theme.dim) }
                Text(status).font(.caption).foregroundStyle(Theme.dim)
            }
            Spacer()
            Text(course.letter?.rawValue ?? "—").font(.title2.bold()).foregroundStyle(course.letter == nil ? Theme.dim : Theme.green)
                .environment(\.layoutDirection, .leftToRight)
        }.accessibilityElement(children: .combine)
    }
    private var status: String {
        if course.finalLetter != nil { return "الدرجة النهائية" }
        guard let p = course.percent else { return "ما فيه درجات" }
        return "\(Fmt.number(course.earned)) من \(Fmt.number(course.possible)) (\(Int(p.rounded()))%)"
    }
}

struct CourseView: View {
    @EnvironmentObject var store: Store
    let course: Course
    @State private var editing: GradeItem?
    @State private var adding = false
    var body: some View {
        let b = store.binding(course)
        let c = b.wrappedValue
        List {
            Section {
                TextField("رمز المادة", text: b.code)
                TextField("اسم المادة", text: b.name)
                LabeledContent("الساعات المعتمدة") { NumberField(title: "مثال: 3", value: b.hours) }
            }.listRowBackground(Theme.card)
            Section {
                ForEach(c.items) { i in
                    Button { editing = i } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(i.title.isEmpty ? "درجة" : i.title)
                                Text(Fmt.short.string(from: i.date)).font(.caption).foregroundStyle(Theme.dim)
                            }
                            Spacer()
                            Text("\(Fmt.number(i.score)) من \(Fmt.number(i.outOf))").bold().foregroundStyle(Theme.green)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                .onDelete { b.wrappedValue.items.remove(atOffsets: $0) }
                Button { adding = true } label: { Label("إضافة درجة", systemImage: "plus") }
            } header: { Text("الدرجات المرصودة") } footer: { Text(footer(c)) }
            .listRowBackground(Theme.card)
            Section {
                Picker("الدرجة النهائية", selection: b.finalLetter) {
                    Text("لم تنزل").tag(Letter?.none)
                    ForEach(Letter.allCases, id: \.self) { Text($0.rawValue).tag(Letter?.some($0)) }
                }
            } footer: { Text("إذا اخترتها، تُستخدم في المعدل بدل التقدير.") }.listRowBackground(Theme.card)
        }
        .plannerList().navigationTitle(c.code).navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $adding) { GradeEditor { b.wrappedValue.items.append($0) } }
        .sheet(item: $editing) { item in
            GradeEditor(item) { new in
                if let i = b.wrappedValue.items.firstIndex(where: { $0.id == new.id }) { b.wrappedValue.items[i] = new }
            }
        }
        .sensoryFeedback(.success, trigger: c.items.count)
    }
    private func footer(_ c: Course) -> String {
        guard c.possible > 0 else { return "اكتب كل درجة من وزنها، مثل 17 من 20. مجموع المادة 100." }
        if c.possible > 100.01 { return "مجموع الأوزان \(Fmt.number(c.possible))، أكثر من 100. راجع الأوزان." }
        guard let t = c.target else { return "المجموع \(Fmt.number(c.earned)) من \(Fmt.number(c.possible))." }
        if t.needed == 0 { return "ضمنت \u{200E}\(t.letter.rawValue)\u{200E}." }
        return "أعلى درجة ممكنة \u{200E}\(t.letter.rawValue)\u{200E}، وتحتاج لها \(Fmt.number(t.needed)) من \(Fmt.number(t.left)) المتبقية."
    }
}

struct GradeEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var item: GradeItem
    @State private var score: Double?
    @State private var outOf: Double?
    private let isNew: Bool
    private let save: (GradeItem) -> Void
    init(_ existing: GradeItem? = nil, save: @escaping (GradeItem) -> Void) {
        isNew = existing == nil
        _item = State(initialValue: existing ?? GradeItem(title: "", score: 0, outOf: 0))
        _score = State(initialValue: existing?.score)
        _outOf = State(initialValue: existing?.outOf)
        self.save = save
    }
    private var valid: Bool { if let score, let outOf { return outOf > 0 && score <= outOf }; return false }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("الاسم (كويز 1، ميد…)", text: $item.title)
                    LabeledContent("الدرجة") { NumberField(title: "17", value: $score) }
                    LabeledContent("من") { NumberField(title: "20", value: $outOf) }
                    DatePicker("التاريخ", selection: $item.date, displayedComponents: .date)
                } footer: {
                    if let score, let outOf, score > outOf { Text("الدرجة أكبر من الوزن.").foregroundStyle(Theme.amber) }
                }
            }
            .plannerList().navigationTitle(isNew ? "درجة جديدة" : "تعديل الدرجة").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("حفظ") {
                        item.score = score ?? 0; item.outOf = outOf ?? 0
                        save(item); dismiss()
                    }.disabled(!valid)
                }
            }
        }
    }
}

struct PriorGPAView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        List {
            Section {
                LabeledContent("المعدل التراكمي (من 5)") { NumberField(title: "4.80", value: $store.data.settings.priorGPA) }
                LabeledContent("الساعات المحسوبة") { NumberField(title: "60", value: $store.data.settings.priorHours) }
            } footer: {
                if (store.data.settings.priorGPA ?? 0) > 5 { Text("المعدل من 5.").foregroundStyle(Theme.amber) }
                else { Text("معدلك وساعاتك قبل الفصول المسجلة هنا، من بوابة الجامعة. نستخدمها لحساب التراكمي التقديري.") }
            }.listRowBackground(Theme.card)
        }.plannerList().navigationTitle("المعدل السابق").navigationBarTitleDisplayMode(.inline)
    }
}
