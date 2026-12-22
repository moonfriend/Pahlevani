"""R2 keys for uploaded recordings: one folder per Morshed, the file named after
the movement type. A Morshed can have several recordings of the same movement
type (variants), and the app caches files by URL, so a key must never overwrite
a file that already exists.

Run from the repo root:
  uv run --project scripts python -m unittest discover -s scripts/tests
"""

import unittest

from morshed_admin import audio_track_r2_key, morshed_folder


class MorshedFolderTest(unittest.TestCase):
    def test_lower_case_words_joined_by_dashes(self):
        self.assertEqual(morshed_folder("Sirvan Norouzi"), "sirvan-norouzi")

    def test_drops_punctuation_and_extra_spaces(self):
        self.assertEqual(morshed_folder("  Ali  Eshaghi (old)! "), "ali-eshaghi-old")

    def test_name_without_latin_letters_is_rejected(self):
        with self.assertRaises(ValueError):
            morshed_folder("سیروان")


class AudioTrackR2KeyTest(unittest.TestCase):
    def test_first_recording_is_named_after_the_type(self):
        key = audio_track_r2_key("audio/", "Sirvan Norouzi", "16_neshasto_barkhast", set())
        self.assertEqual(key, "audio/sirvan-norouzi/16_neshasto_barkhast.mp3")

    def test_taken_name_gets_the_next_free_number(self):
        existing = {
            "audio/sirvan-norouzi/18_mile_aram.mp3",
            "audio/sirvan-norouzi/18_mile_aram-2.mp3",
        }
        key = audio_track_r2_key("audio/", "Sirvan Norouzi", "18_mile_aram", existing)
        self.assertEqual(key, "audio/sirvan-norouzi/18_mile_aram-3.mp3")

    def test_other_morsheds_files_do_not_count(self):
        existing = {"audio/ali-eshaghi/18_mile_aram.mp3"}
        key = audio_track_r2_key("audio/", "Sirvan Norouzi", "18_mile_aram", existing)
        self.assertEqual(key, "audio/sirvan-norouzi/18_mile_aram.mp3")

    def test_never_returns_an_existing_key(self):
        existing: set[str] = set()
        for _ in range(5):
            key = audio_track_r2_key("audio/", "Sirvan Norouzi", "18_mile_aram", existing)
            self.assertNotIn(key, existing, "an upload must not replace a file in use")
            existing.add(key)

    def test_unsafe_type_key_is_rejected(self):
        with self.assertRaises(ValueError):
            audio_track_r2_key("audio/", "Sirvan Norouzi", "../18 mile", set())


if __name__ == "__main__":
    unittest.main()
