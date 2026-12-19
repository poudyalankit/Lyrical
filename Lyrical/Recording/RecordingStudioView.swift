import SwiftUI
import AVFoundation

struct RecordingStudioView: View {
    @EnvironmentObject private var store: ProjectStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var recorder = RecordingCoordinator()
    @State private var countdownSeconds = 3
    @State private var pinchStartZoom: CGFloat?
    @State private var isScreenFlashOn = false
    let segment: LyricSegment

    var body: some View {
        ZStack {
            CameraPreview(session: recorder.session, isMirrored: recorder.isPreviewMirrored)
                .ignoresSafeArea()
                .onTapGesture(count: 2) {
                    recorder.flipCamera()
                }
                .simultaneousGesture(
                    MagnificationGesture()
                        .onChanged { scale in
                            if pinchStartZoom == nil {
                                pinchStartZoom = recorder.zoomFactor
                        }
                        recorder.adjustZoom(scale: scale, startingAt: pinchStartZoom ?? recorder.zoomFactor)
                        }
                        .onEnded { _ in
                            pinchStartZoom = nil
                        }
                )

            if isScreenFlashOn {
                ScreenFlashOverlay()
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }

            VStack {
                HStack(spacing: 12) {
                    Button {
                        recorder.flipCamera()
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath.camera")
                            .font(.headline)
                            .frame(width: 42, height: 34)
                            .background(Color.black.opacity(0.45), in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .disabled(recorder.isRecording || recorder.countdownRemaining != nil || recorder.isLeadingIn)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(activeCameraOptions) { camera in
                                Button {
                                    recorder.switchCamera(to: camera.id)
                                } label: {
                                    Text(camera.shortName)
                                        .font(.caption.bold())
                                        .monospacedDigit()
                                        .frame(width: 44, height: 34)
                                        .background(
                                            Capsule()
                                                .fill(recorder.selectedCameraID == camera.id ? Color.yellow : Color.black.opacity(0.45))
                                        )
                                        .foregroundStyle(recorder.selectedCameraID == camera.id ? .black : .white)
                                }
                                .accessibilityLabel(camera.name)
                            }
                        }
                    }
                    .frame(maxWidth: 150)
                    .disabled(recorder.isRecording || recorder.countdownRemaining != nil || recorder.isLeadingIn)

                    Spacer()

                    Button {
                        if recorder.isTorchAvailable {
                            recorder.toggleTorch()
                        } else {
                            isScreenFlashOn.toggle()
                        }
                    } label: {
                        Image(systemName: flashIconName)
                            .font(.headline)
                            .frame(width: 42, height: 34)
                            .background(isAnyFlashOn ? Color.yellow : Color.black.opacity(0.45), in: Capsule())
                            .foregroundStyle(isAnyFlashOn ? .black : .white)
                    }
                    .accessibilityLabel(isAnyFlashOn ? "Turn flash off" : "Turn flash on")

                    Text(String(format: "%.1fx", recorder.zoomFactor))
                        .font(.caption.bold().monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(.black.opacity(0.45), in: Capsule())

                    Picker("Countdown", selection: $countdownSeconds) {
                        Text("Off").tag(0)
                        Text("3s").tag(3)
                        Text("5s").tag(5)
                        Text("10s").tag(10)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 230)
                    .disabled(recorder.isRecording || recorder.countdownRemaining != nil || recorder.isLeadingIn)
                }
                .padding(.horizontal)
                .padding(.top, 12)

                Spacer()

                KaraokeLyricView(segment: currentStudioSegment, currentTime: recorder.currentPlaybackTime)
                    .padding()
                    .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
                    .padding(.horizontal)

                VStack(spacing: 10) {
                    Button {
                        guard let audioURL = store.audioURL else { return }
                        let segment = currentRecordingSegment
                        recorder.toggleRecord(segment: segment, audioURL: audioURL, countdownSeconds: countdownSeconds, leadInDuration: segment.leadInDuration, leadOutDuration: segment.leadOutDuration, muteGuideAudio: segment.isGuideAudioMuted) { url, sourceStart, sourceDuration in
                            store.attachTake(fileURL: url, to: segment, sourceStartTime: sourceStart, sourceDuration: sourceDuration)
                            dismiss()
                        }
                    } label: {
                        RecordProgressButton(
                            progress: recorder.recordingProgress,
                            isRecording: recorder.isRecording,
                            isPaused: recorder.isPausedDraft,
                            isCountingDown: recorder.countdownRemaining != nil || recorder.isLeadingIn
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(recorder.countdownRemaining != nil || recorder.isLeadingIn)

                    Text(recordButtonTitle)
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                }
                .padding(.bottom, 34)
            }

            if let countdown = recorder.countdownRemaining {
                Text("\(countdown)")
                    .font(.system(size: 112, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .shadow(radius: 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.black.opacity(0.25))
            }
        }
        .task {
            await recorder.configure()
        }
        .onChange(of: recorder.isTorchAvailable) { _, hasTorch in
            if hasTorch, isScreenFlashOn {
                isScreenFlashOn = false
            }
        }
        .onDisappear {
            if isScreenFlashOn {
                isScreenFlashOn = false
            }
        }
        .alert("Recording", isPresented: Binding(get: {
            recorder.message != nil
        }, set: { _ in
            recorder.message = nil
        })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(recorder.message ?? "")
        }
    }

    private var recordButtonTitle: String {
        if recorder.isRecording { return "Tap to pause" }
        if recorder.isPausedDraft { return "Tap to resume" }
        if recorder.isLeadingIn { return "Lead-in playing" }
        if recorder.countdownRemaining != nil { return "Starting" }
        return "Tap to record"
    }

    private var isAnyFlashOn: Bool {
        recorder.isTorchOn || isScreenFlashOn
    }

    private var flashIconName: String {
        if recorder.isTorchAvailable {
            return recorder.isTorchOn ? "bolt.fill" : "bolt.slash"
        }
        return isScreenFlashOn ? "sun.max.fill" : "sun.max"
    }

    private var activeCameraOptions: [CameraOption] {
        recorder.availableCameras.filter { $0.position == recorder.selectedCameraPosition }
    }

    private var currentStudioSegment: LyricSegment {
        let segment = currentRecordingSegment
        guard (recorder.currentPlaybackTime < segment.startTime || recorder.currentPlaybackTime > segment.endTime),
              let project = store.project,
              let leadInSegment = project.segments.map(project.timelineSegment).first(where: { recorder.currentPlaybackTime >= $0.startTime && recorder.currentPlaybackTime <= $0.endTime })
        else { return segment }
        return leadInSegment
    }

    private var currentRecordingSegment: LyricSegment {
        guard let project = store.project,
              let sourceSegment = project.segments.first(where: { $0.id == segment.id })
        else { return segment }
        return project.timelineSegment(sourceSegment)
    }

}
