import SwiftUI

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
