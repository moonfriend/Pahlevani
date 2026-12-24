"""A movement's own details: name and equipment (migration 0059). No Streamlit
here; the form is movement_details_ui.py.
"""

from __future__ import annotations

from collections.abc import Iterable, Mapping
from typing import Any


def same_name(a: str, b: str) -> bool:
    return a.strip().casefold() == b.strip().casefold()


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
