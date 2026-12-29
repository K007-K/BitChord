import AVFoundation
import BitChordCore
import Foundation
import MediaPlayer

extension AudioPlayerEngine {
    // MARK: - Now Playing

    #if os(iOS)
    /// Reuse the queue's existing cover download for the next Lock Screen update.
    public func warmLockScreenPortrait(for song: Song, coverData: Data) {
        guard #available(iOS 26.0, *), nowPlaying != nil,
              let url = song.artworkURL(at: ArtworkSize.lockScreen) else { return }
        artwork.warmPortrait(url: url, data: coverData, style: portraitStyle)
    }
    #endif

    /// Publishes the current item, position and rate to the lock screen. Called on every change
    /// that the system can't extrapolate (item, play/pause, seek, rate) and every sample interval.
    func publishNowPlaying() {
        let entry = active.current
        let current = entry?.item.id == currentItem?.id ? entry : nil
        if let current, let code = current.isrc {
            if currentRecordingCode != code { publishedRecording = (current.item.id, code) }
        } else if publishedRecording != nil {
            publishedRecording = nil
        }
        guard let publisher = nowPlaying else { return }
        var elapsed = position
        #if os(iOS)
        var code: String?
        if #available(iOS 18.0, *) {
            code = musicHaptics.update(current, playing: playWhenReady && isPlaying && active.isPlaying)
            if code != nil {
                // Publishing an ISRC can happen between progress ticks. Use the same
                // clock as playback, including any pending seek on this deck.
                elapsed = active.position
                let delta = Int(((elapsed - position) * 1_000).rounded())
                TrackLog.i("MusicHaptics", "Now Playing elapsedMs=\(Int(elapsed * 1_000)) correctionMs=\(delta) rate=\(isPlaying ? rate : 0)", about: entry?.item.trackID)
            }
        }
        #endif
        guard let item = currentItem else {
            #if os(iOS)
            lastArtworkReport = nil
            #endif
            artwork.cancel()
            publisher.publish(nil)
            publisher.publishPlaybackState(isPlaying: false, hasItem: false)
            return
        }
        artwork.load(item.artworkURL,
                     preferredURL: portraitStyle == .disabled ? nil : item.song?.artworkURL(at: ArtworkSize.player)) { [weak self] _ in
            self?.publishNowPlaying()
        }
        let art = artwork.loadedURL == item.artworkURL ? artwork.artwork : nil
        // Wait for the still preview to settle before publishing a Canvas under its stable ID.
        let clips = (art != nil || item.artworkURL == nil || artwork.failedURL == item.artworkURL)
            ? storedAnimatedArtworks.filter { $0.itemID == nil || $0.itemID == item.id } : []
        var info = NowPlayingInfoBuilder.info(.init(
            item: item,
            position: elapsed,
            duration: duration,
            isPlaying: isPlaying,
            rate: rate,
            subtitleOverride: nowPlayingSubtitle,
            artwork: art,
            animatedArtworks: clips
        ))
        #if os(iOS)
        if #available(iOS 18.0, *), let code {
            info[MPNowPlayingInfoPropertyInternationalStandardRecordingCode] = code
        }
        if #available(iOS 26.0, *) {
            // A square can coexist with a generated portrait. Only a published 3:4
            // clip can take over the full-screen slot.
            let hasTallClip = info[MPNowPlayingInfoProperty3x4AnimatedArtwork] != nil
            let needsPortrait = art != nil && !hasTallClip
            if let portrait = artwork.portrait(style: needsPortrait ? portraitStyle : .disabled, track: item.trackID) {
                info[MPNowPlayingInfoProperty3x4AnimatedArtwork] = portrait
            }
            if DiagnosticLog.playbackTracing {
                let square = info[MPNowPlayingInfoProperty1x1AnimatedArtwork] != nil
                let generated = !hasTallClip && info[MPNowPlayingInfoProperty3x4AnimatedArtwork] != nil
                let kind = hasTallClip ? "clip" : (generated ? "generated" : "none")
                let report = "published square=\(square) portrait=\(kind) still=\(art != nil)"
                let state = item.id + report
                if lastArtworkReport != state {
                    lastArtworkReport = state
                    TrackLog.i("LockArtwork", report, about: item.trackID)
                }
            }
        }
        #endif
        publisher.publish(info)
        publisher.publishPlaybackState(isPlaying: playWhenReady, hasItem: true)
    }

    // MARK: - Remote commands

    /// Routes a remote command to the delegate, or performs the default when there is none.
    func dispatchRemoteCommand(_ command: RemoteCommand) -> RemoteCommandResult {
        if DiagnosticLog.playbackTracing, DiagnosticLog.shared.isEnabled, command.tracesTransport {
            let label = "transport \(command) sample=\(DispatchTime.now().uptimeNanoseconds)"
            traceTransport(label, phase: "before")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                self?.traceTransport(label, phase: "after1s")
            }
        }
        if let delegate { return delegate.audioPlayerEngine(self, handle: command) }
        return performDefault(command)
    }

    // Sample the engine's existing clock. Querying AVPlayer.currentTime() here can
    // synchronously wait for a network-backed item during a remote command.
    private func traceTransport(_ label: String, phase: String) {
        DiagnosticLog.shared.playbackEvent(
            "\(label) \(phase) generation=\(loadGeneration) track=\(currentItem?.trackID ?? "-") "
            + "intent=\(playWhenReady) loading=\(isLoadingItem) buffering=\(isBuffering) "
            + "ready=\(active.current?.playerItem.status == .readyToPlay) playing=\(isPlaying) "
            + "rate=\(isPlaying ? rate : 0) position=\(position)"
        )
    }

    /// What a remote command does when the app doesn't handle it: transport on the engine. Next
    /// goes to ``upcomingItem``; previous restarts the track (going back one is the queue's call).
    /// Like and dislike need the app, so they fail here.
    @discardableResult
    public func performDefault(_ command: RemoteCommand) -> RemoteCommandResult {
        guard currentItem != nil else { return .noActionableNowPlayingItem }
        switch command {
        case .play:
            play()
        case .pause, .stop:
            pause()
        case .togglePlayPause:
            togglePlayPause()
        case .nextTrack:
            return skipToNext() ? .success : .noSuchContent
        case .previousTrack:
            seek(to: 0)
        case .changePlaybackPosition(let time):
            seek(to: time)
        case .skipForward(let interval):
            skip(by: interval)
        case .skipBackward(let interval):
            skip(by: -interval)
        case .changePlaybackRate(let value):
            rate = value
        case .like, .dislike:
            return .commandFailed
        }
        return .success
    }

    // MARK: - Audio session

    /// Reacts to an audio-session event. The engine feeds these itself on iOS.
    public func handleAudioSessionEvent(_ event: AudioSessionEvent) {
        defer { onAudioSessionEvent?(event) }
        switch event {
        case .interruptionBegan:
            // The system has already silenced us; remember whether to come back.
            canResumeOnBluetooth = false
            resumeAfterInterruption = playWhenReady
            if playWhenReady { pausePlayback() }
        case .interruptionEnded(let shouldResume):
            if shouldResume, resumeAfterInterruption { play() }
            resumeAfterInterruption = false
        case .outputDeviceUnavailable:
            // A disconnect must never turn a prior manual pause into a resumable one.
            resumeAfterInterruption = false
            if playWhenReady {
                PlaybackLog.info("output went away; pausing", about: currentItem?.trackID)
                pausePlayback()
                canResumeOnBluetooth = true
            }
        case .bluetoothOutputConnected:
            guard canResumeOnBluetooth, currentItem != nil, !playWhenReady, !isPlaying,
                  !hasEnded, lastError == nil, shouldResumeOnBluetooth?() == true else { return }
            play()
        case .mediaServicesReset:
            PlaybackLog.warning("media services were reset; rebuilding the players", about: currentItem?.trackID)
            recovery.mediaServicesCameBack()
            rebuildAfterMediaServicesReset()
        }
    }

    /// Every AVFoundation object is dead after a media-services reset, whichever way the engine
    /// heard of it: build new players and a set-up audio session, and reopen the current item, on
    /// the copy it was playing, where it was. New players make new taps as the item opens, and the
    /// next item is queued again once this one is on the deck. The reset was not the item's doing,
    /// so its retries are left as they were.
    func rebuildAfterMediaServicesReset() {
        let item = currentItem
        let wasPlaying = playWhenReady
        cancelSwap()
        endLiveSkip()
        crossfade.release()
        [loadTask, preloadTask, armTask, statsTask].forEach { $0?.cancel() }
        deckA.invalidate()
        deckB.invalidate()
        deckA = PlaybackDeck(id: .a, processor: processors[.a])
        deckB = PlaybackDeck(id: .b, processor: processors[.b])
        wire(deckA)
        wire(deckB)
        active = deckA
        standby = deckB
        standby.rate = rate
        let latency = crossfade.startLatency
        crossfade = CrossfadeController(host: self)
        crossfade.startLatency = latency
        openedAudio.removeAll()
        // Opens under way hold assets from before the reset: nothing joins them.
        openingAudio.removeAll()
        updateAdvancePolicy()
        #if os(iOS)
        audioSession?.mediaServicesWereReset()
        #endif
        guard let item else { return }
        setPlayWhenReady(wasPlaying)
        isLoadingItem = true
        updatePlayingState()
        let sourceRecovery = self.sourceRecovery
        // As a load: skipping on, which opens another item, cancels this.
        loadTask = Task { [weak self] in
            let sameCopy = try? await sourceRecovery?(item, .systemFault)
            guard !Task.isCancelled, let self, self.currentItem?.id == item.id else { return }
            var reopened = item
            if let sameCopy { reopened.source = sameCopy }
            self.recovery.retryingItemID = item.id
            self.openItem(reopened, at: self.position, reason: nil)
        }
    }
}
