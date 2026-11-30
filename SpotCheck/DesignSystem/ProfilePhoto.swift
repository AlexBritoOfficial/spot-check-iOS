import SwiftUI

/// A profile's own photo when it has one, otherwise the initial-letter
/// `Avatar`. `avatarURL` is whatever `profiles.avatar_url` holds: a path in
/// the public `avatars` bucket, or an external picture URL.
struct ProfilePhoto: View {
    let avatarURL: String?
    let initial: String
    var size: CGFloat = 56
    /// A photo picked in an edit form but not saved yet.
    var pendingImage: UIImage?

    var body: some View {
        if let pendingImage {
            photo(Image(uiImage: pendingImage))
        } else if let url = AvatarStorage.resolvedURL(from: avatarURL) {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    photo(image)
                } else {
                    fallback
                }
            }
        } else {
            fallback
        }
    }

    private func photo(_ image: Image) -> some View {
        image
            .resizable()
            .scaledToFill()
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay(Circle().stroke(SCColor.accent, lineWidth: max(2, size * 0.03)))
            .accessibilityHidden(true)
    }

    private var fallback: some View {
        Avatar(
            initial: initial,
            size: size,
            ringColor: SCColor.accent,
            backgroundColor: SCColor.border,
            foregroundColor: SCColor.textPrimary
        )
    }
}
