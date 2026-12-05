// AppIntents and entities for customizing Home Screen and Lock Screen BitChord widget styles.

import AppIntents
import WidgetKit

// MARK: - Home Screen Style Entity

/// AppEntity wrapper so `WidgetStyle` appears natively in Edit Widget.
struct WidgetStyleEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Widget Style")
    }

    static var defaultQuery = WidgetStyleQuery()

    var id: String
    var style: WidgetStyle

    var displayRepresentation: DisplayRepresentation {
        switch style {
        case .artwork:
            return DisplayRepresentation(title: "Artwork", subtitle: "Full-bleed cover with smooth scrim")
        case .glass:
            return DisplayRepresentation(title: "Liquid Glass", subtitle: "Album-tinted frost with progress bar")
        case .vinyl:
            return DisplayRepresentation(title: "Vinyl", subtitle: "Turntable platter & album sleeve")
        case .minimal:
            return DisplayRepresentation(title: "Minimal", subtitle: "OLED dark card with capsule controls")
        }
    }

    init(_ style: WidgetStyle) {
        self.id = style.rawValue
        self.style = style
    }
}

struct WidgetStyleQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [WidgetStyleEntity] {
        WidgetStyle.allCases
            .filter { identifiers.contains($0.rawValue) }
            .map { WidgetStyleEntity($0) }
    }

    func suggestedEntities() async throws -> [WidgetStyleEntity] {
        WidgetStyle.allCases.map { WidgetStyleEntity($0) }
    }

    func defaultResult() async -> WidgetStyleEntity? {
        WidgetStyleEntity(.artwork)
    }
}

/// The configurable intent stored with every home-screen BitChord widget.
struct WidgetStyleIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Style"
    static var description: IntentDescription = IntentDescription("Choose the visual style of the widget.")

    @Parameter(title: "Style")
    var style: WidgetStyleEntity?

    /// Resolved style with a safe fallback.
    var resolvedStyle: WidgetStyle { style?.style ?? .artwork }
}

// MARK: - Lock Screen Style Entity

/// AppEntity wrapper for Lock Screen widget variants.
struct LockWidgetStyleEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Lock Screen Style")
    }

    static var defaultQuery = LockWidgetStyleQuery()

    var id: String
    var style: LockWidgetStyle

    var displayRepresentation: DisplayRepresentation {
        switch style {
        case .classic:
            return DisplayRepresentation(title: "Glass Ring", subtitle: "Progress bar with clean toggle")
        case .vinyl:
            return DisplayRepresentation(title: "Vinyl & Controls", subtitle: "Vinyl disc & full skip buttons")
        }
    }

    init(_ style: LockWidgetStyle) {
        self.id = style.rawValue
        self.style = style
    }
}

struct LockWidgetStyleQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [LockWidgetStyleEntity] {
        LockWidgetStyle.allCases
            .filter { identifiers.contains($0.rawValue) }
            .map { LockWidgetStyleEntity($0) }
    }

    func suggestedEntities() async throws -> [LockWidgetStyleEntity] {
        LockWidgetStyle.allCases.map { LockWidgetStyleEntity($0) }
    }

    func defaultResult() async -> LockWidgetStyleEntity? {
        LockWidgetStyleEntity(.classic)
    }
}

/// Configurable intent for Lock Screen BitChord widgets.
struct LockWidgetStyleIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Lock Screen Style"
    static var description: IntentDescription = IntentDescription("Choose the Lock Screen widget layout.")

    @Parameter(title: "Style")
    var style: LockWidgetStyleEntity?

    var resolvedStyle: LockWidgetStyle { style?.style ?? .classic }
}
