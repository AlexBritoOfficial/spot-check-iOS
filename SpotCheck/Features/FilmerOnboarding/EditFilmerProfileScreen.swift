import PhotosUI
import SwiftUI

/// A filmer editing their own public profile: photo, name, city, gear,
/// styles and rates (Alex, 2026-11-29). Not on the canvas, so it borrows
/// FilmerQualify's chips and the app's standard fields.
///
/// Rates here are hourly and park drop-in only. "Full edit" stays "quote on
/// request" and the availability grid stays out until their formats are
/// settled.
struct EditFilmerProfileScreen: View {
    let store: FilmerProfileStore
    let filmer: FilmerPublicProfile
    var onSaved: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @State private var draft: FilmerProfileEditDraft
    @State private var photoItem: PhotosPickerItem?
    @State private var pendingPhoto: UIImage?

    init(store: FilmerProfileStore, filmer: FilmerPublicProfile, onSaved: @escaping () -> Void = {}) {
        self.store = store
        self.filmer = filmer
        self.onSaved = onSaved
        _draft = State(initialValue: FilmerProfileEditDraft(profile: filmer))
    }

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
                }
                .padding(.horizontal, SCMetric.screenPadding)
                .padding(.vertical, 20)
            }

            SCFooterBar {
                VStack(spacing: 10) {
                    if let message = store.saveErrorMessage {
                        Text(message)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(SCColor.danger)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Button(store.isSaving ? "Saving…" : "Save") { save() }
                        .buttonStyle(.scPrimary(fontSize: 15))
                        .frame(height: 50)
                        .disabled(store.isSaving)
                }
            }
        }
        .background(SCColor.background)
        .onAppear { store.clearSaveError() }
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

    private func save() {
        let jpeg = pendingPhoto.flatMap(Self.avatarJPEG)
        Task {
            if await store.save(draft, filmerID: filmer.id, avatarJPEG: jpeg) {
                onSaved()
                dismiss()
            }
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
