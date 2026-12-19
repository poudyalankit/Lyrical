import SwiftUI

struct SegmentTimingControlRow: View {
    @Binding var project: LyricalProject
    let index: Int
    let audioURL: URL
    @ObservedObject var player: AudioPreviewPlayer
    let onCollapse: () -> Void
    let onChange: () -> Void
    let onMergeNext: () -> Void
    let onSplitAfterWord: (Int) -> Void

    private var segment: LyricSegment {
        project.segments[index]
    }

    private var adjustedSegment: LyricSegment {
        project.timelineSegment(segment)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Text("\(index + 1)")
                    .font(.caption.bold().monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .background(Color.secondary.opacity(0.12), in: Circle())

                VStack(alignment: .leading, spacing: 4) {
                    Text(segment.text)
                        .font(.headline)
                        .lineLimit(3)
                    Text("\(format(adjustedSegment.startTime)) - \(format(adjustedSegment.endTime)) • \(String(format: "%.2fs", segment.duration))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    onCollapse()
                } label: {
                    Image(systemName: "chevron.up")
                }
                .buttonStyle(.bordered)

                Button("Merge") {
                    onMergeNext()
                }
                .buttonStyle(.bordered)
                .disabled(index >= project.segments.count - 1)
            }

            LineAudioPlayerView(player: player, audioURL: audioURL, segment: adjustedSegment)

            KaraokeSyncPreview(segment: adjustedSegment, currentTime: player.currentTime)

            WordSplitControl(
                segment: adjustedSegment,
                currentTime: player.currentTime,
                onSplitAfterWord: onSplitAfterWord
            )

            HStack(spacing: 10) {
                adjustmentGroup(title: "Start", value: format(adjustedSegment.startTime)) {
                    shiftStart(-0.05)
                } increase: {
                    shiftStart(0.05)
                }

                adjustmentGroup(title: "End", value: format(adjustedSegment.endTime)) {
                    shiftEnd(-0.05)
                } increase: {
                    shiftEnd(0.05)
                }
            }

            HStack(spacing: 10) {
                adjustmentGroup(title: "Word Sync", value: signedFormat(segment.wordOffset)) {
                    shiftWords(-0.03)
                } increase: {
                    shiftWords(0.03)
                }

                Button {
                    project.segments[index].wordOffset = 0
                    onChange()
                } label: {
                    Label("Reset", systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(.bordered)
                .disabled(abs(segment.wordOffset) < 0.001)
            }
        }
        .padding(.vertical, 8)
    }

    private func adjustmentGroup(title: String, value: String, decrease: @escaping () -> Void, increase: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(value)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 6) {
                Button(action: decrease) {
                    Image(systemName: "minus")
                        .frame(maxWidth: .infinity)
                }
                Button(action: increase) {
                    Image(systemName: "plus")
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.bordered)
        }
    }

    private func shiftStart(_ delta: TimeInterval) {
        guard project.segments.indices.contains(index) else { return }
        if index == 0 {
            let newStart = min(max(0, project.segments[index].startTime + delta), project.segments[index].endTime - 0.25)
            project.segments[index].startTime = newStart
        } else {
            let lower = project.segments[index - 1].startTime + 0.25
            let upper = project.segments[index].endTime - 0.25
            let cut = min(max(project.segments[index].startTime + delta, lower), upper)
            project.segments[index - 1].endTime = cut
            project.segments[index].startTime = cut
        }
        onChange()
    }

    private func shiftEnd(_ delta: TimeInterval) {
        guard project.segments.indices.contains(index) else { return }
        if index < project.segments.count - 1 {
            let lower = project.segments[index].startTime + 0.25
            let upper = project.segments[index + 1].endTime - 0.25
            let cut = min(max(project.segments[index].endTime + delta, lower), upper)
            project.segments[index].endTime = cut
            project.segments[index + 1].startTime = cut
        } else {
            project.segments[index].endTime = max(project.segments[index].startTime + 0.25, project.segments[index].endTime + delta)
        }
        onChange()
    }

    private func shiftWords(_ delta: TimeInterval) {
        project.segments[index].wordOffset = min(2, max(-2, project.segments[index].wordOffset + delta))
        onChange()
    }
}

struct KaraokeSyncPreview: View {
    let segment: LyricSegment
    let currentTime: TimeInterval

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Karaoke Preview")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Spacer()
                Text(format(currentTime))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            KaraokeLyricView(segment: segment, currentTime: currentTime, font: .headline, baseColor: .primary)
                .padding(12)
                .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        }
    }
}

struct WordSplitControl: View {
    let segment: LyricSegment
    let currentTime: TimeInterval
    let onSplitAfterWord: (Int) -> Void

    var body: some View {
        if segment.words.count > 1 {
            VStack(alignment: .leading, spacing: 8) {
                Text("Split After Word")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(segment.words.enumerated()), id: \.element.id) { index, word in
                            if index < segment.words.count - 1 {
                                Button {
                                    onSplitAfterWord(index)
                                } label: {
                                    Text(word.text.trimmingCharacters(in: .whitespacesAndNewlines))
                                        .font(.caption.bold())
                                        .lineLimit(1)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 7)
                                        .background(splitColor(for: word), in: Capsule())
                                        .foregroundStyle(currentTime >= word.time ? Color.black : Color.primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private func splitColor(for word: LyricWordTiming) -> Color {
        currentTime >= word.time ? .yellow : Color.secondary.opacity(0.14)
    }
}

struct CompactSegmentTimingRow: View {
    let segment: LyricSegment
    let index: Int
    let canMerge: Bool
    let onExpand: () -> Void
    let onPlay: () -> Void
    let onMergeNext: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onPlay) {
                Image(systemName: "play.fill")
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.borderedProminent)
            .clipShape(Circle())

            Button(action: onExpand) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(index + 1). \(segment.text)")
                        .font(.headline)
                        .lineLimit(2)
                        .foregroundStyle(.primary)
                    Text("\(format(segment.startTime)) - \(format(segment.endTime)) • \(String(format: "%.2fs", segment.duration))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)

            Button("Merge") {
                onMergeNext()
            }
            .buttonStyle(.bordered)
            .disabled(canMerge == false)
        }
        .padding(.vertical, 8)
    }
}
