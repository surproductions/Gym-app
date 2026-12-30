import SwiftUI
import UIKit
import SwiftData

// Shared building blocks: equal-size icons and chips, aligned steppers, bento tiles with gentle motion,
// a sliding pill picker and up/down change chips. Used across the Workout, Food and Progress tabs.

enum Design {
    /// Day chips and the quick toggles (Music, Short on time, Travel) share this height.
    static let chipHeight: CGFloat = 54
    /// Everything Claude does carries this color.
    static let claude = Color(red: 0.85, green: 0.47, blue: 0.34)
    /// The iPhone SE and mini-sized displays: crowded screens take less room there.
    @MainActor static var shortScreen: Bool { UIScreen.main.bounds.height < 700 }
    /// Every chip icon is fitted into the same square, so a wide airplane and a thin music note look the same size.
    static let chipIcon: CGFloat = 18
    /// Icons in the small action buttons (rest timer, form, swap).
    static let actionIcon: CGFloat = 13
    static let actionHeight: CGFloat = 32
    /// The − / + buttons and the value box for weight and reps.
    static let stepSize: CGFloat = 40
    static let valueWidth: CGFloat = 76
    static let tileCorner: CGFloat = 20
    /// Cards and grouped boxes: rounder, to sit with Liquid Glass.
    static let cardCorner: CGFloat = 24
    /// Screen background: cool off-white in light mode, deep blue-black in dark mode (cards pop on it).
    static let canvas = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.035, green: 0.043, blue: 0.067, alpha: 1)
        : UIColor(red: 0.945, green: 0.953, blue: 0.973, alpha: 1) })
    /// Tile fill inside cards.
    static let tileFill = Color(.tertiarySystemFill)
    /// A raised surface: white in light mode, a light gray in dark mode (like the system segmented control).
    static let raised = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor.systemGray4 : UIColor.white })
    /// The picked half of a switch with pills: light enough to stand out on cards in sheets too, which are a lighter gray.
    static let picked = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.4, alpha: 1) : UIColor.white })
    static let spring = Animation.spring(response: 0.45, dampingFraction: 0.85)
}

// MARK: - Icons and labels

/// An SF Symbol scaled to fit a fixed square, so different symbols come out the same size.
struct SymbolBox: View {
    let name: String
    var size: CGFloat = Design.chipIcon
    var weight: Font.Weight = .semibold

    var body: some View {
        Image(systemName: name)
            .resizable()
            .scaledToFit()
            .fontWeight(weight)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Icon and title for wide buttons, centered together as one group.
struct CenteredLabel: View {
    let title: String
    let systemImage: String

    init(_ title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
            Text(title)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .multilineTextAlignment(.center)
    }
}

/// Shrinks a little while pressed.
struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.96

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Big full-width call to action (Start workout, Log a meal, Resume) with the title exactly centered.
struct PrimaryButtonStyle: ButtonStyle {
    var tint: Color? = nil
    var height: CGFloat = 52

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(height < 48 ? Font.subheadline.weight(.bold) : Font.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(minHeight: height)
            .padding(.horizontal, 16)
            .modifier(PrimaryFill(tint: tint))
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Tinted Liquid Glass capsule on iOS 26; a solid capsule on older systems.
struct PrimaryFill: ViewModifier {
    var tint: Color?
    @AppStorage(ThemeSettings.key) private var themeID = Theme.classic.id

    private var glassTint: Color {
        if let tint { return tint }
        let accent = Theme.named(themeID).accent
        return accent == .primary ? Color.blue : accent
    }

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            // Not .interactive(): buttons that vanish when tapped (Finish, Complete) froze the app with it on.
            content.glassEffect(.regular.tint(glassTint),
                                in: .capsule)
        } else {
            solid(content)
        }
        #else
        solid(content)
        #endif
    }

    private func solid(_ content: Content) -> some View {
        content.background {
            Capsule()
                .fill(tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.tint))
        }
    }
}

// MARK: - Chips

/// Capsule shared by the day picker and the quick toggles, so both rows are the same size.
struct ChipBackground: ViewModifier {
    var active: Bool
    var tint: Color?

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity)
            .frame(height: Design.chipHeight)
            .foregroundStyle(active ? Color.white : Color.primary)
            .background {
                Capsule().fill(active ? (tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.tint))
                                      : AnyShapeStyle(Color(.secondarySystemGroupedBackground)))
            }
            .overlay {
                Capsule().strokeBorder(Color.primary.opacity(active ? 0 : 0.06), lineWidth: 1)
            }
            .contentShape(Capsule())
            .animation(Design.spring, value: active)
    }
}

extension View {
    func chipStyle(active: Bool, tint: Color? = nil) -> some View {
        modifier(ChipBackground(active: active, tint: tint))
    }
}

/// Icon on top, short label underneath (Music, Short on time, Travel).
struct ToggleChipLabel: View {
    let title: String
    let systemImage: String
    var active = false
    var tint: Color? = nil

    var body: some View {
        VStack(spacing: 5) {
            SymbolBox(name: systemImage)
            Text(title)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 6)
        .chipStyle(active: active, tint: tint)
    }
}

/// Small equal-height action button (rest timer, form tips, swap). Never wraps onto a second line.
struct ActionChip: View {
    let title: String
    let systemImage: String
    var tint: Color? = nil
    var accessibility: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                SymbolBox(name: systemImage, size: Design.actionIcon)
                Text(title)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, 11)
            .frame(height: Design.actionHeight)
            .foregroundStyle(tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.tint))
            .background(Design.tileFill, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(accessibility ?? title)
    }
}

// MARK: - Steppers

/// [−] value [+] unit. Weight and reps use the same sizes so their buttons line up in one column.
struct StepperRow<Value: View>: View {
    let unit: String
    var minusLabel = "Less"
    var plusLabel = "More"
    let onMinus: () -> Void
    let onPlus: () -> Void
    @ViewBuilder var value: () -> Value

    var body: some View {
        HStack(spacing: 8) {
            StepButton(systemImage: "minus", label: minusLabel, action: onMinus)
            value()
                .frame(width: Design.valueWidth, height: Design.stepSize)
                .background(Design.tileFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            StepButton(systemImage: "plus", label: plusLabel, action: onPlus)
            Text(unit)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
            Spacer(minLength: 0)
        }
    }
}

/// One − or + button.
struct StepButton: View {
    let systemImage: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .bold))
                .frame(width: Design.stepSize, height: Design.stepSize)
                .background(Design.tileFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.9))
        .accessibilityLabel(label)
    }
}

/// A whole-number stepper in the same style (calisthenics sets, reps).
struct CountStepper: View {
    @Binding var value: Int
    var range: ClosedRange<Int> = 0...999
    var step = 1
    var unit: String
    var highlight = false

    var body: some View {
        StepperRow(unit: unit,
                   onMinus: { value = max(range.lowerBound, value - step) },
                   onPlus: { value = min(range.upperBound, value + step) }) {
            Text("\(value)")
                .font(.title3.bold().monospacedDigit())
                .foregroundStyle(highlight ? Color.green : Color.primary)
                .contentTransition(.numericText(value: Double(value)))
                .animation(.snappy, value: value)
        }
    }
}

// MARK: - Pill picker

struct PillOption<Value: Hashable>: Identifiable {
    let value: Value
    let label: String
    var id: Value { value }
}

/// Pill-shaped picker; the highlight slides between the options.
struct SegmentedPills<Value: Hashable>: View {
    let options: [PillOption<Value>]
    @Binding var selection: Value
    /// What it's for, read out before the options.
    var label = ""
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options) { opt in
                let on = opt.value == selection
                Button {
                    selection = opt.value
                } label: {
                    Text(opt.label)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(on ? Color.primary : Color.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background {
                            if on {
                                Capsule()
                                    .fill(Design.picked)
                                    .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                                    .matchedGeometryEffect(id: "pill", in: ns)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        // Only the highlight slides: what the choice changes elsewhere isn't pulled along.
        .animation(.spring(response: 0.35, dampingFraction: 0.82), value: selection)
        .padding(4)
        .background(Design.tileFill, in: Capsule())
        // In a list the line under it starts where the pills do, not under the first word.
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

// MARK: - Bento tiles and change chips

/// "↑ +12%" in green, "↓ −2 lb" in red, or gray when the change is neither good nor bad.
struct DeltaChip: View {
    let text: String
    let up: Bool
    var good: Bool? = nil

    private var color: Color {
        switch good {
        case .some(true): return .green
        case .some(false): return .red
        case .none: return .secondary
        }
    }

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: up ? "arrow.up.right" : "arrow.down.right")
                .font(.caption2.weight(.heavy))
            Text(text)
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .foregroundStyle(color)
        .background(color.opacity(0.14), in: Capsule())
    }
}

/// A bento tile: small caps title, a big number and an optional footer (a delta, a bar or a note).
struct BentoStat<Footer: View>: View {
    let title: String
    let value: String
    var systemImage: String? = nil
    var tint: Color = .secondary
    var numeric: Double = 0
    @ViewBuilder var footer: () -> Footer

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if let systemImage {
                    IconBadge(systemName: systemImage, tint: tint == .secondary ? .gray : tint, size: 26)
                }
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.bottom, 2)
            Text(value)
                .font(.title2.weight(.bold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText(value: numeric))
                .animation(.snappy, value: numeric)
            footer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Design.tileFill, in: RoundedRectangle(cornerRadius: Design.tileCorner, style: .continuous))
    }
}

extension BentoStat where Footer == EmptyView {
    init(title: String, value: String, systemImage: String? = nil, tint: Color = .secondary, numeric: Double = 0) {
        self.init(title: title, value: value, systemImage: systemImage, tint: tint, numeric: numeric, footer: { EmptyView() })
    }
}

// MARK: - Motion

/// Fades and lifts a view in when it first appears, a little later for each index (bento grids).
struct StaggeredAppear: ViewModifier {
    let index: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 10)
            .onAppear {
                guard !shown else { return }
                if reduceMotion { shown = true; return }
                withAnimation(.spring(response: 0.5, dampingFraction: 0.85).delay(Double(index) * 0.06)) { shown = true }
            }
    }
}

extension View {
    func staggeredAppear(_ index: Int) -> some View { modifier(StaggeredAppear(index: index)) }
}

extension View {
    /// For words that are a button: a finger needs 44 points, they're 19 tall. Goes on the label; the button around it gets
    /// `.padding(-TextButton.reach)`, so nothing moves.
    func easyToHit() -> some View { padding(TextButton.reach).contentShape(Rectangle()) }
}

enum TextButton { static let reach: CGFloat = 13 }

/// A capsule bar that fills in when it appears and springs to new values.
struct ProgressCapsule: View {
    let value: Double
    var tint: Color
    var height: CGFloat = 8
    @State private var shown = false

    var body: some View {
        GeometryReader { geo in
            let v = CGFloat(min(1, max(0, value)))
            ZStack(alignment: .leading) {
                Capsule().fill(tint.opacity(0.18))
                if v > 0 {
                    Capsule().fill(tint)
                        .frame(width: max(height, geo.size.width * (shown ? v : 0)))
                }
            }
        }
        .frame(height: height)
        .onAppear {
            withAnimation(.spring(response: 0.8, dampingFraction: 0.85).delay(0.1)) { shown = true }
        }
        .animation(.spring(response: 0.6, dampingFraction: 0.85), value: value)
        .accessibilityElement()
        .accessibilityValue("\(Int((min(1, max(0, value)) * 100).rounded())) percent")
    }
}

/// One short bar per item (exercises in a workout), each filled by how far along it is.
struct SegmentedProgress: View {
    let segments: [Double]
    var tint: Color
    var height: CGFloat = 8

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(segments.enumerated()), id: \.offset) { _, v in
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(tint.opacity(0.18))
                        Capsule().fill(tint).frame(width: geo.size.width * CGFloat(min(1, max(0, v))))
                    }
                }
            }
        }
        .frame(height: height)
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: segments)
        .accessibilityHidden(true)
    }
}

/// A ring that sweeps in when it appears.
struct ScoreRing: View {
    let progress: Double
    var tint: Color
    var lineWidth: CGFloat = 10
    @State private var shown = false

    var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: shown ? CGFloat(min(1, max(0, progress))) : 0)
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
        .onAppear {
            withAnimation(.spring(response: 1.0, dampingFraction: 0.9).delay(0.1)) { shown = true }
        }
        .animation(.spring(response: 0.6, dampingFraction: 0.85), value: progress)
    }
}

/// A pulsing "LIVE" badge for a workout in progress. (FriendsFeed has its own LiveBadge for friends.)
struct PulseBadge: View {
    var tint: Color = .red

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(tint)
                .frame(width: 7, height: 7)
                .phaseAnimator([false, true]) { dot, on in
                    dot.opacity(on ? 1 : 0.3).scaleEffect(on ? 1 : 0.8)
                } animation: { _ in .easeInOut(duration: 0.8) }
            Text("LIVE")
                .font(.caption2.weight(.heavy))
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(tint.opacity(0.12), in: Capsule())
        .accessibilityLabel("Workout in progress")
    }
}

// MARK: - Workout pieces from the reference designs

/// Quiet full-width button for the second choice next to a PrimaryButtonStyle one.
struct SecondaryButtonStyle: ButtonStyle {
    var height: CGFloat = 52

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(height < 48 ? Font.subheadline.weight(.bold) : Font.headline)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity)
            .frame(minHeight: height)
            .padding(.horizontal, 12)
            .background(Design.tileFill, in: Capsule())
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// The rest timer's ring of ticks. Lit ticks show the time left and go out one by one as it counts down.
struct TickRing: View {
    /// Time left, 0...1.
    let progress: Double
    var tint: Color
    var ticks = 60

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let lit = Int((Double(ticks) * min(1, max(0, progress))).rounded(.up))
            ZStack {
                ForEach(0..<ticks, id: \.self) { i in
                    Capsule()
                        .fill(i < lit ? tint : Color.secondary.opacity(0.2))
                        .frame(width: side * 0.02, height: side * (i % 5 == 0 ? 0.09 : 0.065))
                        .offset(y: -side * 0.44)
                        .rotationEffect(.degrees(Double(i) / Double(ticks) * 360))
                        .shadow(color: i < lit ? tint.opacity(0.45) : .clear, radius: 3)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(.easeInOut(duration: 0.3), value: lit)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// A six-sided badge shape (workout complete).
struct Hexagon: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        for i in 0..<6 {
            let a = Double(i) * .pi / 3 - .pi / 2
            let pt = CGPoint(x: c.x + r * CGFloat(cos(a)), y: c.y + r * CGFloat(sin(a)))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

/// "Weight (lb) · 70 · [−] [+]": a label, a big value and two wide buttons. Weight and reps sit side by side.
struct MetricStepperCard<Value: View>: View {
    let label: String
    let minusLabel: String
    let plusLabel: String
    let onMinus: () -> Void
    let onPlus: () -> Void
    @ViewBuilder var value: () -> Value

    var body: some View {
        VStack(spacing: 8) {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            value()
                .frame(maxWidth: .infinity)
                .frame(height: 36)
            HStack(spacing: 8) {
                CardStepButton(systemImage: "minus", label: minusLabel, action: onMinus)
                CardStepButton(systemImage: "plus", label: plusLabel, action: onPlus)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(Design.tileFill, in: RoundedRectangle(cornerRadius: Design.cardCorner, style: .continuous))
    }
}

/// One wide − or + in a MetricStepperCard.
struct CardStepButton: View {
    let systemImage: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .bold))
                .frame(maxWidth: .infinity)
                .frame(height: 34)
                .background(Design.raised, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle(scale: 0.92))
        .foregroundStyle(.primary)
        .accessibilityLabel(label)
    }
}

// MARK: - Wrapping layout

/// Lays chips out left to right, wrapping onto new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth + 0.5 {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, maxWidth), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX + 0.5 {   // Half a point: the sums above may be rounded.
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - Number formatting

/// 950 → "950", 14,200 → "14.2k".
func compactNumber(_ v: Double) -> String {
    let a = abs(v)
    if a >= 100_000 { return "\(Int((v / 1000).rounded()))k" }
    if a >= 10_000 { return String(format: "%.1fk", v / 1000) }
    return Int(v.rounded()).formatted()
}

/// Percent change from `before` to `now`, or nil when there's nothing to compare with.
func percentChange(_ now: Double, _ before: Double) -> Double? {
    guard before > 0 else { return nil }
    return (now - before) / before * 100
}

// MARK: - Cards and sections (clean health-app look, shared by every tab)

/// A symbol on a soft tinted rounded square.
struct IconBadge: View {
    let systemName: String
    var tint: Color
    var size: CGFloat = 32

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.18), in: RoundedRectangle(cornerRadius: size * 0.32, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Settings-style row label: the icon sits in a soft badge in the app's tint.
struct BadgeLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.icon
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.tint)
                .frame(width: 30, height: 30)
                .background(.tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            configuration.title
        }
    }
}

/// The top line of a card: badge, title and an optional note on the right.
struct CardHeader: View {
    let title: String
    let systemImage: String
    var tint: Color
    var trailing: String? = nil

    var body: some View {
        HStack(spacing: 10) {
            IconBadge(systemName: systemImage, tint: tint, size: 28)
            Text(title).font(.subheadline.weight(.semibold))
            Spacer(minLength: 8)
            if let trailing {
                Text(trailing)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

/// A rounded card for screens built from a ScrollView.
struct CardContainer: ViewModifier {
    var padding: CGFloat = 16
    /// On a sky (Home), cards are frosted glass.
    @Environment(\.glassCards) private var glass

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Design.cardCorner, style: .continuous)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if glass {
                    GlassPanel(shape: shape)
                } else {
                    shape.fill(Color(.secondarySystemGroupedBackground))
                }
            }
    }
}

extension View {
    func card(padding: CGFloat = 16) -> some View { modifier(CardContainer(padding: padding)) }

    /// Lists and forms: big sentence-case section titles and roomier spacing.
    func cleanSections() -> some View {
        self
            .headerProminence(.increased)
            .listSectionSpacing(22)
    }
}

// MARK: - Menus

extension View {
    /// The one look for every menu, settings page and form: the theme behind it, big section titles, roomy rounded groups
    /// and icons in soft badges. Goes on the List or Form.
    func menuPage(_ title: String) -> some View {
        self
            .labelStyle(BadgeLabelStyle())
            .cleanSections()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .themedBackground()
    }

    /// Behind sheets that aren't lists: the app's canvas with a glow of the workout's color.
    func sheetBackdrop(_ tint: Color) -> some View {
        background {
            ZStack {
                Design.canvas
                LinearGradient(colors: [.clear, tint.opacity(0.18)], startPoint: .center, endPoint: .bottom)
            }
            .ignoresSafeArea()
        }
    }
}

/// What a line in a menu is: its icon in a soft badge, a title and, where it helps, a few words on what it does.
/// For switches, pickers and links alike.
struct MenuLabel: View {
    let title: String
    let subtitle: String?
    let icon: String
    let tint: Color

    init(_ title: String, _ subtitle: String? = nil, icon: String, tint: Color) {
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.tint = tint
    }

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(systemName: icon, tint: tint, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Color.primary)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        // Inside a menu's button longer names would be centered.
        .multilineTextAlignment(.leading)
        .padding(.vertical, subtitle == nil ? 0 : 2)
    }
}

/// A calorie or macro number to type in a menu: the same name, icon and color wherever a meal is written down.
struct MacroField: View {
    enum Kind: String, CaseIterable {
        case calories = "Calories", protein = "Protein", carbs = "Carbs", fat = "Fat"

        var unit: String { self == .calories ? "kcal" : "g" }
        var icon: String {
            switch self {
            case .calories: "flame.fill"
            case .protein: "fork.knife"
            case .carbs: "leaf.fill"
            case .fat: "drop.fill"
            }
        }
        var tint: Color {
            switch self {
            case .calories: .orange
            case .protein: .pink
            case .carbs: .blue
            case .fat: .yellow
            }
        }
    }

    let kind: Kind
    @Binding var text: String

    var body: some View {
        HStack {
            MenuLabel(kind.rawValue, icon: kind.icon, tint: kind.tint)
            Spacer()
            TextField("0", text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(minWidth: 60, maxWidth: 100)
                .accessibilityLabel(kind.rawValue)
            Text(kind.unit).foregroundStyle(.secondary)
        }
    }
}

/// A small button inside a row or bar: filled for the main one, soft for the others.
struct ChipButtonStyle: ButtonStyle {
    var filled = false
    var tint: Color? = nil

    func makeBody(configuration: Configuration) -> some View { Chip(configuration: configuration, filled: filled, tint: tint) }

    private struct Chip: View {
        let configuration: Configuration
        let filled: Bool
        let tint: Color?
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            Group {
                if filled {
                    label.foregroundStyle(.white).modifier(PrimaryFill(tint: tint))
                } else {
                    label.foregroundStyle(tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.tint))
                        .background(Design.tileFill, in: Capsule())
                }
            }
            .contentShape(Capsule())
            .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
        }

        private var label: some View {
            configuration.label
                .labelStyle(.titleAndIcon)   // not the menus' badges
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .padding(.horizontal, 13)
                .frame(minHeight: 34)
        }
    }
}

/// The top of a sheet that isn't a list: what it's for, and a round ✕.
struct SheetTitle: View {
    let title: String
    let subtitle: String?
    let onClose: () -> Void

    init(_ title: String, subtitle: String? = nil, onClose: @escaping () -> Void) {
        self.title = title
        self.subtitle = subtitle
        self.onClose = onClose
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 8)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.subheadline.weight(.bold))
                    .frame(width: 34, height: 34)
                    .background(Design.tileFill, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
    }
}

/// A section title for ScrollView screens, matching the list titles.
struct SectionTitle: View {
    let text: String
    var trailing: String? = nil

    init(_ text: String, trailing: String? = nil) {
        self.text = text
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text).font(.title3.bold())
            Spacer()
            if let trailing {
                Text(trailing).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 4)
    }
}

/// A bold gradient tile (like "Spent this year" in a dashboard): white text on a vibrant gradient.
struct GradientTile: View {
    let title: String
    let value: String
    let subtitle: String
    let systemImage: String
    let colors: [Color]
    var numeric: Double = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 30, height: 30)
                    .background(.white.opacity(0.22), in: Circle())
            }
            Text(value)
                .font(.system(size: 30, weight: .bold, design: .rounded).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText(value: numeric))
                .animation(.snappy, value: numeric)
            Text(subtitle).font(.caption.weight(.medium)).opacity(0.85).lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: Design.cardCorner, style: .continuous))
        .shadow(color: colors[0].opacity(0.3), radius: 12, y: 6)
    }
}

extension View {
    /// For a big number under an icon badge: a short value (a single digit like "2") sits centered under the icon
    /// instead of hugging its left edge; anything wider than the icon ("1h 16m") stays left-aligned.
    func centeredUnderIcon(_ iconSize: CGFloat) -> some View {
        frame(minWidth: iconSize, alignment: .center)
    }
}

/// Dashboard tile: badge on top, big number, label, and an optional colored note.
struct DashTile: View {
    let value: String
    let label: String
    let systemImage: String
    let tint: Color
    var note: String? = nil
    var noteColor: Color = .secondary

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            IconBadge(systemName: systemImage, tint: tint, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(.system(size: 26, weight: .bold, design: .rounded).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .centeredUnderIcon(36)
                Text(label).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                if let note {
                    Text(note).font(.caption.weight(.semibold)).foregroundStyle(noteColor).lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
        .card()
    }
}

/// The round profile picture in the top bar; opens Profile (people, friends, body weight and settings).
struct ProfileButton: View {
    @Query(sort: \Person.createdAt) private var people: [Person]
    @AppStorage("activePersonID") private var activePersonID = ""
    @AppStorage(ThemeSettings.key) private var themeID = Theme.classic.id
    @State private var show = false

    private var name: String {
        (people.first { $0.id.uuidString == activePersonID } ?? people.first)?.name ?? "Me"
    }

    var body: some View {
        let accent = Theme.named(themeID).accent == .primary ? Color.blue : Theme.named(themeID).accent
        let initials = name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
        Button { show = true } label: {
            Text(initials.isEmpty ? "?" : initials)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(LinearGradient(colors: [accent, accent.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: Circle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Profile and settings")
        .sheet(isPresented: $show, onDismiss: {
            NotificationCenter.default.post(name: .profileClosed, object: nil)
        }) { SettingsView(inSheet: true) }
    }
}

extension View {
    /// For screens with several things side by side: with text any bigger than this, buttons would no longer fit on them.
    func crowded() -> some View { dynamicTypeSize(...DynamicTypeSize.xxxLarge) }

    /// Adds the profile picture to the top-right of a tab.
    func profileToolbar() -> some View {
        toolbar {
            ToolbarItem(placement: .topBarTrailing) { ProfileButton() }
        }
    }
}

/// Switches for tracking down bugs in tests (set with launch arguments like `-dbgNoSync YES`). Always off in
/// release builds.
enum DebugSwitch {
    static func on(_ key: String) -> Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: key)
        #else
        return false
        #endif
    }
}

extension Notification.Name {
    /// The profile sheet closed (settings like units may have changed).
    static let profileClosed = Notification.Name("profileClosed")
    /// The icon on the home screen is another one now.
    static let appIconChanged = Notification.Name("appIconChanged")
}

// MARK: - Number fields

/// Every number field (weights, reps, body weight, water amounts) selects what's in it when tapped, so typing a new
/// number replaces the old one. Before, the cursor landed wherever the tap was: typing 12 into an 8 could give 128
/// (or 812). Text fields for names and notes keep the normal cursor.
struct SelectNumbersOnFocus: ViewModifier {
    func body(content: Content) -> some View {
        content.onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { note in
            guard let field = note.object as? UITextField,
                  field.keyboardType == .numberPad || field.keyboardType == .decimalPad,
                  !(field.text ?? "").isEmpty else { return }
            // After UIKit has placed the cursor from the tap.
            DispatchQueue.main.async { field.selectAll(nil) }
        }
    }
}

/// "1 set", "3 sets": a count with its word, singular for one.
func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
