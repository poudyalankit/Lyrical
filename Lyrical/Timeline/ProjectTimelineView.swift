import UniformTypeIdentifiers
import SwiftUI

struct ProjectTimelineView: View {
    @EnvironmentObject private var store: ProjectStore
    @StateObject private var player = AudioPreviewPlayer()
    @State private var draft: LyricalProject
    @State private var clipPixelsPerSecond: CGFloat
    @State private var expandedSegmentID: UUID?
    @State private var isRebuildingLyrics = false

    init(project: LyricalProject) {
        _draft = State(initialValue: project)
        _clipPixelsPerSecond = State(initialValue: 8)
    }

    var body: some View {
        let lines = draft.activeSegments
        let indices = visibleSegmentIndices
        List {
            Section {
                VStack(alignment: .leading, spacing: 14) {
                    if let audioURL = store.audioURL {
                        SongAudioScrubber(player: player, audioURL: audioURL, project: draft)
                    }

                    if let segment = lines.first(where: { currentPreviewTime >= $0.startTime && currentPreviewTime < $0.endTime }) {
                        KaraokeLyricView(segment: segment, currentTime: currentPreviewTime, font: .title3.bold(), baseColor: .primary)
                            .multilineTextAlignment(.leading)
                            .padding(.vertical, 8)
                    } else {
                        Text("No lyric at this point")
                            .font(.title3.bold())
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 8)
                    }
                }
            } footer: {
                Text("Scrub the song and watch the active lyric to check sync.")
            }

            Section {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Clip Window")
                            .font(.headline)
                        Spacer()
                        Text("\(format(draft.clipStart)) - \(format(draft.clipEnd))")
                            .font(.headline.monospacedDigit())
                    }

                    HorizontalClipWindowTimeline(
                        project: $draft,
                        pixelsPerSecond: $clipPixelsPerSecond,
                        currentTime: player.currentTime
                    ) {
                        saveTimeline()
                    }
                    .frame(height: 190)

                    clipControls
                }
                .padding(.vertical, 6)
            } footer: {
                Text("Drag the yellow window to choose the final clip. Zoom in for precise timing or zoom out for the full song.")
            }

            Section {
                Button {
                    isRebuildingLyrics = true
                } label: {
                    Label("Rebuild From Lyrics File", systemImage: "arrow.triangle.2.circlepath")
                }

                if draft.lyricSourceText != nil {
                    Button {
                        if let text = draft.lyricSourceText {
                            store.rebuildLyrics(lrcText: text)
                            if let project = store.project {
                                draft = project
                            }
                        }
                    } label: {
                        Label("Rebuild From Original Import", systemImage: "text.page")
                    }
                }
            } header: {
                Text("Repair Timing")
            } footer: {
                Text("Use this if segment timings got out of sync. It restores line timestamps from the TTML/LRC and keeps takes by line order when possible.")
            }

            Section {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Line Timing")
                            .font(.headline)
                    }

                    if indices.isEmpty {
                        ContentUnavailableView("No lyric lines in this clip", systemImage: "timeline.selection")
                    } else if let audioURL = store.audioURL {
                        ForEach(indices, id: \.self) { index in
                            if draft.segments.indices.contains(index) {
                                let isExpanded = expandedSegmentID == draft.segments[index].id
                                if isExpanded {
                                    SegmentTimingControlRow(
                                        project: $draft,
                                        index: index,
                                        audioURL: audioURL,
                                        player: player,
                                        onCollapse: { expandedSegmentID = nil },
                                        onChange: saveTimeline,
                                        onMergeNext: { mergeSegmentWithNext(at: index) },
                                        onSplitAfterWord: { wordIndex in
                                            splitSegment(at: index, afterWord: wordIndex)
                                        }
                                    )
                                } else {
                                    CompactSegmentTimingRow(
                                        segment: draft.timelineSegment(draft.segments[index]),
                                        index: index,
                                        canMerge: index < draft.segments.count - 1,
                                        onExpand: { expandedSegmentID = draft.segments[index].id },
                                        onPlay: {
                                            let segment = draft.timelineSegment(draft.segments[index])
                                            player.play(url: audioURL, start: segment.startTime, end: segment.endTime)
                                        },
                                        onMergeNext: { mergeSegmentWithNext(at: index) }
                                    )
                                }
                            }
                            if index != indices.last {
                                Divider()
                            }
                        }
                    }
                }
                .padding(.vertical, 6)
            } footer: {
                Text("Preview karaoke sync, resize shared boundaries, join neighboring chunks, or split a chunk back apart on a word.")
            }

            Section("Included Lines") {
                if lines.isEmpty {
                    ContentUnavailableView("No lines in this clip", systemImage: "timeline.selection")
                } else {
                    ForEach(lines) { segment in
                        SegmentRow(segment: segment)
                    }
                }
            }
        }
        .navigationTitle("Timeline")
        .onAppear {
            syncDraftFromStore()
        }
        .fileImporter(isPresented: $isRebuildingLyrics, allowedContentTypes: [.lrcLyrics, .ttmlLyrics, .xml, .plainText, .text]) { result in
            guard case let .success(url) = result else { return }
            do {
                let access = url.startAccessingSecurityScopedResource()
                defer {
                    if access { url.stopAccessingSecurityScopedResource() }
                }
                let text = try String(contentsOf: url, encoding: .utf8)
                store.rebuildLyrics(lrcText: text)
                if let project = store.project {
                    draft = project
                }
            } catch {
                store.errorMessage = error.localizedDescription
            }
        }
        .onDisappear {
            player.stop()
        }
    }

    private var maxClipStart: TimeInterval {
        max(0, draft.songEndTime - 1)
    }

    private var visibleSegmentIndices: [Int] {
        draft.segments.indices.filter { index in
            let segment = draft.timelineSegment(draft.segments[index])
            return segment.endTime > draft.clipStart && segment.startTime < draft.clipEnd
        }
    }

    private var clipControls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                timelineButton("15s") { setClipDuration(15) }
                timelineButton("30s") { setClipDuration(30) }
                timelineButton("60s") { setClipDuration(60) }
            }

            HStack(spacing: 8) {
                timelineButton("-1s") { shiftClip(-1) }
                timelineButton("+1s") { shiftClip(1) }
                Spacer(minLength: 8)
                iconTimelineButton("minus.magnifyingglass") { zoomClip(0.8) }
                iconTimelineButton("plus.magnifyingglass") { zoomClip(1.25) }
                iconTimelineButton("arrow.up.left.and.down.right.magnifyingglass") { fitSong() }
            }
        }
        .controlSize(.small)
    }

    private func timelineButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.bordered)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .frame(minWidth: 58)
    }

    private func iconTimelineButton(_ systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .frame(width: 28, height: 24)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel(Text(systemName))
    }

    private func setClipDuration(_ duration: TimeInterval) {
        draft.clipDuration = duration
        saveTimeline()
    }

    private func saveTimeline() {
        draft.clipStart = max(0, min(draft.clipStart, maxClipStart))
        draft.clipDuration = max(5, min(draft.clipDuration, 60))
        normalizeSegments()
        store.updateProject(draft)
        syncDraftFromStore()
    }

    private func syncDraftFromStore() {
        guard let project = store.project, project.id == draft.id else { return }
        draft = project
    }

    private func fitSong() {
        let songDuration = max(draft.songEndTime, draft.clipEnd, 1)
        clipPixelsPerSecond = max(2.2, 320 / CGFloat(songDuration))
    }

    private func zoomClip(_ multiplier: CGFloat) {
        clipPixelsPerSecond = min(80, max(2.2, clipPixelsPerSecond * multiplier))
    }

    private func shiftClip(_ delta: TimeInterval) {
        draft.clipStart = min(max(draft.clipStart + delta, 0), max(0, draft.songEndTime - draft.clipDuration))
        saveTimeline()
    }

    private func mergeSegmentWithNext(at index: Int) {
        guard draft.segments.indices.contains(index),
              draft.segments.indices.contains(index + 1)
        else { return }
        let next = draft.segments[index + 1]
        draft.segments[index].text = [draft.segments[index].text, next.text]
            .filter { $0.isEmpty == false }
            .joined(separator: " ")
        draft.segments[index].words.append(contentsOf: next.words)
        draft.segments[index].endTime = next.endTime
        draft.segments.remove(at: index + 1)
        expandedSegmentID = draft.segments[index].id
        normalizeSegments()
        saveTimeline()
    }

    private func splitSegment(at index: Int, afterWord wordIndex: Int) {
        guard draft.segments.indices.contains(index) else { return }
        let segment = draft.segments[index]
        guard segment.words.indices.contains(wordIndex),
              wordIndex < segment.words.count - 1
        else { return }

        let leftWords = Array(segment.words.prefix(wordIndex + 1))
        let rightWords = Array(segment.words.suffix(from: wordIndex + 1))
        let splitTime = rightWords.first?.time ?? segment.endTime
        guard splitTime > segment.startTime + 0.25,
              splitTime < segment.endTime - 0.25
        else { return }

        draft.segments[index].words = leftWords
        draft.segments[index].text = normalizedText(from: leftWords)
        draft.segments[index].endTime = splitTime

        var newSegment = segment
        newSegment.id = UUID()
        newSegment.order = index + 1
        newSegment.words = rightWords
        newSegment.text = normalizedText(from: rightWords)
        newSegment.startTime = splitTime
        newSegment.endTime = segment.endTime
        newSegment.takes = []
        newSegment.starredTakeID = nil
        draft.segments.insert(newSegment, at: index + 1)

        expandedSegmentID = newSegment.id
        normalizeSegments()
        saveTimeline()
    }

    private func normalizedText(from words: [LyricWordTiming]) -> String {
        words.map(\.text)
            .joined(separator: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func normalizeSegments() {
        draft.segments.sort { $0.order < $1.order }
        for index in draft.segments.indices {
            if index > 0 {
                draft.segments[index].startTime = draft.segments[index - 1].endTime
            }
            draft.segments[index].endTime = max(draft.segments[index].startTime + 0.25, draft.segments[index].endTime)
            draft.segments[index].order = index
        }
    }

    private var currentPreviewTime: TimeInterval {
        player.isPlaying ? player.currentTime : draft.clipStart
    }
}
