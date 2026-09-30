import AVFoundation
import Foundation

struct CameraOption: Identifiable, Equatable {
    let id: String
    let name: String
    let shortName: String
    let position: AVCaptureDevice.Position
}

private struct DraftPart {
    var url: URL
    var trimStart: TimeInterval
}

@MainActor
final class RecordingCoordinator: NSObject, ObservableObject, AVCaptureFileOutputRecordingDelegate {
    @Published var session = AVCaptureSession()
    @Published var isRecording = false
    @Published var isPausedDraft = false
    @Published var recordingProgress: Double = 0
    @Published var currentPlaybackTime: TimeInterval = 0
    @Published var countdownRemaining: Int?
    @Published var isLeadingIn = false
    @Published var availableCameras: [CameraOption] = []
    @Published var selectedCameraID: String?
    @Published var selectedCameraPosition: AVCaptureDevice.Position = .front
    @Published var isPreviewMirrored = true
    @Published var zoomFactor: CGFloat = 1
    @Published var minZoomFactor: CGFloat = 1
    @Published var maxZoomFactor: CGFloat = 1
    @Published var isTorchAvailable = false
    @Published var isTorchOn = false
    @Published var message: String?

    private let movieOutput = AVCaptureMovieFileOutput()
    private var currentVideoInput: AVCaptureDeviceInput?
    private var audioPlayer: AVAudioPlayer?
    private var stopTimer: Timer?
    private var progressTimer: Timer?
    private var countdownTask: Task<Void, Never>?
    private var draftSegment: LyricSegment?
    private var draftAudioURL: URL?
    private var draftParts: [URL] = []
    private var draftPartTrimStarts: [TimeInterval] = []
    private var draftElapsed: TimeInterval = 0
    private var draftLeadInDuration: TimeInterval = 0
    private var draftLeadOutDuration: TimeInterval = 0
    private var draftCaptureDuration: TimeInterval = 0
    private var draftMuteGuideAudio = false
    private var currentPartStartedAt: Date?
    private var currentPartTrimStart: TimeInterval = 0
    private var completion: ((URL, TimeInterval, TimeInterval) -> Void)?

    func configure() async {
        let cameraGranted = await AVCaptureDevice.requestAccess(for: .video)
        let microphoneGranted = await AVCaptureDevice.requestAccess(for: .audio)
        guard cameraGranted, microphoneGranted else {
            message = "Camera and microphone access are required to record takes."
            return
        }
        configureAudioSession()

        let devices = Self.discoverCameras()
        availableCameras = devices.map {
            CameraOption(id: $0.uniqueID, name: Self.displayName(for: $0), shortName: Self.shortName(for: $0), position: $0.position)
        }
        let preferredCamera = Self.preferredCamera(in: devices, position: .front) ?? devices.first
        selectedCameraID = preferredCamera?.uniqueID

        await Task.detached { [session, movieOutput] in
            session.beginConfiguration()
            if session.canSetSessionPreset(.hd1920x1080) {
                session.sessionPreset = .hd1920x1080
            } else {
                session.sessionPreset = .high
            }

            if let microphone = AVCaptureDevice.default(for: .audio),
               let microphoneInput = try? AVCaptureDeviceInput(device: microphone),
               session.canAddInput(microphoneInput) {
                session.addInput(microphoneInput)
            }

            if session.outputs.isEmpty, session.canAddOutput(movieOutput) {
                session.addOutput(movieOutput)
            }

            session.commitConfiguration()
            if session.isRunning == false {
                session.startRunning()
            }
        }.value

        if let preferredCamera {
            switchCamera(to: preferredCamera.uniqueID)
        }
    }

    func switchCamera(to cameraID: String) {
        guard isRecording == false, countdownRemaining == nil, isLeadingIn == false else { return }
        guard let device = Self.discoverCameras().first(where: { $0.uniqueID == cameraID }),
              let input = try? AVCaptureDeviceInput(device: device)
        else {
            message = "That camera is not available."
            return
        }

        session.beginConfiguration()
        if let currentVideoInput {
            setTorch(false, for: currentVideoInput.device)
            session.removeInput(currentVideoInput)
        }
        if session.canAddInput(input) {
            session.addInput(input)
            currentVideoInput = input
            selectedCameraID = cameraID
            selectedCameraPosition = device.position
            isPreviewMirrored = device.position == .front
            refreshZoomLimits(for: device)
            refreshTorchState(for: device)
            configure60FPS(for: device)
            configureMovieConnection(for: device)
        }
        session.commitConfiguration()
    }

    func flipCamera() {
        let targetPosition: AVCaptureDevice.Position = selectedCameraPosition == .front ? .back : .front
        let targetCamera = Self.preferredCamera(in: availableCameras, position: targetPosition)
        if let targetCamera {
            switchCamera(to: targetCamera.id)
        }
    }

    func setZoomFactor(_ factor: CGFloat) {
        guard let device = currentVideoInput?.device else { return }
        let clamped = min(max(factor, minZoomFactor), maxZoomFactor)
        do {
            try device.lockForConfiguration()
            device.videoZoomFactor = clamped
            device.unlockForConfiguration()
            zoomFactor = clamped
        } catch {
            message = error.localizedDescription
        }
    }

    func adjustZoom(scale: CGFloat, startingAt startFactor: CGFloat) {
        let requestedFactor = startFactor * scale
        if switchLensIfNeeded(forRequestedZoom: requestedFactor) {
            return
        }
        setZoomFactor(requestedFactor)
    }

    func toggleTorch() {
        guard let device = currentVideoInput?.device, device.hasTorch else {
            isTorchAvailable = false
            isTorchOn = false
            return
        }
        do {
            try device.lockForConfiguration()
            if device.torchMode == .on {
                device.torchMode = .off
            } else {
                try device.setTorchModeOn(level: AVCaptureDevice.maxAvailableTorchLevel)
            }
            isTorchOn = device.torchMode == .on
            device.unlockForConfiguration()
        } catch {
            message = error.localizedDescription
        }
    }

    private func setTorch(_ isOn: Bool, for device: AVCaptureDevice) {
        guard device.hasTorch else { return }
        do {
            try device.lockForConfiguration()
            if isOn {
                try device.setTorchModeOn(level: AVCaptureDevice.maxAvailableTorchLevel)
            } else {
                device.torchMode = .off
            }
            device.unlockForConfiguration()
        } catch {
            message = error.localizedDescription
        }
    }

    func startAfterCountdown(seconds: Int, segment: LyricSegment, audioURL: URL, leadInDuration: TimeInterval, leadOutDuration: TimeInterval, muteGuideAudio: Bool, completion: @escaping (URL, TimeInterval, TimeInterval) -> Void) {
        guard isRecording == false, countdownRemaining == nil else { return }
        configureAudioSession()
        self.completion = completion
        draftSegment = segment
        draftAudioURL = audioURL
        draftMuteGuideAudio = muteGuideAudio
        if isPausedDraft == false {
            draftLeadInDuration = min(max(leadInDuration, 0), segment.startTime)
            draftLeadOutDuration = max(0, leadOutDuration)
            draftCaptureDuration = draftLeadInDuration + segment.duration + draftLeadOutDuration
            draftParts = []
            draftPartTrimStarts = []
            draftElapsed = 0
            recordingProgress = 0
            currentPlaybackTime = segment.startTime - draftLeadInDuration
        }
        guard seconds > 0 else {
            startPart(segment: segment, audioURL: audioURL)
            return
        }

        countdownRemaining = seconds
        countdownTask?.cancel()
        countdownTask = Task { @MainActor [weak self] in
            guard let self else { return }
            for value in stride(from: seconds, through: 1, by: -1) {
                self.countdownRemaining = value
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
            }
            self.countdownRemaining = nil
            self.countdownTask = nil
            self.startPart(segment: segment, audioURL: audioURL)
        }
    }

    func toggleRecord(segment: LyricSegment, audioURL: URL, countdownSeconds: Int, leadInDuration: TimeInterval, leadOutDuration: TimeInterval, muteGuideAudio: Bool, completion: @escaping (URL, TimeInterval, TimeInterval) -> Void) {
        if isRecording {
            pauseDraft()
        } else {
            startAfterCountdown(seconds: isPausedDraft ? 0 : countdownSeconds, segment: segment, audioURL: audioURL, leadInDuration: isPausedDraft ? 0 : leadInDuration, leadOutDuration: isPausedDraft ? 0 : leadOutDuration, muteGuideAudio: muteGuideAudio, completion: completion)
        }
    }

    func startPart(segment: LyricSegment, audioURL: URL) {
        guard isRecording == false else { return }
        configureAudioSession()

        let destination = takesDirectory.appendingPathComponent("\(UUID().uuidString).mov")
        if let device = currentVideoInput?.device {
            configureMovieConnection(for: device)
        }

        guard movieOutput.connection(with: .video) != nil else {
            message = "The selected camera is not ready to record."
            return
        }

        movieOutput.startRecording(to: destination, recordingDelegate: self)

        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 750_000_000)
            guard let self, self.movieOutput.isRecording == false, self.isRecording == false else { return }
            self.message = "Recording did not start. Try switching lenses once and recording again."
        }
    }

    @objc nonisolated func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        Task { @MainActor in
            self.beginSyncedPlayback()
        }
    }

    private func beginSyncedPlayback() {
        guard let segment = draftSegment, let audioURL = draftAudioURL else { return }
        if draftMuteGuideAudio {
            let playbackEnd = segment.endTime + draftLeadOutDuration
            let playbackTime = min(playbackEnd, max(0, segment.startTime - draftLeadInDuration + draftElapsed))
            audioPlayer = nil
            let recordedDuration = movieOutput.recordedDuration.seconds
            currentPartTrimStart = recordedDuration.isFinite ? max(0, recordedDuration) : 0

            isRecording = true
            isPausedDraft = false
            isLeadingIn = draftElapsed < draftLeadInDuration
            currentPartStartedAt = Date()
            currentPlaybackTime = playbackTime
            startProgressTimer()

            stopTimer?.invalidate()
            stopTimer = Timer.scheduledTimer(withTimeInterval: max(0.05, draftCaptureDuration - draftElapsed), repeats: false) { [weak self] _ in
                Task { @MainActor in
                    self?.finishDraft()
                }
            }
            return
        }

        do {
            let player = try AVAudioPlayer(contentsOf: audioURL)
            player.prepareToPlay()
            let playbackEnd = segment.endTime + draftLeadOutDuration
            player.currentTime = min(playbackEnd, max(0, segment.startTime - draftLeadInDuration + draftElapsed))
            audioPlayer = player
            let recordedDuration = movieOutput.recordedDuration.seconds
            currentPartTrimStart = recordedDuration.isFinite ? max(0, recordedDuration) : 0
            player.play()

            isRecording = true
            isPausedDraft = false
            isLeadingIn = draftElapsed < draftLeadInDuration
            currentPartStartedAt = Date()
            currentPlaybackTime = player.currentTime
            startProgressTimer()

            stopTimer?.invalidate()
            stopTimer = Timer.scheduledTimer(withTimeInterval: max(0.05, draftCaptureDuration - draftElapsed), repeats: false) { [weak self] _ in
                Task { @MainActor in
                    self?.finishDraft()
                }
            }
        } catch {
            message = error.localizedDescription
            if movieOutput.isRecording {
                movieOutput.stopRecording()
            }
        }
    }

    func pauseDraft() {
        guard isRecording else { return }
        if let started = currentPartStartedAt {
            draftElapsed += Date().timeIntervalSince(started)
        }
        stopTimers()
        audioPlayer?.stop()
        if movieOutput.isRecording {
            movieOutput.stopRecording()
        }
        isRecording = false
        isPausedDraft = true
        currentPartStartedAt = nil
    }

    func finishDraft() {
        if isRecording {
            if let started = currentPartStartedAt {
                draftElapsed += Date().timeIntervalSince(started)
            }
            stopTimers()
            audioPlayer?.stop()
            if movieOutput.isRecording {
                movieOutput.stopRecording()
            }
            isRecording = false
            isPausedDraft = false
            currentPartStartedAt = nil
        } else {
            finalizeDraftIfReady()
        }
    }

    func cancelDraft() {
        countdownTask?.cancel()
        countdownTask = nil
        countdownRemaining = nil
        isLeadingIn = false
        stopTimers()
        audioPlayer?.stop()
        if movieOutput.isRecording {
            movieOutput.stopRecording()
        }
        isRecording = false
        isPausedDraft = false
        recordingProgress = 0
        draftElapsed = 0
        draftLeadInDuration = 0
        draftLeadOutDuration = 0
        draftCaptureDuration = 0
        draftMuteGuideAudio = false
        draftParts.removeAll()
        draftPartTrimStarts.removeAll()
        draftSegment = nil
        draftAudioURL = nil
        currentPartTrimStart = 0
        completion = nil
    }

    func stop() {
        cancelDraft()
    }

    private func stopTimers() {
        stopTimer?.invalidate()
        progressTimer?.invalidate()
        stopTimer = nil
        progressTimer = nil
    }

    @objc nonisolated func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        Task { @MainActor in
            if let error {
                self.message = error.localizedDescription
            } else {
                self.draftParts.append(outputFileURL)
                self.draftPartTrimStarts.append(self.currentPartTrimStart)
                self.currentPartTrimStart = 0
                self.finalizeDraftIfReady()
            }
        }
    }

    private func finalizeDraftIfReady() {
        guard draftSegment != nil, draftElapsed >= draftCaptureDuration - 0.05, isRecording == false else { return }
        let parts = zip(draftParts, draftPartTrimStarts).map { DraftPart(url: $0.0, trimStart: $0.1) }
        guard parts.isEmpty == false else { return }
        let sourceStart = draftLeadInDuration
        let sourceDuration = draftCaptureDuration
        Task {
            do {
                let finalURL = try await mergeDraftParts(parts)
                completion?(finalURL, sourceStart, sourceDuration)
                resetDraftState(keepProgressFull: true)
            } catch {
                message = error.localizedDescription
                resetDraftState(keepProgressFull: false)
            }
        }
    }

    private func resetDraftState(keepProgressFull: Bool) {
        completion = nil
        draftSegment = nil
        draftAudioURL = nil
        draftParts.removeAll()
        draftPartTrimStarts.removeAll()
        draftElapsed = 0
        draftLeadInDuration = 0
        draftLeadOutDuration = 0
        draftCaptureDuration = 0
        draftMuteGuideAudio = false
        currentPartTrimStart = 0
        isPausedDraft = false
        recordingProgress = keepProgressFull ? 1 : 0
        isLeadingIn = false
    }

    private func startProgressTimer() {
        progressTimer?.invalidate()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.updateProgress()
            }
        }
    }

    private func updateProgress() {
        guard let segment = draftSegment else { return }
        let partElapsed = currentPartStartedAt.map { Date().timeIntervalSince($0) } ?? 0
        let elapsed = min(draftCaptureDuration, draftElapsed + partElapsed)
        let savedElapsed = min(segment.duration, max(0, elapsed - draftLeadInDuration))
        recordingProgress = min(1, savedElapsed / segment.duration)
        currentPlaybackTime = min(segment.endTime + draftLeadOutDuration, segment.startTime - draftLeadInDuration + elapsed)
        isLeadingIn = elapsed < draftLeadInDuration
    }

    private var takesDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let directory = base.appendingPathComponent("Lyrical/Takes", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func configureAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .videoRecording, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try session.setActive(true)
        } catch {
            message = error.localizedDescription
        }
    }

    private func configure60FPS(for device: AVCaptureDevice) {
        do {
            try device.lockForConfiguration()
            let formats = device.formats.filter { format in
                format.videoSupportedFrameRateRanges.contains { range in
                    range.minFrameRate <= 60 && range.maxFrameRate >= 60
                }
            }
            if let format = formats.min(by: { lhs, rhs in
                let lhsDimensions = CMVideoFormatDescriptionGetDimensions(lhs.formatDescription)
                let rhsDimensions = CMVideoFormatDescriptionGetDimensions(rhs.formatDescription)
                return Self.formatScore(lhsDimensions) < Self.formatScore(rhsDimensions)
            }) {
                device.activeFormat = format
                device.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 60)
                device.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 60)
            }
            device.unlockForConfiguration()
        } catch {
            message = error.localizedDescription
        }
    }

    private func configureMovieConnection(for device: AVCaptureDevice) {
        guard let connection = movieOutput.connection(with: .video) else { return }
        if connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = device.position == .front
        }
        configureStabilization(for: connection)
    }

    private func configureStabilization(for connection: AVCaptureConnection) {
        guard connection.isVideoStabilizationSupported else { return }
        connection.preferredVideoStabilizationMode = .auto
    }

    private func mergeDraftParts(_ parts: [DraftPart]) async throws -> URL {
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
        exporter.outputURL = output
        exporter.outputFileType = .mov
        await exporter.export()
        if let error = exporter.error {
            throw error
        }

        for part in parts {
            try? FileManager.default.removeItem(at: part.url)
        }
        return output
    }

    private static func discoverCameras() -> [AVCaptureDevice] {
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [
                .builtInTrueDepthCamera,
                .builtInUltraWideCamera,
                .builtInWideAngleCamera,
                .builtInTelephotoCamera
            ],
            mediaType: .video,
            position: .unspecified
        )

        var seenLabels = Set<String>()
        return discovery.devices.filter { device in
            let key = "\(device.position.rawValue)-\(shortName(for: device))"
            return seenLabels.insert(key).inserted
        }
    }

    private static func displayName(for device: AVCaptureDevice) -> String {
        let position: String
        switch device.position {
        case .front: position = "Front"
        case .back: position = "Back"
        default: position = "Camera"
        }

        let name = device.localizedName
            .replacingOccurrences(of: " Camera", with: "")
            .replacingOccurrences(of: "Built-in ", with: "")
        return "\(position) \(name)"
    }

    private static func shortName(for device: AVCaptureDevice) -> String {
        switch device.deviceType {
        case .builtInUltraWideCamera: "0.5"
        case .builtInWideAngleCamera, .builtInTrueDepthCamera: "1"
        case .builtInTelephotoCamera: "2"
        case .builtInDualCamera, .builtInDualWideCamera, .builtInTripleCamera: "1"
        default: "1"
        }
    }

    private static func preferredCamera(in devices: [AVCaptureDevice], position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        let positioned = devices.filter { $0.position == position }
        return positioned.first { shortName(for: $0) == "0.5" } ?? positioned.first
    }

    private static func preferredCamera(in cameras: [CameraOption], position: AVCaptureDevice.Position) -> CameraOption? {
        let positioned = cameras.filter { $0.position == position }
        return positioned.first { $0.shortName == "0.5" } ?? positioned.first
    }

    private static func formatScore(_ dimensions: CMVideoDimensions) -> Int32 {
        let targetWidth: Int32 = 1920
        let targetHeight: Int32 = 1080
        let widthPenalty = abs(dimensions.width - targetWidth)
        let heightPenalty = abs(dimensions.height - targetHeight)
        let oversizePenalty: Int32 = dimensions.width > targetWidth || dimensions.height > targetHeight ? 10_000 : 0
        return widthPenalty + heightPenalty + oversizePenalty
    }

    private func refreshZoomLimits(for device: AVCaptureDevice) {
        minZoomFactor = device.minAvailableVideoZoomFactor
        maxZoomFactor = min(device.maxAvailableVideoZoomFactor, 10)
        zoomFactor = min(max(device.videoZoomFactor, minZoomFactor), maxZoomFactor)
    }

    private func refreshTorchState(for device: AVCaptureDevice) {
        isTorchAvailable = device.hasTorch
        if device.hasTorch == false {
            isTorchOn = false
            return
        }
        isTorchOn = device.torchMode == .on
    }

    private func switchLensIfNeeded(forRequestedZoom requestedFactor: CGFloat) -> Bool {
        guard isRecording == false,
              countdownRemaining == nil,
              let currentDevice = currentVideoInput?.device
        else { return false }

        let currentLens = Self.shortName(for: currentDevice)
        let samePositionDevices = Self.discoverCameras().filter { $0.position == currentDevice.position }

        if requestedFactor < 0.78 {
            if currentLens == "1",
               let ultraWide = samePositionDevices.first(where: { Self.shortName(for: $0) == "0.5" }) {
                switchCamera(to: ultraWide.uniqueID)
                return true
            }
            if currentLens == "2",
               let wide = samePositionDevices.first(where: { Self.shortName(for: $0) == "1" }) {
                switchCamera(to: wide.uniqueID)
                return true
            }
        }

        if requestedFactor > 1.35,
           currentLens == "0.5",
           let wide = samePositionDevices.first(where: { Self.shortName(for: $0) == "1" }) {
            switchCamera(to: wide.uniqueID)
            return true
        }

        if requestedFactor > 1.85,
           currentLens == "1",
           let telephoto = samePositionDevices.first(where: { Self.shortName(for: $0) == "2" }) {
            switchCamera(to: telephoto.uniqueID)
            return true
        }

        return false
    }
}

enum RecordingError: LocalizedError {
    case couldNotMergeDraft

    var errorDescription: String? {
        "Unable to finalize the paused recording."
    }
}
