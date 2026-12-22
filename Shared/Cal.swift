import Foundation

/// One fixed Gregorian calendar for the whole app. `Calendar.current` follows the phone's
/// setting, so a Hijri calendar phone would misread every exam date.
enum Cal {
    static let g: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .autoupdatingCurrent
        c.locale = Locale(identifier: "en_US")
        c.firstWeekday = 1 // Sunday, the Saudi study week
        return c
    }()

    static func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        g.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min)) ?? Date()
    }
    static func startOfDay(_ d: Date) -> Date { g.startOfDay(for: d) }
    static func adding(days: Int, to d: Date) -> Date { g.date(byAdding: .day, value: days, to: d) ?? d }
    static func days(from a: Date, to b: Date) -> Int {
        g.dateComponents([.day], from: startOfDay(a), to: startOfDay(b)).day ?? 0
    }
    static func at(minuteOfDay m: Int, on d: Date) -> Date {
        g.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: startOfDay(d)) ?? d
    }
    static func startOfWeek(_ d: Date) -> Date {
        adding(days: -(g.component(.weekday, from: d) - 1), to: startOfDay(d))
    }
}

enum Fmt {
    private static func make(_ locale: String, _ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: locale)
        f.calendar = Cal.g
        f.timeZone = .autoupdatingCurrent
        f.dateFormat = format
        return f
    }
    // Latin digits everywhere so dates match the counters next to them.
    static let date = make("ar_SA@numbers=latn", "EEEE d MMMM yyyy")
    static let short = make("ar_SA@numbers=latn", "d MMM")
    static let weekday = make("ar_SA@numbers=latn", "EEEE d MMM")
    static let dayMonth = make("en_US_POSIX", "d/M")
    static let dayShort = make("ar_SA@numbers=latn", "EEE")
    static let time = make("ar_SA@numbers=latn", "h:mm a")
    static let dateEn = make("en_US_POSIX", "EEE d MMM")
    static let timeEn = make("en_US_POSIX", "h:mm a")
    static let dayLetter = make("en_US_POSIX", "EEEEE")
    static let stamp = make("en_US_POSIX", "yyyy-MM-dd-HHmmss")

    /// "الخميس 24 ديسمبر، 1:00 م" as one right-to-left string. Built here, not inside Text("\(a)، \(b)"),
    /// because Text isolates each part and then lays them out left to right.
    static func rtl(_ s: String) -> String { "\u{200F}" + s }
    static func dayTime(_ d: Date) -> String { "\u{200F}" + weekday.string(from: d) + "، " + time.string(from: d) }
    static func dateTime(_ d: Date) -> String { "\u{200F}" + date.string(from: d) + "، " + time.string(from: d) }

    static func remainingEn(to date: Date, from now: Date) -> String {
        let s = Int(date.timeIntervalSince(now))
        if s <= 0 { return "now" }
        let days = s / 86400, hours = (s % 86400) / 3600, mins = (s % 3600) / 60
        if days > 0 { return hours > 0 ? "\(days)d \(hours)h" : "\(days)d" }
        if hours > 0 { return mins > 0 ? "\(hours)h \(mins)m" : "\(hours)h" }
        return "\(max(mins, 1))m"
    }

    static func remaining(to date: Date, from now: Date = Date()) -> String {
        let s = Int(date.timeIntervalSince(now))
        if s <= 0 { return "الآن" }
        let days = s / 86400, hours = (s % 86400) / 3600, mins = (s % 3600) / 60
        if days > 0 { return hours > 0 ? "\(Ar.days(days)) و\(Ar.hours(hours))" : Ar.days(days) }
        if hours > 0 { return mins > 0 ? "\(Ar.hours(hours)) و\(Ar.minutes(mins))" : Ar.hours(hours) }
        return Ar.minutes(max(mins, 1))
    }

    /// 95 -> "1س 35د"
    static func duration(minutes m: Int) -> String {
        if m < 60 { return "\(m) د" }
        return m % 60 == 0 ? "\(m / 60) س" : "\(m / 60) س \(m % 60) د"
    }
    /// The same length in full words, for VoiceOver.
    static func spoken(minutes m: Int) -> String {
        if m < 60 { return Ar.minutes(m) }
        return m % 60 == 0 ? Ar.hours(m / 60) : "\(Ar.hours(m / 60)) و\(Ar.minutes(m % 60))"
    }
    static func number(_ v: Double) -> String {
        v.rounded() == v ? String(Int(v)) : String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), v)
            .replacingOccurrences(of: "0$", with: "", options: .regularExpression)
    }
}

/// Arabic number agreement: يوم / يومين / 3 أيام / 11 يومًا / 100 يوم
enum Ar {
    static func count(_ n: Int, one: String, two: String, few: String, many: String, other: String) -> String {
        switch n {
        case 1: return one
        case 2: return two
        default:
            let r = n % 100
            if (3...10).contains(r) { return "\(n) \(few)" }
            if (11...99).contains(r) { return "\(n) \(many)" }
            return "\(n) \(other)"
        }
    }
    static func days(_ n: Int) -> String { count(n, one: "يوم", two: "يومين", few: "أيام", many: "يومًا", other: "يوم") }
    static func hours(_ n: Int) -> String { count(n, one: "ساعة", two: "ساعتين", few: "ساعات", many: "ساعة", other: "ساعة") }
    static func minutes(_ n: Int) -> String { count(n, one: "دقيقة", two: "دقيقتين", few: "دقائق", many: "دقيقة", other: "دقيقة") }
    static func batches(_ n: Int) -> String { count(n, one: "دفعة واحدة", two: "دفعتين", few: "دفعات", many: "دفعة", other: "دفعة") }
    static func chapters(_ n: Int) -> String { count(n, one: "فصل واحد", two: "فصلين", few: "فصول", many: "فصلًا", other: "فصل") }
}
