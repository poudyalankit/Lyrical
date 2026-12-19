import Foundation

enum LRCParser {
    static func parse(_ text: String, fallbackSegmentDuration: TimeInterval = 3.0) -> [LyricSegment] {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<") {
            let ttmlSegments = TTMLParser.parse(text)
            if ttmlSegments.isEmpty == false {
                return ttmlSegments
            }
        }

        let timestampPattern = #"\[(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?\]"#
        let wordTimestampPattern = #"<(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?>"#
        let regex = try? NSRegularExpression(pattern: timestampPattern)
        let wordRegex = try? NSRegularExpression(pattern: wordTimestampPattern)

        var timedLines: [(time: TimeInterval, lyric: String, words: [LyricWordTiming])] = []
        for rawLine in text.components(separatedBy: .newlines) {
            guard let regex else { continue }
            let range = NSRange(rawLine.startIndex..<rawLine.endIndex, in: rawLine)
            let matches = regex.matches(in: rawLine, range: range)

            guard let last = matches.last, let stamp = Range(last.range, in: rawLine) else { continue }
            let lyricBody = String(rawLine[stamp.upperBound...])
            let words = parseWordTimings(in: lyricBody, with: wordRegex, start: time(from: matches[0], in: rawLine))
            let lyric = cleanLyric(lyricBody)
            guard lyric.isEmpty == false else { continue }

            for match in matches {
                let start = time(from: match, in: rawLine)
                let shift = start - time(from: matches[0], in: rawLine)
                let adjusted = shift == 0 ? words : words.map {
                    LyricWordTiming(id: UUID(), text: $0.text, time: $0.time + shift)
                }
                timedLines.append((start, lyric, adjusted))
            }
        }

        let sortedLines = timedLines.sorted { $0.time < $1.time }
        return sortedLines
            .enumerated()
            .map { index, line in
                let nextStart = sortedLines.dropFirst(index + 1).first?.time
                return LyricSegment(
                    id: UUID(),
                    order: index,
                    text: line.lyric,
                    notes: "",
                    words: line.words.isEmpty ? inferredWordTimings(for: line.lyric, start: line.time, end: nextStart ?? line.time + fallbackSegmentDuration) : line.words,
                    startTime: line.time,
                    endTime: max(line.time + 0.25, nextStart ?? line.time + fallbackSegmentDuration),
                    wordOffset: 0,
                    leadInDuration: 0,
                    leadOutDuration: 0,
                    isGuideAudioMuted: false,
                    takes: [],
                    starredTakeID: nil
                )
            }
    }

    private static func parseWordTimings(in text: String, with regex: NSRegularExpression?, start: TimeInterval) -> [LyricWordTiming] {
        guard let regex else { return [] }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        let matches = regex.matches(in: text, range: range)

        guard let first = matches.first, let stamp = Range(first.range, in: text) else { return [] }
        let prefix = text[..<stamp.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        var words = prefix.isEmpty ? [] : [LyricWordTiming(id: UUID(), text: prefix, time: start)]
        let timed: [LyricWordTiming] = matches.enumerated().compactMap { index, match in
            let wordStart = match.range.location + match.range.length
            let wordEnd = index + 1 < matches.count ? matches[index + 1].range.location : text.utf16.count
            guard wordEnd > wordStart,
                  let range = Range(NSRange(location: wordStart, length: wordEnd - wordStart), in: text)
            else { return nil }
            let word = text[range]
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "<>"))
            guard word.isEmpty == false else { return nil }
            return LyricWordTiming(id: UUID(), text: word, time: time(from: match, in: text))
        }
        words.append(contentsOf: timed)
        return words
    }

    fileprivate static func inferredWordTimings(for lyric: String, start: TimeInterval, end: TimeInterval) -> [LyricWordTiming] {
        let parts = lyric.split(separator: " ").map(String.init)
        guard parts.isEmpty == false else { return [] }
        let step = max(0.05, (end - start) / Double(parts.count))
        return parts.enumerated().map { index, word in
            LyricWordTiming(id: UUID(), text: word, time: start + Double(index) * step)
        }
    }

    private static func cleanLyric(_ text: String) -> String {
        let cleaned = text.replacingOccurrences(of: #"<\d{1,2}:\d{2}(?:[.:]\d{1,3})?>"#, with: " ", options: .regularExpression)
        return cleaned
            .split(separator: " ")
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func time(from match: NSTextCheckingResult, in text: String) -> TimeInterval {
        let minutes = capture(match, at: 1, in: text).flatMap(Double.init) ?? 0
        let seconds = capture(match, at: 2, in: text).flatMap(Double.init) ?? 0
        let fractionText = capture(match, at: 3, in: text) ?? "0"
        let fraction = Double(fractionText) ?? 0
        let scale = pow(10.0, Double(fractionText.count))
        return minutes * 60 + seconds + fraction / scale
    }

    private static func capture(_ match: NSTextCheckingResult, at index: Int, in text: String) -> String? {
        guard match.range(at: index).location != NSNotFound,
              let range = Range(match.range(at: index), in: text)
        else { return nil }
        return String(text[range])
    }
}

private final class TTMLParser: NSObject, XMLParserDelegate {
    private struct ParsedLine {
        var start: TimeInterval
        var end: TimeInterval
        var text: String
        var words: [LyricWordTiming]
    }

    private var lines: [ParsedLine] = []
    private var currentLineStart: TimeInterval?
    private var currentLineEnd: TimeInterval?
    private var currentLineText = ""
    private var currentWords: [LyricWordTiming] = []
    private var currentSpanStart: TimeInterval?
    private var currentSpanText = ""

    static func parse(_ text: String) -> [LyricSegment] {
        guard let data = text.data(using: .utf8) else { return [] }
        let delegate = TTMLParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldProcessNamespaces = false
        guard parser.parse() else { return [] }

        return delegate.lines
            .sorted { $0.start < $1.start }
            .enumerated()
            .map { index, line in
                LyricSegment(
                    id: UUID(),
                    order: index,
                    text: line.text,
                    notes: "",
                    words: line.words.isEmpty ? LRCParser.inferredWordTimings(for: line.text, start: line.start, end: line.end) : line.words,
                    startTime: line.start,
                    endTime: max(line.start + 0.25, line.end),
                    wordOffset: 0,
                    leadInDuration: 0,
                    leadOutDuration: 0,
                    isGuideAudioMuted: false,
                    takes: [],
                    starredTakeID: nil
                )
            }
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let name = elementName.lowercased()
        if name == "p" {
            currentLineStart = Self.time(from: attributeDict["begin"])
            currentLineEnd = Self.time(from: attributeDict["end"])
            currentLineText = ""
            currentWords = []
        } else if name == "span" {
            currentSpanStart = Self.time(from: attributeDict["begin"])
            currentSpanText = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard currentLineStart != nil else { return }
        currentLineText += string
        if currentSpanStart != nil {
            currentSpanText += string
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let name = elementName.lowercased()
        if name == "span" {
            let word = currentSpanText.trimmingCharacters(in: .whitespacesAndNewlines)
            if word.isEmpty == false, let time = currentSpanStart {
                currentWords.append(LyricWordTiming(id: UUID(), text: word, time: time))
            }
            currentSpanStart = nil
            currentSpanText = ""
        } else if name == "p" {
            let lyric = Self.normalizedText(currentLineText)
            if lyric.isEmpty == false, let start = currentLineStart {
                let fallbackEnd = currentWords.last.map { max(start + 0.25, $0.time + 0.25) } ?? start + 3
                lines.append(ParsedLine(start: start, end: currentLineEnd ?? fallbackEnd, text: lyric, words: currentWords))
            }
            currentLineStart = nil
            currentLineEnd = nil
            currentLineText = ""
            currentWords = []
        }
    }

    private static func time(from text: String?) -> TimeInterval? {
        guard let text else { return nil }
        if text.hasSuffix("s") {
            let milliseconds = text.hasSuffix("ms")
            guard let value = Double(text.dropLast(milliseconds ? 2 : 1)), value.isFinite, value >= 0 else { return nil }
            return milliseconds ? value / 1000 : value
        }
        let parts = text.split(separator: ":").map(String.init)
        guard parts.count == 3,
              let hours = Double(parts[0]),
              let minutes = Double(parts[1]),
              let seconds = Double(parts[2])
        else { return nil }
        return hours * 3600 + minutes * 60 + seconds
    }

    private static func normalizedText(_ text: String) -> String {
        text.components(separatedBy: .whitespacesAndNewlines)
            .filter { $0.isEmpty == false }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
