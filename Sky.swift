import SwiftUI

// MARK: - Sky (Design B)
//
// Home sits on a sky that follows the time of day (dawn, day, dusk, night) and fades into the normal background
// further down. The cards on it are frosted glass, so the sky shows through them a little.

enum SkyTime: CaseIterable {
    case dawn, day, dusk, night

    static func at(_ date: Date) -> SkyTime {
        switch Calendar.current.component(.hour, from: date) {
        case 5..<10: return .dawn
        case 10..<17: return .day
        case 17..<21: return .dusk
        default: return .night
        }
    }

    /// The sky from the top of the screen down, for dark and light appearance.
    func colors(dark: Bool) -> [Color] {
        switch (self, dark) {
        case (.dawn, true): return [Color(hex: 0x24325F), Color(hex: 0x6A4A7E), Color(hex: 0xB9706A)]
        case (.dawn, false): return [Color(hex: 0x95B2E6), Color(hex: 0xE3B6CC), Color(hex: 0xF7CDB2)]
        case (.day, true): return [Color(hex: 0x0F3770), Color(hex: 0x1C5FA0), Color(hex: 0x2985B0)]
        case (.day, false): return [Color(hex: 0x62A8F2), Color(hex: 0x9DCDF8), Color(hex: 0xD6ECFC)]
        case (.dusk, true): return [Color(hex: 0x2E1757), Color(hex: 0x6E2B68), Color(hex: 0xB5513F)]
        case (.dusk, false): return [Color(hex: 0x9583D6), Color(hex: 0xE19EBF), Color(hex: 0xF6C39E)]
        case (.night, true): return [Color(hex: 0x0A1036), Color(hex: 0x1F2A70), Color(hex: 0x41449E)]
        case (.night, false): return [Color(hex: 0x5563B0), Color(hex: 0x8C97D6), Color(hex: 0xC8CEF0)]
        }
    }

    /// Where the low light in the sky sits (the sun rising, high, setting; the moon at night).
    var glow: UnitPoint {
        switch self {
        case .dawn: return UnitPoint(x: 0.12, y: 0.72)
        case .day: return UnitPoint(x: 0.82, y: 0.08)
        case .dusk: return UnitPoint(x: 0.88, y: 0.75)
        case .night: return UnitPoint(x: 0.8, y: 0.12)
        }
    }
}

/// The sky behind a screen: the time-of-day gradient at the top, fading into the canvas.
struct SkyBackground: View {
    @Environment(\.colorScheme) private var scheme
    /// How tall the sky is before it has faded out.
    var height: CGFloat = 560
    /// Always this sky (for previews and screenshots); nil follows the clock.
    var fixed: SkyTime? = nil

    var body: some View {
        TimelineView(.everyMinute) { tl in
            let time = fixed ?? SkyTime.at(tl.date)
            let sky = time.colors(dark: scheme == .dark)
            ZStack(alignment: .top) {
                Design.canvas
                ZStack {
                    LinearGradient(colors: sky, startPoint: .top, endPoint: .bottom)
                    RadialGradient(colors: [sky[sky.count - 1].opacity(0.9), sky[sky.count - 1].opacity(0)],
                                   center: time.glow, startRadius: 0, endRadius: 300)
                        .blendMode(.plusLighter)
                        .opacity(scheme == .dark ? 0.55 : 0.35)
                }
                .frame(height: height)
                .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.5),
                                             .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
            }
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 2), value: time)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Glass cards

private struct GlassCardsKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Cards (`.card()`) inside are frosted glass instead of solid, for screens with a sky or picture behind them.
    var glassCards: Bool {
        get { self[GlassCardsKey.self] }
        set { self[GlassCardsKey.self] = newValue }
    }
}

/// A frosted-glass panel: the background blurred through it, a little darker (or lighter) so text stays easy to
/// read, and a bright rim along the top edge like the edge of a pane of glass.
struct GlassPanel<S: InsettableShape>: View {
    let shape: S
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        shape.fill(.ultraThinMaterial)
            .overlay(shape.fill(dark ? Color.black.opacity(0.24) : Color.white.opacity(0.34)))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(dark ? 0.30 : 0.85), .white.opacity(dark ? 0.05 : 0.3)],
                                                       startPoint: .top, endPoint: .bottom),
                                        lineWidth: 1))
        // No drop shadow: on top of the blur it would cost every frame while Home scrolls, and the glass reads
        // fine without one.
    }
}
