import CouchpadCore
import SwiftUI

/// Translucent "glass" surfaces that sit on the popover's vibrancy.
/// Built from `Color.primary` so they read in both light and dark mode.
enum GlassTint {
    static let fill = Color.primary.opacity(0.09)
    static let fillPressed = Color.primary.opacity(0.2)
    static let stroke = Color.primary.opacity(0.14)
    static let highlight = LinearGradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0.0)],
                                          startPoint: .top, endPoint: .bottom)

    static func circle(pressed: Bool = false) -> some View {
        Circle()
            .fill(pressed ? fillPressed : fill)
            .overlay(Circle().fill(highlight))
            .overlay(Circle().stroke(stroke, lineWidth: 1))
            .shadow(color: .black.opacity(0.18), radius: 3, y: 2)
    }

    static func capsule() -> some View {
        Capsule()
            .fill(fill)
            .overlay(Capsule().fill(highlight))
            .overlay(Capsule().stroke(stroke, lineWidth: 1))
            .shadow(color: .black.opacity(0.18), radius: 3, y: 2)
    }
}

extension View {
    /// Real Liquid Glass on macOS 26 and later; the drawn tint before that.
    @ViewBuilder
    func liquidGlass<S: Shape>(in shape: S, interactive: Bool = true, fallback: () -> some View) -> some View {
        if #available(macOS 26.0, *) {
            glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            background(fallback())
        }
    }
}

/// Round glass button with an optional caption underneath.
struct GlassButton: View {
    let symbol: String
    var caption: String?
    var size: CGFloat = 46
    var tint: Color = .primary
    /// Solid fill instead of glass, e.g. for a button showing an active state.
    var fill: Color?
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                icon
                if let caption {
                    Text(caption).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(GlassPressStyle())
        .help(help)
        .accessibilityLabel(caption ?? help)
    }

    @ViewBuilder private var icon: some View {
        let image = Image(systemName: symbol)
            .font(.system(size: size * 0.4, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
        if let fill {
            image.background(Circle().fill(fill))
        } else {
            image.liquidGlass(in: Circle()) { GlassPressBackground() }
        }
    }
}

/// Lets the circle behind a glass button darken while pressed.
private struct GlassPressBackground: View {
    @Environment(\.glassPressed) private var pressed
    var body: some View { GlassTint.circle(pressed: pressed) }
}

private struct GlassPressedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var glassPressed: Bool {
        get { self[GlassPressedKey.self] }
        set { self[GlassPressedKey.self] = newValue }
    }
}

struct GlassPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.glassPressed, configuration.isPressed)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

/// A capsule holding three related buttons, e.g. previous / play-pause / next.
struct GlassPill: View {
    struct Item: Identifiable {
        let id: String
        let symbol: String
        let help: String
        var tint: Color = .primary
        let action: () -> Void
    }

    let items: [Item]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items) { item in
                Button(action: item.action) {
                    Image(systemName: item.symbol)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(item.tint)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .help(item.help)
                .accessibilityLabel(item.help)
            }
        }
        .padding(.horizontal, 6)
        .liquidGlass(in: Capsule()) { GlassTint.capsule() }
    }
}

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

/// The big glass clickpad: click the center to select, the ring for a
/// direction, or swipe across it.
struct ClickpadView: View {
    let diameter: CGFloat
    let send: (RemoteCommand) -> Void

    @State private var pressed: RemoteCommand?
    private var geometry: ClickpadGeometry { ClickpadGeometry(diameter: Double(diameter)) }
    private var centerDiameter: CGFloat { diameter * CGFloat(ClickpadGeometry.centerFraction) * 1.6 }

    var body: some View {
        ZStack {
            Color.clear
                .liquidGlass(in: Circle()) {
                    Circle()
                        .fill(GlassTint.fill)
                        .overlay(Circle().fill(GlassTint.highlight))
                        .overlay(Circle().stroke(GlassTint.stroke, lineWidth: 1))
                        .shadow(color: .black.opacity(0.2), radius: 6, y: 3)
                }
            ringHighlight
            ForEach([RemoteCommand.up, .down, .left, .right], id: \.self) { direction in
                Image(systemName: direction.symbol)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.primary.opacity(pressed == direction ? 0.95 : 0.55))
                    .offset(chevronOffset(direction))
            }
            Circle()
                .fill(pressed == .select ? GlassTint.fillPressed : Color.primary.opacity(0.06))
                .overlay(Circle().stroke(GlassTint.stroke, lineWidth: 1))
                .frame(width: centerDiameter, height: centerDiameter)
        }
        .frame(width: diameter, height: diameter)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if pressed == nil {
                        pressed = geometry.command(forClickAt: value.startLocation.x, value.startLocation.y)
                    }
                }
                .onEnded { value in
                    pressed = nil
                    let start = (x: Double(value.startLocation.x), y: Double(value.startLocation.y))
                    let end = (x: Double(value.location.x), y: Double(value.location.y))
                    if let command = geometry.command(from: start, to: end) { send(command) }
                }
        )
        .accessibilityElement()
        .accessibilityLabel("Clickpad")
        .accessibilityAction { send(.select) }
        .accessibilityAction(named: "Up") { send(.up) }
        .accessibilityAction(named: "Down") { send(.down) }
        .accessibilityAction(named: "Left") { send(.left) }
        .accessibilityAction(named: "Right") { send(.right) }
    }

    /// Light wash over the pressed quarter of the ring.
    @ViewBuilder private var ringHighlight: some View {
        if let pressed, pressed != .select {
            let angle: Double = [.right: 0, .down: 90, .left: 180, .up: 270][pressed] ?? 0
            let ring = (diameter - centerDiameter) / 2
            Circle()
                .trim(from: 0, to: 0.25)
                .stroke(Color.primary.opacity(0.1), lineWidth: ring)
                .rotationEffect(.degrees(angle - 45))
                .frame(width: diameter - ring, height: diameter - ring)
        }
    }

    private func chevronOffset(_ direction: RemoteCommand) -> CGSize {
        let distance = (diameter / 2 + centerDiameter / 2) / 2 + 4
        switch direction {
        case .up: return CGSize(width: 0, height: -distance)
        case .down: return CGSize(width: 0, height: distance)
        case .left: return CGSize(width: -distance, height: 0)
        default: return CGSize(width: distance, height: 0)
        }
    }
}
