import AVFoundation

/// Makes good on Post Clip's "We strip GPS and location data from every
/// upload": re-exports the video, without re-encoding it, through
/// AVFoundation's sharing filter, which drops location and other personal
/// metadata.
enum ClipMetadataStripper {
    enum StripError: Error {
        case cannotExport
    }

    /// Writes the copy to the temporary directory and returns it in the same
    /// container format, so its file type still matches the bucket's.
    static func strippedCopy(of video: ClipVideo) async throws -> ClipVideo {
        let asset = AVURLAsset(url: video.fileURL)
        guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
            throw StripError.cannotExport
        }
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(video.format.fileExtension)
        export.outputURL = output
        export.outputFileType = fileType(for: video.format)
        // Drops location and other personal metadata.
        export.metadataItemFilter = .forSharing()
        // The asset's own file-level metadata is carried over unless it is
        // replaced, and the sharing filter doesn't reach it on passthrough.
        export.metadata = []

        await export.export()
        guard export.status == .completed else {
            throw export.error ?? StripError.cannotExport
        }
        return ClipVideo(fileURL: output, format: video.format)
    }

    private static func fileType(for format: ClipVideoFormat) -> AVFileType {
        switch format {
        case .quickTime: .mov
        case .mp4: .mp4
        case .m4v: .m4v
        }
    }
}
