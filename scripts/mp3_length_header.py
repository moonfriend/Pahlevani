"""
mp3_length_header.py
════════════════════
Makes sure an MP3 starts with a Xing/Info header (its exact length).

Without it Android's player (ExoPlayer) can get stuck when a recording
repeats: it keeps jumping back a fraction of a second before the end instead
of starting over. Every recording must therefore pass through
with_length_header before it is uploaded.
"""

from __future__ import annotations

import subprocess
import tempfile
from pathlib import Path

# The header sits inside the first MPEG frame, right after its side info
# (at most 4 + 2 + 32 bytes in).
_HEADER_SEARCH_BYTES = 64


class Mp3HeaderError(RuntimeError):
    """The header couldn't be added — the file must not be uploaded as is."""


def id3_tag_size(data: bytes) -> int:
    """Size of the ID3v2 tag [data] starts with (0 without one). Needs only
    the first 10 bytes of the file."""
    if data[:3] != b"ID3" or len(data) < 10:
        return 0
    # The tag size is stored as four 7-bit bytes.
    return 10 + sum((data[6 + i] & 0x7F) << (7 * (3 - i)) for i in range(4))


def _audio_start(data: bytes) -> int:
    """Offset of the first MPEG frame, i.e. behind an ID3v2 tag if present."""
    start = id3_tag_size(data)
    while start + 1 < len(data):
        if data[start] == 0xFF and data[start + 1] & 0xE0 == 0xE0:
            return start
        start += 1
    return len(data)


def has_length_header(data: bytes) -> bool:
    start = _audio_start(data)
    first = data[start:start + _HEADER_SEARCH_BYTES]
    return b"Xing" in first or b"Info" in first


def with_length_header(data: bytes) -> bytes:
    """[data] with the header added; unchanged when it already has one.

    The audio is copied, not re-encoded, so the sound stays the same. Cover
    images are dropped (the app never shows them).
    """
    if has_length_header(data):
        return data
    # Temp files, not pipes: ffmpeg fills the header in at the end, which
    # needs an output it can seek in.
    with tempfile.TemporaryDirectory() as folder:
        source, target = Path(folder, "in.mp3"), Path(folder, "out.mp3")
        source.write_bytes(data)
        result = subprocess.run(
            ["ffmpeg", "-y", "-v", "error", "-f", "mp3", "-i", str(source),
             "-map", "0:a", "-c", "copy", "-write_xing", "1", str(target)],
            capture_output=True, text=True, timeout=120)
        fixed = target.read_bytes() if target.exists() else b""
    if result.returncode != 0 or not has_length_header(fixed):
        raise Mp3HeaderError(
            f"Couldn't add the MP3 length header: {result.stderr.strip()[-300:]}")
    return fixed
