import AppKit
import CouchpadCore
import os

/// Fetches app icons from Apple's App Store lookup and keeps them on disk.
/// Only bundle IDs go out; nothing else about the TV or the user does.
@MainActor
final class AppIconStore: ObservableObject {
    private static let log = Logger(subsystem: "app.couchpad", category: "icons")
    private static let maxConcurrent = 4

    @Published private(set) var images: [String: NSImage] = [:]

    private let directory: URL
    private var misses: [String: Date]
    private var inFlight: Set<String> = []
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral  // no cookies or shared cache
        config.timeoutIntervalForRequest = 15
        config.httpAdditionalHeaders = ["User-Agent": "Couchpad"]
        return URLSession(configuration: config)
    }()

    init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        directory = caches.appendingPathComponent("app.couchpad.Couchpad/AppIcons", isDirectory: true)
        misses = Self.loadMisses(from: directory)
    }

    private var missesFile: URL { directory.appendingPathComponent("misses.json") }

    private func file(for bundleID: String) -> URL {
        directory.appendingPathComponent(bundleID + ".img")  // shouldLookUp() limits IDs to safe characters
    }

    /// Shows cached icons right away; fetches the rest when `fetch` is on.
    func load(_ apps: [TVApp], fetch: Bool) {
        let candidates = apps.map(\.id).filter(AppIconLookup.shouldLookUp)
        for id in candidates where images[id] == nil {
            if let image = NSImage(contentsOf: file(for: id)) { images[id] = image }
        }
        guard fetch else { return }
        let wanted = candidates.filter { id in
            images[id] == nil && !inFlight.contains(id)
                && misses[id].map { AppIconLookup.shouldRetry(missedAt: $0) } ?? true
        }
        guard !wanted.isEmpty else { return }
        inFlight.formUnion(wanted)
        Task { await fetchAll(wanted) }
    }

    private func fetchAll(_ ids: [String]) async {
        let country = Locale.current.region?.identifier
        let session = self.session
        var failures = 0
        // Plain detached tasks awaited in small batches (a task group here crashed
        // in the concurrency runtime with this toolchain).
        for start in stride(from: 0, to: ids.count, by: Self.maxConcurrent) {
            let batch = ids[start..<min(start + Self.maxConcurrent, ids.count)]
            let tasks = batch.map { id in
                (id, Task.detached { try await Self.fetchIcon(id, country: country, session: session) })
            }
            for (id, task) in tasks {
                inFlight.remove(id)
                do {
                    if let data = try await task.value {
                        store(data, for: id)
                    } else {
                        misses[id] = Date()
                    }
                } catch {
                    failures += 1
                    Self.log.error("icon lookup for \(id, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
        saveMisses()
        if failures > 0 { Self.log.notice("\(failures) icon lookups failed; they'll be retried next time") }
    }

    /// The icon's image data, or nil when the store has no icon for this app.
    nonisolated private static func fetchIcon(_ id: String, country: String?, session: URLSession) async throws -> Data? {
        for tvOS in [false, true] {
            guard let lookup = AppIconLookup.lookupURL(bundleID: id, country: country, tvOS: tvOS) else { return nil }
            let (json, response) = try await session.data(from: lookup)
            try checkOK(response)
            guard let artwork = AppIconLookup.artworkURL(from: json, bundleID: id) else { continue }
            let (image, imageResponse) = try await session.data(from: artwork)
            try checkOK(imageResponse)
            guard image.count <= AppIconLookup.maxImageBytes, NSImage(data: image) != nil else { return nil }
            return image
        }
        return nil
    }

    nonisolated private static func checkOK(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
    }

    private func store(_ data: Data, for id: String) {
        guard let image = NSImage(data: data) else { return }
        images[id] = image
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: file(for: id), options: .atomic)
        } catch {
            Self.log.error("couldn't cache icon: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func saveMisses() {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(misses).write(to: missesFile, options: .atomic)
        } catch {
            Self.log.error("couldn't save icon misses: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func loadMisses(from directory: URL) -> [String: Date] {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("misses.json")) else { return [:] }
        return (try? JSONDecoder().decode([String: Date].self, from: data)) ?? [:]
    }
}
