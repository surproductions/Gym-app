import SwiftUI
import UIKit

// The app icon picker: swipe through the icons on a home-screen-style stage. The centered one is shown big
// with its name and a line about it; the one in use is marked "Your icon".

struct AppIconOption: Identifiable, Hashable {
    /// "Default", or the alternate icon's name without "AppIcon-".
    let id: String
    let name: String
    let blurb: String
    let glow: Color

    var iconName: String? { id == "Default" ? nil : "AppIcon-" + id }
    var preview: String { "Preview-" + id }

    static let all: [AppIconOption] = [
        AppIconOption(id: "Default", name: "Classic", blurb: "Red, blue and gold plates on slate.", glow: Color(hex: 0x4C6EF5)),
        AppIconOption(id: "Blueprint", name: "Blueprint", blurb: "The mark as drawn, on blue grid paper.", glow: Color(hex: 0x3D8BFF)),
        AppIconOption(id: "Light", name: "Clean Light", blurb: "The classic plates on bright white.", glow: Color(hex: 0xC9D6F2)),
        AppIconOption(id: "Mono", name: "Mono", blurb: "Black and white, nothing else.", glow: Color(hex: 0x9A9A9A)),
        AppIconOption(id: "Crimson", name: "Crimson", blurb: "Red plates glowing on dark crimson.", glow: Color(hex: 0xE5383B)),
        AppIconOption(id: "Forest", name: "Forest", blurb: "Fresh greens on a deep forest floor.", glow: Color(hex: 0x2FBF71)),
        AppIconOption(id: "Midnight", name: "Midnight", blurb: "Electric blue on deep navy.", glow: Color(hex: 0x3AD1FF)),
        AppIconOption(id: "Neon", name: "Neon", blurb: "Glowing green and pink on pure black.", glow: Color(hex: 0x39FF88)),
        AppIconOption(id: "Sunset", name: "Sunset", blurb: "Warm plates on a purple-to-orange sky.", glow: Color(hex: 0xFF9F1C)),
        AppIconOption(id: "Ocean", name: "Ocean", blurb: "Teal plates over deep water.", glow: Color(hex: 0x2EE6D6)),
        AppIconOption(id: "Cockpit", name: "Glass Cockpit", blurb: "Amber and cyan instruments on black glass.", glow: Color(hex: 0xFFB000)),
        AppIconOption(id: "Gold", name: "Gold Rush", blurb: "Gold plates on black. A bit fancy.", glow: Color(hex: 0xF5C542)),
        AppIconOption(id: "Camo", name: "Camo", blurb: "Khaki plates on olive camouflage.", glow: Color(hex: 0xC2B280)),
        AppIconOption(id: "Vapor", name: "Vaporwave", blurb: "Hot pink and cyan on purple. Very 80s.", glow: Color(hex: 0xFF6AD5)),
        AppIconOption(id: "Acid", name: "Acid Wash", blurb: "Cream plates on faded, speckled denim.", glow: Color(hex: 0x7FA3CF)),
        AppIconOption(id: "Beast", name: "Beast Mode", blurb: "Black iron on blood red.", glow: Color(hex: 0xFF3B30)),
    ]

    /// The id of the icon the app is using right now.
    static func currentID() -> String {
        guard let name = UIApplication.shared.alternateIconName else { return "Default" }
        let id = String(name.dropFirst("AppIcon-".count))
        return all.contains { $0.id == id } ? id : "Default"
    }

    static func option(_ id: String) -> AppIconOption { all.first { $0.id == id } ?? all[0] }
}

struct AppIconPickerView: View {
    @State private var selection: String?
    @State private var current: String
    @State private var error: String?
    /// The icon being changed to: iOS can take a few seconds.
    @State private var changing: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let options = AppIconOption.all

    init() {
        let id = AppIconOption.currentID()
        _selection = State(initialValue: id)
        _current = State(initialValue: id)
    }

    private var selected: AppIconOption { AppIconOption.option(selection ?? current) }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let icon = min(132, w * 0.32)
            ZStack {
                stageBackground
                VStack(spacing: 0) {
                    Spacer(minLength: 4)
                    ZStack {
                        PhoneOutline()
                            .frame(width: min(250, w * 0.62), height: min(440, geo.size.height * 0.56))
                        carousel(width: w, icon: icon)
                    }
                    pageDots
                        .padding(.top, 20)
                    details
                        .padding(.top, 18)
                    Spacer(minLength: 4)
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .navigationTitle("App icon")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .sensoryFeedback(.selection, trigger: selection)
    }

    // MARK: Pieces

    /// Black stage with a soft glow in the centered icon's color.
    private var stageBackground: some View {
        ZStack {
            Color.black
            RadialGradient(colors: [selected.glow.opacity(0.5), selected.glow.opacity(0.12), .clear],
                           center: UnitPoint(x: 0.5, y: 0.36), startRadius: 10, endRadius: 420)
                .blur(radius: 20)
                .animation(.easeInOut(duration: 0.5), value: selection)
        }
        .ignoresSafeArea()
    }

    private func carousel(width w: CGFloat, icon: CGFloat) -> some View {
        let calm = reduceMotion
        return ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 0) {
                ForEach(options) { opt in
                    iconCell(opt, size: icon)
                        .containerRelativeFrame(.horizontal)
                        // Neighbors shrink, fade, blur and turn away a little; the centered icon is full size.
                        .scrollTransition(.interactive.threshold(.centered), axis: .horizontal) { content, phase in
                            let t = CGFloat(min(1, abs(phase.value)))
                            return content
                                .scaleEffect(1 - 0.36 * t)
                                .opacity(Double(1 - 0.5 * t))
                                .blur(radius: calm ? 0 : 2.5 * t)
                                .rotation3DEffect(.degrees(calm ? 0 : -24 * phase.value), axis: (x: 0, y: 1, z: 0))
                        }
                        .id(opt.id)
                        .onTapGesture {
                            withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { selection = opt.id }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(opt.name) icon\(opt.id == current ? ", in use" : "")")
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, w / 3, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $selection, anchor: .center)
        .frame(height: icon + 80)
    }

    private func iconCell(_ opt: AppIconOption, size: CGFloat) -> some View {
        VStack(spacing: 10) {
            Image(opt.preview)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                }
                .shadow(color: opt.glow.opacity(0.5), radius: 24, y: 10)
            Text("Gym Log")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
        }
        .padding(.vertical, 24)
    }

    /// One dot per icon; the centered one stretches into a pill.
    private var pageDots: some View {
        HStack(spacing: 5) {
            ForEach(options) { opt in
                Capsule()
                    .fill(opt.id == selected.id ? Color.white : Color.white.opacity(0.28))
                    .frame(width: opt.id == selected.id ? 18 : 6, height: 6)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: selection)
        .accessibilityHidden(true)
    }

    private var details: some View {
        let opt = selected
        let inUse = opt.id == current
        return VStack(spacing: 10) {
            Text(opt.name)
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .contentTransition(.interpolate)
            Text(opt.blurb)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.65))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
                .contentTransition(.opacity)
            Group {
                if inUse {
                    HStack(spacing: 6) {
                        Circle().fill(Color.green).frame(width: 7, height: 7)
                        Text("Your icon").font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(0.12), in: Capsule())
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
                } else {
                    Button {
                        apply(opt)
                    } label: {
                        Text(changing == opt.id ? "Changing…" : "Use this icon")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 22)
                            .padding(.vertical, 10)
                            .background(Color.white, in: Capsule())
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(changing == opt.id)
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
                }
            }
            .padding(.top, 4)
            if let error {
                Text(error).font(.caption).foregroundStyle(.red)
            }
        }
        .frame(minHeight: 160, alignment: .top)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: selection)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: current)
    }

    private func apply(_ opt: AppIconOption) {
        guard UIApplication.shared.supportsAlternateIcons else {
            error = "This iPhone can't change app icons."
            return
        }
        error = nil
        changing = opt.id
        Task { @MainActor in
            let done = await ThemeSettings.setIcon(opt.iconName)
            // Another icon was picked while this one was on its way: that one has the say now.
            guard changing == opt.id else { return }
            changing = nil
            if done {
                current = AppIconOption.currentID()
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } else {
                error = "Couldn't change the icon. Try again."
            }
        }
    }
}

/// The edge of an iPhone behind the centered icon, as if it sits on a home screen.
private struct PhoneOutline: View {
    var body: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 56, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.38), .white.opacity(0.08)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 6)
            RoundedRectangle(cornerRadius: 48, style: .continuous)
                .fill(Color.white.opacity(0.035))
                .padding(10)
            Capsule()
                .fill(Color.white.opacity(0.14))
                .frame(width: 76, height: 22)
                .padding(.top, 20)
        }
        .accessibilityHidden(true)
    }
}

/// A row that opens the picker, showing the icon in use.
struct AppIconRow: View {
    @State private var currentID = "Default"

    var body: some View {
        NavigationLink {
            AppIconPickerView()
        } label: {
            HStack(spacing: 12) {
                Image(AppIconOption.option(currentID).preview)
                    .resizable()
                    .frame(width: 36, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading) {
                    Text("App icon")
                    Text(AppIconOption.option(currentID).name).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .onAppear { currentID = AppIconOption.currentID() }
        // Picking a theme just below it can bring another icon along.
        .onReceive(NotificationCenter.default.publisher(for: .appIconChanged)) { _ in currentID = AppIconOption.currentID() }
    }
}
