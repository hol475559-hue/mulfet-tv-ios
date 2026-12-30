import Foundation

/// Per-title playback position. Key shape: "movie-{tmdbId}" or "tv-{tmdbId}-s{season}e{episode}".
enum ResumeStore {
    private static let suiteName = "tech.mulfet.tv.resume"
    private static var defaults: UserDefaults { UserDefaults(suiteName: suiteName) ?? .standard }

    static func load(_ key: String) -> Double { defaults.double(forKey: key) }
    static func save(_ key: String, seconds: Double) { defaults.set(seconds, forKey: key) }
    static func clear(_ key: String) { defaults.removeObject(forKey: key) }
}
