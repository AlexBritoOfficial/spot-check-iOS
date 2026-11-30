import AVKit
import SwiftUI

/// Signed URLs for videos in the private `clips` bucket. Reads follow the
/// clip row's visibility (`can_read_clip_video`), so a URL is only issued
/// for a clip the viewer may watch.
enum ClipVideoStorage {
    private static let bucket = "clips"

    static func signedURL(path: String, expiresIn: Int = 3600) async throws -> URL {
        try await SupabaseClientProvider.shared.storage.from(bucket).createSignedURL(path: path, expiresIn: expiresIn)
    }
}

/// A clip's first frame, with a play badge. Falls back to the plain media
/// placeholder while loading or if the video can't be read.
struct ClipThumbnail: View {
    let videoPath: String
    var aspectRatio: CGFloat = 16.0 / 10.0

    @State private var frame: UIImage?

    var body: some View {
        ZStack {
            if let frame {
                Image(uiImage: frame)
                    .resizable()
                    .scaledToFill()
                    .overlay {
                        Image(systemName: "play.fill")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                            .shadow(radius: 4)
                    }
            } else {
                SCMediaPlaceholder(showsPlayBadge: true)
            }
        }
        .aspectRatio(aspectRatio, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: SCRadius.cardSmall))
        .task(id: videoPath) { frame = await Self.firstFrame(of: videoPath) }
    }

    /// Nonisolated: the generator and its CGImage stay off the main actor,
    /// and only the finished UIImage comes back.
    private nonisolated static func firstFrame(of path: String) async -> UIImage? {
        guard let url = try? await ClipVideoStorage.signedURL(path: path) else { return nil }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 480, height: 480)
        guard let (image, _) = try? await generator.image(at: .zero) else { return nil }
        return UIImage(cgImage: image)
    }
}

/// Plays a clip full screen.
struct ClipPlayerScreen: View {
    let videoPath: String
    let title: String

    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let player {
                    VideoPlayer(player: player).onAppear { player.play() }
                } else if failed {
                    Text("This clip can't be played right now.")
                        .foregroundStyle(.white)
                } else {
                    ProgressView().tint(.white)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
        }
        .task {
            if let url = try? await ClipVideoStorage.signedURL(path: videoPath) {
                player = AVPlayer(url: url)
            } else {
                failed = true
            }
        }
        .onDisappear { player?.pause() }
    }
}
