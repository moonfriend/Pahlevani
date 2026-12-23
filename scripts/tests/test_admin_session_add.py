"""Drives the session builder's item list and "Add to session" form in
admin.py with Streamlit's AppTest. Data comes from memory.
"""

from __future__ import annotations

import unittest

from streamlit.testing.v1 import AppTest


def _script() -> None:
    # Runs inside AppTest's own script context.
    import sys
    from pathlib import Path
    from unittest.mock import patch

    import pandas as pd
    import streamlit as st

    sys.path.insert(0, str(Path.cwd() / "scripts"))
    import admin

    ladder = {"id": 7, "name": "First push-up", "goal": "g", "progression_level": [
        {"id": 3, "position": 1, "exercise_id": 1, "standards": [[30, 30], [50, 50, 50]],
         "growth_percent": 12, "regress_below_percent": 80, "regress_below_set_percent": 70}]}
    exercises = pd.DataFrame([
        {"id": 1, "name": "Wall push-up", "title_fa": None, "movement_id": 1, "type_id": 1, "repetitions": 1},
        {"id": 2, "name": "Warm-up", "title_fa": None, "movement_id": 2, "type_id": 1, "repetitions": 1}])
    with patch.multiple(
        admin,
        load_ladder_rows=lambda: None if st.session_state.get("no_0055") else [ladder],
        load_exercises=lambda: exercises,
        load_movement_info=lambda: {1: {"video_url": "https://example.com/v.mp4"}},
        load_movement_audio_tracks=lambda: pd.DataFrame(
            [{"id": 1, "movement_type_id": 1, "morshed_id": 1, "repetitions_default": 12, "duration_seconds": 24}]),
        load_morsheds=lambda: pd.DataFrame([{"id": 1, "is_default": True}]),
        load_sessions=pd.DataFrame,
        load_items=pd.DataFrame,
        load_profiles=list,
    ):
        admin.tab_sessions()


def _open(**state: object) -> AppTest:
    at = AppTest.from_function(_script, default_timeout=30)
    for key, value in state.items():
        at.session_state[key] = value
    return at.run()


def _widget(at: AppTest, kind: str, prefix: str):
    return next(w for w in getattr(at, kind) if (w.key or "").startswith(prefix))


def _add(at: AppTest, kind: str, choice: int, after: str | None = None) -> AppTest:
    at.radio(key="sb_add_kind").set_value(kind).run()
    _widget(at, "selectbox", "sb_add_choice").set_value(choice).run()
    if after:
        _widget(at, "selectbox", "sb_add_place").set_value(after).run()
    _widget(at, "button", "sb_add_btn").click().run()
    assert not at.exception, at.exception
    # A fresh page: AppTest keeps old copies of widgets after a rerun.
    return _open(sb_items=at.session_state["sb_items"], sb_meta=at.session_state["sb_meta"])


def _rows(at: AppTest) -> list[str]:
    return [m.value for m in at.markdown if m.value[:3] in {f"**{n}" for n in range(1, 10)}]


class AddToSession(unittest.TestCase):
    def test_only_the_chosen_kinds_fields_show(self) -> None:
        at = _open()
        self.assertEqual(len([s for s in at.selectbox if (s.key or "").startswith("sb_add_choice")]), 1)
        self.assertTrue(_widget(at, "button", "sb_add_btn").disabled)
        at.radio(key="sb_add_kind").set_value("Learn video").run()
        self.assertEqual(_widget(at, "selectbox", "sb_add_choice").options, ["Wall push-up"])  # has a video

    def test_exercise_reps_start_at_the_recordings(self) -> None:
        at = _open()
        at = _add(at, "Exercise", 2)
        self.assertFalse(at.exception)
        item = at.session_state["sb_items"][0]
        self.assertEqual((item["exercise_id"], item["reps_to_do"]), (2, 12))

    def test_ladder_sets_come_together_and_others_go_between(self) -> None:
        at = _open()
        at = _add(at, "Ladder", 7)
        first = at.session_state["sb_items"][0]["uid"]
        at = _add(at, "Exercise", 2, after=first)
        self.assertEqual([i["progression_id"] for i in at.session_state["sb_items"]], [7, None, 7, 7])
        self.assertIn("set 2", _rows(at)[2])
        at.radio(key="sb_add_kind").set_value("Ladder").run()
        _widget(at, "selectbox", "sb_add_choice").set_value(7).run()
        self.assertTrue(_widget(at, "button", "sb_add_btn").disabled)  # it has them all

    def test_rows_move_and_go_and_keep_their_edited_reps(self) -> None:
        at = _open()
        at = _add(at, "Exercise", 2)
        at = _add(at, "Learn video", 1)
        _widget(at, "number_input", "reps_").set_value(25).run()
        uid = at.session_state["sb_items"][0]["uid"]
        self.assertTrue(at.button(key=f"up_{uid}").disabled)
        at.button(key=f"down_{uid}").click().run()
        self.assertFalse(at.exception)
        self.assertEqual([i["kind"] for i in at.session_state["sb_items"]], ["learn", "exercise"])
        self.assertEqual(at.session_state["sb_items"][1]["reps_to_do"], 25)
        at.button(key=f"rm_{uid}").click().run()
        self.assertEqual([i["kind"] for i in at.session_state["sb_items"]], ["learn"])

    def test_tracking_is_set_on_the_row(self) -> None:
        at = _open()
        at = _add(at, "Exercise", 2)
        _widget(at, "checkbox", "tracked_").check().run()
        self.assertTrue(at.session_state["sb_items"][0]["is_tracked"])

    def test_without_the_migration_only_exercises_are_offered(self) -> None:
        at = _open(no_0055=True)
        self.assertEqual(at.radio(key="sb_add_kind").options, ["Exercise"])


if __name__ == "__main__":
    unittest.main()
