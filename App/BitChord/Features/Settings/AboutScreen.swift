// About and developer details screen showing version info, maintainer links, credits, and onboarding replay.

import BitChordCore
import SwiftUI

/// Settings sub-screen displaying developer details, upstream credits, links, and welcome guide replay.
struct AboutScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(\.openURL) private var openURL

    @State private var onboardingPresented = false
    @State private var pendingSignIn = false

    private var appBuild: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }

    var body: some View {
        List {
            Section {
                headerCard
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 12, leading: 0, bottom: 8, trailing: 0))
            }

            SettingsGroup(header: "Developer & Links") {
                SettingsRow(
                    symbol: "tag",
                    title: "Version",
                    subtitle: "Installed BitChord build",
                    value: "v\(SettingsBackup.appVersion) (\(appBuild))"
                )
                linkRow(
                    symbol: "person.crop.circle.fill",
                    title: "Developer",
                    subtitle: "K Karthik (K007-K)",
                    urlString: "https://github.com/K007-K"
                )
                linkRow(
                    symbol: "chevron.left.forwardslash.chevron.right",
                    title: "GitHub Repository",
                    subtitle: "K007-K/BitChord",
                    urlString: "https://github.com/K007-K/BitChord"
                )
                linkRow(
                    symbol: "globe",
                    title: "Website",
                    subtitle: "k007-k.github.io/BitChord",
                    urlString: "https://k007-k.github.io/BitChord/"
                )
                linkRow(
                    symbol: "bubble.left.and.bubble.right.fill",
                    title: "Discord",
                    subtitle: "Join community & support chat",
                    urlString: "https://discord.gg/pDdKfrdHY6"
                )
            }

            SettingsGroup(header: "Credits & Upstream") {
                linkRow(
                    symbol: "iphone",
                    title: "iOS Foundation",
                    subtitle: "maanya145/BitChord-iOS",
                    urlString: "https://github.com/maanya145/BitChord-iOS"
                )
                linkRow(
                    symbol: "music.note.list",
                    title: "Original Android App",
                    subtitle: "kushagrasinghx/BitChord",
                    urlString: "https://github.com/kushagrasinghx/BitChord"
                )
            }

            SettingsGroup(header: "Welcome Guide") {
                SettingsRow(
                    symbol: "sparkles",
                    title: "Replay Welcome Onboarding",
                    subtitle: "Walk through highlights, Listen Together name, and account sign-in"
                ) {
                    onboardingPresented = true
                }
            }
        }
        .settingsGroupList()
        .collectionsListBottomInset()
        .navigationTitle("About & Developer")
        .navigationBarTitleDisplayMode(.large)
        .fullScreenCover(
            isPresented: $onboardingPresented,
            onDismiss: {
                if pendingSignIn {
                    pendingSignIn = false
                    router.present(.googleSignIn)
                }
            }
        ) {
            OnboardingScreen {
                pendingSignIn = true
            }
        }
    }

    private var headerCard: some View {
        VStack(spacing: 10) {
            Image("bch-logo")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: 52, height: 36)
                .foregroundStyle(.white)
                .padding(18)
                .background(
                    LinearGradient(
                        colors: [
                            Color(red: 0.98, green: 0.36, blue: 0.45),
                            Color(red: 0.98, green: 0.14, blue: 0.23),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    in: RoundedRectangle(cornerRadius: 24, style: .continuous)
                )
                .shadow(color: .red.opacity(0.28), radius: 14, y: 6)
                .accessibilityHidden(true)

            Text("BitChord")
                .font(.title2.weight(.bold))

            Text("Maintained by K Karthik (K007-K)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func linkRow(symbol: String, title: String, subtitle: String, urlString: String) -> some View {
        SettingsRow(symbol: symbol, title: title, subtitle: subtitle) {
            if let url = URL(string: urlString) {
                openURL(url)
            }
        }
    }
}
