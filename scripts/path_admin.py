"""Helpers for the admin's Path tab: uploading a checklist item's video.

Kept out of admin.py (like morshed_admin.py) so they are testable without
Streamlit.
"""

import re
import uuid
from pathlib import Path

# File extension → content type R2 serves the video with.
_VIDEO_CONTENT_TYPES = {
    "mp4": "video/mp4",
    "m4v": "video/mp4",
    "mov": "video/quicktime",
    "webm": "video/webm",
}

# What the upload field accepts.
PATH_VIDEO_TYPES = list(_VIDEO_CONTENT_TYPES)


def path_video_content_type(filename: str) -> str:
    """The content type for an uploaded video; ValueError for other files."""
    ext = Path(filename).suffix.lower().lstrip(".")
    try:
        return _VIDEO_CONTENT_TYPES[ext]
    except KeyError:
        raise ValueError(f"Not a supported video file: {filename}") from None


def path_video_r2_key(prefix: str, node_id: int, filename: str,
                      unique: str | None = None) -> str:
    """R2 key for a Path item's video: the stop, the file's own name and a
    random suffix.

    The app caches media by URL, so a new upload must never overwrite a file
    already in use — hence the suffix ([unique], random unless given).
    """
    path = Path(filename)
    stem = re.sub(r"[^a-z0-9_]", "", path.stem.lower().replace(" ", "_")) or "video"
    ext = path.suffix.lower().lstrip(".")
    suffix = unique or uuid.uuid4().hex[:8]
    return f"{prefix}{node_id}-{stem}-{suffix}.{ext}"
