#!/usr/bin/env python3
"""Compare muted local playback with the 0.2.0 audio player."""
import os
from pathlib import Path
import statistics
import tempfile
import subprocess
import sys
import time
import wave


def measure(binary, track, database):
    started = time.monotonic()
    with subprocess.Popen([binary, track], stdout=subprocess.PIPE, text=True,
                          env={**os.environ, "JV_LIBRARY_PATH": str(database)}) as proc:
        if proc.stdout.readline().strip() != "playing":
            raise RuntimeError(f"No advancing clock for {binary}")
        elapsed = (time.monotonic() - started) * 1000
        cpu, rss = map(float, proc.stdout.readline().split())
        if proc.wait(timeout=12):
            raise RuntimeError(f"Audio probe failed for {binary}")
        return elapsed, cpu, rss


def main():
    work = Path(sys.argv[1])
    track = work / "media" / "silence.wav"
    with wave.open(str(track), "wb") as file:
        file.setparams((2, 2, 44100, 0, "NONE", ""))
        file.writeframes(bytes(44100 * 4 * 10))
    results = {"stable": [], "candidate": []}
    for i in range(25):
        for name in list(results)[::1 if i % 2 else -1]:
            with tempfile.TemporaryDirectory(dir=work) as folder:
                row = measure(work / (name + "-probe"), track, Path(folder) / "library.sqlite")
            if i:
                results[name].append(row)
    medians = {}
    for name, rows in results.items():
        medians[name] = list(map(statistics.median, zip(*rows)))
        print(name, "individual clock ms", [round(x[0], 1) for x in rows])
        print(name, "clock ms, CPU ms, peak MiB", [round(x, 2) for x in medians[name]])
    shots = work / "snapshots"
    shots.mkdir(exist_ok=True)
    for name in results:
        subprocess.run([work / (name + "-probe"), track, shots, name], check=True, timeout=45,
                       env={**os.environ, "JV_LIBRARY_PATH": ":memory:"})
    for metric, old, new, limit in zip(("clock", "CPU", "RSS"), medians["stable"],
                                        medians["candidate"], (1.05, 1.20, 1.15)):
        if new > old * limit:
            raise SystemExit(f"Audio regression: {metric} {old:.1f} -> {new:.1f}")


if __name__ == "__main__":
    main()
