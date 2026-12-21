import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var status: UNAuthorizationStatus = .notDetermined
    @State private var pending = 0
    @Environment(\.scenePhase) private var scene
    private struct Refresh: Equatable { var settings: AppSettings; var scene: ScenePhase }

    var body: some View {
        NavigationStack {
            List {
                notifications
                renewal
                Section("البيانات") {
                    NavigationLink { DataView() } label: { Label("تصدير واستيراد ونسخ احتياطية", systemImage: "externaldrive.fill") }
                }.listRowBackground(Theme.card)
                Section {
                    LabeledContent("الودجت يقرأ بياناتك") {
                        Text(store.widgetShared ? "يعمل" : "لا يعمل").bold().foregroundStyle(store.widgetShared ? Theme.green : Theme.amber)
                    }
                    LabeledContent("الإصدار", value: Self.version)
                } header: { Text("الودجت") } footer: {
                    Text(store.widgetShared ? "لاختيار أول عدّاد: اضغط مطولًا على الودجت ثم Edit Widget، أو ثبّت الموعد من صفحته."
                         : "ثبّت التطبيق من جديد من SideStore مع خيار Keep App Extensions. بياناتك تبقى.")
                }.listRowBackground(Theme.card)
            }
            .toggleStyle(SwitchToggleStyle(tint: Theme.onGreen))
            .plannerList().navigationTitle("الإعدادات").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("تم") { dismiss() } } }
            .task(id: Refresh(settings: store.data.settings, scene: scene)) {
                try? await Task.sleep(for: .seconds(1))
                guard !store.isDemo else { return }
                status = await Notifier.shared.status()
                pending = await Notifier.shared.pendingCount()
            }
        }
    }

    private var notifications: some View {
        Section {
            if status == .denied {
                Button("التنبيهات مقفلة. افتح الإعدادات") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
                    .foregroundStyle(Theme.amber)
            }
            Toggle("تذكير الاختبارات والمواعيد", isOn: $store.data.settings.examReminders)
            if store.data.settings.examReminders {
                MinutePicker(title: "وقت تذكير 7 و3 ويوم", minute: $store.data.settings.reminderMinute)
                MinutePicker(title: "صباح الاختبار", minute: $store.data.settings.morningMinute)
            }
            Toggle("المحاضرات قبلها بـ15 دقيقة", isOn: $store.data.settings.lectureReminders)
            Toggle("عبارة اليوم", isOn: $store.data.settings.quoteNotification)
            if store.data.settings.quoteNotification { MinutePicker(title: "وقت العبارة", minute: $store.data.settings.quoteMinute) }
            Button("جرّب تنبيه بعد 5 ثوانٍ") { Task { await Notifier.shared.sendTest() } }
        } header: { Text("التنبيهات") } footer: { Text("تنبيهات مجدولة الآن: \(pending). الآيفون يسمح بـ64 لكل تطبيق، فتتجدد كل ما فتحت التطبيق.") }
        .listRowBackground(Theme.card)
    }

    private var renewal: some View {
        Section {
            Toggle("تذكير تجديد التوقيع", isOn: $store.data.settings.renewalReminder)
            LabeledContent("ينتهي") {
                if let e = store.expiry {
                    Text(e > Date() ? Fmt.dayTime(e) : "غير معروف، أكّد التجديد")
                        .foregroundStyle(e > Date() ? Theme.green : Theme.amber)
                } else { Text("أكّد أول تجديد").foregroundStyle(Theme.amber) }
            }
            Button("جددت التوقيع الآن") { store.confirmRenewed() }
        } header: { Text("SideStore") } footer: { Text("التوقيع المجاني 7 أيام. يوصلك تذكير قبل يومين، وقبل يوم، وقبل 3 ساعات. بعد كل Refresh اضغط الزر عشان يتحدث التاريخ.") }
        .listRowBackground(Theme.card)
    }
    static var version: String {
        let i = Bundle.main.infoDictionary
        return "\(i?["CFBundleShortVersionString"] as? String ?? "") (\(i?["CFBundleVersion"] as? String ?? ""))"
    }
}

struct DataView: View {
    @EnvironmentObject var store: Store
    @State private var exportURL: URL?
    @State private var importing = false
    @State private var candidate: PlannerData?
    @State private var candidateNote = ""
    @State private var candidateReason = "before-import"
    @State private var error: String?
    @State private var backups: [Backup] = []

    var body: some View {
        List {
            Section {
                LabeledContent("المواعيد", value: "\(store.data.deadlines.count)")
                LabeledContent("المحاضرات", value: "\(store.data.lectures.count)")
                LabeledContent("المواد", value: "\(store.data.allCourses.count)")
                LabeledContent("دفعات المذاكرة", value: "\(store.data.logs.count)")
            }.listRowBackground(Theme.card)
            Section {
                if let exportURL { ShareLink(item: exportURL) { Label("تصدير كل البيانات (JSON)", systemImage: "square.and.arrow.up") } }
                Button { importing = true } label: { Label("استيراد من ملف", systemImage: "square.and.arrow.down") }
                if let error { Text(error).foregroundStyle(Theme.amber) }
            } footer: { Text("الاستيراد يستبدل البيانات الحالية بعد ما تُحفظ نسخة منها تلقائيًا.") }
            .listRowBackground(Theme.card)
            Section {
                if backups.isEmpty { Text("ما فيه نسخ بعد").foregroundStyle(Theme.dim) }
                ForEach(backups) { b in
                    Button { open(b.url, reason: "before-restore") } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Fmt.dateTime(b.date))
                            Text(name(b.reason)).font(.caption).foregroundStyle(Theme.dim)
                        }
                    }.buttonStyle(.plain).accessibilityHint("استرجاع هذه النسخة")
                }
            } header: { Text("النسخ الاحتياطية") } footer: { Text("نسخة يومية تلقائية لآخر 7 أيام استخدمت فيها التطبيق. تلقاها في تطبيق الملفات، على الآيفون، داخل مجلد EMSPlanner.") }
            .listRowBackground(Theme.card)
        }
        .plannerList().navigationTitle("البيانات").navigationBarTitleDisplayMode(.inline)
        .task(id: store.data) {
            exportURL = store.vault.canSave ? try? store.vault.exportFile(store.data) : nil
            backups = store.vault.backups()
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url): open(url, reason: "before-import")
            case .failure(let e): error = e.localizedDescription
            }
        }
        .confirmationDialog("استبدال بياناتك الحالية؟", isPresented: Binding { candidate != nil } set: { if !$0 { candidate = nil } },
                            titleVisibility: .visible, presenting: candidate) { new in
            Button("استبدال", role: .destructive) { store.replace(with: new, reason: candidateReason) }
        } message: { _ in Text(candidateNote) }
    }
    private func open(_ url: URL, reason: String) {
        error = nil
        do {
            let r = try store.vault.read(url)
            candidateNote = "المواعيد: \(r.data.deadlines.count)، المحاضرات: \(r.data.lectures.count)، المواد: \(r.data.allCourses.count)، دفعات المذاكرة: \(r.data.logs.count)."
            if r.dropped > 0 { candidateNote += " تعذرت قراءة عناصر عددها \(r.dropped)." }
            candidateReason = reason
            candidate = r.data
        } catch { self.error = (error as? VaultError)?.errorDescription ?? "تعذرت قراءة الملف." }
    }
    private func name(_ r: String) -> String {
        switch r {
        case "daily": "نسخة يومية"
        case "before-v2": "بيانات الإصدار 1 قبل التحديث"
        case "before-update": "قبل تحديث التطبيق"
        case "before-import": "قبل الاستيراد"
        case "before-restore": "قبل الاسترجاع"
        case "damaged": "ملف تعذرت قراءته"
        default: r
        }
    }
}
