"""A movement's learning video: prepared for the app and named for storage."""

from __future__ import annotations

import subprocess
from datetime import datetime

LEARNING_VIDEO_PREFIX = "video/learning/"
_MAX_HEIGHT = 720


def learning_video_key(movement_id: int, slug: str, now: datetime) -> str:
    """A new key each time: phones and Cloudflare keep the old address cached."""
    return f"{LEARNING_VIDEO_PREFIX}{movement_id}-{slug}-{now:%Y%m%d%H%M%S}.mp4"


def encode_learning_video(source: str, target: str) -> None:
    """Whole clip, with its sound, in a format every phone and browser plays."""
    result = subprocess.run(
        ["ffmpeg", "-y", "-i", source,
         "-map", "0:v:0", "-map", "0:a:0?",
         "-vf", f"scale=-2:trunc(min({_MAX_HEIGHT}\\,ih)/2)*2",
         "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "24", "-preset", "medium",
         "-maxrate", "2M", "-bufsize", "4M",
         "-c:a", "aac", "-b:a", "128k",
         "-movflags", "+faststart", target],
        capture_output=True, text=True, timeout=1800, check=False)
    if result.returncode != 0:
        raise ValueError(f"This video can't be converted: {result.stderr.strip().splitlines()[-1]}")
