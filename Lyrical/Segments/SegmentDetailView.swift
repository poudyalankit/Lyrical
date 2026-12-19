import SwiftUI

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
