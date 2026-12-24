"""Drives the details form in admin.py's Movements tab with Streamlit's
AppTest, on data in memory."""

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
            saved.append(params["details"])
            return SimpleNamespace(execute=lambda: None)

    movements = pd.DataFrame([{"id": i, "name": n, "title_fa": None}
                              for i, n in ((1, "Wall push-up"), (2, "Push-up"), (5, "Squat"))])
    # AppTest can't type an option that isn't in the list.
    typed = st.session_state.get("typed", {})
    with patch.object(st, "multiselect", lambda label, *a, _real=st.multiselect, **k: typed.get(
                label, _real(label, *a, **k))), patch.multiple(
        admin,
        get_client=_Client,
        bust_cache=lambda: None,
        load_movements=lambda: movements,
        load_equipment_rows=lambda: None if st.session_state.get("no_0059") else [{"id": 1, "name": "Meel", "movement_equipment": [{"movement_id": 5}]}],
    ):
        if "edit" in st.session_state:
            admin.render_details(st.session_state.edit, "", admin._movement_catalogue(movements, admin.load_equipment_rows()), admin._save_movement)
        else:
            admin.tab_movements()


def _open(**state: object) -> AppTest:
    at = AppTest.from_function(_script, default_timeout=30)
    for key, value in state.items():
        at.session_state[key] = value
    at.run()
    assert not at.exception, at.exception
    return at


def _field(at: AppTest, kind: str, name: str):
    return next(w for w in getattr(at, kind) if name in (w.key or "").split("_"))


def _save(at: AppTest) -> dict:
    _field(at, "button", "save").click().run()
    assert not at.exception, at.exception
    return at.session_state["saved"][0]


class NewMovement(unittest.TestCase):
    def test_a_name_is_enough(self) -> None:
        at = _open()
        self.assertTrue(_field(at, "button", "save").disabled)
        _field(at, "text_input", "name").input("Lunge").run()
        saved = _save(at)
        self.assertEqual((saved["id"], saved["name"], saved["equipment"]), (None, "Lunge", []))

    def test_equipment_can_be_new(self) -> None:
        at = _open()
        _field(at, "text_input", "name").input("Lunge").run()
        at.session_state["typed"] = {"Equipment": ["Meel", "Sang"]}
        at.run()
        self.assertEqual(_save(at)["equipment"], ["Meel", "Sang"])

    def test_a_name_that_exists_is_refused(self) -> None:
        at = _open()
        _field(at, "text_input", "name").input(" squat ").run()
        self.assertEqual(len(at.warning), 1)
        self.assertTrue(_field(at, "button", "save").disabled)


class ExistingMovement(unittest.TestCase):
    def test_saving_without_a_change_changes_nothing(self) -> None:
        self.assertEqual(_save(_open(edit=2)), {
            "id": 2, "name": "Push-up", "title_fa": "", "equipment": []})
        self.assertEqual(_save(_open(edit=5))["equipment"], ["Meel"])


class WithoutTheMigration(unittest.TestCase):
    def test_the_tab_says_so_and_still_opens(self) -> None:
        self.assertIn("0059", _open(no_0059=True).info[0].value)


if __name__ == "__main__":
    unittest.main()
