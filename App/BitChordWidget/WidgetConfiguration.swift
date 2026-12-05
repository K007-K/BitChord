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

    static let matchAppID = "match_app"
    static let matchApp = WidgetStyleEntity(id: matchAppID, style: nil)

    var id: String
    var style: WidgetStyle?

    var displayRepresentation: DisplayRepresentation {
        guard let style else {
            return DisplayRepresentation(title: "Match App Setting", subtitle: "Follows Settings → Widgets")
        }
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

    init(id: String, style: WidgetStyle?) {
        self.id = id
        self.style = style
    }

    init(_ style: WidgetStyle) {
        self.id = style.rawValue
        self.style = style
    }
}

struct WidgetStyleQuery: EntityQuery {
    private static var allEntities: [WidgetStyleEntity] {
        [.matchApp] + WidgetStyle.allCases.map { WidgetStyleEntity($0) }
    }

    func entities(for identifiers: [String]) async throws -> [WidgetStyleEntity] {
        Self.allEntities.filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [WidgetStyleEntity] {
        Self.allEntities
    }

    func defaultResult() async -> WidgetStyleEntity? {
        .matchApp
    }
}

/// The configurable intent stored with every home-screen BitChord widget.
struct WidgetStyleIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Style"
    static var description: IntentDescription = IntentDescription("Choose the visual style of the widget.")

    @Parameter(title: "Style")
    var widgetStyle: WidgetStyleEntity?

    /// Resolves to explicit Edit Widget override if set, otherwise follows live Settings → Widgets choice.
    var resolvedStyle: WidgetStyle { widgetStyle?.style ?? WidgetStyle.loadPreferred() }
}

// MARK: - Lock Screen Style Entity

/// AppEntity wrapper for Lock Screen widget variants.
struct LockWidgetStyleEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Lock Screen Style")
    }

    static var defaultQuery = LockWidgetStyleQuery()

    static let matchAppID = "match_app"
    static let matchApp = LockWidgetStyleEntity(id: matchAppID, style: nil)

    var id: String
    var style: LockWidgetStyle?

    var displayRepresentation: DisplayRepresentation {
        guard let style else {
            return DisplayRepresentation(title: "Match App Setting", subtitle: "Follows Settings → Widgets")
        }
        switch style {
        case .classic:
            return DisplayRepresentation(title: "Glass Ring", subtitle: "Progress bar with clean toggle")
        case .vinyl:
            return DisplayRepresentation(title: "Vinyl & Controls", subtitle: "Vinyl disc & full skip buttons")
        }
    }

    init(id: String, style: LockWidgetStyle?) {
        self.id = id
        self.style = style
    }

    init(_ style: LockWidgetStyle) {
        self.id = style.rawValue
        self.style = style
    }
}

struct LockWidgetStyleQuery: EntityQuery {
    private static var allEntities: [LockWidgetStyleEntity] {
        [.matchApp] + LockWidgetStyle.allCases.map { LockWidgetStyleEntity($0) }
    }

    func entities(for identifiers: [String]) async throws -> [LockWidgetStyleEntity] {
        Self.allEntities.filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [LockWidgetStyleEntity] {
        Self.allEntities
    }

    func defaultResult() async -> LockWidgetStyleEntity? {
        .matchApp
    }
}

/// Configurable intent for Lock Screen BitChord widgets.
struct LockWidgetStyleIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Lock Screen Style"
    static var description: IntentDescription = IntentDescription("Choose the Lock Screen widget layout.")

    @Parameter(title: "Style")
    var lockStyle: LockWidgetStyleEntity?

    var resolvedStyle: LockWidgetStyle { lockStyle?.style ?? LockWidgetStyle.loadPreferred() }
}
