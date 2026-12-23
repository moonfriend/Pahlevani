import json
import unittest
from pathlib import Path

from progression_admin import (
    Ladder,
    Level,
    assignment_changes,
    ladder_problems,
    level_sessions,
    parse_standards,
    personal_problems,
    session_items_payload,
    session_problems,
    set_numbers,
    standards_text,
)

CASES = json.loads(
    (Path(__file__).resolve().parents[2] / "test/fixtures/ladder_cases.json").read_text())
WALL = Level(movement_id=1, standards=((30, 30), (50, 50), (50, 50, 50)))
LADDER = Ladder(id=7, name="First push-up", goal="full push-up", levels=(WALL,))


def problems(ladder: Ladder, recorded: bool = True, sessions: dict[str, int] | None = None) -> list[str]:
    return ladder_problems(ladder, lambda _: recorded, lambda _: "Wall push-up", sessions or {})


class Growth(unittest.TestCase):
    def test_examples_shared_with_the_app(self) -> None:
        for case in CASES["level_sessions"]:
            with self.subTest(case["name"]):
                level = Level(1, tuple(map(tuple, case["standards"])), case["growth_percent"])
                self.assertEqual([list(s) for s in level_sessions(level)], case["sessions"])


class Standards(unittest.TestCase):
    def test_reads_what_a_trainer_types(self) -> None:
        expected = ((30, 30), (50, 50, 50))
        for text in ("30-30, 50-50-50", "30 30\n50 50 50", "30·30 → 50·50·50", " 30 - 30 ,50-50-50, "):
            self.assertEqual(parse_standards(text), expected, text)
        self.assertEqual(parse_standards(standards_text(expected)), expected)

    def test_refuses_anything_else(self) -> None:
        for text in ("30-x", "1.5", "a"):
            with self.assertRaises(ValueError):
                parse_standards(text)


class LadderChecks(unittest.TestCase):
    def test_a_good_ladder(self) -> None:
        self.assertEqual(problems(LADDER, sessions={"S": 3}), [])

    def test_each_problem_is_named(self) -> None:
        self.assertEqual(len(problems(Ladder("", " ", ()))), 3)
        self.assertEqual(len(problems(LADDER, recorded=False)), 1)
        self.assertEqual(len(problems(LADDER, sessions={"S": 2})), 1)
        for standards in ((), ((30,), (30,)), ((0, 5),)):
            self.assertEqual(len(problems(Ladder("a", "b", (Level(1, standards),)))), 1, standards)

    def test_round_trip(self) -> None:
        row = {"id": 7, "name": "First push-up", "goal": "full push-up", "progression_level": [
            {**LADDER.to_payload()["levels"][0], "id": 3, "position": 2},
            {**LADDER.to_payload()["levels"][0], "id": 9, "position": 1}]}
        self.assertEqual([lv.id for lv in Ladder.from_row(row).levels], [9, 3])


PLAIN = {"movement_id": 5, "reps_to_do": 2, "is_tracked": True}
SET = {"movement_id": 1, "reps_to_do": 30, "progression_id": 7}
LEARN = {"movement_id": 1, "reps_to_do": 1, "kind": "learn"}


class SessionItems(unittest.TestCase):
    def check(self, items: list[dict], video: bool = True) -> list[str]:
        return session_problems(items, {7: LADDER}, lambda _: video, lambda _: "Wall push-up")

    def test_set_numbers_follow_the_order(self) -> None:
        self.assertEqual(set_numbers([SET, PLAIN, SET]), [1, None, 2])

    def test_needs_enough_sets_and_a_video(self) -> None:
        self.assertEqual(self.check([LEARN, SET, PLAIN, SET, SET]), [])
        self.assertEqual(len(self.check([SET, SET])), 1)
        self.assertEqual(len(self.check([LEARN], video=False)), 1)
        self.assertEqual(len(self.check([{**SET, "progression_id": 8}])), 1)

    def test_saved_items_keep_their_id_and_new_ones_have_none(self) -> None:
        payload = session_items_payload([SET, {**PLAIN, "id": 12}, LEARN])
        self.assertEqual([(i["id"], i["kind"], i["progression_id"]) for i in payload],
                         [(None, "exercise", 7), (12, "exercise", None), (None, "learn", None)])


class WhoSeesASession(unittest.TestCase):
    def test_a_personal_session_cannot_take_a_home_slot(self) -> None:
        # Saving would push out the session everybody else sees there.
        self.assertEqual(len(personal_problems(personal=True, home_position=1)), 1)
        self.assertEqual(personal_problems(personal=True, home_position=None), [])
        self.assertEqual(personal_problems(personal=False, home_position=1), [])

    def test_only_changed_assignments_are_written(self) -> None:
        # The kept ones hold the trainee's own note.
        self.assertEqual(assignment_changes({"a", "b"}, {"b", "c"}), ({"c"}, {"a"}))


if __name__ == "__main__":
    unittest.main()
