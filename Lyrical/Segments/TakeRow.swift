import SwiftUI
import AVKit

struct TakeRow: View {
    @EnvironmentObject private var store: ProjectStore
    let segment: LyricSegment
    let take: Take
    @State private var isPreviewingFullTake = false

    var body: some View {
        HStack {
            Button {
                isPreviewingFullTake = true
            } label: {
                Label(take.createdAt.formatted(date: .abbreviated, time: .shortened), systemImage: "play.rectangle")
            }

            Spacer()

            Button {
                store.starTake(take, for: segment)
            } label: {
                Image(systemName: segment.starredTakeID == take.id ? "star.fill" : "star")
            }
            .buttonStyle(.borderless)

            Button(role: .destructive) {
                store.deleteTake(take, from: segment)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
        }
        .sheet(isPresented: $isPreviewingFullTake) {
            AutoRotatingVideoPlayer(url: store.takeURL(for: take))
                .ignoresSafeArea()
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                store.deleteTake(take, from: segment)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }
}

struct AutoRotatingVideoPlayer: View {
    let url: URL
    @State private var player: AVPlayer
    @State private var rotateForPortrait = false

    init(url: URL) {
        self.url = url
        _player = State(initialValue: AVPlayer(url: url))
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black
                VideoPlayer(player: player)
                    .aspectRatio(contentMode: .fit)
                    .rotationEffect(.degrees(rotateForPortrait ? 90 : 0))
                    .frame(
                        width: rotateForPortrait ? proxy.size.height : proxy.size.width,
                        height: rotateForPortrait ? proxy.size.width : proxy.size.height
                    )
                    .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
            }
        }
        .task(id: url) {
            rotateForPortrait = await Self.needsPreviewRotation(url: url)
            player.replaceCurrentItem(with: AVPlayerItem(url: url))
            player.play()
        }
        .onDisappear {
            player.pause()
        }
    }

    private static func needsPreviewRotation(url: URL) async -> Bool {
        let asset = AVURLAsset(url: url)
        guard let videoTrack = try? await asset.loadTracks(withMediaType: .video).first,
              let naturalSize = try? await videoTrack.load(.naturalSize),
              let preferredTransform = try? await videoTrack.load(.preferredTransform)
        else { return false }

        let displayRect = CGRect(origin: .zero, size: naturalSize)
            .applying(preferredTransform)
            .standardized
        return displayRect.width > displayRect.height
    }
}
