// Top-right frosted dark-glass song menu overlay presented over the Now Playing screen.
import BitChordCore
import Downloads
import OSLog
import Playback
import PlaybackPolicy
import SwiftUI
import Theming
import UIKit

private let playerMenuLog = Logger(subsystem: "com.music.bitchord", category: "PlayerSongMenu")

private struct BackdropSnapshot {
    let image: UIImage
    let canvasSize: CGSize
    let hadArtwork: Bool
}

/// Animates and anchors the top-right frosted song menu overlay above Now Playing without UIKit's bottom sheet chrome.
struct PlayerSongMenuOverlayHost: View {
    let song: Song?
    let artworkImage: UIImage?
    let mesh: ArtworkMesh?
    let menuFrameFeed: CanvasMenuFrameFeed
    let size: CGSize
    let insets: EdgeInsets
    let isOpen: Bool
    let onDismiss: () -> Void

    @Environment(AppSettings.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var presentedSong: Song?
    @State private var isExpanded = false
    @State private var dismissTask: Task<Void, Never>?
    @State private var hostWindow: UIWindow?
    @State private var snapshot: BackdropSnapshot?

    private var reduceAnimation: Bool { reduceMotion || settings.reduceAnimation }

    var body: some View {
        ZStack {
            if let presentedSong {
                PlayerSongMenuOverlay(
                    song: presentedSong,
                    artworkImage: artworkImage,
                    mesh: mesh,
                    snapshot: snapshot,
                    menuFrameFeed: menuFrameFeed,
                    size: size,
                    insets: insets,
                    isExpanded: isExpanded,
                    reduceBlur: settings.reduceDynamicBlur || reduceTransparency,
                    glassTransparency: settings.glassTransparency,
                    reduceMotion: reduceAnimation,
                    onRequestDismiss: { immediately, completion in
                        close(immediately: immediately, completion: completion)
                    }
                )
            }
        }
        .background(MenuHostWindowFinder { window in
            if hostWindow !== window { hostWindow = window }
        })
        .task(id: isOpen) {
            if isOpen {
                dismissTask?.cancel()
                dismissTask = nil
                guard let current = song else { return }
                let reduceBlur = settings.reduceDynamicBlur || reduceTransparency
                if snapshot == nil, !reduceBlur {
                    // On cold debug launch (`-nowPlayingSheet songActions`), let the player paint one frame first.
                    if presentedSong == nil { await Task.yield() }
                    snapshot = captureBackdropSnapshot(hadArtwork: artworkImage != nil)
                }
                if presentedSong?.videoId != current.videoId {
                    presentedSong = current
                }
                isExpanded = false
                await Task.yield()
                guard !Task.isCancelled else { return }
                let anim: Animation = reduceAnimation
                    ? .linear(duration: 0.14)
                    : .easeOut(duration: 0.22)
                withAnimation(anim) { isExpanded = true }
            } else if presentedSong != nil {
                collapseOut(immediately: false, completion: nil)
            }
        }
        .onChange(of: song?.videoId) { _, newId in
            guard isOpen, let song, newId != presentedSong?.videoId else { return }
            presentedSong = song
        }
    }

    private func captureBackdropSnapshot(hadArtwork: Bool) -> BackdropSnapshot? {
        guard let window = hostWindow, !window.bounds.isEmpty else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 0.25
        format.opaque = true
        let bounds = window.bounds
        let image = UIGraphicsImageRenderer(size: bounds.size, format: format).image { _ in
            window.drawHierarchy(in: bounds, afterScreenUpdates: false)
        }
        return BackdropSnapshot(image: image, canvasSize: bounds.size, hadArtwork: hadArtwork)
    }

    private func close(immediately: Bool, completion: (() -> Void)?) {
        dismissTask?.cancel()
        if immediately {
            isExpanded = false
            presentedSong = nil
            snapshot = nil
            onDismiss()
            completion?()
        } else {
            collapseOut(immediately: false) {
                onDismiss()
                completion?()
            }
        }
    }

    private func collapseOut(immediately: Bool, completion: (() -> Void)?) {
        dismissTask?.cancel()
        if immediately {
            isExpanded = false
            presentedSong = nil
            snapshot = nil
            completion?()
            return
        }
        let duration: Double = reduceAnimation ? 0.10 : 0.18
        withAnimation(.easeOut(duration: duration)) {
            isExpanded = false
        }
        dismissTask = Task {
            do {
                try await Task.sleep(for: .milliseconds(Int(duration * 1000) + 15))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            presentedSong = nil
            snapshot = nil
            completion?()
        }
    }
}

/// Top-right frosted dark-glass panel displaying Android-aligned Now Playing quick tiles, grouped rows, and sub-panels.
private struct PlayerSongMenuOverlay: View {
    let song: Song
    let artworkImage: UIImage?
    let mesh: ArtworkMesh?
    let snapshot: BackdropSnapshot?
    let menuFrameFeed: CanvasMenuFrameFeed
    let size: CGSize
    let insets: EdgeInsets
    let isExpanded: Bool
    let reduceBlur: Bool
    let glassTransparency: Double
    let reduceMotion: Bool
    let onRequestDismiss: (_ immediately: Bool, _ completion: (() -> Void)?) -> Void

    private enum SubPanel: Equatable {
        case main, sleepTimer, songInfo, audioQuality
    }

    @Environment(AppModel.self) private var app
    @Environment(PlayerController.self) private var player
    @State private var loader = SongActionsLoader()
    @State private var subPanel: SubPanel = .main
    @State private var overlayGlobalOrigin: CGPoint = .zero

    private var store: CollectionsStore { CollectionsStore.shared(for: app) }
    private var isOffline: Bool { song.localUri != nil }
    private var isRegularWidth: Bool { size.width >= 680 }
    private var albumId: String? { nonEmpty(song.albumId) ?? nonEmpty(loader.links?.albumId) }
    private var artistId: String? { nonEmpty(song.artistId) ?? nonEmpty(loader.links?.artistId) }

    private var panelWidth: CGFloat {
        let horizontalMargin: CGFloat = isRegularWidth ? 24 : 14
        let available = max(220, size.width - horizontalMargin * 2)
        if subPanel == .songInfo {
            return min(340, available)
        }
        let target: CGFloat = isRegularWidth ? 290 : 272
        return min(target, available)
    }

    private var topPadding: CGFloat {
        isRegularWidth ? max(insets.top + 32, 46) : insets.top + 36
    }

    private var bottomPadding: CGFloat {
        max(insets.bottom, 12) + 12
    }

    private var maxPanelHeight: CGFloat {
        max(240, size.height - topPadding - bottomPadding)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)
        let trailingMargin: CGFloat = isRegularWidth ? 24 : 14
        let panelOrigin = CGPoint(
            x: max(0, size.width - trailingMargin - panelWidth),
            y: topPadding
        )

        ZStack(alignment: .topTrailing) {
            Color.black
                .opacity(isExpanded ? 0.30 : 0)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { onRequestDismiss(false, nil) }
                // Swallow larger drags without stealing light taps from empty space around the menu.
                .gesture(DragGesture(minimumDistance: 16))
                .accessibilityAction(.escape) { onRequestDismiss(false, nil) }

            panelBody(shape: shape)
                .frame(width: panelWidth)
                .frame(maxHeight: maxPanelHeight)
                .fixedSize(horizontal: false, vertical: true)
                .background {
                    MenuFrostedBackdrop(
                        shape: shape,
                        origin: panelOrigin,
                        overlayGlobalOrigin: overlayGlobalOrigin,
                        canvasSize: size,
                        snapshot: snapshot,
                        artworkImage: artworkImage,
                        mesh: mesh,
                        menuFrameFeed: menuFrameFeed,
                        reduceBlur: reduceBlur,
                        reduceMotion: reduceMotion,
                        glassTransparency: glassTransparency
                    )
                    .allowsHitTesting(false)
                }
                .clipShape(shape)
                .contentShape(shape)
                .overlay(shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 0.65))
                .shadow(color: .black.opacity(0.48), radius: 26, y: 14)
                .padding(.top, topPadding)
                .padding(.trailing, trailingMargin)
                .opacity(isExpanded ? 1 : 0)
        }
        .onGeometryChange(for: CGPoint.self, of: { $0.frame(in: .global).origin }) { origin in
            if abs(origin.x - overlayGlobalOrigin.x) > 0.5 || abs(origin.y - overlayGlobalOrigin.y) > 0.5 {
                overlayGlobalOrigin = origin
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sheet.songActions")
        .task(id: song.videoId) {
            await loadMenuData()
        }
        .task(id: "\(song.videoId)|\(song.localPath ?? "")|\(song.downloadFormat ?? "")") {
            await loader.loadAudioQualityIfAvailable(for: song, downloadLibrary: app.downloadLibrary)
        }
    }

    @ViewBuilder
    private func panelBody(shape: RoundedRectangle) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 0) {
                switch subPanel {
                case .main:
                    menuContent
                case .sleepTimer:
                    SleepTimerPicker(accent: .white, divider: Color.white.opacity(0.12)) {
                        withAnimation(.snappy(duration: 0.24)) { subPanel = .main }
                    }
                    .padding(.vertical, 8)
                case .audioQuality:
                    if let specs = loader.resolvedAudioSpecs(for: song, downloadLibrary: app.downloadLibrary) {
                        AudioQualityPanel(
                            specs: specs,
                            sourceLabel: loader.audioSourceLabel(for: song, downloadLibrary: app.downloadLibrary),
                            labelColor: Color.white.opacity(0.65),
                            valueColor: .white,
                            dividerColor: Color.white.opacity(0.12)
                        ) {
                            withAnimation(.snappy(duration: 0.24)) { subPanel = .main }
                        }
                        .padding(.vertical, 8)
                    }
                case .songInfo:
                    SongInfoPanel(
                        song: song,
                        details: loader.mediaDetails,
                        isLoading: loader.loadingMediaDetails,
                        isOffline: isOffline,
                        audioSpecs: loader.resolvedAudioSpecs(for: song, downloadLibrary: app.downloadLibrary),
                        sourceLabel: loader.audioSourceLabel(for: song, downloadLibrary: app.downloadLibrary),
                        accent: .white,
                        labelColor: Color.white.opacity(0.65),
                        valueColor: .white,
                        dividerColor: Color.white.opacity(0.12)
                    ) {
                        withAnimation(.snappy(duration: 0.24)) { subPanel = .main }
                    }
                    .padding(.vertical, 8)
                }
            }
            .padding(.vertical, 8)
            .offset(y: isExpanded || reduceMotion ? 0 : -6)
        }
        .scrollBounceBehavior(.basedOnSize)
        .clipShape(shape)
    }

    @ViewBuilder
    private var menuContent: some View {
        let canRate = store.service.isSignedIn && !isOffline
        let shareURL = (!isOffline && !song.videoId.isEmpty) ? DetailText.shareURL(videoId: song.videoId) : nil
        let hasQuickActions = canRate || shareURL != nil

        let quality = PlayerQualityMenu.row(
            for: song, openedFromPlayer: true,
            currentItem: player.currentSong.map { PlayerQualityMenu.CurrentItem(mediaId: $0.videoId, playbackURI: nil) }
        )
        let offersVersion = !player.isInParty && !isOffline
        let hasVersionGroup = quality != nil || offersVersion

        let downloadRow = SongDownloadRowState.resolve(song: song, isOffline: isOffline, accent: .white, store: store)
        let specs = loader.resolvedAudioSpecs(for: song, downloadLibrary: app.downloadLibrary)

        if hasQuickActions {
            quickActionsHeader(canRate: canRate, shareURL: shareURL)
        }

        if hasVersionGroup {
            if hasQuickActions { MenuGroupDivider() }
            versionGroupRows(quality: quality, offersVersion: offersVersion)
        }

        if canRate {
            if hasQuickActions || hasVersionGroup { MenuGroupDivider() }
            MenuRow(symbol: AppSymbol.playlistAdd, label: L10n.addToPlaylist, identifier: "songActions.addToPlaylist") {
                onRequestDismiss(true) {
                    app.router.present(.playlistPicker([song]))
                }
            }
        }

        if hasQuickActions || hasVersionGroup || canRate { MenuGroupDivider() }
        MenuRow(symbol: AppSymbol.radio, label: L10n.startRadio, identifier: "songActions.radio") {
            onRequestDismiss(false) {
                Task { await player.startRadio(from: song) }
            }
        }
        MenuRow(symbol: AppSymbol.playNext, label: L10n.playNext, identifier: "songActions.playNext") {
            onRequestDismiss(false) { player.playNext([song]) }
        }
        MenuRow(symbol: AppSymbol.addToQueue, label: L10n.addToQueue, identifier: "songActions.addToQueue") {
            onRequestDismiss(false) { player.addToQueue([song]) }
        }
        if let downloadRow {
            MenuRow(
                symbol: downloadRow.symbol,
                label: downloadRow.label,
                value: downloadRow.value,
                tint: downloadRow.tint,
                valueColor: downloadRow.accent,
                identifier: "songActions.download",
                action: downloadRow.action
            )
        }
        if loader.inCache {
            MenuRow(symbol: "trash", label: "Remove from cache", identifier: "songActions.removeFromCache") {
                onRequestDismiss(false) {
                    Task { await loader.removeFromCache(song: song, audioCache: app.audioCache, player: player) }
                }
            }
        }
        if let specs {
            MenuRow(
                symbol: specs.tier.symbol,
                label: "Audio Quality",
                value: specs.shortBadge ?? specs.tier.shortLabel,
                identifier: "songActions.audioQuality"
            ) {
                withAnimation(.snappy(duration: 0.24)) { subPanel = .audioQuality }
            }
        }

        MenuGroupDivider()
        if let albumId {
            MenuRow(
                symbol: AppSymbol.album,
                label: L10n.openAlbum,
                subtitle: nonEmpty(song.albumName),
                identifier: "songActions.openAlbum"
            ) {
                openPage(.album(
                    browseId: albumId,
                    seed: BrowseItem(browseId: albumId, title: song.albumName ?? song.title,
                                     subtitle: song.artist, thumbnailUrl: song.thumbnailUrl, type: .album)
                ))
            }
        } else if loader.resolvingLinks {
            MenuLoadingRow(symbol: AppSymbol.album, label: L10n.openAlbum)
        }
        if let artistId {
            MenuRow(
                symbol: AppSymbol.artist,
                label: L10n.openArtist,
                subtitle: nonEmpty(song.artist),
                identifier: "songActions.openArtist"
            ) {
                openPage(.artist(
                    browseId: artistId,
                    seed: BrowseItem(browseId: artistId, title: song.artist, subtitle: L10n.artist,
                                     thumbnailUrl: nil, type: .artist)
                ))
            }
        } else if loader.resolvingLinks {
            MenuLoadingRow(symbol: AppSymbol.artist, label: L10n.openArtist)
        }
        MenuRow(
            symbol: "info.circle",
            label: "Song Info",
            value: loader.mediaDetails?.year,
            identifier: "songActions.songInfo"
        ) {
            withAnimation(.snappy(duration: 0.24)) { subPanel = .songInfo }
        }

        MenuGroupDivider()
        MenuRow(
            symbol: AppSymbol.sleepTimer,
            label: L10n.sleepTimer,
            value: SongMenuActions.sleepTimerStatus(player: player),
            identifier: "songActions.sleepTimer"
        ) {
            withAnimation(.snappy(duration: 0.24)) { subPanel = .sleepTimer }
        }
        MenuRow(symbol: "slider.horizontal.3", label: L10n.lyricsOffset, identifier: "songActions.lyricsOffset") {
            onRequestDismiss(true) {
                app.router.present(.lyricsOffset)
            }
        }
        MenuRow(symbol: "ladybug", label: L10n.copyLog, identifier: "songActions.copyLog") {
            SongMenuActions.copyLog(song: song, player: player)
            onRequestDismiss(false, nil)
        }
    }

    private func quickActionsHeader(canRate: Bool, shareURL: URL?) -> some View {
        let status = player.likeStatus(of: song)
        let liked = status == .like
        let disliked = status == .dislike

        return HStack(spacing: 4) {
            if canRate {
                Button {
                    SongMenuActions.toggleLike(song: song, player: player, store: store)
                } label: {
                    QuickActionTileLabel(
                        symbol: liked ? "star.fill" : "star",
                        label: L10n.like,
                        highlighted: liked
                    )
                }
                .buttonStyle(MenuTileButtonStyle())
                .accessibilityLabel(liked ? L10n.removeFromLiked : L10n.like)
                .accessibilityIdentifier("songActions.like")

                Button {
                    SongMenuActions.toggleDislike(song: song, player: player, store: store)
                } label: {
                    QuickActionTileLabel(
                        symbol: disliked ? "heart.slash.fill" : "heart.slash",
                        label: L10n.dislike,
                        highlighted: disliked
                    )
                }
                .buttonStyle(MenuTileButtonStyle())
                .accessibilityLabel(disliked ? L10n.undoDislike : L10n.dislike)
                .accessibilityIdentifier("songActions.dislike")
            }

            if let shareURL {
                ShareLink(item: shareURL, subject: Text(song.title)) {
                    QuickActionTileLabel(symbol: AppSymbol.share, label: L10n.share, highlighted: false)
                }
                .buttonStyle(MenuTileButtonStyle())
                .accessibilityIdentifier("songActions.share")
            }
        }
        .frame(height: 64)
        .padding(.horizontal, 10)
    }

    @ViewBuilder
    private func versionGroupRows(quality: PlayerQualityMenu.Row?, offersVersion: Bool) -> some View {
        switch quality {
        case .revertToOriginal:
            MenuRow(symbol: "arrow.uturn.backward", label: L10n.revertToOriginal) {
                onRequestDismiss(false) { player.revertToOriginal() }
            }
        case .upgradeQuality(let enabled):
            MenuRow(symbol: "sparkles", label: L10n.upgradeQuality, enabled: enabled) {
                onRequestDismiss(false) { player.upgradeQuality() }
            }
        case nil:
            EmptyView()
        }

        if offersVersion {
            MenuRow(
                symbol: song.isVideo ? AppSymbol.musicNote : "video",
                label: song.isVideo ? L10n.convertToAudio : L10n.convertToVideo
            ) {
                onRequestDismiss(false) {
                    Task { await player.switchVersion() }
                }
            }
        }
    }

    private func loadMenuData() async {
        do {
            try Task.checkCancellation()
            async let refreshMenu: Void = store.loadSongMenu(song.videoId)
            async let links: Void = loader.resolveLinksIfNeeded(for: song, fromPlayer: true, isOffline: isOffline, repository: app.repository)
            async let details: Void = loader.loadMediaDetailsIfNeeded(for: song, isOffline: isOffline, repository: app.repository)
            async let cache: Void = loader.refreshCacheStatus(for: song, isOffline: isOffline, audioCache: app.audioCache)
            _ = await (refreshMenu, links, details, cache)
        } catch is CancellationError {
            return
        } catch {
            playerMenuLog.error("Failed loading player song menu metadata for \(song.videoId, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    private func openPage(_ route: AppRoute) {
        onRequestDismiss(true) {
            app.router.nowPlaying.close()
            app.router.open(route)
        }
    }

    private func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        return value
    }
}

private struct QuickActionTileLabel: View {
    let symbol: String
    let label: String
    let highlighted: Bool

    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(highlighted ? .white : Color.white.opacity(0.90))
                .frame(height: 22)
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.white.opacity(highlighted ? 0.96 : 0.80))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(highlighted ? 0.14 : 0))
        )
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct MenuTileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white.opacity(configuration.isPressed ? 0.12 : 0))
            )
    }
}

private struct MenuGroupDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.white.opacity(0.11))
            .frame(height: 0.5)
            .padding(.horizontal, 18)
            .padding(.vertical, 6)
            .accessibilityHidden(true)
    }
}

private struct MenuRow: View {
    let symbol: String
    let label: String
    var subtitle: String?
    var value: String?
    var tint: Color?
    var valueColor: Color?
    var enabled = true
    var identifier: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .regular))
                    .foregroundStyle((tint ?? Color.white.opacity(0.90)).opacity(enabled ? 1 : 0.38))
                    .frame(width: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(label)
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(Color.white.opacity(enabled ? 0.92 : 0.38))
                        .lineLimit(2)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 13, weight: .regular))
                            .foregroundStyle(Color.white.opacity(enabled ? 0.58 : 0.30))
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let value, !value.isEmpty {
                    Text(value)
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle((valueColor ?? Color.white.opacity(0.62)).opacity(enabled ? 1 : 0.38))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(minHeight: 42)
            .contentShape(Rectangle())
        }
        .buttonStyle(MenuRowButtonStyle())
        .padding(.horizontal, 8)
        .disabled(!enabled)
        .accessibilityIdentifier(identifier ?? "")
    }
}

private struct MenuLoadingRow: View {
    let symbol: String
    let label: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.45))
                .frame(width: 24)
            Text(label)
                .font(.system(size: 16, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.45))
                .frame(maxWidth: .infinity, alignment: .leading)
            ProgressView()
                .controlSize(.small)
                .tint(.white)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 9)
        .frame(minHeight: 42)
    }
}

private struct MenuRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(configuration.isPressed ? 0.12 : 0))
            )
    }
}

/// Isolated smoked-glass backdrop so 20 Hz dynamic Canvas frame updates never invalidate the
/// menu's interactive rows or triggers, while fixed-radius blur prevents UIKit/Liquid Glass zoom.
private struct MenuFrostedBackdrop: View {
    let shape: RoundedRectangle
    let origin: CGPoint
    let overlayGlobalOrigin: CGPoint
    let canvasSize: CGSize
    let snapshot: BackdropSnapshot?
    let artworkImage: UIImage?
    let mesh: ArtworkMesh?
    let menuFrameFeed: CanvasMenuFrameFeed
    let reduceBlur: Bool
    let reduceMotion: Bool
    let glassTransparency: Double

    var body: some View {
        let t = min(max(glassTransparency, 0), 1)
        let blurRadius = 34.0 - (24.0 * t * t)
        let veilOpacity = 0.88 - (0.56 * t)

        if reduceBlur {
            shape.fill(Color(red: 0.11, green: 0.11, blue: 0.12).opacity(0.96))
        } else {
            Color.clear
                .overlay(alignment: .topLeading) {
                    ZStack(alignment: .topLeading) {
                        if let liveCanvas = menuFrameFeed.frame, !menuFrameFeed.globalRect.isEmpty {
                            let localRect = menuFrameFeed.globalRect.offsetBy(
                                dx: -overlayGlobalOrigin.x,
                                dy: -overlayGlobalOrigin.y
                            )
                            PlayerMeshBackdrop(
                                mesh: mesh,
                                seam: menuFrameFeed.dissolves ? localRect.maxY : 0,
                                reduceBlur: false,
                                reduceMotion: reduceMotion
                            )
                            .frame(width: canvasSize.width, height: canvasSize.height)
                            Image(decorative: liveCanvas, scale: 1)
                                .resizable()
                                .interpolation(.medium)
                                .scaledToFill()
                                .frame(width: localRect.width, height: localRect.height)
                                .clipped()
                                .modifier(CanvasBackdropDissolve(dissolves: menuFrameFeed.dissolves))
                                .offset(x: localRect.minX, y: localRect.minY)
                        } else if let snapshot, snapshot.hadArtwork || artworkImage == nil {
                            Image(uiImage: snapshot.image)
                                .resizable()
                                .interpolation(.medium)
                                .frame(width: snapshot.canvasSize.width, height: snapshot.canvasSize.height)
                        } else if let artworkImage {
                            Image(uiImage: artworkImage)
                                .resizable()
                                .interpolation(.medium)
                                .scaledToFill()
                                .frame(width: canvasSize.width, height: canvasSize.height)
                        } else {
                            Color(red: 0.08, green: 0.08, blue: 0.09)
                        }
                    }
                    .frame(width: canvasSize.width, height: canvasSize.height, alignment: .topLeading)
                    .offset(x: -origin.x, y: -origin.y)
                    .saturation(1.8)
                    .blur(radius: blurRadius, opaque: true)
                }
                .overlay {
                    shape.fill(Color(red: 0.11, green: 0.11, blue: 0.12).opacity(veilOpacity))
                }
                .clipShape(shape)
        }
    }
}

private struct CanvasBackdropDissolve: ViewModifier {
    let dissolves: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if dissolves {
            content
                .overlay(alignment: .bottom) {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black.opacity(0.18), location: 0.48),
                            .init(color: .black.opacity(0.46), location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 180)
                }
                .mask {
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0),
                            .init(color: .black, location: 1 - NowPlayingLayout.heroFadeFraction),
                            .init(color: .clear, location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
        } else {
            content
        }
    }
}

private struct MenuHostWindowFinder: UIViewRepresentable {
    let onWindow: (UIWindow?) -> Void

    func makeUIView(context: Context) -> WindowProbeView {
        let view = WindowProbeView()
        view.isHidden = true
        view.isUserInteractionEnabled = false
        view.onWindow = onWindow
        return view
    }

    func updateUIView(_ uiView: WindowProbeView, context: Context) {
        uiView.onWindow = onWindow
        if let window = uiView.window {
            DispatchQueue.main.async { onWindow(window) }
        }
    }

    final class WindowProbeView: UIView {
        var onWindow: ((UIWindow?) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            let current = window
            DispatchQueue.main.async { [onWindow] in onWindow?(current) }
        }
    }
}
