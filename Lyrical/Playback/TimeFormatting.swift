import Foundation

func format(_ time: TimeInterval) -> String {
    let minutes = Int(time / 60)
    let seconds = time.truncatingRemainder(dividingBy: 60)
    return String(format: "%d:%05.2f", minutes, seconds)
}

func signedFormat(_ time: TimeInterval) -> String {
    String(format: "%@%.2fs", time >= 0 ? "+" : "-", abs(time))
}
