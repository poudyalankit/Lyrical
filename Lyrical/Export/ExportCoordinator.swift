import Combine
import AVFoundation
import Foundation

@MainActor
final class ExportCoordinator: ObservableObject {
    @Published var isExporting = false
    @Published var exportedURL: URL?
    @Published var message: String?

    func export(project: LyricalProject, takeURL: (Take) -> URL) async {
        await render(project.activeSegments, project: project, trimmed: true, takeURL: takeURL)
    }

    func exportUncut(project: LyricalProject, takeURL: (Take) -> URL) async {
        await render(project.activeSegments, project: project, trimmed: false, takeURL: takeURL)
    }

    func export(segment: LyricSegment, takeURL: (Take) -> URL) async {
        await render([segment], trimmed: true, takeURL: takeURL)
    }

    func exportUncut(segment: LyricSegment, takeURL: (Take) -> URL) async {
        await render([segment], trimmed: false, takeURL: takeURL)
    }

    private func render(_ segments: [LyricSegment], project: LyricalProject? = nil,
                        trimmed: Bool, takeURL: (Take) -> URL) async {
        guard !isExporting else { return }
        isExporting = true
        defer { isExporting = false }

        do {
            let composition = AVMutableComposition()
            guard let video = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
                  let audio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
            else { throw ExportError.couldNotCreateComposition }

            var cursor = CMTime.zero
            for segment in segments {
                guard let take = segment.starredTake else { continue }
                let asset = AVURLAsset(url: takeURL(take))
                guard let source = try await asset.loadTracks(withMediaType: .video).first else {
                    throw ExportError.couldNotCreateComposition
                }
                let range: CMTimeRange
                if trimmed {
                    let full = project?.sourceSegment(for: segment) ?? segment
                    let cut = try await sourceRange(for: take, segment: segment, fullSegment: full, asset: asset)
                    range = CMTimeRange(start: CMTime(seconds: cut.start, preferredTimescale: 600),
                                        duration: CMTime(seconds: cut.duration, preferredTimescale: 600))
                } else {
                    range = CMTimeRange(start: .zero, duration: try await asset.load(.duration))
                }
                if cursor == .zero {
                    video.preferredTransform = try await source.load(.preferredTransform)
                }
                try video.insertTimeRange(range, of: source, at: cursor)
                if let recorded = try await asset.loadTracks(withMediaType: .audio).first {
                    try audio.insertTimeRange(range, of: recorded, at: cursor)
                }
                cursor = cursor + range.duration
            }
            guard cursor > .zero else { throw ExportError.noStarredTakes }

            let prefix = project == nil ? "Lyrical-Clip" : "Lyrical"
            let name = prefix + (trimmed ? "-" : "-Uncut-") + UUID().uuidString + ".mp4"
            let output = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
                throw ExportError.couldNotCreateExporter
            }
            session.shouldOptimizeForNetworkUse = true
            try await session.writeMedia(to: output, as: .mp4)
            exportedURL = output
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
