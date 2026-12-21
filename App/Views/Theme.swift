import SwiftUI

enum Theme {
    static let bg = Color.black
    static let card = Color(white: 0.09)
    static let line = Color.white.opacity(0.14)
    static let red = Color(red: 0.92, green: 0.1, blue: 0.16)       // fills, white text on top
    static let redText = Color(red: 1, green: 0.42, blue: 0.42)     // red text on black
    static let green = Color(red: 0.2, green: 0.95, blue: 0.45)
    static let onGreen = Color(red: 0.1, green: 0.62, blue: 0.3)     // switch background, white knob stays visible
    static let amber = Color(red: 1, green: 0.78, blue: 0.2)
    static let dim = Color(white: 0.72)                             // secondary text, about 9:1 on the card
}

/// خط ECG متحرك (نبضة طبيعية: P ثم QRS ثم T)
struct ECGLine: View {
    var color: Color = Theme.green
    @State private var phase: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ECGShape(phase: phase)
            .stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            .shadow(color: color.opacity(0.7), radius: 4)
            .clipped()
            .environment(\.layoutDirection, .leftToRight)
            .accessibilityHidden(true)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 2.2).repeatForever(autoreverses: false)) { phase = 1 }
            }
    }
}

struct ECGShape: Shape {
    var phase: CGFloat
    var animatableData: CGFloat { get { phase } set { phase = newValue } }
    private static let beat: [(CGFloat, CGFloat)] = [
        (0.00, 0.55), (0.10, 0.55), (0.14, 0.42), (0.18, 0.55), (0.24, 0.55),
        (0.27, 0.62), (0.30, 0.05), (0.33, 0.85), (0.36, 0.55), (0.44, 0.55),
        (0.50, 0.35), (0.56, 0.55), (1.00, 0.55),
    ]
    func path(in r: CGRect) -> Path {
        var p = Path()
        for rep in 0..<3 {
            for (i, pt) in Self.beat.enumerated() {
                let point = CGPoint(x: (pt.0 + CGFloat(rep) - phase) * r.width / 2, y: pt.1 * r.height)
                if rep == 0 && i == 0 { p.move(to: point) } else { p.addLine(to: point) }
            }
        }
        return p
    }
}

struct Card<Content: View>: View {
    var tint: Color = Theme.line
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(tint))
    }
}

struct Tag: View {
    var text: String
    var fill: Color = Theme.red
    var ink: Color = .white
    var body: some View {
        Text(text).font(.caption.bold()).foregroundStyle(ink)
            .padding(.horizontal, 8).padding(.vertical, 3).background(fill, in: Capsule())
    }
}

struct Tile: View {
    var title: String
    var value: String
    var color: Color = Theme.green
    var spoken: String?
    init(title: String, value: String, color: Color = Theme.green) { self.title = title; self.value = value; self.color = color }
    init(title: String, minutes: Int) {
        self.title = title; value = Fmt.duration(minutes: minutes); spoken = Fmt.spoken(minutes: minutes)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(Theme.dim)
            Text(value).font(.title3.bold()).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6).accessibilityLabel(spoken ?? value)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
        .accessibilityElement(children: .combine)
    }
}

/// Side by side normally, stacked when text is very large.
struct Adaptive<Content: View>: View {
    var spacing: CGFloat = 10
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var size
    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing))
                                              : AnyLayout(HStackLayout(spacing: spacing))
        layout { content }
    }
}

/// The black list look used on every screen.
extension View {
    func plannerList() -> some View { scrollContentBackground(.hidden).background(Theme.bg) }
}

/// A minute-of-day setting shown as a time picker.
struct MinutePicker: View {
    var title: String
    @Binding var minute: Int
    var body: some View {
        DatePicker(title, selection: Binding {
            Cal.at(minuteOfDay: minute, on: Date())
        } set: {
            let c = Cal.g.dateComponents([.hour, .minute], from: $0)
            minute = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        }, displayedComponents: .hourAndMinute)
    }
}

/// Number entry that accepts Arabic digits as well.
struct NumberField: View {
    var title: String
    @Binding var value: Double?
    @State private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        TextField(title, text: $text)
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
            .focused($focused)
            .onAppear { text = value.map(Fmt.number) ?? "" }
            .onChange(of: text) { _, new in value = Self.parse(new) }
            .onChange(of: value) { _, new in if !focused { text = new.map(Fmt.number) ?? "" } }
    }
    static func parse(_ s: String) -> Double? {
        let latin = s.applyingTransform(.toLatin, reverse: false) ?? s
        let clean = latin.replacingOccurrences(of: "٫", with: ".").replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespaces)
        guard let v = Double(clean), v.isFinite, v >= 0 else { return nil }
        return v
    }
}
