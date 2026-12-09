import Foundation
import Observation

// Ports data/settings/SearchHistory.kt.

/// What's been searched for lately, kept on this device only.
///
/// YouTube Music has an account-level history, but reading it needs a signed-in call and is wrong
/// for a signed-out user. A local list is instant, works either way, and is what Spotify and Apple
/// Music show in the same spot.
///
/// Stored as JSON under `search_history` in the settings `UserDefaults`, as on Android (a query can
/// contain any character, so no delimited string). Because it shares that storage, a settings
/// import replaces it: call ``reload()`` after ``AppSettings/importPrefs(_:)``.
@MainActor
@Observable
public final class SearchHistory {
    /// Deep enough to be useful, shallow enough that the list stays scannable.
    nonisolated public static let maxEntries = 20

    /// The app's instance, over `UserDefaults.standard` like ``AppSettings/shared``.
    public static let shared = SearchHistory()

    /// Most recent first.
    public private(set) var recent: [SearchHistoryEntity] = []
    /// Most recent Addons queries, most recent first. Text only, matching Android `SearchHistory.kt`.
    public private(set) var addonRecent: [String] = []

    @ObservationIgnored private let defaults: UserDefaults
    private static var storageKey: String { AppSettings.Key.searchHistory.rawValue }
    private static var addonStorageKey: String { AppSettings.Key.addonSearchHistory.rawValue }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        reload()
    }

    /// Re-reads both lists from storage. An unreadable list reads as empty.
    public func reload() {
        if let json = defaults.string(forKey: Self.storageKey), let data = json.data(using: .utf8) {
            recent = (try? JSONDecoder().decode([SearchHistoryEntity].self, from: data)) ?? []
        } else {
            recent = []
        }
        if let json = defaults.string(forKey: Self.addonStorageKey), let data = json.data(using: .utf8) {
            addonRecent = (try? JSONDecoder().decode([String].self, from: data)) ?? []
        } else {
            addonRecent = []
        }
    }

    /// Records `entity`, or moves it back to the top if it's already there. Matched by id,
    /// case-insensitively, so a re-tap refreshes the entry rather than duplicating it.
    public func record(_ entity: SearchHistoryEntity) {
        let deduped = recent.filter { $0.id.caseInsensitiveCompare(entity.id) != .orderedSame }
        save(Array(([entity] + deduped).prefix(Self.maxEntries)))
    }

    public func remove(id: String) {
        save(recent.filter { $0.id.caseInsensitiveCompare(id) != .orderedSame })
    }

    public func clear() {
        save([])
    }

    /// Records a submitted Addons search query, moving an existing case-insensitive match to the top.
    public func recordAddonQuery(_ query: String) {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let deduped = addonRecent.filter { $0.caseInsensitiveCompare(text) != .orderedSame }
        saveAddon(Array(([text] + deduped).prefix(Self.maxEntries)))
    }

    public func removeAddonQuery(_ query: String) {
        saveAddon(addonRecent.filter { $0 != query })
    }

    public func clearAddonQueries() {
        saveAddon([])
    }

    private func save(_ entries: [SearchHistoryEntity]) {
        recent = entries
        guard let data = try? JSONEncoder().encode(entries), let json = String(data: data, encoding: .utf8) else {
            return
        }
        defaults.set(json, forKey: Self.storageKey)
    }

    private func saveAddon(_ queries: [String]) {
        addonRecent = queries
        guard let data = try? JSONEncoder().encode(queries), let json = String(data: data, encoding: .utf8) else {
            return
        }
        defaults.set(json, forKey: Self.addonStorageKey)
    }
}
