import BitChordCore
import SwiftUI

// Ports the shelf composables of ui/screens/HomeScreen.kt: SectionHeader, RecentShelf (with its
// list / grid toggle), HeroShelf + HeroCard, Shelf + ShelfCard. Explore's mood pages reuse
// HomeShelfRow and BrowseSectionHeader, as Android reuses Shelf and SectionHeader.

/// `SectionHeader`: a shelf's heading and strapline, both in the app's language where known.
struct BrowseSectionHeader: View {
    let title: String
    var subtitle: String = ""
    /// Only Recents carries a trailing control (its layout toggle).
    var trailing: AnyView?

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(ShelfLocalization.title(title))
                    .font(BrowseFont.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                let strapline = ShelfLocalization.subtitle(subtitle)
                if !strapline.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text(strapline)
                        .font(BrowseFont.title)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let trailing { trailing }
        }
        .padding(.horizontal, BrowseMetrics.gutter)
        .padding(.vertical, 10)
    }
}

/// `Shelf`: a heading over a sideways row of square cards.
struct HomeShelfRow: View {
    @Environment(PlayerController.self) private var player
    let shelf: HomeShelf
    let onOpen: (ShelfItem) -> Void
    /// Nil where a card has nothing behind it to act on (Explore's mood pages).
    var onMenu: ((ShelfItem) -> Void)?

    var body: some View {
        let playing = PlayingMatch.shelf(shelf.items, current: player.currentSong)
        VStack(alignment: .leading, spacing: 0) {
            BrowseSectionHeader(title: shelf.title, subtitle: shelf.subtitle)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: BrowseMetrics.cardSpacing) {
                    ForEach(IndexedShelfItem.list(shelf.items)) { entry in
                        HomeShelfCard(item: entry.item, isCurrent: playing.contains(entry.index))
                            .cardGestures(item: entry.item, onOpen: onOpen, onMenu: onMenu)
                            .prefetchingCovers(after: entry.index, in: shelf.items, ahead: 6, pixels: ArtworkSize.card) { [$0.thumbnailUrl] }
                    }
                }
                .padding(.horizontal, BrowseMetrics.gutter)
            }
            .scrollClipDisabled()
        }
        .padding(.bottom, BrowseMetrics.shelfBottom)
    }
}

extension View {
    /// When this shelf appears, starts loading the first cards of the two shelves below it, so a
    /// shelf scrolled up into view has its covers (a sideways row's cards warm each other).
    func prefetchingShelfCovers(after index: Int, in shelves: [HomeShelf]) -> some View {
        prefetchingCovers(after: index, in: shelves, ahead: 2, pixels: ArtworkSize.card) {
            $0.items.prefix(6).map(\.thumbnailUrl)
        }
    }
}

/// Equal-height cards with room for a video's full thumbnail.
struct HomeShelfCard: View {
    @Environment(AppSettings.self) private var settings
    let item: ShelfItem
    let isCurrent: Bool

    var body: some View {
        let height = BrowseMetrics.shelfCardWidth
        let width = height * settings.thumbnailAspect(isVideo: item.isVideo)
        VStack(alignment: .leading, spacing: 0) {
            CroppedArtwork(raw: item.thumbnailUrl, pixels: ArtworkSize.card, width: width, height: height, cornerRadius: 12)
                .playingOverlay(isCurrent)
            Text(item.title)
                .font(BrowseFont.title)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .padding(.top, 10)
            Text(ShelfLocalization.cardSubtitle(item.subtitle))
                .font(BrowseFont.body)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(width: width, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isCurrent ? L10n.nowPlaying : "")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("shelfCard")
    }
}

/// `HeroShelf`: the lead shelf's big cards, 70% of the page wide so the next one peeks in.
struct HeroShelf: View {
    let shelf: HomeShelf
    let width: CGFloat
    let onOpen: (ShelfItem) -> Void
    var onMenu: ((ShelfItem) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            BrowseSectionHeader(title: shelf.title, subtitle: shelf.subtitle)
            HeroCardsRow(items: shelf.items, width: width, onOpen: onOpen, onMenu: onMenu)
        }
        .padding(.bottom, BrowseMetrics.shelfBottom)
    }
}

private struct HeroCardsRow: View {
    @Environment(PlayerController.self) private var player
    let items: [ShelfItem]
    let width: CGFloat
    let onOpen: (ShelfItem) -> Void
    var onMenu: ((ShelfItem) -> Void)?

    var body: some View {
        let cardWidth = BrowseMetrics.heroCardWidth(width)
        let playing = PlayingMatch.shelf(items, current: player.currentSong)
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: BrowseMetrics.cardSpacing) {
                ForEach(IndexedShelfItem.list(items)) { entry in
                    HeroCard(item: entry.item, width: cardWidth, isCurrent: playing.contains(entry.index))
                        .cardGestures(item: entry.item, onOpen: onOpen, onMenu: onMenu)
                        .prefetchingCovers(after: entry.index, in: items, ahead: 2, pixels: ArtworkSize.header) { [$0.thumbnailUrl] }
                }
            }
            .padding(.horizontal, BrowseMetrics.gutter)
        }
        .scrollClipDisabled()
    }
}

/// `HeroCard`: artwork with the caption laid over a dark scrim, as on Apple Music's Listen Now.
struct HeroCard: View {
    @Environment(AppSettings.self) private var settings
    let item: ShelfItem
    let width: CGFloat
    let isCurrent: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        let aspect = item.isVideo ? settings.thumbnailAspect(isVideo: true) : BrowseMetrics.heroCardRatio
        Color.clear
            .frame(width: width, height: width / aspect)
            .overlay { ArtworkImage(item.thumbnailUrl, pixels: ArtworkSize.header, cornerRadius: 0) }
            .overlay(alignment: .bottomLeading) { caption }
            .playingOverlay(isCurrent)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
            .contentShape(shape)
            .accessibilityElement(children: .combine)
            .accessibilityValue(isCurrent ? L10n.nowPlaying : "")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("heroCard")
    }

    private var caption: some View {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(BrowseFont.titleLarge)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if !item.subtitle.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text(ShelfLocalization.cardSubtitle(item.subtitle))
                        .font(BrowseFont.body)
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 34)
            .padding(.bottom, 14)
            .background(LinearGradient(colors: [.clear, .black.opacity(0.78)], startPoint: .top, endPoint: .bottom))
    }
}

/// `RecentShelf`: the listener's history, as four-track columns scrolling sideways (the artist
/// page's Top songs treatment) or as big cards; the heading's button flips between the two and
/// the choice is remembered.
struct RecentShelf: View {
    @Environment(PlayerController.self) private var player
    let shelf: HomeShelf
    let width: CGFloat
    let onOpen: (ShelfItem) -> Void
    var onMenu: ((ShelfItem) -> Void)?

    @Environment(AppSettings.self) private var settings
    private static let tracksPerColumn = 4

    var body: some View {
        let isList = settings.homeRecentsViewType == .list
        VStack(alignment: .leading, spacing: 0) {
            BrowseSectionHeader(title: shelf.title, subtitle: shelf.subtitle, trailing: AnyView(toggle(isList: isList)))
            if isList {
                let playing = PlayingMatch.shelf(shelf.items, current: player.currentSong)
                let columnWidth = BrowseMetrics.trackColumnWidth(width)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(columns) { column in
                            VStack(spacing: 0) {
                                ForEach(column.entries) { entry in
                                    RecentTrackRow(item: entry.item, isCurrent: playing.contains(entry.index), onOpen: onOpen, onMenu: onMenu)
                                }
                            }
                            .frame(width: columnWidth, alignment: .top)
                        }
                    }
                    .padding(.horizontal, BrowseMetrics.gutter)
                }
                // A free-scrolling row, as HomeScreen.kt's plain LazyRow (no snapping).
                .scrollClipDisabled()
            } else {
                HeroCardsRow(items: shelf.items, width: width, onOpen: onOpen, onMenu: onMenu)
            }
        }
        .padding(.bottom, BrowseMetrics.shelfBottom)
    }

    private var columns: [RecentColumn] {
        let entries = IndexedShelfItem.list(shelf.items)
        return stride(from: 0, to: entries.count, by: Self.tracksPerColumn).map { start in
            let slice = Array(entries[start..<min(start + Self.tracksPerColumn, entries.count)])
            return RecentColumn(id: slice.map(\.id).joined(separator: "|"), entries: slice)
        }
    }

    private func toggle(isList: Bool) -> some View {
        Button {
            Haptics.shared.play(.select)
            settings.homeRecentsViewType = isList ? .grid : .list
        } label: {
            Image(systemName: isList ? AppSymbol.gridView : AppSymbol.listView)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 32, height: 32)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isList ? L10n.switchToGridView : L10n.switchToListView)
        .accessibilityIdentifier("home.recentsLayout")
    }
}

private struct RecentColumn: Identifiable {
    let id: String
    let entries: [IndexedShelfItem]
}

/// Stable content-derived identity for horizontal shelf cards, distinguishing duplicates without index flash.
struct IndexedShelfItem: Identifiable {
    let id: String
    let index: Int
    let item: ShelfItem

    static func list(_ items: [ShelfItem]) -> [IndexedShelfItem] {
        var counts: [String: Int] = [:]
        return items.enumerated().map { index, item in
            let base = item.videoId.map { "v:\($0)" }
                ?? item.browseId.map { "b:\($0)" }
                ?? "t:\(item.title)|\(item.subtitle)"
            let occurrence = counts[base, default: 0]
            counts[base] = occurrence + 1
            let id = occurrence == 0 ? base : "\(base)#\(occurrence)"
            return IndexedShelfItem(id: id, index: index, item: item)
        }
    }
}

/// `RecentTrackRow`: a compact track row with a More button (the long-press menu).
private struct RecentTrackRow: View {
    let item: ShelfItem
    let isCurrent: Bool
    let onOpen: (ShelfItem) -> Void
    var onMenu: ((ShelfItem) -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            ArtworkImage(item.thumbnailUrl, pixels: ArtworkSize.row, cornerRadius: 7)
                .trackThumbnailFrame(isVideo: item.isVideo, height: 48)
                .playingOverlay(isCurrent)
            VStack(alignment: .leading, spacing: 0) {
                Text(item.title)
                    .font(BrowseFont.title)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(item.subtitle)
                    .font(BrowseFont.body)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let onMenu {
                Button {
                    onMenu(item)
                } label: {
                    Image(systemName: AppSymbol.more)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 36, height: 36)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.more)
            }
        }
        .padding(.vertical, 4)
        .heldContextTrigger(enabled: onMenu != nil && item.hasCardMenu, onTap: { onOpen(item) }, onHold: onMenu.map { menu in { menu(item) } })
        .accessibilityElement(children: .combine)
        .accessibilityValue(isCurrent ? L10n.nowPlaying : "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onOpen(item) }
        .accessibilityActions {
            if let onMenu, item.hasCardMenu {
                Button(L10n.more) { onMenu(item) }
            }
        }
        .accessibilityIdentifier("recentTrack")
    }
}

extension View {
    /// Tap opens a card; holding it (Android's `combinedClickable` long click) opens its menu.
    func cardGestures(item: ShelfItem, onOpen: @escaping (ShelfItem) -> Void, onMenu: ((ShelfItem) -> Void)?) -> some View {
        self
            .heldContextTrigger(enabled: onMenu != nil && item.hasCardMenu, onTap: { onOpen(item) }, onHold: onMenu.map { menu in { menu(item) } })
            .accessibilityAction { onOpen(item) }
            .accessibilityActions {
                // Only where holding the card opens something: not on a mood page's cards, and
                // not on an artist (MainActivity's onBrowseLongPress skips artists).
                if let onMenu, item.hasCardMenu {
                    Button(L10n.more) { onMenu(item) }
                }
            }
    }
}

extension ShelfItem {
    /// Whether holding the card opens a menu: a track's, or an album's / playlist's (never an
    /// artist's), as BrowseNavigator.openCardMenu decides.
    var hasCardMenu: Bool {
        if shelfSong != nil { return true }
        guard let page = shelfBrowseItem else { return false }
        return page.type != .artist
    }
}
