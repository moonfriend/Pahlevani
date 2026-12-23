"""Drives the details form in admin.py's Movements tab with Streamlit's
AppTest, on data in memory."""

from __future__ import annotations

import unittest

from streamlit.testing.v1 import AppTest


def _script() -> None:
    # Runs inside AppTest's own script context.
    import sys
    from collections.abc import Callable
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

    def typing(widget: Callable) -> Callable:
        def show(self: object, label: str, *args: object, **kwargs: object) -> object:
            value = widget(self, label, *args, **kwargs)
            return typed.get(label, value)
        return show

    generator = st.delta_generator.DeltaGenerator
    with patch.object(generator, "selectbox", typing(generator.selectbox)), \
            patch.object(st, "multiselect", lambda label, *a, _real=st.multiselect, **k: typed.get(
                label, _real(label, *a, **k))), patch.multiple(
        admin,
        get_client=_Client,
        bust_cache=lambda: None,
        load_movements=lambda: movements,
        load_family_rows=lambda: None if st.session_state.get("no_0059") else [
            {"id": 3, "name": "Push-up", "main_movement_id": 2, "movement_family_member": [
                {"movement_id": 2, "position": 2}, {"movement_id": 1, "position": 1}]}],
        load_equipment_rows=lambda: [{"id": 1, "name": "Meel", "movement_equipment": [{"movement_id": 5}]}],
    ):
        if "edit" in st.session_state:
            admin.render_details(st.session_state.edit, "", admin._movement_catalogue(movements), admin._save_movement)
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
        self.assertEqual((saved["id"], saved["name"], saved["family"], saved["equipment"]), (None, "Lunge", None, []))

    def test_family_and_equipment_can_be_new(self) -> None:
        at = _open()
        _field(at, "text_input", "name").input("Lunge").run()
        at.session_state["typed"] = {"Family": "Legs", "Equipment": ["Meel", "Sang"]}
        at.run()
        saved = _save(at)
        self.assertEqual((saved["family"]["id"], saved["family"]["name"]), (None, "Legs"))
        self.assertEqual(saved["equipment"], ["Meel", "Sang"])

    def test_it_joins_a_family_as_the_hardest_unless_placed(self) -> None:
        at = _open()
        _field(at, "text_input", "name").input("Knee push-up").run()
        _field(at, "selectbox", "family").set_value("Push-up").run()
        place = _field(at, "selectbox", "place")
        self.assertEqual(place.options, ["Easiest", "Harder than Wall push-up", "Harder than Push-up"])
        self.assertEqual(place.value, 3)
        place.set_value(2).run()
        self.assertEqual(_save(at)["family"], {"id": 3, "name": "Push-up", "place": 2, "is_main": False})

    def test_a_name_that_exists_is_refused(self) -> None:
        at = _open()
        _field(at, "text_input", "name").input(" squat ").run()
        self.assertEqual(len(at.warning), 1)
        self.assertTrue(_field(at, "button", "save").disabled)


class ExistingMovement(unittest.TestCase):
    def test_saving_without_a_change_changes_nothing(self) -> None:
        self.assertEqual(_save(_open(edit=2)), {
            "id": 2, "name": "Push-up", "title_fa": "", "equipment": [],
            "family": {"id": 3, "name": "Push-up", "place": 2, "is_main": True}})
        self.assertEqual(_save(_open(edit=5))["equipment"], ["Meel"])

    def test_it_can_leave_its_family(self) -> None:
        at = _open(edit=1)
        _field(at, "selectbox", "family").set_value("No family").run()
        self.assertIsNone(_save(at)["family"])

    def test_the_family_can_be_renamed(self) -> None:
        at = _open(edit=1)
        _field(at, "text_input", "rename").input("Shena").run()
        self.assertEqual(_save(at)["family"]["name"], "Shena")


class WithoutTheMigration(unittest.TestCase):
    def test_the_tab_says_so_and_still_opens(self) -> None:
        self.assertIn("0059", _open(no_0059=True).info[0].value)


if __name__ == "__main__":
    unittest.main()
