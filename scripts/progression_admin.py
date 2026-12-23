"""Progression ladders: the model and checks behind admin.py's Ladders tab
and the ladder parts of its session builder.

Kept apart from the Streamlit UI so it can be unit-tested
(scripts/tests/test_progression_admin.py). The growth rules repeat the app's
(lib/domain/usecases/progression/next_targets.dart) for the preview; both are
tested with test/fixtures/ladder_cases.json so they can't drift apart.
"""

from __future__ import annotations

import re
from collections import Counter
from collections.abc import Callable, Mapping, Sequence
from dataclasses import dataclass
from itertools import pairwise
from typing import Any

Sets = tuple[int, ...]

KIND_EXERCISE = "exercise"
KIND_LEARN = "learn"


@dataclass(frozen=True)
class Level:
    """One exercise of a ladder (`progression_level`)."""

    exercise_id: int
    standards: tuple[Sets, ...]
    growth_percent: int = 12
    regress_below_percent: int = 80
    regress_below_set_percent: int = 70
    id: int | None = None

    @classmethod
    def from_row(cls, row: Mapping[str, Any]) -> Level:
        return cls(
            id=int(row["id"]),
            exercise_id=int(row["exercise_id"]),
            standards=tuple(tuple(int(r) for r in s) for s in row["standards"]),
            growth_percent=int(row["growth_percent"]),
            regress_below_percent=int(row["regress_below_percent"]),
            regress_below_set_percent=int(row["regress_below_set_percent"]),
        )

    def to_payload(self) -> dict[str, Any]:
        return {
            "id": self.id,
            "exercise_id": self.exercise_id,
            "standards": [list(s) for s in self.standards],
            "growth_percent": self.growth_percent,
            "regress_below_percent": self.regress_below_percent,
            "regress_below_set_percent": self.regress_below_set_percent,
        }


@dataclass(frozen=True)
class Ladder:
    """A ladder with its levels in order (`progression`)."""

    name: str
    goal: str
    levels: tuple[Level, ...]
    id: int | None = None

    @classmethod
    def from_row(cls, row: Mapping[str, Any]) -> Ladder:
        levels = sorted(row.get("progression_level") or [], key=lambda r: r["position"])
        return cls(id=int(row["id"]), name=row["name"], goal=row["goal"],
                   levels=tuple(Level.from_row(r) for r in levels))

    def to_payload(self) -> dict[str, Any]:
        """The argument of the database function `save_progression`."""
        return {"id": self.id, "name": self.name.strip(), "goal": self.goal.strip(),
                "levels": [level.to_payload() for level in self.levels]}

    @property
    def most_sets(self) -> int:
        return max((len(s) for level in self.levels for s in level.standards), default=0)


# ── Standards as text ─────────────────────────────────────────────────────────

def parse_standards(text: str) -> tuple[Sets, ...]:
    """Reads "30-30, 50-50, 50-50-50". Raises ValueError on anything else."""
    standards = []
    for part in re.split(r"[,\n;→]+", text):
        if not part.strip():
            continue
        sets = [s for s in re.split(r"[\s·\-–]+", part.strip()) if s]
        if not all(s.isascii() and s.isdigit() for s in sets):
            raise ValueError(f"“{part.strip()}” is not a list of reps like 30-30")
        standards.append(tuple(int(s) for s in sets))
    return tuple(standards)


def standards_text(standards: Sequence[Sets]) -> str:
    return ", ".join("-".join(str(reps) for reps in s) for s in standards)


# ── The sessions of a level ───────────────────────────────────────────────────

def level_sessions(level: Level) -> list[Sets]:
    """Every session of a level when each one is done in full."""
    sessions = [level.standards[0]]
    while (harder := _harder(level, sessions[-1])) is not None:
        sessions.append(harder)
    return sessions


def _harder(level: Level, targets: Sets) -> Sets | None:
    total = sum(targets)
    standard = next((s for s in level.standards if sum(s) > total), None)
    if standard is None:
        return None
    # Whole numbers only, so Python and Dart can't round differently.
    grown = (total * (100 + level.growth_percent) * 2 + 100) // 200
    return _spread(min(max(grown, total + 1), sum(standard)), standard)


def _spread(total: int, shape: Sets) -> Sets:
    shape_total = sum(shape)
    sets = [total * reps // shape_total for reps in shape]
    by_remainder = sorted(range(len(shape)), key=lambda i: (-(total * shape[i] % shape_total), i))
    for i in by_remainder[: total - sum(sets)]:
        sets[i] += 1
    return tuple(sets)


# ── Checks before saving ──────────────────────────────────────────────────────

def ladder_problems(
    ladder: Ladder,
    has_recording: Callable[[int], bool],
    exercise_name: Callable[[int], str],
    sets_by_session: Mapping[str, int],
) -> list[str]:
    """Why [ladder] can't be saved yet; empty when it can.

    [sets_by_session]: session title → how many sets it has of this ladder.
    """
    problems = []
    if not ladder.name.strip():
        problems.append("Give the ladder a name.")
    if not ladder.goal.strip():
        problems.append("Write the goal.")
    if not ladder.levels:
        problems.append("Add at least one level.")
    for number, level in enumerate(ladder.levels, start=1):
        if not level.standards:
            problems.append(f"Level {number}: add at least one standard.")
        if any(reps < 1 for s in level.standards for reps in s):
            problems.append(f"Level {number}: every set needs at least 1 rep.")
        totals = [sum(s) for s in level.standards]
        if any(b <= a for a, b in pairwise(totals)):
            problems.append(f"Level {number}: each standard needs more reps in total than the one before.")
        if not has_recording(level.exercise_id):
            problems.append(f"Level {number}: “{exercise_name(level.exercise_id)}” has no recording, "
                            "so the player would stop there.")
    for title, sets in sets_by_session.items():
        if sets < ladder.most_sets:
            problems.append(f"The session “{title}” has {sets} set(s) of this ladder, but it needs "
                            f"{ladder.most_sets}. Add sets to the session first.")
    return problems


def session_problems(
    items: Sequence[Mapping[str, Any]],
    ladders: Mapping[int, Ladder],
    has_video: Callable[[int], bool],
    exercise_name: Callable[[int], str],
) -> list[str]:
    """Why a session's Learn and ladder items can't be saved yet."""
    problems = []
    for item in items:
        if item.get("kind") == KIND_LEARN and not has_video(item["exercise_id"]):
            problems.append(f"“{exercise_name(item['exercise_id'])}” has no learning video for a Learn item.")
    sets = Counter(i["progression_id"] for i in items if i.get("progression_id"))
    for ladder_id, count in sets.items():
        ladder = ladders.get(ladder_id)
        if ladder is None:
            problems.append(f"Ladder {ladder_id} no longer exists.")
        elif count < ladder.most_sets:
            problems.append(f"“{ladder.name}” goes up to {ladder.most_sets} sets, but this session has {count}. "
                            "Sets that aren't needed yet are hidden in the app.")
    return problems


def is_personal(items: Sequence[Mapping[str, Any]], *, was_public: bool) -> bool:
    """Whether only assigned people may see a session: always with a ladder.

    A session that is already personal stays so without its ladder: removing
    a set must not suddenly show it to everybody.
    """
    return not was_public or any(i.get("progression_id") for i in items)


def personal_problems(*, personal: bool, home_position: int | None) -> list[str]:
    """Why a personal session can't be saved yet."""
    if personal and home_position is not None:
        return [("This session is only for the people you choose, so it can't take a Home slot from "
                "everybody. Set “On the app's Home” to “Not on Home”: it becomes the main card for "
                "its people by itself.")]
    return []


def assignment_changes(before: set[str], after: set[str]) -> tuple[set[str], set[str]]:
    """User ids to (add, remove). Kept rows aren't touched: they hold the
    trainee's own note."""
    return after - before, before - after


def set_numbers(items: Sequence[Mapping[str, Any]]) -> list[int | None]:
    """Each item's set number on its ladder, worked out from the order."""
    seen: Counter[int] = Counter()
    numbers: list[int | None] = []
    for item in items:
        ladder_id = item.get("progression_id")
        if ladder_id:
            seen[ladder_id] += 1
        numbers.append(seen[ladder_id] if ladder_id else None)
    return numbers


def item_rows(session_id: int, items: Sequence[Mapping[str, Any]]) -> list[dict[str, Any]]:
    """Rows for `training_session_item`.

    `kind` and `progression_id` are only sent when the session uses them, so
    ordinary sessions still save on a database without migration 0055. Then
    they are on every row: a bulk insert needs the same keys everywhere.
    """
    uses_ladders = any(
        i.get("progression_id") or i.get("kind", KIND_EXERCISE) != KIND_EXERCISE for i in items)
    return [
        {
            "training_session_id": session_id,
            "exercise_id": item["exercise_id"],
            "position": position,
            "reps_to_do": item["reps_to_do"],
            "is_tracked": bool(item.get("is_tracked")),
            **({"kind": item.get("kind", KIND_EXERCISE),
                "progression_id": item.get("progression_id")} if uses_ladders else {}),
        }
        for position, item in enumerate(items)
    ]
