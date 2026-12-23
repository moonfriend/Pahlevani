"""A movement's own details: name, family and equipment (migration 0059). No
Streamlit here; the form is movement_details_ui.py.

A family is the easier and harder versions of one move, easiest first. Each
version is a normal movement.
"""

from __future__ import annotations

from collections.abc import Iterable, Mapping
from dataclasses import dataclass
from typing import Any


@dataclass(frozen=True)
class Family:
    id: int
    name: str
    movement_ids: tuple[int, ...]  # easiest first
    main_movement_id: int

    @classmethod
    def from_row(cls, row: Mapping[str, Any]) -> Family:
        members = sorted(row["movement_family_member"], key=lambda m: m["position"])
        return cls(id=int(row["id"]), name=row["name"], main_movement_id=int(row["main_movement_id"]),
                   movement_ids=tuple(int(m["movement_id"]) for m in members))


def same_name(a: str, b: str) -> bool:
    return a.strip().casefold() == b.strip().casefold()


def family_of(movement_id: int | None, families: Iterable[Family]) -> Family | None:
    return next((f for f in families if movement_id in f.movement_ids), None)


def places(family: Family, movement_id: int | None, names: Mapping[int, str]) -> dict[int, str]:
    """Where a movement can stand in [family]: 1-based place → text."""
    others = [m for m in family.movement_ids if m != movement_id]
    return {1: "Easiest"} | {i: f"Harder than {names.get(m, m)}" for i, m in enumerate(others, start=2)}


def name_problem(name: str, before: str | None, taken: Iterable[str]) -> str | None:
    """Why [name] can't be used. Keeping the old name is always fine."""
    if not name.strip():
        return "Give the movement a name."
    if (before is None or not same_name(name, before)) and any(same_name(name, t) for t in taken):
        return f"“{name.strip()}” already exists."
    return None


def equipment_by_movement(rows: Iterable[Mapping[str, Any]]) -> dict[int, list[str]]:
    """From `equipment` rows with their `movement_equipment` embedded."""
    needs: dict[int, list[str]] = {}
    for row in sorted(rows, key=lambda r: r["name"].casefold()):
        for link in row["movement_equipment"]:
            needs.setdefault(int(link["movement_id"]), []).append(row["name"])
    return needs
