import unittest

from progression_admin import Ladder, Level
from session_items import (
    exercise_labels,
    insert_items,
    missing_ladder_sets,
    move_item,
    new_exercise,
    new_learn,
    remove_item,
)

LADDER = Ladder(id=7, name="First push-up", goal="g", levels=(
    Level(exercise_id=1, standards=((30, 30), (50, 50, 50))), Level(exercise_id=2, standards=((10,),))))


def _items(*uids: str) -> list[dict]:
    return [{"uid": uid} for uid in uids]


def _uids(items: list[dict]) -> str:
    return "".join(i["uid"] for i in items)


class Labels(unittest.TestCase):
    def test_farsi_name_is_searchable_and_doubles_are_told_apart(self) -> None:
        labels = exercise_labels([
            {"id": 3, "movement_id": 1, "name": "Shena", "title_fa": "شنا"},
            {"id": 59, "movement_id": 2, "name": "Mile Aram", "title_fa": None},
            {"id": 60, "movement_id": 2, "name": "Mile Aram", "title_fa": float("nan")},
            {"id": 9, "movement_id": None, "name": "Orphan", "title_fa": None}])
        self.assertEqual(labels, {59: "Mile Aram (exercise 59)", 60: "Mile Aram (exercise 60)", 3: "Shena · شنا"})
        self.assertEqual(list(labels), [59, 60, 3])  # by name


class NewItems(unittest.TestCase):
    def test_each_kind_says_what_it_is(self) -> None:
        exercise, learn = new_exercise(5, 20), new_learn(5)
        self.assertEqual((exercise["kind"], exercise["reps_to_do"], exercise["is_tracked"]), ("exercise", 20, False))
        self.assertEqual((learn["kind"], learn["progression_id"]), ("learn", None))
        self.assertNotEqual(exercise["uid"], learn["uid"])

    def test_a_ladder_adds_all_its_sets_at_once(self) -> None:
        sets = missing_ladder_sets(LADDER, [])
        self.assertEqual([(s["progression_id"], s["exercise_id"], s["reps_to_do"]) for s in sets], [(7, 1, 30)] * 3)
        self.assertEqual(len({s["uid"] for s in sets}), 3)

    def test_and_only_those_the_session_lacks(self) -> None:
        sets = missing_ladder_sets(LADDER, [])
        self.assertEqual(len(missing_ladder_sets(LADDER, sets[:1])), 2)
        self.assertEqual(missing_ladder_sets(LADDER, sets), [])


class Order(unittest.TestCase):
    def test_insert(self) -> None:
        for after, expected in ((None, "abcxy"), ("start", "xyabc"), ("a", "axybc"), ("gone", "abcxy")):
            with self.subTest(after):
                self.assertEqual(_uids(insert_items(_items(*"abc"), _items(*"xy"), after)), expected)

    def test_move_stops_at_the_ends(self) -> None:
        for uid, step, expected in (("b", -1, "bac"), ("b", 1, "acb"), ("a", -1, "abc"), ("c", 1, "abc"), ("?", 1, "abc")):
            with self.subTest(uid=uid, step=step):
                self.assertEqual(_uids(move_item(_items(*"abc"), uid, step)), expected)

    def test_remove(self) -> None:
        self.assertEqual(_uids(remove_item(_items(*"abc"), "b")), "ac")


if __name__ == "__main__":
    unittest.main()
