import CoreTransferable
import PhotosUI
import SwiftUI

/// The canvas's `PostClip` artboard, reached from the raised button in
/// `SCBottomNavBar`, now posting for real to the `clips` table and bucket.
///
/// The spot tag is a picked spot (Alex, 2026-11-29: never GPS), and a
/// public clip at a spot is what puts its credited filmer's tag on that
/// spot's details. A filmer posting is credited by default; a skater picks
/// who filmed it.
///
/// Departures from the artboard, each because the app can't yet keep the
/// promise it drew:
/// - The video comes from the photo library, not the vault (vault clips are
///   booking deliveries, which aren't postable yet).
/// - The monthly challenge toggle is gone: there is no challenge schema.
/// - "Only people you invite" is now "Only you and your filmer", which is
///   who the clips RLS lets see a private clip; there are no invites.
/// - "Unlicensed audio is muted on upload" is dropped: nothing mutes it.
/// - "Only verified members see spot tags" is now "signed-in members",
///   which is who the clips RLS lets read a public clip.
struct PostClipScreen: View {
    var onAddSpot: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @Environment(AuthManager.self) private var authManager

    @State private var draft: PostClipDraft?
    @State private var flow = PostClipFlow()
    @State private var videoItem: PhotosPickerItem?
    @State private var videoMessage: String?
    @State private var visibilityIndex = 0
    @State private var showsSpotPicker = false
    @State private var showsFilmerPicker = false

    var body: some View {
        VStack(spacing: 0) {
            SCNavHeader(
                title: "Post a clip",
                subtitle: "Ready in a few taps",
                onBack: { dismiss() }
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    captionRow
                    spotTagSection
                    visibilitySection
                    creditCard
                    SCNoteRow(text: "Music must be licensed or muted.")

                    Button("Or add a new spot instead", action: onAddSpot)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(SCColor.accent)
                        .padding(8)
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, SCMetric.screenPadding)
                .padding(.top, 18)
                .padding(.bottom, 24)
            }

            SCFooterBar {
                VStack(spacing: 10) {
                    if let message = flow.errorMessage {
                        Text(message)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(SCColor.danger)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Button(flow.isPosting ? "Posting…" : "Post") { post() }
                        .buttonStyle(.scPrimary(fontSize: 14.5))
                        .disabled(!(draft?.canPost ?? false) || flow.isPosting)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SCColor.background)
        .task { startDraftIfSignedIn() }
        .onChange(of: videoItem) { _, item in
            Task { await loadVideo(from: item) }
        }
        .onChange(of: visibilityIndex) { _, index in
            draft?.visibility = index == 0 ? .public : .private
        }
        .sheet(isPresented: $showsSpotPicker) {
            ClipSpotPicker { spot in
                draft?.spot = PostClipDraft.TaggedSpot(id: spot.id, name: spot.name)
            }
        }
        .sheet(isPresented: $showsFilmerPicker) {
            FilmerCreditPicker { filmer in draft?.creditedFilmer = filmer }
        }
    }

    // MARK: - Sections

    private var captionRow: some View {
        // Read here: PhotosPicker's label closure isn't main-actor isolated.
        let hasVideo = draft?.video != nil
        return HStack(alignment: .top, spacing: 12) {
            PhotosPicker(selection: $videoItem, matching: .videos) {
                ZStack {
                    SCMediaPlaceholder(showsPlayBadge: hasVideo)
                    if !hasVideo {
                        Text("+ VIDEO")
                            .font(SCFont.headingFixed(13))
                            .foregroundStyle(SCColor.textPrimary)
                    }
                }
                .aspectRatio(4.0 / 5.0, contentMode: .fit)
                .frame(width: 112)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(hasVideo ? "Change video" : "Choose a video")

            VStack(alignment: .leading, spacing: 6) {
                Text("CAPTION").scFieldLabel()
                SCTextArea(placeholder: "What did you land?", text: captionBinding, rows: 4)
                Text(videoMessage ?? (draft?.video == nil ? "Choose a video from your library" : "Video ready"))
                    .font(.system(size: 12))
                    .foregroundStyle(videoMessage == nil ? SCColor.textSecondary : SCColor.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var spotTagSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("SPOT TAG (OPTIONAL)").scSectionLabel()

            if let spot = draft?.spot {
                HStack(spacing: 10) {
                    SCPinGlyph(height: 13)
                    Text(spot.name)
                        .font(SCFont.headingFixed(14))
                        .foregroundStyle(SCColor.textPrimary)
                    Spacer()
                    Button {
                        draft?.spot = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(SCColor.textSecondary)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove spot tag")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .scCard(cornerRadius: SCRadius.cardSmall)
            } else {
                dashedButton("Tag a spot", systemImage: "mappin.and.ellipse") { showsSpotPicker = true }
            }

            SCNoteRow(
                text: "Spot tags show to signed-in members. We strip GPS and location data from every upload.",
                systemImage: "lock.fill",
                iconColor: SCColor.success
            )
        }
    }

    private var visibilitySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("WHO CAN SEE IT").scSectionLabel()
            SCSegmentedTray(
                options: [
                    .init(label: "Public", caption: "Members can watch"),
                    .init(label: "Private", caption: "Only you and your filmer")
                ],
                selection: $visibilityIndex
            )
        }
    }

    private var creditCard: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Filmer credit")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(SCColor.textPrimary)
                Text("Links viewers to book them")
                    .font(.system(size: 12.5))
                    .foregroundStyle(SCColor.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let filmer = draft?.creditedFilmer {
                HStack(spacing: 6) {
                    Avatar(
                        initial: filmer.name,
                        size: 22,
                        backgroundColor: SCColor.border,
                        foregroundColor: SCColor.textPrimary
                    )
                    Text(filmer.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(SCColor.textPrimary)
                        .lineLimit(1)
                    Button {
                        draft?.creditedFilmer = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(SCColor.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove filmer credit")
                }
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(SCColor.border)
                .clipShape(Capsule())
            } else {
                Button("Add filmer") { showsFilmerPicker = true }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(SCColor.accent)
            }
        }
        .padding(16)
        .scCard(cornerRadius: SCRadius.cardSmall)
    }

    private func dashedButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                Text(title)
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(SCColor.textPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .frame(height: 48)
            .overlay(
                RoundedRectangle(cornerRadius: SCRadius.cardSmall)
                    .stroke(SCColor.border, style: StrokeStyle(lineWidth: 1.5, dash: [5]))
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Actions

    private var captionBinding: Binding<String> {
        Binding(get: { draft?.caption ?? "" }, set: { draft?.caption = $0 })
    }

    private func startDraftIfSignedIn() {
        guard draft == nil, case .signedIn(let userID) = authManager.state else { return }
        let profile = authManager.currentProfile
        let fullName = [profile?.firstName, profile?.lastName]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        draft = PostClipDraft(
            posterID: userID,
            posterIsFilmer: authManager.currentCapabilities.contains(.filmer),
            posterName: fullName.isEmpty ? (profile?.username ?? "You") : fullName,
            posterAvatarURL: profile?.avatarURL
        )
    }

    private func loadVideo(from item: PhotosPickerItem?) async {
        videoMessage = nil
        guard let item else { return }
        do {
            guard let movie = try await item.loadTransferable(type: PickedMovie.self) else { return }
            guard let format = ClipVideoFormat(fileExtension: movie.url.pathExtension) else {
                videoMessage = "Post a .mov or .mp4 video."
                return
            }
            draft?.video = ClipVideo(fileURL: movie.url, format: format)
        } catch {
            videoMessage = PostClipFlow.unreadableVideoMessage
        }
    }

    private func post() {
        guard let draft else { return }
        Task {
            if await flow.post(draft) {
                if let picked = draft.video?.fileURL { try? FileManager.default.removeItem(at: picked) }
                dismiss()
            }
        }
    }
}

/// A video picked from the photo library, copied somewhere the app can read
/// it after the picker lets go of its own copy.
private struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(received.file.pathExtension)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}

#Preview {
    PostClipScreen()
        .environment(AuthManager())
}
