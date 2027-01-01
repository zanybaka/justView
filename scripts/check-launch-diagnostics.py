#!/usr/bin/env python3
"""Check marker-only diagnostics through LaunchServices on a logged-in Mac."""
import argparse
from pathlib import Path
import sqlite3
import subprocess
import tempfile
import wave


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path, help="Release bundle with stall diagnostics")
    parser.add_argument("video", type=Path, help="Known playable local silent MP4")
    parser.add_argument("--check-library", action="store_true", help="Verify lazy SQLite creation and resume across launches")
    args = parser.parse_args()
    app = args.app.resolve()
    video = args.video.resolve()
    if not (app / "Contents/MacOS/justView").is_file() or not video.is_file():
        parser.error("Provide a built justView.app and an existing test clip")

    with tempfile.TemporaryDirectory() as temp:
        folder = Path(temp)
        bad = folder / "invalid.mp4"
        bad.write_bytes(b"not an MP4")
        silent = folder / "silent.wav"
        database = folder / "test.sqlite"
        with wave.open(str(silent), "wb") as track:
            track.setparams((1, 2, 16000, 0, "NONE", ""))
            track.writeframes(bytes(32000 * 60))

        # Wait for each fresh process to quit on its own. No retries or global
        # termination of other viewers. Negative cases take 12 seconds each.
        cases = [
            ("movie", [video], "justView.didDisplay "),
            ("empty", [], "open=false route=empty"),
            ("invalid", [bad], "open=true route=video error=true"),
            ("audio", [silent], "open=true route=audio"),
        ]
        if args.check_library:
            photo = Path(__file__).resolve().parents[1] / "resources/icon-source-1024.png"
            cases.insert(0, ("photo", [photo], "justView.didDisplay "))
            cases.append(("resume", [silent], "open=true route=audio"))
        checkpoint = 0.0
        for name, files, expected in cases:
            log = folder / f"{name}.log"
            log.touch()
            subprocess.run(
                ["open", "-n", "-W", "-g", "--env", "JUSTVIEW_TTFP_MARKER=1",
                 "--env", f"JV_LIBRARY_PATH={database}", "--stderr", log, "-a", app, *files],
                check=True, timeout=20,
            )
            output = log.read_text(errors="replace")
            displayed = "justView.didDisplay " in output
            if expected not in output or displayed != (name in ("photo", "movie")):
                raise SystemExit(f"Unexpected {name} result: {output[-500:]}")
            if args.check_library:
                if name in ("audio", "resume"):
                    with sqlite3.connect(f"{database.as_uri()}?mode=ro", uri=True) as db:
                        row = db.execute("SELECT seconds FROM files JOIN recent ON files.id=recent.track").fetchone()
                    if not row or not checkpoint + 6 < row[0] < checkpoint + 16:
                        raise SystemExit(f"Unexpected {name} progress after {checkpoint}s: {row}")
                    checkpoint = row[0]
                    print(f"{name} checkpoint {checkpoint:.2f} s", flush=True)
                elif database.exists():
                    raise SystemExit(f"{name} unexpectedly opened the audio library")
            print(f"{name} passed", flush=True)


if __name__ == "__main__":
    main()
