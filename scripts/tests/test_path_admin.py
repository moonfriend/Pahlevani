"""Uploading a video for a Path checklist item (admin Path tab): where the
file goes on R2 and which files are accepted.

Run from the repo root:
  uv run --project scripts python -m unittest discover -s scripts/tests
"""

import unittest

from path_admin import PATH_VIDEO_TYPES, path_video_content_type, path_video_r2_key


class PathVideoR2KeyTest(unittest.TestCase):
    def test_holds_node_and_file_name(self):
        key = path_video_r2_key("video/path/", 12, "Khan 1 Intro.MP4",
                                unique="ab12cd34")
        self.assertEqual(key, "video/path/12-khan_1_intro-ab12cd34.mp4")

    def test_two_uploads_of_one_file_get_different_keys(self):
        first = path_video_r2_key("video/path/", 12, "intro.mp4")
        second = path_video_r2_key("video/path/", 12, "intro.mp4")
        self.assertNotEqual(first, second,
                            "re-uploading must not replace a file in use")

    def test_a_name_with_only_symbols_still_gives_a_key(self):
        key = path_video_r2_key("video/path/", 3, "???.mov", unique="x")
        self.assertEqual(key, "video/path/3-video-x.mov")


class PathVideoContentTypeTest(unittest.TestCase):
    def test_known_video_types(self):
        self.assertEqual(path_video_content_type("a.mp4"), "video/mp4")
        self.assertEqual(path_video_content_type("a.MOV"), "video/quicktime")
        self.assertEqual(path_video_content_type("a.webm"), "video/webm")

    def test_anything_else_is_refused(self):
        with self.assertRaises(ValueError):
            path_video_content_type("notes.pdf")

    def test_the_uploader_offers_exactly_the_known_types(self):
        self.assertEqual(sorted(PATH_VIDEO_TYPES), ["m4v", "mov", "mp4", "webm"])


if __name__ == "__main__":
    unittest.main()
