import AVFoundation
import Foundation

@MainActor
final class ExportCoordinator: ObservableObject {
    @Published var isExporting = false
    @Published var exportedURL: URL?
    @Published var message: String?

    func export(project: LyricalProject, audioURL: URL, takeURL: (Take) -> URL) async {
        isExporting = true
        defer { isExporting = false }

        do {
            let composition = AVMutableComposition()
            guard let videoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
                  let takeAudioTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
            else { throw ExportError.couldNotCreateComposition }

            var cursor = CMTime.zero
            var didSetVideoTransform = false

            for segment in project.activeSegments {
                guard let starredID = segment.starredTakeID,
                      let take = segment.takes.first(where: { $0.id == starredID })
                else { continue }

                let asset = AVURLAsset(url: takeURL(take))
                guard let sourceVideo = try await asset.loadTracks(withMediaType: .video).first else { continue }
                let fullSegment = project.sourceSegment(for: segment).map(project.timelineSegment) ?? segment
                let range = try await sourceRange(for: take, segment: segment, fullSegment: fullSegment, asset: asset)
                let sourceStart = CMTime(seconds: range.start, preferredTimescale: 600)
                let sourceDuration = CMTime(seconds: range.duration, preferredTimescale: 600)
                let sourceRange = CMTimeRange(start: sourceStart, duration: sourceDuration)
                try videoTrack.insertTimeRange(sourceRange, of: sourceVideo, at: cursor)
                if didSetVideoTransform == false {
                    videoTrack.preferredTransform = try await sourceVideo.load(.preferredTransform)
                    didSetVideoTransform = true
                }

                if let sourceAudio = try await asset.loadTracks(withMediaType: .audio).first {
                    try takeAudioTrack.insertTimeRange(sourceRange, of: sourceAudio, at: cursor)
                }

                cursor = cursor + sourceRange.duration
            }

            guard didSetVideoTransform else {
                throw ExportError.noStarredTakes
            }

            let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent("Lyrical-\(UUID().uuidString).mp4")
            guard let exportSession = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
                throw ExportError.couldNotCreateExporter
            }
            exportSession.outputURL = outputURL
            exportSession.outputFileType = .mp4
            exportSession.shouldOptimizeForNetworkUse = true

            await exportSession.export()
            if let error = exportSession.error {
                throw error
            }
            exportedURL = outputURL
            message = "Export ready."
        } catch {
            message = error.localizedDescription
        }
    }

    func exportUncut(project: LyricalProject, takeURL: (Take) -> URL) async {
        isExporting = true
        defer { isExporting = false }

        do {
            let sources = project.activeSegments.compactMap { segment -> URL? in
                guard let starredID = segment.starredTakeID,
                      let take = segment.takes.first(where: { $0.id == starredID })
                else { return nil }
                return takeURL(take)
            }
            guard sources.isEmpty == false else {
                throw ExportError.noStarredTakes
            }

            let outputURL = try await exportFullAssets(sources, outputPrefix: "Lyrical-Uncut")
            exportedURL = outputURL
            message = "Uncut export ready."
        } catch {
            message = error.localizedDescription
        }
    }

    func export(segment: LyricSegment, takeURL: (Take) -> URL) async {
        guard let starredID = segment.starredTakeID,
              let take = segment.takes.first(where: { $0.id == starredID })
        else {
            message = "Star a take before exporting this clip."
            return
        }

        isExporting = true
        defer { isExporting = false }

        do {
            let composition = AVMutableComposition()
            guard let videoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
                  let takeAudioTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
            else { throw ExportError.couldNotCreateComposition }

            let asset = AVURLAsset(url: takeURL(take))
            guard let sourceVideo = try await asset.loadTracks(withMediaType: .video).first else {
                throw ExportError.couldNotCreateComposition
            }

            let range = try await sourceRange(for: take, segment: segment, fullSegment: segment, asset: asset)
            let sourceStart = CMTime(seconds: range.start, preferredTimescale: 600)
            let sourceDuration = CMTime(seconds: range.duration, preferredTimescale: 600)
            let sourceRange = CMTimeRange(start: sourceStart, duration: sourceDuration)
            try videoTrack.insertTimeRange(sourceRange, of: sourceVideo, at: .zero)
            videoTrack.preferredTransform = try await sourceVideo.load(.preferredTransform)

            if let sourceAudio = try await asset.loadTracks(withMediaType: .audio).first {
                try takeAudioTrack.insertTimeRange(sourceRange, of: sourceAudio, at: .zero)
            }

            let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent("Lyrical-Clip-\(UUID().uuidString).mp4")
            guard let exportSession = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
                throw ExportError.couldNotCreateExporter
            }
            exportSession.outputURL = outputURL
            exportSession.outputFileType = .mp4
            exportSession.shouldOptimizeForNetworkUse = true

            await exportSession.export()
            if let error = exportSession.error {
                throw error
            }
            exportedURL = outputURL
            message = "Clip export ready."
        } catch {
            message = error.localizedDescription
        }
    }

    func exportUncut(segment: LyricSegment, takeURL: (Take) -> URL) async {
        guard let starredID = segment.starredTakeID,
              let take = segment.takes.first(where: { $0.id == starredID })
        else {
            message = "Star a take before exporting this clip."
            return
        }

        isExporting = true
        defer { isExporting = false }

        do {
            let outputURL = try await exportFullAssets([takeURL(take)], outputPrefix: "Lyrical-Clip-Uncut")
            exportedURL = outputURL
            message = "Uncut clip export ready."
        } catch {
            message = error.localizedDescription
        }
    }

    private func sourceRange(for take: Take, segment: LyricSegment, fullSegment: LyricSegment, asset: AVURLAsset) async throws -> (start: TimeInterval, duration: TimeInterval) {
        let start = Self.sourceStart(for: take, segment: segment, fullSegment: fullSegment)
        let assetDuration = try await asset.load(.duration).seconds
        let availableDuration = max(0, assetDuration - start)
        guard availableDuration >= segment.duration else {
            throw ExportError.takeTooShort
        }
        return (start, segment.duration)
    }

    private static func sourceStart(for take: Take, segment: LyricSegment, fullSegment: LyricSegment) -> TimeInterval {
        let recordedSongStart = take.songStartTime ?? fullSegment.startTime
        let offsetInsideTake = max(0, segment.startTime - recordedSongStart)
        return take.sourceStartTime + offsetInsideTake
    }

    private func exportFullAssets(_ urls: [URL], outputPrefix: String) async throws -> URL {
        let composition = AVMutableComposition()
        guard let videoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let audioTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { throw ExportError.couldNotCreateComposition }

        var cursor = CMTime.zero
        var didSetVideoTransform = false

        for url in urls {
            let asset = AVURLAsset(url: url)
            let duration = try await asset.load(.duration)
            guard duration.seconds.isFinite, duration > .zero,
                  let sourceVideo = try await asset.loadTracks(withMediaType: .video).first
            else { continue }

            let range = CMTimeRange(start: .zero, duration: duration)
            try videoTrack.insertTimeRange(range, of: sourceVideo, at: cursor)
            if didSetVideoTransform == false {
                videoTrack.preferredTransform = try await sourceVideo.load(.preferredTransform)
                didSetVideoTransform = true
            }
            if let sourceAudio = try await asset.loadTracks(withMediaType: .audio).first {
                try audioTrack.insertTimeRange(range, of: sourceAudio, at: cursor)
            }

            cursor = cursor + duration
        }

        guard didSetVideoTransform else {
            throw ExportError.noStarredTakes
        }

        let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(outputPrefix)-\(UUID().uuidString).mp4")
        guard let exportSession = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw ExportError.couldNotCreateExporter
        }
        exportSession.outputURL = outputURL
        exportSession.outputFileType = .mp4
        exportSession.shouldOptimizeForNetworkUse = true

        await exportSession.export()
        if let error = exportSession.error {
            throw error
        }
        return outputURL
    }
}

enum ExportError: LocalizedError {
    case couldNotCreateComposition
    case couldNotCreateExporter
    case takeTooShort
    case noStarredTakes

    var errorDescription: String? {
        switch self {
        case .couldNotCreateComposition: "Unable to create the final video timeline."
        case .couldNotCreateExporter: "Unable to create the final video exporter."
        case .takeTooShort: "This take is shorter than the lyric segment. Re-record it with enough lead-in and lead-out."
        case .noStarredTakes: "Star at least one take before exporting."
        }
    }
}
