"""Drives admin.py's Ladders tab and the ladder parts of its session builder
with Streamlit's AppTest. Data comes from memory: no network, no credentials.
"""

from __future__ import annotations

import unittest

from streamlit.testing.v1 import AppTest


def _script() -> None:
    # Runs inside AppTest's own script context.
    import sys
    from pathlib import Path
    from types import SimpleNamespace
    from unittest.mock import patch

    import pandas as pd
    import streamlit as st

    sys.path.insert(0, str(Path.cwd() / "scripts"))
    import admin

    level = {"id": 3, "position": 1, "movement_id": 1, "standards": [[30, 30], [50, 50, 50]],
             "growth_percent": 12, "regress_below_percent": 80, "regress_below_set_percent": 70}
    saved = st.session_state.setdefault("saved", [])

    class _Call:
        """Accepts any chain of calls and records what is written."""

        def __init__(self, name: str) -> None:
            self.name = name

        def __getattr__(self, op: str):
            def call(*args: object) -> _Call:
                if op in ("insert", "update"):
                    saved.append((self.name, args[0]))
                if op == "delete":
                    self.deleting = True
                if op == "in_" and getattr(self, "deleting", False):
                    saved.append((f"{self.name}:delete", args[1]))
                return self
            return call

        def execute(self):
            data = {"save_progression": 7, "session_assignments": [{"trainee_user_id": "sheyda"}]}
            return type("Resp", (), {"data": data.get(self.name, [{"id": 4}])})()

    class _Client:
        def table(self, name: str) -> _Call:
            return _Call(name)

        def rpc(self, name: str, params: dict) -> _Call:
            saved.append((name, params))
            return _Call(name)

    fakes = SimpleNamespace()
    fakes.get_client = lambda: _Client()
    fakes.bust_cache = lambda: None
    fakes.load_equipment_rows = lambda: None
    fakes.load_ladder_rows = lambda: [
        {"id": 7, "name": "First push-up", "goal": "full push-up", "progression_level": [level]}]
    fakes.points_at_movements = lambda: not st.session_state.get("no_0057")
    fakes.load_movements = lambda: pd.DataFrame([{"id": 1, "name": "Wall push-up", "type_id": 1}])
    fakes.load_movement_info = lambda: {1: {"video_url": "https://example.com/v.mp4"}}
    fakes.load_movement_audio_tracks = lambda: pd.DataFrame(
        [{"id": 1, "movement_type_id": 1, "morshed_id": 1, "repetitions_default": 1, "duration_seconds": 2}])
    fakes.load_morsheds = lambda: pd.DataFrame([{"id": 1, "is_default": True}])
    fakes.load_profiles = lambda: [
        {"id": "sheyda", "username": "sheyda", "email": "s@example.com"},
        {"id": "omid", "username": "omid", "email": "o@example.com"}]
    fakes.load_sessions = lambda: pd.DataFrame([{"id": 4, "title": "Sheyda", "title_fa": None, "difficulty": 1,
         "is_public": st.session_state.get("public", False)}])
    fakes.load_items = lambda: pd.DataFrame([
        {"id": 90 + p, "training_session_id": 4, "position": p, "movement_id": 1, "reps_to_do": 30,
         "is_tracked": False, "kind": "learn" if p == 0 else "exercise",
         "progression_id": None if p == 0 else 7} for p in range(4)])
    # Put back afterwards: other test files use the same admin module.
    with patch.multiple(admin, **vars(fakes)):
        {"ladders": admin.tab_ladders, "sessions": admin.tab_sessions}[st.session_state.tab]()

def _open(tab: str, **state: object) -> AppTest:
    at = AppTest.from_function(_script, default_timeout=30)
    at.session_state["tab"] = tab
    for key, value in state.items():
        at.session_state[key] = value
    return at.run()


def _field(at: AppTest, prefix: str):
    return next(w for w in at.text_input if w.key.startswith(prefix))


class LaddersTab(unittest.TestCase):
    def test_saves_an_edited_level_under_its_own_id(self) -> None:
        at = _open("ladders")
        at.selectbox(key="lad_select").set_value(7).run()
        _field(at, "lad_std_").input("20-20, 50-50-50").run()
        at.button(key="lad_save").click().run()
        self.assertFalse(at.exception)
        name, params = at.session_state["saved"][0]
        self.assertEqual(name, "save_progression")
        self.assertEqual(params["ladder"]["id"], 7)
        level = params["ladder"]["levels"][0]
        self.assertEqual((level["id"], level["standards"]), (3, [[20, 20], [50, 50, 50]]))

    def test_cannot_save_what_a_session_has_no_sets_for(self) -> None:
        at = _open("ladders")
        at.selectbox(key="lad_select").set_value(7).run()
        _field(at, "lad_std_").input("30-30, 40-40-40-40").run()
        self.assertIn("Sheyda", at.warning[0].value)
        self.assertTrue(at.button(key="lad_save").disabled)

    def test_unreadable_standards_block_saving(self) -> None:
        at = _open("ladders")
        at.selectbox(key="lad_select").set_value(7).run()
        _field(at, "lad_std_").input("thirty").run()
        self.assertEqual(len(at.error), 1)
        self.assertTrue(at.button(key="lad_save").disabled)

    def test_says_so_when_the_migration_is_missing(self) -> None:
        at = _open("ladders", no_0057=True)
        self.assertFalse(at.exception)
        self.assertIn("0057", at.info[0].value)


def _edit(**state: object) -> AppTest:
    at = _open("sessions", **state)
    at.radio(key="sb_mode_radio").set_value("Edit existing session").run()
    at.selectbox(key="sb_sess_select").set_value("Sheyda  (id 4)").run()
    assert not at.exception, at.exception
    return at


def _save(at: AppTest) -> list:
    at.button(key="sb_save").click().run()
    assert not at.exception, at.exception
    return at.session_state["saved"]


def _is_public(saved: list) -> bool:
    return next(row for name, row in saved if name == "training_session")["is_public"]


class SessionBuilder(unittest.TestCase):
    def test_moving_an_item_keeps_every_item_and_its_id(self) -> None:
        at = _edit()
        at.button(key="down_90").click().run()
        saved = next(params for name, params in _save(at) if name == "save_session_items")
        self.assertEqual(saved["session"], 4)
        self.assertEqual([(i["id"], i["kind"], i["progression_id"]) for i in saved["items"]],
                         [(91, "exercise", 7), (90, "learn", None), (92, "exercise", 7), (93, "exercise", 7)])

    def test_a_ladder_session_can_be_for_everybody(self) -> None:
        self.assertTrue(_is_public(_save(_edit(public=True))))

    def test_a_personal_session_stays_personal_and_its_people_can_change(self) -> None:
        at = _edit()
        people = at.multiselect(key="sb_people_4")
        self.assertEqual(people.value, ["sheyda"])
        people.set_value(["omid"]).run()
        saved = _save(at)
        self.assertFalse(_is_public(saved))
        self.assertIn(("session_assignments", [{"session_id": 4, "trainee_user_id": "omid"}]), saved)
        self.assertIn(("session_assignments:delete", ["sheyda"]), saved)

    def test_opening_a_personal_session_to_everybody_keeps_its_assignments(self) -> None:
        at = _edit()
        at.radio(key="sb_who_4").set_value("Everybody").run()
        saved = _save(at)
        self.assertTrue(_is_public(saved))
        self.assertFalse([name for name, _ in saved if name.startswith("session_assignments")])


if __name__ == "__main__":
    unittest.main()
