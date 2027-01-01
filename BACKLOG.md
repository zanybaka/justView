# justView video plan

One viewer for mixed local folders on Apple Silicon. Keep ImageIO and its cache
independent from playback. See [design and regression plan](docs/video.md).

## Phase 1 — Opening and isolation

- [x] VIDEO-001 Establish the photo baseline
Task Context: Build a46cd99 in Release and retain it for alternating trials.
Task DOD: Same machine, sample and launch route for both binaries.
Priority: P1
Size: S
Depends on:
Agent: auto
Verify: LaunchServices first-frame marker

- [x] VIDEO-002 Route local files by type
Task Context: Register MP4, MOV and M4V for explicit open and mixed navigation.
Task DOD: Keep photo defaults. Skip movies in display, full decode, prefetch and printing.
Priority: P1
Size: M
Depends on: VIDEO-001
Agent: auto
Verify: Registry, folder and session tests

- [x] VIDEO-003 Check file boundaries
Task Context: Keep regular-file checks across open paths.
Task DOD: Reject directories and unsupported extensions. Check plist parity and stale folder state.
Priority: P1
Size: S
Depends on: VIDEO-002
Agent: auto
Verify: XCTest

## Phase 2 — Playback and release checks

- [x] VIDEO-004 Start playback on demand
Task Context: Attach one AVPlayerLayer to the existing window for the selected movie.
Task DOD: Autoplay, aspect fit, first-frame timing, visible errors, stop on transition and close.
Priority: P1
Size: M
Depends on: VIDEO-003
Agent: auto
Verify: Playback and invalid-file tests

- [x] VIDEO-005 Add controls and Info
Task Context: Keep folder shortcuts. Provide a transient transport bar and video metadata.
Task DOD: Space, Shift arrows, volume, mute, seek, replay and Info work without changing photo commands.
Priority: P1
Size: M
Depends on: VIDEO-004
Agent: auto
Verify: Shortcut, playback and metadata tests

- [x] VIDEO-006 Run regression suite and compare startup
Task Context: Test mixed folders, cancellation and repeated opening. Check for retained observers.
Task DOD: Run all tests, compare Release photo medians, record video timings and remaining manual checks.
Priority: P1
Size: M
Depends on: VIDEO-005
Agent: auto
Verify: xcodebuild test and scripts/benchmark-media.py

## Phase 3 — Keyboard and pointer controls

- [x] VIDEO-007 Ship the floating controls
Task Context: Bring the Overlay design into the main viewer after the first frame.
Task DOD: Separate round buttons, timeline, speed menu, AirPlay picker and volume slider fit a 320-point window. Seek 15 seconds both ways.
Priority: P1
Size: M
Depends on: VIDEO-006
Agent: auto
Verify: Playback, route binding, seek and layout tests

- [x] VIDEO-008 Support focus and hover
Task Context: Adapt web-browser-mini-media-player keyboard navigation to folder browsing.
Task DOD: Visible focus, cyclic traversal, keyboard activation, hover feedback and protected auto-hide. Preserve plain arrows outside controls.
Priority: P1
Size: M
Depends on: VIDEO-007
Agent: auto
Verify: Focus, keyboard, hover and hide tests

- [x] VIDEO-009 Verify and install
Task Context: Compare the main Release build with the installed viewer.
Task DOD: Run regression tests, record photo and video timings, update help and verify the installed bundle and file associations.
Priority: P1
Size: S
Depends on: VIDEO-008
Agent: auto
Verify: XCTest, Release comparison and installed smoke checks

## Phase 4 — Full screen and seeking

- [x] VIDEO-010 Check round control alignment
Task Context: Inspect actual glyph positions at normal and compact widths, including playback states.
Task DOD: Measure rendered offsets and correct visible misalignment.
Priority: P1
Size: S
Depends on: VIDEO-009
Agent: auto
Verify: AppKit render checks

- [x] VIDEO-011 Coordinate full-screen controls, cursor and Escape
Task Context: Tie cursor hiding to playback controls in the active full-screen window.
Task DOD: Movement restores the cursor. Esc exits full screen without closing, including when controls have focus.
Priority: P1
Size: M
Depends on: VIDEO-009
Agent: auto
Verify: Full-screen and auto-hide regression tests

- [x] VIDEO-012 Seek with plain video arrows
Task Context: Reserve plain arrows for 15-second seeks during playback and pause, preserving control focus and photo navigation.
Task DOD: Command arrows browse files. Keep Shift seeking, update help and verify the installed build.
Priority: P1
Size: S
Depends on: VIDEO-011
Agent: auto
Verify: Mixed-folder keyboard tests and Release smoke checks

- [x] VIDEO-013 Toggle full screen from the video surface
Task Context: Support double-clicks, trackpad double taps and smart zoom while keeping the transport controls independent.
Task DOD: Enter and leave full screen without changing playback. Single clicks and gestures on controls must leave the window mode unchanged. Keep photo gestures.
Priority: P1
Size: S
Depends on: VIDEO-011
Agent: auto
Verify: AppKit event routing and full-screen desktop test

- [x] VIDEO-014 Pause and resume with a single click or tap on the video
Task Context: Use the macOS double-click interval to distinguish playback from full screen.
Task DOD: Toggle playback once for a single click. Double-clicks and Smart Zoom preserve playback. Exclude controls and drags and cancel pending work on stop.
Priority: P1
Size: S
Depends on: VIDEO-013
Agent: auto
Verify: AppKit event sequences, desktop full-screen transitions and Release smoke checks

- [x] VIDEO-015 Remember the end-of-video action
Task Context: Offer Stop at End, Repeat Video and Play Next Video in the overlay and Settings. Default to Stop at End.
Task DOD: Keep the mode in app preferences and show the selection in both places. Preserve keyboard focus, hover and the centered transport.
Priority: P1
Size: S
Depends on: VIDEO-014
Agent: auto
Verify: Preference round trip, menu actions, Settings sync and compact overlay render

- [x] VIDEO-016 Apply the selected mode at natural playback end
Task Context: Repeat in place or advance in folder order past pictures. Stop at the last video and preserve manual navigation.
Task DOD: Handle delayed folder listings and stale player notifications. Verify natural end, paused playback, regressions and installed Release launch times.
Priority: P1
Size: M
Depends on: VIDEO-015
Agent: auto
Verify: AVFoundation fixtures, mixed-folder tests, desktop tests and alternating Release launches

- [x] VIDEO-017 Measure LaunchServices overhead and shorten the path to the first frame
Task Context: Compare the pre-mode and current builds. Split request, process startup and in-app time. Protect photo performance first.
Task DOD: Start work concurrently with window setup without changing resolution or decoding twice. Verify photos, videos and the installed build against both references.
Priority: P1
Size: M
Depends on: VIDEO-016
Agent: auto
Verify: Alternating launches, process timestamps, opening and navigation tests

- [x] VIDEO-018 Smooth the playback timeline
Task Context: Four updates per media second make short videos visibly stutter.
Task DOD: Follow the player clock at screen refresh, preserve manual scrubbing, and stop ticking when inactive. Keep display work off the first frame and photo path.
Priority: P1
Size: M
Depends on: VIDEO-014
Agent: auto
Verify: Timeline cadence, speed, pause, seek, hide and teardown tests

## Phase 5 — Folder browsing modes

- [x] VIDEO-019 Filter folder navigation by media type
Task Context: Keep the original file type for Automatic and support Photos Only, Videos Only and Photos and Videos. Risk: P1, approved 2027-01-01.
Task DOD: Filter navigation, prefetch, deletion and automatic video advance consistently. Keep an explicitly opened file visible. Handle empty matches and ignore stale listings.
Priority: P1
Size: M
Depends on: VIDEO-016, VIDEO-017
Agent: auto
Docs: docs/video.md
Verify: FolderIndexTests and mixed-folder session tests

- [x] VIDEO-020 Persist the browsing mode and expose it in the viewer
Task Context: Make Automatic the default and allow changes during playback or viewing. Risk: P1, approved 2027-01-01.
Task DOD: Expose all four modes. Show the selected mode in Settings and View, save it across launches and keep the current file and playback position on changes.
Priority: P1
Size: S
Depends on: VIDEO-019
Agent: auto
Docs: README.md, CHANGELOG.md
Verify: AppKit selection, persisted preference and live navigation checks

- [x] VIDEO-021 Compare opening times with the last published release
Task Context: Use the verified v0.1.1 release archive for photos and the installed video-capable build for movies. Risk: P1, approved 2027-01-01.
Task DOD: Run the regression suite and alternate at least 10 launches per sample. Check median and p90 against the existing 5% and 10% limits. Verify the installed app and its movie associations.
Priority: P1
Size: M
Depends on: VIDEO-019, VIDEO-020
Agent: auto
Docs: docs/video.md, README.Dev.md
Verify: XCTest, Release launch markers, codesign and NSWorkspace

## Phase 6 — Manual video navigation

- [x] VIDEO-022 Switch directly between videos
Task Context: Provide explicit previous and next movie actions in the selected folder mode, independent of automatic playback. Risk: P1, approved 2027-01-01.
Task DOD: Skip photos in both directions, wrap manually, preserve the current movie if there is no other match, and keep normal seek and file shortcuts.
Priority: P1
Size: S
Depends on: VIDEO-019
Agent: auto
Docs: README.md, docs/video.md
Verify: Folder traversal, playback, filter changes and shortcut tests

- [x] VIDEO-023 Add previous and next buttons to the video overlay
Task Context: Place both actions beside the seek buttons, with hover, keyboard focus and compact layout. Risk: P1, approved 2027-01-01.
Task DOD: Keep Play centered and all controls accessible at 320 and 640 points. Disable unavailable actions. Build after the first frame and verify the installed Release.
Priority: P1
Size: M
Depends on: VIDEO-022, VIDEO-018
Agent: auto
Docs: README.md, CHANGELOG.md, docs/video.md
Verify: AppKit renders, keyboard and mouse actions, full XCTest suite and launch checks

- [x] VIDEO-024 Keep playback speed for the current viewing session
Task Context: Carry the chosen speed between movies alongside volume and mute, including manual navigation and Play Next Video.
Task DOD: Start each subsequent clip at the selected speed even after pause or natural end, display the matching speed on the controls and start a fresh session at 1×.
Priority: P2
Size: S
Depends on: VIDEO-022, VIDEO-016
Agent: auto
Docs: README.md, CHANGELOG.md, docs/video.md
Verify: AppKit playback tests for manual navigation, automatic advance, audio settings and a fresh session, then the full XCTest suite

- [x] VIDEO-025 Preserve pause when manually switching videos
Task Context: Allow browsing first frames with Previous Video, Next Video and keyboard navigation. Keep automatic advance and explicit opens playing.
Task DOD: Manual video-to-video transitions from pause show the first frame at zero without playing. Resume at the chosen speed with the same audio settings. Playing clips still switch to playing clips.
Priority: P2
Size: S
Depends on: VIDEO-024, VIDEO-023
Agent: auto
Docs: README.md, CHANGELOG.md, docs/video.md
Verify: Native AVPlayer tests for both directions, repeated switches, resume, opening a file and automatic advance, full XCTest suite and installed Release

- [x] VIDEO-026 Keep video paused while browsing through photos
Task Context: Preserve pause across any number of intervening photos during manual browsing, until the viewer resumes playback.
Task DOD: In both directions a paused movie followed by photos leads to another paused first frame. After Play, the same route starts the next movie at the selected speed. Preserve volume, mute, automatic advance and explicit open behavior.
Priority: P2
Size: S
Depends on: VIDEO-025
Agent: auto
Docs: README.md, CHANGELOG.md, docs/video.md
Verify: Mixed-folder AVPlayer tests in both directions, resume and explicit open, full XCTest suite and installed Release

## Phase 7 — Playback regression checks

- [x] VIDEO-027 Verify pause and explicit opens through LaunchServices
Task Context: Exercise a running paused viewer through macOS file delivery and recheck mixed-folder navigation. Label: ignore-automation.
Task DOD: Confirm that the same process plays an explicitly opened clip, preserves the selected speed and audio settings, and continues playing on subsequent manual navigation. Verify that paused manual browsing still works and test automatic advance.
Priority: P2
Size: S
Depends on: VIDEO-026
Agent: auto
Docs: docs/video.md
Verify: Native LaunchServices regression test, full XCTest suite and installed app associations
