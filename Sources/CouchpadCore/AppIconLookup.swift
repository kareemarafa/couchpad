import Foundation

/// Finds an app's icon through Apple's public App Store lookup (by bundle ID).
/// Pure rules only; the app does the networking and caching.
public enum AppIconLookup {
    public static let imageHosts = ["mzstatic.com"]
    /// How long a "not found" is remembered before asking again.
    public static let missRetryInterval: TimeInterval = 7 * 24 * 60 * 60
    public static let maxImageBytes = 2_000_000

    /// Apple's own apps aren't in the store lookup; they get built-in symbols instead.
    public static func shouldLookUp(_ bundleID: String) -> Bool {
        guard bundleID.count <= 155, bundleID.contains("."), !bundleID.hasPrefix("com.apple.") else { return false }
        return bundleID.unicodeScalars.allSatisfy {
            CharacterSet.alphanumerics.contains($0) && $0.isASCII || $0 == "." || $0 == "-" || $0 == "_"
        }
    }

    /// Lookup URL. `tvOS` asks for the Apple TV listing instead of the iPhone/iPad one.
    public static func lookupURL(bundleID: String, country: String?, tvOS: Bool) -> URL? {
        guard shouldLookUp(bundleID) else { return nil }
        var components = URLComponents(string: "https://itunes.apple.com/lookup")
        var items = [URLQueryItem(name: "bundleId", value: bundleID)]
        if let country, country.count == 2, country.allSatisfy({ $0.isASCII && $0.isLetter }) {
            items.append(URLQueryItem(name: "country", value: country.lowercased()))
        }
        if tvOS { items.append(URLQueryItem(name: "entity", value: "tvSoftware")) }
        components?.queryItems = items
        return components?.url
    }

    private struct Response: Decodable {
        struct Result: Decodable {
            let bundleId: String?
            let artworkUrl512: String?
            let artworkUrl100: String?
            let artworkUrl60: String?
        }
        let results: [Result]
    }

    /// The icon image URL for `bundleID` in a lookup response, at a size that suits the grid.
    /// Nil when the response doesn't list that app or points somewhere other than Apple's image host.
    public static func artworkURL(from data: Data, bundleID: String) -> URL? {
        guard let response = try? JSONDecoder().decode(Response.self, from: data),
              let match = response.results.first(where: { $0.bundleId?.caseInsensitiveCompare(bundleID) == .orderedSame }),
              let raw = match.artworkUrl512 ?? match.artworkUrl100 ?? match.artworkUrl60,
              let url = URL(string: raw.replacingOccurrences(of: "/512x512bb.", with: "/256x256bb.")),
              isTrustedImageURL(url) else { return nil }
        return url
    }

    public static func isTrustedImageURL(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host?.lowercased() else { return false }
        return imageHosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    public static func shouldRetry(missedAt: Date, now: Date = Date()) -> Bool {
        now.timeIntervalSince(missedAt) >= missRetryInterval
    }
}
