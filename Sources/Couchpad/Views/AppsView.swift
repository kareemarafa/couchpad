import CouchpadCore
import SwiftUI

struct AppsView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var icons: AppIconStore
    @State private var query = ""

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search Apps", text: $query).textFieldStyle(.plain)
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .font(.system(size: 14))
                .padding(.horizontal, 12)
                .frame(height: 34)
                .liquidGlass(in: Capsule(), interactive: false) { GlassTint.capsule() }
                GlassButton(symbol: "arrow.clockwise", size: 34, help: "Reload apps") {
                    Task { await model.loadApps() }
                }
            }
            .padding(.horizontal, 14)

            let apps = TVApp.filter(model.apps, query: query)
            if model.appsLoading && model.apps.isEmpty {
                Spacer()
                ProgressView()
                Spacer()
            } else if apps.isEmpty {
                Spacer()
                Text(model.apps.isEmpty ? "No apps loaded yet." : "No apps match “\(query)”.")
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(apps) { app in AppTile(app: app, image: icons.images[app.id]) }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 12)
                }
            }
        }
        .task {
            if model.apps.isEmpty && model.isConnected {
                await model.loadApps()
            } else {
                icons.load(model.apps, fetch: model.preferences.fetchAppIcons)
            }
        }
    }
}

private struct AppTile: View {
    @EnvironmentObject private var model: AppModel
    let app: TVApp
    let image: NSImage?

    var body: some View {
        Button { model.launch(app) } label: {
            VStack(spacing: 6) {
                AppIcon(app: app, size: 54, image: image)
                Text(app.name).font(.system(size: 11)).lineLimit(1).truncationMode(.tail)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .help(app.name)
    }
}

/// An app's tile: its App Store icon when fetched, a symbol for Apple's built-in
/// apps, the first letter otherwise. (The Apple TV doesn't send app artwork.)
struct AppIcon: View {
    let app: TVApp
    let size: CGFloat
    var image: NSImage?

    var body: some View {
        if let image {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fill)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).stroke(Color.white.opacity(0.12)))
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        let style = Self.builtIn[app.id]
        return RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
            .fill((style?.color ?? Self.color(for: app.id)).gradient)
            .frame(width: size, height: size)
            .overlay {
                if let symbol = style?.symbol {
                    Image(systemName: symbol)
                        .font(.system(size: size * 0.42, weight: .semibold))
                        .foregroundStyle(.white)
                } else {
                    Text(String(app.name.prefix(1)).uppercased())
                        .font(.system(size: size * 0.45, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).stroke(Color.white.opacity(0.12)))
    }

    private static let builtIn: [String: (symbol: String, color: Color)] = [
        "com.apple.TVAppStore": ("bag.fill", .blue),
        "com.apple.Arcade": ("gamecontroller.fill", Color(red: 0.12, green: 0.12, blue: 0.3)),
        "com.apple.TVPhotos": ("photo.fill", .orange),
        "com.apple.TVHomeSharing": ("desktopcomputer", .gray),
        "com.apple.facetime": ("video.fill", .green),
        "com.apple.TVSettings": ("gearshape.fill", .gray),
        "com.apple.Fitness": ("figure.run", Color(white: 0.15)),
        "com.apple.TVMusic": ("music.note", .pink),
        "com.apple.podcasts": ("mic.fill", .purple),
        "com.apple.TVWatchList": ("tv.fill", Color(white: 0.15)),
        "com.apple.TVSearch": ("magnifyingglass", .gray),
        "com.apple.TVMovies": ("film.fill", Color(white: 0.2)),
        "com.apple.TVShows": ("tv.inset.filled", .blue),
        "com.apple.Sing": ("music.mic", .indigo),
        "com.apple.TVAirPlay": ("airplayvideo", .blue)
    ]

    /// Stable color per app so tiles are easy to find again.
    static func color(for id: String) -> Color {
        let palette: [Color] = [.blue, .purple, .pink, .red, .orange, .teal, .indigo, .green, .mint, .cyan]
        let hash = id.unicodeScalars.reduce(UInt32(5381)) { ($0 &* 33) &+ $1.value }
        return palette[Int(hash % UInt32(palette.count))]
    }
}
