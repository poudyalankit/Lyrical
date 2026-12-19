import AVFoundation

struct DraftPart {
    var url: URL
    var trimStart: TimeInterval
}

@MainActor
enum DraftMerger {
    static func merge(_ parts: [DraftPart], in takesDirectory: URL) async throws -> URL {
        let composition = AVMutableComposition()
        guard let videoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let audioTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { throw RecordingError.couldNotMergeDraft }

        var cursor = CMTime.zero
        var didSetVideoTransform = false
        for part in parts {
            let asset = AVURLAsset(url: part.url)
            let duration = try await asset.load(.duration)
            let trimStart = min(max(0, part.trimStart), max(0, duration.seconds - 0.05))
            let start = CMTime(seconds: trimStart, preferredTimescale: 600)
            let range = CMTimeRange(start: start, duration: duration - start)
            if let video = try await asset.loadTracks(withMediaType: .video).first {
                try videoTrack.insertTimeRange(range, of: video, at: cursor)
                if didSetVideoTransform == false {
                    videoTrack.preferredTransform = try await video.load(.preferredTransform)
                    didSetVideoTransform = true
                }
            }
            if let audio = try await asset.loadTracks(withMediaType: .audio).first {
                try audioTrack.insertTimeRange(range, of: audio, at: cursor)
            }
            cursor = cursor + range.duration
        }

        let output = takesDirectory.appendingPathComponent("\(UUID().uuidString).mov")
        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw RecordingError.couldNotMergeDraft
        }
        try await exporter.writeMedia(to: output, as: .mov)

        for part in parts {
            try? FileManager.default.removeItem(at: part.url)
        }
        return output
    }
}
