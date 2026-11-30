import SwiftUI

/// The canvas's `ProProfile` artboard -- a filmer's public profile.
///
/// A skater sees it before booking that filmer (Alex, 2026-11-29), so
/// "Request a session" opens booking with the request named for them. The
/// filmer sees their own profile with "Edit profile" in its place, to change
/// their name, city, photo, gear, styles and rates.
///
/// WORKS AT lists the spots where the filmer is credited on public clips
/// (`filmer_spots`), and PORTFOLIO the clips they chose to feature.
struct ProProfileScreen: View {
    let filmerID: UUID

    @Environment(\.dismiss) private var dismiss
    @Environment(AuthManager.self) private var authManager
    @State private var store = FilmerProfileStore()
    @State private var workStore = FilmerWorkStore()
    @State private var playingClip: FilmerPortfolioClip?
    @State private var requestedFilmer: FilmBookingScreen.RequestedFilmer?
    @State private var isEditing = false

    private var viewerID: UUID? {
        if case .signedIn(let id) = authManager.state { id } else { nil }
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            switch store.state {
            case .loading:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .notAFilmer:
                unavailable("This person isn't filming on Spot Check.")
            case .failed(let message):
                unavailable(message)
            case .loaded(let filmer):
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        identity(filmer)
                        serviceSection(filmer)
                        worksAtSection
                        portfolioSection
                    }
                    .padding(.horizontal, SCMetric.screenPadding)
                    .padding(.bottom, 24)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SCColor.background)
        .task(id: filmerID) {
            async let profile: Void = store.load(filmerID: filmerID)
            async let work: Void = workStore.load(filmerID: filmerID)
            _ = await (profile, work)
        }
        .sheet(item: $playingClip) { clip in
            ClipPlayerScreen(videoPath: clip.videoPath, title: clip.title)
        }
        .sheet(item: $requestedFilmer) { filmer in
            FilmBookingScreen(requestedFilmer: filmer)
        }
        .sheet(isPresented: $isEditing) {
            if case .loaded(let filmer) = store.state {
                EditFilmerProfileScreen(store: store, workStore: workStore, filmer: filmer) {
                    Task { await authManager.refreshProfile() }
                }
            }
        }
    }

    private var loadedFilmer: FilmerPublicProfile? {
        if case .loaded(let filmer) = store.state { filmer } else { nil }
    }

    private func unavailable(_ message: String) -> some View {
        Text(message)
            .font(.system(size: 14))
            .foregroundStyle(SCColor.textSecondary)
            .multilineTextAlignment(.center)
            .padding(SCMetric.screenPadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var header: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(SCColor.textPrimary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")

            Spacer()

            // Messaging from a profile is still unwired, as on the canvas;
            // it has no use on your own profile at all.
            if let loadedFilmer, loadedFilmer.id != viewerID {
                Button {} label: {
                    Image(systemName: "bubble.left")
                        .font(.system(size: 19))
                        .foregroundStyle(SCColor.textPrimary)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Message \(loadedFilmer.displayName)")
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, SCMetric.headerTop(52))
    }

    private func identity(_ filmer: FilmerPublicProfile) -> some View {
        HStack(spacing: 16) {
            ProfilePhoto(
                avatarURL: filmer.profile.avatarURL,
                initial: filmer.initial,
                size: 80
            )

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(filmer.displayName)
                        .font(SCFont.heading(22))
                        .foregroundStyle(SCColor.textPrimary)
                    SCTag(text: "Filmer")
                }
                Text(filmer.subtitle)
                    .font(.system(size: 13.5))
                    .foregroundStyle(SCColor.textSecondary)

                if filmer.isBackgroundChecked {
                    backgroundCheckedBadge
                }
            }
        }
    }

    private var backgroundCheckedBadge: some View {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark.shield")
                        .font(.system(size: 11, weight: .semibold))
                    Text("Background checked")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(SCColor.success)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(SCColor.success.opacity(0.12))
                .clipShape(Capsule())
    }

    private func serviceSection(_ filmer: FilmerPublicProfile) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("FILMING & PHOTOS").scSectionLabel()

            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Filming & photos")
                            .font(SCFont.headingFixed(16))
                            .foregroundStyle(SCColor.textPrimary)
                        Text("Street sessions, park drop-ins and full edits")
                            .font(.system(size: 13))
                            .foregroundStyle(SCColor.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 5) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .bold))
                            Text("Pro gear & portfolio verified")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(SCColor.success)
                        .padding(.top, 4)

                        FlowChips(spacing: 6) {
                            ForEach(filmer.details.styles, id: \.self) { tag in
                                outlinedTag(tag, color: SCColor.accent)
                            }
                        }
                        .padding(.top, 6)

                        FlowChips(spacing: 6) {
                            ForEach(filmer.details.gear, id: \.self) { tag in
                                outlinedTag(tag, color: SCColor.textPrimary)
                            }
                        }
                    }

                    if let startingPrice = filmer.startingPriceText {
                        Text(startingPrice)
                            .font(SCFont.headingFixed(14))
                            .foregroundStyle(SCColor.accent)
                            .fixedSize()
                    }
                }

                primaryButton(filmer)
            }
            .padding(16)
            .scCard()
        }
    }

    @ViewBuilder
    private func primaryButton(_ filmer: FilmerPublicProfile) -> some View {
        switch filmer.primaryAction(viewerID: viewerID) {
        case .requestSession(let requested):
            Button("Request a session") { requestedFilmer = requested }
                .buttonStyle(.scPrimary(fontSize: 14))
                .frame(height: 46)
        case .editProfile:
            Button("Edit profile") { isEditing = true }
                .buttonStyle(.scSecondary(fontSize: 14))
                .frame(height: 46)
        case .notTakingRequests:
            Button("Not taking requests right now") {}
                .buttonStyle(.scPrimary(fontSize: 14))
                .frame(height: 46)
                .disabled(true)
        }
    }

    private var worksAtSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("WORKS AT").scSectionLabel()
            if workStore.worksAt.isEmpty {
                emptySectionNote("Spots show here once public clips are tagged at them.")
            } else {
                FlowChips(spacing: 8) {
                    ForEach(workStore.worksAt) { spot in
                        HStack(spacing: 6) {
                            SCPinGlyph(height: 14)
                            Text(spot.name)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(SCColor.textPrimary)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .overlay(Capsule().stroke(SCColor.border, lineWidth: 1.5))
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private var portfolioSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("PORTFOLIO").scSectionLabel()
            if workStore.portfolio.isEmpty {
                emptySectionNote(
                    loadedFilmer?.id == viewerID
                        ? "Choose clips to feature from Edit profile."
                        : "No featured clips yet."
                )
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 12) {
                    ForEach(workStore.portfolio) { clip in
                        Button {
                            playingClip = clip
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                ClipThumbnail(videoPath: clip.videoPath)
                                Text(clip.title)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(SCColor.textPrimary)
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Play \(clip.title)")
                    }
                }
            }
        }
    }

    private func emptySectionNote(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(SCColor.textSecondary)
    }

    private func outlinedTag(_ text: String, color: Color) -> some View {
        Text(text.uppercased())
            .font(SCFont.headingFixed(9.5))
            .foregroundStyle(color)
            .padding(.horizontal, 9)
            .frame(height: 26)
            .overlay(Capsule().stroke(color == SCColor.accent ? SCColor.accent : SCColor.border, lineWidth: 1.5))
    }
}

#Preview {
    ProProfileScreen(filmerID: UUID())
        .environment(AuthManager())
}
