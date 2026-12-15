#!/usr/bin/env python3
"""Prepend a new release item to Sparkle's appcast.xml. No-op when the build is already listed."""
import argparse
import re
import sys
from datetime import datetime, timezone
from email.utils import format_datetime
from pathlib import Path
from xml.sax.saxutils import escape, quoteattr


def fail(message: str) -> None:
    print(f"error: {message}", file=sys.stderr)
    raise SystemExit(1)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--appcast", default="appcast.xml")
    parser.add_argument("--version", required=True)
    parser.add_argument("--build", required=True, type=int)
    parser.add_argument("--url", required=True)
    parser.add_argument("--signature", required=True)
    parser.add_argument("--length", required=True, type=int)
    parser.add_argument("--min-system", default="15.0")
    parser.add_argument("--pub-date", default=None)
    args = parser.parse_args()

    path = Path(args.appcast)
    if not path.is_file():
        fail(f"appcast not found: {path}")
    text = path.read_text(encoding="utf-8")

    if "<channel>" not in text or "<rss" not in text:
        fail(f"{path} is not a Sparkle appcast")
    signature = args.signature.strip()
    if not signature:
        fail("empty edSignature")
    if args.length <= 0:
        fail("length must be positive")
    if args.build <= 0:
        fail("build must be positive")

    for match in re.finditer(r"<sparkle:version>\s*(\d+)\s*</sparkle:version>", text):
        if int(match.group(1)) == args.build:
            print(f"appcast already contains build {args.build}; no change")
            return

    pub_date = args.pub_date or format_datetime(datetime.now(timezone.utc))
    item = (
        "    <item>\n"
        f"      <title>{escape(args.version)}</title>\n"
        f"      <pubDate>{escape(pub_date)}</pubDate>\n"
        f"      <sparkle:version>{args.build}</sparkle:version>\n"
        f"      <sparkle:shortVersionString>{escape(args.version)}</sparkle:shortVersionString>\n"
        f"      <sparkle:minimumSystemVersion>{escape(args.min_system)}</sparkle:minimumSystemVersion>\n"
        f"      <enclosure url={quoteattr(args.url)} sparkle:os=\"macos\" "
        f"length=\"{args.length}\" type=\"application/octet-stream\" "
        f"sparkle:edSignature={quoteattr(signature)}/>\n"
        "    </item>\n"
    )

    item_index = text.find("    <item>")
    if item_index != -1:
        updated = text[:item_index] + item + text[item_index:]
    else:
        title_match = re.search(r"<title>[^<]*</title>\n", text)
        if title_match:
            insert_at = title_match.end()
            updated = text[:insert_at] + item + text[insert_at:]
        else:
            insert_at = text.find("<channel>") + len("<channel>")
            prefix = "" if text[insert_at:insert_at + 1] == "\n" else "\n"
            updated = text[:insert_at] + prefix + item + text[insert_at:]

    path.write_text(updated, encoding="utf-8")
    print(f"added build {args.build} ({args.version}) to {path}")


if __name__ == "__main__":
    main()
