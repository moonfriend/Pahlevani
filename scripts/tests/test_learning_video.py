import json
import shutil
import subprocess
import tempfile
import unittest
from datetime import datetime
from pathlib import Path

from learning_video import encode_learning_video, learning_video_key
from streamlit.testing.v1 import AppTest


@unittest.skipUnless(shutil.which("ffmpeg"), "needs ffmpeg")
class Encode(unittest.TestCase):
    def _streams(self, *source_args: str) -> dict[str, dict]:
        with tempfile.TemporaryDirectory() as folder:
            source, target = f"{folder}/in.mkv", f"{folder}/out.mp4"
            subprocess.run(["ffmpeg", "-y", *source_args, "-t", "0.4", source], capture_output=True, check=True)
            encode_learning_video(source, target)
            probe = subprocess.run(["ffprobe", "-v", "error", "-of", "json", "-show_streams", target],
                                   capture_output=True, check=True)
        return {s["codec_type"]: s for s in json.loads(probe.stdout)["streams"]}

    def test_keeps_the_sound_and_plays_everywhere(self) -> None:
        # 10-bit like an iPhone's, which many phones can't play back as h264.
        streams = self._streams("-f", "lavfi", "-i", "testsrc=s=1920x1080:r=10", "-f", "lavfi", "-i", "sine",
                                "-pix_fmt", "yuv420p10le")
        self.assertEqual(streams["audio"]["codec_name"], "aac")
        self.assertEqual((streams["video"]["codec_name"], streams["video"]["pix_fmt"]), ("h264", "yuv420p"))
        self.assertEqual((streams["video"]["width"], streams["video"]["height"]), (1280, 720))

    def test_a_small_silent_clip_is_not_enlarged(self) -> None:
        streams = self._streams("-f", "lavfi", "-i", "testsrc=s=640x360:r=10")
        self.assertEqual(streams["video"]["height"], 360)
        self.assertNotIn("audio", streams)

    def test_a_broken_file_says_so(self) -> None:
        with tempfile.TemporaryDirectory() as folder:
            broken = Path(folder) / "in.mp4"
            broken.write_bytes(b"not a video")
            with self.assertRaisesRegex(ValueError, "can't be converted"):
                encode_learning_video(str(broken), f"{folder}/out.mp4")


def _script() -> None:
    # Runs inside AppTest's own script context.
    import io
    import sys
    from pathlib import Path
    from types import SimpleNamespace
    from unittest.mock import patch

    import pandas as pd
    import streamlit as st

    sys.path.insert(0, str(Path.cwd() / "scripts"))
    import admin

    calls = st.session_state.setdefault("calls", [])

    class _Client:
        def table(self, name: str) -> SimpleNamespace:
            return SimpleNamespace(upsert=lambda row, on_conflict: SimpleNamespace(
                execute=lambda: calls.append((name, row))))

    def encode(source: str, _target: str) -> None:
        if Path(source).read_bytes() == b"broken":
            raise ValueError("This video can't be converted: reason")

    clip = io.BytesIO(st.session_state.clip)
    clip.name = "clip.mov"
    with patch.multiple(admin, get_client=_Client, bust_cache=lambda: None, encode_learning_video=encode,
                        upload_asset_to_r2=lambda _path, key, _mime: f"https://media.example/{key}",
                        load_movement_info=lambda: {4: {"video_url": "https://media.example/old.mp4"}}), \
            patch.object(st, "file_uploader", lambda *_a, **_k: clip):
        admin._render_learning_video_section(4, pd.Series({"id": 4, "name": "Wall push-up"}))


class Section(unittest.TestCase):
    def _click(self, key: str, clip: bytes = b"video") -> AppTest:
        at = AppTest.from_function(_script, default_timeout=30)
        at.session_state["clip"] = clip
        at.run()
        at.button(key=key).click().run()
        self.assertFalse(at.exception)
        return at

    def test_an_upload_becomes_this_movements_learning_video_only(self) -> None:
        [(table, row)] = self._click("learn_vid_btn_4").session_state["calls"]
        self.assertEqual((table, set(row), row["movement_id"]), ("movement_info", {"movement_id", "video_url"}, 4))
        self.assertRegex(row["video_url"], r"/video/learning/4-wall_pushup-\d{14}\.mp4$")

    def test_a_clip_that_fails_changes_nothing(self) -> None:
        at = self._click("learn_vid_btn_4", clip=b"broken")
        self.assertEqual(at.session_state["calls"], [])
        self.assertIn("can't be converted", at.error[0].value)

    def test_it_can_be_removed(self) -> None:
        at = self._click("learn_vid_rm_4")
        self.assertEqual(at.session_state["calls"], [("movement_info", {"movement_id": 4, "video_url": None})])


class Key(unittest.TestCase):
    def test_a_replacement_gets_a_new_address(self) -> None:
        self.assertNotEqual(learning_video_key(4, "shena", datetime(2026, 1, 1, 1, 1, 1)),
                            learning_video_key(4, "shena", datetime(2026, 1, 1, 1, 1, 2)))


if __name__ == "__main__":
    unittest.main()
