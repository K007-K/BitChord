// Sheet for importing public Spotify playlist links into YouTube Music or local device storage.

import BitChordCore
import Canvas
import SwiftUI
import UIKit

/// Paste a Spotify playlist link, match its tracks on YouTube Music, and save the playlist
/// (ports `ui/components/SpotifyImportAlert.kt`).
struct SpotifyImportSheet: View {
    private static let importLanguages = [
        "No Preference",
        "English",
        "Hindi",
        "Tamil",
        "Telugu",
        "Kannada",
        "Malayalam",
        "Multilingual",
        "Manual / Other",
    ]

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var link = ""
    @State private var privacy: PlaylistPrivacy = .private
    @State private var selectedLanguage = "No Preference"
    @State private var customLanguage = ""
    @State private var isWorking = false
    @State private var statusMessage: String?
    @State private var isError = false
    @State private var unmatchedTracks: [SpotifyImportTrack]?
    @State private var importedDestination: (browseId: String, title: String, count: Int, thumbnailUrl: String?, savedLocally: Bool)?
    @State private var importTask: Task<Void, Never>?

    private var store: CollectionsStore { CollectionsStore.shared(for: model) }
    private var sheetBackground: Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? .black : .white })
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetTopBar(
                leadingSymbol: "xmark",
                leadingLabel: L10n.close,
                leadingIdentifier: "spotifyImport.close",
                onLeading: closeSheet,
                confirmLabel: unmatchedTracks != nil ? L10n.done : L10n.spotifyImportButton,
                confirmEnabled: unmatchedTracks != nil || (!link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isWorking),
                confirmIdentifier: "spotifyImport.confirm",
                onConfirm: {
                    if unmatchedTracks != nil {
                        finishWithOpenPlaylist()
                    } else {
                        startImport()
                    }
                }
            ) {
                Text(L10n.spotifyImportTitle)
                    .font(CollectionsType.title)
                    .lineLimit(1)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let unmatched = unmatchedTracks {
                        unmatchedSection(unmatched)
                    } else {
                        inputSection
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
        }
        .background(sheetBackground.ignoresSafeArea())
        .onDisappear {
            importTask?.cancel()
            importTask = nil
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sheet.spotifyImport")
        .inAppLayoutDirection()
    }

    // MARK: - Sections

    private var inputSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(statusMessage ?? (store.service.isSignedIn ? L10n.spotifyImportDescription : L10n.spotifyImportDescriptionLocal))
                .font(CollectionsType.bodySmall)
                .foregroundStyle(isError ? Color.red : (statusMessage != nil ? Color.accentColor : .secondary))
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)

            if isWorking {
                ProgressView()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 8) {
                TextField(L10n.spotifyImportHint, text: $link)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.go)
                    .disabled(isWorking)
                    .onChange(of: link) { _, _ in
                        if isError {
                            statusMessage = nil
                            isError = false
                        }
                    }
                    .onSubmit {
                        if !link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isWorking {
                            startImport()
                        }
                    }
                    .accessibilityIdentifier("spotifyImport.linkField")

                if !link.isEmpty && !isWorking {
                    Button {
                        link = ""
                        statusMessage = nil
                        isError = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.clearSearch)
                } else if !isWorking, let clipboard = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                          !clipboard.isEmpty {
                    Button {
                        link = clipboard
                    } label: {
                        Image(systemName: "doc.on.clipboard")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.spotifyImportLanguagePreference)
                    .font(CollectionsType.labelSmall)
                    .foregroundStyle(.secondary)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach(Self.importLanguages, id: \.self) { lang in
                        chipPill(title: lang, selected: selectedLanguage == lang) {
                            selectedLanguage = lang
                        }
                    }
                }

                if selectedLanguage == "Manual / Other" {
                    TextField(L10n.spotifyImportLanguageHint, text: $customLanguage)
                        .textInputAutocapitalization(.words)
                        .disabled(isWorking)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }

            if store.service.isSignedIn {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.whoCanSeeIt)
                        .font(CollectionsType.labelSmall)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        ForEach(PlaylistPrivacy.allCases, id: \.self) { option in
                            chipPill(title: option.label, selected: option == privacy) {
                                privacy = option
                            }
                        }
                    }
                }
            }

            Button {
                Haptics.shared.play(.tap)
                startImport()
            } label: {
                Text(L10n.spotifyImportButton)
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(
                        link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isWorking
                            ? Color(.secondarySystemFill)
                            : Color.primary,
                        in: Capsule()
                    )
                    .foregroundStyle(
                        link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isWorking
                            ? Color.secondary
                            : Color(.systemBackground)
                    )
            }
            .buttonStyle(.plain)
            .disabled(link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isWorking)
            .padding(.top, 4)
            .accessibilityIdentifier("spotifyImport.submit")
        }
    }

    private func chipPill(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.shared.play(.tap)
            action()
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .padding(.horizontal, 8)
                .background(
                    selected ? Color.primary : Color(.secondarySystemFill),
                    in: Capsule()
                )
                .foregroundStyle(selected ? Color(.systemBackground) : Color.primary)
        }
        .buttonStyle(.plain)
        .disabled(isWorking)
    }

    private func unmatchedSection(_ unmatched: [SpotifyImportTrack]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.spotifyImportUnmatched(unmatched.count))
                .font(CollectionsType.bodySmall)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 8) {
                ForEach(unmatched) { track in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                        if !track.artist.isEmpty {
                            Text(track.artist)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if track.id != unmatched.last?.id {
                        Divider()
                    }
                }
            }
            .padding(14)
            .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    // MARK: - Actions

    private func closeSheet() {
        importTask?.cancel()
        importTask = nil
        if unmatchedTracks != nil {
            finishWithOpenPlaylist()
        } else {
            dismiss()
        }
    }

    private func finishWithOpenPlaylist() {
        let dest = importedDestination
        dismiss()
        guard let dest else { return }
        let noticeMessage = (dest.savedLocally && store.service.isSignedIn)
            ? L10n.spotifyImportLocalFallback(dest.title)
            : L10n.spotifyImportDone(dest.title)
        store.notify(noticeMessage, AppSymbol.playlistAdd)
        let seed = BrowseItem(
            browseId: dest.browseId,
            title: dest.title,
            subtitle: L10n.songCountPlural(dest.count),
            thumbnailUrl: dest.thumbnailUrl,
            type: .playlist
        )
        model.router.open(.playlist(browseId: dest.browseId, seed: seed))
    }

    private func startImport() {
        guard let playlistId = SpotifyImporter.extractPlaylistId(from: link) else {
            statusMessage = L10n.spotifyImportInvalid
            isError = true
            return
        }
        let chosenLanguage: String? = selectedLanguage == "Manual / Other"
            ? customLanguage.trimmingCharacters(in: .whitespacesAndNewlines)
            : selectedLanguage

        isWorking = true
        isError = false
        statusMessage = L10n.spotifyImportFetching

        importTask = Task {
            do {
                let fetched = try await store.service.fetchImportedSpotifyPlaylist(playlistId: playlistId)
                try Task.checkCancellation()
                let resolved = await store.service.resolveImportedSpotifyTracks(
                    fetched.tracks,
                    language: chosenLanguage
                ) { done, total in
                    statusMessage = L10n.spotifyImportMatching(done, total)
                }
                try Task.checkCancellation()
                guard !resolved.songs.isEmpty else {
                    statusMessage = L10n.spotifyImportNone
                    isError = true
                    isWorking = false
                    return
                }
                let result = await store.importSpotifyPlaylist(
                    title: fetched.title,
                    privacy: privacy,
                    thumbnailUrl: fetched.thumbnailUrl,
                    songs: resolved.songs
                )
                try Task.checkCancellation()
                importedDestination = (
                    browseId: result.browseId,
                    title: result.title,
                    count: resolved.songs.count,
                    thumbnailUrl: fetched.thumbnailUrl ?? resolved.songs.first?.thumbnailUrl,
                    savedLocally: result.savedLocally
                )
                isWorking = false
                if resolved.unmatched.isEmpty {
                    finishWithOpenPlaylist()
                } else {
                    unmatchedTracks = resolved.unmatched
                }
            } catch is CancellationError {
                isWorking = false
            } catch {
                statusMessage = L10n.spotifyImportFailed(error.localizedDescription)
                isError = true
                isWorking = false
            }
        }
    }
}
