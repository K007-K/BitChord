// Inline artist chooser subpanel and bounded portrait cache for songs with multiple credited artists.

import BitChordCore
import InnerTube
import OSLog
import SwiftUI
import Theming

private let artistPickerLog = Logger(subsystem: "com.music.bitchord", category: "ArtistPicker")

/// Bounded LRU cache of artist header portrait URLs so revisiting multi-artist menus reuses fetched portraits.
@MainActor
final class ArtistPortraitCache {
    static let shared = ArtistPortraitCache()

    private static let capacity = 64
    private var entries: [String: String?] = [:]
    private var order: [String] = []
    private var inFlight: [String: Task<String?, Never>] = [:]

    private init() {}

    /// Returns `.some(urlOrNil)` if known from an earlier landing fetch, or `nil` on a cache miss.
    func cached(for browseId: String) -> String?? {
        guard let value = entries[browseId] else { return nil }
        touch(browseId)
        return .some(value)
    }

    /// Loads an artist's header portrait URL once, caching both hits and confirmed portraitless pages.
    func load(browseId: String, repository: YTMusicRepository) async -> String? {
        guard !browseId.isEmpty else { return nil }
        if let hit = cached(for: browseId) {
            return hit
        }
        if let existing = inFlight[browseId] {
            return await existing.value
        }

        let task = Task<String?, Never> { @MainActor [weak self] in
            do {
                let page = try await repository.artistLanding(browseId: browseId)
                guard !Task.isCancelled else { return nil }
                let portrait = page.thumbnailUrl
                self?.store(portrait, for: browseId)
                return portrait
            } catch is CancellationError {
                return nil
            } catch {
                artistPickerLog.error("Failed loading artist portrait for \(browseId, privacy: .public): \(error.localizedDescription, privacy: .public)")
                return nil
            }
        }
        inFlight[browseId] = task
        let result = await task.value
        if inFlight[browseId] == task {
            inFlight[browseId] = nil
        }
        return result
    }

    private func touch(_ browseId: String) {
        if let index = order.firstIndex(of: browseId) {
            order.remove(at: index)
        }
        order.append(browseId)
    }

    private func store(_ url: String?, for browseId: String) {
        entries[browseId] = .some(url)
        touch(browseId)
        while order.count > Self.capacity {
            let evicted = order.removeFirst()
            entries.removeValue(forKey: evicted)
        }
    }
}

/// Shared "Open artist" menu row used by both `SongActionsSheet` and `PlayerSongMenuOverlay`.
struct SongOpenArtistMenuRow: View {
    let song: Song
    let creditedArtists: [ArtistCredit.Reference]
    let resolvingLinks: Bool
    let onOpenSingle: (_ browseId: String, _ artist: ArtistCredit.Reference) -> Void
    let onOpenChooser: () -> Void

    var body: some View {
        if creditedArtists.isEmpty {
            if resolvingLinks {
                FrostedMenuLoadingRow(symbol: AppSymbol.artist, label: L10n.openArtist)
            }
        } else if creditedArtists.count == 1, let only = creditedArtists.first, let id = only.browseId {
            FrostedMenuRow(
                symbol: AppSymbol.artist,
                label: L10n.openArtist,
                subtitle: only.name.isEmpty ? nil : only.name,
                identifier: "songActions.openArtist"
            ) {
                onOpenSingle(id, only)
            }
        } else {
            FrostedMenuRow(
                symbol: AppSymbol.artist,
                label: L10n.openArtist,
                subtitle: creditedArtists.map(\.name).joined(separator: ", "),
                value: "\(creditedArtists.count)",
                identifier: "songActions.openArtist"
            ) {
                onOpenChooser()
            }
        }
    }
}

/// Inline chooser listing every verified credited artist of a song in byline order.
struct ArtistPickerPanel: View {
    let subtitle: String?
    let artists: [ArtistCredit.Reference]
    var dividerColor: Color
    let onBack: () -> Void
    let onSelect: (_ artist: ArtistCredit.Reference, _ portraitURL: String?) -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let ink: Color = colorScheme == .dark ? .white : .black
        let names = artists.map(\.name).filter { !$0.isEmpty }.joined(separator: ", ")
        let resolvedSubtitle = names.isEmpty ? subtitle : names
        VStack(alignment: .leading, spacing: 0) {
            SheetPanelHeader(
                title: L10n.openArtist,
                subtitle: resolvedSubtitle,
                onBack: onBack
            )
            SheetDivider(color: dividerColor)

            VStack(spacing: 2) {
                ForEach(Array(artists.enumerated()), id: \.element) { index, artist in
                    ArtistPickerRow(
                        artist: artist,
                        index: index,
                        ink: ink,
                        onSelect: { portraitURL in
                            onSelect(artist, portraitURL)
                        }
                    )
                }
            }
            .padding(.top, 4)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("songActions.artistPicker")
    }
}

private struct ArtistPickerRow: View {
    let artist: ArtistCredit.Reference
    let index: Int
    let ink: Color
    let onSelect: (_ portraitURL: String?) -> Void

    @Environment(AppModel.self) private var app
    @State private var portraitURL: String?

    var body: some View {
        Button {
            Haptics.shared.play(.tap)
            onSelect(portraitURL)
        } label: {
            HStack(spacing: 12) {
                ArtworkImage(
                    portraitURL,
                    pixels: ArtworkSize.row,
                    cornerRadius: 20,
                    placeholderSymbol: AppSymbol.artist
                )
                .frame(width: 40, height: 40)
                .clipShape(Circle())
                .accessibilityHidden(true)

                Text(artist.name)
                    .font(.callout)
                    .foregroundStyle(ink.opacity(0.92))
                    .artworkInk(darkMenu: true)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.forward")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ink.opacity(0.42))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(FrostedMenuRowButtonStyle())
        .padding(.horizontal, 8)
        .accessibilityLabel(artist.name)
        .accessibilityIdentifier("songActions.openArtist.\(index)")
        .task(id: artist.browseId) {
            guard let id = artist.browseId, !id.isEmpty else {
                portraitURL = nil
                return
            }
            if let cached = ArtistPortraitCache.shared.cached(for: id) {
                portraitURL = cached
                return
            }
            let fetched = await ArtistPortraitCache.shared.load(browseId: id, repository: app.repository)
            guard !Task.isCancelled else { return }
            portraitURL = fetched
        }
    }
}
