// Shared widget style enums for Home Screen and Lock Screen widgets, compiled into both the app and extension.

import Foundation

/// The visual style a user can pick for any home-screen BitChord widget.
enum WidgetStyle: String, CaseIterable, Codable, Sendable {
    /// Full-bleed album art with smooth blurred scrim (or blurred cover backdrop for Pill).
    case artwork
    /// Translucent album-tinted Liquid Glass card with BitChord badge and progress timeline.
    case glass
    /// Matte vinyl turntable & album sleeve aesthetic with spinning-style grooves and tonearm.
    case vinyl
    /// Deep OLED black minimal card with crimson BitChord accents and capsule controls.
    case minimal

    var displayName: String {
        switch self {
        case .artwork: return "Artwork"
        case .glass: return "Glass"
        case .vinyl: return "Vinyl"
        case .minimal: return "Minimal"
        }
    }
}

/// Visual variant for Lock Screen widgets.
enum LockWidgetStyle: String, CaseIterable, Codable, Sendable {
    /// Native frosted ring/card with album thumbnail and progress track.
    case classic
    /// Vinyl disc / transport controls focus.
    case vinyl

    var displayName: String {
        switch self {
        case .classic: return "Glass Ring"
        case .vinyl: return "Vinyl & Controls"
        }
    }
}
