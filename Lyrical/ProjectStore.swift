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

    func createProject(title: String, audioSourceURL: URL, lrcText: String) async {
        do {
            try prepareFolders()
            let access = audioSourceURL.startAccessingSecurityScopedResource()
            defer {
                if access { audioSourceURL.stopAccessingSecurityScopedResource() }
            }

            let audioName = "\(UUID().uuidString)-\(audioSourceURL.lastPathComponent)"
            let destination = mediaURL.appendingPathComponent(audioName)
            if fileManager.fileExists(atPath: destination.path) {
                try fileManager.removeItem(at: destination)
            }
            try fileManager.copyItem(at: audioSourceURL, to: destination)
            let importedAudioDuration = try? await AVURLAsset(url: destination).load(.duration).seconds
            let audioDuration = importedAudioDuration?.isFinite == true ? importedAudioDuration : nil

            var segments = LRCParser.parse(lrcText)
            if segments.isEmpty {
                segments = [
                    LyricSegment(id: UUID(), order: 0, text: "Add timestamped lyrics to begin", notes: "", words: [], startTime: 0, endTime: 3, wordOffset: 0, leadInDuration: 0, leadOutDuration: 0, isGuideAudioMuted: false, takes: [], starredTakeID: nil)
                ]
            }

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
            projects.insert(project, at: 0)
            selectedProjectID = project.id
            save()
        } catch {
            errorMessage = error.localizedDescription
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

    func updateSegment(_ segment: LyricSegment) {
        guard var current = project,
              let index = current.segments.firstIndex(where: { $0.id == segment.id })
        else { return }
        let oldSegment = current.segments[index]
        current.segments[index] = segment
        if index > 0, abs(segment.startTime - oldSegment.startTime) > 0.001 {
            current.segments[index - 1].endTime = min(segment.startTime, current.segments[index - 1].endTime + max(0, segment.startTime - oldSegment.startTime))
            current.segments[index - 1].endTime = max(current.segments[index - 1].startTime + 0.25, current.segments[index - 1].endTime)
        }
        if index < current.segments.count - 1, abs(segment.endTime - oldSegment.endTime) > 0.001 {
            current.segments[index + 1].startTime = segment.endTime
            current.segments[index + 1].endTime = max(current.segments[index + 1].startTime + 0.25, current.segments[index + 1].endTime)
        }
        for segmentIndex in current.segments.indices.dropFirst() {
            current.segments[segmentIndex].startTime = current.segments[segmentIndex - 1].endTime
            current.segments[segmentIndex].endTime = max(current.segments[segmentIndex].startTime + 0.25, current.segments[segmentIndex].endTime)
        }
        updateProject(current)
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

    func importVideoTake(sourceURL: URL, to segment: LyricSegment) async {
        do {
            try prepareFolders()
            let access = sourceURL.startAccessingSecurityScopedResource()
            defer {
                if access { sourceURL.stopAccessingSecurityScopedResource() }
            }

            let duration = try await AVURLAsset(url: sourceURL).load(.duration).seconds
            guard duration.isFinite, duration >= segment.duration else {
                errorMessage = "That video is shorter than this lyric segment."
                return
            }
            let fileExtension = sourceURL.pathExtension.isEmpty ? "mov" : sourceURL.pathExtension
            let destination = takesURL.appendingPathComponent("\(UUID().uuidString).\(fileExtension)")
            try fileManager.copyItem(at: sourceURL, to: destination)

            guard var current = project,
                  let segmentIndex = current.segments.firstIndex(where: { $0.id == segment.id })
            else { return }

            let take = Take(
                id: UUID(),
                fileName: destination.lastPathComponent,
                createdAt: Date(),
                duration: segment.duration,
                sourceStartTime: 0,
                sourceDuration: duration.isFinite ? duration : nil,
                songStartTime: segment.startTime,
                songDuration: segment.duration,
                songVolume: 1,
                originalAudioVolume: 1,
                isAppRecorded: false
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

    func updateTake(_ take: Take, for segment: LyricSegment) {
        guard var current = project,
              let segmentIndex = current.segments.firstIndex(where: { $0.id == segment.id }),
              let takeIndex = current.segments[segmentIndex].takes.firstIndex(where: { $0.id == take.id })
        else { return }
        current.segments[segmentIndex].takes[takeIndex] = take
        updateProject(current)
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

    func resetProject() {
        guard let project else { return }
        deleteProject(project)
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

    private func save() {
        do {
            try prepareFolders()
            let library = ProjectLibrary(projects: projects, selectedProjectID: selectedProjectID)
            let data = try JSONEncoder().encode(library)
            try data.write(to: libraryURL, options: [.atomic])
        } catch {
            errorMessage = error.localizedDescription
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

@MainActor
final class FitnessStore: ObservableObject {
    @Published private(set) var library: FitnessLibrary = .empty
    @Published var errorMessage: String?

    private let fileManager = FileManager.default
    private var libraryURL: URL { appSupportURL.appendingPathComponent("fitness.json") }
    private var photosURL: URL { appSupportURL.appendingPathComponent("FitnessPhotos", isDirectory: true) }

    init() {
        load()
    }

    var workouts: [FitnessWorkoutLog] {
        library.workouts.sorted { $0.date > $1.date }
    }

    var bodyWeights: [BodyWeightLog] {
        library.bodyWeights.sorted { $0.date > $1.date }
    }

    var foodLogs: [FoodLog] {
        library.foodLogs.sorted { $0.date > $1.date }
    }

    var progressPhotos: [ProgressPhotoLog] {
        library.progressPhotos.sorted { $0.date > $1.date }
    }

    var nutritionGoals: NutritionGoals {
        nutritionGoalHistory.first?.goals ?? .defaultGoals
    }

    var nutritionGoalHistory: [NutritionGoalLog] {
        library.nutritionGoalHistory.sorted { $0.date > $1.date }
    }

    var currentWeekProgress: FitnessWeekProgress {
        progress(forWeekContaining: Date())
    }

    var weeklyStreak: Int {
        let calendar = Calendar.current
        var cursor = calendar.startOfFitnessWeek(containing: Date())
        var streak = 0

        if progress(forWeekStarting: cursor).isComplete {
            streak += 1
            cursor = calendar.date(byAdding: .day, value: -7, to: cursor) ?? cursor
        } else {
            cursor = calendar.date(byAdding: .day, value: -7, to: cursor) ?? cursor
        }

        while progress(forWeekStarting: cursor).isComplete {
            streak += 1
            cursor = calendar.date(byAdding: .day, value: -7, to: cursor) ?? cursor
        }
        return streak
    }

    var nextLiftKind: FitnessWorkoutKind {
        let lastLift = workouts.first { $0.kind.isLift }
        return lastLift?.kind == .liftA ? .liftB : .liftA
    }

    func template(for kind: FitnessWorkoutKind) -> FitnessWorkoutTemplate? {
        var template = library.program.templates.first { $0.kind == kind }
            ?? FitnessProgram.defaultProgram.templates.first { $0.kind == kind }
        template?.exercises.removeAll { FitnessExerciseTemplate.isOptionalPlaceholder($0.name) }
        return template
    }

    func draftWorkout(kind: FitnessWorkoutKind) -> FitnessWorkoutLog {
        let template = template(for: kind)
        let templateExercises: [FitnessExerciseTemplate]
        if kind == .runAbs, template?.exercises.isEmpty != false {
            templateExercises = [FitnessExerciseTemplate(name: "Machine Crunch", defaultSetCount: 2)]
        } else {
            templateExercises = template?.exercises ?? []
        }
        return FitnessWorkoutLog(
            id: UUID(),
            date: Date(),
            templateID: template?.id,
            templateName: template?.name ?? kind.label,
            programVersion: library.program.version,
            kind: kind,
            durationMinutes: nil,
            runDistanceMiles: nil,
            exercises: templateExercises.map { exercise in
                FitnessExerciseLog(
                    id: UUID(),
                    name: exercise.name,
                    sets: (0..<max(1, exercise.defaultSetCount)).map { _ in
                        FitnessSetLog(id: UUID(), weight: nil, reps: nil, notes: "")
                    }
                )
            },
            notes: ""
        )
    }

    func saveWorkout(_ workout: FitnessWorkoutLog) {
        if let index = library.workouts.firstIndex(where: { $0.id == workout.id }) {
            library.workouts[index] = workout
        } else {
            library.workouts.insert(workout, at: 0)
        }
        save()
    }

    func deleteWorkout(_ workout: FitnessWorkoutLog) {
        library.workouts.removeAll { $0.id == workout.id }
        save()
    }

    func saveBodyWeight(_ log: BodyWeightLog) {
        if let index = library.bodyWeights.firstIndex(where: { $0.id == log.id }) {
            library.bodyWeights[index] = log
        } else {
            library.bodyWeights.insert(log, at: 0)
        }
        save()
    }

    func deleteBodyWeight(_ log: BodyWeightLog) {
        library.bodyWeights.removeAll { $0.id == log.id }
        save()
    }

    func saveFood(_ log: FoodLog) {
        if let index = library.foodLogs.firstIndex(where: { $0.id == log.id }) {
            library.foodLogs[index] = log
        } else {
            library.foodLogs.insert(log, at: 0)
        }
        save()
    }

    func deleteFood(_ log: FoodLog) {
        library.foodLogs.removeAll { $0.id == log.id }
        save()
    }

    func saveNutritionGoal(_ goalLog: NutritionGoalLog) {
        if let index = library.nutritionGoalHistory.firstIndex(where: { $0.id == goalLog.id }) {
            library.nutritionGoalHistory[index] = goalLog
        } else {
            library.nutritionGoalHistory.insert(goalLog, at: 0)
        }
        save()
    }

    func deleteNutritionGoal(_ goalLog: NutritionGoalLog) {
        library.nutritionGoalHistory.removeAll { $0.id == goalLog.id }
        save()
    }

    func nutritionGoals(on date: Date) -> NutritionGoals {
        let calendar = Calendar.current
        let dayEnd = calendar.date(byAdding: DateComponents(day: 1, second: -1), to: calendar.startOfDay(for: date)) ?? date
        return library.nutritionGoalHistory
            .filter { $0.date <= dayEnd }
            .sorted { $0.date > $1.date }
            .first?
            .goals ?? library.nutritionGoalHistory.sorted { $0.date < $1.date }.first?.goals ?? .defaultGoals
    }

    func foods(on date: Date) -> [FoodLog] {
        let calendar = Calendar.current
        return foodLogs.filter { calendar.isDate($0.date, inSameDayAs: date) }
    }

    func nutritionSummary(on date: Date) -> FitnessNutritionSummary {
        let logs = foods(on: date)
        return FitnessNutritionSummary(date: date, logs: logs)
    }

    func nutritionWeeklyAverage(forWeekContaining date: Date) -> FitnessNutritionSummary {
        let calendar = Calendar.current
        let start = calendar.startOfFitnessWeek(containing: date)
        let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        let daySummaries = days.map(nutritionSummary)
        let calories = daySummaries.map(\.calories).reduce(0, +) / 7
        let protein = daySummaries.map(\.proteinGrams).reduce(0, +) / 7
        return FitnessNutritionSummary(date: start, calories: calories, proteinGrams: protein, foodCount: daySummaries.map(\.foodCount).reduce(0, +))
    }

    func recentNutritionPoints(days: Int = 14) -> [FitnessProgressPoint] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        return (0..<days).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: -(days - 1 - offset), to: today) else { return nil }
            let summary = nutritionSummary(on: date)
            return FitnessProgressPoint(id: UUID(), date: date, value: Double(summary.calories))
        }
    }

    func saveProgressPhoto(data: Data, date: Date, weightLogID: UUID?, notes: String) throws {
        try fileManager.createDirectory(at: photosURL, withIntermediateDirectories: true)
        let id = UUID()
        let filename = "\(id.uuidString).jpg"
        let destination = photosURL.appendingPathComponent(filename)
        try data.write(to: destination, options: [.atomic])
        library.progressPhotos.insert(
            ProgressPhotoLog(id: id, date: date, imageFilename: filename, weightLogID: weightLogID, notes: notes),
            at: 0
        )
        save()
    }

    func deleteProgressPhoto(_ photo: ProgressPhotoLog) {
        library.progressPhotos.removeAll { $0.id == photo.id }
        try? fileManager.removeItem(at: progressPhotoURL(for: photo))
        save()
    }

    func progressPhotoURL(for photo: ProgressPhotoLog) -> URL {
        photosURL.appendingPathComponent(photo.imageFilename)
    }

    func updateRestTimer(seconds: TimeInterval) {
        library.restTimerSeconds = min(max(seconds, 15), 600)
        save()
    }

    func importWorkouts(from text: String) {
        do {
            let data = Data(text.utf8)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .formatted(Self.importDateFormatter)
            let imported = try decoder.decode([FitnessWorkoutImport].self, from: data)
            library.workouts.insert(contentsOf: imported.map(makeWorkout), at: 0)
            save()
        } catch {
            errorMessage = "Import failed. Paste a JSON array of workouts with date, kind, exercises, sets, and optional notes."
        }
    }

    func importWeights(from text: String) {
        do {
            let data = Data(text.utf8)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .formatted(Self.importDateFormatter)
            let imported = try decoder.decode([FitnessWeightImport].self, from: data)
            library.bodyWeights.insert(contentsOf: imported.map {
                BodyWeightLog(id: UUID(), date: $0.date, pounds: $0.pounds, notes: $0.notes ?? "")
            }, at: 0)
            save()
        } catch {
            errorMessage = "Import failed. Paste a JSON array of weights with date, pounds, and optional notes."
        }
    }

    func progress(forWeekContaining date: Date) -> FitnessWeekProgress {
        progress(forWeekStarting: Calendar.current.startOfFitnessWeek(containing: date))
    }

    func workouts(on date: Date) -> [FitnessWorkoutLog] {
        let calendar = Calendar.current
        return workouts.filter { calendar.isDate($0.date, inSameDayAs: date) }
    }

    func weights(on date: Date) -> [BodyWeightLog] {
        let calendar = Calendar.current
        return bodyWeights.filter { calendar.isDate($0.date, inSameDayAs: date) }
    }

    func recentActivity(limit: Int = 10) -> [FitnessActivityItem] {
        let workoutItems = library.workouts.map { FitnessActivityItem(id: $0.id, date: $0.date, kind: .workout($0)) }
        let foodItems = library.foodLogs.map { FitnessActivityItem(id: $0.id, date: $0.date, kind: .food($0)) }
        let weightItems = library.bodyWeights.map { FitnessActivityItem(id: $0.id, date: $0.date, kind: .weight($0)) }
        return (workoutItems + foodItems + weightItems)
            .sorted { $0.date > $1.date }
            .prefix(limit)
            .map { $0 }
    }

    func primaryLiftExerciseNames() -> [String] {
        Array(Set(
            library.program.templates
                .filter { $0.kind.isLift }
                .flatMap(\.exercises)
                .map(\.name)
                .filter { !$0.localizedCaseInsensitiveContains("optional") }
        ))
        .sorted()
    }

    func progressionPoints(for exerciseName: String) -> [FitnessProgressPoint] {
        library.workouts
            .flatMap { workout in
                workout.exercises
                    .filter { $0.name.caseInsensitiveCompare(exerciseName) == .orderedSame }
                    .compactMap { exercise -> FitnessProgressPoint? in
                        let best = exercise.sets.compactMap { set -> Double? in
                            guard let weight = set.weight, let reps = set.reps else { return nil }
                            return weight * Double(reps)
                        }.max()
                        guard let best else { return nil }
                        return FitnessProgressPoint(id: UUID(), date: workout.date, value: best)
                    }
            }
            .sorted { $0.date < $1.date }
    }

    func exportFitnessPackage() throws -> URL {
        let exportRoot = fileManager.temporaryDirectory.appendingPathComponent("Lyrical-Fitness-Export", isDirectory: true)
        if fileManager.fileExists(atPath: exportRoot.path) {
            try fileManager.removeItem(at: exportRoot)
        }
        try fileManager.createDirectory(at: exportRoot, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(library)
        try data.write(to: exportRoot.appendingPathComponent("fitness.json"), options: [.atomic])

        if !library.progressPhotos.isEmpty {
            let photoExportURL = exportRoot.appendingPathComponent("progress-photos", isDirectory: true)
            try fileManager.createDirectory(at: photoExportURL, withIntermediateDirectories: true)
            for photo in library.progressPhotos {
                let source = progressPhotoURL(for: photo)
                guard fileManager.fileExists(atPath: source.path) else { continue }
                try fileManager.copyItem(at: source, to: photoExportURL.appendingPathComponent(photo.imageFilename))
            }
        }

        return exportRoot
    }

    private func progress(forWeekStarting start: Date) -> FitnessWeekProgress {
        let calendar = Calendar.current
        let end = calendar.date(byAdding: .day, value: 7, to: start) ?? start
        let weekWorkouts = library.workouts.filter { $0.date >= start && $0.date < end }
        return FitnessWeekProgress(
            weekStart: start,
            liftCount: weekWorkouts.filter { $0.kind.isLift }.count,
            runCount: weekWorkouts.filter { $0.kind.isRun }.count
        )
    }

    private func makeWorkout(from imported: FitnessWorkoutImport) -> FitnessWorkoutLog {
        let kind = FitnessWorkoutKind(importName: imported.kind)
        let template = template(for: kind)
        return FitnessWorkoutLog(
            id: UUID(),
            date: imported.date,
            templateID: template?.id,
            templateName: imported.templateName ?? template?.name ?? kind.label,
            programVersion: library.program.version,
            kind: kind,
            durationMinutes: imported.durationMinutes,
            runDistanceMiles: imported.runDistanceMiles,
            exercises: imported.exercises.map { exercise in
                FitnessExerciseLog(
                    id: UUID(),
                    name: exercise.name,
                    sets: exercise.sets.map {
                        FitnessSetLog(id: UUID(), weight: $0.weight, reps: $0.reps, notes: $0.notes ?? "")
                    }
                )
            },
            notes: imported.notes ?? "",
            runPaceSecondsPerMile: imported.runPaceSecondsPerMile
        )
    }

    private func load() {
        do {
            try fileManager.createDirectory(at: appSupportURL, withIntermediateDirectories: true)
            try fileManager.createDirectory(at: photosURL, withIntermediateDirectories: true)
            guard fileManager.fileExists(atPath: libraryURL.path) else { return }
            let data = try Data(contentsOf: libraryURL)
            library = try JSONDecoder().decode(FitnessLibrary.self, from: data)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func save() {
        do {
            try fileManager.createDirectory(at: appSupportURL, withIntermediateDirectories: true)
            try fileManager.createDirectory(at: photosURL, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(library)
            try data.write(to: libraryURL, options: [.atomic])
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private var appSupportURL: URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("Lyrical", isDirectory: true)
    }

    private static let importDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}

struct FitnessWeekProgress: Equatable {
    var weekStart: Date
    var liftCount: Int
    var runCount: Int

    var isComplete: Bool {
        liftCount >= 3 && runCount >= 1
    }
}

struct FitnessProgressPoint: Identifiable, Equatable {
    var id: UUID
    var date: Date
    var value: Double
}

struct FitnessNutritionSummary: Equatable {
    var date: Date
    var calories: Int
    var proteinGrams: Double
    var foodCount: Int

    init(date: Date, logs: [FoodLog]) {
        self.date = date
        calories = logs.compactMap(\.calories).reduce(0, +)
        proteinGrams = logs.compactMap(\.proteinGrams).reduce(0, +)
        foodCount = logs.count
    }

    init(date: Date, calories: Int, proteinGrams: Double, foodCount: Int) {
        self.date = date
        self.calories = calories
        self.proteinGrams = proteinGrams
        self.foodCount = foodCount
    }
}

private struct FitnessWorkoutImport: Decodable {
    var date: Date
    var kind: String
    var templateName: String?
    var durationMinutes: Double?
    var runDistanceMiles: Double?
    var runPaceSecondsPerMile: Int?
    var exercises: [FitnessExerciseImport]
    var notes: String?
}

private struct FitnessExerciseImport: Decodable {
    var name: String
    var sets: [FitnessSetImport]
}

private struct FitnessSetImport: Decodable {
    var weight: Double?
    var reps: Int?
    var notes: String?
}

private struct FitnessWeightImport: Decodable {
    var date: Date
    var pounds: Double
    var notes: String?
}

struct FitnessActivityItem: Identifiable {
    enum Kind {
        case workout(FitnessWorkoutLog)
        case food(FoodLog)
        case weight(BodyWeightLog)
    }

    var id: UUID
    var date: Date
    var kind: Kind
}

private extension FitnessWorkoutKind {
    init(importName: String) {
        let normalized = importName.lowercased().replacingOccurrences(of: "[^a-z0-9]", with: "", options: .regularExpression)
        switch normalized {
        case "a", "workouta", "lifta": self = .liftA
        case "b", "workoutb", "liftb": self = .liftB
        case "run", "running": self = .run
        case "runabs", "runandabs": self = .runAbs
        case "easyrun", "optionalrun": self = .easyRun
        default: self = .liftA
        }
    }
}

private extension Calendar {
    func startOfFitnessWeek(containing date: Date) -> Date {
        let dayStart = startOfDay(for: date)
        let weekday = component(.weekday, from: dayStart)
        let daysSinceMonday = (weekday + 5) % 7
        return self.date(byAdding: .day, value: -daysSinceMonday, to: dayStart) ?? dayStart
    }
}

private struct ProjectLibrary: Codable {
    var projects: [LyricalProject]
    var selectedProjectID: UUID?
}
