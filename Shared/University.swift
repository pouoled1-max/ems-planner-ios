import Foundation

// KSU 2026/27 dates exactly as they were in v1. Do not edit without an official source.
struct UniversityEvent: Identifiable {
    let id = UUID()
    let title: String
    let start: Date
    let end: Date?
    let icon: String

    static func d(_ y: Int, _ m: Int, _ day: Int) -> Date {
        Cal.date(y, m, day, 9)
    }

    static let all: [UniversityEvent] = [
        .init(title: "نهاية نهائيات الفصل الأول", start: d(2027,1,2), end: nil, icon: "flag.checkered"),
        .init(title: "إجازة منتصف العام", start: d(2027,1,3), end: nil, icon: "beach.umbrella"),
        .init(title: "بداية الفصل الثاني", start: d(2027,1,10), end: nil, icon: "play.circle"),
        .init(title: "إجازة عيد الفطر", start: d(2027,2,14), end: nil, icon: "moon.stars"),
        .init(title: "استئناف الدراسة بعد عيد الفطر", start: d(2027,3,14), end: nil, icon: "arrow.uturn.forward"),
        .init(title: "إجازة عيد الأضحى", start: d(2027,5,9), end: nil, icon: "moon.stars"),
        .init(title: "استئناف الدراسة بعد عيد الأضحى", start: d(2027,5,23), end: nil, icon: "arrow.uturn.forward"),
        .init(title: "أسبوع التعزيز الأكاديمي", start: d(2027,5,30), end: d(2027,6,5), icon: "books.vertical"),
        .init(title: "نهائيات الفصل الثاني", start: d(2027,6,6), end: d(2027,6,19), icon: "pencil.and.list.clipboard"),
        .init(title: "إجازة نهاية العام", start: d(2027,6,20), end: nil, icon: "sun.max"),
        .init(title: "بداية الفصل الصيفي", start: d(2027,6,22), end: nil, icon: "sun.and.horizon"),
        .init(title: "نهائيات الفصل الصيفي", start: d(2027,8,10), end: d(2027,8,12), icon: "pencil.and.list.clipboard"),
        .init(title: "بداية العام الجامعي 2027/28", start: d(2027,8,29), end: nil, icon: "graduationcap"),
    ]
}

// MARK: - عبارة اليوم
struct DailyQuote {
    static let quotes: [String] = [
        "كل يوم تتعلم فيه شيء جديد، أنت أقرب لإنقاذ حياة.",
        "Stay calm. Someone's worst day needs your best.",
        "المسعف العظيم لا يولد، بل يتدرب كل يوم.",
        "Train hard, stay ready, save lives.",
        "ثقتك بنفسك نصف العلاج.",
        "Every second counts. Make yours matter.",
        "لا تستسلم، فالمريض الذي ينتظرك لا يعرف الاستسلام.",
        "Discipline beats motivation when motivation fades.",
        "العلم الذي تحمله اليوم هو أمل شخص غدًا.",
        "Be the reason someone gets a second chance.",
        "خطوة صغيرة كل يوم تصنع مسعفًا عظيمًا.",
        "Pressure makes diamonds. Keep going.",
        "أنت لا تذاكر للاختبار فقط، أنت تذاكر لحياة إنسان.",
        "Excellence is a habit, not an accident.",
        "كل تعب اليوم هو قوة الغد في الميدان.",
        "Heroes are made in quiet study rooms.",
        "ركّز، تنفّس، وكمل. أنت قدها.",
        "Small progress every day beats big plans someday.",
        "الميدان ينتظر الأقوياء، وأنت منهم.",
        "Your future patients are counting on today's effort.",
        "لا تقارن نفسك بغيرك، قارن نفسك بنفسك أمس.",
        "Hard days build strong medics.",
        "الإتقان يبدأ من التفاصيل الصغيرة.",
        "Keep your head up and your skills sharp.",
        "كل محاضرة تفهمها اليوم، قرار صحيح غدًا.",
        "Success is showing up when it's hard.",
        "أنت تصنع الفرق بين الحياة والموت، فاستعد له.",
        "Stay hungry, stay humble, stay ready.",
        "الصبر في التعلم قوة في الميدان.",
        "One day, your knowledge will be someone's miracle.",
        "ابدأ يومك بنية، واختمه بإنجاز.",
    ]
    /// 31 quotes, one per day of the month: the 1st always shows quote 1, the 31st quote 31.
    static func on(_ date: Date) -> String {
        quotes[(Cal.g.component(.day, from: date) - 1) % quotes.count]
    }
    static func isArabic(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x0600...0x06FF).contains($0.value) }
    }
}
