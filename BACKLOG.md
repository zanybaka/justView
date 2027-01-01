# justView media plan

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

## Phase 8 — Local audio and Poster 14

- [x] AUDIO-001 Isolate audio entry points
Task Context: Keep regular images and movies on the existing early-open path. Route audio, folders and playlists explicitly.
Task DOD: Register alternate handlers, preserve defaults and skip audio in existing browsing modes. Stop the outgoing session on media changes.
Priority: P2
Size: M
Depends on:
Agent: auto
Docs: README.md, docs/audio.md
Verify: Registry parity, mixed-folder tests and LaunchServices

- [x] AUDIO-002 Read folder queues and M3U playlists
Task Context: Start an individual file while loading its neighbours. Accept a folder or a local UTF-8 playlist.
Task DOD: Natural order for directories, playlist order including repeats, missing-entry feedback, cancellation on replacement.
Priority: P2
Size: M
Depends on: AUDIO-001
Agent: auto
Docs: README.md, docs/audio.md
Verify: Source and selection tests

- [x] AUDIO-003 Play and inspect local audio
Task Context: Reuse AVFoundation. Read cover art and sample levels on demand.
Task DOD: Play, pause, seek, change speed and volume, advance, stop at end. Ignore obsolete callbacks.
Priority: P2
Size: M
Depends on: AUDIO-002
Agent: auto
Docs: README.md, docs/audio.md
Verify: AVPlayer and metadata tests

- [x] AUDIO-004 Build Poster 14 and Minimal
Task Context: Provide a macOS window and full-screen design with keyboard controls.
Task DOD: Persist style, fit art and draw the fallback, support search and a collapsible queue, verify layouts at two widths.
Priority: P2
Size: L
Depends on: AUDIO-003
Agent: auto
Docs: README.md, docs/audio.md
Verify: Render both styles and exercise keyboard actions

- [x] AUDIO-005 Manage queue and animate hiding
Task Context: Keep hide, playlist removal and confirmed file deletion distinct.
Task DOD: Neighbour rows slide into the gap, respect Reduce Motion, allow restore, session favourites and undo of list edits. Never rewrite a playlist.
Priority: P2
Size: M
Depends on: AUDIO-004
Agent: auto
Docs: README.md, docs/audio.md
Verify: Queue tests and rendered interaction

- [x] AUDIO-006 Check launch performance against pre-audio
Task Context: Compare equivalent Release builds on the same Mac. Label: ignore-automation.
Task DOD: Run tests and alternate fresh launches on JPEG, PNG, MP4, MOV and M4V. Investigate median >5% or p90 >10% and document measurements.
Priority: P2
Size: M
Depends on: AUDIO-005
Agent: auto
Docs: docs/audio.md
Verify: XCTest and scripts/benchmark-media.py

## Phase 9 — Audio interaction and file associations

- [x] AUDIO-007 Set the Mac’s audio and playlist handlers
Task Context: Use the installed Release for every declared audio extension, M3U and M3U8.
Task DOD: Save prior associations and verify each extension after install. Preserve photo and movie handlers.
Priority: P2
Size: S
Depends on: AUDIO-001
Agent: auto
Docs: docs/audio.md
Verify: NSWorkspace queries

- [x] AUDIO-008 Stabilize track switches and animate playback
Task Context: Keep the visual and controls in fixed slots. Show movement tied to playback without extra decoding on the photo or video path.
Task DOD: No empty flash between tracks. Progress follows play, pause and seek. Respect Reduce Motion.
Priority: P2
Size: M
Depends on: AUDIO-004
Agent: auto
Docs: README.md, docs/audio.md
Verify: Render transitions and compare frames

- [x] AUDIO-009 Make Favourites a visible toggle
Task Context: Use a heart in the transport and show membership in the queue.
Task DOD: Empty and filled states update immediately. Toggling any row keeps playback intact except when removing the active favourite from the favourites queue.
Priority: P2
Size: M
Depends on: AUDIO-005
Agent: auto
Docs: README.md, docs/audio.md
Verify: Queue and button tests

- [x] AUDIO-010 Improve hover feedback and check desktop UX
Task Context: Clarify hover, pressed and active states in both appearances. Label: ignore-automation.
Task DOD: Try buttons, switching, hiding, keyboard, full screen and favourites. Check actual rendering and run regression tests.
Priority: P2
Size: M
Depends on: AUDIO-008, AUDIO-009
Agent: auto
Docs: README.md, docs/audio.md
Verify: Rendered desktop exercise and XCTest

## Phase 10 — Launch diagnostics and playback feedback

- [x] TRACE-001 Isolate the missing MP4 first-frame marker
Task Context: Compare archived diagnostics with controlled launches. Trace file delivery, routing, AVPlayer and readiness separately.
Task DOD: Exercise the same MP4 with pre-audio and an audio-capable Release. Record uncertainties and make failures observable.
Priority: P2
Size: M
Depends on: VIDEO-027
Agent: auto
Docs: README.Dev.md, docs/audio.md
Verify: scripts/check-launch-diagnostics.py and docs/audio.md. Original cause remains unconfirmed.

- [x] AUDIO-011 Make the visualization an honest track overview
Task Context: Replace the moving look-ahead window and artificial sway with a stable full-duration amplitude overview.
Task DOD: The shape stays fixed on play, pause and seek. Short and long files cover the entire duration without a continuous second decode.
Priority: P2
Size: M
Depends on: AUDIO-008
Agent: auto
Docs: README.md, docs/audio.md
Verify: Synthetic signal and rendered checks

- [x] MEDIA-001 Give sliders and AirPlay real hover feedback
Task Context: Use the same pointer states for audio and video. Keep the system route picker and slider hit areas intact.
Task DOD: Enter, move and exit over playback, volume and AirPlay. Verify highlights, clicks and video auto-hide.
Priority: P2
Size: M
Depends on: AUDIO-010
Agent: auto
Docs: README.md, docs/audio.md
Verify: Native window tests and screenshots

- [x] MEDIA-002 Recheck launch regression against pre-audio
Task Context: Measure both Release builds on the same samples. Label: ignore-automation.
Task DOD: Report JPEG, PNG, MP4, MOV and M4V medians, p90 and all timeouts. Run desktop tests.
Priority: P2
Size: M
Depends on: TRACE-001, AUDIO-011, MEDIA-001
Agent: auto
Docs: README.md, docs/audio.md
Verify: XCTest and alternating LaunchServices trials

- [x] AUDIO-012 Simplify the player background
Task Context: Use a neutral macOS appearance by default and remove background gradients from the audio styles.
Task DOD: Keep explicitly saved choices. Render Minimal in both appearances, a flat tinted Poster and the optional Sunset illustration.
Priority: P2
Size: S
Depends on: AUDIO-011
Agent: auto
Docs: README.md, docs/audio.md
Verify: Native rendering and style checks

- [x] AUDIO-013 Add a quiet birch landscape next to Sunset
Task Context: Draw a flat landscape with distant roofs, open meadow and a small cluster of birches. Keep the references understated.
Task DOD: Available from Visual, saved like Sunset. Check with and without artwork, list open and hidden, and at narrow widths.
Priority: P2
Size: S
Depends on: AUDIO-012
Agent: auto
Docs: README.md, docs/audio.md
Verify: Native rendering and style checks

- [x] MEDIA-003 Match slider and AirPlay hover to adjacent buttons
Task Context: Replace the extra accent-coloured hover with the player’s existing neutral treatment.
Task DOD: Match audio button hover in light and dark appearances. Use the existing video hover and retain keyboard focus, native picker clicks and slider behavior.
Priority: P2
Size: S
Depends on: MEDIA-001
Agent: auto
Docs: docs/audio.md
Verify: Native pointer checks, screenshots and XCTest

## Phase 11 — Media regression checks, persistent library and sound-driven visuals

- [x] MEDIA-004 Guard every release against media regressions
Task Context: Benchmark Release startup against 3296c59 and pre-audio with generated samples. Keep tests and matching commit mandatory before publishing. Label: ignore-automation.
Task DOD: Fail on any timeout, median above +5% or p90 above +10%. Record wall time, audio startup, CPU and peak RSS. Check the rendered appearance and desktop scenarios.
Priority: P2
Size: L
Depends on: MEDIA-003
Agent: auto
Docs: docs/audio.md, README.Dev.md
Verify: Release checks, snapshot and desktop tests

- [x] AUDIO-014 Store the library in SQLite
Task Context: Open on demand for audio only. Identify tracks across moves and duplicates, collect global favourites and remember source edits.
Task DOD: Restart with a renamed file, a hidden neighbour and repeated playlist entries. Restore edits without modifying the M3U. Handle inaccessible storage.
Priority: P2
Size: L
Depends on: MEDIA-004
Agent: auto
Docs: docs/audio.md, README.Dev.md
Verify: SQLite reopen and queue tests

- [x] AUDIO-015 Resume playback and remember controls
Task Context: Keep independent audio and video volume and speed. Remember sidebar, last source and track, history and playback position. Explicit file opens win.
Task DOD: Verify restart, command-Q, seek, track change and completed playback. Never open an audio session during a photo or movie launch.
Priority: P2
Size: L
Depends on: AUDIO-014
Agent: auto
Docs: docs/audio.md, README.Dev.md
Verify: Reopen tests and installed app

- [x] AUDIO-016 Offer still, live and ambient visualization
Task Context: Analyse real audio in the active audio player only. Save the choice and avoid unnecessary waveform reads.
Task DOD: Check distinct tones, pause, seek, end, hidden windows and reduced motion. No synthetic levels or continuous redraw for a still style.
Priority: P2
Size: L
Depends on: AUDIO-015
Agent: auto
Docs: docs/audio.md, README.Dev.md
Verify: Signal and AppKit tests

- [x] AUDIO-017 Animate the birch grove
Task Context: Show rye, moving clouds and an occasional train. Keep a still option. No angular shadow.
Task DOD: Render distinct wind frames, maintain stable controls, check train arrival every 300–600 seconds of active playback.
Priority: P2
Size: L
Depends on: AUDIO-016
Agent: auto
Docs: docs/audio.md, README.Dev.md
Verify: Rendered checks and deterministic clock tests

- [x] MEDIA-005 Compare the final build with both baselines
Task Context: Exercise all formats on this Mac and report timing and resource results. Label: ignore-automation.
Task DOD: Run full desktop tests, compare first frames against both references, measure audio vs 0.2.0 and verify installed Release.
Priority: P2
Size: L
Depends on: AUDIO-017
Agent: auto
Docs: docs/audio.md, README.Dev.md
Verify: scripts/verify-media.sh and local verification

- [x] MEDIA-006 Trace and reduce MP4 first-frame latency
Task Context: HD MP4 took 5–9 ms longer than 0.2.0 in three runs. Isolate launch, viewer setup and frame readiness. Label: ignore-automation.
Task DOD: Compare the unchanged and optimized Release binaries on identical clips. Keep the existing first-frame marker, speed, mute, pause and mixed navigation. Report median and p90 against 0.2.0 and pre-audio for both photos and all three video formats.
Priority: P2
Size: L
Depends on: MEDIA-005
Agent: auto
Docs: docs/video.md, README.Dev.md
Verify: Stage timings, desktop XCTest and Release comparisons
