import AVFoundation
import Foundation

@MainActor
final class ProjectStore: ObservableObject {
    @Published private(set) var projects: [LyricalProject] = []
    @Published var selectedProjectID: UUID?
    @Published var errorMessage: String?

    private let fileManager = FileManager.default
    private var libraryURL: URL { appSupportURL.appendingPathComponent("projects.json") }
    private var legacyProjectURL: URL { appSupportURL.appendingPathComponent("project.json") }
    private var mediaURL: URL { appSupportURL.appendingPathComponent("Media", isDirectory: true) }
    private var takesURL: URL { appSupportURL.appendingPathComponent("Takes", isDirectory: true) }

    init() {
        load()
    }

    var project: LyricalProject? {
        guard let selectedProjectID else { return nil }
        return projects.first { $0.id == selectedProjectID }
    }

    func audioURL(for project: LyricalProject) -> URL {
        mediaURL.appendingPathComponent(project.audioFileName)
    }

    var audioURL: URL? {
        project.map(audioURL(for:))
    }

    func takeURL(for take: Take) -> URL {
        takesURL.appendingPathComponent(take.fileName)
    }

    func selectProject(_ project: LyricalProject) {
        selectedProjectID = project.id
        save()
    }

    func closeProject() {
        selectedProjectID = nil
        save()
    }

    func createProject(title: String, audioSourceURL: URL, lrcText: String, segments: [LyricSegment]) async -> Bool {
        guard !segments.isEmpty else { return false }
        do {
            try prepareFolders()
            let access = audioSourceURL.startAccessingSecurityScopedResource()
            defer {
                if access { audioSourceURL.stopAccessingSecurityScopedResource() }
            }

            let audioName = "\(UUID().uuidString)-\(audioSourceURL.lastPathComponent)"
            let destination = mediaURL.appendingPathComponent(audioName)
            try fileManager.copyItem(at: audioSourceURL, to: destination)
            let importedAudioDuration = try? await AVURLAsset(url: destination).load(.duration).seconds
            let audioDuration = importedAudioDuration?.isFinite == true ? importedAudioDuration : nil

            let now = Date()
            let project = LyricalProject(
                id: UUID(),
                title: title.isEmpty ? audioSourceURL.deletingPathExtension().lastPathComponent : title,
                audioFileName: audioName,
                audioDuration: audioDuration,
                lyricSourceText: lrcText,
                segments: segments,
                clipStart: 0,
                clipDuration: min(30, max(segments.map(\.endTime).max() ?? 30, audioDuration ?? 0)),
                createdAt: now,
                updatedAt: now
            )
            let previousSelection = selectedProjectID
            projects.insert(project, at: 0)
            selectedProjectID = project.id
            guard save() else {
                projects.removeAll { $0.id == project.id }
                selectedProjectID = previousSelection
                try? fileManager.removeItem(at: destination)
                return false
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func rebuildLyrics(lrcText: String) {
        var rebuilt = LRCParser.parse(lrcText)
        guard rebuilt.isEmpty == false else {
            errorMessage = "That lyrics file did not contain any timestamped lines."
            return
        }
        guard var current = project else { return }
        let previous = current.segments.sorted { $0.order < $1.order }

        let rebuiltSongEnd = max(rebuilt.map(\.endTime).max() ?? 0, current.audioDuration ?? 0)
        for index in rebuilt.indices {
            rebuilt[index].order = index
            rebuilt[index].wordOffset = 0
            if previous.indices.contains(index) {
                rebuilt[index].id = previous[index].id
                rebuilt[index].notes = previous[index].notes
                rebuilt[index].takes = previous[index].takes
                rebuilt[index].starredTakeID = previous[index].starredTakeID
                rebuilt[index].leadInDuration = min(previous[index].leadInDuration, rebuilt[index].startTime)
                rebuilt[index].leadOutDuration = min(previous[index].leadOutDuration, max(0, rebuiltSongEnd - rebuilt[index].endTime))
                rebuilt[index].isGuideAudioMuted = previous[index].isGuideAudioMuted
            }
        }

        current.segments = rebuilt
        current.lyricSourceText = lrcText
        current.clipStart = min(current.clipStart, max(0, current.songEndTime - 1))
        current.clipDuration = min(max(current.clipDuration, 5), min(60, current.songEndTime))
        updateProject(current)
    }

    func updateProject(_ project: LyricalProject) {
        guard let index = projects.firstIndex(where: { $0.id == project.id }) else { return }
        var updated = project
        updated.updatedAt = Date()
        projects[index] = updated
        selectedProjectID = updated.id
        save()
    }

    func attachTake(fileURL: URL, to segment: LyricSegment, sourceStartTime: TimeInterval = 0, sourceDuration: TimeInterval? = nil) {
        do {
            try prepareFolders()
            guard var current = project,
                  let segmentIndex = current.segments.firstIndex(where: { $0.id == segment.id })
            else { return }

            let take = Take(
                id: UUID(),
                fileName: fileURL.lastPathComponent,
                createdAt: Date(),
                duration: sourceDuration ?? segment.duration,
                sourceStartTime: sourceStartTime,
                sourceDuration: sourceDuration ?? segment.duration,
                songStartTime: segment.startTime,
                songDuration: segment.duration,
                songVolume: 1,
                originalAudioVolume: 1,
                isAppRecorded: true
            )
            current.segments[segmentIndex].takes.insert(take, at: 0)
            if current.segments[segmentIndex].starredTakeID == nil {
                current.segments[segmentIndex].starredTakeID = take.id
            }
            updateProject(current)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func updateSegmentNotes(_ notes: String, for segment: LyricSegment) {
        guard var current = project,
              let segmentIndex = current.segments.firstIndex(where: { $0.id == segment.id })
        else { return }
        current.segments[segmentIndex].notes = notes
        updateProject(current)
    }

    func updateSegmentLeadIn(_ leadInDuration: TimeInterval, for segment: LyricSegment) {
        guard var current = project,
              let segmentIndex = current.segments.firstIndex(where: { $0.id == segment.id })
        else { return }
        let maxLeadIn = current.segments[segmentIndex].startTime
        current.segments[segmentIndex].leadInDuration = min(max(leadInDuration, 0), maxLeadIn)
        updateProject(current)
    }

    func updateSegmentLeadOut(_ leadOutDuration: TimeInterval, for segment: LyricSegment) {
        guard var current = project,
              let segmentIndex = current.segments.firstIndex(where: { $0.id == segment.id })
        else { return }
        let maxLeadOut = max(0, current.songEndTime - current.segments[segmentIndex].endTime)
        current.segments[segmentIndex].leadOutDuration = min(max(leadOutDuration, 0), maxLeadOut)
        updateProject(current)
    }

    func updateSegmentGuideAudioMuted(_ isMuted: Bool, for segment: LyricSegment) {
        guard var current = project,
              let segmentIndex = current.segments.firstIndex(where: { $0.id == segment.id })
        else { return }
        current.segments[segmentIndex].isGuideAudioMuted = isMuted
        updateProject(current)
    }

    func starTake(_ take: Take, for segment: LyricSegment) {
        guard var current = project,
              let segmentIndex = current.segments.firstIndex(where: { $0.id == segment.id })
        else { return }
        current.segments[segmentIndex].starredTakeID = take.id
        updateProject(current)
    }

    func deleteTake(_ take: Take, from segment: LyricSegment) {
        guard var current = project,
              let segmentIndex = current.segments.firstIndex(where: { $0.id == segment.id })
        else { return }

        current.segments[segmentIndex].takes.removeAll { $0.id == take.id }
        if current.segments[segmentIndex].starredTakeID == take.id {
            current.segments[segmentIndex].starredTakeID = current.segments[segmentIndex].takes.first?.id
        }
        updateProject(current)

        do {
            try fileManager.removeItem(at: takeURL(for: take))
        } catch CocoaError.fileNoSuchFile {
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteProject(_ project: LyricalProject) {
        projects.removeAll { $0.id == project.id }
        if selectedProjectID == project.id {
            selectedProjectID = nil
        }
        try? fileManager.removeItem(at: audioURL(for: project))
        for take in project.segments.flatMap(\.takes) {
            try? fileManager.removeItem(at: takeURL(for: take))
        }
        save()
    }

    private func load() {
        do {
            try prepareFolders()
            if fileManager.fileExists(atPath: libraryURL.path) {
                let data = try Data(contentsOf: libraryURL)
                let library = try JSONDecoder().decode(ProjectLibrary.self, from: data)
                projects = library.projects
                selectedProjectID = library.selectedProjectID
            } else if fileManager.fileExists(atPath: legacyProjectURL.path) {
                let data = try Data(contentsOf: legacyProjectURL)
                let legacy = try JSONDecoder().decode(LyricalProject.self, from: data)
                projects = [legacy]
                selectedProjectID = legacy.id
                save()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    private func save() -> Bool {
        do {
            try prepareFolders()
            let library = ProjectLibrary(projects: projects, selectedProjectID: selectedProjectID)
            let data = try JSONEncoder().encode(library)
            try data.write(to: libraryURL, options: [.atomic])
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    private func prepareFolders() throws {
        try fileManager.createDirectory(at: appSupportURL, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: mediaURL, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: takesURL, withIntermediateDirectories: true)
    }

    private var appSupportURL: URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("Lyrical", isDirectory: true)
    }
}

private struct ProjectLibrary: Codable {
    var projects: [LyricalProject]
    var selectedProjectID: UUID?
}
