import Foundation

@main
struct LyricalChecks {
    static func main() throws {
        let lines = LRCParser.parse("[00:04]Next\n[00:01.25]<00:01.25>Sing <00:02>along")
        precondition(lines.count == 2 && lines[0].startTime == 1.25)
        precondition(lines[0].words.map(\.time) == [1.25, 2])
        precondition(lines[0].endTime == 4 && lines[1].endTime == 7)
        precondition(LRCParser.parse("[ar:Artist]\nNo timestamps").isEmpty)

        let repeated = LRCParser.parse("[00:01][00:11]🎵 Go <00:02.75>now")
        precondition(repeated[0].words.map(\.text) == ["🎵 Go", "now"])
        precondition(repeated[1].words.map(\.time) == [11, 12.75])
        let inferred = LRCParser.parse("[00:03]Two words\n[00:07]Next")
        precondition(inferred[0].words.map(\.time) == [3, 5])

        let ttml = LRCParser.parse("""
        <tt><body><p begin="1s" end="3s"><span begin="1200ms">Sing</span> <span begin="2s">along</span></p></body></tt>
        """)
        precondition(ttml.first?.text == "Sing along")
        precondition(ttml.first?.words.map(\.time) == [1.2, 2])

        var project = LyricalProject(id: UUID(), title: "Sample", audioFileName: "sample.wav",
                                     segments: lines, clipStart: 2, clipDuration: 2,
                                     createdAt: .now, updatedAt: .now)
        project.segments[0].wordOffset = 0.25
        let clip = project.activeSegments
        precondition(clip.count == 1 && clip[0].startTime == 2 && clip[0].endTime == 4)
        precondition(clip[0].words.map(\.time) == [1.5, 2.25])
        precondition(project.sourceSegment(for: clip[0])?.startTime == 1.25)
        precondition(project.segments[0].words[0].time == 1.25)
        let encoded = try JSONEncoder().encode(project)
        let decoded = try JSONDecoder().decode(LyricalProject.self, from: encoded)
        precondition(decoded == project)
        print("Passed lyric timing, clip boundaries, offsets and project persistence checks.")
    }
}
