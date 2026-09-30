import Foundation

struct LyricalProject: Identifiable, Codable, Equatable {
    var id: UUID
    var title: String
    var audioFileName: String
    var audioDuration: TimeInterval?
    var lyricSourceText: String?
    var segments: [LyricSegment]
    var clipStart: TimeInterval
    var clipDuration: TimeInterval
    var createdAt: Date
    var updatedAt: Date

    var completedCount: Int {
        activeSegments.filter { $0.starredTakeID != nil }.count
    }

    var progress: Double {
        guard activeSegments.isEmpty == false else { return 0 }
        return Double(completedCount) / Double(activeSegments.count)
    }

    var clipEnd: TimeInterval {
        clipStart + clipDuration
    }

    var songEndTime: TimeInterval {
        max(segments.map(\.endTime).max() ?? clipDuration, audioDuration ?? 0)
    }

    var activeSegments: [LyricSegment] {
        segments
            .map(timelineSegment)
            .filter { $0.endTime > clipStart && $0.startTime < clipEnd }
            .map { segment in
                var clipped = segment
                clipped.startTime = max(segment.startTime, clipStart)
                clipped.endTime = min(segment.endTime, clipEnd)
                return clipped
            }
    }

    func timelineSegment(_ segment: LyricSegment) -> LyricSegment {
        var adjusted = segment
        adjusted.startTime = max(0, segment.startTime)
        adjusted.endTime = max(adjusted.startTime + 0.25, segment.endTime)
        adjusted.words = segment.words.map { word in
            LyricWordTiming(id: word.id, text: word.text, time: max(0, word.time + segment.wordOffset))
        }
        return adjusted
    }

    func sourceSegment(for adjustedSegment: LyricSegment) -> LyricSegment? {
        segments.first { $0.id == adjustedSegment.id }
    }
}

extension LyricalProject {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        audioFileName = try container.decode(String.self, forKey: .audioFileName)
        audioDuration = try container.decodeIfPresent(TimeInterval.self, forKey: .audioDuration)
        lyricSourceText = try container.decodeIfPresent(String.self, forKey: .lyricSourceText)
        segments = try container.decode([LyricSegment].self, forKey: .segments)
        clipStart = try container.decodeIfPresent(TimeInterval.self, forKey: .clipStart) ?? 0
        clipDuration = try container.decodeIfPresent(TimeInterval.self, forKey: .clipDuration) ?? min(30, segments.map(\.endTime).max() ?? 30)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
    }
}

struct LyricSegment: Identifiable, Codable, Equatable {
    var id: UUID
    var order: Int
    var text: String
    var notes: String
    var words: [LyricWordTiming]
    var startTime: TimeInterval
    var endTime: TimeInterval
    var wordOffset: TimeInterval
    var leadInDuration: TimeInterval
    var leadOutDuration: TimeInterval
    var isGuideAudioMuted: Bool
    var takes: [Take]
    var starredTakeID: UUID?

    var duration: TimeInterval {
        max(0.25, endTime - startTime)
    }

    var status: SegmentStatus {
        if starredTakeID != nil { return .perfected }
        if takes.isEmpty == false { return .recorded }
        return .empty
    }
}

extension LyricSegment {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        order = try container.decode(Int.self, forKey: .order)
        text = try container.decode(String.self, forKey: .text)
        notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
        words = try container.decodeIfPresent([LyricWordTiming].self, forKey: .words) ?? []
        startTime = try container.decode(TimeInterval.self, forKey: .startTime)
        endTime = try container.decode(TimeInterval.self, forKey: .endTime)
        wordOffset = try container.decodeIfPresent(TimeInterval.self, forKey: .wordOffset) ?? 0
        leadInDuration = try container.decodeIfPresent(TimeInterval.self, forKey: .leadInDuration) ?? 0
        leadOutDuration = try container.decodeIfPresent(TimeInterval.self, forKey: .leadOutDuration) ?? 0
        isGuideAudioMuted = try container.decodeIfPresent(Bool.self, forKey: .isGuideAudioMuted) ?? false
        takes = try container.decode([Take].self, forKey: .takes)
        starredTakeID = try container.decodeIfPresent(UUID.self, forKey: .starredTakeID)
    }
}

struct LyricWordTiming: Identifiable, Codable, Equatable {
    var id: UUID
    var text: String
    var time: TimeInterval
}

struct Take: Identifiable, Codable, Equatable {
    var id: UUID
    var fileName: String
    var createdAt: Date
    var duration: TimeInterval
    var sourceStartTime: TimeInterval
    var sourceDuration: TimeInterval?
    var songStartTime: TimeInterval?
    var songDuration: TimeInterval?
    var songVolume: Double
    var originalAudioVolume: Double
    var isAppRecorded: Bool
}

extension Take {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        fileName = try container.decode(String.self, forKey: .fileName)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        duration = try container.decode(TimeInterval.self, forKey: .duration)
        sourceStartTime = try container.decodeIfPresent(TimeInterval.self, forKey: .sourceStartTime) ?? 0
        sourceDuration = try container.decodeIfPresent(TimeInterval.self, forKey: .sourceDuration)
        songStartTime = try container.decodeIfPresent(TimeInterval.self, forKey: .songStartTime)
        songDuration = try container.decodeIfPresent(TimeInterval.self, forKey: .songDuration)
        songVolume = try container.decodeIfPresent(Double.self, forKey: .songVolume) ?? 1
        originalAudioVolume = try container.decodeIfPresent(Double.self, forKey: .originalAudioVolume) ?? 0
        isAppRecorded = try container.decodeIfPresent(Bool.self, forKey: .isAppRecorded) ?? (originalAudioVolume == 0)
    }
}

enum SegmentStatus: String, Codable {
    case empty
    case recorded
    case perfected

    var label: String {
        switch self {
        case .empty: "Needs take"
        case .recorded: "Review"
        case .perfected: "Starred"
        }
    }
}

struct FitnessLibrary: Codable, Equatable {
    var workouts: [FitnessWorkoutLog]
    var bodyWeights: [BodyWeightLog]
    var foodLogs: [FoodLog]
    var progressPhotos: [ProgressPhotoLog]
    var nutritionGoalHistory: [NutritionGoalLog]
    var program: FitnessProgram
    var restTimerSeconds: TimeInterval

    static let empty = FitnessLibrary(
        workouts: [],
        bodyWeights: [],
        foodLogs: [],
        progressPhotos: [],
        nutritionGoalHistory: [],
        program: .defaultProgram,
        restTimerSeconds: 120
    )

    init(
        workouts: [FitnessWorkoutLog],
        bodyWeights: [BodyWeightLog],
        foodLogs: [FoodLog],
        progressPhotos: [ProgressPhotoLog] = [],
        nutritionGoalHistory: [NutritionGoalLog] = [],
        program: FitnessProgram,
        restTimerSeconds: TimeInterval
    ) {
        self.workouts = workouts
        self.bodyWeights = bodyWeights
        self.foodLogs = foodLogs
        self.progressPhotos = progressPhotos
        self.nutritionGoalHistory = nutritionGoalHistory
        self.program = program
        self.restTimerSeconds = restTimerSeconds
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        workouts = try container.decodeIfPresent([FitnessWorkoutLog].self, forKey: .workouts) ?? []
        bodyWeights = try container.decodeIfPresent([BodyWeightLog].self, forKey: .bodyWeights) ?? []
        foodLogs = try container.decodeIfPresent([FoodLog].self, forKey: .foodLogs) ?? []
        progressPhotos = try container.decodeIfPresent([ProgressPhotoLog].self, forKey: .progressPhotos) ?? []
        nutritionGoalHistory = try container.decodeIfPresent([NutritionGoalLog].self, forKey: .nutritionGoalHistory) ?? []
        program = try container.decodeIfPresent(FitnessProgram.self, forKey: .program) ?? .defaultProgram
        restTimerSeconds = try container.decodeIfPresent(TimeInterval.self, forKey: .restTimerSeconds) ?? 120
    }
}

struct FitnessProgram: Codable, Equatable {
    var version: Int
    var templates: [FitnessWorkoutTemplate]

    static let defaultProgram = FitnessProgram(version: 2, templates: [
        FitnessWorkoutTemplate(
            id: "lift-a-v1",
            name: "Workout A",
            kind: .liftA,
            exercises: [
                FitnessExerciseTemplate(name: "Hack Squat", defaultSetCount: 3),
                FitnessExerciseTemplate(name: "Incline DB Press", defaultSetCount: 3),
                FitnessExerciseTemplate(name: "Chest-Supported Row", defaultSetCount: 3),
                FitnessExerciseTemplate(name: "Lat Pulldown", defaultSetCount: 3)
            ]
        ),
        FitnessWorkoutTemplate(
            id: "lift-b-v1",
            name: "Workout B",
            kind: .liftB,
            exercises: [
                FitnessExerciseTemplate(name: "Leg Press", defaultSetCount: 3),
                FitnessExerciseTemplate(name: "Machine Chest Press", defaultSetCount: 3),
                FitnessExerciseTemplate(name: "Seated Cable Row", defaultSetCount: 3),
                FitnessExerciseTemplate(name: "Seated Leg Curl", defaultSetCount: 3)
            ]
        ),
        FitnessWorkoutTemplate(id: "run-v2", name: "Run", kind: .run, exercises: [])
    ])
}

struct FitnessWorkoutTemplate: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var kind: FitnessWorkoutKind
    var exercises: [FitnessExerciseTemplate]
}

struct FitnessExerciseTemplate: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var defaultSetCount: Int

    static func isOptionalPlaceholder(_ name: String) -> Bool {
        ["optional", "optional: lateral raise or triceps"].contains(
            name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        )
    }
}

enum FitnessAccessory: String, Codable, CaseIterable, Identifiable {
    case lateralRaise = "Dumbbell Lateral Raise"
    case triceps = "Rope Triceps Pushdown"
    case rearDeltFly = "Rear Delt Fly (Machine)"
    case hammerCurl = "Hammer Curl"

    var id: String { rawValue }

    static func options(for kind: FitnessWorkoutKind) -> [FitnessAccessory] {
        switch kind {
        case .liftA: [.lateralRaise, .triceps]
        case .liftB: [.rearDeltFly, .hammerCurl]
        default: []
        }
    }

    func makeExercise() -> FitnessExerciseLog {
        let count = self == .lateralRaise || self == .triceps ? 2 : 3
        return FitnessExerciseLog(
            id: UUID(), name: rawValue,
            sets: (0..<count).map { _ in FitnessSetLog(id: UUID(), weight: nil, reps: nil, notes: "") },
            accessory: self
        )
    }
}

enum FitnessWorkoutKind: String, Codable, CaseIterable {
    case liftA
    case liftB
    case run
    // Retain historical combined sessions without changing their recorded data.
    case runAbs
    case easyRun

    static let allCases: [FitnessWorkoutKind] = [.liftA, .liftB, .run]

    var label: String {
        switch self {
        case .liftA: "Workout A"
        case .liftB: "Workout B"
        case .run: "Run"
        case .runAbs: "Run + Abs"
        case .easyRun: "Easy Run"
        }
    }

    var isLift: Bool {
        self == .liftA || self == .liftB
    }

    var isRun: Bool {
        self == .run || self == .runAbs || self == .easyRun
    }
}

struct FitnessWorkoutLog: Identifiable, Codable, Equatable {
    var id: UUID
    var date: Date
    var templateID: String?
    var templateName: String
    var programVersion: Int
    var kind: FitnessWorkoutKind
    var durationMinutes: Double?
    var runDistanceMiles: Double?
    var exercises: [FitnessExerciseLog]
    var notes: String
    var runPaceSecondsPerMile: Int?

    var effectiveRunPace: Int? {
        if let runPaceSecondsPerMile { return runPaceSecondsPerMile }
        guard let durationMinutes, let runDistanceMiles,
              durationMinutes.isFinite, runDistanceMiles.isFinite,
              durationMinutes > 0, runDistanceMiles > 0 else { return nil }
        let seconds = durationMinutes * 60 / runDistanceMiles
        guard seconds < Double(Int.max) else { return nil }
        return Int(seconds.rounded())
    }

    var clipboardSummary: String {
        func number(_ value: Double) -> String {
            value.formatted(.number.precision(.fractionLength(0...8)).grouping(.never))
        }

        var sections = ["\(templateName)\n\(date.formatted(date: .abbreviated, time: .omitted))"]
        if kind.isRun {
            var metrics: [String] = []
            if let miles = runDistanceMiles { metrics.append("Distance: \(number(miles)) miles") }
            if let pace = effectiveRunPace {
                metrics.append(String(format: "Pace: %d:%02d /mile", pace / 60, pace % 60))
            }
            if let duration = durationMinutes { metrics.append("Duration: \(number(duration)) minutes") }
            if !metrics.isEmpty { sections.append(metrics.joined(separator: "\n")) }
        }

        for exercise in exercises {
            var lines = [exercise.name]
            for (index, set) in exercise.sets.enumerated() {
                let note = set.notes.trimmingCharacters(in: .whitespacesAndNewlines)
                if set.weight == nil && set.reps == nil {
                    lines.append("Set \(index + 1): Not logged")
                } else {
                    let weight = set.weight.map { "\(number($0)) lbs" } ?? "Weight not logged"
                    let reps = set.reps.map { "\($0) reps" } ?? "Reps not logged"
                    lines.append("Set \(index + 1): \(weight) x \(reps)")
                }
                if !note.isEmpty { lines.append("  Note: \(note)") }
            }
            if exercise.sets.isEmpty { lines.append("No sets logged") }
            sections.append(lines.joined(separator: "\n"))
        }
        let sessionNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !sessionNotes.isEmpty { sections.append("Notes: \(sessionNotes)") }
        return sections.joined(separator: "\n\n")
    }
}

struct FitnessExerciseLog: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var sets: [FitnessSetLog]
    var isAbs: Bool?
    var accessory: FitnessAccessory?

    var accessoryKind: FitnessAccessory? {
        accessory ?? FitnessAccessory.allCases.first {
            $0.rawValue.caseInsensitiveCompare(name.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame
        }
    }

    var isEmptyOptionalPlaceholder: Bool {
        FitnessExerciseTemplate.isOptionalPlaceholder(name) && sets.allSatisfy {
            $0.weight == nil && $0.reps == nil && $0.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    var isAbsExercise: Bool {
        isAbs ?? (name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "machine crunch")
    }

    static func machineCrunch() -> FitnessExerciseLog {
        FitnessExerciseLog(
            id: UUID(), name: "Machine Crunch",
            sets: (0..<2).map { _ in FitnessSetLog(id: UUID(), weight: nil, reps: nil, notes: "") },
            isAbs: true
        )
    }
}

struct FitnessSetLog: Identifiable, Codable, Equatable {
    var id: UUID
    var weight: Double?
    var reps: Int?
    var notes: String
}

struct BodyWeightLog: Identifiable, Codable, Equatable {
    var id: UUID
    var date: Date
    var pounds: Double
    var notes: String
}

struct FoodLog: Identifiable, Codable, Equatable {
    var id: UUID
    var date: Date
    var title: String
    var calories: Int?
    var proteinGrams: Double?
    var notes: String
}

struct NutritionGoals: Codable, Equatable {
    var dailyCalories: Int?
    var dailyProteinGrams: Double?

    static let defaultGoals = NutritionGoals(dailyCalories: nil, dailyProteinGrams: nil)
}

struct NutritionGoalLog: Identifiable, Codable, Equatable {
    var id: UUID
    var date: Date
    var goals: NutritionGoals
}

struct ProgressPhotoLog: Identifiable, Codable, Equatable {
    var id: UUID
    var date: Date
    var imageFilename: String
    var weightLogID: UUID?
    var notes: String
}
