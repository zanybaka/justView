# justView

Fast native macOS photo and video viewer with a local audio player (Apple Silicon, macOS 15+).

<p align="center">
  <img src="docs/images/window-empty-dark.png" width="560" alt="justView empty window, dark mode — drop a file or press ⌘O">
</p>

## How to use

1. **Open a photo, video or audio file** — double-click a file in Finder (after justView is the default app), drag a file onto the window, use **File → Open…** (⌘O), or launch with a file from Terminal.
2. **Browse the folder** — **⌘←** and **⌘→** switch files in the selected mode. Photos also accept **←** and **→**.
3. **Zoom a photo** — **⌘+** / **⌘−**, pinch on a trackpad, or the mouse scroll wheel. **⌘0** is actual size; **⌘9** fits the image to the window.
4. **Info** — press **i** (Russian: **ш**) or **View → Show Info**; **Esc** closes Info when it has focus.
5. **Full screen** — press **Esc** to leave full screen without closing the viewer. To enter, press **f** (Russian: **а**) or **View → Enter Full Screen** (⌃⌘F).
6. **Print** — **⌘P** or **File → Print…** (when a photo is open).
7. **Settings** — **justView → Settings…** (⌘,); **Esc** closes the window.
8. **Move to Trash** — **⌫** (Backspace) removes the current photo or video immediately (no confirmation); the viewer shows the next or previous file in the folder.
9. **Quit** — **⌘Q**, **Esc** in windowed mode outside the controls and Info, or close the viewer window.

Supported image formats include JPEG, PNG, HEIC, WebP, AVIF, GIF, TIFF, SVG and SVGZ. The viewer displays SVG and SVGZ as static vector images. Zoom in to read small text and drag to pan.

## Local audio

Use **File → Open…** (⌘O), Finder's **Open With** or drag a track into the window. Playback starts on that track and the list shows its neighbours. Choose **Open Audio Folder…** (⇧⌘O) to play a folder in Finder name order, or **Open Playlist…** (⇧⌘P) to follow a local M3U or M3U8. Folder playback stays at one level. Supported extensions are MP3, M4A, AAC, WAV, AIFF, AIF, FLAC and CAF. Playback depends on the system codec.

- Use the half-filled circle to switch styles. **Minimal** follows the system appearance and is the default for new users. **Poster** picks a solid background colour from the artwork. In **Still** mode, tracks without a cover show a fixed overview of the recording.
- **Sunset** and **Перелесок** replace the cover with mountains or a birch grove. Choose **Live spectrum** for a fast response to the music or **Ambient** for smoother motion. In Перелесок the rye sways, clouds drift and a train passes every 5–10 minutes of visible playback. **Still** is the default. Reduce Motion also pauses the animation.
- **L** shows or hides the queue and **F** toggles full screen.
- In both players, pointing at a time or volume slider previews the position. AirPlay highlights on hover and opens the system output picker.
- **Space** pauses or resumes. **←** and **→** seek 15 seconds. **⌘←** and **⌘→** change tracks. **↑**, **↓** and **Return** pick a track. **⌘F** searches the list.
- The eye hides a track in its folder, including on later visits. Use **Hidden** to restore it. The trash button asks before moving a file to the macOS Trash.
- In a playlist, minus removes one occurrence. **Removed** restores entries even after a restart. **⌘Z** undoes the last list edit. The original playlist stays unchanged.
- Click the heart in the player or on any row to add or remove a favourite. A filled pink heart marks a saved entry. **Open → Favourites** plays favourites from all folders and playlists. Switch back from the same menu.
- Reopen a folder or playlist to continue the last track at its saved position. Opening a specific track in Finder selects it directly. Completed tracks start at the beginning.
- **File → Resume Last Audio** returns to the last available source. **Open → Recent Audio** shows recent sources. The player remembers volume, speed, appearance, motion and sidebar visibility.
- The local library lives at `~/Library/Application Support/justView/Library.sqlite3`. Closing justView before copying the library ensures that the database and any adjacent WAL files stay together.

Photo and movie browsing skips audio in every browsing mode. [Audio implementation and checks](docs/audio.md).

## Folder browsing

Choose **View → Browse Folder** or **Settings → Viewing → Browse folder**.
justView remembers your choice across launches.

| Mode | Files shown when browsing |
| --- | --- |
| Automatic (default) | Open a photo to browse photos, or a video to browse videos. Opening another file from Finder, Open or a drop starts a new selection. |
| Photos Only | Pictures, including GIF, SVG and SVGZ files |
| Videos Only | MP4, MOV and M4V files |
| Photos and Videos | All supported files in folder order |

Switching modes keeps the current file open and preserves playback. An explicitly
opened file outside the selected mode stays visible until you move to a matching
file. If there are no matches, the arrows keep you on the current file.
Manual navigation wraps within the selected mode. In Automatic, switching back
from another mode restores the type of the file you originally opened.

## Video

Local MP4, MOV and M4V files start playing as soon as you open them.
Codec support depends on macOS and the hardware. H.264 and HEVC are the primary
formats. Use Finder → Open With for movies. The default-viewer button still
changes only JPEG, PNG and HEIC associations.

Click the video once to pause or resume. Playback waits for the macOS double-click
interval so that a double-click can switch full screen without interrupting the
movie. Space and the play button respond immediately. With Tap to Click enabled,
one-finger taps work like clicks. Two-finger Smart Zoom also switches full screen.
Buttons and the timeline keep their own actions.
During playback the slider follows the player clock at the display refresh
rate. Drag the slider to seek, including while paused.

Use **Previous Video** and **Next Video** on either side of the 15-second
buttons to skip photos and play another clip. These buttons wrap around the
folder and are disabled when the current browsing mode has no other video.

Pause a video to browse first frames. Each video you reach manually stays
paused, even after browsing through photos in either direction. Press
**Space** or click Play to resume at the selected speed. From then on,
the next clip starts immediately.
Opening a file directly or using **Play Next Video** starts playback too.

Use the round menu button beside the timeline (above playback in narrow windows) or **Settings → Viewing → When
a video ends**. Its icon shows the current mode. justView remembers the choice
for all videos across launches.

- **Stop at End** (default) leaves the last frame visible. Click to replay.
- **Repeat Video** plays the same movie again at the selected speed.
- **Play Next Video** follows the folder sort order, skips photos and stops at
  the last video. The folder mode must include videos for automatic advance.

| Key | Action |
| --- | --- |
| Space | Pause, resume or replay from the end |
| ← / → or Shift + ← / → | Seek 15 seconds backward or forward, including while paused |
| ↑ / ↓ | Adjust player volume |
| M | Mute or unmute |
| ⌘← / ⌘→ | Previous or next file in the selected browsing mode |
| ⌥⌘← / ⌥⌘→ | Previous or next video, skipping photos |
| Tab / Shift + Tab | Focus play or the timeline, then cycle through the controls |
| ← / → with controls focused | Select the previous or next control |
| Enter / Space with controls focused | Activate the selection |
| ↑ / ↓ on the timeline | Seek forward or backward 15 seconds |
| ↑ / ↓ on the speaker | Adjust volume by 5% |
| Esc in full screen | Exit full screen even when the controls have focus |
| Esc with controls focused in a window | Return to playback shortcuts |
| I / F / Esc | Info, full screen, close |

Move the pointer to reveal the round buttons. Hover over the speaker for the
volume slider. Click the speed button for 0.5× to 2× playback or the AirPlay
button to pick a compatible output. The blue ring marks the keyboard selection.
Controls stay visible when paused, focused, hovered or choosing a route.
During playback they hide after three seconds of inactivity. In full screen the cursor hides with them. Move the pointer to bring both back.

Playback speed, volume and mute carry over when you switch videos manually or
use **Play Next Video**, even if you browse photos in between. Video remembers
these settings across launches independently of audio. **Backspace immediately moves
the selected photo or video to Trash.**

## Folder access

To browse with **⌘←** and **⌘→**, justView lists the folder of the opened file. For Desktop, Documents, Downloads, iCloud Drive, external and network drives macOS asks for permission first. If you decline, the selected file still opens, but only that one file is shown. To allow it later, use **System Settings → Privacy & Security → Files and Folders**. Because the app is unsigned, macOS may ask again after an update.

## Install (unsigned build)

Download the zip from the [latest release](https://github.com/zanybaka/justView/releases/latest), unzip it and move `justView.app` to Applications. The app is not signed with an Apple certificate, so remove the quarantine flag once:

```bash
xattr -d com.apple.quarantine /Applications/justView.app
```

On macOS 15+, if Gatekeeper blocks the app, use **System Settings → Privacy & Security → Open Anyway** once.

## Build (developers)

```bash
xcodebuild -scheme justView -destination 'platform=macOS' test CODE_SIGNING_ALLOWED=NO
```

See [README.Dev.md](README.Dev.md).

## License

[MIT](LICENSE)
