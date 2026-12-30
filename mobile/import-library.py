#!/usr/bin/env python3
"""Import local audio or authorized stream URLs into the simulator library."""

import argparse
import json
import pathlib
import shutil
import subprocess
from urllib.parse import urlsplit
from uuid import uuid4


def stream_entry(title, url):
    parts = urlsplit(url)
    host = (parts.hostname or "").lower().rstrip(".")
    blocked = any(host == domain or host.endswith("." + domain)
                  for domain in ("youtube.com", "youtu.be", "googlevideo.com"))
    loopback = parts.scheme == "http" and host in ("localhost", "127.0.0.1")
    if (not title.strip() or not host or blocked or parts.username is not None
            or parts.password is not None or not (parts.scheme == "https" or loopback)):
        raise ValueError("Use an authorized HTTPS audio URL (HTTP only for simulator loopback).")
    return {
        "stream_url": url, "cover": None,
        "track": {
            "id": "stream-" + str(uuid4()), "title": title.strip(),
            "artists": [], "album": None, "duration": None,
            "thumbs": [], "track_nr": None, "plays": None,
        },
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", default="booted")
    parser.add_argument("audio", nargs="*", type=pathlib.Path)
    parser.add_argument("--stream", action="append", nargs=2, metavar=("TITLE", "URL"),
                        help="Append an authorized audio stream without replacing existing tracks.")
    args = parser.parse_args()
    if bool(args.audio) == bool(args.stream):
        parser.error("Supply local audio files or --stream TITLE URL, not both.")
    try:
        new_streams = [stream_entry(title, url) for title, url in (args.stream or [])]
    except ValueError as error:
        parser.error(str(error))
    for source in args.audio:
        if not source.is_file():
            parser.error(f"Audio file does not exist: {source}")

    container = subprocess.check_output(
        ["xcrun", "simctl", "get_app_container", args.device,
         "dev.ytm-rs.mobile-prototype", "data"], text=True
    ).strip()
    library = pathlib.Path(container) / "Documents" / "Library"
    library.mkdir(parents=True, exist_ok=True)
    manifest = library / "library.json"
    if new_streams:
        entries = json.loads(manifest.read_text()) if manifest.exists() else []
        if not isinstance(entries, list):
            parser.error("Existing library is invalid; no changes made.")
        entries.extend(new_streams)
        temporary = manifest.with_suffix(".json.tmp")
        temporary.write_text(json.dumps(entries, ensure_ascii=False, indent=2))
        temporary.replace(manifest)
        print(f"Added {len(new_streams)} authorized streams; {len(entries)} total tracks.")
        return
    entries = []
    for index, source in enumerate(args.audio):
        probe = json.loads(subprocess.check_output([
            "ffprobe", "-v", "error", "-show_entries",
            "format=duration:format_tags=title,artist,album", "-of", "json", str(source)
        ], text=True))["format"]
        tags = {key.lower(): value for key, value in probe.get("tags", {}).items()}
        name = f"track-{index}{source.suffix.lower()}"
        shutil.copy2(source, library / name)
        cover = f"cover-{index}.jpg"
        result = subprocess.run([
            "ffmpeg", "-v", "error", "-y", "-i", str(source), "-map", "0:v:0",
            "-frames:v", "1", "-vf", "scale=800:800:force_original_aspect_ratio=decrease",
            "-update", "1", str(library / cover)
        ], capture_output=True)
        if result.returncode:
            cover = None
        entries.append({
            "file": name,
            "cover": cover,
            "track": {
                "id": f"local-{index}",
                "title": tags.get("title", source.stem),
                "artists": [{"name": tags["artist"], "id": None}] if tags.get("artist") else [],
                "album": {"name": tags["album"], "id": None} if tags.get("album") else None,
                "duration": round(float(probe.get("duration", 0))),
                "thumbs": [], "track_nr": None, "plays": None,
            },
        })
    (library / "library.json").write_text(json.dumps(entries, ensure_ascii=False, indent=2))
    print(f"Imported {len(entries)} local audio files into {library}")


if __name__ == "__main__":
    main()
