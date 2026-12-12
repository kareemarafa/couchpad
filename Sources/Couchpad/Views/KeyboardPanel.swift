import SwiftUI

/// Mirrors what you type into the focused text field on the Apple TV.
struct KeyboardPanel: View {
    @EnvironmentObject private var model: AppModel
    let close: () -> Void

    @State private var text = ""
    @State private var sendTask: Task<Void, Never>?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Type on Apple TV").font(.headline)
                Spacer()
                Button("Done", action: close).keyboardShortcut(.cancelAction)
            }
            Text("Select a search or text field on the TV, then type here. The TV's field updates as you type.")
                .font(.caption).foregroundStyle(.secondary)
            TextField("Text", text: $text)
                .textFieldStyle(.roundedBorder)
                .font(.title3)
                .focused($focused)
                .onChange(of: text) { scheduleSend($0) }
                .onSubmit {
                    sendTask?.cancel()
                    Task {
                        await model.setText(text)
                        await model.perform(.select)
                    }
                }
            HStack {
                Button("Clear") { text = "" }
                Spacer()
                Text("↩ sends Select").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(14)
        .onAppear { focused = true }
        .onDisappear { sendTask?.cancel() }
    }

    /// Waits for a short pause in typing so each keystroke isn't a round trip.
    private func scheduleSend(_ value: String) {
        sendTask?.cancel()
        sendTask = Task {
            try? await Task.sleep(nanoseconds: 180_000_000)
            guard !Task.isCancelled else { return }
            await model.setText(value)
        }
    }
}
