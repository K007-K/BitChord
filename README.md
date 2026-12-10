<div align="center">

<img src=".github/assets/icon.png" alt="BitChord app icon" width="112" height="112">

# BitChord iOS (iPhone & iPad)

**Native iOS client for [BitChord](https://github.com/kushagrasinghx/BitChord) (iPhone &amp; iPad), developed & maintained on iOS by [Karthik (K007-K)](https://github.com/K007-K).**<br>
Open-source YouTube Music client · Hi-Res Lossless add-ons · Home &amp; Lock Screen widgets · Google Drive backup · Automix · Listen Together.

<br>

[![Website](https://img.shields.io/badge/website-bitchord--ios.vercel.app-000000?style=for-the-badge&logo=vercel&logoColor=white)](https://bitchord-ios.vercel.app)
[![Discord](https://img.shields.io/badge/Discord-Join_Community-5865F2?style=for-the-badge&logo=discord&logoColor=white)](https://discord.gg/pDdKfrdHY6)
[![Release](https://img.shields.io/github/v/release/K007-K/BitChord?style=for-the-badge&label=release&color=2F81F7)](https://github.com/K007-K/BitChord/releases/latest)
[![License](https://img.shields.io/badge/license-GPL--3.0-E8743B?style=for-the-badge)](LICENSE)
[![Platforms](https://img.shields.io/badge/iOS_17+-F5263F?style=for-the-badge)](#download)

[![Swift](https://img.shields.io/badge/SwiftUI-F05138?logo=swift&logoColor=white)](App)
[![WidgetKit](https://img.shields.io/badge/WidgetKit-0071E3?logo=apple&logoColor=white)](App/BitChordWidget)
[![AppIntents](https://img.shields.io/badge/AppIntents-34C759?logo=apple&logoColor=white)](App/BitChord/Intents)

**[Website](https://bitchord-ios.vercel.app)** · **[Discord](https://discord.gg/pDdKfrdHY6)** · **[Download](#download)** · **[Features](#features)** · **[Install](#install)** · **[Build from source](#build-from-source)** · **[Contributing](#contributing)** · **[Disclaimer](#disclaimer--legal-notice)**

<br>

<img src=".github/assets/showcase.png" alt="BitChord on iPhone — Now Playing, Lyrics and Artist view" width="900">

<br>

</div>

> [!IMPORTANT]
> BitChord for iPhone is developed and maintained by [K007-K](https://github.com/K007-K), extending an initial base iOS port by [maanya145](https://github.com/maanya145/BitChord-iOS) derived from [BitChord](https://github.com/kushagrasinghx/BitChord) by [Kushagra Singh](https://github.com/kushagrasinghx). It is not affiliated with, endorsed by, or connected to YouTube or Google in any way. Use it at your own discretion.

## Download

<div align="center">

<a href="https://github.com/K007-K/BitChord/releases/latest"><img src="https://img.shields.io/badge/Download_IPA-v1.3.0-2F81F7?style=for-the-badge&logo=apple&logoColor=white" alt="Download IPA" height="52"></a>

<sub><b>iPhone &amp; iPad:</b> unsigned IPA for iOS 17 or later &nbsp;·&nbsp; Install via AltStore / SideStore (live widgets) or eSign &nbsp;·&nbsp; In-app updater included</sub>

</div>

The IPA is attached to the [latest release](https://github.com/K007-K/BitChord/releases/latest). Once installed, go to **Settings → Updates → Check for Updates** to download future versions directly from within the app — no Mac needed after the first install.

## Features

### Listening & Library
- **YouTube Music** home, explore, charts, search, and playback, with optional Google sign-in and multi-channel profile switching in Settings.
- **Offline Downloads** with background downloading, per-song progress, metadata/lyrics embedding, **Keep Liked Songs Downloaded**, and **Auto-Sync Playlists**.
- **Library & Queue Controls** — swipe-to-remove queue rows, multi-select actions with undo, drag-and-drop playlist reordering, in-playlist & library search, and a Song Info & Credits sheet.
- **Local & Network Playback** — import audio files from the Files app or stream directly from **SMB** and **WebDAV** network shares.

### Sound & Add-ons
- Separate streaming quality for **Wi-Fi and mobile data**, plus **Hi-Res Lossless** and **Dolby Atmos** playback.
- Optional **add-on sources** (available in [our Discord](https://discord.gg/pDdKfrdHY6)) for Hi-Res Lossless and Atmos streams, with YouTube Music as the fallback.
- **Parametric Equalizer**, loudness normalization, skip silence, crossfade (0–12 s), and stereo widening.
- Stats for nerds: codec, bitrate, sample rate, and signal pipeline inspection from the Now Playing screen.

### Automix
- **DJ-style transitions** that match tempo, align beats, and hand over smoothly between tracks.
- Beat analysis accelerated via Core ML on the Neural Engine, with built-in DSP fallback when no model is installed.

### Lyrics & Visuals
- Word/syllable-timed and line-synced lyrics across **12 providers**: **BiniLyrics**, **BetterLyrics**, **LyricsPlus**, **SimpMusic**, **Unison**, **LRCLIB**, **KuGou**, **Megalobiz**, **YouTube Captions**, **YouTube Music Lyrics**, and **Genius** fallback.
- Real-time lyrics translation, timing offset adjustment, **Best Part** highlight jumping, and shareable lyric image cards.
- Optional **Spotify Canvas** looping motion artwork in Now Playing.

### Widgets (Home Screen & Lock Screen)
- **Home Screen widgets** in four sizes (`2×2`, `4×2` Wide, `4×1` Pill, `4×4` Large) across **4 styles**: **Artwork · Glass · Vinyl · Minimal** — plus transparent wallpaper grid positioning in Edit Widget.
- **Lock Screen widgets** (**Inline**, **Circular**, **Rectangular**) across **5 styles**: **Glass Ring · Vinyl · Controls · Meter · Clean**.

### Made for iOS
- **SwiftUI** throughout, with a full Now Playing stage, landscape layout, and **CarPlay** support.
- **Lock Screen, Control Center, and Dynamic Island** Now Playing integration + customizable app icons.
- **Share extension** that opens YouTube / YouTube Music links directly in BitChord, plus **App Intents** for Siri and Shortcuts.
- **Google Drive & Offline Backup** for library, settings, and playback history backup/restore.
- **In-app updater:** **Settings → Updates → Check for Updates** downloads new IPA releases right inside BitChord.

### Together & Social
- **Listen Together:** host or join live listening parties synced with BitChord Android servers using a code, link, or QR code.
- **Replay:** listening statistics and stories by period with a shareable poster.
- **Discord Rich Presence** with in-app sign-in and optional audio quality specs on the status card.
- Offline-queued scrobbling to **Last.fm** and **ListenBrainz**.

## Install

### AltStore / SideStore (Recommended for live widgets)

1. Download the IPA from the [latest release](https://github.com/K007-K/BitChord/releases/latest).
2. Add and install it via AltStore or SideStore.
3. Home Screen &amp; Lock Screen widgets show **live now-playing data** because the App Group entitlement is preserved.

### eSign (Mac-free / free certificate)

1. Download the IPA from the [latest release](https://github.com/K007-K/BitChord/releases/latest).
2. Import into [eSign](https://esign.yyyue.xyz/) and install.
3. Open BitChord → **Settings → Updates → Check for Updates** for future updates.

> [!NOTE]
> Free eSign certificates strip the App Group entitlement, so Home &amp; Lock Screen widgets display a styled placeholder instead of live track data. Everything else in the app works fully.

## Build from Source

### Requirements

- macOS with **Xcode 16 or later** (CI builds &amp; tests with **Xcode 26** on `macos-26`).
- An Apple Developer account (free tier works for local builds and device installs).

### Steps

```sh
git clone https://github.com/K007-K/BitChord.git
cd BitChord
open BitChord.xcworkspace
```

Select the `BitChord` scheme, choose your device or simulator, and build (⌘B). Sign in with your Apple account in Xcode if prompted — a free account is enough.

> [!NOTE]
> The project uses a local ONNX Runtime stub so the build works without the upstream Swift package. No extra steps needed.

<details>
<summary><b>Build unsigned IPA (for eSign)</b></summary>

<br>

```sh
xcodebuild \
  -workspace BitChord.xcworkspace \
  -scheme BitChord \
  -configuration Release \
  -destination "generic/platform=iOS" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  build
```

Then wrap the `.app` in a `Payload/` folder and zip it as `.ipa`.

</details>

<details>
<summary><b>Optional Listen Together server</b></summary>

<br>

The app does not ship with a hosted Listen Together service. Enter a compatible server URL in **Settings → Listen Together**, or leave it blank to use the default community server.

</details>

<details>
<summary><b>Optional Automix models</b></summary>

<br>

Automix works without downloaded models using its built-in tempo and DSP fallbacks. When a Core ML beat model is present the Neural Engine accelerates the analysis pass. No model is bundled with the app.

</details>

## Contributing

Bug reports, ideas and pull requests are welcome in [Issues](https://github.com/K007-K/BitChord/issues) and [Pull requests](https://github.com/K007-K/BitChord/pulls). Please include your device, iOS version, and BitChord version (shown in **Settings → Updates**).

<div align="center">

**Developed & maintained by**

<a href="https://github.com/K007-K"><img src="https://github.com/K007-K.png" width="64" height="64" style="border-radius:50%" alt="K007-K"></a>

</div>

## Disclaimer & Legal Notice

BitChord is an independent, unofficial third-party music player and client. It is not affiliated with or endorsed by Google LLC, YouTube Music, or the providers of any configured sources.

- **No Media Hosting:** BitChord does not operate a hosted music catalog. It plays local libraries and accesses configured sources and third-party services; downloads are stored on the listener's device.
- **Fair Use & API Usage:** BitChord is created for personal, research, educational and fair-use purposes. It does not grant rights to music or other content. You are responsible for ensuring your use complies with applicable copyright law and the terms of the services and APIs you choose to access, including YouTube and YouTube Music.
- **No warranty and limitation of liability:** The software is provided without warranty and liability is limited as stated in Sections 15 and 16 of [`LICENSE`](LICENSE).
- **Copyleft:** GPLv3 allows redistribution, including for a fee, subject to its terms. Distributors of GPLv3-covered binaries must meet the corresponding-source and notice requirements.

## Credits and Licenses

Core iOS features, integrations, widgets, and releases Copyright © 2026 [K007-K](https://github.com/K007-K), licensed under GPLv3, extending an initial base iOS port by [maanya145](https://github.com/maanya145/BitChord-iOS) derived from [BitChord](https://github.com/kushagrasinghx/BitChord) (Copyright © Kushagra Singh and BitChord contributors, GPLv3).

YouTube stream extraction uses [InnerTubeX](https://github.com/MetrolistGroup/innertubex). Some analyzer code was ported from [Orchard](https://github.com/SFG5453/Orchard) by SFG545 through BitChord's Android implementation; those files retain their AGPLv3 terms. The upstream README credits [binimum/am-lyrics](https://github.com/binimum/am-lyrics) for the Apple-like lyrics animation; that credit is preserved here.

Third-party libraries: [AMSMB2](https://github.com/amosavian/AMSMB2) (LGPL-2.1) for SMB shares · [ONNX Runtime](https://github.com/microsoft/onnxruntime-swift-package-manager) (MIT) for Automix models · Beat This! (CPJKU) and Open-Unmix (Inria/SigSep) ML models. See [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) for the full list.

## License

The project is licensed under the **GNU General Public License v3.0 (GPLv3)**; see [`LICENSE`](LICENSE). Some files and bundled dependencies carry additional or separate terms. Read [`THIRD-PARTY-NOTICES.md`](THIRD-PARTY-NOTICES.md) and individual source headers before redistributing or modifying those components.

Binary releases: every GitHub release is built from its tagged commit, and that tag's source archive is the Corresponding Source (GPLv3 §6).
