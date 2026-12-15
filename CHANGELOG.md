# Changelog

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
