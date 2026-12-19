import SwiftUI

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
