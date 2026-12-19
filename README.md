<p align="center">
  <img src="Lyrical/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="96" alt="Lyrical app icon">
</p>

# Lyrical

I built Lyrical to make lip-sync TikToks on my iPhone. If I nail the first few lines and miss the next one, I can redo just that line. I can also change the shot between lines, record a few takes, and pick my favorites later.

<p align="center">
  <img src="Docs/Screenshots/project.png" width="31%" alt="Project dashboard with starred takes and notes">
  <img src="Docs/Screenshots/timeline.png" width="31%" alt="Clip window and synchronized lyric preview">
  <img src="Docs/Screenshots/line.png" width="31%" alt="One lyric line with playback, recording and timing controls">
</p>

## Make a video

1. Import a song and a timed LRC or TTML lyrics file. [See an example LRC file](Docs/NeonDrive.lrc).
2. Open **Edit Timeline** to choose a clip, preview the lyrics, and fine-tune the timing.
3. Pick a line and tap **Record New Take**. Follow the highlighted words and add a little time before or after the line if you need it.
4. Star your favorite takes. Export one line or stitch the starred takes together as a trimmed or uncut MP4.

The song guides you while recording. Exports keep the camera audio, so you can add the matching sound in TikTok. Projects and takes stay on your device.

## Run it

Open `Lyrical.xcodeproj` in Xcode, select your signing team, and run on an iPhone with iOS 17 or later. Use a real device to test the camera and microphone.

[Development and testing](Docs/Development.md) · [Upgrading an existing install](Docs/Development.md#upgrading-an-existing-install)
