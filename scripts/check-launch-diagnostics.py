#!/usr/bin/env python3
"""Check marker-only diagnostics through LaunchServices on a logged-in Mac."""
import argparse
from pathlib import Path
import subprocess
import tempfile
import wave


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path, help="Release bundle with stall diagnostics")
    parser.add_argument("video", type=Path, help="Known playable local silent MP4")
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
        with wave.open(str(silent), "wb") as track:
            track.setparams((1, 2, 16000, 0, "NONE", ""))
            track.writeframes(bytes(32000))

        # Wait for each fresh process to quit on its own. No retries or global
        # termination of other viewers. Negative cases take 12 seconds each.
        cases = [
            ("movie", [video], "justView.didDisplay "),
            ("empty", [], "open=false route=empty"),
            ("invalid", [bad], "open=true route=video error=true"),
            ("audio", [silent], "open=true route=audio"),
        ]
        for name, files, expected in cases:
            log = folder / f"{name}.log"
            log.touch()
            subprocess.run(
                ["open", "-n", "-W", "-g", "--env", "JUSTVIEW_TTFP_MARKER=1",
                 "--stderr", log, "-a", app, *files],
                check=True, timeout=20,
            )
            output = log.read_text(errors="replace")
            displayed = "justView.didDisplay " in output
            if expected not in output or displayed != (name == "movie"):
                raise SystemExit(f"Unexpected {name} result: {output[-500:]}")
            print(f"{name} passed", flush=True)


if __name__ == "__main__":
    main()
