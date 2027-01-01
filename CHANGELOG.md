# Changelog

## 0.2.1 — 2027-01-01

- Remember audio favourites, folder hides, playlist removals, recent sources, playback position and sidebar visibility locally. Use File → Resume Last Audio to continue listening.
- Save volume and speed separately for music and video. Remember video mute across launches.
- Choose Still, Live spectrum or Ambient in the appearance menu. Animate rye and clouds in Перелесок and watch for a passing train.
- Begin preparing the first photo or video before building menus. Create the folder access warning only when needed.
- Check photo and video startup against 0.2.0 and pre-audio, plus audio startup, CPU, peak memory and window snapshots before release.

## 0.2.0 — 2027-01-01

### Audio

- Play local audio from a file, folder or M3U/M3U8 playlist in the justView window.
- Search, hide and restore tracks, collect favourites and trim the active playlist. Neighbouring rows slide into position unless Reduce Motion is on.
- Toggle favourites from the player or any queue row. Filled hearts mark favourites. Buttons and rows highlight under the pointer.
- Keep visible neighbours in place on track changes. Show a static overview sampled across the recording when artwork is missing.
- Default to Minimal for new users. Offer solid-colour Poster and two landscapes, Sunset and Перелесок. Remember each selection.

### Video and playback controls

- Play local MP4, MOV and M4V files, browse mixed folders and inspect video duration and dimensions.
- Add floating playback controls with hover feedback, keyboard focus, a volume slider, speed selection and AirPlay. Use ← / → to seek 15 seconds and ⌘← / ⌘→ to browse files.
- Move the video slider in sync with the display while playing. Pause updates when playback stops or controls hide.
- Choose Stop at End, Repeat Video or Play Next Video beside the timeline or in Settings. The choice persists across launches.
- Click or tap the video once to pause or resume, twice to toggle full screen without changing playback.
- In full screen, hide the cursor with the playback controls and use Esc to return to the window.
- Keep the selected playback speed when switching clips manually or automatically. Start each new viewing session at 1×.
- Use Previous Video and Next Video or ⌥⌘← and ⌥⌘→ to switch clips, skip photos and wrap around the folder.
- Keep videos paused on their first frame while browsing in either direction, including across photos, until playback resumes.
- Highlight playback and volume sliders and the native AirPlay picker on hover in both players.

### Images and browsing

- Browse static SVG and SVGZ images alongside photos. Keep vector detail when zooming and printing.
- Choose Automatic, Photos Only, Videos Only or Photos and Videos from View or Settings. Automatic follows the type of the file you open. The selection persists across launches.

### Launch performance

- Start decoding the initial file during window setup and size the first photo for the final Retina viewport.
- Defer Settings and Info until needed, remove the fixed CLI delay and skip movies in photo prefetch.
- Report missing file delivery, playback state and first-frame readiness when a benchmark launch stalls.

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
