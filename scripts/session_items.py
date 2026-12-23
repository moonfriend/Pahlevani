"""A session's list of items in admin.py's session builder: new items of each
kind, and their order. No Streamlit here, so it can be unit-tested; the UI is
session_items_ui.py.

An item is the builder's dict: exercise_id, reps_to_do, is_tracked, kind,
progression_id, and a uid that stays with it while the list is edited.
"""

from __future__ import annotations

import math
import uuid
from collections import Counter
from collections.abc import Iterable, Mapping
from typing import Any

from progression_admin import KIND_EXERCISE, KIND_LEARN, Ladder

Item = dict[str, Any]

AT_START = "start"


def exercise_labels(rows: Iterable[Mapping[str, Any]]) -> dict[int, str]:
    """Exercise id → text to search it by, sorted by name.

    Some movements have several, otherwise identical, exercises (old double
    entries); only those show their id.
    """
    usable = sorted((r for r in rows if _present(r["movement_id"])),
                    key=lambda r: (str(r["name"]).casefold(), r["id"]))
    per_movement = Counter(r["movement_id"] for r in usable)
    labels = {}
    for row in usable:
        label = str(row["name"])
        if _present(row.get("title_fa")):
            label += f" · {row['title_fa']}"
        if per_movement[row["movement_id"]] > 1:
            label += f" (exercise {row['id']})"
        labels[int(row["id"])] = label
    return labels


def _present(value: object) -> bool:
    # pandas turns a missing value into NaN.
    return value not in (None, "") and not (isinstance(value, float) and math.isnan(value))


def new_exercise(exercise_id: int, reps: int) -> Item:
    return _item(exercise_id, reps)


def new_learn(exercise_id: int) -> Item:
    return _item(exercise_id, 1, kind=KIND_LEARN)


def missing_ladder_sets(ladder: Ladder, items: Iterable[Mapping[str, Any]]) -> list[Item]:
    """The sets a session still lacks to hold the ladder's hardest standard."""
    present = sum(1 for i in items if i.get("progression_id") == ladder.id)
    first = ladder.levels[0]
    # Exercise and reps are only what app versions without ladders play.
    return [_item(first.exercise_id, first.standards[0][0], progression_id=ladder.id)
            for _ in range(ladder.most_sets - present)]


def _item(exercise_id: int, reps: int, kind: str = KIND_EXERCISE, progression_id: int | None = None) -> Item:
    return {"exercise_id": exercise_id, "reps_to_do": reps, "is_tracked": False,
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
