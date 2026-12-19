import AVFoundation
import Foundation

/// Exercise the real exporter without a camera, a microphone, or personal media.
@main
struct ExportChecks {
    static func makeTake(in directory: URL) async throws -> URL {
        let videoURL = directory.appendingPathComponent("frames.mov")
        let writer = try AVAssetWriter(outputURL: videoURL, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 160, AVVideoHeightKey: 160
        ])
        let frames = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 160, kCVPixelBufferHeightKey as String: 160
        ])
        writer.add(input)
        precondition(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        for i in 0..<60 {
            while !input.isReadyForMoreMediaData {
                precondition(writer.status == .writing)
                try await Task.sleep(nanoseconds: 1_000_000)
            }
            var pixel: CVPixelBuffer?
            precondition(CVPixelBufferPoolCreatePixelBuffer(nil, frames.pixelBufferPool!, &pixel) == kCVReturnSuccess)
            CVPixelBufferLockBaseAddress(pixel!, [])
            memset(CVPixelBufferGetBaseAddress(pixel!), Int32(i * 4), CVPixelBufferGetDataSize(pixel!))
            CVPixelBufferUnlockBaseAddress(pixel!, [])
            precondition(frames.append(pixel!, withPresentationTime: CMTime(value: Int64(i), timescale: 30)))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(seconds: 2, preferredTimescale: 30))
        await writer.finishWriting()
        precondition(writer.status == .completed)

        let audioURL = directory.appendingPathComponent("sound.caf")
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
        do {
            let audio = try AVAudioFile(forWriting: audioURL, settings: format.settings)
            let samples = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 88200)!
            samples.frameLength = samples.frameCapacity
            for i in 0..<88200 { samples.floatChannelData![0][i] = 0.01 * sin(Float(i) / 16) }
            try audio.write(from: samples)
        }

        let composition = AVMutableComposition()
        for (url, kind) in [(videoURL, AVMediaType.video), (audioURL, AVMediaType.audio)] {
            let asset = AVURLAsset(url: url)
            let source = try await asset.loadTracks(withMediaType: kind).first!
            let track = composition.addMutableTrack(withMediaType: kind, preferredTrackID: kCMPersistentTrackID_Invalid)!
            try track.insertTimeRange(CMTimeRange(start: .zero, duration: CMTime(value: 2, timescale: 1)), of: source, at: .zero)
        }
        let result = directory.appendingPathComponent("take.mov")
        let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough)!
        try await session.writeMedia(to: result, as: .mov)
        return result
    }

    @MainActor static func main() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = try await makeTake(in: directory)
        var lines = LRCParser.parse("[00:00]First\n[00:01]Second\n[00:02]Skip")
        for i in 0..<2 {
            let take = Take(id: UUID(), fileName: "take.mov", createdAt: .now, duration: 2,
                            sourceStartTime: 0.1, songVolume: 1, originalAudioVolume: 1, isAppRecorded: true)
            lines[i].takes = [take]
            lines[i].starredTakeID = take.id
        }
        let project = LyricalProject(id: UUID(), title: "Test", audioFileName: "sound.caf",
                                     segments: lines, clipStart: 0.5, clipDuration: 3,
                                     createdAt: .now, updatedAt: .now)
        let exporter = ExportCoordinator()
        func check(_ seconds: Double) async throws {
            guard let output = exporter.exportedURL else { fatalError(exporter.message ?? "Missing output") }
            defer { try? FileManager.default.removeItem(at: output) }
            exporter.exportedURL = nil
            let asset = AVURLAsset(url: output)
            let duration = try await asset.load(.duration).seconds
            precondition(abs(duration - seconds) < 0.08, "Expected \(seconds)s, got \(duration)s")
            for kind in [AVMediaType.video, .audio] {
                let tracks = try await asset.loadTracks(withMediaType: kind)
                precondition(tracks.count == 1)
            }
        }
        await exporter.export(project: project) { _ in url }
        try await check(1.5)
        await exporter.exportUncut(project: project) { _ in url }
        try await check(4)
        await exporter.export(segment: lines[0]) { _ in url }
        try await check(1)
        await exporter.exportUncut(segment: lines[0]) { _ in url }
        try await check(2)
        print("Passed trimmed and uncut video and audio checks for individual lines and full projects.")
    }
}
