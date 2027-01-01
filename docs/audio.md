# Local audio in justView

## Entry points

Finder, drag and drop, the File menu and the command line feed the same
window. Photo and video requests keep the early decode path in
`MainWindowController`. Only a request without a supported visual file reaches
`AudioSource`. The app registers alternate handlers for audio and M3U. Default
photo and movie choices are unchanged.

`AudioSource` reads local files. Opening a track starts AVPlayer before the
directory listing completes. A cancellable task reads the immediate siblings
in natural name order and selects the opened track. A new folder starts at the first track. A known folder or playlist
resumes the last available entry. An explicit file always wins. M3U and M3U8 accept UTF-8 with optional BOM, comments,
relative and absolute paths and local file URLs. The queue retains order and
duplicates. Unavailable entries and network URLs are skipped. The player
reports the skipped count. Unsupported codecs can still fail at playback.

`AudioPlayback` owns the current player, periodic time observer, end observer,
artwork and listing tasks. A source change cancels pending reads. The thumbnail
is bounded to 900 pixels. For tracks without artwork in Still mode, Minimal and Poster use a cancellable task that divides the
file into 90 intervals. Each bar uses the RMS of all channels in up to 4096
frames from the centre of its interval. The heights are relative to the
largest sample window. Brief peaks between samples may be missed. The graph
stays fixed through play, pause and seeking. Only the time slider updates
during playback. Artwork and signal reads run off the main actor. Closing
audio detaches observers and clears the item before the next visual session.
Entering audio cancels pending image loads and movie advance.

## Queue and controls

- Playback stops at the last entry. Manual navigation wraps and preserves
  pause, speed and volume. Explicit track selection starts playback.
- Favourites span all sources. Each folder owns its hidden tracks and each
  playlist owns its removed entries. These edits survive a restart. Hiding or removing the current row selects its
  successor, then its predecessor if it was last. An empty queue stops playback.
- The eye hides a row. Hidden restores it. A native table update uses a
  190 ms animation unless Reduce Motion is enabled. The last queue change
  can be undone. Confirmed Trash uses the system Trash and has no in-app undo.
- The minus in a playlist removes just that occurrence. The playlist file
  stays untouched. Removed restores individual occurrences. Favourites and
  Recent Audio are available in the Open menu.
- The transport heart and the matching row heart reflect the same entry.
  Clicking a neighbour’s heart preserves the current player item. Inside
  Favourites, removing the active entry follows normal queue removal rules.
  When the next active track is already visible, the list keeps its offset.
- A fixed title area keeps the graphic and transport in place across changes
  of font size. The old graphic stays until the new artwork or signal is ready.
  Each track change cancels pending signal work and supersedes its revision.
- Minimal uses the system window background. Poster uses a flat colour from
  the artwork or a graphite background. In Still mode both show the static overview when
  artwork is missing. Sunset and Перелесок always show a landscape in its
  place. The saved `audioVisualStyle` preference overrides the Minimal default.
- In both players, the native time and volume sliders draw a pointer marker
  and highlight on hover. The neutral fill matches adjacent audio buttons.
  The video bar highlights the whole timeline and the AirPlay button once.
  Keyboard focus retains its blue outline. The system picker handles clicks
  and active routes.

## Storage and resuming

Opening the audio player or using File → Resume Last Audio opens
`~/Library/Application Support/justView/Library.sqlite3` on demand. Photo
and video launches bypass the library. SQLite uses WAL, schema version 1 and
bound queries. If storage is unavailable playback continues with temporary
changes. Tests override the location with `JV_LIBRARY_PATH`.

- `files` stores a path, bookmark, like date and resume time. The key combines
  the volume, file number and birth time. A bookmark can follow a local
  rename. A copy on a different volume has a new identity.
- `exclusions` stores a source identity, track identity and occurrence number.
  Two copies of a row in one M3U can be removed separately. These operations
  leave the original M3U bytes intact. An explicitly opened hidden track is
  visible for that visit.
- `recent` records the last selected track and occurrence per source.
  Reopening a source falls back to the first visible track when necessary.
  The menu looks up the 20 most recent entries. Closing, quitting, pausing,
  switching tracks and seeking save the current position. During playback
  the checkpoint interval is five seconds. Natural completion resets to zero.
- `settings` holds rate, volume, sidebar visibility and motion. The existing
  audio style remains in UserDefaults, along with separate video rate, volume
  and mute preferences. Empty launches do not start playback.

## Motion

Still is the default. Live spectrum and Ambient use a pre-effects
`MTAudioProcessingTap` on the active AVPlayer item. A bounded ring holds PCM
and sample timestamps. The callback skips a write on lock contention and
leaves playback buffers intact. At the displayed media time, a 2048-point
Hann-windowed FFT measures left and right channel power in 48 logarithmic
bands. Ambient smooths neighbouring bands and responds more slowly.

Minimal and Poster display the spectrum. In Sunset and Перелесок the low
bands affect the sun and wind respectively. Grove clouds move independently.
Train starts are spaced 300–600 seconds apart. Each crossing lasts 22 seconds.
The scene clock survives track changes. Paused and occluded windows skip
animation and FFT updates. Reduce Motion selects Still without overwriting
the user's choice.

## Reproducing the checks

Use a logged-in desktop for the opt-in full-screen and LaunchServices tests.

```bash
TEST_RUNNER_JV_OPEN_TEST=1 TEST_RUNNER_JV_FULLSCREEN_TEST=1 \
  xcodebuild -scheme justView -destination 'platform=macOS' test \
  -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO
```

Run `JV_TRIALS=24 scripts/verify-media.sh` with the full Git history available.
The script builds pre-audio (6eb6c5a), 0.2.0 (3296c59) and the checkout with
the same toolchain. It generates silent movie and WAV samples locally.

The harness opens a new background instance through LaunchServices, discards
one warmup per sample and build, and alternates launch order. OS caches are
warm. Times include process launch through the app's first-frame marker.
The existing regression gates allow a 5% median increase and a 10% p90
increase per sample.

The audio check compiles one optimized AppKit host against the 0.2.0 and
current audio sources. It times a fresh process through the first advancing
AVPlayer clock with muted output. Hardware output latency is outside this
measurement. Twenty-four measured runs per version follow warmup. Each new player
gets a fresh database. At one second of playback the probe reads process
CPU time and peak resident memory. Relative median limits are +5% for
startup, +20% for CPU time and +15% for memory. Ten pairs of paused snapshots
at two sizes sample every sixth pixel along each axis. A difference of more
than 0.1 in any RGB channel on over 1% of sampled pixels fails the check.
The desktop diagnostics also cover a good movie, corrupt movie, empty launch
and an audio-only launch. Two separate processes play a silent minute-long
track against a shared temporary database. Each must add 6–16 seconds to
the saved position. Earlier photo, video and empty launches must leave the
database absent.

## SQLite and visualizer checks on 2027-01-01

On macOS 15.6.1 with Xcode 26.3, the full desktop run passed 112 tests,
including 21 audio tests. In a separate Release run, all 360 measured
LaunchServices requests and 15 warmups reached the first frame. Each
cell gives the median and p90 in milliseconds for 24 measured launches.
The right columns compare medians.

| Sample | pre-audio | 0.2.0 | With library | vs pre-audio | vs 0.2.0 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 24 MP JPEG | 275.0 / 295.2 | 275.0 / 291.2 | 274.9 / 288.6 | <0.1% | <0.1% |
| 1024 PNG | 258.2 / 277.5 | 268.9 / 287.3 | 265.4 / 284.7 | +2.8% | −1.3% |
| HD MP4 | 297.4 / 324.5 | 297.0 / 324.9 | 302.6 / 322.9 | +1.7% | +1.9% |
| 4K HEVC MOV | 280.9 / 311.2 | 291.8 / 312.6 | 287.6 / 311.6 | +2.4% | −1.4% |
| M4V | 290.1 / 313.0 | 290.1 / 311.0 | 299.4 / 321.0 | +3.2% | +3.2% |

A second run added 36 measurements per version for the samples with
the largest increases against either baseline. Medians and p90 in ms follow.

| Sample | pre-audio | 0.2.0 | With library | vs pre-audio | vs 0.2.0 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1024 PNG | 236.4 / 261.4 | 244.9 / 264.5 | 239.5 / 257.6 | +1.3% | −2.2% |
| HD MP4 | 281.7 / 294.9 | 276.3 / 290.4 | 284.0 / 293.4 | +0.8% | +2.8% |
| M4V | 276.8 / 293.4 | 278.0 / 290.2 | 278.3 / 286.1 | +0.5% | +0.1% |

MP4 medians increased slightly against 0.2.0 in both runs. The 36-run
in-app medians were 188.7 vs 185.5 ms. Outside the timer they were
94.6 vs 88.8 ms. Separate medians need not sum to the total median.

The final photo and movie run used the default 18 measurements per version. Across all
three runs, 954 measured launches plus 39 warmups reached the first frame.
No median crossed +5% and no p90 crossed +10% against either baseline.

| Sample | pre-audio | 0.2.0 | With library | vs pre-audio | vs 0.2.0 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 24 MP JPEG | 255.1 / 269.6 | 255.1 / 268.7 | 257.5 / 272.9 | +0.9% | +0.9% |
| 1024 PNG | 258.8 / 279.7 | 257.8 / 273.0 | 254.8 / 275.8 | −1.5% | −1.2% |
| HD MP4 | 279.7 / 305.7 | 281.8 / 300.0 | 290.4 / 307.5 | +3.8% | +3.1% |
| 4K HEVC MOV | 295.9 / 313.3 | 291.7 / 307.5 | 294.1 / 314.9 | −0.6% | +0.8% |
| M4V | 279.3 / 305.5 | 282.3 / 293.4 | 275.0 / 303.8 | −1.5% | −2.6% |

All three MP4 runs showed a small median increase against 0.2.0.
In a separate optimized host, the first reads of the three video preferences
took a median 0.013 ms with defaults and 0.009 ms with registered values
(24 fresh processes each). This does not isolate a cause for the MP4 delta.

Audio clock medians in an initial 10-run check were 260.11 vs 256.08 ms.
A second 10-run check failed the startup gate at 273.07 vs 255.17 ms (+7.0%).
The check now records individual measurements and uses 24 runs per version
with the same limits. Rerunning the audio stage gave 265.12 vs 261.41 ms
(+1.4%). CPU time through the first second was 213.37 ms versus 213.29 ms.
Peak RSS was 90.41 MiB versus 91.81 MiB. In eight of
ten snapshot pairs, all sampled pixels matched within tolerance. The new
clouds and rye changed 0.42% and 0.58% of sampled pixels in Перелесок.

The installed binary matched the measured Release build. The same temporary
SQLite path remained absent through photo, movie, empty and invalid launches.
Two separate app processes then played the same silent file. The saved
positions progressed from 11.87 s at first exit to 23.76 s at second exit.

A muted local MP3 playlist exercised the native player with real PCM.
The 48-band spectrum followed playback and froze on pause. The hidden window
stopped advancing the scene clock. With an optimized host and 2.6 s
samples, process CPU as a share of one core was 7.3% in Still, 11.7% in
Live spectrum, 11.4% in Ambient with the grove and 6.8% when hidden.
These short samples describe this Mac only. The train render used an
advanced scene clock. The deterministic test also checked 20 randomized
crossing intervals.

## Historical 0.2.0 results on 2027-01-01

macOS 15.6.1 on Apple Silicon, Xcode 26.3. The baseline was a separate Release
build from `pre-audio` (`6eb6c5a`). The candidate and reference app directories
were 349 and 683 seconds old at the start. There were 250 launches including
warmups. Each cell gives the median and p90 in milliseconds for 24 measured
launches per build.

| Sample | pre-audio | With local audio | Median change |
| --- | ---: | ---: | ---: |
| 24 MP JPEG | 255.7 / 268.2 | 255.9 / 267.3 | +0.2 ms |
| 1024 px PNG | 251.1 / 262.5 | 247.8 / 263.7 | −3.3 ms |
| HD MP4 | 279.5 / 296.4 | 279.6 / 294.3 | +0.1 ms |
| 4K MOV | 280.1 / 289.0 | 277.8 / 298.3 | −2.3 ms |
| M4V | 278.2 / 291.4 | 277.9 / 290.0 | −0.3 ms |

All five comparisons passed both gates. The largest p90 increase was 9.3 ms
for MOV. Small differences are within the observed variation across launches.

A separate AppKit check used nine silent WAVs and sampled the presentation
layer of the row below a hidden track. Its vertical position moved from 212
through 205.8, 187.3 and 167.7 to 159 points. The active track stayed selected.
The animation test ran with Reduce Motion off.

All 86 XCTest cases passed, including 10 audio cases and the opt-in desktop
and LaunchServices tests. A separate local rendering check ran the same
AppKit audio views with eight real MP3 files and muted output. It read the
embedded cover and sampled tracks without art. An initial attempt to render
the Downloads files inside the XCTest host produced no metadata. The
repeatable cover test uses a generated M4A in its own temporary directory.

The installed Release executable matched the measured candidate byte for
byte. Two fresh launches of the installed app opened a silent WAV from the
middle of a folder and the first listed WAV in a local M3U8 respectively.
The system handlers for JPEG, PNG, MP4, MOV, M4V, MP3, M4A and M3U8 stayed
the same after installation.

A follow-up with 24 alternating 4K MOV launches per build compared the
installed app directly against the same tag. Median / p90 was 265.0 / 276.6 ms
for the reference and 266.3 / 280.1 ms for the installed app. Both gates passed
again. The higher tail latency was smaller on the repeat (+3.5 ms).

## Interaction and system defaults follow-up

The default handler on the development Mac was changed explicitly for MP3,
M4A, AAC, FLAC, AIFF, AIF, WAV, CAF, M3U and M3U8. This is a local system
setting. The app still registers as an alternate viewer on other Macs. After
installing the updated Release, an ordinary open request with no application
specified launched /Applications/justView.app for both WAV and M3U8. The
running processes opened the selected WAV and the first playlist entry.

In the previous build, all 89 tests passed with both desktop options enabled. Checks included a
50-entry queue with 11 rapid switches, a fixed visual area for long and short
titles, interpolation and overlapping signal reads, seek, pause, hover and
heart toggles. A separate local AppKit exercise sent mouse events to the
controls, inspected playback identity, and rendered both Minimal appearances,
Poster, the favourites list and an 825-point window. It used the real MP3
playlist with the test player's output muted. The checked-in suite uses
generated local fixtures.


An initial follow-up series with both directory ages matched at 209 seconds
timed out waiting for the first-frame marker on an MP4 launch. The process
was idle in the AppKit event loop. The cause was unresolved. Opening the
same sample again produced a marker in 282 ms. After the installed and
reference bundles had settled, a full alternating series completed without
timeouts. All five samples passed the existing thresholds, with 12 measured
launches per sample and build after warmup. Values are median / p90 in ms.

| Sample | pre-audio | Installed with interaction updates |
| --- | ---: | ---: |
| 24 MP JPEG | 231.9 / 239.5 | 225.8 / 231.9 |
| 1024 px PNG | 199.3 / 213.5 | 201.2 / 210.1 |
| HD MP4 | 288.4 / 323.6 | 276.6 / 297.1 |
| 4K MOV | 285.4 / 291.5 | 290.5 / 299.6 |
| M4V | 280.4 / 291.9 | 276.4 / 307.8 |

## MP4 investigation and follow-up checks

The original timeout was a missing first-frame marker. The saved process
sample had two threads, a 13.0 MB footprint and no open MP4 descriptor.
A controlled empty launch and a deliberately invalid MP4 loaded the same
949 binary images as the stalled process. Their footprints after 21 seconds
were 13.3 and 13.7 MB. Neither loaded AVKit. Successful movie playback loaded
AVKit when creating the controls. Audio playback also loaded AudioDSP.
The sample is consistent with a missing open event or an early decode error.
There is no record of file delivery from that run to distinguish the two.

The initial MP4 stress check alternated 50 measured launches per build
plus one warmup each. All 102 launches produced a marker. Median / p90 was
297.2 / 321.1 ms for pre-audio and 279.5 / 291.3 ms for the previous installed
audio build. For an accepted MP4, the visual route takes priority before the
audio check. There was no evidence of an audio session during the timeout.

With `JUSTVIEW_TTFP_MARKER=1`, a responsive main thread now reports stalled
launches to stderr after two seconds. An empty launch produced
`open=false route=empty`, a corrupt MP4 produced `open=true route=video error=true no-player`,
and a WAV produced `open=true route=audio`. The good MP4 produced only the normal
first-frame marker. A live movie reports item status, error code, playback
state, layer readiness and whether its observation is still pending.
No marker or diagnostic can be emitted from a blocked main thread.

Repeat the four checks with a silent clip and a Release built with the
diagnostic timers. The three negative controls each wait for the test
instance to quit after 12 seconds.

```bash
python3 scripts/check-launch-diagnostics.py "$NEW" "$samples/hd.mp4"
```

## Visual checks

The updated desktop suite passed all 90 tests, including the opt-in Finder
and full-screen runs. The full-screen check places the pointer over the
picture because a pointer on the controls intentionally keeps them visible.
The slider check waits until the control has received a duration. The
overview tests place impulses near the start and end of both short and
sparsely sampled WAVs and compare the bars before and after a seek.

A separate AppKit run used a local playlist with muted output. It checked
Minimal in light and dark appearances, Poster with and without artwork,
Sunset and Перелесок. The grove was rendered with the queue hidden and
visible, including at 825 × 530. Tracks with and without covers retain
the same landscape. Moving the pointer over each time and volume slider
moved its marker. Clicking changed the position or volume. Clicking the
native AirPlay button in each player triggered the system presentation
callback. Exiting each control cleared its highlight. No output device
was selected.

## Historical 0.2.0 Release comparison against pre-audio

Both bundles were over five minutes old. The test alternated between the
installed Release and the tag for each sample. All 250 launches through
LaunchServices returned a first-frame marker, including one warmup for each
build and format. The table gives median / p90 in milliseconds for the
remaining 24 launches per build and format. Each sample passed the existing
+5% median and +10% p90 limits.

| Sample | pre-audio | Installed | Median change |
| --- | ---: | ---: | ---: |
| 24 MP JPEG | 321.9 / 357.9 | 329.1 / 368.5 | +7.2 ms |
| 1024 px PNG | 243.5 / 316.1 | 236.7 / 282.4 | −6.8 ms |
| HD MP4 | 296.6 / 334.1 | 297.5 / 334.7 | +0.9 ms |
| 4K MOV | 238.1 / 279.7 | 237.9 / 269.0 | −0.2 ms |
| M4V | 230.1 / 307.9 | 232.1 / 280.0 | +2.0 ms |

The Mac had substantial concurrent CPU load during the photo trials.
JPEG medians inside the app were 224.9 and 225.5 ms. PNG medians inside
the app were 168.0 and 168.9 ms. Compare builds within each row because
system load changed during the run.

A separate photo run added 100 launches, including four warmups, with no
timeouts. All four median and p90 comparisons passed again.

| Sample | pre-audio | Installed | Median change |
| --- | ---: | ---: | ---: |
| 24 MP JPEG | 246.5 / 258.3 | 251.0 / 263.2 | +4.5 ms |
| 1024 px PNG | 251.7 / 263.8 | 249.0 / 261.3 | −2.7 ms |

The app timer measured 159.4 vs 160.3 ms for JPEG and 160.6 vs 161.8 ms
for PNG. The JPEG total was higher in both series. These comparisons
bound the observed difference on this machine and do not establish equal
performance on all files.
