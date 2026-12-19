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

    var clipEnd: TimeInterval {
        clipStart + clipDuration
    }

    var songEndTime: TimeInterval {
        max(segments.lazy.map(\.endTime).max() ?? clipDuration, audioDuration ?? 0)
    }

    var activeSegments: [LyricSegment] {
        segments.compactMap { source in
            let start = max(0, source.startTime)
            let end = max(start + 0.25, source.endTime)
            guard end > clipStart && start < clipEnd else { return nil }
            var clipped = timelineSegment(source)
            clipped.startTime = max(start, clipStart)
            clipped.endTime = min(end, clipEnd)
            return clipped
        }
    }

    func timelineSegment(_ segment: LyricSegment) -> LyricSegment {
        var adjusted = segment
        adjusted.startTime = max(0, segment.startTime)
        adjusted.endTime = max(adjusted.startTime + 0.25, segment.endTime)
        guard segment.wordOffset != 0 else { return adjusted }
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

    var starredTake: Take? {
        guard let starredTakeID else { return nil }
        return takes.first { $0.id == starredTakeID }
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
