# Lyrical

Lyrical is a native SwiftUI iOS app with tools for line-by-line video recording and personal fitness tracking.

## Video Studio

- MP3/WAV song import and local copy into app support storage.
- LRC and TTML lyric import, including word-by-word lyric highlighting.
- Project dashboard with per-line progress states.
- Multiple local projects with a projects home screen.
- Timeline controls for global lyric sync offset and a focused 15/30/60 second clip window.
- Manual segment timing tweaks.
- Camera-first recording studio with lyric teleprompter overlay.
- Quick camera/lens buttons and pinch-to-zoom in the recorder.
- Automatic segment-length record/playback stop.
- Unlimited local takes per line.
- Take preview and starring.
- Export individual starred takes or assemble a full video, with trimmed and uncut options and original recorded audio.

## Fitness

- Workout A/B and run logging with autosave, optional accessory exercises, and an abs add-on.
- Weekly goals of three lifting sessions and one run, a calendar, and progress graphs.
- Run distance and minutes/seconds pace, plus a rest timer.
- Food, calorie/protein goals and goal history, body weight, and progress photos.
- Editable history, JSON imports, fitness data exports, and workout summaries copied to the clipboard.
- Randomized food/workout reminders in three daily windows. Local notifications are scheduled 20 days ahead and refreshed when the app opens.

Fitness data and recorded media are stored locally on the device. Personal import files, build output, and Xcode user settings are excluded from this repository.

## Build

Open `Lyrical.xcodeproj` in Xcode, choose a development team for device signing, then build/run on an iPhone.

For a signing-free compile check:

```sh
xcodebuild -project Lyrical.xcodeproj -scheme Lyrical -destination generic/platform=iOS -derivedDataPath .build/DerivedData CODE_SIGNING_ALLOWED=NO build
```
