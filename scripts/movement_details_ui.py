"""The form for a movement's own details, the same for a new movement and an
existing one. The logic is in movement_details.py; admin.py passes in the data
and what saving does.
"""

from __future__ import annotations

from collections.abc import Callable, Mapping, Sequence
from dataclasses import dataclass
from typing import Any

import streamlit as st
from movement_details import name_problem

_ROUND = "mov_round"  # counts saves: a new number reloads the fields


@dataclass(frozen=True)
class Catalogue:
    names: Mapping[int, str]
    equipment: Sequence[str]
    needs: Mapping[int, Sequence[str]]  # movement id → equipment


def reload_fields() -> None:
    st.session_state[_ROUND] = st.session_state.get(_ROUND, 0) + 1


def render_details(
    movement_id: int | None,
    title_fa: str,
    catalogue: Catalogue,
    save: Callable[[dict[str, Any]], None],
) -> None:
    key = f"mov_{movement_id or 'new'}_{st.session_state.setdefault(_ROUND, 0)}"
    before = catalogue.names.get(movement_id) if movement_id else None
    c_name, c_fa = st.columns(2)
    name = c_name.text_input("Name", value=before or "", key=f"{key}_name")
    new_title_fa = c_fa.text_input("Farsi title", value=title_fa, key=f"{key}_fa")
    equipment = st.multiselect(
        "Equipment", catalogue.equipment, default=catalogue.needs.get(movement_id or 0, ()),
        accept_new_options=True, placeholder="None. Choose, or type a new one", key=f"{key}_equipment",
        help="What this movement needs. The app works out a session's equipment from its movements.")

    problem = name_problem(name, before, catalogue.names.values())
    if problem and name.strip():
        st.warning(problem)
    label = "💾 Save details" if movement_id else "＋ Add movement"
    if st.button(label, type="primary", key=f"{key}_save", disabled=problem is not None):
        save({"id": movement_id, "name": name.strip(), "title_fa": new_title_fa.strip(),
              "equipment": equipment})
