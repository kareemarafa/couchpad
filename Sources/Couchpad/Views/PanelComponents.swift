import CouchpadCore
import SwiftUI

/// Screens the popover can show besides the pairing flow.
enum PanelTab: String, CaseIterable, Identifiable {
    case remote = "Remote", menu = "Menu", apps = "Apps"
    var id: String { rawValue }
}

enum PanelRoute: Equatable {
    case home
    case keyboard
    case settings
    case notifications
    case macros
    case editMacro(Macro)

    /// Settings and the pages under it light up the gear button.
    var isSettings: Bool {
        switch self {
        case .settings, .notifications, .macros, .editMacro: return true
        case .home, .keyboard: return false
        }
    }
}

/// Back button, centered title and an optional trailing control.
struct NavBar<Trailing: View>: View {
    let title: String
    var subtitle: String?
    let back: (() -> Void)?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        ZStack {
            VStack(spacing: 1) {
                Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                if let subtitle {
                    Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(.horizontal, 48)
            HStack {
                if let back {
                    GlassButton(symbol: "chevron.backward", size: 30, help: "Back", action: back)
                }
                Spacer()
                trailing()
            }
        }
        .frame(height: 40)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }
}

extension NavBar where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil, back: (() -> Void)?) {
        self.init(title: title, subtitle: subtitle, back: back) { EmptyView() }
    }
}

/// Small bold heading above a group.
struct GroupHeader: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
            .padding(.top, 14)
            .padding(.bottom, 6)
    }
}

/// Caption under a group.
struct GroupFootnote: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 2)
            .padding(.top, 6)
    }
}

/// Rounded, outlined group of rows separated by inset dividers.
struct GroupCard<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) { content() }
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.primary.opacity(0.1)))
    }
}

struct RowDivider: View {
    var inset: CGFloat = 12
    var body: some View { Divider().padding(.leading, inset).padding(.trailing, 12) }
}

/// A settings-style row: optional colored tile, title and subtitle, then a trailing control.
struct SettingsRow<Trailing: View>: View {
    var symbol: String?
    var tint: Color = .gray
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 10) {
            if let symbol { IconTile(symbol: symbol, tint: tint) }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13))
                if let subtitle {
                    Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            trailing()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(minHeight: 44)
    }
}

/// Colored rounded square holding a white symbol.
struct IconTile: View {
    let symbol: String
    var tint: Color = .gray
    var size: CGFloat = 26

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).fill(tint.gradient))
    }
}

/// Full-width blue capsule button.
struct PrimaryButton: View {
    let title: String
    var symbol: String?
    var isBusy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if isBusy {
                    ProgressView().controlSize(.small).tint(.white)
                } else if let symbol {
                    Image(systemName: symbol)
                }
                Text(title)
            }
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 30)
            .background(Capsule().fill(Color.accentColor.gradient))
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
    }
}

/// Small capsule button: blue for the main action, gray otherwise.
struct CapsuleButton: View {
    let title: String
    var prominent = false
    var destructive = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(prominent ? Color.white : (destructive ? Color.red : Color.primary))
                .padding(.horizontal, 12)
                .frame(minHeight: 24)
                .background(Capsule().fill(prominent ? AnyShapeStyle(Color.accentColor.gradient)
                                                     : AnyShapeStyle(Color.primary.opacity(0.12))))
                .opacity(isEnabled ? 1 : 0.45)
                .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
    }
}

/// Round minus button for removing a row.
struct RemoveButton: View {
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "minus.circle.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, .red)
                .font(.system(size: 16))
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Scrollable page body with the usual side padding.
struct PanelPage<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(spacing: 0) { content() }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
        }
    }
}
