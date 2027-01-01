# Local video design and regression plan

The first useful frame takes priority over folder indexing, metadata and controls.
The session chooses a file. The viewer owns playback only while a movie is selected.
Use the same window and key bindings for photos and movies. Skip video in both
image prefetch passes, including the full-resolution neighbor. Keep the existing
photo cache across switches. No movie thumbnails, network streams or external codecs.

Start playback with AVFoundation. Attach controls after the first frame. Scope
observations to one playback instance so a late callback cannot change the next
file, even when returning to the same URL. Fetch video metadata only for Info.
A broken movie must leave folder navigation usable.

## Folder browsing

Each explicit open records the first selected file's type. The session keeps
this type across manual navigation, playback transitions and mode changes.
The background directory listing sorts the complete set once and builds the
active index after the first decode has been scheduled. The session retains
the complete URL list for mode changes. It never needs a second directory
scan just to change the filter. An older listing cannot overwrite the latest
one, even if the same file is opened twice.

The title, photo prefetch, manual navigation, removal and Play Next Video
use the active index. If the current file is outside the filter, it serves
as the starting position until the first move. It then leaves the index.
Keep playback, zoom and the current file intact while changing modes.
An index with a single entry never reloads it when an arrow wraps.

## End of playback

The end-mode button and the Settings popup share a single user
preference. A missing or unknown value selects Stop at End. Changing the mode
leaves the playback position and pause state intact.

Observe the end notification for the current player item. Repeat seeks to zero
in the existing player. Play Next Video scans forward in the sorted folder
index, skips photos and stops at the last video. If the clip ends before the
listing finishes, recheck the selection, mode and playback before advancing.
Manual navigation wraps within the chosen folder mode.
While a video is open, ⌥⌘← and ⌥⌘→ use the same search as the Previous Video
and Next Video buttons. They skip photos, wrap once and leave the end mode
unchanged. Disable both buttons and skip them in the focus order until the
folder index contains another eligible video. ⌘← and ⌘→ still visit every
file in the chosen mode.

The viewer reads video speed, volume and mute from UserDefaults on first use
and saves changes from the controls. It also carries these values through
photos and restores them before playing the next movie. Use the player's
default rate because the instantaneous rate can be zero when paused or
finished. Audio uses its own settings in the library.

During manual navigation the viewer remembers whether the last video was
paused. Read the player's time control status before removing it and keep
that value across any number of photos. A paused destination installs the
usual first-frame observer and controls without calling play. Resuming
playback restores autoplay on the next switch, including while buffering.
Opening a file directly and automatic advance still start playback.

Check a folder with two short movies separated and followed by photos. Start
with Stop at End, repeat the first clip at 1.25×, then switch to Play Next Video
and check that the second movie plays once at 1.25×. Pause it, choose 1.5×,
go back manually and check that the first frame stays at zero with a 1.5×
label. Press Space and check that playback resumes at 1.5×. Relaunch and
verify that playback starts at 1.5× with Play Next Video still selected.

## Acceptance

- Run all XCTest cases including photo decode counts, RAW, GIF, tiles, zoom,
  printing, registry, invalid media and mixed navigation.
- Compare Release builds with Sparkle, same JPEG, alternating fresh processes,
  one warmup and at least 10 measured launches per build. Use LaunchServices,
  time from launch request through the first marker, record median and p90.
  Investigate a median slowdown over 5% or p90 slowdown over 10% before shipping.
  These local limits account for noise. Do not compare absolute times across Macs.
- Measure H.264 HD and HEVC 4K separately. The video marker means the layer
  has a frame ready. It does not measure screen scanout.
- Manual release checks: Finder, drop, Open and CLI. Browse photos, GIFs and
  portrait movies with real audio in both directions. Check fast repeats, seek,
  pause, replay, mute, resize, full screen and Info. Trash only disposable copies.
  Check Esc, last-file removal, denied folder access and broken video recovery.
  In Instruments check repeated switches for retained players and callbacks.

## Local verification, 2027-01-01

Apple M4, macOS 15.6.1, Xcode 26.3. Release with Sparkle, unsigned. Baseline
a46cd99. One warmup and 12 samples per case. The runner times an external
`open -n -g` request through observation of the first stderr marker. It includes
LaunchServices overhead and polling and uses a fresh process with warm OS caches.
The old CLI benchmark in benchmarks.md uses a different starting point.

| Sample | Baseline median / p90 (ms) | With video median / p90 (ms) |
| --- | ---: | ---: |
| Synthetic JPEG 6000 × 4000 | 334.0 / 343.7 | 296.0 / 313.7 |
| PNG icon 1024 × 1024 | 266.9 / 291.9 | 266.8 / 280.2 |
| MP4 H.264 1920 × 1080 | — | 305.0 / 320.6 |
| MOV HEVC 3840 × 2160 | — | 307.2 / 315.5 |
| M4V H.264 160 × 90 | — | 307.5 / 369.9 |

Both photo cases passed the local thresholds. In a preliminary build with eager
utility windows the JPEG medians were 330.5 ms before and 336.5 ms after. The
final comparison includes startup optimizations. The silent video fixtures use
simple frames at 10 fps. These results do not predict large real-world clips.

All 57 XCTest cases passed. The Release and Benchmark schemes built. Direct
CLI smoke checks emitted first-frame markers for JPEG and MP4 in the local app.
Manual checks above, including real audio and Instruments, remain for release.

## Floating controls

Use Tab to enter playback controls and Esc to return to playback shortcuts in windowed mode. In full screen, Esc exits full screen first.
The viewer keeps AppKit first responder status. The bar tracks keyboard selection
separately from pointer hover. It adapts the focus ring and hover feedback from
[Mini Media Player](https://github.com/zanybaka/web-browser-mini-media-player/tree/a5afeb40a83627251b4ff154806d6177050b503a/html).
Both directions use 15-second steps in justView.

At launch the viewer uses the screen work area and backing scale to compute
the initial content rectangle. It can start image decode or movie preparation
while AppKit creates the window. Later requests use the live viewport.
Create the controls on the next
main queue turn after the video layer reports readiness. The public AVKit route
picker is loaded at that point. Avoid importing AVKit in the main target.
With eager linkage, 20 alternating launches on this Mac showed an extra 15–33 ms
in the external medians even though the in-process medians were essentially flat.
The linker delay-init option alone did not remove the difference.

The test target imports AVKit and checks the actual picker type, player binding,
presentation callbacks and disconnect. To check for eager linking in a Release
build, inspect the app executable with `otool -L`. To test AirPlay manually, open
a local movie with sound, choose a receiver and then switch the output back.

### Controls regression check, 2027-01-01

Compared copies of the previous installed video viewer and the final signed
Release in sibling directories. Apple M4, macOS 15.6.1, Xcode 26.3. After
one warmup, alternate launch order for 20 runs per version and sample.
Numbers are external LaunchServices median / p90 in milliseconds.

| Sample | Previous | Floating controls |
| --- | ---: | ---: |
| 24 MP JPEG | 280.5 / 304.9 | 284.2 / 301.4 |
| H.264 Full HD MP4 | 280.9 / 306.0 | 278.9 / 302.9 |
| HEVC 4K MOV | 279.6 / 306.4 | 283.6 / 300.5 |

All three passed the local regression limits. Run the media script with
`--baseline`, `--compare-video` and `--trials 20` to repeat the comparison.
All 59 XCTest cases passed. The installed build opened JPEG, MP4, MOV and M4V.
A real AirPlay transfer and Instruments checks remain unverified.

## Open another document while paused

Run this opt-in check in an active macOS desktop session with other copies of
justView closed. It targets the running test app through LaunchServices.

```sh
TEST_RUNNER_JV_OPEN_TEST=1 xcodebuild -scheme justView -destination 'platform=macOS' test \
  -only-testing:justViewTests/VideoTests/testLaunchServicesOpenWhilePaused
```

The test checks the receiving process ID and playback clock. It opens a MOV
while an MP4 is paused, checks speed, volume and mute, then navigates manually
to an M4V. It pauses again, goes back to the MOV and a photo, then opens the
M4V through macOS and checks that playback restarts. The mixed-folder test
also covers six rapid file changes without waiting for intermediate frames.

## Full-screen desktop check

Run `TEST_RUNNER_JV_FULLSCREEN_TEST=1 xcodebuild -scheme justView -destination 'platform=macOS' test CODE_SIGNING_ALLOWED=NO`
in an active desktop session. Keep the pointer over the movie outside the controls.
This opt-in case changes Spaces. It double-clicks to enter full screen, clicks once
to pause, double-clicks to return to the window, clicks once to resume and
double-clicks to enter full screen again. It waits for native enter/exit notifications,
checks the control and cursor-hide states after inactivity, simulates mouse
movement, then sends Tab and Escape and checks the window and playback.
It checks the app's cursor request, not the physical display output.
On a trackpad, repeat the transitions with Tap to Click and two-finger Smart Zoom.
Try slow and fast system double-click settings. A single tap toggles playback
after the system interval. Double taps must leave the audio uninterrupted.
Check that a paused video stays paused, gestures over the timeline and buttons
leave the window size unchanged, and Smart Zoom on a photo still switches between
actual size and fit.

In the 2× AppKit render, the centers of the visible glyph bounds were within
0.75 points of their button centers, including Play, Pause, mute and speed.
The two 15-second dials need an optical correction because the arrowheads
shift their bounds. On Retina the glyphs move up 1 point and right 0.5 points.
The test also measures the center of the bright pixels inside each dial.
The layout test checks for overlap and verifies that Play stays centered at
320, 431, 432 and 640 points. Below 432 points the secondary controls move
to a row above the playback buttons. Set `TEST_RUNNER_JV_PREVIEW` to an existing directory to
export those renders and a paused variant while running the video tests.

## Playback mode regression check, 2027-01-01

All 65 tests passed, including desktop full screen, a real playback end at
1.25×, mixed folders, a delayed directory listing, pause at the end and
selection from the controls and Settings. A separate pair of processes wrote
and read the mode using an isolated defaults suite. AppKit renders covered
all three mode symbols and the 320 and 640 point layouts.

Compared the signed Release against the single-click build on the same Mac.
Times below are medians in milliseconds, previous → new. For LaunchServices,
alternate launch order and swap the app directories halfway through 20 trials
per build and sample. The internal timer starts inside the app. Direct CLI
launches use the executable path and 12 alternating trials per build and sample.

| Sample | LaunchServices to marker | Internal during LaunchServices run | Direct CLI to marker |
| --- | ---: | ---: | ---: |
| 24 MP JPEG | 263.7 → 287.9 | 184.3 → 187.7 | 178.2 → 179.3 |
| H.264 HD MP4 | 279.7 → 295.4 | 195.0 → 192.4 | 198.9 → 203.2 |
| HEVC 4K MOV | 280.2 → 309.1 | 198.4 → 196.6 | 205.0 → 206.6 |

LaunchServices medians exceeded the 5% threshold. The corresponding p90s
were 297.4 → 324.0, 298.0 → 323.9 and 310.2 → 323.1 ms. The direct CLI
cases stayed within the 5% median and 10% p90 limits. A separate comparison
of two byte-identical copies of the new build showed a 29.4 ms difference
in JPEG launch medians between Applications and a temporary directory.
The investigation below separates launch overhead from in-app time.

## LaunchServices and timeline follow-up, 2027-01-01

On macOS 15.6.1 the time from the open request to process creation was sensitive
to the modification time of the top-level .app directory. The diagnostic used
the process creation timestamp from proc_pidinfo and the existing first-frame
marker. Two pairs of identical binaries reproduced the effect by changing only
the directory timestamp on disposable copies. Ten alternating JPEG launches
per copy gave these medians in milliseconds.

| Executable | Older directory | Recently modified directory |
| --- | ---: | ---: |
| Before playback modes | 16.1 | 42.8 |
| Early decode build | 14.1 | 43.7 |

With the same final executable in seven temporary copies, directories aged
0–245 seconds took 38–44 ms to reach process creation. Copies aged 310–560
seconds took 16–23 ms. These are local observations. No installed timestamps
or system policies were changed to improve benchmark results. With both
original builds past that interval, the JPEG medians were 231.3 and 231.5 ms
end to end. MP4 measured 243.8 and 240.9 ms, MOV 239.6 and 238.5 ms.

The timeline now samples AVPlayer time from an NSView display link. Only the
position changes every refresh. The clock text changes on whole seconds or
duration changes. The link pauses when the controls hide or playback stops,
and seeking updates a paused timeline through the item notification. On a
60 Hz display, the 10 fps fixture produced 34–35 distinct slider positions
in 0.56 s at 0.5×, 1× and 2×. The tests also check that dragging owns the
slider, that playback teardown invalidates the link and that opening a small
photo creates one image source at the final viewport size.

### Installed Release comparison

The first 12-trial PNG comparison showed a 5.2% median increase. A second
10-trial comparison with all three versions showed a decrease. The final
series included the same sample and the installed Release. Rotate and reverse
the order of the three versions, with one warmup and 18 measured launches per
version and file. All bundle directories were over five minutes old. The
installed application's directory retained its original build timestamp.
Values are external LaunchServices median / p90 in milliseconds.

| File | Before playback modes | Previous installed | New installed |
| --- | ---: | ---: | ---: |
| 24 MP JPEG | 259.5 / 285.2 | 261.3 / 297.5 | 228.8 / 260.1 |
| 1024 px PNG | 220.2 / 263.5 | 214.4 / 250.8 | 209.4 / 246.6 |
| HD MP4 | 269.7 / 285.7 | 259.1 / 282.6 | 270.5 / 278.1 |
| 4K MOV | 254.9 / 288.1 | 270.6 / 299.2 | 262.2 / 282.7 |

All four cases met the median and p90 limits against both references. The
MP4 median was 4.4% higher than the previous installed build and 0.3% higher
than the pre-mode build. Its in-app median decreased from 187.7 to 184.1 ms.
The 24 MP JPEG in-app median decreased from 181.7 to 147.7 ms. The full
suite passed 67 tests with no skips. The measurements use synthetic files,
fresh processes and warm OS caches. They measure readiness, not scanout.

## Folder modes and the published release

Use the original GitHub [v0.1.1 release](https://github.com/zanybaka/justView/releases/tag/v0.1.1)
from December 15, 2026 for photo comparisons. The asset
`justView-0.1.1-macos-arm64.zip` matched the GitHub SHA-256 digest
`c8264798540b4750727ca6dcca3958b6a8c2958ca9cb6e8c774e7968a493b626`.
It has no video playback. For movies use a copy of the previously installed
build with the smooth timeline and early decode. The two references are
separate arguments in scripts/benchmark-media.py.

All 71 tests passed, including automatic type selection on each explicit open,
a filter change during indexing, exclusion of the current file, deletion and
wraparound, end-of-video behavior, menu selection, Settings and paused playback.
Fresh processes using an isolated defaults suite read back all four choices.

The first comparison ran 14 launches per build and sample after one warmup.
For this diagnostic, the temporary candidate copy used the previous local
build's directory timestamp to control the LaunchServices effect described
above. The downloaded release and the installed build kept their own dates.
External medians in milliseconds were 336.5 → 251.2 for JPEG, 268.7 → 242.1
for PNG, 275.8 → 278.1 for MP4, 282.0 → 275.7 for MOV and 274.6 → 279.7 for
M4V. All five met the local median and p90 thresholds.

The installed app then ran 12 measured launches per sample and build after a
warmup. Launch order alternated. Values are median / p90 in milliseconds from
the LaunchServices request to the first-frame marker, with warm OS caches.

| Sample | Reference | Installed with folder modes |
| --- | ---: | ---: |
| 24 MP JPEG | 327.5 / 356.6 | 247.2 / 266.2 |
| 1024 px PNG | 269.3 / 308.0 | 227.9 / 251.9 |
| HD MP4 | 255.3 / 292.7 | 254.6 / 293.9 |
| 4K MOV | 280.6 / 323.1 | 289.3 / 303.9 |
| M4V | 263.2 / 286.6 | 258.6 / 294.7 |

All five comparisons passed. Both image medians were lower than v0.1.1.
The largest increase in median time was 3.1% for 4K MOV compared to the
previous video build. That sample was faster in the first series.

## Previous and next video, 2027-01-01

All 73 tests passed, including desktop full screen. The overlay test also
checks which view receives a click at the center of each playback button
before and after resizing. A mixed-folder test switches clips while Repeat
Video is selected and checks that ordinary file navigation still reaches photos.

Launch tests used the published v0.1.1 for photos and the preceding local
Release with folder modes for movies. The initial 12-trial comparison on a
temporary copy with matched bundle age exceeded the 4K MOV thresholds.
Median external time rose from 299.3 to 344.6 ms while the in-app median
went from 200.4 to 197.1 ms. Concurrent video encodes were active, with
large outliers in both builds. The repeat used /Applications/justView.app
directly after its bundle was over five minutes old, with one warmup and
24 alternating measured launches per app and sample under load.

| Median / p90 in ms | Reference | Installed with navigation buttons |
| --- | ---: | ---: |
| 24 MP JPEG | 374.1 / 441.3 | 271.4 / 392.8 |
| 4K MOV | 306.8 / 422.8 | 302.3 / 337.6 |
| HD MP4 | 278.0 / 306.6 | 277.2 / 294.4 |

The repeat passed all three median and p90 checks. The movie medians
were within 2% of the preceding build.

## MEDIA-006. MP4 startup investigation, 2027-01-01

The earlier HD H.264 measurements in [the library checks](audio.md#sqlite-and-visualizer-checks-on-2027-01-01)
showed differences of +5.6, +7.7 and +8.6 ms between total launch medians
for the library build and 0.2.0. The differences between the in-app
medians were −0.4, +3.2 and +4.3 ms. In these measurements the outside
component includes process startup, work before the Swift timestamp and
polling for the marker. It cannot be attributed entirely to LaunchServices.
Medians of components need not add to the median of their sum.

Temporary instrumented builds recorded AppKit startup, open delivery, player
construction, settings, playback, window presentation, player item status
and layer readiness. In the 18-round run reproducing +6.1 ms overall, the
time from the open event to the first frame was 103.2 ms for the library
build and 104.8 ms for 0.2.0. Applying volume, mute and speed took 0.02 ms.
Bypassing those assignments changed the in-app median from 183.48 to
183.50 ms. From playable item to visible frame the medians were 4.88
and 4.94 ms respectively for the library build and 0.2.0.
Across separate instrumented series the total difference changed sign.
There was no reproducible 5–9 ms penalty in the player or SQLite.

The viewer used to construct a hidden text field and its constraints even on
successful opens. It now creates the notice on a folder error and removes it
when the notice clears. AppKit installs the menus synchronously after initial
media preparation begins and before the first window is shown. In a separate
18-round experiment on the same instrumented executable, viewer setup went
from 4.79 to 2.25 ms and time from applicationWillFinishLaunching to play
from 36.37 to 32.18 ms. End-to-end medians were 286.3 and 279.4 ms.
Starting the player in the open handler or changing buffering did not
consistently improve readiness. Playback policy and the AVPlayerLayer
first-frame marker are unchanged.

A four-way Release run under concurrent load interleaved two launches
of the very same 0.2.0 app, the saved pre-change library app and the new
build. The two identical controls had total medians of 284.9 and 282.1 ms.
The median absolute gap within a pair was 13.9 ms. The two library builds
took 279.0 and 289.1 ms. In a separate direct comparison of 36 pairs,
total medians were 228.1 and 229.1 ms, p90 was 243.1 and 242.5 ms, and
in-app medians were both 161.2 ms. The new build was faster in 18 pairs.
The median paired difference was −0.3 ms. The earlier preparation removes
unnecessary startup work, but the end-to-end gain varies with the run.

The new `--video-only` switch and paired timing columns are documented in
[the developer guide](../README.Dev.md#media-regression-checks).
The full local check used Release builds of pre-audio (6eb6c5a), 0.2.0
(3296c59), and the working tree. Each cell gives median / p90 in ms for
24 launches after warmup. The runner rotated launch order on each round.

| Sample | pre-audio | 0.2.0 | Working tree |
| --- | ---: | ---: | ---: |
| 24 MP JPEG | 204.5 / 257.5 | 204.7 / 258.3 | 199.4 / 260.5 |
| PNG 1024 | 246.4 / 260.2 | 243.9 / 255.9 | 246.3 / 253.8 |
| HD H.264 MP4 | 278.7 / 291.5 | 274.9 / 286.0 | 284.4 / 294.9 |
| 4K HEVC MOV | 271.7 / 288.2 | 276.1 / 297.4 | 279.9 / 295.1 |
| H.264 M4V | 277.3 / 291.6 | 279.6 / 300.2 | 286.5 / 298.0 |

All 360 measured launches and 15 warmups reached the first frame. The
MP4 median was 9.5 ms above 0.2.0 and 5.7 ms above pre-audio. The 5%
median and 10% p90 limits passed for every comparison. The desktop suite
passed all 113 tests including menu shortcuts, warning creation and removal,
paused navigation and launch via Finder. Audio startup, CPU, peak RSS,
snapshot and launch diagnostics passed. Two independent processes saved
11.86 s then 23.73 s to the temporary audio library.

An additional check replaced only the Audio directory in a 0.2.0 checkout.
Across 32 rounds with balanced ordering, the unchanged 0.2.0 app took
281.3 ms, 0.2.0 with the audio replacement took 277.3 ms, the pre-change
library app took 285.7 ms and the optimized build took 283.9 ms.
The median paired change inside the optimized app versus 0.2.0 was
+0.12 ms. A separate dyld diagnostic showed the same set of system
images before the marker for 0.2.0 and the optimized build, including
SQLite, MediaToolbox and the Swift Accelerate overlay. This rules out
a new framework load as the explanation on this OS. It does not imply
identical initialization times.

Another 32 rounds used four identically structured temporary paths with
different launch order. Median MP4 times were 291.6 ms for 0.2.0, 291.7 ms
for pre-audio, 286.0 ms for the pre-change library app and 291.2 ms for
the optimized build. These runs do not establish that the path itself
affects launch time.

The installed app matched the tested binary. In 36 rounds of the original
rotating order it took 289.4 / 304.2 ms compared to 279.4 / 299.4 ms
for 0.2.0 and 285.1 / 304.6 ms for pre-audio. Yet it won 18 of 36 pairs
against each build. Its paired medians were +0.1 and +0.4 ms respectively.
The first 12 launches in each series clustered around 241–246 ms and
the last 24 around 293–294 ms. Subtracting separate medians in a run
with this common shift amplified the apparent gap.

The runner now uses all six launch orders instead of rotating a single
order. This balances both the position and previous build over six rounds.
It also records the median paired change and win count alongside the
original checks. These diagnostics do not relax the release limits.

Final installed MP4 check with all six orders, 36 measured launches per
build. Values are in ms. Paired changes subtract the reference within
each round. The counts show how often the installed build was faster.

| Build | Median | p90 | Paired total change | Paired in-app change | Wins |
| --- | ---: | ---: | ---: | ---: | ---: |
| Installed | 290.6 | 307.7 | — | — | — |
| 0.2.0 | 293.8 | 305.7 | −3.1 | −0.5 | 21/36 |
| pre-audio | 290.0 | 307.7 | +8.1 | +0.1 | 14/36 |

The original gap relative to 0.2.0 did not persist across controls.
The positive paired total against pre-audio is still visible. The tests
show substantial run-to-run variation and do not establish a single
cause or a guaranteed speedup. Measurements cover local synthetic clips
and warm OS caches on this Mac.
