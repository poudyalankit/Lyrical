import SwiftUI

struct LineAudioPlayerView: View {
    @ObservedObject var player: AudioPreviewPlayer
    let audioURL: URL
    let segment: LyricSegment
    @State private var scrubTime: TimeInterval = 0
    @State private var isScrubbing = false

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Button {
                    if player.isPlaying {
                        player.pause()
                    } else {
                        let startTime = currentScrubTime >= segment.endTime - 0.05 ? segment.startTime : currentScrubTime
                        scrubTime = startTime
                        player.play(url: audioURL, start: startTime, end: segment.endTime)
                    }
                } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .frame(width: 38, height: 38)
                }
                .buttonStyle(.borderedProminent)
                .clipShape(Circle())

                VStack(spacing: 6) {
                    Slider(
                        value: Binding(
                            get: { currentScrubTime },
                            set: { scrubTime = min(max($0, segment.startTime), segment.endTime) }
                        ),
                        in: segment.startTime...max(segment.endTime, segment.startTime + 0.25),
                        onEditingChanged: { editing in
                            isScrubbing = editing
                            if editing == false {
                                player.seek(to: scrubTime, end: segment.endTime, resume: player.isPlaying)
                            }
                        }
                    )

                    HStack {
                        Text(format(currentScrubTime))
                        Spacer()
                        Text(format(segment.endTime))
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            }
        }
        .onAppear {
            scrubTime = segment.startTime
        }
        .onChange(of: player.currentTime) { _, time in
            guard isScrubbing == false else { return }
            scrubTime = min(max(time, segment.startTime), segment.endTime)
        }
        .onChange(of: segment.id) { _, _ in
            scrubTime = segment.startTime
        }
    }

    private var currentScrubTime: TimeInterval {
        if player.isPlaying || isScrubbing {
            return min(max(scrubTime, segment.startTime), segment.endTime)
        }
        return min(max(scrubTime == 0 ? segment.startTime : scrubTime, segment.startTime), segment.endTime)
    }
}
