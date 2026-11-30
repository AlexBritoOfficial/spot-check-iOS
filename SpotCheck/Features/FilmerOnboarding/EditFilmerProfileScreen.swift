import PhotosUI
import SwiftUI

/// A filmer editing their own public profile: photo, name, city, gear,
/// styles, rates and portfolio clips (Alex, 2026-11-29). Not on the canvas, so it borrows
/// FilmerQualify's chips and the app's standard fields.
///
/// Rates here are hourly and park drop-in only. "Full edit" stays "quote on
/// request" and the availability grid stays out until their formats are
/// settled.
struct EditFilmerProfileScreen: View {
    let store: FilmerProfileStore
    let workStore: FilmerWorkStore
    let filmer: FilmerPublicProfile
    var onSaved: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @State private var draft: FilmerProfileEditDraft
    @State private var portfolioSelection: PortfolioSelection
    @State private var photoItem: PhotosPickerItem?
    @State private var pendingPhoto: UIImage?
    @State private var isSavingPortfolio = false

    init(
        store: FilmerProfileStore,
        workStore: FilmerWorkStore,
        filmer: FilmerPublicProfile,
        onSaved: @escaping () -> Void = {}
    ) {
        self.store = store
        self.workStore = workStore
        self.filmer = filmer
        self.onSaved = onSaved
        _draft = State(initialValue: FilmerProfileEditDraft(profile: filmer))
        _portfolioSelection = State(initialValue: PortfolioSelection(saved: workStore.portfolio.map(\.clipID)))
    }

    private var isBusy: Bool { store.isSaving || isSavingPortfolio }

    var body: some View {
        VStack(spacing: 0) {
            SCNavHeader(title: "Edit profile", subtitle: "What skaters see before they book") {
                Button("Cancel") { dismiss() }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(SCColor.textSecondary)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    photoSection
                    basicsSection
                    chipSection(title: "GEAR & RIG", options: draft.gearOptions, selection: $draft.gear)
                    chipSection(title: "FILMING STYLE", options: draft.styleOptions, selection: $draft.styles)
                    ratesSection
                    portfolioSection
                }
                .padding(.horizontal, SCMetric.screenPadding)
                .padding(.vertical, 20)
            }

            SCFooterBar {
                VStack(spacing: 10) {
                    if let message = store.saveErrorMessage ?? workStore.portfolioErrorMessage {
                        Text(message)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(SCColor.danger)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Button(isBusy ? "Saving…" : "Save") { save() }
                        .buttonStyle(.scPrimary(fontSize: 15))
                        .frame(height: 50)
                        .disabled(isBusy)
                }
            }
        }
        .background(SCColor.background)
        .onAppear { store.clearSaveError() }
        .task { await workStore.loadCreditedClips(filmerID: filmer.id) }
        .onChange(of: photoItem) { _, item in
            Task { pendingPhoto = await Self.image(from: item) }
        }
    }

    private var photoSection: some View {
        HStack(spacing: 16) {
            ProfilePhoto(
                avatarURL: filmer.profile.avatarURL,
                initial: filmer.initial,
                size: 72,
                pendingImage: pendingPhoto
            )
            PhotosPicker(selection: $photoItem, matching: .images) {
                Text("CHANGE PHOTO")
                    .font(SCFont.headingFixed(12))
                    .foregroundStyle(SCColor.textPrimary)
                    .padding(.horizontal, 14)
                    .frame(height: 38)
                    .overlay(Capsule().stroke(SCColor.border, lineWidth: 1.5))
            }
            .buttonStyle(.plain)
        }
    }

    private var basicsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SCTextField(label: "FIRST NAME", placeholder: "First name", text: $draft.firstName, contentType: .givenName)
            SCTextField(label: "LAST NAME", placeholder: "Last name", text: $draft.lastName, contentType: .familyName)
            SCTextField(label: "CITY", placeholder: "Where you film", text: $draft.homeCity, contentType: .addressCity)
        }
    }

    private var ratesSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("RATES").scSectionLabel()
            SCTextField(label: "HOURLY (STREET)", placeholder: "60", text: $draft.hourlyRateText, keyboard: .decimalPad)
            SCTextField(
                label: "PARK DROP-IN (OPTIONAL)",
                placeholder: "40",
                text: $draft.parkDropInText,
                keyboard: .decimalPad
            )
            Text("In dollars. Full edits stay quote on request.")
                .font(.system(size: 12.5))
                .foregroundStyle(SCColor.textSecondary)
        }
    }

    private func chipSection(title: String, options: [String], selection: Binding<Set<String>>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).scSectionLabel()
            FlowChips(spacing: 8) {
                ForEach(options, id: \.self) { option in
                    chip(option, in: selection)
                }
            }
        }
    }

    private func chip(_ label: String, in selection: Binding<Set<String>>) -> some View {
        let isActive = selection.wrappedValue.contains(label)
        return Button {
            if isActive {
                selection.wrappedValue.remove(label)
            } else {
                selection.wrappedValue.insert(label)
            }
        } label: {
            Text(label.uppercased())
                .font(SCFont.headingFixed(11.5))
                .foregroundStyle(isActive ? SCColor.background : SCColor.textPrimary)
                .padding(.horizontal, 14)
                .frame(height: 40)
                .background(isActive ? SCColor.accent : .clear)
                .overlay(Capsule().stroke(isActive ? SCColor.accent : SCColor.border, lineWidth: 1.5))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isActive ? [.isSelected, .isButton] : .isButton)
    }

    /// Public clips the filmer is credited on, theirs or a skater's. Tapping
    /// one adds it to the end of the portfolio, or takes it out.
    private var portfolioSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("PORTFOLIO").scSectionLabel()
            if workStore.creditedClips.isEmpty {
                Text("Public clips you're credited on show here to feature.")
                    .font(.system(size: 13))
                    .foregroundStyle(SCColor.textSecondary)
            } else {
                Text("Tap clips in the order you want them shown.")
                    .font(.system(size: 13))
                    .foregroundStyle(SCColor.textSecondary)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 12) {
                    ForEach(workStore.creditedClips) { clip in
                        portfolioChoice(clip)
                    }
                }
            }
        }
    }

    private func portfolioChoice(_ clip: CreditedClip) -> some View {
        let number = portfolioSelection.displayNumber(of: clip.id)
        let title = clip.caption.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } ?? "Untitled clip"
        return Button {
            portfolioSelection.toggle(clip.id)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ClipThumbnail(videoPath: clip.videoPath)
                    .overlay(alignment: .topTrailing) {
                        Text(number.map(String.init) ?? "")
                            .font(SCFont.headingFixed(12))
                            .foregroundStyle(SCColor.background)
                            .frame(width: 26, height: 26)
                            .background(number == nil ? Color.black.opacity(0.35) : SCColor.accent)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(.white, lineWidth: 1.5))
                            .padding(6)
                    }
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(SCColor.textPrimary)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(number.map { "Featured, number \($0)" } ?? "Not featured")
    }

    /// The profile first, then the portfolio: each has its own error, and a
    /// failed portfolio leaves the saved one in place (FilmerWorkStore).
    private func save() {
        let jpeg = pendingPhoto.flatMap(Self.avatarJPEG)
        Task {
            guard await store.save(draft, filmerID: filmer.id, avatarJPEG: jpeg) else { return }
            isSavingPortfolio = true
            let portfolioSaved = await workStore.savePortfolio(portfolioSelection, filmerID: filmer.id)
            isSavingPortfolio = false
            guard portfolioSaved else { return }
            onSaved()
            dismiss()
        }
    }

    private static func image(from item: PhotosPickerItem?) async -> UIImage? {
        guard let data = try? await item?.loadTransferable(type: Data.self) else { return nil }
        return UIImage(data: data)
    }

    /// Avatars show at 80pt at most, so a 512px square-ish JPEG is plenty,
    /// and it keeps a photo library original from being uploaded whole.
    private static func avatarJPEG(_ image: UIImage) -> Data? {
        let longestSide: CGFloat = 512
        let scale = min(1, longestSide / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let resized = UIGraphicsImageRenderer(size: size).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: 0.8)
    }
}
