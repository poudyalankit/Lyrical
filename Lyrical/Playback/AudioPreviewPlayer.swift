import AVFoundation
import Combine

@MainActor
final class AudioPreviewPlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var isPlaying = false
    @Published var currentTime: TimeInterval = 0
    private var player: AVAudioPlayer?
    private var stopTime: TimeInterval = 0
    private var timer: Timer?
    private var currentURL: URL?

    func play(url: URL, start: TimeInterval, end: TimeInterval) {
        stop()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            player.prepareToPlay()
            player.currentTime = max(0, start)
            self.player = player
            currentURL = url
            stopTime = max(start + 0.25, end)
            currentTime = player.currentTime
            isPlaying = true
            player.play()

            startTimer()
        } catch {
            isPlaying = false
        }
    }

    func pause() {
        timer?.invalidate()
        timer = nil
        currentTime = player?.currentTime ?? currentTime
        player?.pause()
        isPlaying = false
    }

    func seek(to time: TimeInterval, end: TimeInterval, resume: Bool) {
        let clamped = max(0, min(time, end))
        stopTime = max(clamped + 0.25, end)
        currentTime = clamped
        if let player {
            player.currentTime = clamped
            if resume {
                isPlaying = true
                player.play()
                startTimer()
            }
        } else if resume, let currentURL {
            play(url: currentURL, start: clamped, end: end)
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        player?.stop()
        player = nil
        isPlaying = false
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            stop()
        }
    }

    private func tick() {
        guard let player else {
            stop()
            return
        }

        currentTime = player.currentTime
        if player.currentTime >= stopTime {
            stop()
        }
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
    }
}
