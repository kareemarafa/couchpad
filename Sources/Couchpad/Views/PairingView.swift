import CouchpadCore
import SwiftUI

/// First run: nothing paired yet.
struct WelcomeView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            IconTile(symbol: "appletv.fill", tint: .gray, size: 64)
            Text("Welcome to Couchpad").font(.system(size: 18, weight: .semibold))
            Text("Control your Apple TV from the menu bar. Couchpad talks to it directly over your network; no account needed.")
                .font(.system(size: 13)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            PrimaryButton(title: "Find Apple TVs", symbol: "magnifyingglass") { model.beginPairing() }
                .padding(.top, 6)
            Spacer()
        }
        .padding(.horizontal, 24)
    }
}

/// "Apple TVs": the devices found on the network, each with a Pair button.
struct AppleTVsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            NavBar(title: "Apple TVs", back: { model.cancelPairing() })
            PanelPage {
                GroupHeader("Nearby Devices")
                content
                GroupFootnote("Your Mac and Apple TV need to be on the same network.")
            }
            PrimaryButton(title: isScanning ? "Scanning…" : "Scan Network", symbol: "arrow.clockwise",
                          isBusy: isScanning) { model.beginPairing() }
                .disabled(isScanning)
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
        }
    }

    private var isScanning: Bool { model.pairing == .scanning }

    private var devices: [DiscoveredDevice] {
        if case .choose(let devices) = model.pairing { return devices }
        return model.discovered.filter(\.isAppleTV)  // last results while rescanning
    }

    @ViewBuilder private var content: some View {
        if case .failed(let message) = model.pairing {
            GroupCard {
                HStack(alignment: .top, spacing: 10) {
                    IconTile(symbol: "exclamationmark.triangle.fill", tint: .orange)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Something went wrong").font(.system(size: 13, weight: .medium))
                        Text(message).font(.system(size: 11)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
            }
        } else if devices.isEmpty {
            GroupCard {
                if isScanning {
                    SettingsRow(title: "Looking for Apple TVs…") { ProgressView().controlSize(.small) }
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("No Apple TV found").font(.system(size: 13, weight: .medium))
                        Text("Check that it's awake, and that Couchpad may use the local network (System Settings › Privacy & Security › Local Network).")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        } else {
            GroupCard {
                ForEach(Array(devices.enumerated()), id: \.element.id) { index, device in
                    if index > 0 { RowDivider() }
                    DeviceRow(device: device)
                }
            }
        }
    }
}

private struct DeviceRow: View {
    @EnvironmentObject private var model: AppModel
    let device: DiscoveredDevice

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "appletv.fill")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .frame(width: 32, height: 32)
                .background(Circle().fill(Color.primary.opacity(0.1)))
            VStack(alignment: .leading, spacing: 2) {
                Text(device.name).font(.system(size: 14, weight: .medium)).lineLimit(1)
                Text(device.model).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                Text(device.address).font(.system(size: 10)).foregroundStyle(.tertiary).lineLimit(1)
            }
            Spacer(minLength: 6)
            CapsuleButton(title: device.id == model.device?.id ? "Re-pair" : "Pair", prominent: true) {
                model.choose(device)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}

/// Ready → AirPlay code → Companion code, with a two-step indicator.
struct PairingStepsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            if let device = model.pairing?.device {
                NavBar(title: device.name, subtitle: device.model, back: { model.cancelPairing() })
                StepIndicator(current: model.pairing?.step ?? .airplay)
                    .padding(.horizontal, 18)
                Spacer(minLength: 0)
                stage(device)
                    .padding(.horizontal, 24)
                Spacer(minLength: 0)
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder private func stage(_ device: DiscoveredDevice) -> some View {
        switch model.pairing {
        case .ready:
            VStack(spacing: 12) {
                IconTile(symbol: "appletv.fill", tint: .gray, size: 52)
                Text("Ready to Pair").font(.system(size: 17, weight: .semibold)).padding(.top, 6)
                (Text("Pairing has two steps: ") + Text("AirPlay").bold() + Text(", then ")
                    + Text("Companion").bold() + Text(". Both are needed for full remote control."))
                    .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                PrimaryButton(title: "Start Pairing") { model.startPairing() }
                    .keyboardShortcut(.defaultAction)
                    .padding(.top, 8)
            }
        case .starting(_, let proto):
            Working(title: "Asking \(device.name) for a code…", detail: Self.purpose(proto))
        case .enterCode(_, let proto):
            CodeEntry(proto: proto).id(proto)
        case .verifying:
            Working(title: "Pairing…", detail: "")
        case .codeRejected(_, let proto, let message):
            VStack(spacing: 12) {
                Image(systemName: "xmark.octagon.fill").font(.system(size: 36)).foregroundStyle(.orange)
                Text("That didn't work").font(.system(size: 17, weight: .semibold))
                Text(message).font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                PrimaryButton(title: "Show a New Code") { model.requestNewCode() }
                    .keyboardShortcut(.defaultAction)
                    .padding(.top, 6)
                if proto == .airplay { SkipAirPlayButton() }
            }
        default:
            EmptyView()
        }
    }

    static func purpose(_ proto: PairingProtocol) -> String {
        switch proto {
        case .airplay: return "AirPlay lets Couchpad switch speakers and change the volume."
        case .companion: return "Companion lets Couchpad press buttons, open apps and type."
        }
    }
}

private struct StepIndicator: View {
    let current: PairingProtocol

    var body: some View {
        HStack(spacing: 10) {
            step(1, "AirPlay", state: current == .airplay ? .active : .done)
            Rectangle().fill(Color.primary.opacity(0.15)).frame(height: 1)
            step(2, "Companion", state: current == .companion ? .active : .pending)
        }
        .frame(height: 28)
    }

    private enum StepState { case pending, active, done }

    private func step(_ number: Int, _ title: String, state: StepState) -> some View {
        HStack(spacing: 6) {
            ZStack {
                switch state {
                case .active:
                    Circle().fill(Color.accentColor)
                    Text("\(number)").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                case .done:
                    Circle().fill(Color.green)
                    Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.white)
                case .pending:
                    Circle().stroke(Color.secondary, lineWidth: 1)
                    Text("\(number)").font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                }
            }
            .frame(width: 16, height: 16)
            Text(title)
                .font(.system(size: 13, weight: state == .active ? .semibold : .regular))
                .foregroundStyle(state == .pending ? .secondary : .primary)
        }
        .fixedSize()
    }
}

private struct Working: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 10) {
            ProgressView()
            Text(title).font(.system(size: 14, weight: .semibold)).multilineTextAlignment(.center)
            if !detail.isEmpty {
                Text(detail).font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
    }
}

private struct SkipAirPlayButton: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Button("Skip AirPlay (no speaker switching)") { model.skipAirPlayPairing() }
            .buttonStyle(.borderless)
            .font(.system(size: 11))
            .padding(.top, 4)
    }
}

private struct CodeEntry: View {
    @EnvironmentObject private var model: AppModel
    let proto: PairingProtocol
    @State private var code = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "lock.fill").font(.system(size: 40)).foregroundStyle(Color.accentColor)
            Text("Enter Code").font(.system(size: 17, weight: .semibold)).padding(.top, 4)
            Text("Enter the 4-digit code shown on your TV.")
                .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            TextField("0000", text: $code)
                .font(.system(size: 32, weight: .semibold, design: .rounded).monospacedDigit())
                .multilineTextAlignment(.center)
                .textFieldStyle(.plain)
                .frame(width: 168, height: 58)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.1)))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(focused ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: focused ? 2 : 1))
                .focused($focused)
                .onChange(of: code) { newValue in
                    let digits = String(newValue.filter(\.isNumber).prefix(4))
                    if digits != newValue { code = digits }
                }
                .onSubmit(submit)
                .onAppear { focused = true }
                .padding(.vertical, 6)
            HStack(spacing: 12) {
                Button { model.cancelPairing() } label: {
                    Text("Cancel").frame(maxWidth: .infinity, minHeight: 28)
                        .background(Capsule().fill(Color.primary.opacity(0.12)))
                        .contentShape(Capsule())
                }
                .buttonStyle(PressableStyle())
                .keyboardShortcut(.cancelAction)
                Button(action: submit) {
                    Text("Pair").foregroundStyle(code.count == 4 ? Color.white : Color.secondary)
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .background(Capsule().fill(code.count == 4 ? Color.accentColor : Color.primary.opacity(0.06)))
                        .contentShape(Capsule())
                }
                .buttonStyle(PressableStyle())
                .disabled(code.count != 4)
            }
            .font(.system(size: 14, weight: .medium))
            if proto == .airplay { SkipAirPlayButton() }
        }
    }

    private func submit() {
        guard code.count == 4 else { return }
        model.submitCode(code)
    }
}
