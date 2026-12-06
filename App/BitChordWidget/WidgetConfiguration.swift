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

/// Per-widget override in Edit Widget for which Home Screen grid slot a transparent idle widget occupies.
struct WidgetIdlePositionEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Transparent Position")
    }

    static var defaultQuery = WidgetIdlePositionQuery()

    static let matchApp = WidgetIdlePositionEntity(id: "match_app", row: nil, column: nil, title: "Match App Setting", subtitle: "Follows Settings → Widgets")

    var id: String
    var row: WidgetWallpaperRow?
    var column: WidgetWallpaperColumn?
    var title: String
    var subtitle: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(subtitle)")
    }
}

struct WidgetIdlePositionQuery: EntityQuery {
    private static let presets: [WidgetIdlePositionEntity] = [
        .matchApp,
        WidgetIdlePositionEntity(id: "top_left", row: .top, column: .left, title: "Top / Top Left", subtitle: "Upper Home Screen row"),
        WidgetIdlePositionEntity(id: "top_right", row: .top, column: .right, title: "Top Right (2×2)", subtitle: "Upper right 2×2 slot"),
        WidgetIdlePositionEntity(id: "middle_left", row: .middle, column: .left, title: "Middle / Middle Left", subtitle: "Middle Home Screen row"),
        WidgetIdlePositionEntity(id: "middle_right", row: .middle, column: .right, title: "Middle Right (2×2)", subtitle: "Middle right 2×2 slot"),
        WidgetIdlePositionEntity(id: "bottom_left", row: .bottom, column: .left, title: "Bottom / Bottom Left", subtitle: "Lower Home Screen row"),
        WidgetIdlePositionEntity(id: "bottom_right", row: .bottom, column: .right, title: "Bottom Right (2×2)", subtitle: "Lower right 2×2 slot"),
    ]

    func entities(for identifiers: [String]) async throws -> [WidgetIdlePositionEntity] {
        Self.presets.filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [WidgetIdlePositionEntity] {
        Self.presets
    }

    func defaultResult() async -> WidgetIdlePositionEntity? {
        .matchApp
    }
}

/// The configurable intent stored with every home-screen BitChord widget.
struct WidgetStyleIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Style"
    static var description: IntentDescription = IntentDescription("Choose the visual style and idle wallpaper slot of the widget.")

    @Parameter(title: "Style")
    var widgetStyle: WidgetStyleEntity?

    @Parameter(title: "Transparent Position")
    var idlePosition: WidgetIdlePositionEntity?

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
            return DisplayRepresentation(title: "Glass Ring", subtitle: "Album art with live progress & play toggle")
        case .vinyl:
            return DisplayRepresentation(title: "Vinyl", subtitle: "Vinyl disc & skip/play controls")
        case .deck:
            return DisplayRepresentation(title: "Controls", subtitle: "Compact header with 4-button transport & Like")
        case .waveform:
            return DisplayRepresentation(title: "Meter", subtitle: "Live telemetry, ticking timer & bold progress")
        case .minimal:
            return DisplayRepresentation(title: "Clean", subtitle: "Full-width track & artist typography")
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
