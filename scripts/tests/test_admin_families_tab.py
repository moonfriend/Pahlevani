"""Drives admin.py's Families tab with Streamlit's AppTest, on data in memory."""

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

    saved = st.session_state.setdefault("saved", [])

    class _Client:
        def rpc(self, _name: str, params: dict) -> SimpleNamespace:
            saved.append(params["family"])
            return SimpleNamespace(execute=lambda: SimpleNamespace(data=3))

    rows = [{"id": 3, "name": "Push-up", "main_movement_id": 2, "movement_family_member": [
                {"movement_id": 2, "position": 2}, {"movement_id": 1, "position": 1}]},
            {"id": 4, "name": "Squat", "main_movement_id": 5, "movement_family_member": [
                {"movement_id": 5, "position": 1}]}]
    with patch.multiple(
        admin,
        get_client=_Client,
        bust_cache=lambda: None,
        load_family_rows=lambda: None if st.session_state.get("no_0059") else rows,
        load_movements=lambda: pd.DataFrame([
            {"id": i, "name": n} for i, n in ((1, "Wall push-up"), (2, "Push-up"), (5, "Squat"), (6, "One-arm push-up"))]),
        load_movement_info=lambda: {2: {"video_url": "https://example.com/v.mp4"}},
    ):
        admin.tab_families()


def _open(**state: object) -> AppTest:
    at = AppTest.from_function(_script, default_timeout=30)
    for key, value in state.items():
        at.session_state[key] = value
    at.run()
    assert not at.exception, at.exception
    return at


def _widget(at: AppTest, kind: str, prefix: str, nth: int = 0):
    return [w for w in getattr(at, kind) if (w.key or "").startswith(prefix)][nth]


def _add(at: AppTest) -> AppTest:
    _widget(at, "button", "fam_add_btn_").click().run()
    assert not at.exception, at.exception
    # A fresh page: AppTest keeps old copies of widgets after a rerun.
    keep = ("fam_select", "fam_for", "fam_name", "fam_members", "fam_main", "fam_round")
    return _open(**{key: at.session_state[key] for key in keep})


class FamiliesTab(unittest.TestCase):
    def test_reorder_add_a_new_move_and_save(self) -> None:
        at = _open(fam_goto=3)
        _widget(at, "button", "fam_down_").click().run()  # Wall push-up below Push-up
        _widget(at, "text_input", "fam_add_new_").input("Knee push-up").run()
        at = _add(at)
        at.button(key="fam_save").click().run()
        self.assertFalse(at.exception)
        self.assertEqual(at.session_state["saved"], [{
            "id": 3, "name": "Push-up", "main": 1,
            "members": [{"movement_id": 2}, {"movement_id": 1}, {"name": "Knee push-up"}]}])

    def test_only_moves_without_a_family_can_be_added(self) -> None:
        at = _open(fam_goto=3)
        self.assertEqual(_widget(at, "selectbox", "fam_add_old_").options, ["One-arm push-up"])

    def test_an_existing_name_is_not_created_again(self) -> None:
        at = _open()
        _widget(at, "text_input", "fam_add_new_").input(" wall PUSH-UP ").run()
        self.assertEqual(len(at.warning), 1)
        self.assertTrue(_widget(at, "button", "fam_add_btn_").disabled)

    def test_removing_the_main_move_asks_for_another(self) -> None:
        at = _open(fam_goto=3)
        _widget(at, "selectbox", "fam_add_old_").set_value(6).run()
        at = _add(at)
        _widget(at, "button", "fam_rm_", 1).click().run()
        self.assertTrue(at.button(key="fam_save").disabled)
        _widget(at, "button", "fam_main_").click().run()
        self.assertFalse(at.button(key="fam_save").disabled)

    def test_each_move_says_whether_it_has_a_learning_video(self) -> None:
        captions = [c.value for c in _open(fam_goto=3).caption]
        self.assertLess(captions.index("no learning video yet"), captions.index("🎬 learning video"))

    def test_says_so_when_the_migration_is_missing(self) -> None:
        self.assertIn("0059", _open(no_0059=True).info[0].value)


if __name__ == "__main__":
    unittest.main()
