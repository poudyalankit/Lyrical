import SwiftUI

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
