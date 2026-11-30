import SwiftUI

/// The slide-out drawer from the canvas's `Menu` artboard: a 320pt
/// panel (narrower on small phones, see `panelWidth(forContainerWidth:)`)
/// with the profile header and the canvas's full row set.
///
/// The canvas draws unread badges on Opportunities and Messages. They're
/// left off here rather than hardcoded -- this is a live screen, and
/// nothing feeds those counts yet. `SCBottomNavBar`'s badge is plumbed
/// the same way.
struct MenuScreen: View {
    @Environment(AuthManager.self) private var authManager
    @Environment(ModeCoordinator.self) private var modeCoordinator

    var onClose: () -> Void
    var onSelectProfile: () -> Void
    var onSelectMessages: () -> Void
    var onSelect: (MenuCoordinator.Destination) -> Void
    var onSignOut: () -> Void

    /// The canvas's 320pt, narrowed on small phones so a strip of the
    /// dimmed backdrop always stays beside the panel to tap closed.
    nonisolated static func panelWidth(forContainerWidth containerWidth: CGFloat) -> CGFloat {
        let canvasWidth: CGFloat = 320
        let minimumTapStrip: CGFloat = 56
        let minimumWidth: CGFloat = 240
        return max(minimumWidth, min(canvasWidth, containerWidth - minimumTapStrip))
    }

    private var capabilities: Set<Capability> { authManager.currentCapabilities }
    private var isFilmer: Bool { capabilities.contains(.filmer) }
    private var isIndustry: Bool { capabilities.contains(.industry) }

    var body: some View {
        // The header stays pinned; everything under it scrolls, since a
        // filmer's full row set is taller than an SE or mini screen.
        VStack(alignment: .leading, spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let profile = authManager.currentProfile {
                        profileRow(profile)
                    }
                    modeSwitcher
                    rows
                }
                .padding(.bottom, 20)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .containerRelativeFrame(.horizontal) { length, _ in
            Self.panelWidth(forContainerWidth: length)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        // Only the fill runs under the status bar and home indicator; the
        // content keeps to the safe area, so the header clears a notch,
        // a Dynamic Island, or an SE's plain status bar alike.
        .background(SCColor.background.ignoresSafeArea())
        .overlay(alignment: .trailing) {
            SCColor.border.frame(width: 1).ignoresSafeArea()
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Main menu")
    }

    private var header: some View {
        HStack {
            Wordmark(size: 20)
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(SCColor.textPrimary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close menu")
        }
        .padding(.leading, 20)
        .padding(.trailing, 10)
        .padding(.top, 8)
        .padding(.bottom, 14)
        .overlay(alignment: .bottom) {
            SCColor.border.frame(height: 1)
        }
    }

    private func profileRow(_ profile: Profile) -> some View {
        HStack(spacing: 14) {
            Avatar(initial: profile.username, size: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(profile.username)
                    .font(SCFont.headingFixed(16))
                    .foregroundStyle(SCColor.textPrimary)
                Text(profile.handle)
                    .font(.system(size: 13))
                    .foregroundStyle(SCColor.textSecondary)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 22)
    }

    /// Absent entirely for a plain skater: with one mode available there is
    /// nothing to switch between, and an inert control reads as broken.
    @ViewBuilder
    private var modeSwitcher: some View {
        if modeCoordinator.isSwitcherVisible(given: capabilities) {
            VStack(alignment: .leading, spacing: 8) {
                Text("VIEWING AS").scSectionLabel()

                HStack(spacing: 8) {
                    ForEach(modeCoordinator.available(given: capabilities), id: \.self) { mode in
                        let isActive = mode == modeCoordinator.activeMode
                        Button {
                            modeCoordinator.select(mode, given: capabilities)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: mode.systemImage)
                                    .font(.system(size: 12, weight: .semibold))
                                Text(mode.label.uppercased())
                                    .font(SCFont.headingFixed(11))
                            }
                            .foregroundStyle(isActive ? SCColor.background : SCColor.textPrimary)
                            .padding(.horizontal, 12)
                            .frame(height: 34)
                            .background(isActive ? SCColor.accent : .clear)
                            .overlay(
                                Capsule().stroke(
                                    isActive ? SCColor.accent : SCColor.border,
                                    lineWidth: 1.5
                                )
                            )
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isActive ? [.isSelected, .isButton] : .isButton)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Viewing as")
        }
    }

    private var rows: some View {
        VStack(spacing: 0) {
            row(title: "My profile", systemImage: "person", action: onSelectProfile)
            row(title: "Bookmarks", systemImage: "bookmark") { onSelect(.bookmarks) }
            row(title: "Opportunities", systemImage: "briefcase") { onSelect(.opportunities) }
            row(title: "Messages", systemImage: "bubble.left", action: onSelectMessages)
            row(title: "Transactions", systemImage: "creditcard") { onSelect(.transactions) }
            row(title: "Request a filmer", systemImage: "video.badge.plus") { onSelect(.requestFilmer) }
            row(title: "My requests", systemImage: "list.bullet.rectangle") { onSelect(.myRequests) }
            // Booking, paying and getting paid all need it (IDVerifyScreen),
            // so the row stays until it's done, then goes for good.
            if !authManager.isVerifiedAdult {
                row(title: "Verify your ID", systemImage: "person.text.rectangle") { onSelect(.verifyID) }
            }

            // A live filmer has no use for the recruitment pitch, so the row
            // becomes their tools instead. This also gives EarningsScreen --
            // and through it PayoutsScreen -- its first real entry point.
            if isFilmer {
                row(
                    title: "Filmer tools",
                    systemImage: "slider.horizontal.3",
                    tint: SCColor.accent
                ) { onSelect(.filmerTools) }
                row(title: "Your filmer profile", systemImage: "person.crop.rectangle") {
                    onSelect(.filmerProfile)
                }
            } else {
                row(
                    title: "Earn with Spot Check",
                    systemImage: "dollarsign.circle",
                    tint: SCColor.accent
                ) { onSelect(.becomeFilmer) }
            }

            // The canvas shows both rows to everyone with "Filmers"/"Industry"
            // as decorative tags. Gating them is a product rule beyond what the
            // artboard draws -- the tag stays as a label for what the row is.
            if isFilmer {
                row(title: "Filming requests", systemImage: "safari", tag: "Filmers") {
                    onSelect(.filmingRequests)
                }
            }
            if isIndustry {
                row(title: "Scout skaters", systemImage: "magnifyingglass", tag: "Industry") {
                    onSelect(.scoutSkaters)
                }
            }
            row(title: "Notifications", systemImage: "bell") {}
            row(title: "Settings", systemImage: "gearshape") {}
            row(
                title: "Sign out",
                systemImage: "rectangle.portrait.and.arrow.right",
                tint: SCColor.danger,
                showsBottomDivider: true,
                action: onSignOut
            )
        }
        .padding(.horizontal, 20)
    }

    private func row(
        title: String,
        systemImage: String,
        tint: Color = SCColor.textPrimary,
        tag: String? = nil,
        showsBottomDivider: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: systemImage)
                    .font(.system(size: 17))
                    .frame(width: 20)
                    .foregroundStyle(tint == SCColor.textPrimary ? SCColor.textSecondary : tint)
                Text(title)
                    .font(SCFont.headingFixed(15))
                    .foregroundStyle(tint)
                Spacer(minLength: 8)
                if let tag {
                    SCTag(
                        text: tag,
                        foreground: SCColor.textSecondary,
                        background: SCColor.border,
                        size: 9.5
                    )
                }
            }
            .frame(height: 56)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) {
            SCColor.border.frame(height: 1)
        }
        .overlay(alignment: .bottom) {
            if showsBottomDivider {
                SCColor.border.frame(height: 1)
            }
        }
    }
}

#Preview {
    ZStack(alignment: .leading) {
        Color.black.opacity(0.6).ignoresSafeArea()
        MenuScreen(
            onClose: {},
            onSelectProfile: {},
            onSelectMessages: {},
            onSelect: { _ in },
            onSignOut: {}
        )
    }
    .environment(AuthManager())
    .environment(ModeCoordinator())
}
