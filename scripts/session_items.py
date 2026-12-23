"""A session's list of items in admin.py's session builder: new items of each
kind, and their order. No Streamlit here, so it can be unit-tested; the UI is
session_items_ui.py.

An item is the builder's dict: movement_id, reps_to_do, is_tracked, kind,
progression_id, a uid that stays with it while the list is edited, and, once
saved, its database id.
"""

from __future__ import annotations

import math
import uuid
from collections import Counter
from collections.abc import Iterable, Mapping
from typing import Any

from movement_families import Family
from progression_admin import KIND_EXERCISE, KIND_LEARN, Ladder

Item = dict[str, Any]

AT_START = "start"


def movement_labels(rows: Iterable[Mapping[str, Any]], families: Iterable[Family] = ()) -> dict[int, str]:
    """Movement id → text to search it by, sorted by name. A family stays
    together, easiest first, and its name finds all its moves. Movements with
    the same name also show their id."""
    place = {m: (f, i) for f in families for i, m in enumerate(f.movement_ids, start=1)}

    def order(row: Mapping[str, Any]) -> tuple[str, int, int, int]:
        if row["id"] in place:
            family, number = place[row["id"]]
            return family.name.casefold(), family.id, number, row["id"]
        return str(row["name"]).casefold(), 0, 0, row["id"]

    ordered = sorted(rows, key=order)
    per_name = Counter(str(r["name"]).casefold() for r in ordered)
    labels = {}
    for row in ordered:
        label = str(row["name"])
        if _present(row.get("title_fa")):
            label += f" · {row['title_fa']}"
        if per_name[str(row["name"]).casefold()] > 1:
            label += f" (id {row['id']})"
        if row["id"] in place:
            family, number = place[row["id"]]
            label += f" — {family.name} {number}/{len(family.movement_ids)}"
        labels[int(row["id"])] = label
    return labels


def _present(value: object) -> bool:
    # pandas turns a missing value into NaN.
    return value not in (None, "") and not (isinstance(value, float) and math.isnan(value))


def new_movement(movement_id: int, reps: int) -> Item:
    return _item(movement_id, reps)


def new_learn(movement_id: int) -> Item:
    return _item(movement_id, 1, kind=KIND_LEARN)


def missing_ladder_sets(ladder: Ladder, items: Iterable[Mapping[str, Any]]) -> list[Item]:
    """The sets a session still lacks to hold the ladder's hardest standard."""
    present = sum(1 for i in items if i.get("progression_id") == ladder.id)
    first = ladder.levels[0]
    # Movement and reps are only what app versions without ladders play.
    return [_item(first.movement_id, first.standards[0][0], progression_id=ladder.id)
            for _ in range(ladder.most_sets - present)]


def _item(movement_id: int, reps: int, kind: str = KIND_EXERCISE, progression_id: int | None = None) -> Item:
    return {"movement_id": movement_id, "reps_to_do": reps, "is_tracked": False,
            "kind": kind, "progression_id": progression_id, "uid": uuid.uuid4().hex[:8]}


def insert_items(items: list[Item], new: list[Item], after: str | None) -> list[Item]:
    """[after]: an item's uid, [AT_START], or None for the end."""
    if after == AT_START:
        return [*new, *items]
    at = next((i + 1 for i, item in enumerate(items) if item["uid"] == after), len(items))
    return [*items[:at], *new, *items[at:]]


def move_item(items: list[Item], uid: str, step: int) -> list[Item]:
    moved = list(items)
    at = next((i for i, item in enumerate(moved) if item["uid"] == uid), None)
    if at is not None and 0 <= at + step < len(moved):
        moved[at], moved[at + step] = moved[at + step], moved[at]
    return moved


def remove_item(items: list[Item], uid: str) -> list[Item]:
    return [i for i in items if i["uid"] != uid]
