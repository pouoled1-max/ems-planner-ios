import Foundation

/// Finds the shared container. SideStore re-signs with a renamed group ("group.….<team id>")
/// and writes the real names into Info.plist (ALTAppGroups) and the embedded profile.
enum AppGroup {
    static let base = "group.sa.almalki.planner"

    static let containerURL: URL? = {
        var ids = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
        ids += (Profile.current?["Entitlements"] as? [String: Any])?["com.apple.security.application-groups"] as? [String] ?? []
        ids.append(base)
        // Prefer our own group if the signer lists several.
        for id in ids.sorted(by: { $0.contains(base) && !$1.contains(base) }) {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) { return url }
        }
        return nil
    }()
}

/// The provisioning profile that SideStore put in the app.
enum Profile {
    static let current: [String: Any]? = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return nil }
        return parse(data)
    }()
    static func parse(_ data: Data) -> [String: Any]? {
        guard let a = data.range(of: Data("<?xml".utf8)),
              let b = data.range(of: Data("</plist>".utf8), in: a.lowerBound..<data.endIndex) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data.subdata(in: a.lowerBound..<b.upperBound), format: nil)) as? [String: Any]
    }
    static var expiry: Date? { current?["ExpirationDate"] as? Date }
}

enum Coding {
    static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }
    /// Reads v2 dates (ISO 8601 text) and v1 dates (numbers).
    static func decoder(_ counter: DropCounter = DropCounter()) -> JSONDecoder {
        let d = JSONDecoder()
        d.userInfo[DropCounter.key] = counter
        d.dateDecodingStrategy = .custom { dec in
            let c = try dec.singleValueContainer()
            if let n = try? c.decode(Double.self) { return Date(timeIntervalSinceReferenceDate: n) }
            let s = try c.decode(String.self)
            let f = ISO8601DateFormatter()
            if let v = f.date(from: s) { return v }
            f.formatOptions.insert(.withFractionalSeconds)
            if let v = f.date(from: s) { return v }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Bad date \(s)")
        }
        return d
    }
}

/// What the widget needs, written by the app into the shared container.
struct WidgetSnapshot: Codable {
    var deadlines: [Deadline] = []
    var lectures: [Lecture] = []
    var pinnedID: UUID?

    static let fileName = "widget.json"

    init(_ data: PlannerData, now: Date) {
        deadlines = data.deadlines.filter { $0.date > now }.map { d in var d = d; d.chapters = []; return d }
        lectures = data.lectures
        pinnedID = data.settings.pinnedID
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        deadlines = c.list(.deadlines, decoder)
        lectures = c.list(.lectures, decoder)
        pinnedID = c.optional(.pinnedID)
    }

    @discardableResult func write(to dir: URL? = AppGroup.containerURL) -> Bool {
        guard let dir, let data = try? Coding.encoder().encode(self) else { return false }
        return (try? data.write(to: dir.appendingPathComponent(Self.fileName),
                                options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
    }
    static func read(from dir: URL? = AppGroup.containerURL) -> WidgetSnapshot? {
        guard let dir, let data = try? Data(contentsOf: dir.appendingPathComponent(fileName)) else { return nil }
        return try? Coding.decoder().decode(WidgetSnapshot.self, from: data)
    }
}
