import Foundation

/// Raw v1 values, exactly as v1 stored them.
struct LegacyData {
    var deadlines: Data?
    var lectures: Data?
    /// The v1 file is there but could not be opened (phone not unlocked yet). Not the same as "no data".
    var locked = false
    var isEmpty: Bool { deadlines == nil && lectures == nil }

    /// v1 used UserDefaults(suiteName:). Depending on how the app was signed that is a plist in the
    /// app's own folder or in the group container, so look in each place.
    static func find() -> LegacyData {
        var out = LegacyData()
        func take(_ get: (String) -> Data?) {
            if out.deadlines == nil { out.deadlines = get("deadlines") }
            if out.lectures == nil { out.lectures = get("lectures") }
        }
        if let d = UserDefaults(suiteName: AppGroup.base) { take { d.data(forKey: $0) } }
        take { UserDefaults.standard.data(forKey: $0) }
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
        for root in [library, AppGroup.containerURL?.appendingPathComponent("Library")].compactMap({ $0 }) {
            let url = root.appendingPathComponent("Preferences/\(AppGroup.base).plist")
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            guard let raw = try? Data(contentsOf: url) else { out.locked = true; continue }
            if let plist = try? PropertyListSerialization.propertyList(from: raw, format: nil) as? [String: Any] {
                take { plist[$0] as? Data }
            }
        }
        if !out.isEmpty { out.locked = false }
        return out
    }

    /// v1 values that are not JSON at all.
    var damaged: [Data] {
        [deadlines, lectures].compactMap { $0 }.filter { (try? JSONSerialization.jsonObject(with: $0)) == nil }
    }

    /// The same data as one JSON file that the v2 importer can read back.
    func asJSON() -> Data? {
        func obj(_ d: Data?) -> Any? { d.flatMap { try? JSONSerialization.jsonObject(with: $0) } }
        var root: [String: Any] = ["app": "EMSPlanner", "schemaVersion": 1]
        root["deadlines"] = obj(deadlines) ?? []
        root["lectures"] = obj(lectures) ?? []
        return try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted])
    }
}

struct Backup: Identifiable, Hashable {
    var url: URL
    var date: Date
    var reason: String
    var id: URL { url }
}

enum VaultError: LocalizedError {
    case notPlannerFile, nothingInside
    var errorDescription: String? {
        switch self {
        case .notPlannerFile: "هذا الملف ليس نسخة من EMSPlanner."
        case .nothingInside: "الملف لا يحتوي على أي بيانات."
        }
    }
}

/// Owns the data file and its backups. Rule: nothing is overwritten unless a readable copy exists.
final class Vault {
    enum Outcome: Equatable { case normal, fresh, upgradedFromV1, recovered, partlyRead(Int), unreadable }

    let mainURL: URL
    let backupsURL: URL
    private let fm = FileManager.default
    /// False when the file exists but could not be opened. Then saving is off, so it is never replaced.
    private(set) var canSave = true

    init(dataDir: URL, backupsDir: URL) {
        mainURL = dataDir.appendingPathComponent("planner-data.json")
        backupsURL = backupsDir
        try? fm.createDirectory(at: dataDir, withIntermediateDirectories: true)
        try? fm.createDirectory(at: backupsDir, withIntermediateDirectories: true)
    }
    static func standard() -> Vault {
        let fm = FileManager.default
        return Vault(dataDir: fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0],
                     backupsDir: fm.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Backups"))
    }

    // MARK: Load

    func load(legacy: () -> LegacyData, now: Date = Date()) -> (PlannerData, Outcome) {
        canSave = true
        if fm.fileExists(atPath: mainURL.path) {
            guard let raw = try? Data(contentsOf: mainURL) else { canSave = false; return (PlannerData(), .unreadable) }
            if let (data, dropped) = try? Self.decode(raw) {
                // Keep the original before it is rewritten. No copy, no rewriting.
                if dropped > 0 { canSave = keep(raw, "damaged", now) }
                if data.schemaVersion != PlannerData.currentSchema { canSave = keep(raw, "before-update", now) && canSave }
                return (Self.upgraded(data), dropped > 0 ? .partlyRead(dropped) : .normal)
            }
            canSave = keep(raw, "damaged", now)
            for b in backups() where b.reason != "damaged" {
                if let raw = try? Data(contentsOf: b.url), let (data, _) = try? Self.decode(raw) { return (Self.upgraded(data), .recovered) }
            }
            let old = legacy()
            if !old.isEmpty { return (fromV1(old, now).0, .recovered) }
            canSave = false // nothing to fall back on: leave the file alone until the user restores something
            return (PlannerData(), .unreadable)
        }
        let old = legacy()
        if old.locked { canSave = false; return (PlannerData(), .unreadable) }
        guard !old.isEmpty else { return (Seeds.fresh(), .fresh) }
        let (data, dropped) = fromV1(old, now)
        return (data, dropped > 0 ? .partlyRead(dropped) : .upgradedFromV1)
    }

    /// Upgrade from v1. The v1 values themselves are never deleted or changed.
    private func fromV1(_ old: LegacyData, _ now: Date) -> (PlannerData, Int) {
        var data = PlannerData()
        var dropped = old.damaged.count
        for raw in old.damaged { keep(raw, "damaged", now) }
        if let json = old.asJSON() {
            keep(json, "before-v2", now)
            if let (d, n) = try? Self.decode(json) { data = d; dropped += n }
        }
        return (Self.upgraded(data), dropped)
    }

    /// Moves a file that could not be read into Backups, so a restored copy can take its place.
    func setAside(now: Date = Date()) -> Bool {
        guard fm.fileExists(atPath: mainURL.path) else { canSave = true; return true }
        makeBackupsFolder()
        canSave = (try? fm.moveItem(at: mainURL, to: freeURL("damaged", now))) != nil
        return canSave
    }

    static func decode(_ raw: Data) throws -> (PlannerData, Int) {
        let counter = DropCounter()
        let data = try Coding.decoder(counter).decode(PlannerData.self, from: raw)
        return (data, counter.count)
    }

    static func upgraded(_ old: PlannerData) -> PlannerData {
        var d = old
        if d.schemaVersion < 2 {
            if d.semesters.isEmpty {
                let s = Seeds.currentSemester()
                d.semesters = [s]
                d.currentSemesterID = s.id
            }
            // "EMS 311 — ..." belongs to course EMS 311
            for i in d.deadlines.indices where d.deadlines[i].courseID == nil {
                d.deadlines[i].courseID = d.allCourses.first { d.deadlines[i].title.localizedCaseInsensitiveContains($0.code) }?.id
            }
        }
        d.schemaVersion = PlannerData.currentSchema
        return d
    }

    // MARK: Save

    @discardableResult func save(_ data: PlannerData) -> Bool {
        guard canSave, let raw = try? Coding.encoder().encode(data) else { return false }
        return (try? raw.write(to: mainURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
    }

    // MARK: Backups

    /// The folder is visible in the Files app, so the user may have deleted it.
    private func makeBackupsFolder() { try? fm.createDirectory(at: backupsURL, withIntermediateDirectories: true) }
    private func freeURL(_ reason: String, _ now: Date) -> URL {
        var url = backupsURL.appendingPathComponent("EMSPlanner-\(Fmt.stamp.string(from: now))-\(reason).json")
        var n = 2
        while fm.fileExists(atPath: url.path) {
            url = backupsURL.appendingPathComponent("EMSPlanner-\(Fmt.stamp.string(from: now))-\(reason)~\(n).json"); n += 1
        }
        return url
    }
    @discardableResult private func keep(_ raw: Data, _ reason: String, _ now: Date) -> Bool {
        makeBackupsFolder()
        return (try? raw.write(to: freeURL(reason, now), options: .atomic)) != nil
    }
    @discardableResult func backup(_ data: PlannerData, reason: String, now: Date = Date()) -> Bool {
        guard let raw = try? Coding.encoder().encode(data), keep(raw, reason, now) else { return false }
        // Only routine copies are thinned out. Upgrade and damaged copies stay.
        for (kind, limit) in [("daily", 7), ("before-import", 5), ("before-restore", 5)] {
            for b in backups().filter({ $0.reason == kind }).dropFirst(limit) { try? fm.removeItem(at: b.url) }
        }
        return true
    }
    func dailyBackup(_ data: PlannerData, now: Date = Date()) {
        if backups().contains(where: { $0.reason == "daily" && Cal.g.isDate($0.date, inSameDayAs: now) }) { return }
        backup(data, reason: "daily", now: now)
    }
    func backups() -> [Backup] {
        let files = (try? fm.contentsOfDirectory(at: backupsURL, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { url -> Backup? in
            let name = url.deletingPathExtension().lastPathComponent
            guard url.pathExtension == "json", name.hasPrefix("EMSPlanner-"), name.count > 29 else { return nil }
            let rest = name.dropFirst(11)
            guard let date = Fmt.stamp.date(from: String(rest.prefix(17))) else { return nil }
            let reason = rest.dropFirst(18).split(separator: "~").first.map(String.init) ?? ""
            return Backup(url: url, date: date, reason: reason)
        }.sorted { ($0.date, $0.url.path) > ($1.date, $1.url.path) }
    }

    /// Checks a file chosen by the user before anything is replaced.
    func read(_ url: URL) throws -> (data: PlannerData, dropped: Int) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let raw = try Data(contentsOf: url)
        guard let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
              obj["app"] as? String == "EMSPlanner" else { throw VaultError.notPlannerFile }
        let (data, dropped) = try Self.decode(raw)
        if data.deadlines.isEmpty && data.lectures.isEmpty && data.semesters.isEmpty && data.logs.isEmpty { throw VaultError.nothingInside }
        return (Self.upgraded(data), dropped)
    }
    func exportFile(_ data: PlannerData, now: Date = Date()) throws -> URL {
        let url = fm.temporaryDirectory.appendingPathComponent("EMSPlanner-\(Fmt.stamp.string(from: now)).json")
        try Coding.encoder().encode(data).write(to: url, options: .atomic)
        return url
    }
}

enum Seeds {
    /// The two finals v1 shipped with, used only on a brand-new install.
    static func fresh() -> PlannerData {
        var d = PlannerData()
        d.schemaVersion = 1
        d.deadlines = [
            Deadline(title: "EMS 311 — خطط الطوارئ الطبية", date: Cal.date(2026, 12, 21, 10), detail: "قاعة 2114"),
            Deadline(title: "EMS 312 — خطط علم القلب", date: Cal.date(2026, 12, 24, 13), detail: "قاعة 2114"),
        ]
        return Vault.upgraded(d)
    }
    static func currentSemester() -> Semester {
        Semester(name: "الفصل الأول 2026/27", courses: [
            Course(code: "EMS 311", name: "خطط الطوارئ الطبية"),
            Course(code: "EMS 312", name: "خطط علم القلب"),
            Course(code: "EMS 313"),
            Course(code: "EMS 314"),
            Course(code: "IC 106", name: "دراسات إسلامية"),
        ])
    }
}
