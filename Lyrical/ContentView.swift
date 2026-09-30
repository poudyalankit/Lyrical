import AVFoundation
import AVKit
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var store: ProjectStore
    @EnvironmentObject private var fitnessStore: FitnessStore
    @EnvironmentObject private var reminders: FitnessReminders
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                Group {
                    if let project = store.project {
                        ProjectWorkspaceView(project: project)
                    } else {
                        ProjectListView()
                    }
                }
                .navigationTitle("Lyrical")
                .alert("Lyrical", isPresented: Binding(get: {
                    store.errorMessage != nil
                }, set: { _ in
                    store.errorMessage = nil
                })) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(store.errorMessage ?? "")
                }
            }
            .tabItem {
                Label("Lyrical", systemImage: "music.mic")
            }
            .tag(0)

            NavigationStack {
                FitnessHomeView()
                    .navigationTitle("Fitness")
                    .alert("Fitness", isPresented: Binding(get: {
                        fitnessStore.errorMessage != nil
                    }, set: { _ in
                        fitnessStore.errorMessage = nil
                    })) {
                        Button("OK", role: .cancel) {}
                    } message: {
                        Text(fitnessStore.errorMessage ?? "")
                    }
            }
            .tabItem {
                Label("Fitness", systemImage: "figure.strengthtraining.traditional")
            }
            .tag(1)
        }
        .onChange(of: reminders.navigationRequest, initial: true) { _, request in
            if request != nil { selectedTab = 1 }
        }
    }
}

struct ProjectListView: View {
    @EnvironmentObject private var store: ProjectStore
    @State private var isCreatingProject = false

    var body: some View {
        List {
            if store.projects.isEmpty {
                ContentUnavailableView("No projects yet", systemImage: "music.mic")
            } else {
                Section("Projects") {
                    ForEach(store.projects) { project in
                        Button {
                            store.selectProject(project)
                        } label: {
                            ProjectRow(project: project)
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                store.deleteProject(project)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isCreatingProject = true
                } label: {
                    Label("New Project", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $isCreatingProject) {
            NavigationStack {
                ProjectSetupView {
                    isCreatingProject = false
                }
                .navigationTitle("New Project")
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Cancel") {
                            isCreatingProject = false
                        }
                    }
                }
            }
        }
    }
}

struct ProjectRow: View {
    let project: LyricalProject

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(project.title)
                .font(.headline)
                .foregroundStyle(.primary)
            Text("\(project.completedCount) of \(project.activeSegments.count) clip lines starred")
                .font(.caption)
                .foregroundStyle(.secondary)
            ProgressView(value: project.progress)
        }
        .padding(.vertical, 6)
    }
}

struct ProjectWorkspaceView: View {
    @EnvironmentObject private var store: ProjectStore
    @StateObject private var exporter = ExportCoordinator()
    let project: LyricalProject

    var body: some View {
        let currentProject = store.project ?? project
        DashboardView(project: currentProject)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        store.closeProject()
                    } label: {
                        Label("Projects", systemImage: "chevron.left")
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            Task {
                                await exporter.export(project: currentProject, audioURL: store.audioURL(for: currentProject), takeURL: store.takeURL(for:))
                            }
                        } label: {
                            Label("Cut Video", systemImage: "scissors")
                        }

                        Button {
                            Task {
                                await exporter.exportUncut(project: currentProject, takeURL: store.takeURL(for:))
                            }
                        } label: {
                            Label("Uncut Takes", systemImage: "film")
                        }
                    } label: {
                        Label("Export", systemImage: "square.and.arrow.up")
                    }
                    .disabled(currentProject.completedCount == 0 || exporter.isExporting)
                }
            }
            .alert("Export", isPresented: Binding(get: {
                exporter.message != nil
            }, set: { _ in
                exporter.message = nil
            })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(exporter.message ?? "")
            }
            .sheet(item: Binding(get: {
                exporter.exportedURL.map(ShareURL.init(url:))
            }, set: { _ in
                exporter.exportedURL = nil
            })) { shareURL in
                ShareSheet(items: [shareURL.url])
            }
    }
}

struct ProjectSetupView: View {
    @EnvironmentObject private var store: ProjectStore
    var onDone: (() -> Void)? = nil
    @State private var title = ""
    @State private var audioURL: URL?
    @State private var lyricsFileName: String?
    @State private var lrcText = ""
    @State private var pendingImporter: Importer?
    @State private var isImporterPresented = false

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Create a project")
                    .font(.largeTitle.bold())
                Text("Import a song and timestamped LRC or TTML lyrics to split recording into lyric-sized takes.")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }

            TextField("Project name", text: $title)
                .textFieldStyle(.roundedBorder)

            VStack(alignment: .leading, spacing: 8) {
                Button {
                    presentImporter(.audio)
                } label: {
                    Label(audioURL == nil ? "Choose MP3 or WAV" : "Change Song", systemImage: "waveform")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                if let audioURL {
                    Label(audioURL.lastPathComponent, systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.green)
                        .lineLimit(1)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Button {
                    presentImporter(.lyrics)
                } label: {
                    Label(lrcText.isEmpty ? "Choose Lyrics" : "Change Lyrics", systemImage: "text.quote")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                if let lyricsFileName {
                    Label("\(lyricsFileName) • \(LRCParser.parse(lrcText).count) lines", systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.green)
                        .lineLimit(1)
                }
            }

            Button {
                guard let audioURL else { return }
                Task {
                    await store.createProject(title: title, audioSourceURL: audioURL, lrcText: lrcText)
                    onDone?()
                }
            } label: {
                Label("Build Segment Timeline", systemImage: "sparkles")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(audioURL == nil || lrcText.isEmpty)

            Spacer()
        }
        .padding()
        .fileImporter(
            isPresented: $isImporterPresented,
            allowedContentTypes: pendingImporter?.allowedTypes ?? []
        ) { result in
            handleImport(result)
        }
    }

    private func presentImporter(_ importer: Importer) {
        pendingImporter = importer
        isImporterPresented = true
    }

    private func handleImport(_ result: Result<URL, Error>) {
        guard let pendingImporter else { return }
        defer {
            self.pendingImporter = nil
            isImporterPresented = false
        }

        do {
            let url = try result.get()
            switch pendingImporter {
            case .audio:
                audioURL = url
            case .lyrics:
                let access = url.startAccessingSecurityScopedResource()
                defer {
                    if access { url.stopAccessingSecurityScopedResource() }
                }
                lrcText = try String(contentsOf: url, encoding: .utf8)
                lyricsFileName = url.lastPathComponent
            }
        } catch {
            store.errorMessage = error.localizedDescription
        }
    }

    private enum Importer {
        case audio
        case lyrics

        var allowedTypes: [UTType] {
            switch self {
            case .audio: [.mp3, .wav, .audio]
            case .lyrics: [.lrcLyrics, .ttmlLyrics, .xml, .plainText, .text]
            }
        }
    }
}

struct DashboardView: View {
    @EnvironmentObject private var store: ProjectStore
    let project: LyricalProject

    var body: some View {
        let currentProject = store.project ?? project
        List {
            Section {
                ProgressView(value: currentProject.progress) {
                    Text("\(currentProject.completedCount) of \(currentProject.activeSegments.count) clip lines perfected")
                }
                .padding(.vertical, 8)
            }

            Section {
                NavigationLink {
                    ProjectTimelineView(project: currentProject)
                } label: {
                    Label("Timeline & 30 Second Clip", systemImage: "slider.horizontal.3")
                }
            }

            Section("Segments") {
                ForEach(displaySegments(for: currentProject)) { segment in
                    NavigationLink {
                        SegmentDetailView(segment: segment)
                    } label: {
                        SegmentRow(segment: segment)
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(role: .destructive) {
                    store.resetProject()
                } label: {
                    Label("Reset", systemImage: "trash")
                }
            }
        }
    }

    private func displaySegments(for project: LyricalProject) -> [LyricSegment] {
        project.segments
            .map(project.timelineSegment)
            .filter { $0.endTime > project.clipStart && $0.startTime < project.clipEnd }
    }
}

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
        List {
            Section {
                VStack(alignment: .leading, spacing: 14) {
                    if let audioURL = store.audioURL {
                        SongAudioScrubber(player: player, audioURL: audioURL, project: draft)
                    }

                    if let segment = currentLyricSegment {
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

                    if visibleSegmentIndices.isEmpty {
                        ContentUnavailableView("No lyric lines in this clip", systemImage: "timeline.selection")
                    } else if let audioURL = store.audioURL {
                        ForEach(visibleSegmentIndices, id: \.self) { index in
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
                            if index != visibleSegmentIndices.last {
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
                if draft.activeSegments.isEmpty {
                    ContentUnavailableView("No lines in this clip", systemImage: "timeline.selection")
                } else {
                    ForEach(draft.activeSegments) { segment in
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

    private var currentLyricSegment: LyricSegment? {
        draft.activeSegments.first { currentPreviewTime >= $0.startTime && currentPreviewTime <= $0.endTime }
    }
}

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

struct ClipLinePreviewRow: View {
    let segment: LyricSegment
    let index: Int
    let onPlay: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onPlay) {
                Image(systemName: "play.fill")
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.borderedProminent)
            .clipShape(Circle())

            VStack(alignment: .leading, spacing: 4) {
                Text("\(index + 1). \(segment.text)")
                    .font(.headline)
                    .lineLimit(2)
                Text("\(format(segment.startTime)) - \(format(segment.endTime)) • \(String(format: "%.2fs", segment.duration))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 8)
    }
}

struct SegmentSequenceTimeline: View {
    @Binding var project: LyricalProject
    @Binding var pixelsPerSecond: CGFloat
    let currentTime: TimeInterval
    let onChange: () -> Void
    @State private var boundaryDragStart: (index: Int, cut: TimeInterval)?
    @State private var pinchStartScale: CGFloat?

    var body: some View {
        let duration = max(project.songEndTime, project.clipEnd, 1)
        let width = max(CGFloat(duration) * pixelsPerSecond, 520)

        ScrollView(.horizontal, showsIndicators: true) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(0.12))
                    .frame(width: width, height: 126)

                ForEach(Array(project.segments.enumerated()), id: \.element.id) { index, segment in
                    segmentBlock(index: index, segment: segment)
                }

                ForEach(1..<project.segments.count, id: \.self) { index in
                    boundaryHandle(index: index)
                }

                Rectangle()
                    .fill(Color.red)
                    .frame(width: 3, height: 118)
                    .offset(x: CGFloat(currentTime) * pixelsPerSecond, y: 4)
            }
            .frame(width: width, height: 126)
            .padding(.vertical, 4)
        }
        .simultaneousGesture(zoomGesture)
    }

    private func segmentBlock(index: Int, segment: LyricSegment) -> some View {
        let adjusted = project.timelineSegment(segment)
        let x = CGFloat(adjusted.startTime) * pixelsPerSecond
        let w = max(CGFloat(adjusted.duration) * pixelsPerSecond, 34)
        let included = adjusted.endTime > project.clipStart && adjusted.startTime < project.clipEnd
        return VStack(alignment: .leading, spacing: 4) {
            Text(segment.text)
                .font(.caption)
                .lineLimit(2)
                .foregroundStyle(.white)
            Text("\(format(adjusted.startTime)) - \(format(adjusted.endTime))")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.white.opacity(0.78))
        }
        .padding(.horizontal, 8)
        .frame(width: w, height: 72, alignment: .leading)
        .background(index.isMultiple(of: 2) ? Color.blue.opacity(included ? 0.72 : 0.32) : Color.teal.opacity(included ? 0.72 : 0.32), in: RoundedRectangle(cornerRadius: 7))
        .offset(x: x, y: 27)
    }

    private func boundaryHandle(index: Int) -> some View {
        let x = CGFloat(project.segments[index].startTime) * pixelsPerSecond
        return timelineHandle(color: .blue, height: 82)
            .offset(x: x - 10, y: 22)
            .gesture(boundaryGesture(index: index))
    }

    private func boundaryGesture(index: Int) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard project.segments.indices.contains(index),
                      project.segments.indices.contains(index - 1)
                else { return }
                if boundaryDragStart?.index != index {
                    boundaryDragStart = (index, project.segments[index].startTime)
                }
                let delta = TimeInterval(value.translation.width / pixelsPerSecond)
                let currentCut = boundaryDragStart?.cut ?? project.segments[index].startTime
                let lower = project.segments[index - 1].startTime + 0.25
                let upper = project.segments[index].endTime - 0.25
                let cut = min(max(currentCut + delta, lower), upper)
                project.segments[index - 1].endTime = cut
                project.segments[index].startTime = cut
                onChange()
            }
            .onEnded { _ in boundaryDragStart = nil }
    }

    private var zoomGesture: some Gesture {
        MagnificationGesture()
            .onChanged { scale in
                if pinchStartScale == nil {
                    pinchStartScale = pixelsPerSecond
                }
                pixelsPerSecond = min(140, max(8, (pinchStartScale ?? pixelsPerSecond) * scale))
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

struct AdvancedTimelineEditor: View {
    @Binding var project: LyricalProject
    @Binding var visibleStart: TimeInterval
    @Binding var visibleDuration: TimeInterval
    let currentTime: TimeInterval
    let onChange: () -> Void
    @State private var clipDragStart: TimeInterval?
    @State private var pinchStartDuration: TimeInterval?

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let total = max(project.songEndTime, project.clipEnd, 1)
            let visibleEnd = visibleStart + visibleDuration

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(0.12))

                ruler(width: width)

                ForEach(Array(project.segments.enumerated()), id: \.element.id) { index, segment in
                    let adjusted = project.timelineSegment(segment)
                    let startX = x(for: adjusted.startTime, width: width)
                    let endX = x(for: adjusted.endTime, width: width)
                    if adjusted.endTime >= visibleStart && adjusted.startTime <= visibleEnd {
                        RoundedRectangle(cornerRadius: 5)
                            .fill(index.isMultiple(of: 2) ? Color.blue.opacity(0.50) : Color.teal.opacity(0.50))
                            .frame(width: max(endX - startX, 4), height: 34)
                            .offset(x: startX, y: 62)
                            .overlay(alignment: .leading) {
                                Text(segment.text)
                                    .font(.caption2)
                                    .lineLimit(1)
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .frame(width: max(endX - startX, 4), alignment: .leading)
                                    .offset(x: startX, y: 62)
                            }
                    }
                }

                ForEach(1..<project.segments.count, id: \.self) { index in
                    let cut = project.segments[index].startTime
                    if cut >= visibleStart && cut <= visibleEnd {
                        boundaryHandle
                            .offset(x: x(for: cut, width: width) - 10, y: 52)
                            .gesture(boundaryGesture(index: index, width: width))
                    }
                }

                clipWindow(width: width)

                Rectangle()
                    .fill(Color.red)
                    .frame(width: 3, height: 142)
                    .offset(x: x(for: currentTime, width: width), y: 10)

                HStack {
                    Text(format(visibleStart))
                    Spacer()
                    Text(format(visibleEnd))
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .offset(y: 148)
            }
            .contentShape(Rectangle())
            .simultaneousGesture(zoomGesture(total: total))
            .onChange(of: visibleStart) { _, _ in clampVisible(total: total) }
            .onChange(of: visibleDuration) { _, _ in clampVisible(total: total) }
        }
    }

    private func ruler(width: CGFloat) -> some View {
        let tickCount = 6
        return ZStack(alignment: .leading) {
            ForEach(0...tickCount, id: \.self) { tick in
                let x = CGFloat(tick) / CGFloat(tickCount) * width
                Rectangle()
                    .fill(Color.secondary.opacity(0.25))
                    .frame(width: 1, height: tick.isMultiple(of: 2) ? 136 : 118)
                    .offset(x: x, y: 16)
            }
            Text("drag blue handles to resize segments")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .offset(x: 6, y: 36)
        }
    }

    private func clipWindow(width: CGFloat) -> some View {
        let startX = x(for: project.clipStart, width: width)
        let endX = x(for: project.clipEnd, width: width)
        return ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.yellow.opacity(0.16))
                .strokeBorder(Color.yellow, lineWidth: 3)
                .frame(width: max(endX - startX, 30), height: 126)
                .offset(x: startX, y: 18)
                .gesture(moveClipGesture(width: width))

            cropHandle
                .offset(x: max(0, startX - 10), y: 28)
                .gesture(cropGesture(.leading, width: width))

            cropHandle
                .offset(x: min(width - 20, endX - 10), y: 28)
                .gesture(cropGesture(.trailing, width: width))
        }
    }

    private var cropHandle: some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(Color.yellow)
            .frame(width: 20, height: 106)
            .overlay {
                Capsule()
                    .fill(Color.black.opacity(0.35))
                    .frame(width: 3, height: 42)
            }
            .shadow(radius: 2)
    }

    private var boundaryHandle: some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(Color.blue)
            .frame(width: 20, height: 54)
            .overlay {
                Capsule()
                    .fill(Color.white.opacity(0.85))
                    .frame(width: 3, height: 26)
            }
            .shadow(radius: 2)
    }

    private func x(for time: TimeInterval, width: CGFloat) -> CGFloat {
        CGFloat((time - visibleStart) / visibleDuration) * width
    }

    private func time(for x: CGFloat, width: CGFloat) -> TimeInterval {
        visibleStart + TimeInterval(min(max(x, 0), width) / width) * visibleDuration
    }

    private func moveClipGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if clipDragStart == nil {
                    clipDragStart = project.clipStart
                }
                let delta = TimeInterval((value.translation.width / width)) * visibleDuration
                let maxStart = max(0, project.songEndTime - project.clipDuration)
                project.clipStart = min(max((clipDragStart ?? project.clipStart) + delta, 0), maxStart)
                onChange()
            }
            .onEnded { _ in clipDragStart = nil }
    }

    private func cropGesture(_ edge: Edge, width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let newTime = time(for: value.location.x, width: width)
                if edge == .leading {
                    let start = min(max(newTime, 0), project.clipEnd - 5)
                    project.clipDuration = project.clipEnd - start
                    project.clipStart = start
                } else {
                    let end = max(project.clipStart + 5, min(newTime, project.songEndTime))
                    project.clipDuration = min(60, end - project.clipStart)
                }
                onChange()
            }
    }

    private func boundaryGesture(index: Int, width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard project.segments.indices.contains(index),
                      project.segments.indices.contains(index - 1)
                else { return }
                let sourceCut = time(for: value.location.x, width: width)
                let lower = project.segments[index - 1].startTime + 0.25
                let upper = project.segments[index].endTime - 0.25
                let cut = min(max(sourceCut, lower), upper)
                project.segments[index - 1].endTime = cut
                project.segments[index].startTime = cut
                onChange()
            }
    }

    private func zoomGesture(total: TimeInterval) -> some Gesture {
        MagnificationGesture()
            .onChanged { scale in
                if pinchStartDuration == nil {
                    pinchStartDuration = visibleDuration
                }
                let center = visibleStart + visibleDuration / 2
                let newDuration = min(max((pinchStartDuration ?? visibleDuration) / TimeInterval(scale), 6), max(total, 6))
                visibleDuration = newDuration
                visibleStart = center - newDuration / 2
                clampVisible(total: total)
            }
            .onEnded { _ in pinchStartDuration = nil }
    }

    private func clampVisible(total: TimeInterval) {
        visibleDuration = min(max(visibleDuration, 6), max(total, 6))
        visibleStart = min(max(visibleStart, 0), max(0, total - visibleDuration))
    }
}

struct ClipTimelineEditor: View {
    @Binding var project: LyricalProject
    let currentTime: TimeInterval
    let onChange: () -> Void
    @State private var dragMode: DragMode?

    private enum DragMode {
        case move(start: TimeInterval, x: CGFloat)
        case start
        case end
    }

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let total = max(project.songEndTime, project.clipEnd, 1)
            let clipX = CGFloat(project.clipStart / total) * width
            let clipWidth = max(CGFloat(project.clipDuration / total) * width, 36)
            let playheadX = CGFloat(min(max(currentTime, 0), total) / total) * width

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(0.15))

                ForEach(project.segments.map(project.timelineSegment)) { segment in
                    let startX = CGFloat(segment.startTime / total) * width
                    let segmentWidth = max(CGFloat(segment.duration / total) * width, 2)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.accentColor.opacity(0.55))
                        .frame(width: segmentWidth, height: 18)
                        .offset(x: startX)
                }

                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.yellow, lineWidth: 3)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.yellow.opacity(0.16)))
                    .frame(width: clipWidth)
                    .offset(x: clipX)
                    .gesture(moveGesture(width: width, total: total))

                handle
                    .offset(x: max(0, clipX - 10))
                    .gesture(edgeGesture(.leading, width: width, total: total))

                handle
                    .offset(x: min(width - 20, clipX + clipWidth - 10))
                    .gesture(edgeGesture(.trailing, width: width, total: total))

                Rectangle()
                    .fill(Color.red)
                    .frame(width: 3)
                    .offset(x: playheadX)
            }
            .contentShape(Rectangle())
        }
    }

    private var handle: some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(Color.yellow)
            .frame(width: 20, height: 54)
            .overlay {
                Capsule()
                    .fill(Color.black.opacity(0.35))
                    .frame(width: 3, height: 30)
            }
            .shadow(radius: 2)
    }

    private func moveGesture(width: CGFloat, total: TimeInterval) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if dragMode == nil {
                    dragMode = .move(start: project.clipStart, x: value.startLocation.x)
                }
                guard case let .move(start, x) = dragMode else { return }
                let delta = TimeInterval((value.location.x - x) / width) * total
                project.clipStart = max(0, min(start + delta, max(0, total - project.clipDuration)))
                onChange()
            }
            .onEnded { _ in dragMode = nil }
    }

    private func edgeGesture(_ edge: Edge, width: CGFloat, total: TimeInterval) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if dragMode == nil {
                    dragMode = edge == .leading ? .start : .end
                }
                let time = TimeInterval(min(max(value.location.x, 0), width) / width) * total
                if edge == .leading {
                    let newStart = min(max(0, time), project.clipEnd - 5)
                    project.clipDuration = project.clipEnd - newStart
                    project.clipStart = newStart
                } else {
                    let newEnd = max(project.clipStart + 5, min(time, total))
                    project.clipDuration = min(60, newEnd - project.clipStart)
                }
                onChange()
            }
            .onEnded { _ in dragMode = nil }
    }
}

struct LyricOffsetTimeline: View {
    @Binding var offset: TimeInterval
    let onChange: () -> Void

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let normalized = CGFloat((offset + 10) / 20)
            let handleX = min(max(normalized * width, 10), width - 10)

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(0.15))

                Rectangle()
                    .fill(Color.secondary.opacity(0.35))
                    .frame(width: 2)
                    .offset(x: width / 2)

                Capsule()
                    .fill(Color.accentColor.opacity(0.25))
                    .frame(width: abs(handleX - width / 2), height: 14)
                    .offset(x: min(handleX, width / 2))

                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 28, height: 28)
                    .offset(x: handleX - 14)

                VStack {
                    Spacer()
                    HStack {
                        Text("earlier")
                        Spacer()
                        Text("lyrics \(signedFormat(offset))")
                            .font(.caption.bold().monospacedDigit())
                        Spacer()
                        Text("later")
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 4)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let x = min(max(value.location.x, 0), width)
                        offset = TimeInterval(x / width) * 20 - 10
                        onChange()
                    }
            )
        }
    }
}

struct SegmentRow: View {
    let segment: LyricSegment

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(statusColor)
                .frame(width: 12, height: 12)

            VStack(alignment: .leading, spacing: 4) {
                Text(segment.text)
                    .lineLimit(2)
                if notePreview.isEmpty == false {
                    Label {
                        Text(notePreview)
                            .lineLimit(2)
                    } icon: {
                        Image(systemName: "note.text")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Text("\(format(segment.startTime)) - \(format(segment.endTime)) • \(segment.status.label)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text("\(segment.takes.count)")
                .font(.caption.bold())
                .foregroundStyle(.secondary)
        }
    }

    private var statusColor: Color {
        switch segment.status {
        case .empty: .gray
        case .recorded: .orange
        case .perfected: .green
        }
    }

    private var notePreview: String {
        segment.notes.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct SegmentDetailView: View {
    @EnvironmentObject private var store: ProjectStore
    @StateObject private var player = AudioPreviewPlayer()
    @StateObject private var exporter = ExportCoordinator()
    let segment: LyricSegment

    private var currentProject: LyricalProject? {
        store.project
    }

    private var currentSegment: LyricSegment {
        guard let project = currentProject,
              let sourceSegment = project.segments.first(where: { $0.id == segment.id })
        else { return segment }
        return project.timelineSegment(sourceSegment)
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Text(currentSegment.text)
                        .font(.title3.bold())

                    if let audioURL = store.audioURL {
                        LineAudioPlayerView(player: player, audioURL: audioURL, segment: currentSegment)
                    }
                }
                .padding(.vertical, 4)
            }

            Section {
                NavigationLink {
                    RecordingStudioView(segment: currentSegment)
                } label: {
                    Label("Record New Take", systemImage: "record.circle")
                }

                Button {
                    Task {
                        await exporter.export(segment: currentSegment, takeURL: store.takeURL(for:))
                    }
                } label: {
                    Label("Export Cut Starred Clip", systemImage: "scissors")
                }
                .disabled(currentSegment.starredTakeID == nil || exporter.isExporting)

                Button {
                    Task {
                        await exporter.exportUncut(segment: currentSegment, takeURL: store.takeURL(for:))
                    }
                } label: {
                    Label("Export Full Starred Clip", systemImage: "film")
                }
                .disabled(currentSegment.starredTakeID == nil || exporter.isExporting)
            }

            Section("Notes") {
                TextEditor(text: Binding(
                    get: { currentSegment.notes },
                    set: { store.updateSegmentNotes($0, for: currentSegment) }
                ))
                .frame(minHeight: 110)
            }

            Section("Recording Window") {
                LeadInOutControl(segment: currentSegment)
                Toggle(isOn: Binding(
                    get: { currentSegment.isGuideAudioMuted },
                    set: { store.updateSegmentGuideAudioMuted($0, for: currentSegment) }
                )) {
                    Label("Mute guide audio while recording", systemImage: "speaker.slash")
                }
            }

            Section("Takes") {
                if currentSegment.takes.isEmpty {
                    ContentUnavailableView("No takes yet", systemImage: "video.badge.plus")
                } else {
                    ForEach(currentSegment.takes) { take in
                        TakeRow(segment: currentSegment, take: take)
                    }
                    .onDelete { offsets in
                        for index in offsets {
                            store.deleteTake(currentSegment.takes[index], from: currentSegment)
                        }
                    }
                }
            }
        }
        .navigationTitle("Line \(segment.order + 1)")
        .onDisappear {
            player.stop()
        }
        .alert("Export Clip", isPresented: Binding(get: {
            exporter.message != nil
        }, set: { _ in
            exporter.message = nil
        })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(exporter.message ?? "")
        }
        .sheet(item: Binding(get: {
            exporter.exportedURL.map(ShareURL.init(url:))
        }, set: { _ in
            exporter.exportedURL = nil
        })) { shareURL in
            ShareSheet(items: [shareURL.url])
        }
    }

}

struct LeadInOutControl: View {
    @EnvironmentObject private var store: ProjectStore
    let segment: LyricSegment

    private var maxLeadIn: TimeInterval {
        max(0, segment.startTime)
    }

    private var maxLeadOut: TimeInterval {
        guard let project = store.project else { return 0 }
        return max(0, project.songEndTime - segment.endTime)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            windowSlider(
                title: "Lead-in",
                value: segment.leadInDuration,
                rangeEnd: min(maxLeadIn, 10),
                update: { store.updateSegmentLeadIn($0, for: segment) }
            )

            windowSlider(
                title: "Lead-out",
                value: segment.leadOutDuration,
                rangeEnd: min(maxLeadOut, 10),
                update: { store.updateSegmentLeadOut($0, for: segment) }
            )

            Text("Recording captures the extra song audio around the lyric, while exports cut back to this segment's exact time slot.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func windowSlider(title: String, value: TimeInterval, rangeEnd: TimeInterval, update: @escaping (TimeInterval) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                Spacer()
                Text(String(format: "%.1fs", min(value, rangeEnd)))
                    .monospacedDigit()
            }
            Slider(
                value: Binding(
                    get: { min(value, rangeEnd) },
                    set: update
                ),
                in: 0...max(rangeEnd, 0.01),
                step: 0.5
            )
            .disabled(rangeEnd <= 0)
        }
    }
}

struct TimingEditor: View {
    @EnvironmentObject private var store: ProjectStore
    @State var segment: LyricSegment

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("\(format(segment.startTime)) - \(format(segment.endTime))")
                    .font(.headline.monospacedDigit())
                Spacer()
                Text("\(String(format: "%.2fs", segment.duration))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            SegmentTimingTimeline(segment: $segment, totalDuration: max(store.project?.songEndTime ?? segment.endTime, segment.endTime + 1))
                .frame(height: 72)

            Button("Save Timing") {
                store.updateSegment(segment)
            }
            .buttonStyle(.borderedProminent)
        }
    }
}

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

struct SegmentTimingTimeline: View {
    @Binding var segment: LyricSegment
    let totalDuration: TimeInterval
    @State private var draggingEdge: Edge?

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let total = max(totalDuration, segment.endTime, 1)
            let startX = CGFloat(segment.startTime / total) * width
            let endX = CGFloat(segment.endTime / total) * width

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(0.15))

                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.accentColor.opacity(0.22))
                    .frame(width: max(endX - startX, 24), height: 34)
                    .offset(x: startX)

                timingHandle
                    .offset(x: max(0, startX - 9))
                    .gesture(handleGesture(.leading, width: width, total: total))

                timingHandle
                    .offset(x: min(width - 18, endX - 9))
                    .gesture(handleGesture(.trailing, width: width, total: total))
            }
        }
    }

    private var timingHandle: some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(Color.accentColor)
            .frame(width: 18, height: 54)
            .overlay {
                Capsule()
                    .fill(Color.white.opacity(0.85))
                    .frame(width: 3, height: 26)
            }
    }

    private func handleGesture(_ edge: Edge, width: CGFloat, total: TimeInterval) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                draggingEdge = edge
                let time = TimeInterval(min(max(value.location.x, 0), width) / width) * total
                if edge == .leading {
                    segment.startTime = min(max(0, time), segment.endTime - 0.25)
                } else {
                    segment.endTime = max(segment.startTime + 0.25, min(time, total))
                }
            }
            .onEnded { _ in draggingEdge = nil }
    }
}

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

struct RecordProgressButton: View {
    let progress: Double
    let isRecording: Bool
    let isPaused: Bool
    let isCountingDown: Bool

    var body: some View {
        ZStack {
            Circle()
                .stroke(.white.opacity(0.45), lineWidth: 6)
                .frame(width: 84, height: 84)

            Circle()
                .trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(.red, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: 84, height: 84)

            Circle()
                .fill(isRecording ? Color.red : Color.white)
                .frame(width: isRecording ? 54 : 62, height: isRecording ? 54 : 62)
                .overlay {
                    if isPaused {
                        Image(systemName: "play.fill")
                            .font(.title2.bold())
                            .foregroundStyle(.red)
                    } else if isRecording {
                        Image(systemName: "pause.fill")
                            .font(.title2.bold())
                            .foregroundStyle(.white)
                    } else if isCountingDown {
                        ProgressView()
                    }
                }
                .animation(.snappy, value: isRecording)
        }
    }
}

struct ScreenFlashOverlay: View {
    var body: some View {
        ZStack {
            Color.white.opacity(0.16)

            Rectangle()
                .stroke(Color.white, lineWidth: 46)
                .blur(radius: 1)

            Rectangle()
                .stroke(Color.white.opacity(0.86), lineWidth: 92)
                .blur(radius: 18)

            Rectangle()
                .stroke(Color.white.opacity(0.48), lineWidth: 150)
                .blur(radius: 38)
        }
    }
}

struct KaraokeLyricView: View {
    let segment: LyricSegment
    let currentTime: TimeInterval
    var font: Font = .title2.bold()
    var baseColor: Color = .white
    var highlightColor: Color = .yellow

    var body: some View {
        if segment.words.isEmpty {
            Text(segment.text)
                .font(font)
                .multilineTextAlignment(.center)
                .foregroundStyle(baseColor)
                .frame(maxWidth: .infinity)
        } else {
            Text(attributedText)
                .font(font)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
    }

    private var attributedText: AttributedString {
        var result = AttributedString()
        for (index, word) in segment.words.enumerated() {
            var piece = AttributedString(word.text + (index == segment.words.count - 1 ? "" : " "))
            piece.foregroundColor = currentTime >= word.time ? highlightColor : baseColor
            piece.backgroundColor = currentTime >= word.time ? highlightColor.opacity(0.18) : .clear
            result.append(piece)
        }
        return result
    }
}

struct TakeRow: View {
    @EnvironmentObject private var store: ProjectStore
    let segment: LyricSegment
    let take: Take
    @State private var isPreviewingFullTake = false

    var body: some View {
        HStack {
            Button {
                isPreviewingFullTake = true
            } label: {
                Label(take.createdAt.formatted(date: .abbreviated, time: .shortened), systemImage: "play.rectangle")
            }

            Spacer()

            Button {
                store.starTake(take, for: segment)
            } label: {
                Image(systemName: segment.starredTakeID == take.id ? "star.fill" : "star")
            }
            .buttonStyle(.borderless)

            Button(role: .destructive) {
                store.deleteTake(take, from: segment)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
        }
        .sheet(isPresented: $isPreviewingFullTake) {
            AutoRotatingVideoPlayer(url: store.takeURL(for: take))
                .ignoresSafeArea()
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                store.deleteTake(take, from: segment)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }
}

struct AutoRotatingVideoPlayer: View {
    let url: URL
    @State private var player: AVPlayer
    @State private var rotateForPortrait = false

    init(url: URL) {
        self.url = url
        _player = State(initialValue: AVPlayer(url: url))
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black
                VideoPlayer(player: player)
                    .aspectRatio(contentMode: .fit)
                    .rotationEffect(.degrees(rotateForPortrait ? 90 : 0))
                    .frame(
                        width: rotateForPortrait ? proxy.size.height : proxy.size.width,
                        height: rotateForPortrait ? proxy.size.width : proxy.size.height
                    )
                    .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
            }
        }
        .task(id: url) {
            rotateForPortrait = await Self.needsPreviewRotation(url: url)
            player.replaceCurrentItem(with: AVPlayerItem(url: url))
            player.play()
        }
        .onDisappear {
            player.pause()
        }
    }

    private static func needsPreviewRotation(url: URL) async -> Bool {
        let asset = AVURLAsset(url: url)
        guard let videoTrack = try? await asset.loadTracks(withMediaType: .video).first,
              let naturalSize = try? await videoTrack.load(.naturalSize),
              let preferredTransform = try? await videoTrack.load(.preferredTransform)
        else { return false }

        let displayRect = CGRect(origin: .zero, size: naturalSize)
            .applying(preferredTransform)
            .standardized
        return displayRect.width > displayRect.height
    }
}

struct FitnessHomeView: View {
    @EnvironmentObject private var fitness: FitnessStore
    @State private var calendarMonth = Date()
    @State private var selectedDate = Date()

    var body: some View {
        List {
            Section {
                HStack {
                    Button {
                        moveSelectedDate(by: -1)
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(selectedDate.formatted(.dateTime.weekday(.wide).month(.wide).day().year()))
                            .font(.headline)
                        Text("Fitness summary")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button {
                        moveSelectedDate(by: 1)
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                FitnessWeekCard(progress: fitness.progress(forWeekContaining: selectedDate), streak: fitness.weeklyStreak, nextLift: fitness.nextLiftKind)
                FitnessDailyChecklistView(date: selectedDate)
            }

            Section("Track") {
                NavigationLink {
                    WorkoutDashboardView()
                } label: {
                    Label("Workout", systemImage: "dumbbell")
                }

                NavigationLink {
                    NutritionDashboardView()
                } label: {
                    Label("Food", systemImage: "fork.knife")
                }

                NavigationLink {
                    WeightDashboardView()
                } label: {
                    Label("Weight", systemImage: "scalemass")
                }
            }

            Section("Rest Timer") {
                RestTimerView()
            }

            Section("Calendar") {
                FitnessCalendarView(month: $calendarMonth, selectedDate: $selectedDate)
            }

            Section("Settings") {
                NavigationLink {
                    FitnessSettingsView()
                } label: {
                    Label("Fitness Settings", systemImage: "gearshape")
                }
            }

            Section("Recent Activity") {
                let recent = fitness.recentActivity()
                if recent.isEmpty {
                    ContentUnavailableView("No activity logged", systemImage: "calendar.badge.plus")
                } else {
                    ForEach(recent) { item in
                        FitnessActivityRow(item: item)
                    }
                }
            }
        }
    }

    private func moveSelectedDate(by days: Int) {
        selectedDate = Calendar.current.date(byAdding: .day, value: days, to: selectedDate) ?? selectedDate
        calendarMonth = selectedDate
    }
}

struct FitnessWeekCard: View {
    let progress: FitnessWeekProgress
    let streak: Int
    let nextLift: FitnessWorkoutKind

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Weekly checklist")
                        .font(.headline)
                    Text("Mon-Sun • next lift: \(nextLift.label)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(streak)")
                        .font(.title2.bold().monospacedDigit())
                    Text("week streak")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            checklistRow(title: "Lifting sessions", value: progress.liftCount, goal: 3, icon: "dumbbell")
            checklistRow(title: "Running", value: progress.runCount, goal: 1, icon: "figure.run")
        }
        .padding(.vertical, 4)
    }

    private func checklistRow(title: String, value: Int, goal: Int, icon: String, optional: Bool = false) -> some View {
        HStack(spacing: 12) {
            Image(systemName: value >= goal ? "checkmark.circle.fill" : icon)
                .foregroundStyle(value >= goal ? .green : .secondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(title)
                    Spacer()
                    Text(optional ? "\(value)" : "\(min(value, goal))/\(goal)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                ProgressView(value: Double(min(value, goal)), total: Double(goal))
            }
        }
    }
}

struct FitnessDailyChecklistView: View {
    @EnvironmentObject private var fitness: FitnessStore
    let date: Date

    var body: some View {
        let summary = fitness.nutritionSummary(on: date)
        let goals = fitness.nutritionGoals(on: date)
        let workouts = fitness.workouts(on: date)

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Daily checklist")
                    .font(.headline)
                Spacer()
                Text("\(summary.foodCount) foods")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            dailyNutritionRow(
                title: "Calories",
                value: "\(summary.calories)",
                goal: goals.dailyCalories.map(Double.init),
                current: Double(summary.calories)
            )
            dailyNutritionRow(
                title: "Protein",
                value: "\(Self.valueLabel(summary.proteinGrams))g",
                goal: goals.dailyProteinGrams,
                current: summary.proteinGrams
            )
            Divider()

            if workouts.isEmpty {
                Label("No workout logged", systemImage: "circle")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(workouts) { workout in
                    Label(workout.templateName, systemImage: workout.kind.isLift ? "dumbbell" : "figure.run")
                        .font(.subheadline)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func dailyNutritionRow(title: String, value: String, goal: Double?, current: Double) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title)
                Spacer()
                if let goal {
                    let remaining = goal - current
                    Text(remaining >= 0 ? "\(value) • \(Self.valueLabel(remaining)) left" : "\(value) • \(Self.valueLabel(abs(remaining))) over")
                        .foregroundStyle(.secondary)
                } else {
                    Text(value)
                        .foregroundStyle(.secondary)
                }
            }
            if let goal, goal > 0 {
                ProgressView(value: min(current, goal), total: goal)
            }
        }
    }

    private static func valueLabel(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(value))" : String(format: "%.1f", value)
    }
}

struct LiftChoiceView: View {
    @EnvironmentObject private var fitness: FitnessStore

    var body: some View {
        List {
            Section("Lift") {
                NavigationLink {
                    WorkoutEditorView(workout: fitness.draftWorkout(kind: .liftA))
                } label: {
                    Label("Workout A", systemImage: "a.circle")
                }

                NavigationLink {
                    WorkoutEditorView(workout: fitness.draftWorkout(kind: .liftB))
                } label: {
                    Label("Workout B", systemImage: "b.circle")
                }
            }
        }
        .navigationTitle("Choose Lift")
    }
}

struct WorkoutDashboardView: View {
    @EnvironmentObject private var fitness: FitnessStore

    var body: some View {
        List {
            Section("Log Workout") {
                NavigationLink {
                    WorkoutEditorView(workout: fitness.draftWorkout(kind: fitness.nextLiftKind))
                } label: {
                    Label("Next Lift: \(fitness.nextLiftKind.label)", systemImage: "dumbbell")
                }

                NavigationLink {
                    LiftChoiceView()
                } label: {
                    Label("Choose Workout A or B", systemImage: "list.bullet")
                }

                NavigationLink {
                    WorkoutEditorView(workout: fitness.draftWorkout(kind: .run))
                } label: {
                    Label("Run", systemImage: "figure.run")
                }

            }

            Section("Progress") {
                NavigationLink {
                    FitnessProgressionView()
                } label: {
                    Label("Workout Progress Graphs", systemImage: "chart.xyaxis.line")
                }
            }

            Section("History") {
                if fitness.workouts.isEmpty {
                    ContentUnavailableView("No workouts logged", systemImage: "calendar.badge.plus")
                } else {
                    ForEach(fitness.workouts) { workout in
                        NavigationLink {
                            WorkoutEditorView(workout: workout)
                        } label: {
                            FitnessWorkoutRow(workout: workout)
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                fitness.deleteWorkout(workout)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Workout")
    }
}

struct WorkoutEditorView: View {
    @EnvironmentObject private var fitness: FitnessStore
    @State var workout: FitnessWorkoutLog
    @State private var hasStartedAutosaving = false
    @State private var confirmRemoveAbs = false
    @State private var copiedWorkout = false
    @State private var accessoryToRemove: UUID?

    private var accessoryOptions: [FitnessAccessory] {
        FitnessAccessory.options(for: workout.kind)
    }

    var body: some View {
        Form {
            Section("Session") {
                DatePicker("Date", selection: $workout.date, displayedComponents: [.date, .hourAndMinute])
                if workout.kind.isRun {
                    RunMetricsEditor(workout: $workout)
                }
                TextField("Notes", text: $workout.notes, axis: .vertical)
                    .lineLimit(2...5)
            }

            if workout.exercises.contains(where: { !$0.isAbsExercise && $0.accessoryKind == nil }) {
                Section("Exercises") {
                    ForEach($workout.exercises) { $exercise in
                        if !exercise.isAbsExercise && exercise.accessoryKind == nil {
                            ExerciseLogEditor(exercise: $exercise)
                        }
                    }
                }
            }

            if !accessoryOptions.isEmpty || workout.exercises.contains(where: { $0.accessoryKind != nil }) {
                Section("Optional Exercises") {
                    ForEach($workout.exercises) { $exercise in
                        if exercise.accessoryKind != nil {
                            VStack(alignment: .leading) {
                                ExerciseLogEditor(exercise: $exercise)
                                Button(role: .destructive) {
                                    accessoryToRemove = exercise.id
                                } label: {
                                    Label("Remove Exercise", systemImage: "trash")
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                    ForEach(accessoryOptions) { accessory in
                        if !workout.exercises.contains(where: { $0.accessoryKind == accessory }) {
                            Button {
                                workout.exercises.append(accessory.makeExercise())
                            } label: {
                                Label("Add \(accessory.rawValue)", systemImage: "plus.circle")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            }

            Section("Abs") {
                if workout.exercises.contains(where: \.isAbsExercise) {
                    Text("2 sets · 10-15 reps")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    ForEach($workout.exercises) { $exercise in
                        if exercise.isAbsExercise {
                            ExerciseLogEditor(exercise: $exercise)
                        }
                    }
                    Button("Remove Abs", role: .destructive) {
                        confirmRemoveAbs = true
                    }
                } else {
                    Button {
                        workout.exercises.append(.machineCrunch())
                    } label: {
                        Label("Add Abs", systemImage: "plus.circle")
                    }
                }
            }
        }
        .navigationTitle(workout.templateName)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    UIPasteboard.general.string = workout.clipboardSummary
                    copiedWorkout = true
                } label: {
                    Image(systemName: copiedWorkout ? "checkmark" : "doc.on.doc")
                        .frame(width: 24, height: 24)
                }
                .accessibilityLabel(copiedWorkout ? "Workout copied" : "Copy workout")
                .help("Copy workout")
            }
        }
        .sensoryFeedback(.success, trigger: copiedWorkout)
        .task(id: copiedWorkout) {
            guard copiedWorkout else { return }
            do {
                try await Task.sleep(for: .seconds(2))
                copiedWorkout = false
            } catch { }
        }
        .confirmationDialog("Remove abs and its sets from this session?", isPresented: $confirmRemoveAbs, titleVisibility: .visible) {
            Button("Remove Abs", role: .destructive) {
                workout.exercises.removeAll(where: \.isAbsExercise)
            }
        }
        .confirmationDialog("Remove this exercise and its sets?", isPresented: Binding(
            get: { accessoryToRemove != nil },
            set: { if !$0 { accessoryToRemove = nil } }
        ), titleVisibility: .visible) {
            Button("Remove Exercise", role: .destructive) {
                if let id = accessoryToRemove {
                    workout.exercises.removeAll { $0.id == id }
                }
                accessoryToRemove = nil
            }
        }
        .onAppear {
            guard !hasStartedAutosaving else { return }
            workout.exercises.removeAll(where: \.isEmptyOptionalPlaceholder)
            fitness.saveWorkout(workout)
            hasStartedAutosaving = true
        }
        .onChange(of: workout) { _, newValue in
            guard hasStartedAutosaving else { return }
            fitness.saveWorkout(newValue)
        }
    }
}

struct RunMetricsEditor: View {
    @Binding var workout: FitnessWorkoutLog
    @State private var miles: String
    @State private var minutes: String
    @State private var seconds: String

    init(workout: Binding<FitnessWorkoutLog>) {
        _workout = workout
        let log = workout.wrappedValue
        _miles = State(initialValue: log.runDistanceMiles.map { String($0) } ?? "")
        _minutes = State(initialValue: log.effectiveRunPace.map { String($0 / 60) } ?? "")
        _seconds = State(initialValue: log.effectiveRunPace.map { String(format: "%02d", $0 % 60) } ?? "")
    }

    var body: some View {
        HStack {
            Text("Miles")
            TextField("0.0", text: Binding(get: { miles }, set: { input in
                var hasDecimal = false
                miles = String(input.filter { character in
                    if character == "." || character == "," {
                        guard !hasDecimal else { return false }
                        hasDecimal = true
                        return true
                    }
                    return "0123456789".contains(character)
                }.prefix(9)).replacingOccurrences(of: ",", with: ".")
                updateMetrics()
            }))
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
            .accessibilityLabel("Distance in miles")
        }
        HStack {
            Text("Pace per mile")
            Spacer()
            TextField("mm", text: Binding(get: { minutes }, set: { input in
                minutes = String(input.filter { "0123456789".contains($0) }.prefix(3))
                updateMetrics()
            }))
            .frame(width: 52)
            .accessibilityLabel("Pace minutes")
            Text(":")
            TextField("ss", text: Binding(get: { seconds }, set: { input in
                let digits = String(input.filter { "0123456789".contains($0) }.prefix(2))
                seconds = (Int(digits) ?? 0) > 59 ? "59" : digits
                updateMetrics()
            }))
            .frame(width: 44)
            .accessibilityLabel("Pace seconds")
        }
        .keyboardType(.numberPad)
        .multilineTextAlignment(.center)
        .monospacedDigit()
    }

    private func updateMetrics() {
        var updated = workout
        updated.runDistanceMiles = Double(miles)
        let pace = (Int(minutes) ?? 0) * 60 + (Int(seconds) ?? 0)
        updated.runPaceSecondsPerMile = pace > 0 ? pace : nil
        if let distance = updated.runDistanceMiles, pace > 0 {
            updated.durationMinutes = distance * Double(pace) / 60
        } else {
            updated.durationMinutes = nil
        }
        workout = updated
    }
}

struct ExerciseLogEditor: View {
    @Binding var exercise: FitnessExerciseLog

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Exercise", text: $exercise.name)
                .font(.headline)

            ForEach(exercise.sets.indices, id: \.self) { setIndex in
                HStack {
                    Text("\(setIndex + 1)")
                        .font(.caption.bold().monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 24)
                    OptionalDoubleField("Weight", value: $exercise.sets[setIndex].weight)
                    OptionalIntField("Reps", value: $exercise.sets[setIndex].reps)
                    Button(role: .destructive) {
                        exercise.sets.remove(at: setIndex)
                    } label: {
                        Image(systemName: "minus.circle.fill")
                    }
                    .disabled(exercise.sets.count <= 1)
                    .buttonStyle(.borderless)
                }
            }

            Button {
                exercise.sets.append(FitnessSetLog(id: UUID(), weight: nil, reps: nil, notes: ""))
            } label: {
                Label("Add Set", systemImage: "plus.circle")
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 6)
    }
}

struct OptionalDoubleField: View {
    let title: String
    @Binding var value: Double?

    init(_ title: String, value: Binding<Double?>) {
        self.title = title
        _value = value
    }

    var body: some View {
        TextField(title, text: Binding(
            get: { value.map { Self.format($0) } ?? "" },
            set: { value = Double($0) }
        ))
        .keyboardType(.decimalPad)
    }

    private static func format(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(value)) : String(format: "%.2f", value)
    }
}

struct OptionalIntField: View {
    let title: String
    @Binding var value: Int?

    init(_ title: String, value: Binding<Int?>) {
        self.title = title
        _value = value
    }

    var body: some View {
        TextField(title, text: Binding(
            get: { value.map(String.init) ?? "" },
            set: { value = Int($0) }
        ))
        .keyboardType(.numberPad)
    }
}

struct WeightDashboardView: View {
    @EnvironmentObject private var fitness: FitnessStore

    var body: some View {
        List {
            Section("Log") {
                NavigationLink {
                    BodyWeightEditorView()
                } label: {
                    Label("Log Weight", systemImage: "scalemass")
                }

                NavigationLink {
                    ProgressPhotosView()
                } label: {
                    Label("Progress Photos", systemImage: "photo.on.rectangle.angled")
                }
            }

            Section("Body Weight") {
                let points = fitness.bodyWeights
                    .sorted { $0.date < $1.date }
                    .map { FitnessProgressPoint(id: $0.id, date: $0.date, value: $0.pounds) }
                if points.isEmpty {
                    ContentUnavailableView("No weigh-ins", systemImage: "scalemass")
                } else {
                    ProgressionLineChart(points: points)
                        .frame(height: 220)
                }
            }

            Section("History") {
                if fitness.bodyWeights.isEmpty {
                    ContentUnavailableView("No weights logged", systemImage: "calendar.badge.plus")
                } else {
                    ForEach(fitness.bodyWeights) { log in
                        NavigationLink {
                            BodyWeightEditorView(log: log)
                        } label: {
                            BodyWeightRow(log: log)
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                fitness.deleteBodyWeight(log)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Weight")
    }
}

struct BodyWeightRow: View {
    let log: BodyWeightLog

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(Self.valueLabel(log.pounds)) lb")
                    .font(.headline)
                if !log.notes.isEmpty {
                    Text(log.notes)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer()
            Text(log.date, style: .date)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private static func valueLabel(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(value))" : String(format: "%.1f", value)
    }
}

struct BodyWeightEditorView: View {
    @EnvironmentObject private var fitness: FitnessStore
    @Environment(\.dismiss) private var dismiss
    private let existingLogID: UUID?
    @State private var date = Date()
    @State private var pounds: Double?
    @State private var notes = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var photoData: Data?

    init(log: BodyWeightLog? = nil) {
        existingLogID = log?.id
        _date = State(initialValue: log?.date ?? Date())
        _pounds = State(initialValue: log?.pounds)
        _notes = State(initialValue: log?.notes ?? "")
    }

    var body: some View {
        Form {
            DatePicker("Date", selection: $date, displayedComponents: [.date, .hourAndMinute])
            OptionalDoubleField("Weight (lb)", value: $pounds)
            TextField("Notes", text: $notes, axis: .vertical)
            PhotosPicker(selection: $photoItem, matching: .images) {
                Label(photoData == nil ? "Add Progress Photo" : "Progress Photo Added", systemImage: photoData == nil ? "photo.badge.plus" : "checkmark.circle.fill")
            }
            Button {
                guard let pounds else { return }
                let weightLog = BodyWeightLog(id: existingLogID ?? UUID(), date: date, pounds: pounds, notes: notes)
                fitness.saveBodyWeight(weightLog)
                if let photoData {
                    do {
                        try fitness.saveProgressPhoto(data: photoData, date: date, weightLogID: weightLog.id, notes: notes)
                    } catch {
                        fitness.errorMessage = error.localizedDescription
                    }
                }
                dismiss()
            } label: {
                Label("Save Weight", systemImage: "checkmark.circle.fill")
            }
            .disabled(pounds == nil)
        }
        .navigationTitle(existingLogID == nil ? "Weight" : "Edit Weight")
        .onChange(of: photoItem) { _, newItem in
            Task {
                photoData = try? await newItem?.loadTransferable(type: Data.self)
            }
        }
    }
}

struct FoodEditorView: View {
    @EnvironmentObject private var fitness: FitnessStore
    @Environment(\.dismiss) private var dismiss
    private let existingLogID: UUID?
    @State private var date = Date()
    @State private var title = ""
    @State private var calories: Int?
    @State private var protein: Double?
    @State private var notes = ""

    init(log: FoodLog? = nil) {
        existingLogID = log?.id
        _date = State(initialValue: log?.date ?? Date())
        _title = State(initialValue: log?.title ?? "")
        _calories = State(initialValue: log?.calories)
        _protein = State(initialValue: log?.proteinGrams)
        _notes = State(initialValue: log?.notes ?? "")
    }

    var body: some View {
        Form {
            DatePicker("Date", selection: $date, displayedComponents: [.date, .hourAndMinute])
            TextField("Meal or food", text: $title)
            OptionalIntField("Calories", value: $calories)
            OptionalDoubleField("Protein (g)", value: $protein)
            TextField("Notes", text: $notes, axis: .vertical)
            Button {
                fitness.saveFood(FoodLog(id: existingLogID ?? UUID(), date: date, title: title, calories: calories, proteinGrams: protein, notes: notes))
                dismiss()
            } label: {
                Label("Save Food", systemImage: "checkmark.circle.fill")
            }
            .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .navigationTitle(existingLogID == nil ? "Food" : "Edit Food")
    }
}

struct NutritionDashboardView: View {
    @EnvironmentObject private var fitness: FitnessStore
    @State private var selectedDate = Date()

    var body: some View {
        List {
            Section("Current Goal") {
                DatePicker("Date", selection: $selectedDate, displayedComponents: [.date])
                NutritionSummaryCard(
                    title: "Selected Day",
                    summary: fitness.nutritionSummary(on: selectedDate),
                    goals: fitness.nutritionGoals(on: selectedDate)
                )
                NavigationLink {
                    NutritionGoalEditorView()
                } label: {
                    Label("Add New Goal", systemImage: "plus.circle")
                }
            }

            Section("Week") {
                NutritionSummaryCard(
                    title: "Weekly Average",
                    summary: fitness.nutritionWeeklyAverage(forWeekContaining: selectedDate),
                    goals: fitness.nutritionGoals(on: selectedDate),
                    isAverage: true
                )
            }

            Section("Calories") {
                let points = fitness.recentNutritionPoints()
                if points.allSatisfy({ $0.value == 0 }) {
                    ContentUnavailableView("No food logged", systemImage: "fork.knife")
                } else {
                    ProgressionLineChart(points: points)
                        .frame(height: 180)
                }
            }

            Section("Food") {
                NavigationLink {
                    FoodEditorView()
                } label: {
                    Label("Log Food", systemImage: "plus.circle")
                }

                let logs = fitness.foods(on: selectedDate)
                if logs.isEmpty {
                    ContentUnavailableView("No food this day", systemImage: "calendar")
                } else {
                    ForEach(logs) { log in
                        NavigationLink {
                            FoodEditorView(log: log)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(log.title)
                                        .font(.headline)
                                    Spacer()
                                    Text(log.date, style: .time)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Text(foodSummary(log))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                fitness.deleteFood(log)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }

            if !fitness.nutritionGoalHistory.isEmpty {
                Section("Goal History") {
                    ForEach(fitness.nutritionGoalHistory) { goalLog in
                        NavigationLink {
                            NutritionGoalEditorView(goalLog: goalLog)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(goalLog.date, style: .date)
                                        .font(.headline)
                                    Text(goalDescription(goalLog.goals))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(goalLog.date, style: .time)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                fitness.deleteNutritionGoal(goalLog)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Food")
    }

    private func foodSummary(_ log: FoodLog) -> String {
        var parts: [String] = []
        if let calories = log.calories {
            parts.append("\(calories) cal")
        }
        if let protein = log.proteinGrams {
            parts.append("\(Self.valueLabel(protein))g protein")
        }
        return parts.isEmpty ? "No macros" : parts.joined(separator: " • ")
    }

    private func goalDescription(_ goals: NutritionGoals) -> String {
        var parts: [String] = []
        if let calories = goals.dailyCalories {
            parts.append("\(calories) cal")
        }
        if let protein = goals.dailyProteinGrams {
            parts.append("\(Self.valueLabel(protein))g protein")
        }
        return parts.isEmpty ? "No active goals" : parts.joined(separator: " • ")
    }

    private static func valueLabel(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(value))" : String(format: "%.1f", value)
    }
}

struct NutritionGoalEditorView: View {
    @EnvironmentObject private var fitness: FitnessStore
    @Environment(\.dismiss) private var dismiss
    private let existingGoalID: UUID?
    @State private var date = Date()
    @State private var calories: Int?
    @State private var protein: Double?

    init(goalLog: NutritionGoalLog? = nil) {
        existingGoalID = goalLog?.id
        _date = State(initialValue: goalLog?.date ?? Date())
        _calories = State(initialValue: goalLog?.goals.dailyCalories)
        _protein = State(initialValue: goalLog?.goals.dailyProteinGrams)
    }

    var body: some View {
        Form {
            DatePicker("Date", selection: $date, displayedComponents: [.date, .hourAndMinute])
            OptionalIntField("Daily Calories", value: $calories)
            OptionalDoubleField("Daily Protein (g)", value: $protein)

            Button {
                fitness.saveNutritionGoal(
                    NutritionGoalLog(
                        id: existingGoalID ?? UUID(),
                        date: date,
                        goals: NutritionGoals(dailyCalories: calories, dailyProteinGrams: protein)
                    )
                )
                dismiss()
            } label: {
                Label("Save Goal", systemImage: "target")
            }
        }
        .navigationTitle(existingGoalID == nil ? "New Goal" : "Edit Goal")
    }
}

struct NutritionSummaryCard: View {
    let title: String
    let summary: FitnessNutritionSummary
    let goals: NutritionGoals
    var isAverage = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            nutritionRow(
                label: "Calories",
                value: "\(summary.calories)",
                goal: goals.dailyCalories.map(Double.init),
                current: Double(summary.calories),
                suffix: isAverage ? " avg" : ""
            )
            nutritionRow(
                label: "Protein",
                value: "\(Self.valueLabel(summary.proteinGrams))g",
                goal: goals.dailyProteinGrams,
                current: summary.proteinGrams,
                suffix: isAverage ? " avg" : ""
            )
            Text("\(summary.foodCount) food logs")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func nutritionRow(label: String, value: String, goal: Double?, current: Double, suffix: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(label)
                Spacer()
                if let goal {
                    Text("\(value) / \(Self.valueLabel(goal))\(suffix)")
                        .foregroundStyle(.secondary)
                } else {
                    Text(value)
                        .foregroundStyle(.secondary)
                }
            }
            if let goal, goal > 0 {
                ProgressView(value: min(current, goal), total: goal)
            }
        }
    }

    private static func valueLabel(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(value))" : String(format: "%.1f", value)
    }
}

struct ProgressPhotosView: View {
    @EnvironmentObject private var fitness: FitnessStore
    @State private var photoItem: PhotosPickerItem?
    @State private var photoData: Data?
    @State private var date = Date()
    @State private var notes = ""

    private let columns = [GridItem(.adaptive(minimum: 140), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 12) {
                    DatePicker("Date", selection: $date, displayedComponents: [.date, .hourAndMinute])
                    TextField("Notes", text: $notes, axis: .vertical)
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label(photoData == nil ? "Choose Photo" : "Photo Selected", systemImage: photoData == nil ? "photo.badge.plus" : "checkmark.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        guard let photoData else { return }
                        do {
                            try fitness.saveProgressPhoto(data: photoData, date: date, weightLogID: nil, notes: notes)
                            self.photoData = nil
                            photoItem = nil
                            notes = ""
                        } catch {
                            fitness.errorMessage = error.localizedDescription
                        }
                    } label: {
                        Label("Save Progress Photo", systemImage: "checkmark.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(photoData == nil)
                }
                .padding()
                .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))

                if fitness.progressPhotos.count >= 2 {
                    NavigationLink {
                        ProgressPhotoCompareView()
                    } label: {
                        Label("Compare Photos", systemImage: "rectangle.split.2x1")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }

                if fitness.progressPhotos.isEmpty {
                    ContentUnavailableView("No progress photos", systemImage: "photo")
                        .frame(maxWidth: .infinity, minHeight: 220)
                } else {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(fitness.progressPhotos) { photo in
                            VStack(alignment: .leading, spacing: 8) {
                                ProgressPhotoImage(url: fitness.progressPhotoURL(for: photo))
                                    .frame(height: 190)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                Text(photo.date, style: .date)
                                    .font(.headline)
                                if !photo.notes.isEmpty {
                                    Text(photo.notes)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                                Button(role: .destructive) {
                                    fitness.deleteProgressPhoto(photo)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                                .buttonStyle(.borderless)
                            }
                            .padding(10)
                            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }
            }
            .padding()
        }
        .navigationTitle("Progress Photos")
        .onChange(of: photoItem) { _, newItem in
            Task {
                photoData = try? await newItem?.loadTransferable(type: Data.self)
            }
        }
    }
}

struct ProgressPhotoCompareView: View {
    @EnvironmentObject private var fitness: FitnessStore
    @State private var leftID: UUID?
    @State private var rightID: UUID?

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Picker("Left", selection: $leftID) {
                    ForEach(fitness.progressPhotos) { photo in
                        Text(photo.date.formatted(date: .abbreviated, time: .omitted)).tag(Optional(photo.id))
                    }
                }
                Picker("Right", selection: $rightID) {
                    ForEach(fitness.progressPhotos) { photo in
                        Text(photo.date.formatted(date: .abbreviated, time: .omitted)).tag(Optional(photo.id))
                    }
                }
            }

            HStack(spacing: 10) {
                if let leftPhoto {
                    ProgressPhotoImage(url: fitness.progressPhotoURL(for: leftPhoto))
                }
                if let rightPhoto {
                    ProgressPhotoImage(url: fitness.progressPhotoURL(for: rightPhoto))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))

            Spacer()
        }
        .padding()
        .navigationTitle("Compare")
        .onAppear {
            leftID = leftID ?? fitness.progressPhotos.first?.id
            rightID = rightID ?? fitness.progressPhotos.dropFirst().first?.id
        }
    }

    private var leftPhoto: ProgressPhotoLog? {
        fitness.progressPhotos.first { $0.id == leftID } ?? fitness.progressPhotos.first
    }

    private var rightPhoto: ProgressPhotoLog? {
        fitness.progressPhotos.first { $0.id == rightID } ?? fitness.progressPhotos.dropFirst().first
    }
}

struct ProgressPhotoImage: View {
    let url: URL

    var body: some View {
        if let image = UIImage(contentsOfFile: url.path) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
        } else {
            ZStack {
                Rectangle()
                    .fill(Color.secondary.opacity(0.12))
                Image(systemName: "photo")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct RestTimerView: View {
    @EnvironmentObject private var fitness: FitnessStore
    @State private var remaining: TimeInterval = 0
    @State private var isRunning = false
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(timeLabel(remaining > 0 ? remaining : fitness.library.restTimerSeconds))
                    .font(.title.bold().monospacedDigit())
                Spacer()
                Button(isRunning ? "Pause" : "Start") {
                    if remaining <= 0 {
                        remaining = fitness.library.restTimerSeconds
                    }
                    isRunning.toggle()
                }
                .buttonStyle(.borderedProminent)
                Button {
                    isRunning = false
                    remaining = fitness.library.restTimerSeconds
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .buttonStyle(.bordered)
            }

            HStack {
                Button("60s") { setDuration(60) }
                Button("90s") { setDuration(90) }
                Button("2m") { setDuration(120) }
                Button("3m") { setDuration(180) }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .onReceive(timer) { _ in
            guard isRunning else { return }
            remaining = max(0, remaining - 1)
            if remaining == 0 {
                isRunning = false
            }
        }
    }

    private func setDuration(_ seconds: TimeInterval) {
        fitness.updateRestTimer(seconds: seconds)
        remaining = seconds
        isRunning = false
    }

    private func timeLabel(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

struct FitnessCalendarView: View {
    @EnvironmentObject private var fitness: FitnessStore
    @Binding var month: Date
    @Binding var selectedDate: Date

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Button {
                    moveMonth(by: -1)
                } label: {
                    Label("Previous Month", systemImage: "chevron.left")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Text(month.formatted(.dateTime.month(.wide).year()))
                    .font(.headline)

                Spacer()

                Button("Today") {
                    selectedDate = Date()
                    month = Date()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    moveMonth(by: 1)
                } label: {
                    Label("Next Month", systemImage: "chevron.right")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 10) {
                ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { _, label in
                    Text(label)
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(calendarDays.enumerated()), id: \.offset) { _, date in
                    if let date {
                        let workouts = fitness.workouts(on: date)
                        Button {
                            selectedDate = date
                        } label: {
                            VStack(spacing: 4) {
                                Text("\(Calendar.current.component(.day, from: date))")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(Calendar.current.isDate(date, inSameDayAs: selectedDate) ? .white : .primary)
                                    .frame(width: 28, height: 28)
                                    .background(dayBackground(for: date, hasWorkout: !workouts.isEmpty), in: Circle())
                                HStack(spacing: 2) {
                                    if workouts.contains(where: { $0.kind.isLift }) {
                                        Circle().fill(Color.green).frame(width: 5, height: 5)
                                    }
                                    if workouts.contains(where: { $0.kind.isRun }) {
                                        Circle().fill(Color.orange).frame(width: 5, height: 5)
                                    }
                                }
                                .frame(height: 6)
                            }
                        }
                        .buttonStyle(.plain)
                    } else {
                        Color.clear.frame(height: 38)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func moveMonth(by value: Int) {
        let calendar = Calendar.current
        let currentDay = calendar.component(.day, from: selectedDate)
        let newMonth = calendar.date(byAdding: .month, value: value, to: month) ?? month
        let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: newMonth)) ?? newMonth
        let days = calendar.range(of: .day, in: .month, for: monthStart) ?? 1..<1
        let selectedDay = min(currentDay, days.count)

        month = monthStart
        selectedDate = calendar.date(byAdding: .day, value: selectedDay - 1, to: monthStart) ?? monthStart
    }

    private var calendarDays: [Date?] {
        let calendar = Calendar.current
        let start = calendar.date(from: calendar.dateComponents([.year, .month], from: month)) ?? month
        let range = calendar.range(of: .day, in: .month, for: start) ?? 1..<1
        let weekday = calendar.component(.weekday, from: start)
        let leading = (weekday + 5) % 7
        return Array(repeating: nil, count: leading) + range.compactMap {
            calendar.date(byAdding: .day, value: $0 - 1, to: start)
        }
    }

    private func dayBackground(for date: Date, hasWorkout: Bool) -> Color {
        if Calendar.current.isDate(date, inSameDayAs: selectedDate) {
            return .blue
        }
        return hasWorkout ? Color.blue.opacity(0.20) : .clear
    }
}

struct FitnessProgressionView: View {
    @EnvironmentObject private var fitness: FitnessStore
    @State private var selectedExercise = ""

    var body: some View {
        List {
            Section {
                Picker("Exercise", selection: $selectedExercise) {
                    ForEach(fitness.primaryLiftExerciseNames(), id: \.self) { exercise in
                        Text(exercise).tag(exercise)
                    }
                }

                let points = fitness.progressionPoints(for: selectedExercise)
                if points.isEmpty {
                    ContentUnavailableView("No data yet", systemImage: "chart.xyaxis.line")
                } else {
                    ProgressionLineChart(points: points)
                        .frame(height: 220)
                }
            } footer: {
                Text("Progress is graphed as best weight × reps for each logged exercise.")
            }

            Section("Body Weight") {
                let points = fitness.bodyWeights
                    .sorted { $0.date < $1.date }
                    .map { FitnessProgressPoint(id: $0.id, date: $0.date, value: $0.pounds) }
                if points.isEmpty {
                    ContentUnavailableView("No weigh-ins", systemImage: "scalemass")
                } else {
                    ProgressionLineChart(points: points)
                        .frame(height: 220)
                }
            }
        }
        .navigationTitle("Progress")
        .onAppear {
            if selectedExercise.isEmpty {
                selectedExercise = fitness.primaryLiftExerciseNames().first ?? ""
            }
        }
    }
}

struct ProgressionLineChart: View {
    let points: [FitnessProgressPoint]

    var body: some View {
        GeometryReader { proxy in
            let sortedPoints = points.sorted { $0.date < $1.date }
            let values = sortedPoints.map(\.value)
            let rawMinValue = values.min() ?? 0
            let rawMaxValue = values.max() ?? 1
            let rawSpan = max(rawMaxValue - rawMinValue, 1)
            let minValue = rawMinValue - rawSpan * 0.08
            let maxValue = rawMaxValue + rawSpan * 0.08
            let span = max(maxValue - minValue, 1)
            let dates = sortedPoints.map(\.date.timeIntervalSinceReferenceDate)
            let minDate = dates.min() ?? 0
            let maxDate = dates.max() ?? 1
            let dateSpan = max(maxDate - minDate, 1)
            let plotRect = CGRect(
                x: 48,
                y: 18,
                width: max(proxy.size.width - 66, 1),
                height: max(proxy.size.height - 50, 1)
            )

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(0.10))

                ForEach(0..<4, id: \.self) { tick in
                    let progress = CGFloat(tick) / 3
                    let y = plotRect.maxY - progress * plotRect.height
                    Path { path in
                        path.move(to: CGPoint(x: plotRect.minX, y: y))
                        path.addLine(to: CGPoint(x: plotRect.maxX, y: y))
                    }
                    .stroke(Color.secondary.opacity(0.18), lineWidth: 1)

                    Text(Self.valueLabel(minValue + Double(progress) * span))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 42, alignment: .trailing)
                        .position(x: 24, y: y)
                }

                Path { path in
                    for (index, point) in sortedPoints.enumerated() {
                        let dateProgress = CGFloat((point.date.timeIntervalSinceReferenceDate - minDate) / dateSpan)
                        let valueProgress = CGFloat((point.value - minValue) / span)
                        let x = sortedPoints.count == 1 ? plotRect.midX : plotRect.minX + dateProgress * plotRect.width
                        let y = plotRect.maxY - valueProgress * plotRect.height
                        if index == 0 {
                            path.move(to: CGPoint(x: x, y: y))
                        } else {
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                }
                .stroke(Color.blue, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))

                VStack(spacing: 2) {
                    Spacer()
                    HStack(alignment: .firstTextBaseline) {
                        if let first = sortedPoints.first {
                            Text(Self.dateLabel(first.date))
                        }
                        Spacer()
                        Text("\(sortedPoints.count) logs")
                        Spacer()
                        if let last = sortedPoints.last {
                            Text(Self.dateLabel(last.date))
                        }
                    }
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                }
            }
        }
    }

    private static func valueLabel(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(value))" : String(format: "%.1f", value)
    }

    private static func dateLabel(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).year())
    }
}

struct FitnessSettingsView: View {
    @EnvironmentObject private var fitness: FitnessStore
    @EnvironmentObject private var reminders: FitnessReminders
    @Environment(\.openURL) private var openURL
    @State private var exportURL: ShareURL?

    var body: some View {
        List {
            Section {
                Toggle("Food & Workout Reminders", isOn: Binding(
                    get: { reminders.enabled },
                    set: { value in Task { await reminders.setEnabled(value) } }
                ))
                .disabled(reminders.isUpdating)
                LabeledContent("Afternoon", value: "12-2 PM")
                LabeledContent("Evening", value: "5-8 PM")
                LabeledContent("Night", value: "9 PM-midnight")
                if reminders.denied {
                    Button("Allow Notifications in Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            openURL(url)
                        }
                    }
                }
                if let error = reminders.errorMessage {
                    Text(error).foregroundStyle(.red)
                }
            } header: {
                Text("Reminders")
            } footer: {
                Text("One random time per window each day. Reminders are scheduled 20 days ahead and topped up whenever you open Lyrical.")
            }
            Section("Data") {
                NavigationLink {
                    FitnessImportView()
                } label: {
                    Label("Import History", systemImage: "square.and.arrow.down")
                }

                Button {
                    do {
                        exportURL = ShareURL(url: try fitness.exportFitnessPackage())
                    } catch {
                        fitness.errorMessage = error.localizedDescription
                    }
                } label: {
                    Label("Export Fitness Data", systemImage: "square.and.arrow.up")
                }
            }
        }
        .navigationTitle("Settings")
        .sheet(item: $exportURL) { shareURL in
            ShareSheet(items: [shareURL.url])
        }
    }
}

private enum FitnessImportKind: String, CaseIterable, Identifiable {
    case workouts = "Workouts"
    case weights = "Weights"

    var id: String { rawValue }
}

struct FitnessImportView: View {
    @EnvironmentObject private var fitness: FitnessStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var kind: FitnessImportKind = .workouts

    var body: some View {
        Form {
            Picker("Type", selection: $kind) {
                ForEach(FitnessImportKind.allCases) { kind in
                    Text(kind.rawValue).tag(kind)
                }
            }
            .pickerStyle(.segmented)

            Section {
                TextEditor(text: $text)
                    .frame(minHeight: 260)
                    .font(.system(.body, design: .monospaced))
            } header: {
                Text("JSON")
            } footer: {
                Text(footerText)
            }

            Section {
                Button {
                    switch kind {
                    case .workouts:
                        fitness.importWorkouts(from: text)
                    case .weights:
                        fitness.importWeights(from: text)
                    }
                    dismiss()
                } label: {
                    Label("Import \(kind.rawValue)", systemImage: "square.and.arrow.down")
                }
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .navigationTitle("Import")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Sample") {
                    text = sampleText
                }
            }
        }
    }

    private var footerText: String {
        switch kind {
        case .workouts:
            return "Expected format: a JSON array. Use date as yyyy-MM-dd and kind as Workout A, Workout B, or Run. Add Machine Crunch to exercises to include abs. Runs may include runDistanceMiles and runPaceSecondsPerMile (644 for 10:44/mile)."
        case .weights:
            return "Expected format: a JSON array. Use date as yyyy-MM-dd, pounds as a number, and optional notes."
        }
    }

    private var sampleText: String {
        switch kind {
        case .workouts:
            return """
            [
              {
                "date": "2026-09-14",
                "kind": "Workout A",
                "exercises": [
                  {
                    "name": "Hack Squat",
                    "sets": [
                      { "weight": 180, "reps": 8 },
                      { "weight": 180, "reps": 8 }
                    ]
                  }
                ],
                "notes": "Felt good"
              }
            ]
            """
        case .weights:
            return """
            [
              { "date": "2026-09-14", "pounds": 180.4, "notes": "Morning weigh-in" },
              { "date": "2026-09-15", "pounds": 179.8 }
            ]
            """
        }
    }
}

struct FitnessActivityRow: View {
    let item: FitnessActivityItem

    var body: some View {
        switch item.kind {
        case .workout(let workout):
            NavigationLink {
                WorkoutEditorView(workout: workout)
            } label: {
                FitnessWorkoutRow(workout: workout)
            }
        case .food(let food):
            NavigationLink {
                FoodEditorView(log: food)
            } label: {
                FitnessFoodRow(log: food)
            }
        case .weight(let weight):
            NavigationLink {
                BodyWeightEditorView(log: weight)
            } label: {
                BodyWeightRow(log: weight)
            }
        }
    }
}

struct FitnessFoodRow: View {
    let log: FoodLog

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Label(log.title, systemImage: "fork.knife")
                    .font(.headline)
                Spacer()
                Text(log.date, style: .date)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(summary)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private var summary: String {
        var parts: [String] = []
        if let calories = log.calories {
            parts.append("\(calories) cal")
        }
        if let protein = log.proteinGrams {
            parts.append("\(Self.valueLabel(protein))g protein")
        }
        return parts.isEmpty ? "Food logged" : parts.joined(separator: " • ")
    }

    private static func valueLabel(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(value))" : String(format: "%.1f", value)
    }
}

struct FitnessWorkoutRow: View {
    let workout: FitnessWorkoutLog

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Label(workout.templateName, systemImage: workout.kind.isLift ? "dumbbell" : "figure.run")
                    .font(.headline)
                Spacer()
                Text(workout.date, style: .date)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if workout.kind.isRun {
                Text(runSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text(workout.exercises.map(\.name).joined(separator: " • "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 4)
    }

    private var runSummary: String {
        var parts: [String] = []
        if let miles = workout.runDistanceMiles {
            parts.append(String(format: "%.2f mi", miles))
        }
        if let pace = workout.effectiveRunPace {
            parts.append(String(format: "%d:%02d /mi", pace / 60, pace % 60))
        }
        if workout.exercises.contains(where: \.isAbsExercise) {
            parts.append("Abs")
        }
        if let minutes = workout.durationMinutes {
            parts.append(String(format: "%.0f min", minutes))
        }
        return parts.isEmpty ? "Run logged" : parts.joined(separator: " • ")
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

private struct ShareURL: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

private extension UTType {
    static let lrcLyrics = UTType(filenameExtension: "lrc", conformingTo: .plainText) ?? .plainText
    static let ttmlLyrics = UTType(filenameExtension: "ttml", conformingTo: .xml) ?? .xml
}

@MainActor
final class AudioPreviewPlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var isPlaying = false
    @Published var currentTime: TimeInterval = 0
    var volume: Float = 1 {
        didSet {
            player?.volume = volume
        }
    }

    private var player: AVAudioPlayer?
    private var stopTime: TimeInterval = 0
    private var timer: Timer?
    private var currentURL: URL?

    func play(url: URL, start: TimeInterval, end: TimeInterval) {
        stop()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            player.volume = volume
            player.prepareToPlay()
            player.currentTime = max(0, start)
            self.player = player
            currentURL = url
            stopTime = max(start + 0.25, end)
            currentTime = player.currentTime
            isPlaying = true
            player.play()

            timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    self?.tick()
                }
            }
        } catch {
            isPlaying = false
        }
    }

    func pause() {
        timer?.invalidate()
        timer = nil
        currentTime = player?.currentTime ?? currentTime
        player?.pause()
        isPlaying = false
    }

    func seek(to time: TimeInterval, end: TimeInterval, resume: Bool) {
        let clamped = max(0, min(time, end))
        stopTime = max(clamped + 0.25, end)
        currentTime = clamped
        if let player {
            player.currentTime = clamped
            if resume {
                isPlaying = true
                player.play()
                startTimer()
            }
        } else if resume, let currentURL {
            play(url: currentURL, start: clamped, end: end)
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        player?.stop()
        player = nil
        isPlaying = false
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            stop()
        }
    }

    private func tick() {
        guard let player else {
            stop()
            return
        }

        currentTime = player.currentTime
        if player.currentTime >= stopTime {
            stop()
        }
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
    }
}

private func format(_ time: TimeInterval) -> String {
    let minutes = Int(time / 60)
    let seconds = time.truncatingRemainder(dividingBy: 60)
    return String(format: "%d:%05.2f", minutes, seconds)
}

private func signedFormat(_ time: TimeInterval) -> String {
    String(format: "%@%.2fs", time >= 0 ? "+" : "-", abs(time))
}
