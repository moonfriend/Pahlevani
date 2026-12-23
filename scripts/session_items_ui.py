"""The session builder's item list and its one "Add to session" form.

A new kind of item (a pause, say) is one more entry in [_KINDS], not another
form. The logic is in session_items.py.
"""

from __future__ import annotations

from collections.abc import Callable, Mapping
from dataclasses import dataclass

import streamlit as st
from progression_admin import KIND_LEARN, Ladder, set_numbers
from session_items import (
    AT_START,
    Item,
    insert_items,
    missing_ladder_sets,
    move_item,
    new_exercise,
    new_learn,
    remove_item,
)

_ADD_ROUND = "sb_add_round"  # counts additions: a new number gives empty fields


@dataclass(frozen=True)
class Catalog:
    """What can be put into a session."""

    exercises: Mapping[int, str]        # id → label
    names: Mapping[int, str]            # id → name
    default_reps: Callable[[int], int]  # the recording's reps
    learnable: frozenset[int]           # exercises with a learning video
    ladders: Mapping[int, Ladder] | None  # None: migration 0055 is missing


# ── The list ──────────────────────────────────────────────────────────────────

def render_items(items_key: str, session_key: str, catalog: Catalog) -> None:
    items: list[Item] = st.session_state[items_key]
    if not items:
        st.info("Nothing in this session yet. Add the first item below.")
    texts = _row_texts(items, catalog)
    for i, (item, text) in enumerate(zip(items, texts, strict=True)):
        uid = item["uid"]
        c_name, c_reps, c_more, c_up, c_down, c_remove = st.columns(
            [5, 1.6, 0.7, 0.5, 0.5, 0.5], vertical_alignment="center")
        c_name.markdown(f"**{i + 1}.** {text}")
        if item.get("kind") == KIND_LEARN:
            c_reps.caption("until learnt")
        elif item.get("progression_id"):
            c_reps.caption("reps from the ladder")
        else:
            item["reps_to_do"] = c_reps.number_input(
                "Reps", 1, 999, item["reps_to_do"], key=f"reps_{session_key}_{uid}",
                label_visibility="collapsed")
            with c_more.popover("⋯", help="More options"):
                item["is_tracked"] = st.checkbox(
                    "Track in history", bool(item.get("is_tracked")), key=f"tracked_{session_key}_{uid}")
        # Callbacks run before the page is drawn again, so the list never
        # changes halfway through it.
        c_up.button("↑", key=f"up_{uid}", disabled=i == 0, on_click=_change,
                    args=(items_key, move_item, uid, -1))
        c_down.button("↓", key=f"down_{uid}", disabled=i == len(items) - 1, on_click=_change,
                      args=(items_key, move_item, uid, 1))
        c_remove.button("✕", key=f"rm_{uid}", on_click=_change, args=(items_key, remove_item, uid))


def _change(items_key: str, change: Callable[..., list[Item]], *args: object) -> None:
    st.session_state[items_key] = change(st.session_state[items_key], *args)


def _row_texts(items: list[Item], catalog: Catalog) -> list[str]:
    texts = []
    for item, set_number in zip(items, set_numbers(items), strict=True):
        name = catalog.names.get(item["exercise_id"], f"exercise {item['exercise_id']}")
        ladder = (catalog.ladders or {}).get(item.get("progression_id") or 0)
        if item.get("kind") == KIND_LEARN:
            texts.append(f"🎓 Learn: {name}")
        elif set_number:
            texts.append(f"🪜 {ladder.name if ladder else 'Deleted ladder'} · set {set_number}")
        else:
            texts.append(name + (" · tracked" if item.get("is_tracked") else ""))
    return texts


# ── Add to session ────────────────────────────────────────────────────────────

def render_add_form(items_key: str, catalog: Catalog) -> None:
    items: list[Item] = st.session_state[items_key]
    # New keys after each addition empty the fields; the kind stays chosen.
    key = str(st.session_state.setdefault(_ADD_ROUND, 0))
    with st.container(border=True):
        kinds = _KINDS if catalog.ladders is not None else _KINDS[:1]
        label = st.radio("**Add to session**", [k.label for k in kinds], horizontal=True, key="sb_add_kind")
        kind = next(k for k in kinds if k.label == label)
        st.caption(kind.hint)
        new = kind.fields(catalog, items, f"{kind.label}_{key}")
        c_place, c_add = st.columns([5, 1], vertical_alignment="bottom")
        after = _place_field(c_place, items, catalog, key)
        # Not a callback: its arguments would be the values from before an
        # edit that arrives together with the click.
        if c_add.button("＋ Add", key=f"sb_add_btn_{key}", type="primary", disabled=not new,
                        use_container_width=True):
            st.session_state[items_key] = insert_items(items, new, after)
            st.session_state[_ADD_ROUND] += 1
            st.rerun()
    if catalog.ladders is None:
        st.caption("Learn videos and ladders need migration 0055 on this database.")


def _place_field(column: st.delta_generator.DeltaGenerator, items: list[Item], catalog: Catalog,
                 key: str) -> str | None:
    places: dict[str | None, str] = {None: "At the end"}
    if items:
        places[AT_START] = "At the start"
        texts = _row_texts(items, catalog)
        places |= {item["uid"]: f"After {i}. {text}"
                   for i, (item, text) in enumerate(zip(items[:-1], texts, strict=False), start=1)}
    return column.selectbox("Place", list(places), format_func=lambda p: places[p],
                            key=f"sb_add_place_{key}_{len(items)}")


def _exercise_fields(catalog: Catalog, _items: list[Item], key: str) -> list[Item]:
    c_choice, c_reps = st.columns([5, 1])
    chosen = c_choice.selectbox("Exercise", list(catalog.exercises), index=None,
                                format_func=lambda e: catalog.exercises[e],
                                placeholder="Search by name…", key=f"sb_add_choice_{key}")
    if chosen is None:
        c_reps.number_input("Reps", value=None, disabled=True, key=f"sb_add_reps_{key}")
        return []
    reps = c_reps.number_input("Reps", 1, 999, catalog.default_reps(chosen), key=f"sb_add_reps_{key}_{chosen}")
    return [new_exercise(chosen, reps)]


def _learn_fields(catalog: Catalog, _items: list[Item], key: str) -> list[Item]:
    options = [e for e in catalog.exercises if e in catalog.learnable]
    chosen = st.selectbox("Move with a learning video", options, index=None,
                          format_func=lambda e: catalog.exercises[e],
                          placeholder="Search by name…", key=f"sb_add_choice_{key}")
    return [] if chosen is None else [new_learn(chosen)]


def _ladder_fields(catalog: Catalog, items: list[Item], key: str) -> list[Item]:
    ladders = catalog.ladders or {}
    if not ladders:
        st.info("There are no ladders yet. Make one in the Ladders tab.")
        return []
    chosen = st.selectbox("Ladder", list(ladders), index=None,
                          format_func=lambda i: f"{ladders[i].name} → {ladders[i].goal}",
                          placeholder="Search by name…", key=f"sb_add_choice_{key}")
    if chosen is None:
        return []
    missing = missing_ladder_sets(ladders[chosen], items)
    st.caption(f"Adds {len(missing)} set(s)." if missing else "This session already has all its sets.")
    return missing


@dataclass(frozen=True)
class _Kind:
    label: str
    hint: str
    fields: Callable[[Catalog, list[Item], str], list[Item]]  # draws them, returns what to add


_KINDS = (
    _Kind("Exercise", "A move with a fixed number of reps.", _exercise_fields),
    _Kind("Learn video", "Plays the learning video in the player until the student has learnt the move.",
          _learn_fields),
    _Kind("Ladder", "Sets that adapt to the student. All its sets are added at once: move other items in "
                    "between. The app hides sets that aren't due yet.", _ladder_fields),
)
