import WidgetKit
import SwiftUI
import AppIntents

// MARK: - Settings (long press the widget > Edit Widget)

struct CountdownEntity: AppEntity {
    var id: String
    var title: String
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Countdown"
    static var defaultQuery = CountdownQuery()
    var when = ""
    var displayRepresentation: DisplayRepresentation {
        when.isEmpty ? DisplayRepresentation(title: "\(title)") : DisplayRepresentation(title: "\(title)", subtitle: "\(when)")
    }
    /// Goes back to the countdown pinned in the app, or the nearest one.
    static let automatic = CountdownEntity(id: "auto", title: "Pinned or nearest")
}

struct CountdownQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [CountdownEntity] { all().filter { identifiers.contains($0.id) } }
    func suggestedEntities() async throws -> [CountdownEntity] { all() }
    private func all() -> [CountdownEntity] {
        [CountdownEntity.automatic] + (WidgetSnapshot.read()?.deadlines ?? []).upcoming(at: Date()).map {
            CountdownEntity(id: $0.id.uuidString, title: $0.shortTitle, when: Fmt.dateEn.string(from: $0.date))
        }
    }
}

enum WidgetLook: String, AppEnum {
    case automatic, dark, light
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Appearance"
    static var caseDisplayRepresentations: [WidgetLook: DisplayRepresentation] = [
        .automatic: "Match iPhone", .dark: "Always dark", .light: "Always light",
    ]
}

struct PlannerWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "EMSPlanner"
    static var description = IntentDescription("Choose what the widget shows first.")
    @Parameter(title: "Show first") var countdown: CountdownEntity?
    @Parameter(title: "Appearance", default: .automatic) var look: WidgetLook
}

// MARK: - Timeline

struct Entry: TimelineEntry {
    let date: Date
    let model: WidgetModel
    var look: WidgetLook = .automatic
}

struct Provider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> Entry { entry(nil, PlannerWidgetIntent(), Date()) }
    func snapshot(for configuration: PlannerWidgetIntent, in context: Context) async -> Entry {
        entry(WidgetSnapshot.read(), configuration, Date())
    }
    func timeline(for configuration: PlannerWidgetIntent, in context: Context) async -> Timeline<Entry> {
        let snap = WidgetSnapshot.read()
        let now = Date()
        let end = now.addingTimeInterval(12 * 3600)
        let deadlines = (snap?.deadlines ?? []).upcoming(at: now)
        // Twelve hours prepared in one go, so iOS does not have to wake the widget every 15 minutes.
        let soon = deadlines.first.map { $0.date.timeIntervalSince(now) < 36 * 3600 } ?? false
        var dates = stride(from: 0, to: 12 * 3600, by: soon ? 900 : 1800).map { now.addingTimeInterval($0) }
        dates.append(Cal.adding(days: 1, to: Cal.startOfDay(now)))             // new day, new quote
        dates += deadlines.map { $0.date.addingTimeInterval(1) }               // drop an exam once it starts
        let entries = Set(dates.filter { $0 >= now && $0 < end }).sorted().map { entry(snap, configuration, $0) }
        // No data yet (for example right after a restart): try again soon.
        return Timeline(entries: entries, policy: snap == nil ? .after(now.addingTimeInterval(900)) : .atEnd)
    }
    private func entry(_ snap: WidgetSnapshot?, _ c: PlannerWidgetIntent, _ date: Date) -> Entry {
        Entry(date: date, model: WidgetModel(snap, chosen: c.countdown.flatMap { UUID(uuidString: $0.id) }, now: date), look: c.look)
    }
}

// MARK: - View

struct WidgetView: View {
    var entry: Entry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.showsWidgetContainerBackground) private var hasBackground

    private var palette: WidgetPalette {
        if mode != .fullColor { return .mono }
        if !hasBackground { return .dark }
        switch entry.look {
        case .dark: return .dark
        case .light: return .light
        case .automatic: return scheme == .dark ? .dark : .light
        }
    }
    var body: some View {
        content
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .environment(\.layoutDirection, .leftToRight)
            .containerBackground(palette.bg, for: .widget)
    }
    @ViewBuilder private var content: some View {
        let m = entry.model
        switch family {
        case .accessoryInline:
            if let d = m.lead { Text("\(d.shortTitle) in \(Fmt.remainingEn(to: d.date, from: m.now))") } else { Text("No upcoming exams") }
        case .accessoryCircular:
            VStack(spacing: 0) {
                Image(systemName: "waveform.path.ecg").font(.caption)
                if let d = m.lead {
                    Text(d.shortTitle).font(.system(size: 11, weight: .bold))
                    Text(Fmt.remainingEn(to: d.date, from: m.now)).font(.system(size: 11))
                } else { Text("Clear").font(.system(size: 11)) }
            }.lineLimit(1).minimumScaleFactor(0.6)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Label(m.lead?.shortTitle ?? "No upcoming", systemImage: "waveform.path.ecg").font(.caption.bold())
                if let d = m.lead {
                    Text("in \(Fmt.remainingEn(to: d.date, from: m.now))").font(.headline)
                    Text("\(Fmt.dateEn.string(from: d.date)), \(Fmt.timeEn.string(from: d.date))").font(.caption2)
                }
            }.lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
        case .systemLarge: LargeWidget(m: m, p: palette)
        case .systemMedium: SmallWidget(m: m, p: palette, wide: true)
        default: SmallWidget(m: m, p: palette)
        }
    }
}

@main
struct EMSPlannerWidget: Widget {
    var body: some WidgetConfiguration {
        // Same kind as v1, so a widget already on the Home Screen belongs to this one.
        AppIntentConfiguration(kind: "EMSPlannerWidget", intent: PlannerWidgetIntent.self, provider: Provider()) { WidgetView(entry: $0) }
            .configurationDisplayName("EMSPlanner")
            .description("Exam countdown, your week, and the daily quote")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}
