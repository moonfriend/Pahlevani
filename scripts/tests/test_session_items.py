import unittest

from movement_families import Family
from progression_admin import Ladder, Level
from session_items import (
    insert_items,
    missing_ladder_sets,
    move_item,
    movement_labels,
    new_learn,
    new_movement,
    remove_item,
)

LADDER = Ladder(id=7, name="First push-up", goal="g", levels=(
    Level(movement_id=1, standards=((30, 30), (50, 50, 50))), Level(movement_id=2, standards=((10,),))))


def _items(*uids: str) -> list[dict]:
    return [{"uid": uid} for uid in uids]


def _uids(items: list[dict]) -> str:
    return "".join(i["uid"] for i in items)


class Labels(unittest.TestCase):
    def test_farsi_name_is_searchable_and_same_names_are_told_apart(self) -> None:
        labels = movement_labels([
            {"id": 3, "name": "Shena", "title_fa": "شنا"},
            {"id": 59, "name": "Mile Aram", "title_fa": None},
            {"id": 80, "name": "Mile Aram", "title_fa": float("nan")}])
        self.assertEqual(labels, {59: "Mile Aram (id 59)", 80: "Mile Aram (id 80)", 3: "Shena · شنا"})
        self.assertEqual(list(labels), [59, 80, 3])  # by name


    def test_a_family_is_found_by_its_name_and_goes_from_easy_to_hard(self) -> None:
        family = Family(id=1, name="Push-up", movement_ids=(9, 2), main_movement_id=2)
        labels = movement_labels([{"id": 2, "name": "Shena"}, {"id": 5, "name": "Meel"}, {"id": 9, "name": "Wall"}],
                                 [family])
        self.assertEqual(list(labels.values()), ["Meel", "Wall — Push-up 1/2", "Shena — Push-up 2/2"])


class NewItems(unittest.TestCase):
    def test_each_kind_says_what_it_is(self) -> None:
        plain, learn = new_movement(5, 20), new_learn(5)
        self.assertEqual((plain["kind"], plain["reps_to_do"], plain["is_tracked"]), ("exercise", 20, False))
        self.assertEqual((learn["kind"], learn["progression_id"]), ("learn", None))
        self.assertNotEqual(plain["uid"], learn["uid"])

    def test_a_ladder_adds_all_its_sets_at_once(self) -> None:
        sets = missing_ladder_sets(LADDER, [])
        self.assertEqual([(s["progression_id"], s["movement_id"], s["reps_to_do"]) for s in sets], [(7, 1, 30)] * 3)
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
