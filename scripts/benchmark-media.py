#!/usr/bin/env python3
"""Compare fresh Release processes via LaunchServices. No global kill or cache purge."""
import argparse
import math
from pathlib import Path
import statistics
import subprocess
import sys
import tempfile
import time


def measure(app, sample):
    with tempfile.NamedTemporaryFile() as log:
        path = Path(log.name)
        start = time.monotonic()
        args = ["open", "-n", "-g", "--env", "JUSTVIEW_TTFP_MARKER=1",
                "--stderr", log.name, "-a", str(app), str(sample)]
        # A blocking wait for open can mask a marker written before it exits.
        with subprocess.Popen(args) as proc:
            try:
                while time.monotonic() - start < 10:
                    if proc.poll() not in (None, 0):
                        raise subprocess.CalledProcessError(proc.returncode, args)
                    marker = path.read_bytes().partition(b"justView.didDisplay ")[2]
                    if b"\t" in marker:
                        elapsed = (time.monotonic() - start) * 1000
                        return elapsed, float(marker.split(b"\t", 1)[0])
                    time.sleep(0.002)
                raise TimeoutError(f"No first frame for {sample} in {app}: {path.read_text()[-500:]}")
            finally:
                if proc.poll() is None:
                    try:
                        proc.wait(timeout=1)
                    except subprocess.TimeoutExpired:
                        proc.kill()
                        proc.wait()


def launch_order(names, trial):
    # With three builds, a rotation alone repeats A→B and B→C more
    # frequently than B→A and C→B. In six rounds use all permutations.
    # This balances predecessor pairs even across round boundaries.
    if len(names) == 3:
        phase = (trial - 1) % 6  # warmup (0) precedes the first full block
        if phase >= 3:
            names = [names[0], names[2], names[1]]
        offset = phase % 3
    else:
        offset = trial % len(names)
    return names[offset:] + names[:offset]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("--baseline", type=Path, help="Reference Release app for photo comparisons")
    parser.add_argument("--second-baseline", type=Path, help="Additional photo and movie reference")
    video_reference = parser.add_mutually_exclusive_group()
    video_reference.add_argument("--compare-video", action="store_true",
                                 help="Use the photo baseline for movies too")
    video_reference.add_argument("--video-baseline", type=Path,
                                 help="Use a separate video-capable reference for movies")
    parser.add_argument("--photo", type=Path, action="append", help="Repeat for additional photos")
    parser.add_argument("--video", type=Path, action="append", default=[])
    parser.add_argument("--video-only", action="store_true", help="Skip the default photo for a focused movie comparison")
    parser.add_argument("--trials", type=int, default=12)
    args = parser.parse_args()
    if args.video_only and (args.photo or not args.video):
        parser.error("--video-only requires a --video sample and no --photo")
    apps = {"candidate": args.candidate}
    if args.baseline:
        apps["baseline"] = args.baseline
    if args.second_baseline:
        if not args.compare_video:
            parser.error("--second-baseline requires --compare-video")
        apps["pre-audio"] = args.second_baseline
    if args.video_baseline:
        apps["video-baseline"] = args.video_baseline
    if args.trials < 1 or not all((p / "Contents/MacOS/justView").is_file() for p in apps.values()):
        parser.error("Provide Release app paths and a positive trial count")
    if args.compare_video and not args.baseline:
        parser.error("--compare-video needs --baseline")
    for name, app in apps.items():
        age = time.time() - app.stat().st_mtime
        print(f"{name} {app} bundle modification age {age:.0f} s", flush=True)
        if age < 300:
            print(f"Warning: {name} was recently modified. LaunchServices may spend extra time "
                  "before process creation. Repeat the comparison after both bundles settle.", file=sys.stderr)
    regressions = []
    photos = args.photo or [Path(__file__).resolve().parents[1] / "resources/benchmark-sample-24mp.jpg"]
    if args.video_only:
        photos = []
    video_key = "baseline" if args.compare_video else "video-baseline"
    samples = [(file, "baseline") for file in photos] + [(file, video_key) for file in args.video]
    for sample, reference in samples:
        if not sample.is_file():
            parser.error(f"Missing sample: {sample}")
        names = ["candidate", reference] if reference in apps else ["candidate"]
        if args.second_baseline:
            names.append("pre-audio")
        results = {name: [] for name in names}
        for trial in range(args.trials + 1):
            for name in launch_order(names, trial):
                timing = measure(apps[name].resolve(), sample.resolve())
                if trial:
                    results[name].append(timing)
                time.sleep(0.35)  # let the marker-triggered termination complete
        stats = {}
        for name, timings in results.items():
            values, internal = zip(*timings)
            overhead = statistics.median(total - inside for total, inside in timings)
            median = statistics.median(values)
            p90 = sorted(values)[math.ceil(len(values) * 0.9) - 1]
            stats[name] = median, p90
            print(f"{sample.name} {name}: median {median:.1f} ms, p90 {p90:.1f} ms",
                  [round(v) for v in values], flush=True)
            print(f"  In-app median {statistics.median(internal):.1f} ms, "
                  f"outside app timer {overhead:.1f} ms", flush=True)
        for reference in names:
            if reference == "candidate":
                continue
            # A difference of medians can hide large changes in system load
            # between successive launches. Also report differences within each round.
            pairs = list(zip(results["candidate"], results[reference]))
            deltas = [new[0] - old[0] for new, old in pairs]
            inside = [new[1] - old[1] for new, old in pairs]
            outside = [total - app for total, app in zip(deltas, inside)]
            print(f"  vs {reference}, median paired change: total {statistics.median(deltas):+.1f} ms, "
                  f"in-app {statistics.median(inside):+.1f} ms, outside {statistics.median(outside):+.1f} ms, "
                  f"faster in {sum(d < 0 for d in deltas)}/{len(deltas)} trials", flush=True)
            for new, old, limit in zip(stats["candidate"], stats[reference], (1.05, 1.10)):
                if new > old * limit:
                    regressions.append(f"{sample.name} vs {reference}")
                    break
    if regressions:
        raise SystemExit("Regression threshold exceeded for " + ", ".join(regressions))


if __name__ == "__main__":
    main()
