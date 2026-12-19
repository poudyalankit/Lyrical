import SwiftUI

struct SongAudioScrubber: View {
    @ObservedObject var player: AudioPreviewPlayer
    let audioURL: URL
    let project: LyricalProject
    @State private var scrubTime: TimeInterval = 0
    @State private var isScrubbing = false

    var body: some View {
        HStack(spacing: 12) {
            Button {
                if player.isPlaying {
                    player.pause()
                } else {
                    let startTime = currentTime >= project.clipEnd - 0.05 ? project.clipStart : currentTime
                    scrubTime = startTime
                    player.play(url: audioURL, start: startTime, end: project.clipEnd)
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
                        get: { currentTime },
                        set: { scrubTime = min(max($0, project.clipStart), project.clipEnd) }
                    ),
                    in: project.clipStart...max(project.clipEnd, project.clipStart + 0.25),
                    onEditingChanged: { editing in
                        isScrubbing = editing
                        if editing == false {
                            player.seek(to: scrubTime, end: project.clipEnd, resume: player.isPlaying)
                        }
                    }
                )
                HStack {
                    Text(format(currentTime))
                    Spacer()
                    Text(format(project.clipEnd))
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
        .onAppear {
            scrubTime = project.clipStart
        }
        .onChange(of: player.currentTime) { _, time in
            guard isScrubbing == false else { return }
            scrubTime = min(max(time, project.clipStart), project.clipEnd)
        }
    }

    private var currentTime: TimeInterval {
        min(max(scrubTime == 0 ? project.clipStart : scrubTime, project.clipStart), project.clipEnd)
    }
}

struct HorizontalClipWindowTimeline: View {
    @Binding var project: LyricalProject
    @Binding var pixelsPerSecond: CGFloat
    let currentTime: TimeInterval
    let onChange: () -> Void
    @State private var clipDragStart: TimeInterval?
    @State private var clipEdgeStart: (start: TimeInterval, duration: TimeInterval)?
    @State private var pinchStartScale: CGFloat?

    var body: some View {
        let duration = max(project.songEndTime, project.clipEnd, 1)
        let width = max(CGFloat(duration) * pixelsPerSecond, 520)

        ScrollView(.horizontal, showsIndicators: true) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(0.12))
                    .frame(width: width, height: 172)

                tickMarks(width: width, duration: duration)

                ForEach(project.segments.map(project.timelineSegment)) { segment in
                    let x = CGFloat(segment.startTime) * pixelsPerSecond
                    let w = max(CGFloat(segment.duration) * pixelsPerSecond, 2)
                    RoundedRectangle(cornerRadius: 3)
                        .fill(segmentOverlapColor(segment))
                        .frame(width: w, height: 22)
                        .offset(x: x, y: 96)
                }

                clipWindow
                playhead(height: 172)
            }
            .frame(width: width, height: 172)
            .padding(.vertical, 6)
        }
        .simultaneousGesture(zoomGesture)
    }

    private var clipWindow: some View {
        let startX = CGFloat(project.clipStart) * pixelsPerSecond
        let endX = CGFloat(project.clipEnd) * pixelsPerSecond
        let windowWidth = max(endX - startX, 32)
        return ZStack(alignment: .leading) {
            selectionRails(width: windowWidth)
                .frame(width: windowWidth, height: 54)
                .offset(x: startX, y: 76)
                .gesture(moveGesture)

            timelineHandle(color: .yellow, height: 48)
                .offset(x: max(0, startX - 10), y: 79)
                .gesture(edgeGesture(.leading))

            timelineHandle(color: .yellow, height: 48)
                .offset(x: endX - 10, y: 79)
                .gesture(edgeGesture(.trailing))
        }
    }

    private func selectionRails(width: CGFloat) -> some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(Color.yellow)
                .frame(height: 3)
            Spacer()
            Rectangle()
                .fill(Color.yellow)
                .frame(height: 3)
        }
        .background(Color.yellow.opacity(0.08))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color.yellow.opacity(0.85), lineWidth: 2)
        }
        .contentShape(Rectangle())
    }

    private func tickMarks(width: CGFloat, duration: TimeInterval) -> some View {
        let step = tickStep
        let count = max(Int(ceil(duration / step)), 1)
        return ZStack(alignment: .leading) {
            ForEach(0...count, id: \.self) { index in
                let time = min(TimeInterval(index) * step, duration)
                let x = CGFloat(time) * pixelsPerSecond
                VStack(alignment: .leading, spacing: 3) {
                    Rectangle()
                        .fill(Color.secondary.opacity(0.28))
                        .frame(width: 1, height: 126)
                    Text(format(time))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .offset(x: min(x, width - 42), y: 12)
            }
        }
    }

    private func playhead(height: CGFloat) -> some View {
        Rectangle()
            .fill(Color.red)
            .frame(width: 3, height: height)
            .offset(x: max(0, CGFloat(currentTime) * pixelsPerSecond))
    }

    private var tickStep: TimeInterval {
        switch pixelsPerSecond {
        case 16...:
            return 5
        case 8..<16:
            return 10
        case 4..<8:
            return 20
        default:
            return 30
        }
    }

    private func segmentOverlapColor(_ segment: LyricSegment) -> Color {
        if segment.endTime > project.clipStart && segment.startTime < project.clipEnd {
            return Color.accentColor.opacity(0.58)
        }
        return Color.secondary.opacity(0.26)
    }

    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if clipDragStart == nil {
                    clipDragStart = project.clipStart
                }
                let delta = TimeInterval(value.translation.width / pixelsPerSecond)
                let maxStart = max(0, project.songEndTime - project.clipDuration)
                project.clipStart = min(max((clipDragStart ?? project.clipStart) + delta, 0), maxStart)
                onChange()
            }
            .onEnded { _ in clipDragStart = nil }
    }

    private func edgeGesture(_ edge: Edge) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if clipEdgeStart == nil {
                    clipEdgeStart = (project.clipStart, project.clipDuration)
                }
                let original = clipEdgeStart ?? (project.clipStart, project.clipDuration)
                let originalEnd = original.start + original.duration
                let delta = TimeInterval(value.translation.width / pixelsPerSecond)
                if edge == .leading {
                    let start = min(max(original.start + delta, 0), originalEnd - 5)
                    project.clipDuration = originalEnd - start
                    project.clipStart = start
                } else {
                    let end = max(original.start + 5, min(originalEnd + delta, project.songEndTime))
                    project.clipStart = original.start
                    project.clipDuration = min(60, end - original.start)
                }
                onChange()
            }
            .onEnded { _ in clipEdgeStart = nil }
    }

    private var zoomGesture: some Gesture {
        MagnificationGesture()
            .onChanged { scale in
                if pinchStartScale == nil {
                    pinchStartScale = pixelsPerSecond
                }
                pixelsPerSecond = min(100, max(3, (pinchStartScale ?? pixelsPerSecond) * scale))
            }
            .onEnded { _ in pinchStartScale = nil }
    }
}
private func timelineHandle(color: Color, height: CGFloat) -> some View {
    RoundedRectangle(cornerRadius: 4)
        .fill(color)
        .frame(width: 20, height: height)
        .overlay {
            Capsule()
                .fill(Color.white.opacity(0.86))
                .frame(width: 3, height: height * 0.36)
        }
        .shadow(radius: 2)
}
