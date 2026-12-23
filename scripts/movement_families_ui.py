"""The Families tab's form. The logic is in movement_families.py; admin.py
passes in the data and what saving and deleting do.
"""

from __future__ import annotations

from collections.abc import Callable, Mapping
from typing import Any

import streamlit as st
from movement_families import (
    Family,
    Member,
    family_payload,
    family_problems,
    free_movements,
    new_name_problem,
)

_FOR = "fam_for"          # which family the form shows (id, or None for a new one)
_MEMBERS = "fam_members"  # list[Member], easiest first
_MAIN = "fam_main"        # uid of the main move
_ROUND = "fam_round"      # counts additions: a new number gives empty fields
_GOTO = "fam_goto"        # family to show next, set after a save or delete


def show_next(family_id: int | None) -> None:
    st.session_state[_GOTO] = family_id


def render_families(
    families: Mapping[int, Family],
    names: Mapping[int, str],
    with_learning_video: frozenset[int],
    save: Callable[[dict[str, Any]], None],
    delete: Callable[[int], None],
) -> None:
    # Applied before the selectbox exists.
    if _GOTO in st.session_state:
        st.session_state["fam_select"] = st.session_state.pop(_GOTO)
        st.session_state.pop(_FOR, None)
    chosen = st.selectbox("Family", [None, *families], key="fam_select",
                          format_func=lambda i: "➕ New family" if i is None else families[i].name)
    if _FOR not in st.session_state or st.session_state[_FOR] != chosen:
        _load(families.get(chosen), names)

    name = st.text_input("Name", key="fam_name", placeholder="Push-up")
    st.markdown("**Moves, easiest first**")
    members: list[Member] = st.session_state[_MEMBERS]
    for i, member in enumerate(members):
        _render_member(i, member, len(members), with_learning_video)
    _render_add(families, names, chosen, members)

    main_uid = st.session_state[_MAIN]
    problems = family_problems(name, members, main_uid)
    for problem in problems:
        st.caption(f"⚠️ {problem}")
    if st.button("💾 Save family", type="primary", key="fam_save", disabled=bool(problems)):
        save(family_payload(chosen, name, members, main_uid))

    if chosen is not None:
        st.divider()
        sure = st.checkbox(f"Delete the family “{families[chosen].name}”. Its movements stay.",
                           key=f"fam_delete_confirm_{chosen}")
        if st.button("🗑️ Delete family", key="fam_delete", disabled=not sure):
            delete(chosen)


def _load(family: Family | None, names: Mapping[int, str]) -> None:
    members = [Member(m, names[m]) for m in family.movement_ids] if family else []
    st.session_state[_FOR] = family.id if family else None
    st.session_state["fam_name"] = family.name if family else ""
    st.session_state[_MEMBERS] = members
    st.session_state[_MAIN] = next(
        (m.uid for m in members if family and m.movement_id == family.main_movement_id), None)
    st.session_state.setdefault(_ROUND, 0)


def _render_member(i: int, member: Member, count: int, with_learning_video: frozenset[int]) -> None:
    c_name, c_video, c_main, c_up, c_down, c_remove = st.columns(
        [4, 2.4, 0.6, 0.5, 0.5, 0.5], vertical_alignment="center")
    is_main = st.session_state[_MAIN] == member.uid
    c_name.markdown(f"**{i + 1}.** {member.name}" + (" · main move" if is_main else "")
                    + (" · new" if member.movement_id is None else ""))
    c_video.caption("🎬 learning video" if member.movement_id in with_learning_video else "no learning video yet")
    # Callbacks run before the page is drawn again, so the list never changes
    # halfway through it.
    c_main.button("⭐" if is_main else "☆", key=f"fam_main_{member.uid}", help="Main move",
                  on_click=_choose_main, args=(member.uid,))
    c_up.button("↑", key=f"fam_up_{member.uid}", disabled=i == 0, on_click=_move, args=(i, i - 1))
    c_down.button("↓", key=f"fam_down_{member.uid}", disabled=i == count - 1, on_click=_move, args=(i, i + 1))
    c_remove.button("✕", key=f"fam_rm_{member.uid}", on_click=_remove, args=(member.uid,))


def _choose_main(uid: str) -> None:
    st.session_state[_MAIN] = uid


def _move(at: int, to: int) -> None:
    members = list(st.session_state[_MEMBERS])
    members[at], members[to] = members[to], members[at]
    st.session_state[_MEMBERS] = members


def _remove(uid: str) -> None:
    st.session_state[_MEMBERS] = [m for m in st.session_state[_MEMBERS] if m.uid != uid]


def _render_add(families: Mapping[int, Family], names: Mapping[int, str], chosen: int | None,
                members: list[Member]) -> None:
    key = st.session_state[_ROUND]
    with st.container(border=True):
        c_old, c_new, c_add = st.columns([3, 3, 1], vertical_alignment="bottom")
        existing = c_old.selectbox("Add a movement", free_movements(names, families.values(), chosen, members),
                                   index=None, format_func=lambda m: names[m], placeholder="Search by name…",
                                   key=f"fam_add_old_{key}")
        new_name = c_new.text_input("or a new one", key=f"fam_add_new_{key}", placeholder="Wall push-up",
                                    disabled=existing is not None)
        problem = None
        if existing is not None:
            member = Member(existing, names[existing])
        else:
            member = Member(None, new_name.strip())
            problem = new_name_problem(new_name, [*names.values(), *(m.name for m in members)])
        if problem:
            st.warning(problem)
        if c_add.button("＋ Add", key=f"fam_add_btn_{key}", use_container_width=True,
                        disabled=not member.name or problem is not None):
            st.session_state[_MEMBERS] = [*members, member]
            st.session_state[_ROUND] += 1
            st.rerun()
