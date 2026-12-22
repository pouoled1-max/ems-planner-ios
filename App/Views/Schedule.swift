import SwiftUI

struct ScheduleView: View {
    @EnvironmentObject var store: Store
    @StateObject private var sync = CalendarSync()
    @State private var page: Int
    @State private var editing: Lecture?
    @State private var adding = false
    init(page: Int = 0) { _page = State(initialValue: page) }

    var body: some View {
        NavigationStack {
            TimelineView(.everyMinute) { _ in list }
            .navigationTitle(page == 0 ? "جدول المحاضرات" : page == 1 ? "تقويم الجامعة" : "Apple Calendar")
            .toolbar {
                if page == 0 { Button { adding = true } label: { Image(systemName: "plus.circle.fill") }.accessibilityLabel("محاضرة جديدة") }
            }
            .sheet(isPresented: $adding) { LectureEditor() }
            .sheet(item: $editing) { LectureEditor($0) }
            .task(id: page) { if page == 2, !store.isDemo { await sync.requestAndLoad() } }
        }
    }

    private var list: some View {
            List {
                Picker("العرض", selection: $page) {
                    Text("المحاضرات").tag(0)
                    Text("تقويم الجامعة").tag(1)
                    Text("Apple").tag(2)
                }.pickerStyle(.segmented).listRowBackground(Color.clear).listRowSeparator(.hidden)
                switch page {
                case 0: lectures
                case 1: university
                default: apple
                }
            }
            .plannerList()
    }

    @ViewBuilder private var lectures: some View {
        if let next = store.data.lectures.map({ ($0, $0.nextOccurrence()) }).min(by: { $0.1 < $1.1 }) {
            Section("المحاضرة الجاية") {
                Text("\(next.0.subject) — بعد \(Fmt.remaining(to: next.1))").foregroundStyle(Theme.green)
            }.listRowBackground(Theme.card)
        }
        ForEach(1...7, id: \.self) { wd in
            let day = store.data.lectures.filter { $0.weekday == wd }.sorted { $0.startMinutes < $1.startMinutes }
            if !day.isEmpty {
                Section(Lecture.weekdayNames[wd - 1]) {
                    ForEach(day) { l in
                        Button { editing = l } label: { LectureRow(lecture: l) }.buttonStyle(.plain).accessibilityHint("تعديل")
                    }
                    .onDelete { idx in
                        let ids = Set(idx.map { day[$0].id })
                        store.data.lectures.removeAll { ids.contains($0.id) }
                    }
                }.listRowBackground(Theme.card)
            }
        }
        if store.data.lectures.isEmpty {
            ContentUnavailableView("ما فيه محاضرات", systemImage: "books.vertical", description: Text("أضف محاضراتك الأسبوعية من زر +")).listRowBackground(Color.clear)
        }
    }

    private var university: some View {
        Section("جامعة الملك سعود 2026/27") {
            ForEach(UniversityEvent.all) { ev in
                let past = (ev.end ?? ev.start) < Date()
                HStack {
                    Image(systemName: ev.icon).foregroundStyle(Theme.redText).frame(width: 28).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ev.title)
                        Text(ev.end.map { "\(Fmt.weekday.string(from: ev.start)) ← \(Fmt.date.string(from: $0))" } ?? Fmt.date.string(from: ev.start))
                            .font(.caption).foregroundStyle(Theme.dim)
                        if ev.start > Date() { Text("بعد \(Fmt.remaining(to: ev.start))").font(.caption).foregroundStyle(Theme.green) }
                    }
                }.opacity(past ? 0.6 : 1).accessibilityElement(children: .combine)
            }
        }.listRowBackground(Theme.card)
    }

    @ViewBuilder private var apple: some View {
        Section {
            switch sync.access {
            case .allowed:
                if sync.events.isEmpty { Text("لا أحداث في الـ60 يومًا القادمة").foregroundStyle(Theme.dim) }
                ForEach(sync.events) { ev in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ev.title)
                        Text(ev.allDay ? Fmt.date.string(from: ev.start) + "، طوال اليوم" : Fmt.dateTime(ev.start))
                            .font(.caption).foregroundStyle(Theme.dim)
                    }.accessibilityElement(children: .combine)
                }
            case .denied:
                Text("الإذن مقفل. افتحه من إعدادات الآيفون ← EMSPlanner ← التقويم.").foregroundStyle(Theme.dim)
                Button("فتح الإعدادات") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
            case .unknown:
                Button("اربط Apple Calendar") { Task { await sync.requestAndLoad() } }
            }
        } footer: { Text("قراءة فقط. مواعيدك تبقى في Apple Calendar ولا يغيرها التطبيق.") }
        .listRowBackground(Theme.card)
    }
}

struct LectureRow: View {
    let lecture: Lecture
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(lecture.subject).font(.headline)
            Text(Fmt.rtl("\(lecture.weekdayName)، \(lecture.startText) إلى \(lecture.endText)\(lecture.room.isEmpty ? "" : "، قاعة \(lecture.room)")"))
                .font(.caption).foregroundStyle(Theme.dim)
        }
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
}

struct LectureEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var l: Lecture
    private let isNew: Bool
    init(_ existing: Lecture? = nil) {
        isNew = existing == nil
        _l = State(initialValue: existing ?? Lecture(subject: "", weekday: 1, startMinutes: 480, endMinutes: 540))
    }
    private var valid: Bool { !l.subject.trimmingCharacters(in: .whitespaces).isEmpty && l.endMinutes > l.startMinutes }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("المادة", text: $l.subject)
                    TextField("القاعة", text: $l.room)
                    Picker("اليوم", selection: $l.weekday) { ForEach(1...7, id: \.self) { Text(Lecture.weekdayNames[$0 - 1]).tag($0) } }
                    MinutePicker(title: "البداية", minute: $l.startMinutes)
                    MinutePicker(title: "النهاية", minute: $l.endMinutes)
                } footer: {
                    if l.endMinutes <= l.startMinutes { Text("وقت النهاية لازم يكون بعد البداية.").foregroundStyle(Theme.amber) }
                }
            }
            .plannerList().navigationTitle(isNew ? "محاضرة جديدة" : "تعديل المحاضرة").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("حفظ") {
                        if let i = store.data.lectures.firstIndex(where: { $0.id == l.id }) { store.data.lectures[i] = l } else { store.data.lectures.append(l) }
                        dismiss()
                    }.disabled(!valid)
                }
            }
        }
    }
}
