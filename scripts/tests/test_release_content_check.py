"""Tests for the release content check and the pre-push hook that runs it."""

import io
import os
import subprocess
from pathlib import Path

import pytest

from release_content_check import run

REPO = Path(__file__).resolve().parents[2]
WITH_HEADER = b"\xff\xfb\x90\x00" + bytes(32) + b"Info" + bytes(100)
WITHOUT_HEADER = b"\xff\xfb\x90\x00" + bytes(136)


class _Query:
    def __init__(self, rows):
        self._rows = rows

    def select(self, _columns):
        return self

    def range(self, start, end):
        return _Query(self._rows[start:end + 1])

    def execute(self):
        return type("Result", (), {"data": self._rows})()


class _Db:
    def __init__(self, tables):
        self.tables = tables

    def table(self, name):
        return _Query(self.tables.get(name, []))


class _Response:
    def __init__(self, status, content=b"", headers=None):
        self.status_code, self.content = status, content
        self.headers = headers or {}


class _Http:
    def __init__(self, files):
        self.files = files

    def head(self, url, **_):
        if url not in self.files:
            return _Response(401)
        return _Response(200, headers={"Content-Length": str(len(self.files[url]))})

    def get(self, url, headers, **_):
        first, last = headers["Range"].removeprefix("bytes=").split("-")
        return _Response(206, self.files[url][int(first):int(last) + 1])


def _content(*, sound=WITH_HEADER, type_id=1, poster="https://cdn/p.jpg"):
    tables = {
        "training_session": [{"id": 1, "title": "Gowd"}],
        "training_session_item": [
            {"training_session_id": 1, "exercise_id": 5, "position": 0}],
        "exercise": [{"id": 5, "movement_id": 7}],
        "movement": [{"id": 7, "name": "Jofti", "type_id": type_id,
                      "media_src": None, "media_poster": poster}],
        "movement_audio_track": [
            {"movement_type_id": 1, "audio_url": "https://cdn/a.mp3"}],
        "media_asset": [
            {"url": "https://cdn/a.mp3", "size_bytes": len(sound)},
            {"url": "https://cdn/p.jpg", "size_bytes": 3}],
    }
    return _Db(tables), _Http({"https://cdn/a.mp3": sound, "https://cdn/p.jpg": b"jpg"})


def _run(db, http):
    out = io.StringIO()
    return run(db, http, name="staging", out=out), out.getvalue()


def test_good_content_passes():
    code, text = _run(*_content())
    assert code == 0, text


def test_a_link_that_does_not_open_blocks_the_release():
    # December 2026: 20 pictures on a switched-off address answered 401 and
    # stopped every session download.
    code, text = _run(*_content(poster="https://old/p.jpg"))
    assert code == 1
    assert "https://old/p.jpg" in text


def test_a_wrong_recorded_size_blocks_the_release():
    db, http = _content()
    db.tables["media_asset"][1]["size_bytes"] = 99
    code, text = _run(db, http)
    assert code == 1
    assert "https://cdn/p.jpg" in text


def test_a_move_without_any_recording_blocks_the_release():
    code, text = _run(*_content(type_id=2))
    assert code == 1
    assert "Jofti" in text


def test_sessions_that_name_the_movement_themselves_are_checked_too():
    # From migration 0057 on; the content above is a database before it.
    for type_id, expected in ((1, 0), (2, 1)):
        db, http = _content(type_id=type_id)
        db.tables["training_session_item"] = [
            {"training_session_id": 1, "movement_id": 7, "exercise_id": 7, "position": 0}]
        del db.tables["exercise"]
        code, text = _run(db, http)
        assert code == expected, text


def test_a_recording_without_length_header_is_a_warning():
    code, text = _run(*_content(sound=WITHOUT_HEADER))
    assert code == 0
    assert "https://cdn/a.mp3" in text


def test_the_length_header_is_found_behind_a_large_id3_tag():
    tag = b"ID3\x04\x00\x00" + bytes([0, 1, 0, 0]) + bytes(1 << 14)
    code, text = _run(*_content(sound=tag + WITH_HEADER))
    assert code == 0
    assert "https://cdn/a.mp3" not in text


# ── The hook ────────────────────────────────────────────────────────────────

SHA, ZERO = "1" * 40, "0" * 40


@pytest.fixture
def push(tmp_path):
    """Runs the hook with a stand-in `uv` that logs which database it got."""
    creds, bin_dir, log = tmp_path / "creds", tmp_path / "bin", tmp_path / "log"
    creds.mkdir()
    bin_dir.mkdir()
    for env in ("staging", "production"):
        (creds / f"{env}.env").write_text(f"DB_NAME={env}\n")
    fake_uv = bin_dir / "uv"
    fake_uv.write_text(
        f'#!/bin/sh\necho "$DB_NAME" >> "{log}"\n[ "$DB_NAME" != "$BAD_DB" ]\n')
    fake_uv.chmod(0o755)

    def _push(remote_ref, *, sha=SHA, bad_db="", creds_dir=creds):
        result = subprocess.run(
            [str(REPO / ".githooks/pre-push"), "origin", "url"],
            input=f"refs/heads/x {sha} {remote_ref} {ZERO}\n",
            capture_output=True, text=True, timeout=30,
            env={**os.environ, "PATH": f"{bin_dir}:{os.environ['PATH']}",
                 "PAHLEVANI_CREDS_DIR": str(creds_dir), "BAD_DB": bad_db})
        checked = sorted(log.read_text().split()) if log.exists() else []
        return result.returncode, checked, result.stdout + result.stderr

    return _push


@pytest.mark.parametrize("branch", ["release/staging", "main"])
def test_a_release_push_checks_both_databases(push, branch):
    code, checked, _ = push(f"refs/heads/{branch}")
    assert (code, checked) == (0, ["production", "staging"])


@pytest.mark.parametrize("bad_db", ["staging", "production"])
def test_a_problem_in_either_database_stops_the_push(push, bad_db):
    assert push("refs/heads/release/staging", bad_db=bad_db)[0] != 0


def test_other_branches_and_deletions_are_not_checked(push):
    assert push("refs/heads/feat/x")[:2] == (0, [])
    assert push("refs/heads/release/staging", sha=ZERO)[:2] == (0, [])


def test_without_admin_credentials_the_push_goes_on_with_a_notice(push, tmp_path):
    code, checked, text = push("refs/heads/main", creds_dir=tmp_path / "none")
    assert (code, checked) == (0, [])
    assert "SKIPPED" in text
