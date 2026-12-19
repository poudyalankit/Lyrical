# Developing Lyrical

Open the project in Xcode 16 or later. The app uses SwiftUI, AVFoundation and the system file picker. There are no third-party dependencies.

## Checks

Run `Scripts/check.sh` from the repository root on macOS. The same checks run in GitHub Actions on pushes and pull requests.

- Parse LRC and TTML, verify word timestamps and clip boundaries, and round-trip saved projects.
- Generate a two-second video with a synthetic audio track and check the duration and tracks of all four MP4 export modes.
- Build the iPhone target with code signing disabled.

On an iPhone, import a song and [sample lyrics](NeonDrive.lrc), check timing against playback, then record a line. Pause and resume, preview the take, star it, and play the exported file. The sample text is original and the timestamps are illustrative.

## Source layout

- `Lyrical/Models`, `Lyrics` and `Projects` contain the project format, parsers and local library.
- `Timeline`, `Segments` and `Playback` handle clip selection, line editing, audio preview and highlighted words.
- `Recording` contains camera controls, recording sessions and draft merging.
- `Export` assembles the selected takes and presents the share sheet.

Xcode tracks the Lyrical source folder automatically. Keep test fixtures and developer scripts outside it. Run `swift Scripts/GenerateIcon.swift` from the repository root to regenerate the opaque 1024-pixel icon.

## Upgrading an existing install

Keep the same signing team and bundle identifier to retain access to existing projects. Install over the previous version. Uninstalling the app can remove its local data.

If you still use the original combined build, export fitness data and photos before upgrading. The recording-only build leaves those files alone and has no fitness export screen. The original source is available at commit `11d12b1`.
