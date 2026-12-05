// Shared constants and dynamic App Group resolution across the app and extensions (including AltStore/SideStore ALTAppGroups).

import Foundation

/// Code compiled into the app, the widget extension and the Share Extension.
enum SharedConstants {
    /// Default Xcode / TrollStore App Group identifier.
    static let defaultAppGroup = "group.com.music.bitchord"

    /// Containing host `.app` bundle (resolves two levels up from `.appex` extensions).
    static var hostAppBundle: Bundle {
        let main = Bundle.main
        guard main.bundleURL.pathExtension == "appex" else { return main }
        let appURL = main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
        return Bundle(url: appURL) ?? main
    }

    /// Candidate App Group IDs in priority order, checking AltStore/SideStore `ALTAppGroups` first.
    static var candidateAppGroups: [String] {
        var candidates: [String] = []
        for bundle in [Bundle.main, hostAppBundle] {
            if let altGroups = bundle.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] {
                for group in altGroups where !group.isEmpty && !candidates.contains(group) {
                    candidates.append(group)
                }
            }
        }
        if !candidates.contains(defaultAppGroup) {
            candidates.append(defaultAppGroup)
        }
        return candidates
    }

    /// Active App Group shared by the app and its extensions (the now-playing snapshot, the share inbox).
    /// Resolves `ALTAppGroups` dynamically for AltStore/SideStore sideloads, falling back to `defaultAppGroup`.
    static let appGroup: String = resolveAppGroup()

    /// True when the active App Group container and shared UserDefaults are accessible at runtime.
    static var isAppGroupAvailable: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) != nil &&
        UserDefaults(suiteName: appGroup) != nil
    }

    private static func resolveAppGroup() -> String {
        for group in candidateAppGroups {
            if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil {
                return group
            }
        }
        return candidateAppGroups.first ?? defaultAppGroup
    }

    /// The app's own URL scheme (`CFBundleURLSchemes` in BitChord-Info.plist).
    static let urlScheme = "bitchord"

    /// Opens the full player: the widget's tap target (Android's `PlayerDeepLink.EXTRA_OPEN_PLAYER`).
    static let openPlayerURL = URL(string: "bitchord://player")!

    /// Opens the native Audio Output sheet (AirPods, AirPlay, speaker, pipeline) from widget buttons.
    static let audioOutputURL = URL(string: "bitchord://audio-output")!

    /// The class the app registers under this Objective-C name to serve the widget's buttons and
    /// Siri. Looked up at run time because the widget and Share Extension are compiled from the same
    /// Shared sources but don't contain it (see ``SystemIntentBridge``).
    static let intentHandlerClassName = "BitChordSystemIntentHandler"
}
