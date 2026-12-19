import SwiftUI
import UniformTypeIdentifiers

struct ProjectSetupView: View {
    @EnvironmentObject private var store: ProjectStore
    var onDone: (() -> Void)? = nil
    @State private var title = ""
    @State private var audioURL: URL?
    @State private var lyricsFileName: String?
    @State private var lrcText = ""
    @State private var parsedLines: [LyricSegment] = []
    @State private var pendingImporter: Importer?
    @State private var isImporterPresented = false

    @State private var isCreating = false

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Create a project")
                    .font(.largeTitle.bold())
                Text("Import a song and timestamped LRC or TTML lyrics to split recording into lyric-sized takes.")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }

            TextField("Project name", text: $title)
                .textFieldStyle(.roundedBorder)

            VStack(alignment: .leading, spacing: 8) {
                Button {
                    presentImporter(.audio)
                } label: {
                    Label(audioURL == nil ? "Choose MP3 or WAV" : "Change Song", systemImage: "waveform")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                if let audioURL {
                    Label(audioURL.lastPathComponent, systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.green)
                        .lineLimit(1)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Button {
                    presentImporter(.lyrics)
                } label: {
                    Label(lrcText.isEmpty ? "Choose Lyrics" : "Change Lyrics", systemImage: "text.quote")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                if lyricsFileName != nil && parsedLines.isEmpty {
                    Text("No timed lyrics found. Choose an LRC or TTML file.").foregroundStyle(.red)
                } else if let lyricsFileName {
                    Label("\(lyricsFileName) • \(parsedLines.count) lines", systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.green)
                        .lineLimit(1)
                }
            }

            Button {
                guard let audioURL else { return }
                isCreating = true
                Task {
                    defer { isCreating = false }
                    if await store.createProject(title: title, audioSourceURL: audioURL, lrcText: lrcText, segments: parsedLines) {
                        onDone?()
                    }
                }
            } label: {
                Label("Build Segment Timeline", systemImage: "sparkles")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(audioURL == nil || parsedLines.isEmpty || isCreating)

            Spacer()
        }
        .padding()
        .fileImporter(
            isPresented: $isImporterPresented,
            allowedContentTypes: pendingImporter?.allowedTypes ?? []
        ) { result in
            handleImport(result)
        }
    }

    private func presentImporter(_ importer: Importer) {
        pendingImporter = importer
        isImporterPresented = true
    }

    private func handleImport(_ result: Result<URL, Error>) {
        guard let pendingImporter else { return }
        defer {
            self.pendingImporter = nil
            isImporterPresented = false
        }

        do {
            let url = try result.get()
            switch pendingImporter {
            case .audio:
                audioURL = url
            case .lyrics:
                let access = url.startAccessingSecurityScopedResource()
                defer {
                    if access { url.stopAccessingSecurityScopedResource() }
                }
                lrcText = try String(contentsOf: url, encoding: .utf8)
                parsedLines = LRCParser.parse(lrcText)
                lyricsFileName = url.lastPathComponent
            }
        } catch {
            store.errorMessage = error.localizedDescription
        }
    }

    private enum Importer {
        case audio
        case lyrics

        var allowedTypes: [UTType] {
            switch self {
            case .audio: [.mp3, .wav, .audio]
            case .lyrics: [.lrcLyrics, .ttmlLyrics, .xml, .plainText, .text]
            }
        }
    }
}
extension UTType {
    static let lrcLyrics = UTType(filenameExtension: "lrc", conformingTo: .plainText) ?? .plainText
    static let ttmlLyrics = UTType(filenameExtension: "ttml", conformingTo: .xml) ?? .xml
}
