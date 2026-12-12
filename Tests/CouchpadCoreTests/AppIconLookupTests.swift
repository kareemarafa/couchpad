import Foundation
import Testing
@testable import CouchpadCore

struct AppIconLookupTests {
    @Test("Only well-formed, non-Apple bundle IDs are looked up", arguments: [
        ("com.netflix.Netflix", true), ("no.nrk.tv-app", true), ("com.apple.TVMusic", false),
        ("nodots", false), ("com.evil/../x", false), ("com.x?y=1", false), ("", false), ("com.æøå.app", false)
    ])
    func candidates(id: String, expected: Bool) {
        #expect(AppIconLookup.shouldLookUp(id) == expected)
    }

    @Test("Lookup URL carries the bundle ID, country and platform, encoded")
    func url() throws {
        let url = try #require(AppIconLookup.lookupURL(bundleID: "com.plexapp.plex", country: "NO", tvOS: true))
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(url.host == "itunes.apple.com")
        #expect(items.contains(URLQueryItem(name: "bundleId", value: "com.plexapp.plex")))
        #expect(items.contains(URLQueryItem(name: "country", value: "no")))
        #expect(items.contains(URLQueryItem(name: "entity", value: "tvSoftware")))
        let plain = try #require(AppIconLookup.lookupURL(bundleID: "com.plexapp.plex", country: "bad!", tvOS: false))
        #expect(!plain.absoluteString.contains("country") && !plain.absoluteString.contains("entity"))
        #expect(AppIconLookup.lookupURL(bundleID: "com.apple.TVMusic", country: nil, tvOS: false) == nil)
    }

    private let response = #"""
    {"resultCount":1,"results":[{"bundleId":"com.netflix.Netflix","trackName":"Netflix",
    "artworkUrl512":"https://is1-ssl.mzstatic.com/image/thumb/a/AppIcon.png/512x512bb.jpg",
    "artworkUrl100":"https://is1-ssl.mzstatic.com/image/thumb/a/AppIcon.png/100x100bb.jpg"}]}
    """#

    @Test("Picks the matching app's artwork at grid size")
    func parse() {
        let url = AppIconLookup.artworkURL(from: Data(response.utf8), bundleID: "com.netflix.Netflix")
        #expect(url?.absoluteString == "https://is1-ssl.mzstatic.com/image/thumb/a/AppIcon.png/256x256bb.jpg")
    }

    @Test("Ignores other apps, other hosts and junk")
    func rejects() {
        #expect(AppIconLookup.artworkURL(from: Data(response.utf8), bundleID: "com.other.App") == nil)
        let foreign = response.replacingOccurrences(of: "is1-ssl.mzstatic.com", with: "evil.example.com")
        #expect(AppIconLookup.artworkURL(from: Data(foreign.utf8), bundleID: "com.netflix.Netflix") == nil)
        let plainHTTP = response.replacingOccurrences(of: "https://", with: "http://")
        #expect(AppIconLookup.artworkURL(from: Data(plainHTTP.utf8), bundleID: "com.netflix.Netflix") == nil)
        #expect(AppIconLookup.artworkURL(from: Data("nope".utf8), bundleID: "com.netflix.Netflix") == nil)
        #expect(!AppIconLookup.isTrustedImageURL(URL(string: "https://mzstatic.com.evil.net/x.jpg")!))
    }

    @Test("A miss is retried after a week")
    func retry() {
        let now = Date()
        #expect(!AppIconLookup.shouldRetry(missedAt: now.addingTimeInterval(-3600), now: now))
        #expect(AppIconLookup.shouldRetry(missedAt: now.addingTimeInterval(-8 * 24 * 3600), now: now))
    }
}
