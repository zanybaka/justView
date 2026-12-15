# justView

Fast native macOS image viewer (Apple Silicon, macOS 15+).

<p align="center">
  <img src="docs/images/window-empty-dark.png" width="560" alt="justView empty window, dark mode — drop a file or press ⌘O">
</p>

## How to use

1. **Open a photo** — double-click an image in Finder (after justView is the default app), drag a file onto the window, use **File → Open…** (⌘O), or launch with a file from Terminal.
2. **Browse the folder** — **←** and **→** move to the previous or next image in the same folder.
3. **Zoom** — **⌘+** / **⌘−**, pinch on a trackpad, or the mouse scroll wheel. **⌘0** is actual size; **⌘9** fits the image to the window.
4. **Info** — press **i** (Russian: **ш**) or **View → Show Info**; **Esc** closes Info (a second **Esc** closes the window).
5. **Full screen** — press **f** (Russian: **а**) or **View → Enter Full Screen** (⌃⌘F).
6. **Print** — **⌘P** or **File → Print…** (when a photo is open).
7. **Settings** — **justView → Settings…** (⌘,); **Esc** closes the window.
8. **Move to Trash** — **⌫** (Backspace) removes the current file immediately (no confirmation); the viewer shows the next or previous image in the folder.
9. **Quit** — **⌘Q**, **Esc** in the viewer, or close the viewer window.

Supported formats include JPEG, PNG, HEIC, WebP, AVIF, GIF, TIFF, and more (see Settings → default viewer).

## Folder access

To browse with **←** and **→**, justView lists the folder of the opened photo. For Desktop, Documents, Downloads, iCloud Drive, external and network drives macOS asks for permission first. If you decline, the photo still opens, but only that one file is shown. To allow it later, use **System Settings → Privacy & Security → Files and Folders**. Because the app is unsigned, macOS may ask again after an update.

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