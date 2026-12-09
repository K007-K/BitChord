import BitChordCore
import PlaybackQueue
import SwiftUI

/// The album or playlist menu (ports ui/components/BrowseActionsSheet.kt, with the callbacks
/// MainActivity.kt wires into it).
///
/// Opened by holding a card anywhere, or from a release page's own More circle. From a card: Play,
/// Shuffle, Play next, Add to queue, Download all, Open, Share, Pin; from the page itself Play,
/// Shuffle and Open are the buttons beside the one that opened it, so they are left off. The
/// account's own playlists add Rename (a panel in place) and Delete (asked a second time, in place:
/// the one loss in the app a second tap can't undo); a release downloaded whole adds Delete download.
/// Every row closes the menu first — the tracks may still have to be fetched.
struct BrowseActionsSheet: View {
    let item: BrowseItem
    var showsHeader: Bool = true
    var embeddedInOverlay: Bool = false

    @Environment(AppModel.self) private var model
    @Environment(PlayerController.self) private var player
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var renaming = false
    @State private var confirmingDelete = false
    @State private var confirmingDeleteDownload = false
    @State private var resolvingPlaylists = false
    @State private var playlistFetchTask: Task<Void, Never>?

    private var store: CollectionsStore { CollectionsStore.shared(for: model) }

    /// The page's own rows, when the page's More circle opened this (see
    /// ``CollectionsStore/pageMenuContext``).
    private var context: [Song]? {
        guard let pending = store.pageMenuContext, pending.browseId == item.browseId else { return nil }
        return pending.songs
    }

    /// False when opened from the page it would navigate to (BrowseTarget's `fromCard`).
    private var fromCard: Bool { context == nil }
    private var songs: [Song] { context ?? [] }
    private var remote: Bool { !LocalBrowseID.isLocal(item.browseId) }
    /// Whose playlist this is, read live: only a playlist the account made can be renamed or deleted,
    /// and the answer for a card arrives after the sheet is up.
    private var playlist: UserPlaylist? {
        store.service.isSignedIn ? store.editablePlaylist(item.browseId) : nil
    }
    private var pinnableId: String? { item.type == .playlist ? item.browseId : nil }
    private var downloadId: String? { store.service.downloadRecordId(for: item.browseId) }

    init(item: BrowseItem, showsHeader: Bool = true, embeddedInOverlay: Bool = false) {
        self.item = item
        self.showsHeader = showsHeader
        self.embeddedInOverlay = embeddedInOverlay
    }

    var body: some View {
        Group {
            if renaming, let playlist {
                RenamePlaylistForm(playlist: playlist, onBack: { renaming = false }) { name in
                    close()
                    Task { await store.renamePlaylist(playlist, to: name) }
                }
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) { rows }
                        .padding(.top, embeddedInOverlay ? 6 : 12)
                        .padding(.bottom, embeddedInOverlay ? 6 : 24)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .presentationDragIndicator(.visible)
        .onDisappear {
            playlistFetchTask?.cancel()
            playlistFetchTask = nil
            store.pageMenuContext = nil
        }
        .task(id: item.browseId) {
            await store.loadPlaylistsIfNeeded()
            await store.resolvePlaylistOwnership(item.browseId)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sheet.browseActions")
        .inAppLayoutDirection()
    }

    @ViewBuilder
    private var rows: some View {
        if showsHeader {
            BrowseSheetHeader(item: item, songCount: songs.count)
            SheetDivider()
        }
        if fromCard {
            SheetActionRow(symbol: AppSymbol.play, label: L10n.play, identifier: "browseActions.play") {
                act { player.play($0, startAt: 0, source: source) }
            }
            SheetActionRow(symbol: AppSymbol.shuffle, label: L10n.shuffle, identifier: "browseActions.shuffle") {
                // Shuffle goes on before the queue is built, so it is built shuffled.
                act { player.shufflePlay($0, source: source) }
            }
            if embeddedInOverlay { SheetDivider() }
        }
        SheetActionRow(symbol: AppSymbol.playNext, label: L10n.playNext, identifier: "browseActions.playNext") {
            act { player.playNext($0) }
        }
        SheetActionRow(symbol: AppSymbol.addToQueue, label: L10n.addToQueue, identifier: "browseActions.addToQueue") {
            act { player.addToQueue($0) }
        }
        if embeddedInOverlay { SheetDivider() }
        if remote, item.type == .album || item.type == .playlist {
            addToPlaylistRow
        }
        if remote {
            downloadAllRow
        }
        if remote, item.type == .playlist {
            autoSyncRow
        }
        if embeddedInOverlay { SheetDivider() }
        if fromCard {
            SheetActionRow(symbol: AppSymbol.chevronRight, label: DetailText.openLabel(of: item.type), identifier: "browseActions.open") {
                close()
                model.router.open(AppRoute.item(item))
            }
        }
        if remote, item.type == .album || item.type == .playlist, let url = DetailText.shareURL(browseId: item.browseId, type: item.type) {
            ShareLink(item: url, subject: Text(item.title)) {
                SheetActionRowLabel(symbol: AppSymbol.share, label: L10n.share)
            }
            .buttonStyle(SheetRowButtonStyle())
            .accessibilityIdentifier("browseActions.share")
        }
        if let pinnableId {
            let pinned = settings.pinnedPlaylists.contains(pinnableId)
            SheetActionRow(symbol: pinned ? "pin.slash" : AppSymbol.pin, label: pinned ? L10n.unpin : L10n.pin, identifier: "browseActions.pin") {
                // Pinning touches only this device's Library order, never the account. Past the cap
                // it is refused rather than evicting a pin made on purpose.
                let nowPinned = settings.togglePinnedPlaylist(pinnableId)
                if !nowPinned && !pinned {
                    player.notice = QueueNotice(message: L10n.pinnedPlaylistLimit(AppSettings.maxPinnedPlaylists), symbol: AppSymbol.pin)
                }
                close()
            }
        }
        if store.isPlaylistReorderable(item.browseId), (context == nil || songs.count >= 2) {
            SheetActionRow(symbol: "arrow.up.and.down.text.horizontal", label: "Reorder songs", identifier: "browseActions.reorder") {
                settings.setDetailSongSort(.default, for: item.browseId)
                close()
                model.router.presentAfterTransition(.reorderPlaylist(item))
            }
        }
        if playlist != nil {
            SheetActionRow(symbol: "pencil", label: L10n.rename, identifier: "browseActions.rename") { renaming = true }
            if confirmingDelete {
                SheetActionRow(symbol: "trash.fill", label: L10n.deletePlaylistConfirmation(item.title), tint: .red,
                               identifier: "browseActions.confirmDelete") {
                    guard let playlist else { return }
                    close()
                    Task { await store.deletePlaylist(playlist) }
                }
            } else {
                SheetActionRow(symbol: "trash", label: L10n.deletePlaylist, identifier: "browseActions.delete") {
                    withAnimation { confirmingDelete = true }
                }
            }
        }
        if let downloadId {
            if confirmingDeleteDownload {
                SheetActionRow(symbol: "trash.fill", label: L10n.deleteDownloadConfirmation(item.title), tint: .red,
                               identifier: "browseActions.confirmDeleteDownload") {
                    close()
                    store.service.deleteDownloadedCollection(downloadId)
                }
            } else {
                SheetActionRow(symbol: "trash", label: L10n.deleteDownload, identifier: "browseActions.deleteDownload") {
                    withAnimation { confirmingDeleteDownload = true }
                }
            }
        }
    }

    private var addToPlaylistRow: some View {
        Button {
            openPlaylistPicker()
        } label: {
            SheetActionRowLabel(
                symbol: AppSymbol.playlistAdd,
                label: L10n.addToPlaylist,
                enabled: !resolvingPlaylists,
                trailing: resolvingPlaylists ? AnyView(ProgressView().controlSize(.small)) : nil
            )
        }
        .buttonStyle(SheetRowButtonStyle())
        .disabled(resolvingPlaylists)
        .accessibilityIdentifier("browseActions.addToPlaylist")
    }

    private func openPlaylistPicker() {
        let known = songs
        playlistFetchTask?.cancel()
        resolvingPlaylists = true
        playlistFetchTask = Task {
            let outcome = await store.songs(for: item, known: known)
            guard !Task.isCancelled else { return }
            resolvingPlaylists = false
            switch outcome {
            case .success(let tracks):
                model.router.present(.playlistPicker(tracks))
            case .failure(let error):
                close()
                store.notify(error.text, AppSymbol.error)
            }
        }
    }

    /// Says which of the three it is — this is where a release is downloaded from, and a menu that
    /// can't say "already on the device" leaves the question open. The tap is live in every state:
    /// the queue leaves a saved, queued or running track alone.
    private var downloadAllRow: some View {
        let service = store.service
        let waiting = service.releaseIsDownloading(item.browseId)
        // Every one of its tracks saved; unknown (not "no") for a card whose page was never opened.
        let downloaded = !waiting && !songs.isEmpty && songs.allSatisfy { service.isDownloaded($0.videoId) }
        return SheetActionRow(
            symbol: waiting ? AppSymbol.clock : downloaded ? AppSymbol.check : AppSymbol.download,
            label: L10n.downloadAll,
            value: waiting ? L10n.downloading : downloaded ? L10n.downloaded : nil,
            identifier: "browseActions.downloadAll"
        ) {
            act { store.downloadAll($0, item: item) }
        }
    }

    private var autoSyncRow: some View {
        let synced = settings.autoSyncPlaylists && settings.isPlaylistSynced(item.browseId)
        return SheetActionRow(
            symbol: "arrow.triangle.2.circlepath",
            label: "Auto-sync playlist",
            value: synced ? "On" : L10n.off,
            tint: synced ? Color.accentColor : nil,
            identifier: "browseActions.autoSync"
        ) {
            Haptics.shared.play(synced ? .toggleOff : .toggleOn)
            if synced {
                settings.setPlaylistSynced(item.browseId, synced: false)
            } else {
                settings.autoSyncPlaylists = true
                settings.setPlaylistSynced(item.browseId, synced: true)
            }
            close()
        }
    }

    private var source: QueueSource {
        QueueSource(title: item.title, type: .browse, id: item.browseId)
    }

    /// Closes the menu, then hands `action` the release's tracks (fetched first for a card).
    private func act(_ action: @escaping ([Song]) -> Void) {
        let known = songs
        close()
        Task {
            switch await store.songs(for: item, known: known) {
            case .success(let tracks): action(tracks)
            case .failure(let error): store.notify(error.text, AppSymbol.error)
            }
        }
    }

    private func close() {
        model.router.dismissSheet()
        dismiss()
    }
}

/// Which release the sheet is about: the same row the card was (BrowseActionsSheet.kt's
/// BrowseSheetHeader). A card with no subtitle says what kind of thing it is, or failing that how
/// many tracks it has.
struct BrowseSheetHeader: View {
    let item: BrowseItem
    let songCount: Int

    var body: some View {
        HStack(spacing: 14) {
            ArtworkImage(item.thumbnailUrl, pixels: ArtworkSize.row, cornerRadius: item.type == .artist ? 26 : AppTheme.artCorner)
                .artworkFrame(52, cornerRadius: item.type == .artist ? 26 : AppTheme.artCorner)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(CollectionsType.title)
                    .lineLimit(1)
                Text(subtitle)
                    .font(CollectionsType.bodySmall)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var subtitle: String {
        if !item.subtitle.isEmpty { return item.subtitle }
        if let noun = DetailText.label(of: item.type) { return noun.capitalized(with: LanguageBundle.locale) }
        return songCount > 0 ? L10n.songCountPlural(songCount) : ""
    }
}

/// Full-screen translucent frosted context overlay for holding a card or opening a release menu
/// (ports `HeldContextMenu` + `IosMenu` on Android without iOS modal sheets snapping to opaque grey).
struct FrostedBrowseMenuOverlay: View {
    let item: BrowseItem

    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(AppSettings.self) private var settings
    @Environment(\.colorScheme) private var colorScheme

    private static let signatureStationTitles: Set<String> = [
        "my supermix", "discover mix", "new release mix", "replay mix", "archive mix", "liked music",
    ]

    private var store: CollectionsStore { CollectionsStore.shared(for: model) }
    private var isFromCard: Bool {
        guard let pending = store.pageMenuContext else { return true }
        return pending.browseId != item.browseId
    }
    private var isSignatureStation: Bool {
        Self.signatureStationTitles.contains(item.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    var body: some View {
        let dark = colorScheme == .dark
        let reduceBlur = settings.reduceDynamicBlur
        GeometryReader { proxy in
            let previewHeight: CGFloat = isFromCard ? 132 : 0
            let verticalChrome: CGFloat = proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom + 48 + previewHeight
            let maxMenuHeight = max(240, proxy.size.height - verticalChrome)
            let menuWidth: CGFloat = min(276, max(240, proxy.size.width - 48))

            ZStack {
                backdrop(dark: dark, reduceBlur: reduceBlur)
                    .contentShape(Rectangle())
                    .onTapGesture { dismissOverlay() }

                VStack(alignment: .leading, spacing: 14) {
                    if isFromCard {
                        cardPreview(dark: dark)
                    }
                    menuPanel(dark: dark, reduceBlur: reduceBlur, width: menuWidth, maxHeight: maxMenuHeight)
                }
                .padding(.horizontal, 24)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .ignoresSafeArea()
        .inAppLayoutDirection()
        .accessibilityAction(.escape) { dismissOverlay() }
    }

    @ViewBuilder
    private func backdrop(dark: Bool, reduceBlur: Bool) -> some View {
        ZStack {
            if !reduceBlur {
                Rectangle()
                    .fill(.ultraThinMaterial)
            }
            Color.black.opacity(reduceBlur ? (dark ? 0.72 : 0.42) : (dark ? 0.48 : 0.22))
        }
        .ignoresSafeArea()
    }

    @ViewBuilder
    private func cardPreview(dark: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        Button {
            dismissOverlay()
            router.open(AppRoute.item(item))
        } label: {
            if isSignatureStation {
                stationPreview(shape: shape)
            } else {
                releasePreview(shape: shape, dark: dark)
            }
        }
        .buttonStyle(.plain)
        .shadow(color: .black.opacity(0.36), radius: 18, y: 10)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(item.title)
    }

    private func stationPreview(shape: RoundedRectangle) -> some View {
        Color(.secondarySystemFill)
            .frame(width: 118, height: 118)
            .overlay {
                ArtworkImage(item.thumbnailUrl, pixels: 48, cornerRadius: 0)
                    .scaleEffect(1.5)
                    .blur(radius: 24, opaque: true)
                    .clipped()
            }
            .overlay { Color.black.opacity(0.18) }
            .overlay {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    WaveMark(height: 32, tint: .white)
                    Spacer(minLength: 0)
                    Text(item.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .padding(.bottom, 9)
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.16), lineWidth: 0.75))
    }

    private func releasePreview(shape: RoundedRectangle, dark: Bool) -> some View {
        HStack(spacing: 12) {
            ArtworkImage(item.thumbnailUrl, pixels: ArtworkSize.card, cornerRadius: 10)
                .artworkFrame(76, cornerRadius: 10)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(CollectionsType.title)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                if !item.subtitle.isEmpty {
                    Text(item.subtitle)
                        .font(CollectionsType.bodySmall)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: 276, alignment: .leading)
        .background {
            shape.fill(.ultraThinMaterial)
                .overlay(shape.fill(dark ? Color.black.opacity(0.36) : Color.white.opacity(0.60)))
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(dark ? 0.14 : 0.30), lineWidth: 0.75))
    }

    private func menuPanel(dark: Bool, reduceBlur: Bool, width: CGFloat, maxHeight: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        let slabColor: Color = dark
            ? Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255).opacity(reduceBlur ? 0.96 : 0.76)
            : Color(red: 0xF6 / 255, green: 0xF6 / 255, blue: 0xF7 / 255).opacity(reduceBlur ? 0.96 : 0.80)
        let rimColor = dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08)

        return BrowseActionsSheet(item: item, showsHeader: !isFromCard, embeddedInOverlay: true)
            .frame(width: width)
            .frame(maxHeight: maxHeight)
            .fixedSize(horizontal: false, vertical: true)
            .background {
                ZStack {
                    if !reduceBlur { shape.fill(.ultraThinMaterial) }
                    shape.fill(slabColor)
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(rimColor, lineWidth: 0.75))
            .shadow(color: .black.opacity(0.38), radius: 24, y: 12)
    }

    private func dismissOverlay() {
        withAnimation(.easeOut(duration: 0.18)) {
            router.dismissSheet()
        }
    }
}
