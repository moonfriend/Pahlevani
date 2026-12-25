"""Unit tests for scripts/mp3_length_header.py.

Android gets stuck at the loop point of an MP3 that lacks this header
(December 2026: a 100-200 ms fragment repeated after Paye Jofti).
"""

import shutil
import subprocess
from pathlib import Path

import pytest

from mp3_length_header import (
    Mp3HeaderError,
    has_length_header,
    with_length_header,
)

pytestmark = pytest.mark.skipif(
    shutil.which("ffmpeg") is None, reason="needs ffmpeg")


def _tone(path: Path, *, header: bool) -> bytes:
    subprocess.run(
        ["ffmpeg", "-y", "-v", "error", "-f", "lavfi",
         "-i", "sine=frequency=440:duration=2", "-b:a", "128k",
         "-metadata", "title=Jofti", "-write_xing", str(int(header)), str(path)],
        check=True)
    return path.read_bytes()


def _packet_hash(data: bytes, path: Path) -> str:
    path.write_bytes(data)
    return subprocess.run(
        ["ffmpeg", "-v", "error", "-i", str(path), "-map", "0:a", "-c", "copy",
         "-f", "streamhash", "-hash", "md5", "-"],
        check=True, capture_output=True, text=True).stdout


def test_adds_the_header_without_touching_the_audio(tmp_path):
    original = _tone(tmp_path / "in.mp3", header=False)
    assert not has_length_header(original)

    fixed = with_length_header(original)

    assert has_length_header(fixed)
    assert (_packet_hash(fixed, tmp_path / "a.mp3")
            == _packet_hash(original, tmp_path / "b.mp3"))


def test_a_file_that_has_the_header_is_returned_unchanged(tmp_path):
    original = _tone(tmp_path / "in.mp3", header=True)

    assert has_length_header(original)
    assert with_length_header(original) == original


def test_a_file_that_is_not_an_mp3_is_refused():
    with pytest.raises(Mp3HeaderError):
        with_length_header(b"not an mp3")
