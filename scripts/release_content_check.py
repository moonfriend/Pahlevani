"""
release_content_check.py
════════════════════════
Is the content in the database fit to release? One read-only check of
everything a session needs, run by .githooks/pre-push before a push to
release/staging or main, against staging and production.

Problems (exit code 1, stop the push):
  • a media link that doesn't open: one is enough to stop a session download
  • a file whose recorded size is missing or wrong (download estimate)
  • a session move without any recording

Warnings (reported only):
  • a recording without the MP3 length header: Android can get stuck when
    it repeats (see mp3_length_header.py)

Run it by hand:
  PAHLEVANI_ENV=staging bash scripts/run_admin.sh --script release_content_check.py
"""

from __future__ import annotations

import os
import sys
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field
from typing import TextIO

from check_session_audio_coverage import run_coverage_check
from media_assets import (
    build_integrity_report,
    collect_referenced_urls,
    load_recorded_sizes,
    remote_size,
)
from mp3_length_header import has_length_header, id3_tag_size

_WORKERS = 8
_FIRST_FRAME_BYTES = 4096


@dataclass
class ContentReport:
    problems: list[str] = field(default_factory=list)
    warnings: list[str] = field(default_factory=list)


def _fetch(url: str, http, first: int, count: int) -> bytes:
    response = http.get(
        url, headers={"Range": f"bytes={first}-{first + count - 1}"}, timeout=20)
    if response.status_code not in (200, 206):
        raise RuntimeError(f"HTTP {response.status_code} while reading {url}")
    return response.content


def _recording_has_header(url: str, http) -> bool:
    """Reads only the start of the audio, not the whole recording."""
    audio_start = id3_tag_size(_fetch(url, http, 0, 10))
    return has_length_header(_fetch(url, http, audio_start, _FIRST_FRAME_BYTES))


def check_content(db, http) -> ContentReport:
    report = ContentReport()
    urls = sorted(collect_referenced_urls(db))
    with ThreadPoolExecutor(max_workers=_WORKERS) as pool:
        sizes = dict(zip(urls, pool.map(lambda u: remote_size(u, http), urls)))
        media = build_integrity_report(
            referenced=set(urls), recorded=load_recorded_sizes(db), actual=sizes)
        recordings = [u for u in urls if u.endswith(".mp3") and sizes[u]]
        headers = list(pool.map(
            lambda u: _recording_has_header(u, http), recordings))

    report.problems += [f"link doesn't open: {u}" for u in media.unreachable]
    report.problems += [f"file size not recorded: {u}" for u, _ in media.missing_rows]
    report.problems += [f"wrong file size recorded: {u}"
                        for u, _, _ in media.size_mismatches]
    report.problems += [
        f"no recording for {row['movement_name']} in session "
        f"\"{row['session_title']}\"" for row in run_coverage_check(db)["broken"]]
    report.warnings += [f"recording without length header: {u}"
                        for u, ok in zip(recordings, headers) if not ok]
    return report


def run(db, http, *, name: str, out: TextIO) -> int:
    report = check_content(db, http)
    for problem in report.problems:
        print(f"  [{name}] PROBLEM  {problem}", file=out)
    for warning in report.warnings:
        print(f"  [{name}] warning  {warning}", file=out)
    print(f"[{name}] content check: {len(report.problems)} problem(s), "
          f"{len(report.warnings)} warning(s)", file=out)
    return 1 if report.problems else 0


def main() -> int:
    url = os.environ.get("SUPABASE_URL", "")
    key = os.environ.get("SUPABASE_SERVICE_ROLE_KEY", "")
    if not url or not key:
        print("SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY not set: run via "
              "scripts/run_admin.sh (see this file's docstring).", file=sys.stderr)
        return 2

    import requests
    from supabase import create_client

    with requests.Session() as http:
        return run(create_client(url, key), http,
                   name=os.environ.get("PAHLEVANI_ENV", "production"),
                   out=sys.stdout)


if __name__ == "__main__":
    sys.exit(main())
