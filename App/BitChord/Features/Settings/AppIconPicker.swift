import OSLog
import SwiftUI
import UIKit

// Ports AppIcon.kt and the "App icon" row of ui/screens/SettingsSheet.kt (Advanced group).
//
// iOS keeps its existing Icon Composer names, with Liquid Glass as the primary icon.
// The other designs use Android v1.11.1 launcher layers inside the system mask.

/// The home-screen icon choices, in Android's order. The raw value is the icon's file name.
enum AppIconChoice: String, CaseIterable, Identifiable {
    case `default` = "AppIcon"
    case android = "AppIconAndroid"
    case monochrome = "AppIconMonochrome"
    case glassDark = "AppIconGlassDark"
    case glassClear = "AppIconGlassClear"
    case glassClearDark = "AppIconGlassClearDark"

    case samsungGlass = "AppIconSamsungGlass"
    case samsungGlassDark = "AppIconSamsungGlassDark"
    case samsungGlassClear = "AppIconSamsungGlassClear"
    case samsungGlassClearDark = "AppIconSamsungGlassClearDark"
    case pixelGlass = "AppIconPixelGlass"
    case pixelGlassDark = "AppIconPixelGlassDark"
    case pixelGlassClear = "AppIconPixelGlassClear"
    case pixelGlassClearDark = "AppIconPixelGlassClearDark"
    case neonSilver = "AppIconNeonSilver"
    case neonCyan = "AppIconNeonCyan"
    case neonViolet = "AppIconNeonViolet"
    case samsungNeonSilver = "AppIconSamsungNeonSilver"
    case samsungNeonCyan = "AppIconSamsungNeonCyan"
    case samsungNeonViolet = "AppIconSamsungNeonViolet"
    case pixelNeonSilver = "AppIconPixelNeonSilver"
    case pixelNeonCyan = "AppIconPixelNeonCyan"
    case pixelNeonViolet = "AppIconPixelNeonViolet"

    var id: Self { self }

    /// What `setAlternateIconName` takes: nil puts the primary icon back.
    var alternateName: String? { self == .default ? nil : rawValue }

    /// The tile image, rendered in light and dark into the asset catalog: an app icon can't be
    /// loaded as an image at run time.
    var preview: String { rawValue + "Preview" }

    var label: String {
        switch self {
        case .default: L10n.appIconDefault
        case .android: "Android Default"
        case .samsungGlass: "Samsung Glass"
        case .samsungGlassDark: "Samsung Glass Dark"
        case .samsungGlassClear: "Samsung Glass Clear"
        case .samsungGlassClearDark: "Samsung Glass Clear Dark"
        case .pixelGlass: "Pixel Glass"
        case .pixelGlassDark: "Pixel Glass Dark"
        case .pixelGlassClear: "Pixel Glass Clear"
        case .pixelGlassClearDark: "Pixel Glass Clear Dark"
        case .neonSilver: "Neon Silver"
        case .neonCyan: "Neon Cyan"
        case .neonViolet: "Neon Violet"
        case .samsungNeonSilver: "Samsung Neon Silver"
        case .samsungNeonCyan: "Samsung Neon Cyan"
        case .samsungNeonViolet: "Samsung Neon Violet"
        case .pixelNeonSilver: "Pixel Neon Silver"
        case .pixelNeonCyan: "Pixel Neon Cyan"
        case .pixelNeonViolet: "Pixel Neon Violet"
        case .monochrome: L10n.appIconMonochrome
        case .glassDark: L10n.appIconLiquidGlassDark
        case .glassClear: L10n.appIconLiquidGlassClear
        case .glassClearDark: L10n.appIconLiquidGlassClearDark
        }
    }

    /// The choice for the icon the system shows. A name this build doesn't know, from a build
    /// that had another icon, reads as the default, which is also what the system falls back to.
    init(alternateName: String?) {
        self = alternateName.flatMap(Self.init(rawValue:)) ?? .default
    }
}

/// The "App icon" row: its title, and under it a sideways strip of tiles with the chosen one's
/// name in bold and the accent colour (Android's 68 dp tile with its label under it).
struct AppIconPickerRow: View {
    @State private var changing = false
    @State private var selected = AppIconChoice(alternateName: UIApplication.shared.alternateIconName)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingsRow(symbol: "square.grid.2x2", title: L10n.appIcon)
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(AppIconChoice.allCases) { tile($0).id($0) }
                    }
                }
                .scrollIndicators(.hidden)
                .onAppear { proxy.scrollTo(selected, anchor: .center) }
            }
        }
        .padding(.bottom, 6)
    }

    private func tile(_ choice: AppIconChoice) -> some View {
        let isSelected = choice == selected
        return Button {
            choose(choice)
        } label: {
            VStack(spacing: 6) {
                Image(choice.preview)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 68, height: 68)
                    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                Text(choice.label)
                    .font(.caption)
                    .fontWeight(isSelected ? .bold : .regular)
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: 84)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(choice.label)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    /// Serialize requests and reflect the system choice even if a change fails.
    private func choose(_ choice: AppIconChoice) {
        guard !changing, choice != selected else { return }
        changing = true
        selected = choice
        Task {
            defer {
                selected = AppIconChoice(alternateName: UIApplication.shared.alternateIconName)
                changing = false
            }
            do {
                try await UIApplication.shared.setAlternateIconName(choice.alternateName)
            } catch {
                Logger().error("Could not change app icon: \(error.localizedDescription)")
            }
        }
    }
}
