# Changelog

## Unreleased

- Browse static SVG and SVGZ images alongside photos. Keep vector detail when zooming and printing.
- Keep videos paused on their first frame while browsing in either direction, including across photos, until playback resumes.
- Keep the selected playback speed when switching clips manually or automatically. Start each new viewing session at 1×.
- Use Previous Video and Next Video or ⌥⌘← and ⌥⌘→ to switch clips, skip photos and wrap around the folder.
- Choose Automatic, Photos Only, Videos Only or Photos and Videos from View or Settings. Automatic follows the type of the file you open. The selection persists across launches.
- Start decoding the initial file during window setup and size the first photo for the final Retina viewport.
- Move the video slider in sync with the display while playing. Pause updates when playback stops or controls hide.
- Choose Stop at End, Repeat Video or Play Next Video beside the timeline or in Settings. The choice persists across launches.
- Click or tap the video once to pause or resume, twice to toggle full screen without changing playback.
- Add floating playback controls with hover feedback, keyboard focus, a volume slider, speed selection and AirPlay. Use ← / → to seek 15 seconds and ⌘← / ⌘→ to browse files.
- In full screen, hide the cursor with the playback controls and use Esc to return to the window.
- Play local MP4, MOV and M4V files, browse mixed folders and inspect video duration and dimensions.
- Defer Settings and Info until needed, remove the fixed CLI delay and skip movies in photo prefetch.

## 0.1.1 — 2026-12-15

- Esc closes the viewer window like ⌘Q (first Esc closes Info when it is open).
- Backspace moves the current file to Trash without confirmation.
- Releases are built, signed, published and added to the appcast by GitHub Actions.

## 0.1.0 — 2026-12-10

First public version.

- README marketing still (`docs/images/window-empty-dark.png`) and `scripts/render-marketing-empty-window.mjs` for regenerating it.

- Folder navigation with ← / →, prefetch of neighboring photos, Finder or strict name order.
- Zoom, pan, full screen; tiled drawing for images with a side above 16384 px.
- JPEG, PNG, HEIC, WebP, AVIF, GIF (animated), TIFF, camera RAW and other formats supported by macOS.
- Info panel, printing, settings, "Set as Default Viewer".
- Automatic updates (Sparkle), switchable in settings.
- Decode size limits for oversized files; unsupported and non-regular files are not opened.
