"""Families: the easier and harder versions of one move, easiest first
(migration 0059). Each version is a normal movement. No Streamlit here; the
form is movement_families_ui.py.
"""

from __future__ import annotations

import uuid
from collections.abc import Collection, Iterable, Mapping
from dataclasses import dataclass, field
from typing import Any


@dataclass(frozen=True)
class Member:
    """[movement_id] is None for a movement that saving will create."""

    movement_id: int | None
    name: str
    uid: str = field(default_factory=lambda: uuid.uuid4().hex[:8])


@dataclass(frozen=True)
class Family:
    name: str
    movement_ids: tuple[int, ...]  # easiest first
    main_movement_id: int
    id: int

    @classmethod
    def from_row(cls, row: Mapping[str, Any]) -> Family:
        members = sorted(row["movement_family_member"], key=lambda m: m["position"])
        return cls(id=int(row["id"]), name=row["name"], main_movement_id=int(row["main_movement_id"]),
                   movement_ids=tuple(int(m["movement_id"]) for m in members))


def family_payload(family_id: int | None, name: str, members: list[Member], main_uid: str | None) -> dict[str, Any]:
    """The argument of `save_movement_family`."""
    return {
        "id": family_id,
        "name": name.strip(),
        "main": next(i for i, m in enumerate(members, start=1) if m.uid == main_uid),
        "members": [{"movement_id": m.movement_id} if m.movement_id is not None else {"name": m.name}
                    for m in members],
    }


def family_problems(name: str, members: list[Member], main_uid: str | None) -> list[str]:
    """Why a family can't be saved yet; empty when it can."""
    problems = []
    if not name.strip():
        problems.append("Give the family a name.")
    if len(members) < 2:
        problems.append("Add at least two moves.")
    if members and main_uid not in {m.uid for m in members}:
        problems.append("Choose the main move with ⭐.")
    return problems


def new_name_problem(name: str, taken: Iterable[str]) -> str | None:
    """A new movement must not double one that already exists."""
    if name.strip().casefold() in {t.strip().casefold() for t in taken}:
        return f"“{name.strip()}” already exists. Choose it from the list instead."
    return None


def free_movements(movement_ids: Iterable[int], families: Iterable[Family], family_id: int | None,
                   members: Collection[Member]) -> list[int]:
    """Movements that can still be added: not here yet, nor in another family."""
    used = {m for f in families if f.id != family_id for m in f.movement_ids}
    used |= {m.movement_id for m in members if m.movement_id is not None}
    return [m for m in movement_ids if m not in used]
