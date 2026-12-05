// Account and profile switcher sheet featuring frosted glass account cards and squared glassmorphism action tiles.

import BitChordCore
import InnerTube
import SwiftUI
import UIKit

/// The account and profile selector opened from the top bar's avatar and from "Listen as" (ports
/// ui/components/AccountProfileSelector.kt and its host in MainActivity.kt).
struct ProfileSwitcher: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let identity = AccountIdentity(model.accounts)
        let reduceBlur = model.settings.reduceDynamicBlur || reduceTransparency
        let transparency = model.settings.glassTransparency
        AccountProfileSelector(
            accounts: identity.accounts,
            activeAccountId: identity.activeAccountId,
            activeProfileId: identity.activeProfileId,
            reduceDynamicBlur: reduceBlur,
            glassTransparency: transparency,
            onSelect: { account, profile in
                Haptics.shared.play(.select)
                Task {
                    await model.accounts.selectProfile(accountId: account.accountId, profileId: profile.profileId)
                }
                dismiss()
            },
            onAddAccount: {
                router.present(.googleSignIn)
            },
            onRemoveAccount: { account in
                Task {
                    await model.accounts.removeAccount(account.accountId)
                }
                dismiss()
            },
            onOpenSettings: { Self.openSettings(router) }
        )
        .presentationBackground {
            FrostedSheetBackdrop(reduceBlur: reduceBlur, transparency: transparency)
        }
        .presentationCornerRadius(28)
        .presentationDragIndicator(.visible)
    }
}

extension ProfileSwitcher {
    /// Closes the sheet and opens Settings, unless Settings is already on the navigation stack.
    static func openSettings(_ router: AppRouter) {
        router.dismissSheet()
        if !router.path(for: router.selectedTab).contains(.settings) {
            router.open(.settings)
        }
    }
}

/// The selector's content: frosted glass account cards and squared glassmorphism action tiles.
struct AccountProfileSelector: View {
    let accounts: [GoogleAccountSession]
    let activeAccountId: String?
    let activeProfileId: String?
    var reduceDynamicBlur: Bool = false
    var glassTransparency: Double = 0.65
    let onSelect: (GoogleAccountSession, YouTubeProfile) -> Void
    let onAddAccount: () -> Void
    let onRemoveAccount: (GoogleAccountSession) -> Void
    let onOpenSettings: () -> Void

    @State private var managing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header

                if !accounts.isEmpty {
                    VStack(spacing: 12) {
                        ForEach(accounts) { account in
                            accountCard(for: account)
                        }
                    }
                }

                actionTiles
                    .padding(.top, 4)
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 22)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            Text(L10n.switchAccount)
                .font(.title2.weight(.bold))
                .foregroundStyle(.primary)
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 0)

            if managing {
                Text(L10n.signOut)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.red)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.red.opacity(0.14), in: Capsule())
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }
        }
    }

    private func accountCard(for account: GoogleAccountSession) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(ProfileSelectorText.accountHeading(account))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 6)

            ForEach(Array(account.profiles.enumerated()), id: \.element.profileId) { index, profile in
                if index > 0 {
                    Divider()
                        .overlay(Color.primary.opacity(0.08))
                        .padding(.leading, 66)
                }
                let selected = account.accountId == activeAccountId && profile.profileId == activeProfileId
                ProfileRow(profile: profile, selected: selected, managing: managing) {
                    if managing {
                        onRemoveAccount(account)
                    } else {
                        onSelect(account, profile)
                    }
                }
            }
        }
        .background {
            GlassTileSurface(
                cornerRadius: 20,
                reduceBlur: reduceDynamicBlur,
                transparency: glassTransparency,
                isActive: false
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var actionTiles: some View {
        HStack(spacing: 12) {
            GlassActionTile(
                symbol: "plus",
                label: L10n.addAccount,
                tint: Color.accentColor,
                isActive: false,
                reduceBlur: reduceDynamicBlur,
                glassTransparency: glassTransparency,
                action: onAddAccount
            )
            .accessibilityIdentifier("profiles.addAccount")

            GlassActionTile(
                symbol: "person.2.badge.gearshape",
                label: L10n.manageAccounts,
                tint: managing ? .red : .primary,
                isActive: managing,
                reduceBlur: reduceDynamicBlur,
                glassTransparency: glassTransparency
            ) {
                Haptics.shared.play(.select)
                withAnimation(.smooth(duration: 0.22)) {
                    managing.toggle()
                }
            }
            .accessibilityIdentifier("profiles.manage")

            GlassActionTile(
                symbol: AppSymbol.settings,
                label: L10n.settings,
                tint: .primary,
                isActive: false,
                reduceBlur: reduceDynamicBlur,
                glassTransparency: glassTransparency,
                action: onOpenSettings
            )
            .accessibilityIdentifier("profiles.settings")
        }
    }
}

/// The selector's wording, apart from the view.
enum ProfileSelectorText {
    /// An account's heading: its email, else its name, else "Accounts".
    static func accountHeading(_ account: GoogleAccountSession) -> String {
        if !account.email.trimmingCharacters(in: .whitespaces).isEmpty { return account.email }
        if !account.name.trimmingCharacters(in: .whitespaces).isEmpty { return account.name }
        return L10n.accounts
    }

    /// A profile's second line: its handle, else whether it is the Personal or a Brand profile.
    static func profileSubtitle(_ profile: YouTubeProfile) -> String {
        if !profile.handle.trimmingCharacters(in: .whitespaces).isEmpty { return profile.handle }
        return profile.isBrandAccount ? L10n.brandAccount : L10n.personal
    }
}

/// Clear frosted backdrop for the modal sheet without UIKit's muddy dark-mode grey tint.
private struct FrostedSheetBackdrop: View {
    let reduceBlur: Bool
    let transparency: Double

    var body: some View {
        let t = min(max(transparency, 0.0), 1.0)
        let blurIntensity = 0.88 - (0.72 * t)
        let smokeOpacity = 0.72 - (0.60 * t)
        let sheenOpacity = 0.14 - (0.08 * t)
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        if reduceBlur {
            Color(.systemBackground)
        } else {
            ZStack {
                ScrubbedBlurView(style: .dark, intensity: blurIntensity)

                LinearGradient(
                    stops: [
                        .init(color: Color.white.opacity(sheenOpacity), location: 0),
                        .init(color: Color.white.opacity(sheenOpacity * 0.28), location: 0.28),
                        .init(color: Color.black.opacity(smokeOpacity), location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.28 + (0.08 * t)),
                            Color.white.opacity(0.08),
                            Color.white.opacity(0.14),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
            }
        }
    }
}

/// Real UIKit backdrop blur scrubbed to partial intensity so underlying album art shines through
/// cleanly without inheriting opaque dark-mode grey system material fill.
private struct ScrubbedBlurView: UIViewRepresentable {
    let style: UIBlurEffect.Style
    let intensity: CGFloat

    func makeUIView(context: Context) -> UIVisualEffectView {
        let view = UIVisualEffectView(effect: nil)
        let animator = UIViewPropertyAnimator(duration: 1, curve: .linear) {
            view.effect = UIBlurEffect(style: style)
        }
        animator.pausesOnCompletion = true
        animator.fractionComplete = intensity
        context.coordinator.animator = animator
        return view
    }

    func updateUIView(_ view: UIVisualEffectView, context: Context) {
        context.coordinator.animator?.fractionComplete = intensity
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    static func dismantleUIView(_ view: UIVisualEffectView, coordinator: Coordinator) {
        coordinator.animator?.stopAnimation(true)
        coordinator.animator = nil
    }

    final class Coordinator {
        var animator: UIViewPropertyAnimator?
    }
}

/// Sheer crystalline glassmorphism surface with top sheen and specular rim border.
private struct GlassTileSurface: View {
    let cornerRadius: CGFloat
    let reduceBlur: Bool
    var transparency: Double = 0.65
    let isActive: Bool
    var accent: Color = .red

    var body: some View {
        let t = min(max(transparency, 0.0), 1.0)
        let topSheen = 0.14 - (0.08 * t)
        let bottomSheen = 0.05 - (0.035 * t)
        let frostBacking = 0.42 * (1.0 - t)
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Group {
            if reduceBlur {
                shape.fill(Color(.secondarySystemGroupedBackground))
            } else if #available(iOS 26.0, *) {
                shape
                    .fill(
                        LinearGradient(
                            colors: isActive
                                ? [accent.opacity(0.18), accent.opacity(0.06)]
                                : [Color.black.opacity(frostBacking), Color.white.opacity(topSheen)],
                            startPoint: .bottom,
                            endPoint: .top
                        )
                    )
                    .glassEffect(
                        isActive
                            ? .clear.tint(accent.opacity(0.16)).interactive()
                            : .clear.interactive(),
                        in: shape
                    )
            } else {
                shape
                    .fill(
                        LinearGradient(
                            colors: isActive
                                ? [accent.opacity(0.20), accent.opacity(0.07)]
                                : [Color.white.opacity(topSheen), Color.white.opacity(bottomSheen)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
        }
        .overlay {
            shape.strokeBorder(
                LinearGradient(
                    colors: isActive
                        ? [accent.opacity(0.60), accent.opacity(0.18)]
                        : [Color.white.opacity(0.28 + (0.08 * t)), Color.white.opacity(0.06), Color.white.opacity(0.16)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 0.9
            )
        }
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
    }
}

/// One profile: photo, name, handle; a checkmark on the active one, or red "Sign out" while managing.
private struct ProfileRow: View {
    let profile: YouTubeProfile
    let selected: Bool
    let managing: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                AccountAvatar(url: profile.avatar, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(ProfileSelectorText.profileSubtitle(profile))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if selected && !managing {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                }
                if managing {
                    Text(L10n.signOut)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.red)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.red.opacity(0.14), in: Capsule())
                        .transition(.opacity.combined(with: .scale(scale: 0.94)))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(SelectorRowStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(managing ? L10n.signOut : (selected ? L10n.selectedAccount : L10n.switchAccount))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("profiles.row")
    }
}

/// Squared frosted glassmorphism tile used for Add account, Manage accounts, and Settings.
private struct GlassActionTile: View {
    let symbol: String
    let label: String
    let tint: Color
    let isActive: Bool
    let reduceBlur: Bool
    let glassTransparency: Double
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(isActive ? .red : tint)
                    .frame(width: 42, height: 42)
                    .background(
                        (isActive ? Color.red : tint).opacity(isActive ? 0.22 : 0.13),
                        in: Circle()
                    )
                    .overlay {
                        Circle().strokeBorder(.white.opacity(0.22), lineWidth: 0.8)
                    }
                    .accessibilityHidden(true)

                Text(label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.78)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 30, alignment: .top)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .aspectRatio(1, contentMode: .fit)
            .background {
                GlassTileSurface(
                    cornerRadius: 20,
                    reduceBlur: reduceBlur,
                    transparency: glassTransparency,
                    isActive: isActive
                )
            }
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(GlassTileButtonStyle())
    }
}

private struct GlassTileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1.0)
            .opacity(configuration.isPressed ? 0.86 : 1.0)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

private struct SelectorRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color(.systemFill).opacity(configuration.isPressed ? 0.65 : 0))
    }
}
