"""The form for a movement's own details, the same for a new movement and an
existing one. The logic is in movement_details.py; admin.py passes in the data
and what saving does.
"""

from __future__ import annotations

from collections.abc import Callable, Mapping, Sequence
from dataclasses import dataclass
from typing import Any

import streamlit as st
from movement_details import Family, family_of, name_problem, places, same_name

_NO_FAMILY = "No family"
_ROUND = "mov_round"  # counts saves: a new number reloads the fields


@dataclass(frozen=True)
class Catalogue:
    names: Mapping[int, str]
    families: Sequence[Family]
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
    family = _family_fields(movement_id, catalogue, key)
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
              "family": family, "equipment": equipment})


def _family_fields(movement_id: int | None, catalogue: Catalogue, key: str) -> dict[str, Any] | None:
    current = family_of(movement_id, catalogue.families)
    # An own choice for none: a selectbox that starts filled can't be emptied.
    options = [_NO_FAMILY, *(f.name for f in catalogue.families)]
    c_family, c_place = st.columns(2)
    typed = c_family.selectbox(
        "Family", options, index=options.index(current.name) if current else 0,
        accept_new_options=True, key=f"{key}_family",
        help="Choose one, or type a new name. A family is the easier and harder versions of one move. The Library shows a family as one card.")
    if not typed or not typed.strip() or typed == _NO_FAMILY:
        return None
    family = next((f for f in catalogue.families if same_name(f.name, typed)), None)
    if family is None:
        c_place.caption(f"New family “{typed.strip()}”, with this as its main move.")
        return {"id": None, "name": typed.strip(), "place": 1, "is_main": True}

    is_member = current is not None and current.id == family.id
    options_of_place = places(family, movement_id, catalogue.names)
    place = c_place.selectbox(
        "Difficulty", list(options_of_place), format_func=lambda p: options_of_place[p],
        index=(family.movement_ids.index(movement_id) if is_member else len(options_of_place) - 1),
        key=f"{key}_place_{family.id}")
    was_main = is_member and family.main_movement_id == movement_id
    c_main, c_rename = st.columns(2, vertical_alignment="center")
    is_main = c_main.checkbox(
        "Main move ⭐", value=was_main, disabled=was_main, key=f"{key}_main_{family.id}",
        help="Its picture and name stand for the family in the Library. To change it, open another "
             "version and tick this there.")
    new_name = family.name
    if is_member:
        with c_rename.popover("Rename the family"):
            new_name = st.text_input("Family name", value=family.name, key=f"{key}_rename_{family.id}")
    return {"id": family.id, "name": new_name.strip() or family.name, "place": place, "is_main": is_main}
