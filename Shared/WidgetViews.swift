import SwiftUI

/// What one widget refresh shows. Shared with the app target so tests can draw it.
struct WidgetModel {
    var now: Date
    var upcoming: [Deadline]
    var lead: Deadline?
    var lecture: (subject: String, date: Date)?
    var connected: Bool

    init(_ snap: WidgetSnapshot?, chosen: UUID?, now: Date) {
        self.now = now
        connected = snap != nil
        upcoming = (snap?.deadlines ?? []).upcoming(at: now)
        // The widget's own choice, then the countdown pinned in the app, then the nearest.
        lead = upcoming.first { $0.id == chosen } ?? upcoming.first { $0.id == snap?.pinnedID } ?? upcoming.first
        let next = (snap?.lectures ?? []).min { $0.nextOccurrence(from: now) < $1.nextOccurrence(from: now) }
        lecture = next.map { (subject: $0.subject, date: $0.nextOccurrence(from: now)) }
    }
}

/// Explicit colours for each mode. v1 painted a black background but let the text follow the
/// system, which is how light mode ended up black on black. Here both always change together.
struct WidgetPalette {
    var bg, text, dim, green, red, line: Color
    var todayFill: Color?, todayText: Color?
    /// For tinted and clear Home Screens and StandBy, where iOS keeps only opacity and drops colour.
    static let mono = WidgetPalette(bg: .black, text: .white, dim: .white.opacity(0.75), green: .white, red: .white,
                                    line: .white.opacity(0.25), todayFill: .white.opacity(0.25), todayText: .white)
    static let dark = WidgetPalette(bg: .black, text: .white, dim: Color(white: 0.75),
                                    green: Color(red: 0.2, green: 0.95, blue: 0.45), red: Color(red: 1, green: 0.42, blue: 0.42), line: Color(white: 0.3))
    static let light = WidgetPalette(bg: .white, text: .black, dim: Color(white: 0.32),
                                     green: Color(red: 0, green: 0.42, blue: 0.16), red: Color(red: 0.72, green: 0.03, blue: 0.08), line: Color(white: 0.75))
}

struct WidgetHeader: View {
    var p: WidgetPalette
    var date: Date?
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "waveform.path.ecg").foregroundStyle(p.red)
            Text("EMSPlanner").fontWeight(.bold)
            Spacer(minLength: 4)
            if let date { Text(Fmt.dateEn.string(from: date)).foregroundStyle(p.dim) }
        }.font(.caption).lineLimit(1)
    }
}

struct WidgetBar: View {
    var p: WidgetPalette
    var value: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(p.line)
                Capsule().fill(p.red).frame(width: max(5, g.size.width * value))
            }
        }.frame(height: 5).accessibilityLabel("Time elapsed").accessibilityValue("\(Int(value * 100)) percent")
    }
}

struct WidgetEmpty: View {
    var m: WidgetModel
    var p: WidgetPalette
    var body: some View {
        Text(m.connected ? "No upcoming deadlines" : "Open EMSPlanner once to load your data")
            .font(.subheadline).foregroundStyle(p.dim).fixedSize(horizontal: false, vertical: true)
    }
}

struct SmallWidget: View {
    var m: WidgetModel
    var p: WidgetPalette
    var wide = false
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            WidgetHeader(p: p, date: wide ? m.now : nil)
            Spacer(minLength: 0)
            if let d = m.lead {
                Text(d.shortTitle).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                Text("in \(Fmt.remainingEn(to: d.date, from: m.now))").font(.title2.bold()).foregroundStyle(p.green)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text("\(Fmt.dateEn.string(from: d.date)), \(Fmt.timeEn.string(from: d.date))").font(.caption).foregroundStyle(p.dim)
                    .lineLimit(1).minimumScaleFactor(0.7)
                WidgetBar(p: p, value: d.progress(at: m.now))
            } else { WidgetEmpty(m: m, p: p) }
            if wide, let l = m.lecture {
                Text("Next lecture: \(l.subject) in \(Fmt.remainingEn(to: l.date, from: m.now))").font(.caption).lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(p.text)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// The quote never gets a line limit, so it can't be cut with "…". When space is short the
/// layout gives up the lecture line first, then list rows, never the quote.
struct LargeWidget: View {
    var m: WidgetModel
    var p: WidgetPalette
    struct Fit: Hashable { var rows: Int; var lecture: Bool; var gap: CGFloat }
    static let fits = [Fit(rows: 4, lecture: true, gap: 8), Fit(rows: 4, lecture: true, gap: 5), Fit(rows: 4, lecture: false, gap: 5),
                       Fit(rows: 3, lecture: false, gap: 5), Fit(rows: 2, lecture: false, gap: 4)]
    var body: some View {
        ViewThatFits(in: .vertical) {
            LargeLayout(m: m, p: p, fit: Self.fits[0])
            LargeLayout(m: m, p: p, fit: Self.fits[1])
            LargeLayout(m: m, p: p, fit: Self.fits[2])
            LargeLayout(m: m, p: p, fit: Self.fits[3])
            LargeLayout(m: m, p: p, fit: Self.fits[4])
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

struct LargeLayout: View {
    var m: WidgetModel
    var p: WidgetPalette
    var fit: LargeWidget.Fit
    var body: some View {
        VStack(alignment: .leading, spacing: fit.gap) {
            countdown
            rule
            week
            rule
            list
            Spacer(minLength: 0)
            rule
            quote
        }
        .foregroundStyle(p.text)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private var rule: some View { Rectangle().fill(p.line).frame(height: 1) }

    private var countdown: some View {
        VStack(alignment: .leading, spacing: 4) {
            WidgetHeader(p: p, date: m.now)
            if let d = m.lead {
                HStack(alignment: .firstTextBaseline) {
                    Text(d.shortTitle).font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.6)
                    Spacer(minLength: 6)
                    Text("in \(Fmt.remainingEn(to: d.date, from: m.now))").font(.title2.bold()).foregroundStyle(p.green)
                        .lineLimit(1).minimumScaleFactor(0.6).layoutPriority(1)
                }
                Text("\(Fmt.dateEn.string(from: d.date)), \(Fmt.timeEn.string(from: d.date))\(d.detail.isEmpty ? "" : " · \(d.detail)")")
                    .font(.caption).foregroundStyle(p.dim).lineLimit(1)
                WidgetBar(p: p, value: d.progress(at: m.now))
            } else { WidgetEmpty(m: m, p: p) }
        }
    }

    private var week: some View {
        HStack(alignment: .top, spacing: 3) {
            ForEach(0..<7, id: \.self) { i in
                let day = Cal.adding(days: i, to: Cal.startOfDay(m.now))
                let items = m.upcoming.filter { Cal.g.isDate($0.date, inSameDayAs: day) }
                VStack(spacing: 2) {
                    Text(Fmt.dayLetter.string(from: day)).font(.caption2.bold()).foregroundStyle(i == 0 ? p.green : p.dim)
                    Text("\(Cal.g.component(.day, from: day))").font(.caption.bold()).foregroundStyle(i == 0 ? p.todayText ?? p.bg : p.text)
                        .frame(width: 24, height: 24).background(Circle().fill(i == 0 ? p.todayFill ?? p.green : .clear))
                    if let first = items.first {
                        Text(first.shortTitle).font(.system(size: 10, weight: .semibold)).foregroundStyle(p.red)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        if items.count > 1 { Text("+\(items.count - 1)").font(.system(size: 10, weight: .bold)).foregroundStyle(p.red) }
                    } else { Text("·").font(.system(size: 10)).foregroundStyle(p.dim) }
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(Fmt.dateEn.string(from: day)): \(items.isEmpty ? "nothing" : items.map(\.shortTitle).joined(separator: ", "))")
            }
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("UPCOMING").font(.caption2.bold()).foregroundStyle(p.dim)
            ForEach(m.upcoming.prefix(fit.rows)) { d in
                HStack(spacing: 6) {
                    Circle().fill(p.red).frame(width: 6, height: 6)
                    Text(d.shortTitle).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(Fmt.dateEn.string(from: d.date)).foregroundStyle(p.dim).fixedSize()
                    Text(Fmt.remainingEn(to: d.date, from: m.now)).fontWeight(.bold).foregroundStyle(p.green).fixedSize()
                }.font(.caption).accessibilityElement(children: .combine)
            }
            if fit.lecture, let l = m.lecture {
                HStack(spacing: 6) {
                    Image(systemName: "book").font(.caption2).foregroundStyle(p.dim)
                    Text("Next lecture: \(l.subject)").lineLimit(1)
                    Spacer(minLength: 4)
                    Text("in \(Fmt.remainingEn(to: l.date, from: m.now))").fontWeight(.bold).fixedSize()
                }.font(.caption)
            }
        }
    }

    private var quote: some View {
        let text = DailyQuote.on(m.now)
        let arabic = DailyQuote.isArabic(text)
        return HStack(alignment: .top, spacing: 6) {
            Image(systemName: "quote.opening").font(.caption2).foregroundStyle(p.red).accessibilityHidden(true)
            Text(text).font(.caption.weight(.medium)).italic(!arabic)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }.environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
    }
}
