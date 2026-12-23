"""
Pahlevani Admin — data-entry tool for the exercise and session library.

Run (from repo root — sources admin-tier credentials from the vault, see
scripts/run_admin.sh):
    bash scripts/run_admin.sh

Credentials (required — use the service-role key, not the anon key):
  Read from process environment only — SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY,
  R2_ACCOUNT_ID, R2_ACCESS_KEY_ID, R2_SECRET_ACCESS_KEY. scripts/run_admin.sh
  exports all of these from ~/StudioProjects/pahlevani-admin-creds/<env>.env
  before launching Streamlit — nothing is persisted inside the repo tree.

Storage:
  All new uploads (audio, images, video) go to Cloudflare R2 — see
  R2_ACCOUNT_ID/R2_BUCKET/R2_*_PREFIX below. The legacy Supabase Storage
  buckets ('tracks', 'movement-media') were fully migrated off and deleted
  2026-08-26 — nothing in this tool writes to Supabase Storage any more.
"""

import io
import json
import os
import re
import secrets
import subprocess
import tempfile
import uuid
from datetime import datetime, timezone
from pathlib import Path

import boto3
import pandas as pd
import streamlit as st
from botocore.config import Config as BotoConfig
from mutagen.mp3 import MP3
from postgrest.exceptions import APIError
from supabase import create_client, Client

from check_session_audio_coverage import run_coverage_check
from media_assets import MediaAsset, record_media_asset
from movement_learning_content import (
    MAX_CUES,
    LearningContent,
    lines_from_text,
    text_from_lines,
    variations_from_rows,
)
from morshed_admin import (
    audio_track_r2_key,
    default_recording,
    morshed_folder,
    set_default_morshed,
)
from activation_gate import Activation, LockedScreen, TermsSetting, activations_csv
from home_announcement import HomeAnnouncement
from usage_study import RQ_VIEWS, first_use_steps, group_visits, timeline_lines
from progression_admin import (
    KIND_EXERCISE,
    KIND_LEARN,
    Ladder,
    Level,
    assignment_changes,
    is_personal,
    item_rows,
    ladder_problems,
    level_sessions,
    parse_standards,
    personal_problems,
    session_problems,
    set_numbers,
    standards_text,
)
from onboarding_cards import (
    links_text,
    parse_links,
    BUILTIN_IMAGE_LABELS,
    BUILTIN_IMAGES,
    OnboardingCard,
    move_patches,
    next_position,
    r2_key_for,
)

# ── Config ────────────────────────────────────────────────────────────────────
# Every value below comes from the process environment only — see the module
# docstring. scripts/run_admin.sh is the one place that populates it.

SUPABASE_URL = os.environ.get("SUPABASE_URL", "")
SUPABASE_KEY = os.environ.get("SUPABASE_SERVICE_ROLE_KEY", "")


# R2 — demonstration videos. Same account/bucket as the rest of the app's
# media (photos/audio).
#
# Storage layout (new content only — see note below):
#   audio/exercises/<id>-<slug>.<ext>   — exercise audio (NOT migrated yet;
#                                          existing audio stays under the
#                                          legacy Sirvan/ prefix for now)
#   images/movements/<id>-<slug>.<ext>  — movement photos (NOT migrated yet;
#                                          existing photos stay under the
#                                          legacy movement_images/ prefix)
#   images/posters/<id>-<slug>.jpg      — video poster frames (new)
#   video/movements/<id>-<slug>.mp4     — movement demonstration videos (new)
#
# Top-level grouping is by media type (mirrors how cache-control/lifecycle
# rules would realistically ever need to differ — e.g. images vs video —
# and makes the bucket browsable by content kind). Second level is semantic
# role. Filenames are "<movement id>-<slug>" rather than a bare slug so a
# renamed movement never orphans its file, and so two similarly-named
# movements can never collide.
#
# The two ORIGINAL flat prefixes (Sirvan/ for audio, movement_images/ for
# photos) hold 66 files already live in production, referenced by real DB
# rows — deliberately left untouched here. Migrating them to the new layout
# is a separate, one-time, zero-urgency task if ever wanted; this app's
# caching is fully URL-based (DJB2 hash of the full URL), so nothing in the
# Flutter app cares what the path looks like either way.
R2_ACCOUNT_ID = os.environ.get("R2_ACCOUNT_ID", "")
R2_BUCKET = os.environ.get("R2_BUCKET", "") or "morshed-sounds"
# Note: R2_ACCESS_KEY_ID/R2_SECRET_ACCESS_KEY are the S3-compatible API key
# pair from R2 > Manage API Tokens — NOT a general Cloudflare account API
# token (those are single bearer-token values and cannot be used for the
# S3-compatible signature boto3 computes).
R2_ACCESS_KEY_ID = os.environ.get("R2_ACCESS_KEY_ID", "")
R2_SECRET_ACCESS_KEY = os.environ.get("R2_SECRET_ACCESS_KEY", "")
R2_ENDPOINT = f"https://{R2_ACCOUNT_ID}.r2.cloudflarestorage.com"
# Our own domain on the bucket (Cloudflare-cached), not R2's rate-limited
# pub-….r2.dev development link.
R2_PUBLIC_BASE = os.environ.get("R2_PUBLIC_BASE", "https://gowd-media.rahaavi.com")
R2_VIDEO_PREFIX = "video/movements/"
R2_VIDEO_POSTER_PREFIX = "images/posters/"
R2_IMAGE_MOVEMENT_PREFIX = "images/movements/"
R2_AUDIO_TRACK_PREFIX = "audio/"  # + <morshed-folder>/<type_key>.mp3 — see audio_track_r2_key

# ── DB / Storage client ───────────────────────────────────────────────────────

@st.cache_resource
def get_client() -> Client:
    if not SUPABASE_URL or not SUPABASE_KEY:
        st.error(
            "Supabase credentials not configured. Run this via "
            "`bash scripts/run_admin.sh`, which exports SUPABASE_URL and "
            "SUPABASE_SERVICE_ROLE_KEY from the admin creds vault."
        )
        st.stop()
    return create_client(SUPABASE_URL, SUPABASE_KEY)

@st.cache_resource
def get_r2_client():
    if not R2_ACCOUNT_ID or not R2_ACCESS_KEY_ID or not R2_SECRET_ACCESS_KEY:
        st.error(
            "R2 credentials not configured. Run this via "
            "`bash scripts/run_admin.sh`, which exports R2_ACCOUNT_ID, "
            "R2_ACCESS_KEY_ID and R2_SECRET_ACCESS_KEY from the admin creds "
            "vault (Cloudflare Dashboard → R2 → Manage API Tokens → Object "
            "Read & Write, scoped to the 'morshed-sounds' bucket)."
        )
        st.stop()
    return boto3.client(
        "s3",
        endpoint_url=R2_ENDPOINT,
        aws_access_key_id=R2_ACCESS_KEY_ID,
        aws_secret_access_key=R2_SECRET_ACCESS_KEY,
        config=BotoConfig(signature_version="s3v4"),
        region_name="auto",
    )

# ── Loaders ───────────────────────────────────────────────────────────────────

@st.cache_data(ttl=60)
def load_exercises() -> pd.DataFrame:
    rows = get_client().table("exercise").select("*, movement(name, title_fa, type_id)").order("id").execute().data
    if not rows:
        return pd.DataFrame()
    df = pd.DataFrame(rows)
    if "movement" in df.columns:
        df["name"]     = df["movement"].apply(lambda m: m.get("name")     if isinstance(m, dict) else None)
        df["title_fa"] = df["movement"].apply(lambda m: m.get("title_fa") if isinstance(m, dict) else None)
        df["type_id"]  = df["movement"].apply(lambda m: m.get("type_id")  if isinstance(m, dict) else None)
        df = df.drop(columns=["movement"])
    return df

@st.cache_data(ttl=60)
def load_sessions() -> pd.DataFrame:
    rows = (
        get_client().table("training_session")
        .select("*").order("id").execute().data
    )
    return pd.DataFrame(rows) if rows else pd.DataFrame()

@st.cache_data(ttl=60)
def load_items() -> pd.DataFrame:
    rows = (
        get_client().table("training_session_item")
        .select("*").order("training_session_id,position").execute().data
    )
    return pd.DataFrame(rows) if rows else pd.DataFrame()

@st.cache_data(ttl=60)
def load_ladder_rows() -> list[dict] | None:
    """Progression ladders with their levels; None if migration 0055 isn't
    applied on this database."""
    try:
        return (get_client().table("progression")
                .select("*, progression_level(*)").order("id").execute().data)
    except APIError as exc:
        if exc.code in ("42P01", "PGRST205"):  # table missing
            return None
        raise

def load_assigned_people(session_id: int) -> set[str]:
    """User ids a personal session is assigned to (migration 0014)."""
    rows = (get_client().table("session_assignments").select("trainee_user_id")
            .eq("session_id", session_id).execute().data)
    return {r["trainee_user_id"] for r in rows}

def save_assigned_people(session_id: int, people: set[str]) -> None:
    add, remove = assignment_changes(load_assigned_people(session_id), people)
    table = get_client().table
    if add:
        table("session_assignments").insert(
            [{"session_id": session_id, "trainee_user_id": user_id} for user_id in sorted(add)]).execute()
    if remove:
        (table("session_assignments").delete().eq("session_id", session_id)
         .in_("trainee_user_id", sorted(remove)).execute())

def load_ladders() -> dict[int, Ladder]:
    return {ladder.id: ladder for ladder in map(Ladder.from_row, load_ladder_rows() or [])}

@st.cache_data(ttl=60)
def load_path_nodes() -> pd.DataFrame:
    """Nodes of the single default path (id=1, seeded by migration
    0036_seed_default_path.sql) — empty if migration 0035 not applied yet."""
    try:
        rows = (
            get_client().table("path_node")
            .select("*").eq("path_id", 1).order("position").execute().data
        )
        return pd.DataFrame(rows) if rows else pd.DataFrame()
    except Exception:
        return pd.DataFrame()

@st.cache_data(ttl=60)
def load_path_node_items() -> pd.DataFrame:
    try:
        rows = (
            get_client().table("path_node_item")
            .select("*").order("path_node_id,position").execute().data
        )
        return pd.DataFrame(rows) if rows else pd.DataFrame()
    except Exception:
        return pd.DataFrame()

@st.cache_data(ttl=60)
def load_release_gate() -> dict | None:
    rows = get_client().table("app_release_gate").select("*").eq("id", 1).execute().data
    return rows[0] if rows else None

@st.cache_data(ttl=30)
def load_onboarding_cards() -> list[dict]:
    """Every onboarding card, inactive ones included (the service-role key
    bypasses the active-only RLS policy the app reads through)."""
    return (
        get_client().table("onboarding_cards")
        .select("*").order("position").order("id").execute().data
    )

@st.cache_data(ttl=30)
def load_locked_screen() -> dict | None:
    """The locked screen's single row (migration 0045)."""
    rows = get_client().table("activation_gate").select("*").eq("id", 1).execute().data
    return rows[0] if rows else None

@st.cache_data(ttl=30)
def load_activations() -> list[dict]:
    """Every activation (service-role key bypasses the own-row policy)."""
    return (get_client().table("activations")
            .select("email, code, activated_at").order("activated_at").execute().data)

@st.cache_data(ttl=30)
def load_home_announcement() -> dict | None:
    """The single Home card row, inactive included (service-role key)."""
    rows = get_client().table("home_announcement").select("*").eq("id", 1).execute().data
    return rows[0] if rows else None

@st.cache_data(ttl=30)
def load_profiles() -> list[dict]:
    """All signed-up users. Service-role key bypasses RLS, so this sees
    every row regardless of the profiles_select_own/profiles_select_trainer_all
    policies (supabase/migrations/0013_profiles_and_consent.sql)."""
    return get_client().table("profiles").select("*").order("created_at").execute().data

@st.cache_data(ttl=30)
def load_invite_codes() -> list[dict]:
    """Trainer-issued signup codes (supabase/migrations/0016_invite_code_signup.sql).
    Only the sha256 hash is ever stored — the plaintext is shown once, at
    creation time, and never persisted anywhere."""
    return get_client().table("invite_codes").select("*").order("created_at", desc=True).execute().data

@st.cache_data(ttl=60)
def load_movements() -> pd.DataFrame:
    try:
        rows = get_client().table("movement").select("*").order("id").execute().data
        return pd.DataFrame(rows) if rows else pd.DataFrame()
    except Exception as e:
        st.warning(f"Could not load movement table ({e}). Run the DB migration first.")
        return pd.DataFrame()

@st.cache_data(ttl=30)
def load_movement_info() -> dict[int, dict]:
    """Per-move info-page content, keyed by movement_id. Empty if 0005 not applied."""
    try:
        rows = get_client().table("movement_info").select("*").execute().data
        return {int(r["movement_id"]): r for r in (rows or [])}
    except Exception:
        # movement_info table may not exist yet (pre-0005) — treat as no content.
        return {}

@st.cache_data(ttl=60)
def load_morsheds() -> pd.DataFrame:
    """The 'Morshed' roster — empty if migration 0022 not applied yet."""
    try:
        rows = get_client().table("morshed").select("*").order("id").execute().data
        return pd.DataFrame(rows) if rows else pd.DataFrame()
    except Exception:
        return pd.DataFrame()

@st.cache_data(ttl=60)
def load_movement_types() -> pd.DataFrame:
    """The rhythm/category lookup a recording binds to — empty if migration
    0022 not applied yet, or if nothing has been curated. Ordered by `key`,
    not `id`: keys carry a zero-padded track number (migration 0025) so this
    sorts in the same order as Sirvan's master recording list."""
    try:
        rows = get_client().table("movement_type").select("*").order("key").execute().data
        return pd.DataFrame(rows) if rows else pd.DataFrame()
    except Exception:
        return pd.DataFrame()

@st.cache_data(ttl=60)
def load_fitness_test_charts() -> pd.DataFrame:
    """Fitness-test stages — empty if migration 0039 not applied yet."""
    try:
        rows = get_client().table("fitness_test_chart").select("*").order("sort_order").execute().data
        return pd.DataFrame(rows) if rows else pd.DataFrame()
    except Exception:
        return pd.DataFrame()

@st.cache_data(ttl=60)
def load_fitness_test_axes() -> pd.DataFrame:
    try:
        rows = get_client().table("fitness_test_axis").select("*").order("chart_id,sort_order").execute().data
        return pd.DataFrame(rows) if rows else pd.DataFrame()
    except Exception:
        return pd.DataFrame()

@st.cache_data(ttl=60)
def load_fitness_test_subtests() -> pd.DataFrame:
    try:
        rows = get_client().table("fitness_test_subtest").select("*").order("axis_id,sort_order").execute().data
        return pd.DataFrame(rows) if rows else pd.DataFrame()
    except Exception:
        return pd.DataFrame()

@st.cache_data(ttl=60)
def load_fitness_test_levels() -> pd.DataFrame:
    try:
        rows = get_client().table("fitness_test_level").select("*").order("subtest_id,level_number").execute().data
        return pd.DataFrame(rows) if rows else pd.DataFrame()
    except Exception:
        return pd.DataFrame()

@st.cache_data(ttl=60)
def load_movement_audio_tracks() -> pd.DataFrame:
    """One Morshed's recording of one movement type, with the type/Morshed
    names joined in for display."""
    try:
        rows = (
            get_client().table("movement_audio_track")
            .select("*, movement_type(key, display_name), morshed(name)")
            .order("id").execute().data
        )
    except Exception:
        return pd.DataFrame()
    if not rows:
        return pd.DataFrame()
    df = pd.DataFrame(rows)
    if "movement_type" in df.columns:
        df["type_key"]  = df["movement_type"].apply(lambda t: t.get("key")          if isinstance(t, dict) else None)
        df["type_name"] = df["movement_type"].apply(lambda t: t.get("display_name") if isinstance(t, dict) else None)
        df = df.drop(columns=["movement_type"])
    if "morshed" in df.columns:
        df["morshed_name"] = df["morshed"].apply(lambda m: m.get("name") if isinstance(m, dict) else None)
        df = df.drop(columns=["morshed"])
    return df


def bust_cache():
    load_exercises.clear()
    load_sessions.clear()
    load_items.clear()
    load_movements.clear()
    load_release_gate.clear()
    load_morsheds.clear()
    load_movement_types.clear()
    load_movement_audio_tracks.clear()
    load_path_nodes.clear()
    load_ladder_rows.clear()
    load_path_node_items.clear()
    load_fitness_test_charts.clear()
    load_fitness_test_axes.clear()
    load_fitness_test_subtests.clear()
    load_fitness_test_levels.clear()
    load_onboarding_cards.clear()

# ── Video processing (ffmpeg/ffprobe) ──────────────────────────────────────────
# Source clips are typically 4K/huge-bitrate camera dumps, unsuitable for
# mobile delivery as-is. The crop needs eyeballing per clip — a wide plank
# pose needs more width than a standing squat — hence the preview step below
# rather than baking in one fixed crop ratio.

def probe_video(path: str) -> dict:
    """Return {width, height, duration} via ffprobe, or {} on failure."""
    cmd = ["ffprobe", "-v", "quiet", "-print_format", "json", "-show_format", "-show_streams", path]
    try:
        result = subprocess.run(cmd, capture_output=True, text=True, timeout=30)
        if result.returncode != 0:
            return {}
        data = json.loads(result.stdout)
        video_stream = next((s for s in data.get("streams", []) if s.get("codec_type") == "video"), None)
        if not video_stream:
            return {}
        return {
            "width": int(video_stream.get("width", 0)),
            "height": int(video_stream.get("height", 0)),
            "duration": float(data.get("format", {}).get("duration", 0)),
        }
    except (subprocess.TimeoutExpired, KeyError, json.JSONDecodeError, ValueError):
        return {}

def format_mmss(seconds: float) -> str:
    """1.4 -> '00:01.400' — for reading an anchor timestamp precisely, since
    a plain seconds number is hard to eyeball against a video's own scrubber."""
    m, s = divmod(max(seconds, 0.0), 60)
    return f"{int(m):02d}:{s:06.3f}"

def precise_audio_player(url: str, dom_id: str, height: int = 90) -> None:
    """An <audio> player with a millisecond-precision mm:ss.mmm readout below
    it, for finding an exact anchor ("sarzarb") timestamp — st.audio's native
    controls only show whole seconds, not precise enough for this. dom_id
    must be unique per call on the page (e.g. the row's own id)."""
    st.components.v1.html(
        f"""
        <div style="font-family: -apple-system, sans-serif;">
          <audio id="audio_{dom_id}" controls style="width:100%;" src="{url}"></audio>
          <div style="margin-top:6px; font-variant-numeric: tabular-nums;
                      font-size:1.05em; color:#444;">
            <span id="time_{dom_id}">00:00.000</span>
            / <span id="dur_{dom_id}">00:00.000</span>
          </div>
        </div>
        <script>
          (function() {{
            const audio = document.getElementById("audio_{dom_id}");
            const timeEl = document.getElementById("time_{dom_id}");
            const durEl = document.getElementById("dur_{dom_id}");
            function fmt(s) {{
              if (!isFinite(s)) return "00:00.000";
              const m = Math.floor(s / 60);
              const sec = (s - m * 60).toFixed(3).padStart(6, "0");
              return String(m).padStart(2, "0") + ":" + sec;
            }}
            function tick() {{
              timeEl.textContent = fmt(audio.currentTime);
              requestAnimationFrame(tick);
            }}
            audio.addEventListener("loadedmetadata", function() {{
              durEl.textContent = fmt(audio.duration);
            }});
            requestAnimationFrame(tick);
          }})();
        </script>
        """,
        height=height,
    )

def extract_frame_at(src_path_or_url: str, timestamp: float) -> bytes | None:
    """Extract one full (uncropped) frame as JPEG bytes — for confirming an
    anchor's exact frame on an already-processed video (local path or R2
    URL; ffmpeg reads both natively). No crop, unlike extract_preview_frame,
    which is for eyeballing framing on a raw source before encoding."""
    with tempfile.NamedTemporaryFile(suffix=".jpg", delete=False) as tmp:
        out_path = tmp.name
    cmd = [
        "ffmpeg", "-y", "-ss", str(timestamp), "-i", src_path_or_url,
        "-frames:v", "1", "-update", "1", "-q:v", "3",
        out_path,
    ]
    try:
        result = subprocess.run(cmd, capture_output=True, timeout=30)
        if result.returncode != 0:
            return None
        return Path(out_path).read_bytes()
    except subprocess.TimeoutExpired:
        return None
    finally:
        Path(out_path).unlink(missing_ok=True)

def extract_preview_frame(src_path: str, crop_w: int, crop_h: int, crop_x: int, crop_y: int, timestamp: float) -> bytes | None:
    """Extract one cropped preview frame as JPEG bytes, for eyeballing before a full encode."""
    with tempfile.NamedTemporaryFile(suffix=".jpg", delete=False) as tmp:
        out_path = tmp.name
    cmd = [
        "ffmpeg", "-y", "-ss", str(timestamp), "-i", src_path,
        "-frames:v", "1", "-update", "1",
        "-vf", f"crop={crop_w}:{crop_h}:{crop_x}:{crop_y}",
        out_path,
    ]
    try:
        result = subprocess.run(cmd, capture_output=True, timeout=30)
        if result.returncode != 0:
            return None
        return Path(out_path).read_bytes()
    except subprocess.TimeoutExpired:
        return None
    finally:
        Path(out_path).unlink(missing_ok=True)

def encode_video(
    src_path: str, out_path: str, crop_w: int, crop_h: int, crop_x: int, crop_y: int,
    target_height: int, trim_start: float, trim_duration: float | None, strip_audio: bool,
) -> bool:
    scale_w = max(round((crop_w / crop_h) * target_height / 2) * 2, 2)  # even width, h264-friendly
    vf = f"crop={crop_w}:{crop_h}:{crop_x}:{crop_y},scale={scale_w}:{target_height}"
    cmd = ["ffmpeg", "-y"]
    if trim_start:
        cmd += ["-ss", str(trim_start)]
    cmd += ["-i", src_path]
    if trim_duration:
        cmd += ["-t", str(trim_duration)]
    cmd += [
        "-vf", vf,
        "-c:v", "libx264", "-crf", "24", "-preset", "medium",
        "-maxrate", "2M", "-bufsize", "4M",
        "-movflags", "+faststart",
    ]
    if strip_audio:
        cmd += ["-an"]
    cmd += [out_path]
    result = subprocess.run(cmd, capture_output=True, timeout=600)
    return result.returncode == 0

def extract_poster(video_path: str, out_path: str, timestamp: float = 1.0) -> bool:
    cmd = ["ffmpeg", "-y", "-ss", str(timestamp)]
    if video_path.startswith(("http://", "https://")):
        # r2.dev refuses some default user agents (403).
        cmd += ["-user_agent", "Mozilla/5.0"]
    cmd += ["-i", video_path,
            "-frames:v", "1", "-update", "1", "-q:v", "3", out_path]
    result = subprocess.run(cmd, capture_output=True, timeout=30)
    return result.returncode == 0

def upload_asset_to_r2(local_path: str, r2_key: str, content_type: str) -> str:
    """Upload a file already on disk (video/poster output from ffmpeg).

    Also records its size in media_asset (see media_assets.py) — every upload
    goes through this function or upload_bytes_to_r2, so no path can skip it.
    """
    get_r2_client().upload_file(
        local_path, R2_BUCKET, r2_key, ExtraArgs={"ContentType": content_type}
    )
    url = f"{R2_PUBLIC_BASE}/{r2_key}"
    record_media_asset(
        get_client(), MediaAsset(url, os.path.getsize(local_path), content_type))
    return url

def upload_bytes_to_r2(data: bytes, r2_key: str, content_type: str) -> str:
    """Upload in-memory bytes straight from a Streamlit file_uploader — no
    temp file needed (unlike upload_asset_to_r2, which is for ffmpeg output
    that's already on disk). Records the size in media_asset, like
    upload_asset_to_r2."""
    get_r2_client().put_object(
        Bucket=R2_BUCKET, Key=r2_key, Body=data, ContentType=content_type
    )
    url = f"{R2_PUBLIC_BASE}/{r2_key}"
    record_media_asset(get_client(), MediaAsset(url, len(data), content_type))
    return url

def list_r2_keys(prefix: str) -> set[str]:
    """Every object key under [prefix] in the bucket (paginated)."""
    keys: set[str] = set()
    for page in get_r2_client().get_paginator("list_objects_v2").paginate(
            Bucket=R2_BUCKET, Prefix=prefix):
        keys.update(obj["Key"] for obj in page.get("Contents", []))
    return keys

# ── Helpers ───────────────────────────────────────────────────────────────────

def duration_from_bytes(data: bytes) -> int | None:
    try:
        audio = MP3(io.BytesIO(data))
        return round(audio.info.length)
    except Exception:
        return None

def card_image_key(movement_id: int, name: str, ext: str, now: datetime) -> str:
    """R2 key for a movement's learning-card image. A new key on every change:
    the app caches media by URL, so reusing a key would never refresh phones
    that already have the old image."""
    return (f"{R2_VIDEO_POSTER_PREFIX}{movement_id}-{slugify(name)}"
            f"-card-{now:%Y%m%d%H%M%S}{ext}")

def slugify(text: str) -> str:
    """Lower-case, spaces to underscores, strip non-alphanumeric."""
    return re.sub(r"[^a-z0-9_]", "", text.lower().replace(" ", "_"))

def guess_movement_type_id(filename: str, types_df: pd.DataFrame) -> int | None:
    """Matches a filename's leading track number (e.g. '04 Shena...') against
    a movement_type key with the same numeric prefix (e.g. '04_shena...'),
    per Sirvan's numbered master recording list (migration 0025)."""
    m = re.match(r"^\s*(\d+)", Path(filename).stem)
    if not m or types_df.empty or "key" not in types_df.columns:
        return None
    prefix = f"{int(m.group(1)):02d}_"
    match = types_df[types_df["key"].str.startswith(prefix)]
    return int(match.iloc[0]["id"]) if not match.empty else None

def exercise_label(row: pd.Series, reps: int | None) -> str:
    """[reps] comes from the default Morshed's recording (recording_reps) —
    not exercise.repetitions, which no longer matches the recordings."""
    return f"{row['name']}  ·  {reps if reps is not None else '?'} reps"

def default_recording_lookup():
    """Returns movement_type_id -> the recording a first-time user hears
    (the default Morshed's, else the first recorded), or None."""
    tracks_df = load_movement_audio_tracks()
    tracks = ([] if tracks_df.empty else
              tracks_df.astype(object).where(tracks_df.notna(), None).to_dict("records"))
    morsheds = load_morsheds()
    default_id = None
    if not morsheds.empty and "is_default" in morsheds.columns:
        default_id = next((int(r["id"]) for _, r in morsheds.iterrows()
                           if bool(r["is_default"])), None)
    return lambda type_id: default_recording(
        int(type_id) if pd.notna(type_id) else None, tracks, default_id)

def recording_reps_of(recording: dict | None) -> int | None:
    reps = recording.get("repetitions_default") if recording else None
    return int(reps) if reps is not None else None

def recording_label(row: pd.Series) -> str:
    """Label for one of possibly several exercise rows under the same movement
    (e.g. legacy near-duplicates like Mile Aram's 59/60/61). Exercise no
    longer carries author/duration — that now lives on movement_audio_track,
    resolved at play time independently of which exercise row is chosen here
    — so id is the only reliable way left to tell rows apart."""
    reps = int(row["repetitions"]) if pd.notna(row.get("repetitions")) else "?"
    return f"exercise {int(row['id'])}  ·  {reps} reps"

# ── Savers ────────────────────────────────────────────────────────────────────

def _changed_rows(
    original: pd.DataFrame, edited: pd.DataFrame, editable_cols: list[str]
) -> list[dict]:
    patches = []
    for _, erow in edited.iterrows():
        orow = original[original["id"] == erow["id"]]
        if orow.empty:
            continue
        patch = {}
        for col in editable_cols:
            nv = erow[col] if pd.notna(erow[col]) and str(erow[col]).strip() != "" else None
            ov = orow.iloc[0][col] if col in orow.columns else None
            ov = ov if pd.notna(ov) and str(ov).strip() != "" else None  # type: ignore[assignment]
            if nv != ov:
                patch[col] = nv
        if patch:
            patches.append({"id": int(erow["id"]), **patch})
    return patches

def save_rows(table: str, patches: list[dict]) -> int:
    db = get_client()
    for p in patches:
        row_id = p.pop("id")
        db.table(table).update(p).eq("id", row_id).execute()
    return len(patches)

# ─────────────────────────────────────────────────────────────────────────────
# Tab: Movements
#
# Everything about one physical movement, in one place: its own fields
# (name/title_fa/gloss), its video (was the standalone "Video Upload" tab),
# its photo/media (was most of "Movement Media" — its thumbnail-grid overview
# was dropped, nothing read it for editing purposes), and its info-page
# content (the rest of "Movement Media"). Audio/recording fields live on
# Recordings instead (migration 0034 dropped the legacy per-exercise audio
# columns this tab used to also show).
#
# Selection-driven, same interaction as Recordings: select exactly one
# movement to load its full edit panel below the table; select more than one
# and only bulk-delete is offered (the panels below are single-movement by
# nature — video encoding state, the info-page form, etc. all key off one id).
# ─────────────────────────────────────────────────────────────────────────────

def _render_movement_details_form(movement_id: int, mov_row: pd.Series) -> None:
    st.markdown("**Details**")
    with st.form(f"movement_edit_form_{movement_id}"):
        name = st.text_input("Name", value=mov_row.get("name") or "")
        title_fa = st.text_input("Farsi title", value=mov_row.get("title_fa") or "")
        gloss = st.text_area("Gloss", value=mov_row.get("gloss") or "", height=80)
        if st.form_submit_button("💾 Save details"):
            get_client().table("movement").update({
                # Never write a blank name — movement.name is required.
                "name": name.strip() or mov_row.get("name"),
                "title_fa": title_fa.strip() or None,
                "gloss": gloss.strip() or None,
            }).eq("id", movement_id).execute()
            st.success("Saved.")
            bust_cache()
            st.rerun()


def _render_movement_video_section(movement_id: int, mov_row: pd.Series) -> None:
    st.markdown("**Video**")
    st.caption(
        "Upload a raw source clip and publish it as this movement's demonstration "
        "video (stored on Cloudflare R2), scaled down to a smaller size. Defaults "
        "to the source's original framing (no crop) — like watching a normal "
        "video, not a portrait reel. Narrow the crop width below only if this "
        "clip needs it (e.g. to trim empty space beside the subject); preview "
        "before committing."
    )

    if (mov_row.get("media_type") or "none") == "video" and mov_row.get("media_src"):
        st.caption("Current video:")
        try:
            st.video(mov_row["media_src"])
        except Exception:
            st.caption(f"Video URL: {mov_row['media_src']}")

        st.markdown('**Video anchor — "sarzarb"/main beat**')
        st.caption(
            "The player's scrubber only shows whole seconds, which isn't "
            "precise enough — nudge the timestamp below in ~1-frame steps "
            "and check the preview frame until it's exactly on the beat "
            "(e.g. the bottom of a push-up), then save."
        )
        current_anchor_ms = mov_row.get("video_anchor_ms")
        default_anchor_s = float(current_anchor_ms) / 1000 if pd.notna(current_anchor_ms) else 0.0
        anchor_col1, anchor_col2 = st.columns([2, 1])
        cur_anchor_s = anchor_col1.number_input(
            "Anchor (s)", min_value=0.0, value=default_anchor_s, step=1 / 30,
            format="%.3f", key=f"cur_vid_anchor_s_{movement_id}",
        )
        anchor_col2.markdown(f"**{format_mmss(cur_anchor_s)}**")
        if st.button("🔍 Preview frame", key=f"cur_vid_anchor_preview_btn_{movement_id}"):
            frame = extract_frame_at(mov_row["media_src"], cur_anchor_s)
            if frame:
                st.image(frame, caption=f"Frame @ {format_mmss(cur_anchor_s)}", width=300)
            else:
                st.error("Preview extraction failed.")
        if st.button("💾 Save anchor", type="primary", key=f"cur_vid_anchor_save_btn_{movement_id}"):
            anchor_ms = round(cur_anchor_s * 1000)
            try:
                if mov_row.get("video_id"):
                    get_client().table("video").update(
                        {"video_anchor_ms": anchor_ms}
                    ).eq("id", int(mov_row["video_id"])).execute()
                get_client().table("movement").update(
                    {"video_anchor_ms": anchor_ms}
                ).eq("id", movement_id).execute()
            except Exception as e:
                st.error(f"Save failed: {e}")
            else:
                st.success(f"Anchor saved: {format_mmss(cur_anchor_s)}")
                bust_cache()

    # Session-state keys namespaced by movement_id — switching which movement
    # is selected must not leak a previous movement's staged/encoded video
    # into this one's panel.
    encoded_key   = f"vid_encoded_path_{movement_id}"
    poster_key_ss = f"vid_poster_path_{movement_id}"
    out_info_key  = f"vid_out_info_{movement_id}"
    file_size_key = f"vid_file_size_{movement_id}"
    src_name_key  = f"vid_src_name_{movement_id}"

    uploaded = st.file_uploader(
        "Source video (raw clip, any resolution)", type=["mp4", "mov", "mkv"],
        key=f"vid_uploader_{movement_id}",
    )
    if not uploaded:
        return

    # ffmpeg needs a real file on disk — persist the upload to a stable temp path.
    tmp_dir = Path(tempfile.gettempdir()) / "pahlevani_admin_video"
    tmp_dir.mkdir(exist_ok=True)
    src_path = tmp_dir / f"src_{movement_id}_{uploaded.name}"
    if not src_path.exists() or st.session_state.get(src_name_key) != uploaded.name:
        src_path.write_bytes(uploaded.getvalue())
        st.session_state[src_name_key] = uploaded.name
        st.session_state.pop(encoded_key, None)  # new source invalidates any prior encode

    info = probe_video(str(src_path))
    if not info:
        st.error("Could not read this video (ffprobe failed). Is ffmpeg installed and the file valid?")
        return
    src_w, src_h, src_duration = info["width"], info["height"], info["duration"]
    st.caption(f"Source: {src_w}×{src_h}, {src_duration:.1f}s")

    st.subheader("Crop (optional)")
    default_crop_w = src_w  # full width by default — preserve the source's own aspect ratio
    col1, col2, col3 = st.columns(3)
    crop_w = col1.number_input(
        "Crop width (px)", min_value=100, max_value=src_w, value=default_crop_w, step=10,
        key=f"vid_crop_w_{movement_id}",
    )
    crop_x = col2.number_input(
        "Crop x-offset (px)", min_value=0, max_value=max(src_w - crop_w, 0),
        value=min(max((src_w - crop_w) // 2, 0), max(src_w - crop_w, 0)), step=10,
        key=f"vid_crop_x_{movement_id}",
    )
    preview_t = col3.number_input(
        "Preview timestamp (s)", min_value=0.0, max_value=max(src_duration - 0.1, 0.0),
        value=min(5.0, max(src_duration - 0.1, 0.0)), step=1.0,
        key=f"vid_preview_t_{movement_id}",
    )
    crop_h = src_h  # full source height — every crop used so far keeps full height

    if st.button("🔍 Preview crop", key=f"vid_preview_btn_{movement_id}"):
        frame = extract_preview_frame(str(src_path), int(crop_w), int(crop_h), int(crop_x), 0, preview_t)
        if frame:
            st.image(frame, caption=f"Preview @ {preview_t}s — {int(crop_w)}×{int(crop_h)}", width=300)
        else:
            st.error("Preview extraction failed.")

    st.subheader("Trim & output")
    col4, col5, col6 = st.columns(3)
    trim_start = col4.number_input(
        "Trim start (s)", min_value=0.0, max_value=src_duration, value=0.0, step=1.0,
        key=f"vid_trim_start_{movement_id}",
    )
    trim_end = col5.number_input(
        "Trim end (s, 0 = full length)", min_value=0.0, max_value=src_duration, value=0.0, step=1.0,
        key=f"vid_trim_end_{movement_id}",
    )
    target_height = col6.number_input(
        "Output height (px)", min_value=240, max_value=1920, value=720, step=60,
        key=f"vid_target_h_{movement_id}",
    )
    strip_audio = st.checkbox("Strip audio", value=True, key=f"vid_strip_audio_{movement_id}")

    if st.button("🚀 Process", type="primary", key=f"vid_process_btn_{movement_id}"):
        trim_duration = (trim_end - trim_start) if trim_end > trim_start else None
        out_path = tmp_dir / f"out_{movement_id}.mp4"
        poster_path = tmp_dir / f"poster_{movement_id}.jpg"
        with st.spinner("Encoding…"):
            ok = encode_video(
                str(src_path), str(out_path), int(crop_w), int(crop_h), int(crop_x), 0,
                int(target_height), trim_start, trim_duration, strip_audio,
            )
        if not ok:
            st.error("ffmpeg encode failed.")
        else:
            out_info = probe_video(str(out_path))
            with st.spinner("Extracting poster…"):
                extract_poster(str(out_path), str(poster_path))
            st.session_state[encoded_key] = str(out_path)
            st.session_state[poster_key_ss] = str(poster_path)
            st.session_state[out_info_key] = out_info
            st.session_state[file_size_key] = out_path.stat().st_size

    if st.session_state.get(encoded_key):
        out_info = st.session_state[out_info_key]
        file_size = st.session_state[file_size_key]
        st.success(
            f"Encoded: {out_info.get('width')}×{out_info.get('height')}, "
            f"{out_info.get('duration', 0):.1f}s, {file_size / 1_000_000:.1f}MB"
        )
        st.video(st.session_state[encoded_key])

        st.markdown('**Video anchor — "sarzarb"/main beat**')
        st.caption(
            "The player's scrubber only shows whole seconds — nudge in "
            "~1-frame steps and check the preview frame until it's exactly "
            "on the beat (e.g. the bottom of a push-up)."
        )
        anchor_col1, anchor_col2 = st.columns([2, 1])
        anchor_s = anchor_col1.number_input(
            "Anchor (s)", min_value=0.0, max_value=float(out_info.get("duration") or 999.0),
            value=0.0, step=1 / 30, format="%.3f", key=f"vid_anchor_s_{movement_id}",
        )
        anchor_col2.markdown(f"**{format_mmss(anchor_s)}**")
        if st.button("🔍 Preview frame", key=f"vid_anchor_preview_btn_{movement_id}"):
            frame = extract_frame_at(st.session_state[encoded_key], anchor_s)
            if frame:
                st.image(frame, caption=f"Frame @ {format_mmss(anchor_s)}", width=300)
            else:
                st.error("Preview extraction failed.")

        if st.button(
            "✅ Confirm — upload to R2 & link to movement", type="primary",
            key=f"vid_confirm_btn_{movement_id}",
        ):
            slug = slugify(mov_row.get("name") or f"movement-{movement_id}")
            video_key = f"{R2_VIDEO_PREFIX}{movement_id}-{slug}.mp4"
            poster_key = f"{R2_VIDEO_POSTER_PREFIX}{movement_id}-{slug}.jpg"
            try:
                video_anchor_ms = round(anchor_s * 1000)
                with st.spinner("Uploading to R2…"):
                    video_url = upload_asset_to_r2(
                        st.session_state[encoded_key], video_key, "video/mp4"
                    )
                    poster_url = upload_asset_to_r2(
                        st.session_state[poster_key_ss], poster_key, "image/jpeg"
                    )

                    video_row = get_client().table("video").insert({
                        "url": video_url,
                        "poster_url": poster_url,
                        "width": out_info.get("width"),
                        "height": out_info.get("height"),
                        "duration_seconds": out_info.get("duration"),
                        "file_size_bytes": file_size,
                        "format": "h264/mp4",
                        "video_anchor_ms": video_anchor_ms,
                    }).execute().data[0]

                    get_client().table("movement").update({
                        "media_type": "video",
                        "media_src": video_url,
                        "media_poster": poster_url,
                        "video_id": video_row["id"],
                        # Write-through copy — the app reads movement directly
                        # and never joins video (see migration 0012).
                        "video_anchor_ms": video_anchor_ms,
                    }).eq("id", movement_id).execute()
            except Exception as e:
                st.error(f"Upload failed: {e}")
            else:
                st.success(f"✅ Video uploaded and linked to **{mov_row.get('name')}**.")
                for key in (encoded_key, poster_key_ss, out_info_key, file_size_key):
                    st.session_state.pop(key, None)
                bust_cache()
                st.rerun()


def _save_card_image(movement_id: int, mov_row: pd.Series, url: str) -> None:
    """Points the movement's still (and its video row's poster) at [url]; the
    video itself and the media type are left alone."""
    get_client().table("movement").update(
        {"media_poster": url}).eq("id", movement_id).execute()
    video_id = mov_row.get("video_id")
    if video_id is not None and not pd.isna(video_id):
        get_client().table("video").update(
            {"poster_url": url}).eq("id", int(video_id)).execute()


def _render_movement_card_image_section(movement_id: int, mov_row: pd.Series) -> None:
    """The still the app's learning card shows (with its "video coming soon"
    label) — for a video move, its poster. Pick a frame from the video or
    upload an image; the video is never changed."""
    st.markdown("**Card image** (the still on the learning card)")
    if (mov_row.get("media_type") or "none") != "video" or not mov_row.get("media_src"):
        st.caption("Only for moves with a video — a photo move's photo is its "
                   "card image (change it under Movement info below).")
        return

    cur_poster = mov_row.get("media_poster") or ""
    if cur_poster:
        st.image(cur_poster, caption="Current card image", width=280)
    else:
        st.info("No card image yet — the app shows the pahlevan illustration.")

    name = mov_row.get("name") or f"movement-{movement_id}"
    frame_key = f"card_frame_path_{movement_id}"
    tab_frame, tab_upload = st.tabs(["🎞️ Frame from the video", "📤 Upload image"])

    with tab_frame:
        seconds = st.number_input(
            "Second in the video", min_value=0.0, value=1.0, step=0.5,
            key=f"card_frame_s_{movement_id}",
        )
        if st.button("🎞️ Preview frame", key=f"card_frame_prev_{movement_id}"):
            out = Path(tempfile.mkdtemp()) / f"card_{movement_id}.jpg"
            with st.spinner("Grabbing the frame…"):
                ok = extract_poster(mov_row["media_src"], str(out), float(seconds))
            if ok:
                st.session_state[frame_key] = str(out)
            else:
                st.error("Could not grab a frame there — is the second inside the video?")
        frame = st.session_state.get(frame_key)
        if frame:
            st.image(frame, caption="Preview", width=280)
            if st.button("✅ Use this frame", type="primary",
                         key=f"card_frame_use_{movement_id}"):
                try:
                    url = upload_asset_to_r2(
                        frame, card_image_key(movement_id, name, ".jpg", datetime.now()),
                        "image/jpeg")
                    _save_card_image(movement_id, mov_row, url)
                except Exception as e:
                    st.error(f"Save failed: {e}")
                else:
                    st.session_state.pop(frame_key, None)
                    st.success("✅ Card image saved.")
                    bust_cache()
                    st.rerun()

    with tab_upload:
        uploaded = st.file_uploader(
            "Choose image (jpg / png / webp)", type=["jpg", "jpeg", "png", "webp"],
            key=f"card_upload_{movement_id}",
        )
        if uploaded:
            st.image(uploaded, caption="Preview", width=280)
            ext = Path(uploaded.name).suffix.lower()
            mime = {".png": "image/png", ".webp": "image/webp"}.get(ext, "image/jpeg")
            if st.button("Upload & use", type="primary", key=f"card_upload_btn_{movement_id}"):
                try:
                    url = upload_bytes_to_r2(
                        uploaded.getvalue(),
                        card_image_key(movement_id, name, ext, datetime.now()), mime)
                    _save_card_image(movement_id, mov_row, url)
                except Exception as e:
                    st.error(f"Upload failed: {e}")
                else:
                    st.success("✅ Card image saved.")
                    bust_cache()
                    st.rerun()


def _render_movement_photo_section(movement_id: int, mov_row: pd.Series) -> None:
    st.markdown("**Movement info**")
    cur_type = mov_row.get("media_type") or "none"
    cur_src  = mov_row.get("media_src")  or ""
    cur_post = mov_row.get("media_poster") or ""

    if cur_type == "photo" and cur_src:
        st.image(cur_src, caption="Current photo", width=280)
    elif cur_type == "video" and cur_src:
        try:
            st.video(cur_src)
        except Exception:
            st.caption(f"Video URL: {cur_src}")
    else:
        st.info("No media currently assigned to this movement.")

    tab_upload, tab_url, tab_clear = st.tabs(["📤 Upload image", "🔗 Set URL", "🗑️ Clear"])

    with tab_upload:
        uploaded = st.file_uploader(
            "Choose image (jpg / png / webp)",
            type=["jpg", "jpeg", "png", "webp"],
            key=f"mm_uploader_{movement_id}",
        )
        if uploaded:
            st.image(uploaded, caption="Preview", width=280)
            ext = Path(uploaded.name).suffix.lower()
            mime_map = {".jpg": "image/jpeg", ".jpeg": "image/jpeg",
                        ".png": "image/png", ".webp": "image/webp"}
            mime = mime_map.get(ext, "image/jpeg")
            slug = slugify(mov_row.get("name") or f"movement-{movement_id}")
            r2_key = f"{R2_IMAGE_MOVEMENT_PREFIX}{movement_id}-{slug}{ext}"
            st.caption(f"Will upload to R2: `{r2_key}`")

            if st.button("Upload & save", type="primary", key=f"mm_up_btn_{movement_id}"):
                data = uploaded.getvalue()
                try:
                    with st.spinner("Uploading…"):
                        url = upload_bytes_to_r2(data, r2_key, mime)
                        get_client().table("movement").update(
                            {"media_type": "photo", "media_src": url, "media_poster": None}
                        ).eq("id", movement_id).execute()
                    st.success(
                        f"✅ Photo uploaded and linked to **{mov_row.get('name')}**."
                    )
                    bust_cache()
                    st.rerun()
                except Exception as e:
                    st.error(f"Upload failed: {e}")

    with tab_url:
        url_type = st.radio(
            "Media type", ["photo", "video"],
            index=0 if cur_type != "video" else 1,
            key=f"mm_url_type_{movement_id}",
        )
        url_input    = st.text_input("Media URL", value=cur_src,  key=f"mm_url_in_{movement_id}")
        poster_input = st.text_input(
            "Poster image URL (video only)", value=cur_post, key=f"mm_post_in_{movement_id}"
        )
        if st.button("Save URL", type="primary", key=f"mm_url_btn_{movement_id}"):
            get_client().table("movement").update({
                "media_type":   url_type,
                "media_src":    url_input.strip() or None,
                "media_poster": poster_input.strip() or None,
            }).eq("id", movement_id).execute()
            st.success("✅ Saved.")
            bust_cache()
            st.rerun()

    with tab_clear:
        st.warning("This removes the media link from the movement (the file in Storage is kept).")
        if st.button("Clear media", type="secondary", key=f"mm_clr_btn_{movement_id}"):
            get_client().table("movement").update(
                {"media_type": "none", "media_src": None, "media_poster": None}
            ).eq("id", movement_id).execute()
            st.success("Cleared.")
            bust_cache()
            st.rerun()


def _render_movement_info_section(movement_id: int) -> None:
    st.markdown("**Info page content**")
    st.caption(
        "Shown on the in-app move info page, the learning sheet and the "
        "player. The media shown there is whatever you set in the Video/Photo "
        "sections above — nothing extra to upload here. Every field is "
        "optional: the app hides a section that has no content."
    )
    info_map = load_movement_info()
    cur_info = info_map.get(int(movement_id), {})
    content = LearningContent.from_row(cur_info)
    with st.form(f"movement_info_{movement_id}"):
        desc = st.text_area(
            "Description",
            value=cur_info.get("description") or "",
            height=160,
            help="How to perform the move — cues, technique, breathing, etc.",
        )
        cues_text = st.text_area(
            f"Pay attention to (up to {MAX_CUES} lines)",
            value=text_from_lines(content.cues),
            height=100,
            help="One short point per line. Shown in the player under the "
            "video and on the learning sheet. Leave empty to hide.",
        )
        steps_text = st.text_area(
            "Steps (one per line)",
            value=text_from_lines(content.steps),
            height=120,
            help="Numbered how-to steps on the learning card. Leave empty to hide.",
        )
        st.caption(
            "Variations — Lighter → Harder, lightest first. Clear a row's "
            "name to remove it. Leave the table empty to hide the selector."
        )
        variation_rows = st.data_editor(
            pd.DataFrame(
                [v.to_json() for v in content.variations],
                columns=["name", "level", "reps"],
            ),
            num_rows="dynamic",
            use_container_width=True,
            key=f"movement_variations_{movement_id}",
            column_config={
                "name": st.column_config.TextColumn("Name", required=True),
                "level": st.column_config.TextColumn(
                    "Level", help='Short label, e.g. "EASIER · 4 KG"'
                ),
                "reps": st.column_config.NumberColumn(
                    "Reps", min_value=0, step=1, format="%d"
                ),
            },
        )
        if st.form_submit_button("💾 Save info"):
            try:
                new_content = LearningContent(
                    cues=lines_from_text(cues_text),
                    steps=lines_from_text(steps_text),
                    variations=variations_from_rows(
                        variation_rows.to_dict("records")
                    ),
                )
                payload = new_content.to_payload()
            except ValueError as e:
                st.error(str(e))
                return
            try:
                get_client().table("movement_info").upsert(
                    {
                        "movement_id": int(movement_id),
                        "description": desc.strip() or None,
                        **payload,
                    },
                    on_conflict="movement_id",
                ).execute()
                load_movement_info.clear()
                st.success("Saved move info.")
            except Exception as e:
                st.error(
                    f"Could not save (are migrations 0005 and 0042 applied?): {e}"
                )


def tab_movements():
    st.header("Movements")
    st.caption(
        "Select a movement below to edit everything about it — details, "
        "video, photo, and info-page content. Select more than one to "
        "delete them together."
    )

    if st.button("↺ Reload", key="rel_movements_tab"):
        bust_cache()

    with st.form("add_movement_form", clear_on_submit=True):
        st.markdown("**Add a movement**")
        new_name = st.text_input("Name")
        if st.form_submit_button("＋ Add movement") and new_name.strip():
            get_client().table("movement").insert({"name": new_name.strip()}).execute()
            bust_cache()
            st.rerun()

    st.divider()

    df = load_movements()
    if df.empty:
        st.warning("No movements found.")
        return

    show = [c for c in ["id", "name", "title_fa", "gloss", "media_type"] if c in df.columns]
    event = st.dataframe(
        df[show],
        column_config={
            "id":         st.column_config.NumberColumn("ID", width=55),
            "name":       st.column_config.TextColumn("Name", width=190),
            "title_fa":   st.column_config.TextColumn("Farsi title", width=190),
            "gloss":      st.column_config.TextColumn("Gloss", width=220),
            "media_type": st.column_config.TextColumn("Media", width=90),
        },
        use_container_width=True, hide_index=True,
        on_select="rerun", selection_mode="multi-row", key="movements_select",
    )
    selected_idx = event.selection.rows if event and event.selection else []

    filled = df["title_fa"].notna().sum() if "title_fa" in df.columns else 0
    st.caption(f"Farsi titles: **{filled} / {len(df)}**")
    st.progress(filled / len(df) if len(df) else 0)

    if len(selected_idx) == 1:
        mov_row = df.iloc[selected_idx[0]]
        movement_id = int(mov_row["id"])
        st.divider()
        st.subheader(f"Editing: {mov_row.get('name') or f'id {movement_id}'}")

        _render_movement_details_form(movement_id, mov_row)
        st.divider()
        _render_movement_video_section(movement_id, mov_row)
        st.divider()
        _render_movement_card_image_section(movement_id, mov_row)
        st.divider()
        _render_movement_photo_section(movement_id, mov_row)
        st.divider()
        _render_movement_info_section(movement_id)
    elif len(selected_idx) > 1:
        st.divider()
        st.caption(
            f"{len(selected_idx)} movements selected — deselect down to one "
            "to edit; delete works on this multi-selection."
        )

    if selected_idx:
        st.divider()
        ids_to_delete = [int(df.iloc[i]["id"]) for i in selected_idx]
        names = ", ".join(
            str(df.iloc[i].get("name") or f"id {df.iloc[i]['id']}") for i in selected_idx
        )
        st.warning(
            f"⚠️ Delete {len(ids_to_delete)} movement(s) ({names})? This "
            "cannot be undone, and will fail for any movement still "
            "referenced by an exercise (remove those first)."
        )
        confirm_delete = st.checkbox(
            f"I understand this permanently deletes {len(ids_to_delete)} movement(s)",
            key="mov_delete_confirm",
        )
        if st.button(
            f"🗑️ Delete {len(ids_to_delete)} movement(s)",
            key="del_movements", disabled=not confirm_delete,
        ):
            errors = []
            for mid in ids_to_delete:
                try:
                    get_client().table("movement").delete().eq("id", mid).execute()
                except Exception as e:
                    errors.append(f"id {mid}: {e}")
            if errors:
                st.error(
                    "Some deletions failed (likely still referenced by "
                    "exercises):\n" + "\n".join(errors)
                )
            else:
                st.success(f"Deleted {len(ids_to_delete)} movement(s).")
            bust_cache()
            st.rerun()

# ─────────────────────────────────────────────────────────────────────────────
# Tab: Sessions
# ─────────────────────────────────────────────────────────────────────────────

_SB_ITEMS            = "sb_items"           # list[{exercise_id, reps_to_do, is_tracked, uid}]
_SB_META             = "sb_meta"            # {title, title_fa, description, difficulty, home_position, needs_meel}
_SB_MODE             = "sb_mode"            # "new" | "edit"
_SB_SID              = "sb_sid"             # session id being edited
_SB_PENDING_OP       = "sb_pending_op"      # deferred remove op applied before next render
_SB_PENDING_REORDER  = "sb_pending_reorder" # deferred {"from": i, "to": j} applied before position widgets render
_SB_PENDING_RESET    = "sb_pending_reset"   # deferred metadata reset applied before text_inputs

def _as_bool(value) -> bool:
    if value is None or (isinstance(value, float) and pd.isna(value)):
        return False
    return bool(value)

def _sb_reset():
    # Directly set widget state so the fields visibly clear on the next render.
    st.session_state["sb_title"]   = ""
    st.session_state["sb_titlefa"] = ""
    st.session_state["sb_desc"]    = ""
    st.session_state["sb_diff"]    = 2
    st.session_state["sb_home"]    = None
    st.session_state["sb_meel"]    = False
    _clear_rep_keys()
    st.session_state[_SB_ITEMS] = []
    st.session_state[_SB_META]  = {"title": "", "title_fa": "", "description": "", "difficulty": 2,
                                   "home_position": None, "needs_meel": False}
    st.session_state[_SB_SID]   = None

def _clear_rep_keys():
    for key in list(st.session_state.keys()):
        if key.startswith("reps_"):
            del st.session_state[key]

def tab_sessions():
    st.header("Sessions")
    st.caption("View, create, edit, and remove training sessions.")

    if st.button("↺ Reload", key="rel_sessions"):
        bust_cache()

    sessions = load_sessions()

    # ── Overview ───────────────────────────────────────────────────────────
    if not sessions.empty:
        items_df = load_items()
        counts = (
            items_df.groupby("training_session_id").size()
            if not items_df.empty else pd.Series(dtype=int)
        )
        overview = sessions[["id", "title", "title_fa", "difficulty"]].copy()
        overview["items"] = overview["id"].map(counts).fillna(0).astype(int)
        st.dataframe(
            overview,
            column_config={
                "id":         st.column_config.NumberColumn("ID", width=55),
                "title":      st.column_config.TextColumn("Title", width=220),
                "title_fa":   st.column_config.TextColumn("Farsi title", width=200),
                "difficulty": st.column_config.NumberColumn("Difficulty", width=90),
                "items":      st.column_config.NumberColumn("Items", width=70),
            },
            use_container_width=True, hide_index=True,
        )
    else:
        st.info("No sessions yet — create one below.")

    st.divider()

    exercises = load_exercises()
    if exercises.empty:
        st.warning("No exercises in the database yet.")
        return

    # ── Mode selector ─────────────────────────────────────────────────────────
    mode = st.radio("", ["Create new session", "Edit existing session"], horizontal=True, key="sb_mode_radio")

    if mode == "Edit existing session":
        if sessions.empty:
            st.warning("No sessions yet.")
            return
        opts = {f"{r['title']}  (id {sid})": sid for sid, r in sessions.set_index("id").iterrows()}
        chosen = st.selectbox("Select session to edit", list(opts.keys()), key="sb_sess_select")
        sid = opts[chosen]

        if st.session_state.get(_SB_SID) != sid:
            _clear_rep_keys()
            s_row = sessions[sessions["id"] == sid].iloc[0]
            items_df = load_items()
            session_items = items_df[items_df["training_session_id"] == sid].sort_values("position")
            def _str(val): return "" if (val is None or (isinstance(val, float) and pd.isna(val))) else str(val)
            _title   = _str(s_row.get("title"))
            _titlefa = _str(s_row.get("title_fa"))
            _desc    = _str(s_row.get("description"))
            _diff    = int(s_row.get("difficulty") or 2)
            _home    = s_row.get("home_position")
            _home    = None if _home is None or pd.isna(_home) else int(_home)
            _meel    = _as_bool(s_row.get("needs_meel"))
            # Directly set widget state BEFORE the widgets render so the fields
            # reflect the newly selected session without needing an extra rerun.
            st.session_state["sb_title"]   = _title
            st.session_state["sb_titlefa"] = _titlefa
            st.session_state["sb_desc"]    = _desc
            st.session_state["sb_diff"]    = _diff
            st.session_state["sb_home"]    = _home
            st.session_state["sb_meel"]    = _meel
            st.session_state[_SB_META] = {
                "title": _title, "title_fa": _titlefa,
                "description": _desc, "difficulty": _diff,
                "home_position": _home, "needs_meel": _meel,
            }
            st.session_state[_SB_ITEMS] = [
                {
                    "exercise_id": int(r["exercise_id"]),
                    "reps_to_do": int(r["reps_to_do"]),
                    "is_tracked": _as_bool(r.get("is_tracked")),
                    "kind": r.get("kind") or KIND_EXERCISE,
                    "progression_id": (int(r["progression_id"])
                                       if pd.notna(r.get("progression_id")) else None),
                    "uid": str(i),
                }
                for i, (_, r) in enumerate(session_items.iterrows())
            ]
            st.session_state[_SB_SID] = sid
    else:
        if st.session_state.get(_SB_SID) is not None:
            _sb_reset()
        if _SB_META not in st.session_state:
            _sb_reset()

    # Apply pending reset (triggered by save) before metadata widgets render.
    if st.session_state.pop(_SB_PENDING_RESET, False):
        _sb_reset()

    # ── Session metadata ──────────────────────────────────────────────────────
    meta = st.session_state.get(_SB_META, {})
    st.subheader("Session details")
    c1, c2 = st.columns(2)
    with c1:
        title    = st.text_input("Title",       value=meta.get("title", ""),    key="sb_title")
        title_fa = st.text_input("Farsi title", value=meta.get("title_fa", ""), key="sb_titlefa",
                                 help="Displayed on the card banner in the app")
    with c2:
        desc       = st.text_area("Description", value=meta.get("description", ""), key="sb_desc", height=100)
        difficulty = st.slider("Difficulty", 1, 5, value=meta.get("difficulty", 2), key="sb_diff")
        home_options = [None, 1, 2, 3]
        home_position = st.selectbox(
            "On the app's Home", home_options,
            index=home_options.index(meta.get("home_position")),
            format_func=lambda p: {None: "Not on Home", 1: "1 · main card",
                                   2: "2 · small card", 3: "3 · small card"}[p],
            key="sb_home",
            help="One session per slot: saving moves any other session out of this slot. "
                 "A trainer-assigned session replaces slot 1 for its trainee.")
        needs_meel = st.checkbox(
            "Needs meel", value=bool(meta.get("needs_meel", False)), key="sb_meel",
            help="Home tags this session for people who don't have meel yet.")

    st.session_state[_SB_META] = {
        "title": title, "title_fa": title_fa,
        "description": desc, "difficulty": difficulty,
        "home_position": home_position, "needs_meel": needs_meel,
    }

    # ── Exercise list ─────────────────────────────────────────────────────────
    st.subheader("Exercises")
    items: list[dict] = st.session_state.get(_SB_ITEMS, [])

    # Namespace widget keys by session id so switching sessions uses fresh keys
    # (browser-side widget state is keyed by widget key, not session state).
    _kns = st.session_state.get(_SB_SID, "new")

    # Apply any pending remove BEFORE widgets are instantiated. (Streamlit
    # forbids modifying widget-keyed session state after instantiation, so
    # we defer it to the top of the next render pass.) Reps/tracked widgets
    # use uid-based keys (not position-based), so keys travel with items on
    # reorder — no session-state key manipulation needed for those.
    pending = st.session_state.pop(_SB_PENDING_OP, None)
    if pending and pending["op"] == "remove":
        items.pop(pending["i"])
        st.session_state[_SB_ITEMS] = items

    # Apply any pending reorder the same way — additionally, position widget
    # keys must be reset to the new order here, before they're instantiated.
    pending_reorder = st.session_state.pop(_SB_PENDING_REORDER, None)
    if pending_reorder:
        moved = items.pop(pending_reorder["from"])
        items.insert(pending_reorder["to"], moved)
        st.session_state[_SB_ITEMS] = items
        for new_i, it in enumerate(items):
            st.session_state[f"pos_{_kns}_{it['uid']}"] = new_i + 1

    # Build a lookup for display
    ex_by_id: dict[int, pd.Series] = {
        int(r["id"]): r for _, r in exercises.iterrows()
    }

    # Ensure every item has a uid so widget keys are stable across position changes.
    for idx, it in enumerate(items):
        if "uid" not in it:
            it["uid"] = f"legacy_{idx}"
        it.setdefault("is_tracked", False)

    # Show current list
    recording_for_type = default_recording_lookup()

    def recording_of(ex: pd.Series | None) -> dict | None:
        return recording_for_type(ex.get("type_id")) if ex is not None else None

    ladders = load_ladders()
    ladder_sets = set_numbers(items)

    for i, item in enumerate(items):
        ex = ex_by_id.get(item["exercise_id"])
        is_learn = item.get("kind") == KIND_LEARN
        ladder = ladders.get(item.get("progression_id"))
        label = (f"🎓 Learn: {ex['name']}" if is_learn and ex is not None else
                 f"🪜 {ladder.name}  ·  set {ladder_sets[i]}" if ladder else
                 exercise_label(ex, recording_reps_of(recording_of(ex))) if ex is not None
                 else f"exercise {item['exercise_id']}")

        c_name, c_pos, c_reps, c_track, c_rm = st.columns([3.5, 1, 1.5, 1.6, 0.5])
        c_name.markdown(f"**{i+1}.** {label}")

        new_pos = c_pos.number_input(
            "Position", min_value=1, max_value=len(items), value=i + 1,
            key=f"pos_{_kns}_{item['uid']}", label_visibility="collapsed",
        )
        if is_learn:
            c_reps.caption("until learnt")
        elif ladder:
            c_reps.caption("reps from the ladder")
        else:
            items[i]["reps_to_do"] = c_reps.number_input(
                "Reps", min_value=1, max_value=999,
                value=item["reps_to_do"],
                key=f"reps_{_kns}_{item['uid']}",
                label_visibility="collapsed",
            )
            items[i]["is_tracked"] = c_track.checkbox(
                "Track in history",
                value=_as_bool(item.get("is_tracked")),
                key=f"tracked_{_kns}_{item['uid']}",
            )

        if c_rm.button("✕", key=f"rm_{_kns}_{i}"):
            st.session_state[_SB_PENDING_OP] = {"op": "remove", "i": i}
            st.rerun()

        if new_pos != i + 1:
            target = max(0, min(len(items) - 1, new_pos - 1))
            st.session_state[_SB_PENDING_REORDER] = {"from": i, "to": target}
            st.rerun()

    st.session_state[_SB_ITEMS] = items

    # ── Add exercise (movement → recording) ───────────────────────────────────
    st.divider()
    st.markdown("**Add exercise**")

    movements = load_movements()
    if movements.empty:
        st.info("No movements found — run the DB migration first.")
    else:
        # Only show movements that actually have exercises in the DB
        mov_ids_with_ex = set(exercises["movement_id"].dropna().astype(int))
        available_movs = (
            movements[movements["id"].isin(mov_ids_with_ex)]
            .sort_values("name")
        )
        mov_opts = {
            str(r.get("name") or f"id {mid}"): mid
            for mid, r in available_movs.set_index("id").iterrows()
        }

        chosen_mov_label = st.selectbox(
            "Movement", list(mov_opts.keys()), key="sb_mov_select"
        )
        chosen_mov_id = mov_opts[chosen_mov_label]

        # Filter exercises to this movement
        mov_exercises = exercises[exercises["movement_id"] == chosen_mov_id]

        if mov_exercises.empty:
            st.warning("No recordings for this movement.")
        else:
            c_rec, c_rep, c_track, c_add = st.columns([4, 1.5, 1.6, 1])
            rec_opts = {
                recording_label(r): int(r["id"])
                for _, r in mov_exercises.iterrows()
            }
            chosen_rec_label = c_rec.selectbox(
                "Recording", list(rec_opts.keys()),
                key="sb_rec_select", label_visibility="collapsed",
            )
            chosen_id = rec_opts[chosen_rec_label]
            chosen_ex = ex_by_id.get(chosen_id)
            chosen_def = recording_reps_of(recording_of(chosen_ex)) or 1

            add_reps = c_rep.number_input(
                "Reps", min_value=1, max_value=999,
                value=chosen_def, key=f"sb_add_reps_{chosen_id}",
                label_visibility="collapsed",
            )
            add_tracked = c_track.checkbox(
                "Track in history", key=f"sb_add_tracked_{chosen_id}",
            )
            if c_add.button("＋ Add", key="sb_add_btn"):
                st.session_state[_SB_ITEMS].append({
                    "exercise_id": chosen_id,
                    "reps_to_do": add_reps,
                    "is_tracked": add_tracked,
                    "uid": uuid.uuid4().hex[:8],
                })
                st.rerun()

    # ── Add Learn item / ladder set (migration 0055) ──────────────────────────
    exercise_names = {eid: str(r["name"]) for eid, r in ex_by_id.items()}
    movement_info = load_movement_info()

    def has_learning_video(exercise_id: int) -> bool:
        ex = ex_by_id.get(exercise_id)
        if ex is None or pd.isna(ex.get("movement_id")):
            return False
        return bool(movement_info.get(int(ex["movement_id"]), {}).get("video_url"))

    if load_ladder_rows() is None:
        st.caption("Learn items and ladder sets need migration 0055 on this database.")
    else:
        c_learn, c_ladder = st.columns(2)
        with c_learn:
            st.markdown("**Add Learn item**")
            st.caption("Plays the learning video inside the player, until learnt.")
            learnable = [eid for eid in exercise_names if has_learning_video(eid)]
            learn_id = st.selectbox("Exercise with a learning video", learnable,
                                    format_func=lambda e: f"{exercise_names[e]} (exercise {e})",
                                    key="sb_learn_select")
            if st.button("＋ Add Learn item", key="sb_add_learn", disabled=learn_id is None):
                st.session_state[_SB_ITEMS].append({
                    "exercise_id": learn_id, "reps_to_do": 1, "is_tracked": False,
                    "kind": KIND_LEARN, "progression_id": None, "uid": uuid.uuid4().hex[:8]})
                st.rerun()
        with c_ladder:
            st.markdown("**Add ladder set**")
            st.caption("Add as many as the ladder ever needs. The app hides sets that aren't due yet.")
            ladder_id = st.selectbox("Ladder", list(ladders), key="sb_ladder_select",
                                     format_func=lambda i: f"{ladders[i].name} (up to {ladders[i].most_sets} sets)")
            if st.button("＋ Add set", key="sb_add_ladder_set", disabled=ladder_id is None):
                first = ladders[ladder_id].levels[0]
                st.session_state[_SB_ITEMS].append({
                    # Only what app versions without ladders play.
                    "exercise_id": first.exercise_id, "reps_to_do": first.standards[0][0],
                    "is_tracked": False, "kind": KIND_EXERCISE,
                    "progression_id": ladder_id, "uid": uuid.uuid4().hex[:8]})
                st.rerun()

    # ── Duration estimate ─────────────────────────────────────────────────────
    if items:
        total = 0
        all_known = True
        for item in items:
            if item.get("kind") == KIND_LEARN:
                continue
            recording = recording_of(ex_by_id.get(item["exercise_id"]))
            dur     = recording.get("duration_seconds") if recording else None
            def_rep = recording_reps_of(recording)
            if pd.notna(dur) and dur and def_rep:
                total += round(float(dur) / def_rep * item["reps_to_do"])
            else:
                all_known = False
        label = f"{total // 60}m {total % 60}s" if all_known else f"~{total // 60}m (some durations unknown)"
        st.metric("Estimated session length", label)

    # ── Who sees it ───────────────────────────────────────────────────────────
    edited_sid = st.session_state.get(_SB_SID)
    was_public = True
    if edited_sid and "is_public" in sessions.columns:
        was_public = _as_bool(sessions.set_index("id").at[edited_sid, "is_public"])
    personal = is_personal(items, was_public=was_public)
    people: set[str] = set()
    if personal:
        st.subheader("Who sees it")
        profiles = {p["id"]: p for p in load_profiles()}
        assigned = load_assigned_people(edited_sid) if edited_sid else set()
        people = set(st.multiselect(
            "Only these people", list(profiles), default=sorted(assigned & profiles.keys()),
            format_func=lambda i: profiles[i].get("email") or i, key=f"sb_people_{_kns}",
            help="A session with a ladder is personal. It becomes the main card on their Home."))
        if not people:
            st.info("Nobody is chosen yet, so nobody sees this session.")

    # ── Save ──────────────────────────────────────────────────────────────────
    st.divider()
    problems = session_problems(items, ladders, has_learning_video,
                                lambda e: exercise_names.get(e, f"exercise {e}"))
    problems += personal_problems(personal=personal, home_position=home_position)
    can_save = bool(title.strip()) and len(items) > 0 and not problems
    if not title.strip() or not items:
        st.caption("⚠️ Add a title and at least one exercise to save.")
    for problem in problems:
        st.warning(problem)

    if st.button("💾 Save session", type="primary", disabled=not can_save, key="sb_save"):
        db = get_client()
        with st.spinner("Saving…"):
            meta_payload = {
                "title":       title.strip(),
                "title_fa":    title_fa.strip() or None,
                "description": desc.strip(),
                "difficulty":  difficulty,
                "home_position": home_position,
                "needs_meel":  needs_meel,
                **({"is_public": False} if personal else {}),
            }

            sid = st.session_state.get(_SB_SID)
            if home_position is not None:
                # One session per Home slot (unique index, migration 0043):
                # free the slot first so the save never trips it.
                q = db.table("training_session").update({"home_position": None}) \
                    .eq("home_position", home_position)
                if sid:
                    q = q.neq("id", sid)
                q.execute()
            if mode == "Edit existing session" and sid:
                # Update session metadata
                db.table("training_session").update(meta_payload).eq("id", sid).execute()
                # Replace all items
                db.table("training_session_item").delete().eq("training_session_id", sid).execute()
            else:
                # id column has no sequence — compute next id manually.
                max_row = db.table("training_session").select("id").order("id", desc=True).limit(1).execute()
                next_id = (max_row.data[0]["id"] + 1) if max_row.data else 1
                result = db.table("training_session").insert({**meta_payload, "id": next_id}).execute()
                sid = result.data[0]["id"]

            # Insert items
            db.table("training_session_item").insert(item_rows(sid, items)).execute()
            if personal:
                save_assigned_people(sid, people)

        st.success(f"✅ Session **{title}** saved (id {sid}).")
        bust_cache()
        st.session_state[_SB_PENDING_RESET] = True
        st.rerun()

    # ── Delete ────────────────────────────────────────────────────────────────
    del_sid = st.session_state.get(_SB_SID)
    if mode == "Edit existing session" and del_sid:
        st.divider()
        st.markdown("**Delete this session**")
        st.caption("⚠️ Permanently deletes the session and all its items — cannot be undone.")
        confirm_delete = st.checkbox(
            f"I understand this permanently deletes \"{title}\"", key="sb_delete_confirm",
        )
        if st.button("🗑️ Delete session", key="sb_delete_btn", disabled=not confirm_delete):
            db = get_client()
            with st.spinner("Deleting…"):
                db.table("training_session_item").delete().eq("training_session_id", del_sid).execute()
                db.table("training_session").delete().eq("id", del_sid).execute()
            st.success(f"Deleted session {del_sid}.")
            bust_cache()
            st.session_state[_SB_PENDING_RESET] = True
            st.rerun()

# ─────────────────────────────────────────────────────────────────────────────
# Tab: Ladders
# ─────────────────────────────────────────────────────────────────────────────
# Rules and checks live in progression_admin.py; this only renders. Saving goes
# through the database function save_progression, so a ladder is stored whole or
# not at all and its levels keep their ids (people's workouts refer to them).

_LAD_FOR = "lad_for"        # which ladder the form shows (id, or None for a new one)
_LAD_LEVELS = "lad_levels"  # list[{uid, level}] — level holds the values before editing
_NEW_LADDER = "➕ New ladder"


def _ladder_form_load(ladder: Ladder | None) -> None:
    st.session_state[_LAD_FOR] = ladder.id if ladder else None
    st.session_state["lad_name"] = ladder.name if ladder else ""
    st.session_state["lad_goal"] = ladder.goal if ladder else ""
    st.session_state[_LAD_LEVELS] = [
        {"uid": uuid.uuid4().hex[:8], "level": level} for level in (ladder.levels if ladder else ())]


def _level_form(number: int, uid: str, level: Level, exercise_names: dict[int, str]) -> Level | None:
    """One level's fields. None while its standards can't be read."""
    ids = list(exercise_names)
    exercise_id = st.selectbox(
        "Exercise", ids, format_func=lambda e: f"{exercise_names[e]} (exercise {e})",
        index=ids.index(level.exercise_id) if level.exercise_id in ids else 0, key=f"lad_ex_{uid}")
    text = st.text_input("Standards", value=standards_text(level.standards), key=f"lad_std_{uid}",
                         placeholder="30-30, 50-50, 50-50-50",
                         help="Reps per set, joined with -. Separate the standards with commas.")
    c1, c2, c3 = st.columns(3)
    growth = c1.number_input("Growth per session (%)", 1, 100, level.growth_percent, key=f"lad_gr_{uid}",
                             help="Usually 10 to 15.")
    below = c2.number_input("Easier below (% of all reps)", 0, 100, level.regress_below_percent, key=f"lad_rt_{uid}")
    below_set = c3.number_input("Easier below (% of one set)", 0, 100, level.regress_below_set_percent,
                                key=f"lad_rs_{uid}")
    try:
        standards = parse_standards(text)
    except ValueError as exc:
        st.error(f"Level {number}: {exc}")
        return None
    return Level(id=level.id, exercise_id=exercise_id, standards=standards, growth_percent=growth,
                 regress_below_percent=below, regress_below_set_percent=below_set)


def tab_ladders():
    st.header("Ladders")
    st.caption("A ladder leads to a goal, level by level. The app works out each person's reps from it.")
    if st.button("↺ Reload", key="rel_ladders"):
        bust_cache()
    if load_ladder_rows() is None:
        st.info("Ladders need migration 0055 on this database.")
        return
    ladders = load_ladders()
    exercises = load_exercises()
    if exercises.empty:
        st.warning("No exercises in the database yet.")
        return
    exercise_names = {int(r["id"]): str(r["name"]) for _, r in exercises.sort_values("name").iterrows()}
    type_ids = {int(r["id"]): r.get("type_id") for _, r in exercises.iterrows()}
    recording_for_type = default_recording_lookup()

    # Applied before the selectbox exists: after a save or delete.
    if "lad_goto" in st.session_state:
        st.session_state["lad_select"] = st.session_state.pop("lad_goto")
        st.session_state.pop(_LAD_FOR, None)
    if message := st.session_state.pop("lad_message", None):
        st.success(message)
    chosen = st.selectbox("Ladder", [None, *ladders], key="lad_select",
                          format_func=lambda i: _NEW_LADDER if i is None else ladders[i].name)
    if _LAD_FOR not in st.session_state or st.session_state[_LAD_FOR] != chosen:
        _ladder_form_load(ladders.get(chosen))

    name = st.text_input("Name", key="lad_name", placeholder="First push-up")
    goal = st.text_input("Goal", key="lad_goal", placeholder="full push-up",
                         help="Shown in the app: “On your way to: full push-up”.")

    entries: list[dict] = st.session_state[_LAD_LEVELS]
    levels: list[Level] = []
    readable = True
    for i, entry in enumerate(entries):
        with st.container(border=True):
            c_title, c_up, c_rm = st.columns([6, 1, 1])
            c_title.markdown(f"**Level {i + 1}**")
            up = c_up.button("↑", key=f"lad_up_{entry['uid']}", disabled=i == 0)
            remove = c_rm.button("✕", key=f"lad_rm_{entry['uid']}")
            level = _level_form(i + 1, entry["uid"], entry["level"], exercise_names)
            if level is None:
                readable = False
            else:
                levels.append(level)
                if level.standards and all(r > 0 for s in level.standards for r in s):
                    sessions = level_sessions(level)
                    st.caption(f"{len(sessions)} sessions if every one is done in full: "
                               + " → ".join(f"{'·'.join(map(str, s))} ({sum(s)})" for s in sessions))
        if up:
            entries[i - 1], entries[i] = entries[i], entries[i - 1]
            st.rerun()
        if remove:
            entries.pop(i)
            st.rerun()
    if st.button("＋ Add level", key="lad_add"):
        entries.append({"uid": uuid.uuid4().hex[:8],
                        "level": Level(exercise_id=next(iter(exercise_names)), standards=())})
        st.rerun()

    # Sessions already using this ladder must keep enough sets.
    items_df, sessions_df = load_items(), load_sessions()
    sets_by_session: dict[str, int] = {}
    if chosen is not None and not items_df.empty and "progression_id" in items_df.columns:
        used = items_df[items_df["progression_id"] == chosen].groupby("training_session_id").size()
        titles = sessions_df.set_index("id")["title"]
        sets_by_session = {str(titles.get(sid, sid)): int(n) for sid, n in used.items()}

    ladder = Ladder(id=chosen, name=name, goal=goal, levels=tuple(levels))
    problems = ladder_problems(ladder, lambda e: recording_for_type(type_ids.get(e)) is not None,
                               lambda e: exercise_names.get(e, f"exercise {e}"), sets_by_session)
    for problem in problems:
        st.warning(problem)
    if st.button("💾 Save ladder", type="primary", key="lad_save", disabled=not readable or bool(problems)):
        try:
            saved = get_client().rpc("save_progression", {"ladder": ladder.to_payload()}).execute().data
        except APIError as exc:
            _ladder_error(exc)
        else:
            bust_cache()
            st.session_state["lad_goto"] = int(saved)
            st.session_state["lad_message"] = f"✅ Ladder **{name}** saved."
            st.rerun()

    if chosen is not None:
        st.divider()
        sure = st.checkbox(f"I understand this permanently deletes “{ladders[chosen].name}”",
                           key=f"lad_delete_confirm_{chosen}")
        if st.button("🗑️ Delete ladder", key="lad_delete", disabled=not sure):
            try:
                get_client().table("progression").delete().eq("id", chosen).execute()
            except APIError as exc:
                _ladder_error(exc)
            else:
                bust_cache()
                st.session_state["lad_goto"] = None
                st.session_state["lad_message"] = "Ladder deleted."
                st.rerun()


def _ladder_error(exc: APIError) -> None:
    if exc.code == "23503":  # still referenced
        st.error("People have trained at this level, or a session uses this ladder, so it can't be deleted.")
    else:
        st.error(f"Couldn't save: {exc.message}")


# ─────────────────────────────────────────────────────────────────────────────
# Tab: Path
# ─────────────────────────────────────────────────────────────────────────────
# The Godar / Milestone progression system: a single default path (id=1,
# seeded by migration 0036_seed_default_path.sql) made of an ordered sequence
# of nodes, each with an ordered checklist of items (session / video /
# quote). A node's `kind` is either 'godar' (a small waypoint) or 'milestone'
# (a bigger "test stage" — what was previously split into 'darvazeh'/'khan';
# migration 0037 collapsed them since they were conceptually the same thing,
# only ever distinguished by free-text title/title_fa and, later, graphics).
#
# Unlike Sessions' delete-and-reinsert-on-save (safe there because
# training_session_item has no identity anything else references), a
# path_node_item's id IS referenced elsewhere: the Flutter app's local
# "mark done" progress tracking is keyed by it. A save here must preserve
# the id of anything that isn't actually removed — update rows in place,
# insert only genuinely new ones, delete only what's explicitly removed —
# or every save would silently reset every athlete's progress on that node.
# The same reasoning applies one level up to path_node itself, since deleting
# and recreating a node would cascade-delete (and thus re-id) all its items.

_PATH_ID = 1  # the single path for now — see migrations 0035/0036.

_PB_NODES               = "pb_nodes"                # list[{id, kind, position, title, title_fa, subtitle, description, uid}]
_PB_ORIGINAL_NODE_IDS   = "pb_original_node_ids"
_PB_NODE_PENDING_OP     = "pb_node_pending_op"       # deferred remove op applied before next render
_PB_NODE_PENDING_REORDER = "pb_node_pending_reorder" # deferred {"from": i, "to": j} applied before position widgets render
_PB_SELECTED_UID        = "pb_selected_uid"          # None => the node form is in "add" mode; else editing that node's uid
_PB_FORM_LOADED_UID     = "pb_form_loaded_uid"       # which node's values are currently seeded into the node-form widgets ("__new__" for add mode)
_PB_PENDING_FORM_RESET  = "pb_pending_form_reset"    # deferred: reseed the node form to blank/add-mode on the next render
_PB_ITEMS               = "pb_items"                 # list[{id, item_type, training_session_id, repeat_count, video_url, video_title, quote_text, quote_author, uid}]
_PB_ITEMS_FOR_NODE_ID   = "pb_items_for_node_id"
_PB_ORIGINAL_ITEM_IDS   = "pb_original_item_ids"
_PB_ITEM_PENDING_OP     = "pb_item_pending_op"       # deferred remove op applied before next render
_PB_ITEM_PENDING_REORDER = "pb_item_pending_reorder" # deferred {"from": i, "to": j} applied before position widgets render
_PB_PENDING_ITEM_RESET  = "pb_pending_item_reset"    # deferred: {"node_id": int, "keys": [str, ...]} — add-item fields to blank on the next render

_PB_KIND_BADGE = {"godar": "🟢 Godar", "milestone": "⚔️ Milestone"}

def _pb_load_nodes():
    nodes_df = load_path_nodes()
    nodes = [
        {
            "id": int(r["id"]),
            "kind": r["kind"],
            "position": int(r["position"]),
            "title": r.get("title") or "",
            "title_fa": r.get("title_fa") or "",
            "subtitle": r.get("subtitle") or "",
            "description": r.get("description") or "",
            "uid": str(int(r["id"])),
        }
        for _, r in nodes_df.iterrows()
    ]
    st.session_state[_PB_NODES] = nodes
    st.session_state[_PB_ORIGINAL_NODE_IDS] = {n["id"] for n in nodes}

def _pb_seed_form_state(*, kind, title, title_fa, subtitle, description):
    # Directly set widget-bound state so the node form reflects the new
    # selection on the next render. Must only ever run BEFORE the matching
    # widgets are instantiated in the current script run — Streamlit forbids
    # mutating a widget-bound key afterwards (this is the fix for the crash
    # the old direct post-instantiation resets caused).
    st.session_state["pb_f_kind"] = kind
    st.session_state["pb_f_title"] = title
    st.session_state["pb_f_title_fa"] = title_fa
    st.session_state["pb_f_subtitle"] = subtitle
    st.session_state["pb_f_description"] = description

def _pb_load_items(node_id: int):
    items_df = load_path_node_items()
    rows = (
        items_df[items_df["path_node_id"] == node_id].sort_values("position")
        if not items_df.empty else items_df
    )
    items = [
        {
            "id": int(r["id"]),
            "item_type": r["item_type"],
            "training_session_id": int(r["training_session_id"]) if pd.notna(r.get("training_session_id")) else None,
            "repeat_count": int(r["repeat_count"]) if pd.notna(r.get("repeat_count")) else 1,
            "video_url": r.get("video_url") or "",
            "video_title": r.get("video_title") or "",
            "quote_text": r.get("quote_text") or "",
            "quote_author": r.get("quote_author") or "",
            "uid": str(int(r["id"])),
        }
        for _, r in rows.iterrows()
    ]
    st.session_state[_PB_ITEMS] = items
    st.session_state[_PB_ORIGINAL_ITEM_IDS] = {i["id"] for i in items}
    st.session_state[_PB_ITEMS_FOR_NODE_ID] = node_id

def tab_path():
    st.header("Path")
    st.caption("Design the Godar / Milestone sequence athletes progress through.")

    if st.button("↺ Reload", key="pb_reload"):
        bust_cache()
        st.session_state.pop(_PB_NODES, None)
        st.session_state.pop(_PB_SELECTED_UID, None)
        st.session_state.pop(_PB_FORM_LOADED_UID, None)

    if _PB_NODES not in st.session_state:
        _pb_load_nodes()

    nodes: list[dict] = st.session_state[_PB_NODES]

    # Apply any pending node-list op / reorder / form reset BEFORE widgets
    # are instantiated — Streamlit forbids mutating widget-keyed state
    # mid-render (same reason tab_sessions() defers its exercise-list edits
    # and its post-save reset via _SB_PENDING_RESET).
    pending = st.session_state.pop(_PB_NODE_PENDING_OP, None)
    if pending and pending["op"] == "remove":
        removed = nodes.pop(pending["i"])
        if st.session_state.get(_PB_SELECTED_UID) == removed["uid"]:
            st.session_state[_PB_SELECTED_UID] = None
        st.session_state[_PB_NODES] = nodes

    pending_reorder = st.session_state.pop(_PB_NODE_PENDING_REORDER, None)
    if pending_reorder:
        moved = nodes.pop(pending_reorder["from"])
        nodes.insert(pending_reorder["to"], moved)
        st.session_state[_PB_NODES] = nodes
        for new_i, n in enumerate(nodes):
            st.session_state[f"pb_node_pos_{n['uid']}"] = new_i + 1

    if st.session_state.pop(_PB_PENDING_FORM_RESET, False):
        st.session_state[_PB_SELECTED_UID] = None
        _pb_seed_form_state(
            kind="godar", title="", title_fa="", subtitle="", description="",
        )
        st.session_state[_PB_FORM_LOADED_UID] = "__new__"

    sessions_df = load_sessions()
    session_titles = (
        {int(r["id"]): r["title"] for _, r in sessions_df.iterrows()}
        if not sessions_df.empty else {}
    )
    all_items_df = load_path_node_items()

    # ── Full path at a glance ────────────────────────────────────────────────
    # Read-only, always-expanded overview so the whole sequence — and every
    # node's items — is visible without clicking into each node individually.
    st.subheader("📖 Full path at a glance")
    if not nodes:
        st.caption("No nodes yet — add one below.")
    for i, node in enumerate(nodes):
        badge = _PB_KIND_BADGE.get(node["kind"], node["kind"])
        st.markdown(f"**{i+1}. {badge} — {node['title'] or '(untitled)'}**")
        node_items = (
            all_items_df[all_items_df["path_node_id"] == node["id"]].sort_values("position")
            if not all_items_df.empty else all_items_df
        )
        if node_items.empty:
            st.caption("　　(no items)")
        else:
            for _, it in node_items.iterrows():
                if it["item_type"] == "session":
                    sid = int(it["training_session_id"]) if pd.notna(it.get("training_session_id")) else None
                    st.caption(f"　　🏋️ {int(it['repeat_count'])}x {session_titles.get(sid, f'session {sid}')}")
                elif it["item_type"] == "video":
                    st.caption(f"　　🎬 {it.get('video_title') or it.get('video_url')}")
                else:
                    st.caption(f"　　💬 {(it.get('quote_text') or '')[:60]}")

    st.divider()

    # ── Sequence ─────────────────────────────────────────────────────────────
    st.subheader("Sequence")
    if not nodes:
        st.info("No nodes yet — add one in the form below.")
    for i, node in enumerate(nodes):
        badge = _PB_KIND_BADGE.get(node["kind"], node["kind"])
        c_name, c_pos, c_edit, c_rm = st.columns([4.5, 1, 1, 0.5])
        c_name.markdown(f"**{i+1}.** {badge} — {node['title'] or '(untitled)'}")

        new_pos = c_pos.number_input(
            "Position", min_value=1, max_value=len(nodes), value=i + 1,
            key=f"pb_node_pos_{node['uid']}", label_visibility="collapsed",
        )
        if c_edit.button("✎ Edit", key=f"pb_edit_{node['uid']}"):
            st.session_state[_PB_SELECTED_UID] = node["uid"]
            _pb_load_items(node["id"])
            st.rerun()
        if c_rm.button("✕", key=f"pb_node_rm_{node['uid']}"):
            st.session_state[_PB_NODE_PENDING_OP] = {"op": "remove", "i": i}
            st.rerun()

        if new_pos != i + 1:
            target = max(0, min(len(nodes) - 1, new_pos - 1))
            st.session_state[_PB_NODE_PENDING_REORDER] = {"from": i, "to": target}
            st.rerun()

    st.session_state[_PB_NODES] = nodes

    st.caption("⚠️ Removing a node here only takes effect once you save the "
               "sequence order below — it permanently deletes the node and "
               "all its items.")
    if st.button("💾 Save sequence order", key="pb_save_order", disabled=not nodes):
        db = get_client()
        with st.spinner("Saving order…"):
            original_ids = st.session_state.get(_PB_ORIGINAL_NODE_IDS, set())
            current_ids = {n["id"] for n in nodes}
            for removed_id in original_ids - current_ids:
                db.table("path_node_item").delete().eq("path_node_id", removed_id).execute()
                db.table("path_node").delete().eq("id", removed_id).execute()
            # Two-phase position update: writing final positions in a single
            # pass can collide with unique(path_id, position) mid-loop — e.g.
            # moving a node into position 0 while another node still holds
            # position 0 there, not yet reassigned. Bump every row to a
            # temporary position nothing else ever uses (negative) first, so
            # no write in either phase can ever hit an occupied slot.
            for offset, node in enumerate(nodes):
                db.table("path_node").update({"position": -(offset + 1)}).eq("id", node["id"]).execute()
            for pos, node in enumerate(nodes):
                db.table("path_node").update({"position": pos}).eq("id", node["id"]).execute()
        st.success("Sequence order saved.")
        bust_cache()
        st.session_state.pop(_PB_NODES, None)
        st.rerun()

    # ── Node form: one form for both "add a node" and "edit the selected
    # node" — switches mode based on _PB_SELECTED_UID rather than rendering
    # two separate forms.
    st.divider()
    selected_uid = st.session_state.get(_PB_SELECTED_UID)
    selected_node = next((n for n in nodes if n["uid"] == selected_uid), None) if selected_uid else None
    if selected_uid and selected_node is None:
        # Selected node was removed from the list above but not saved yet.
        selected_uid = None
        st.session_state[_PB_SELECTED_UID] = None

    form_target = selected_uid or "__new__"
    if st.session_state.get(_PB_FORM_LOADED_UID) != form_target:
        if selected_node is None:
            _pb_seed_form_state(
                kind="godar", title="", title_fa="", subtitle="", description="",
            )
        else:
            _pb_seed_form_state(
                kind=selected_node["kind"],
                title=selected_node["title"], title_fa=selected_node["title_fa"],
                subtitle=selected_node["subtitle"], description=selected_node["description"],
            )
        st.session_state[_PB_FORM_LOADED_UID] = form_target

    if selected_node is not None:
        c_head, c_cancel = st.columns([5, 1.3])
        c_head.subheader(f"Editing: {selected_node['title'] or '(untitled)'}")
        if c_cancel.button("✕ Cancel / New node", key="pb_form_cancel"):
            st.session_state[_PB_PENDING_FORM_RESET] = True
            st.rerun()
    else:
        st.subheader("Add a node")

    f_kind = st.radio("Kind", ["godar", "milestone"], horizontal=True, key="pb_f_kind")
    c1, c2 = st.columns(2)
    with c1:
        f_title = st.text_input("Title", key="pb_f_title")
        f_title_fa = st.text_input("Farsi title", key="pb_f_title_fa")
    with c2:
        f_subtitle = st.text_input("Subtitle", key="pb_f_subtitle")
        f_description = st.text_area("Description", key="pb_f_description", height=80)

    submit_label = "💾 Save node" if selected_node is not None else "＋ Add node"
    if st.button(submit_label, key="pb_form_submit"):
        if not f_title.strip():
            st.warning("Title is required.")
        else:
            db = get_client()
            payload = {
                "kind": f_kind,
                "title": f_title.strip(),
                "title_fa": f_title_fa.strip() or None,
                "subtitle": f_subtitle.strip() or None,
                "description": f_description.strip() or None,
            }
            if selected_node is not None:
                db.table("path_node").update(payload).eq("id", selected_node["id"]).execute()
                for n in nodes:
                    if n["uid"] == selected_node["uid"]:
                        n.update({
                            **payload,
                            "title_fa": f_title_fa.strip(), "subtitle": f_subtitle.strip(),
                            "description": f_description.strip(),
                        })
                st.session_state[_PB_NODES] = nodes
                bust_cache()
                st.success("Node saved.")
                st.rerun()
            else:
                result = db.table("path_node").insert({
                    **payload, "path_id": _PATH_ID, "position": len(nodes),
                }).execute()
                new_id = result.data[0]["id"]
                nodes.append({
                    **payload, "id": new_id, "position": len(nodes),
                    "title_fa": f_title_fa.strip(), "subtitle": f_subtitle.strip(),
                    "description": f_description.strip(), "uid": str(new_id),
                })
                st.session_state[_PB_NODES] = nodes
                st.session_state[_PB_ORIGINAL_NODE_IDS] = (
                    st.session_state.get(_PB_ORIGINAL_NODE_IDS, set()) | {new_id}
                )
                bust_cache()
                st.success(f"Node '{f_title}' added.")
                st.session_state[_PB_PENDING_FORM_RESET] = True
                st.rerun()

    if selected_node is None:
        return
    node_id = selected_node["id"]

    st.markdown("**Checklist items**")
    if st.session_state.get(_PB_ITEMS_FOR_NODE_ID) != node_id:
        _pb_load_items(node_id)
    items: list[dict] = st.session_state[_PB_ITEMS]

    pending_item = st.session_state.pop(_PB_ITEM_PENDING_OP, None)
    if pending_item and pending_item["op"] == "remove":
        items.pop(pending_item["i"])
        st.session_state[_PB_ITEMS] = items

    pending_item_reorder = st.session_state.pop(_PB_ITEM_PENDING_REORDER, None)
    if pending_item_reorder:
        moved = items.pop(pending_item_reorder["from"])
        items.insert(pending_item_reorder["to"], moved)
        st.session_state[_PB_ITEMS] = items
        for new_i, it in enumerate(items):
            st.session_state[f"pb_item_pos_{it['uid']}"] = new_i + 1

    # Same deferred-reset requirement as the node form above — these keys
    # are namespaced by node_id and instantiated further down in "Add item".
    pending_item_reset = st.session_state.pop(_PB_PENDING_ITEM_RESET, None)
    if pending_item_reset and pending_item_reset.get("node_id") == node_id:
        for key in pending_item_reset.get("keys", []):
            st.session_state[key] = ""

    if not items:
        st.caption("No items yet — add one below.")
    for i, item in enumerate(items):
        if item["item_type"] == "session":
            sid = item["training_session_id"]
            label = f"🏋️ {item['repeat_count']}x {session_titles.get(sid, f'session {sid}')}"
        elif item["item_type"] == "video":
            label = f"🎬 {item['video_title'] or item['video_url']}"
        else:
            label = f"💬 {(item['quote_text'] or '')[:60]}"

        c_name, c_pos, c_rm = st.columns([6, 1, 0.5])
        c_name.markdown(f"**{i+1}.** {label}")

        new_pos = c_pos.number_input(
            "Position", min_value=1, max_value=len(items), value=i + 1,
            key=f"pb_item_pos_{item['uid']}", label_visibility="collapsed",
        )
        if c_rm.button("✕", key=f"pb_item_rm_{item['uid']}"):
            st.session_state[_PB_ITEM_PENDING_OP] = {"op": "remove", "i": i}
            st.rerun()

        if new_pos != i + 1:
            target = max(0, min(len(items) - 1, new_pos - 1))
            st.session_state[_PB_ITEM_PENDING_REORDER] = {"from": i, "to": target}
            st.rerun()

    st.session_state[_PB_ITEMS] = items

    if st.button("💾 Save items", key=f"pb_save_items_{node_id}", disabled=not items):
        db = get_client()
        with st.spinner("Saving items…"):
            original_ids = st.session_state.get(_PB_ORIGINAL_ITEM_IDS, set())
            current_ids = {i["id"] for i in items}
            for removed_id in original_ids - current_ids:
                db.table("path_node_item").delete().eq("id", removed_id).execute()
            # Same reorder-through-a-unique-index hazard as path_node's
            # "Save sequence order" above (unique(path_node_id, position)
            # here) — bump existing rows to temporary, never-otherwise-used
            # positions first so no later write in this loop can collide.
            existing_ids = [item["id"] for item in items if item["id"] is not None]
            for offset, item_id in enumerate(existing_ids):
                db.table("path_node_item").update({"position": -(offset + 1)}).eq("id", item_id).execute()
            for pos, item in enumerate(items):
                payload = {
                    "path_node_id": node_id,
                    "position": pos,
                    "item_type": item["item_type"],
                    "training_session_id": item["training_session_id"] if item["item_type"] == "session" else None,
                    "repeat_count": item["repeat_count"] if item["item_type"] == "session" else 1,
                    "video_url": (item["video_url"] or None) if item["item_type"] == "video" else None,
                    "video_title": (item["video_title"] or None) if item["item_type"] == "video" else None,
                    "quote_text": (item["quote_text"] or None) if item["item_type"] == "quote" else None,
                    "quote_author": (item["quote_author"] or None) if item["item_type"] == "quote" else None,
                }
                if item["id"] is not None:
                    db.table("path_node_item").update(payload).eq("id", item["id"]).execute()
                else:
                    result = db.table("path_node_item").insert(payload).execute()
                    item["id"] = result.data[0]["id"]
                    item["uid"] = str(item["id"])
        st.session_state[_PB_ITEMS] = items
        st.session_state[_PB_ORIGINAL_ITEM_IDS] = {i["id"] for i in items}
        bust_cache()
        st.success("Items saved.")
        st.rerun()

    # ── Add item ─────────────────────────────────────────────────────────────
    st.markdown("**Add item**")
    add_kind = st.radio(
        "Add", ["Existing session", "New session", "Video", "Quote"],
        horizontal=True, key=f"pb_add_kind_{node_id}", label_visibility="collapsed",
    )

    if add_kind == "Existing session":
        if sessions_df.empty:
            st.info("No sessions yet.")
        else:
            opts = {f"{r['title']}  (id {int(r['id'])})": int(r["id"]) for _, r in sessions_df.iterrows()}
            c_sel, c_rep, c_add = st.columns([4, 1.5, 1])
            chosen_label = c_sel.selectbox(
                "Session", list(opts.keys()), key=f"pb_add_session_select_{node_id}",
                label_visibility="collapsed",
            )
            chosen_id = opts[chosen_label]
            repeat_count = c_rep.number_input(
                "Reps", min_value=1, max_value=99, value=1,
                key=f"pb_add_session_reps_{node_id}", label_visibility="collapsed",
            )
            if c_add.button("＋ Add", key=f"pb_add_session_btn_{node_id}"):
                items.append({
                    "id": None, "item_type": "session", "training_session_id": chosen_id,
                    "repeat_count": repeat_count, "video_url": "", "video_title": "",
                    "quote_text": "", "quote_author": "", "uid": uuid.uuid4().hex[:8],
                })
                st.session_state[_PB_ITEMS] = items
                st.rerun()

    elif add_kind == "New session":
        st.caption("Creates the session immediately (title only) — add its "
                    "exercises in the Sessions tab.")
        c_title, c_add = st.columns([4, 1])
        new_session_title = c_title.text_input(
            "New session title", key=f"pb_new_session_title_{node_id}",
            label_visibility="collapsed", placeholder="New session title",
        )
        if c_add.button("＋ Create & add", key=f"pb_new_session_btn_{node_id}"):
            if not new_session_title.strip():
                st.warning("Title is required.")
            else:
                db = get_client()
                # id column has no sequence — compute next id manually, same
                # as tab_sessions()'s save flow.
                max_row = db.table("training_session").select("id").order("id", desc=True).limit(1).execute()
                next_id = (max_row.data[0]["id"] + 1) if max_row.data else 1
                db.table("training_session").insert({
                    "id": next_id, "title": new_session_title.strip(),
                    "description": "", "difficulty": 2,
                }).execute()
                items.append({
                    "id": None, "item_type": "session", "training_session_id": next_id,
                    "repeat_count": 1, "video_url": "", "video_title": "",
                    "quote_text": "", "quote_author": "", "uid": uuid.uuid4().hex[:8],
                })
                st.session_state[_PB_ITEMS] = items
                st.session_state[_PB_PENDING_ITEM_RESET] = {
                    "node_id": node_id, "keys": [f"pb_new_session_title_{node_id}"],
                }
                load_sessions.clear()
                st.success(f"Session '{new_session_title}' created (id {next_id}) and added.")
                st.rerun()

    elif add_kind == "Video":
        c_url, c_vtitle, c_add = st.columns([3, 3, 1])
        v_url = c_url.text_input(
            "Video URL", key=f"pb_add_video_url_{node_id}",
            label_visibility="collapsed", placeholder="Video URL",
        )
        v_title = c_vtitle.text_input(
            "Video title", key=f"pb_add_video_title_{node_id}",
            label_visibility="collapsed", placeholder="Title (optional)",
        )
        if c_add.button("＋ Add", key=f"pb_add_video_btn_{node_id}"):
            if not v_url.strip():
                st.warning("A URL is required.")
            else:
                items.append({
                    "id": None, "item_type": "video", "training_session_id": None,
                    "repeat_count": 1, "video_url": v_url.strip(), "video_title": v_title.strip(),
                    "quote_text": "", "quote_author": "", "uid": uuid.uuid4().hex[:8],
                })
                st.session_state[_PB_ITEMS] = items
                st.session_state[_PB_PENDING_ITEM_RESET] = {
                    "node_id": node_id,
                    "keys": [f"pb_add_video_url_{node_id}", f"pb_add_video_title_{node_id}"],
                }
                st.rerun()

    else:  # Quote
        q_text = st.text_area("Quote text", key=f"pb_add_quote_text_{node_id}")
        c_author, c_add = st.columns([4, 1])
        q_author = c_author.text_input(
            "Author (optional)", key=f"pb_add_quote_author_{node_id}",
        )
        if c_add.button("＋ Add", key=f"pb_add_quote_btn_{node_id}"):
            if not q_text.strip():
                st.warning("Quote text is required.")
            else:
                items.append({
                    "id": None, "item_type": "quote", "training_session_id": None,
                    "repeat_count": 1, "video_url": "", "video_title": "",
                    "quote_text": q_text.strip(), "quote_author": q_author.strip(),
                    "uid": uuid.uuid4().hex[:8],
                })
                st.session_state[_PB_ITEMS] = items
                st.session_state[_PB_PENDING_ITEM_RESET] = {
                    "node_id": node_id,
                    "keys": [f"pb_add_quote_text_{node_id}", f"pb_add_quote_author_{node_id}"],
                }
                st.rerun()

# ─────────────────────────────────────────────────────────────────────────────
# Tab: Session Inspector
# ─────────────────────────────────────────────────────────────────────────────

def tab_inspector():
    st.header("Session Inspector")
    st.caption("Read-only view — check rep prescriptions and track durations for any session.")

    exercises = load_exercises().set_index("id")
    sessions  = load_sessions()
    items     = load_items()

    if sessions.empty:
        st.warning("No sessions.")
        return

    opts = {f"{r['title']}  (id {sid})": sid for sid, r in sessions.set_index("id").iterrows()}
    chosen = st.selectbox("Session", list(opts.keys()), key="insp_sel")
    sid    = opts[chosen]
    s_row  = sessions[sessions["id"] == sid].iloc[0]
    s_items = items[items["training_session_id"] == sid].sort_values("position")

    c1, c2, c3 = st.columns(3)
    c1.metric("Exercises", len(s_items))
    c2.metric("Difficulty", s_row.get("difficulty", "—"))
    c3.metric("Farsi title", s_row.get("title_fa") or "—")

    if s_items.empty:
        st.warning("No items.")
        return

    rows, total = [], 0
    for _, item in s_items.iterrows():
        eid = item["exercise_id"]
        ex  = exercises.loc[eid] if eid in exercises.index else None
        name    = ex["name"] if ex is not None else f"ex {eid}"
        fa      = ex.get("title_fa") or "—" if ex is not None else "—"
        dur     = ex.get("duration_seconds") if ex is not None else None
        def_rep = int(ex["repetitions"]) if ex is not None and pd.notna(ex.get("repetitions")) else 1
        reps    = int(item["reps_to_do"])
        if dur and def_rep:
            t = round(float(dur) / def_rep * reps)
            total += t
            dur_str = f"{t}s"
        else:
            dur_str = "—"
        rows.append({
            "#": int(item["position"]),
            "Exercise": name, "فارسی": fa,
            "Default": def_rep, "Prescribed": reps,
            "Custom": "🟠" if reps != def_rep else "🟢",
            "Track time": dur_str,
        })

    st.dataframe(pd.DataFrame(rows), use_container_width=True, hide_index=True)
    m, s = divmod(total, 60)
    st.metric("Estimated total", f"{m}m {s}s" if s else f"{m}m")

# ─────────────────────────────────────────────────────────────────────────────
# Tab: Movement Types
#
# Reference data for the Morshed-selectable-audio feature (Stage A:
# supabase/migrations/0022_musician_audio_tracks.sql). movement_type/morshed
# start empty after that migration — this tab is the ONLY place they get
# populated. Deciding what real movements share a rhythm is a genuine
# content-curation call for a maintainer; nothing here guesses at it.
# ─────────────────────────────────────────────────────────────────────────────

def tab_movement_types():
    st.header("Movement Types")
    st.caption(
        "The rhythm/category catalog a movement belongs to — pre-curated "
        "from Sirvan's numbered master recording list (migration 0025), "
        "numbered to match. Correct Farsi names or add missing types below, "
        "then assign movements to them. See the Recordings tab for "
        "morsheds and audio."
    )

    if st.button("↺ Reload", key="rel_types"):
        bust_cache()

    # ── Movement types ─────────────────────────────────────────────────────
    st.subheader("Movement types")
    types_df = load_movement_types()
    if not types_df.empty:
        show = [c for c in ["id", "key", "display_name", "display_name_fa"] if c in types_df.columns]
        cfg = {
            "id":              st.column_config.NumberColumn("ID", disabled=True, width=55),
            "key":             st.column_config.TextColumn("Key ✏️", width=200,
                                    help="Stable identifier, numbered to match Sirvan's master "
                                         "recording list — never shown to athletes."),
            "display_name":    st.column_config.TextColumn("Display name ✏️", width=180),
            "display_name_fa": st.column_config.TextColumn("Farsi name ✏️", width=180),
        }
        edited = st.data_editor(
            types_df[show].copy(), column_config=cfg,
            use_container_width=True, hide_index=True,
            num_rows="fixed", key="movtype_ed",
        )
        if st.button("💾 Save movement types", key="sv_movtypes"):
            patches = _changed_rows(types_df, edited, ["key", "display_name", "display_name_fa"])
            if patches:
                save_rows("movement_type", patches)
                st.success(f"Updated {len(patches)} type(s).")
                bust_cache()
            else:
                st.info("No changes.")
    else:
        st.caption("No movement types yet — add the first one below.")

    with st.form("add_movement_type_form", clear_on_submit=True):
        st.markdown("**Add a movement type**")
        new_key = st.text_input("Key (e.g. 'sarnavazi')")
        new_disp = st.text_input("Display name")
        new_disp_fa = st.text_input("Farsi display name (optional)")
        if st.form_submit_button("＋ Add type") and new_key.strip() and new_disp.strip():
            get_client().table("movement_type").insert({
                "key": new_key.strip(),
                "display_name": new_disp.strip(),
                "display_name_fa": new_disp_fa.strip() or None,
            }).execute()
            bust_cache()
            st.rerun()

    st.divider()

    # ── Assign movements to a type ────────────────────────────────────────
    st.subheader("Assign movements to a type")
    st.caption(
        "The actual content-curation step — deciding which real movements "
        "share a rhythm. Nothing is pre-filled; assign at whatever pace "
        "makes sense, the app falls back gracefully for anything left unset."
    )
    movements = load_movements()
    if movements.empty:
        st.caption("No movements loaded.")
    elif types_df.empty:
        st.info("Add at least one movement type above first.")
    else:
        type_opts = {"(none)": None}
        for _, r in types_df.iterrows():
            type_opts[f"{r['display_name']} ({r['key']})"] = int(r["id"])
        id_to_label = {v: k for k, v in type_opts.items()}

        show_cols = [c for c in ["id", "name", "title_fa", "type_id"] if c in movements.columns]
        display_df = movements[show_cols].copy()
        if "type_id" not in display_df.columns:
            st.warning("movement.type_id not found — has migration 0022 been applied?")
        else:
            display_df["type_label"] = display_df["type_id"].apply(
                lambda t: id_to_label.get(int(t) if pd.notna(t) else None, "(none)")
            )
            cfg = {
                "id":         st.column_config.NumberColumn("ID", disabled=True, width=55),
                "name":       st.column_config.TextColumn("Movement", disabled=True, width=200),
                "title_fa":   st.column_config.TextColumn("Farsi", disabled=True, width=140),
                "type_label": st.column_config.SelectboxColumn(
                    "Type ✏️", options=list(type_opts.keys()), width=220),
            }
            edit_cols = ["id", "name"] + (["title_fa"] if "title_fa" in display_df.columns else []) + ["type_label"]
            edited = st.data_editor(
                display_df[edit_cols].copy(), column_config=cfg,
                use_container_width=True, hide_index=True,
                num_rows="fixed", key="movtype_assign_ed",
            )
            if st.button("💾 Save assignments", key="sv_movtype_assign"):
                patches = []
                for _, erow in edited.iterrows():
                    mov_id = int(erow["id"])
                    orig = display_df[display_df["id"] == mov_id].iloc[0].get("type_id")
                    orig_type_id = int(orig) if pd.notna(orig) else None
                    new_type_id = type_opts[erow["type_label"]]
                    if new_type_id != orig_type_id:
                        patches.append({"id": mov_id, "type_id": new_type_id})
                if patches:
                    save_rows("movement", patches)
                    st.success(f"Updated {len(patches)} movement(s).")
                    bust_cache()
                else:
                    st.info("No changes.")


# ─────────────────────────────────────────────────────────────────────────────
# Tab: Recordings
#
# A recording is one Morshed's take on one movement type — this is what the
# app resolves at play time based on the athlete's chosen Morshed, instead of
# a trainer hardcoding a specific recording into a session item.
# ─────────────────────────────────────────────────────────────────────────────

def tab_audio_tracks():
    st.header("Recordings")
    st.caption(
        "Morsheds, and every recording matched to a movement type. Click a "
        "row below to load it into the player. Batch-upload new files at "
        "the bottom."
    )

    if st.button("↺ Reload", key="rel_tracks"):
        bust_cache()

    # ── Morsheds ─────────────────────────────────────────────────────────
    st.subheader("Morsheds")
    morsheds = load_morsheds()
    if not morsheds.empty:
        show = [c for c in ["id", "name", "photo_url"] if c in morsheds.columns]
        cfg = {
            "id":        st.column_config.NumberColumn("ID", disabled=True, width=55),
            "name":      st.column_config.TextColumn("Name ✏️", width=200),
            "photo_url": st.column_config.LinkColumn("Photo URL ✏️", width=220),
        }
        edited = st.data_editor(
            morsheds[show].copy(), column_config=cfg,
            use_container_width=True, hide_index=True,
            num_rows="fixed", key="morshed_ed",
        )
        if st.button("💾 Save Morsheds", key="sv_morsheds"):
            patches = _changed_rows(morsheds, edited, ["name", "photo_url"])
            if patches:
                save_rows("morshed", patches)
                st.success(f"Updated {len(patches)} Morshed(s).")
                bust_cache()
            else:
                st.info("No changes.")
    else:
        st.caption("No Morsheds yet — run migration 0022 (it backfills existing "
                    "exercise.author values) or add one below.")

    with st.form("add_morshed_form", clear_on_submit=True):
        st.markdown("**Add a Morshed**")
        new_name = st.text_input("Name")
        new_photo = st.text_input("Photo URL (optional)")
        if st.form_submit_button("＋ Add Morshed") and new_name.strip():
            get_client().table("morshed").insert({
                "name": new_name.strip(),
                "photo_url": new_photo.strip() or None,
            }).execute()
            bust_cache()
            st.rerun()

    # ── Default Morshed (migration 0041) ─────────────────────────────────
    # The recordings a first-time user downloads before choosing a Morshed.
    if not morsheds.empty and "is_default" in morsheds.columns:
        options = [None] + morsheds["id"].tolist()
        names = dict(zip(morsheds["id"], morsheds["name"]))
        current = next((int(r["id"]) for _, r in morsheds.iterrows()
                        if bool(r["is_default"])), None)
        chosen = st.selectbox(
            "Default Morshed (downloaded by first-time users)",
            options, index=options.index(current),
            format_func=lambda i: "— none —" if i is None else names[i],
            key="default_morshed",
        )
        if chosen != current and st.button("💾 Save default Morshed",
                                           key="sv_default_morshed"):
            set_default_morshed(get_client(),
                                None if chosen is None else int(chosen))
            st.success("Default Morshed saved.")
            bust_cache()
            st.rerun()
    elif not morsheds.empty:
        st.caption("Default Morshed: apply migration 0041 to enable.")

    st.divider()

    # ── Recordings ─────────────────────────────────────────────────────────
    st.subheader("Recordings")
    types_df = load_movement_types()
    tracks = load_movement_audio_tracks()

    if not types_df.empty:
        covered = tracks["type_key"].nunique() if (not tracks.empty and "type_key" in tracks.columns) else 0
        st.caption(f"Movement types with at least one recording: **{covered} / {len(types_df)}**")

    if not tracks.empty:
        # Variants (several recordings of one type by one Morshed) sit next
        # to each other; the app plays them in random order.
        tracks = tracks.sort_values(
            [c for c in ["type_name", "morshed_name", "id"] if c in tracks.columns]
        ).reset_index(drop=True)
        show = [c for c in ["id", "type_name", "morshed_name", "audio_url",
                             "repetitions_default", "duration_seconds", "audio_anchor_ms"]
                if c in tracks.columns]
        st.caption(
            "Select exactly one row to preview and edit it below. Select "
            "more than one to delete them together. A Morshed may have "
            "several recordings of one type: the app plays them in random "
            "order, so they must hold the same movement."
        )
        event = st.dataframe(
            tracks[show],
            column_config={
                "id":                  st.column_config.NumberColumn("ID", width=55),
                "type_name":           st.column_config.TextColumn("Type", width=180),
                "morshed_name":        st.column_config.TextColumn("Morshed", width=140),
                "audio_url":           st.column_config.LinkColumn("Audio URL", width=200),
                "repetitions_default": st.column_config.NumberColumn("Def. reps", width=90),
                "duration_seconds":    st.column_config.NumberColumn("Duration (s)", width=100),
                "audio_anchor_ms":     st.column_config.NumberColumn("Anchor (ms)", width=110),
            },
            use_container_width=True, hide_index=True,
            on_select="rerun", selection_mode="multi-row", key="track_select",
        )
        selected_idx = event.selection.rows if event and event.selection else []

        if len(selected_idx) == 1:
            row = tracks.iloc[selected_idx[0]]
            row_id = int(row["id"])
            st.markdown(f"**{row.get('type_name')} — {row.get('morshed_name')}**")
            precise_audio_player(row["audio_url"], dom_id=f"track_{row_id}")
            with st.form(f"edit_track_form_{row_id}"):
                type_label_by_id = {int(r["id"]): f"{r['display_name']} ({r['key']})" for _, r in types_df.iterrows()}
                type_labels = list(type_label_by_id.values())
                current_type_id = int(row["movement_type_id"]) if pd.notna(row.get("movement_type_id")) else None
                default_type_index = (
                    type_labels.index(type_label_by_id[current_type_id])
                    if current_type_id in type_label_by_id else 0
                )
                new_type_label = st.selectbox("Movement type", type_labels, index=default_type_index)
                new_type_id = {v: k for k, v in type_label_by_id.items()}[new_type_label]

                new_reps = st.number_input(
                    "Default reps", min_value=1, max_value=999,
                    value=int(row["repetitions_default"]) if pd.notna(row.get("repetitions_default")) else 1,
                )
                anchor_val = row.get("audio_anchor_ms")
                new_anchor = st.number_input(
                    "Anchor (ms)", min_value=0,
                    value=int(anchor_val) if pd.notna(anchor_val) else None,
                    help="\"Sarzarb\"/main-beat timestamp, in milliseconds. Leave blank if unknown.",
                )
                if st.form_submit_button("💾 Save"):
                    try:
                        save_rows("movement_audio_track", [{
                            "id": row_id,
                            "movement_type_id": new_type_id,
                            "repetitions_default": int(new_reps),
                            "audio_anchor_ms": new_anchor,
                        }])
                    except Exception as e:
                        st.error(f"Save failed: {e}")
                    else:
                        st.success("Saved.")
                        bust_cache()
                        st.rerun()
        elif len(selected_idx) > 1:
            st.caption(
                f"{len(selected_idx)} recordings selected — deselect down to "
                "one to preview or edit; delete works on this multi-selection."
            )

        if selected_idx:
            st.divider()
            ids_to_delete = [int(tracks.iloc[i]["id"]) for i in selected_idx]
            st.warning(
                f"⚠️ Delete {len(ids_to_delete)} selected recording(s)? "
                "This cannot be undone."
            )
            confirm_delete = st.checkbox(
                f"I understand this permanently deletes {len(ids_to_delete)} "
                "recording(s)",
                key="track_delete_confirm",
            )
            if st.button(
                f"🗑️ Delete {len(ids_to_delete)} recording(s)",
                key="del_tracks", disabled=not confirm_delete,
            ):
                for tid in ids_to_delete:
                    get_client().table("movement_audio_track").delete().eq("id", tid).execute()
                st.success(f"Deleted {len(ids_to_delete)} recording(s).")
                bust_cache()
                st.rerun()
    else:
        st.caption("No recordings yet — batch-upload some below.")

    st.divider()

    # ── Batch upload ───────────────────────────────────────────────────────
    st.subheader("Batch upload recordings")
    st.caption(
        "Drop one or more mp3s. The movement type is guessed from each "
        "file's own leading track number (e.g. '04 Shena...' → type 04) — "
        "this only works when the uploaded file is named to match Sirvan's "
        "master list; older/renamed files can guess wrong, so always check "
        "the guess (preview below) before inserting."
    )

    morshed_opts = {r["name"]: int(r["id"]) for _, r in morsheds.iterrows()} if not morsheds.empty else {}
    if types_df.empty or not morshed_opts:
        st.info("Add at least one movement type and one Morshed first (above).")
        return

    batch_morshed_label = st.selectbox(
        "Morshed (for whole batch)", list(morshed_opts.keys()), key="track_batch_morshed"
    )

    uploads = st.file_uploader(
        "Drop MP3 files here", type=["mp3"], accept_multiple_files=True, key="track_batch_uploader",
    )
    if not uploads:
        st.caption("Upload files above to continue.")
        return

    file_map: dict[str, bytes] = {f.name: f.getvalue() for f in uploads}
    type_label_by_id = {int(r["id"]): f"{r['display_name']} ({r['key']})" for _, r in types_df.iterrows()}
    type_id_by_label = {v: k for k, v in type_label_by_id.items()}
    NO_TYPE = "(none — pick one)"

    if "track_batch_preview" not in st.session_state or set(
        st.session_state.track_batch_preview["filename"]
    ) != set(file_map.keys()):
        rows = []
        for fname, data in file_map.items():
            guessed_id = guess_movement_type_id(fname, types_df)
            duration = duration_from_bytes(data)
            # Each recording is its own number of reps (e.g. Sirvan's
            # Sarnavazi = 50 push-ups) — there's no way to know the real
            # count from the file alone, so default to one rep per minute
            # of audio as a starting point, not a flat 1 for every file.
            default_reps = max(1, round(duration / 60)) if duration else 1
            rows.append({
                "filename": fname,
                "type_label": type_label_by_id.get(guessed_id, NO_TYPE),
                "reps": default_reps,
                "duration_seconds": duration,
                "audio_anchor_ms": None,
            })
        st.session_state.track_batch_preview = pd.DataFrame(rows)

    preview_df = st.session_state.track_batch_preview.copy()
    cfg = {
        "filename":         st.column_config.TextColumn("File", disabled=True, width=220),
        "type_label":       st.column_config.SelectboxColumn(
            "Movement type ✏️", options=[NO_TYPE] + list(type_id_by_label.keys()), width=240),
        "reps":             st.column_config.NumberColumn(
            "Reps ✏️", min_value=1, max_value=999, width=90,
            help="How many reps this specific recording represents — defaults "
                 "to one rep per minute of audio; correct it to the real count."),
        "duration_seconds": st.column_config.NumberColumn("Duration (s)", disabled=True, width=100),
        "audio_anchor_ms":  st.column_config.NumberColumn(
            "Anchor (ms) ✏️", min_value=0, width=110,
            help="\"Sarzarb\"/main-beat timestamp, if known now — can also be "
                 "left blank and set later on the Recordings table above."),
    }
    edited = st.data_editor(
        preview_df, column_config=cfg, use_container_width=True, hide_index=True,
        num_rows="fixed", key="track_batch_ed",
    )

    if (edited["type_label"] == NO_TYPE).any():
        st.warning("⚠️ Some rows have no movement type picked — fix them before inserting.")

    # Same reason as the Recordings table above: data_editor can't select,
    # so a second read-only table drives the preview player.
    st.markdown("**Preview**")
    batch_event = st.dataframe(
        edited[["filename", "type_label"]],
        column_config={
            "filename":   st.column_config.TextColumn("File", width=220),
            "type_label": st.column_config.TextColumn("Movement type", width=240),
        },
        use_container_width=True, hide_index=True,
        on_select="rerun", selection_mode="single-row", key="track_batch_preview_select",
    )
    batch_selected = batch_event.selection.rows if batch_event and batch_event.selection else []
    if batch_selected:
        fname = edited.iloc[batch_selected[0]]["filename"]
        st.audio(file_map[fname])
    else:
        st.caption("Select a row above to preview it here.")

    if st.button("🚀 Upload to R2 + insert recordings", type="primary", key="track_batch_import_btn"):
        morshed_id = morshed_opts[batch_morshed_label]
        type_key_by_id = {int(r["id"]): r["key"] for _, r in types_df.iterrows()}
        progress = st.progress(0)
        status = st.empty()
        errors = []
        try:
            # Everything already in this Morshed's folder, so no upload overwrites a file.
            existing_keys = list_r2_keys(
                f"{R2_AUDIO_TRACK_PREFIX}{morshed_folder(batch_morshed_label)}/")
        except Exception as e:  # noqa: BLE001 — shown to the admin, batch not started
            st.error(f"Couldn't list the Morshed's R2 folder, nothing uploaded: {e}")
            return
        for i, (_, row) in enumerate(edited.iterrows()):
            fname = row["filename"]
            status.text(f"Importing {fname}…")
            if row["type_label"] == NO_TYPE:
                errors.append(f"{fname}: no movement type selected")
                progress.progress((i + 1) / len(edited))
                continue
            type_id = type_id_by_label[row["type_label"]]
            data = file_map.get(fname, b"")
            try:
                r2_key = audio_track_r2_key(
                    R2_AUDIO_TRACK_PREFIX, batch_morshed_label,
                    type_key_by_id[type_id], existing_keys)
                url = upload_bytes_to_r2(data, r2_key, "audio/mpeg")
                existing_keys.add(r2_key)
                get_client().table("movement_audio_track").insert({
                    "movement_type_id": type_id,
                    "morshed_id": morshed_id,
                    "audio_url": url,
                    "repetitions_default": int(row["reps"]),
                    "duration_seconds": int(row["duration_seconds"]) if pd.notna(row["duration_seconds"]) else None,
                    "audio_anchor_ms": int(row["audio_anchor_ms"]) if pd.notna(row["audio_anchor_ms"]) else None,
                }).execute()
            except Exception as e:
                errors.append(f"{fname}: {e}")
            progress.progress((i + 1) / len(edited))

        status.empty()
        if errors:
            st.error("Some files failed:\n" + "\n".join(errors))
        else:
            st.success(f"✅ Imported {len(edited)} recording(s).")
        bust_cache()
        del st.session_state["track_batch_preview"]
        st.rerun()


# ─────────────────────────────────────────────────────────────────────────────
# Tab: Release Gate
#
# Content-integrity check for the audio catalog lives as a standalone script,
# not here — see scripts/check_session_audio_coverage.py. Run it (or wire it
# into CI/this tab later) before a release to confirm no session item would
# resolve to missing audio for any Morshed choice.
# ─────────────────────────────────────────────────────────────────────────────

def tab_release_gate():
    st.header("Release Gate")
    st.caption(
        "Controls whether old app builds are blocked from running. "
        "The app reads this table on every launch via the anon key — no auth required."
    )

    if st.button("↺ Reload", key="rel_rg"):
        load_release_gate.clear()

    cfg = load_release_gate()

    if cfg is None:
        st.error(
            "⚠️ `app_release_gate` table not found. "
            "Run `supabase/migrations/0002_app_release_gate.sql` in the Supabase SQL Editor first."
        )
        return

    # ── Current state summary ─────────────────────────────────────────────────
    force = cfg.get("force_update", False)
    min_build = cfg.get("min_supported_build_number", 1)
    msg = cfg.get("update_message", "")
    updated_at = cfg.get("updated_at", "—")

    col1, col2, col3 = st.columns(3)
    col1.metric("Min supported build", min_build)
    col2.metric("Force update", "🔴 YES" if force else "🟢 No")
    col3.metric("Last updated", str(updated_at)[:19])

    if force:
        st.warning(
            f"⚠️  **Force update is ON.** All installs with build number < {min_build} "
            "are blocked from using the app."
        )

    st.divider()

    # ── Edit form ─────────────────────────────────────────────────────────────
    st.subheader("Edit gate settings")

    new_min_build = st.number_input(
        "Minimum supported build number",
        min_value=1,
        value=int(min_build),
        help="Any installed app with a build number below this will see the update screen.",
        key="rg_min_build",
    )

    new_force = st.toggle(
        "Force update (blocks app until updated)",
        value=bool(force),
        key="rg_force",
    )

    if new_force:
        st.warning(
            "With force update **ON**, any install with build < "
            f"{new_min_build} is **fully blocked** — they see the update screen and "
            "cannot proceed until they install a newer build."
        )

    new_msg = st.text_area(
        "Update message shown to the user",
        value=msg,
        height=90,
        key="rg_msg",
    )

    st.divider()

    if st.button("💾 Save release gate", type="primary", key="rg_save"):
        with st.spinner("Saving…"):
            get_client().table("app_release_gate").update({
                "min_supported_build_number": int(new_min_build),
                "force_update": bool(new_force),
                "update_message": new_msg.strip(),
                "updated_at": "now()",
            }).eq("id", 1).execute()
        st.success("✅ Release gate updated.")
        load_release_gate.clear()
        st.rerun()


# ─────────────────────────────────────────────────────────────────────────────
# Tab: Trainer Role
# ─────────────────────────────────────────────────────────────────────────────

def tab_grant_trainer():
    st.header("Trainer Role")
    st.caption(
        "Grants/revokes is_trainer on a profile — the only way this ever "
        "changes, no self-serve flow in the app. A trainer can assign "
        "individualized sessions to any signed-up trainee."
    )

    if st.button("↺ Reload", key="trainer_reload"):
        load_profiles.clear()

    try:
        profiles = load_profiles()
    except Exception:
        st.error(
            "⚠️ `profiles` table not found. "
            "Run `supabase/migrations/0013_profiles_and_consent.sql` in the "
            "Supabase SQL Editor first."
        )
        return

    trainers = [p for p in profiles if p.get("is_trainer")]

    col1, col2 = st.columns(2)
    col1.metric("Trainees", len(profiles) - len(trainers))
    col2.metric("Trainers", len(trainers))

    st.divider()

    if trainers:
        st.subheader("Current trainers")
        st.dataframe(
            pd.DataFrame(trainers)[["email", "id", "created_at"]],
            hide_index=True,
            use_container_width=True,
        )

    st.divider()
    st.subheader("Grant / revoke")

    if not profiles:
        st.info("No signed-up accounts yet.")
        return

    options = {f"{p.get('email') or p['id']}": p for p in profiles}
    selected_label = st.selectbox("Account", options=list(options.keys()), key="trainer_select")
    selected = options[selected_label]
    is_trainer_now = bool(selected.get("is_trainer"))

    st.write(f"Currently: {'🔴 Trainer' if is_trainer_now else '🟢 Trainee'}")

    label = "Revoke trainer" if is_trainer_now else "✅ Make trainer"
    if st.button(label, type="primary", key="trainer_toggle"):
        get_client().table("profiles").update(
            {"is_trainer": not is_trainer_now}
        ).eq("id", selected["id"]).execute()
        st.success(f"✅ {selected_label} is now {'a trainee' if is_trainer_now else 'a trainer'}.")
        load_profiles.clear()
        st.rerun()


def tab_invite_codes():
    st.header("Invite Codes")
    st.caption(
        "Activation codes for Steady supporters (release 1): an account redeems one "
        "after signing in — give each member a code with **Max uses 1**. Who used "
        "which code is in the **Activation** tab (migration 0045). The same codes "
        "still gate the old username sign-up (0016). "
        "Codes are stored in plain text (the table isn't reachable through "
        "the app's API either way) so you can look one back up any time — "
        "see the table below."
    )

    if st.button("↺ Reload", key="invite_codes_reload"):
        load_invite_codes.clear()
        load_profiles.clear()

    try:
        codes = load_invite_codes()
    except Exception:
        st.error(
            "⚠️ `invite_codes` table not found. "
            "Run `supabase/migrations/0016_invite_code_signup.sql` in the "
            "Supabase SQL Editor first."
        )
        return

    st.subheader("Generate a new code")

    # Outside the form so it reruns immediately (form-internal widgets only
    # rerun on submit) — needed so the warning + custom-code field actually
    # appear/disappear as this is toggled, not just after submitting.
    use_custom = st.checkbox("Use a custom code instead of auto-generating one")
    if use_custom:
        st.warning(
            "⚠️ A custom code (e.g. a class or event name) is far easier to "
            "guess than a random one — anyone who figures it out can create "
            "an account with it. Best paired with a usage limit below, and "
            "revoked once you're done handing it out."
        )

    with st.form("new_invite_code"):
        label = st.text_input(
            "Label",
            placeholder="e.g. Fall 2026 Class A, or a specific student's name",
            help="Your own bookkeeping only — not shown to whoever uses the code.",
        )
        custom_code = (
            st.text_input("Custom code", placeholder="e.g. PahlevaniFall2026")
            if use_custom
            else None
        )
        max_uses = st.number_input(
            "Max uses",
            min_value=0,
            value=0,
            step=1,
            help="0 = unlimited. Fixed at creation — to raise a quota later, revoke this code and issue a new one.",
        )
        submitted = st.form_submit_button("Generate", type="primary")

    if submitted:
        if use_custom:
            if not custom_code or not custom_code.strip():
                st.error("Enter a custom code, or uncheck 'Use a custom code'.")
                return
            plaintext = custom_code.strip()
        else:
            plaintext = secrets.token_urlsafe(9)  # short, readable, ~12 chars

        get_client().table("invite_codes").insert({
            "code": plaintext,
            "label": label or None,
            "max_uses": int(max_uses) or None,
        }).execute()
        load_invite_codes.clear()
        st.success("✅ Code created:")
        st.code(plaintext, language=None)

    st.divider()
    st.subheader("Existing codes")

    if not codes:
        st.info("No invite codes yet.")
        return

    rows = [
        {
            "code": c["code"],
            "label": c.get("label") or "(untitled)",
            "created_at": c["created_at"],
            "status": "🔴 revoked" if c.get("revoked_at") else "🟢 active",
            "uses": f"{c.get('uses_count', 0)} / {c['max_uses'] if c.get('max_uses') else '∞'}",
        }
        for c in codes
    ]
    st.dataframe(pd.DataFrame(rows), hide_index=True, use_container_width=True)

    st.divider()
    st.subheader("Revoke a code")
    active = [c for c in codes if not c.get("revoked_at")]
    if not active:
        st.info("No active codes to revoke.")
        return

    options = {
        f"{c.get('label') or '(untitled)'} (created {c['created_at'][:10]})": c
        for c in active
    }
    selected_label = st.selectbox(
        "Code", options=list(options.keys()), key="invite_code_revoke_select"
    )
    selected = options[selected_label]
    if st.button("Revoke", key="invite_code_revoke_button"):
        get_client().table("invite_codes").update(
            {"revoked_at": datetime.now(timezone.utc).isoformat()}
        ).eq("id", selected["id"]).execute()
        st.success(f"✅ Revoked '{selected_label}'.")
        load_invite_codes.clear()
        st.rerun()


def tab_users():
    st.header("Users")
    st.caption(
        "Every signed-up account (Google and invite-code both). Deleting "
        "or resetting a password here goes through the Supabase Admin API "
        "and takes effect immediately — there is no undo."
    )

    if st.button("↺ Reload", key="users_reload"):
        load_profiles.clear()
        load_invite_codes.clear()

    try:
        profiles = load_profiles()
    except Exception:
        st.error(
            "⚠️ `profiles` table not found. "
            "Run `supabase/migrations/0013_profiles_and_consent.sql` in the "
            "Supabase SQL Editor first."
        )
        return

    if not profiles:
        st.info("No signed-up accounts yet.")
        return

    # invite_codes may not exist on older projects (pre-0016) — a signed-up
    # user list shouldn't depend on that migration having run.
    try:
        code_labels = {c["id"]: (c.get("label") or c["code"]) for c in load_invite_codes()}
    except Exception:
        code_labels = {}

    st.subheader(f"All accounts ({len(profiles)})")
    rows = [
        {
            "email": p.get("email") or "(no email)",
            "role": "🧑‍🏫 Trainer" if p.get("is_trainer") else "Trainee",
            "consent": "✅" if p.get("consent_accepted") else "—",
            "signed up via": code_labels.get(
                p.get("signed_up_via_invite_code_id"), "Google / email"
            ) if p.get("signed_up_via_invite_code_id") else "Google / email",
            "created_at": p.get("created_at"),
            "id": p["id"],
        }
        for p in profiles
    ]
    st.dataframe(pd.DataFrame(rows), hide_index=True, use_container_width=True)

    st.divider()
    st.subheader("Manage a user")

    options = {f"{p.get('email') or p['id']}": p for p in profiles}
    selected_label = st.selectbox("Account", options=list(options.keys()), key="users_manage_select")
    selected = options[selected_label]
    user_id = selected["id"]
    st.caption(f"ID: `{user_id}`")

    st.markdown("**Set a new password**")
    with st.form("users_set_password"):
        new_password = st.text_input("New password", type="password")
        submitted_pw = st.form_submit_button("Set password", type="primary")
    if submitted_pw:
        if not new_password or len(new_password) < 6:
            st.error("Password must be at least 6 characters.")
        else:
            try:
                get_client().auth.admin.update_user_by_id(user_id, {"password": new_password})
                st.success(f"✅ Password updated for {selected_label}.")
            except Exception as e:
                st.error(f"Could not update password: {e}")

    st.divider()
    st.markdown("**Delete this account**")
    st.warning(
        "⚠️ Permanently deletes the auth account and profile — cannot be "
        "undone. Any invite code they signed up with keeps its usage count "
        "as-is (not refunded), so it can't be replayed to dodge a quota."
    )
    confirm = st.checkbox(
        f"I understand this permanently deletes {selected_label}",
        key="users_delete_confirm",
    )
    if st.button("🗑️ Delete account", key="users_delete_button", disabled=not confirm):
        try:
            get_client().auth.admin.delete_user(user_id)
            st.success(f"✅ Deleted {selected_label}.")
            load_profiles.clear()
            st.rerun()
        except Exception as e:
            st.error(f"Could not delete account: {e}")


# ─────────────────────────────────────────────────────────────────────────────
# Tab: Utility
# ─────────────────────────────────────────────────────────────────────────────

def tab_utility():
    st.header("Utility")
    st.subheader("Session audio coverage check")
    st.caption(
        "Finds any training_session_item that would resolve to NO audio at "
        "all, for ANY Morshed choice — the same check as "
        "`scripts/check_session_audio_coverage.py`, run live against this "
        "environment's current data."
    )
    with st.expander("What exactly is checked"):
        st.markdown(
            "For every `training_session_item`, this looks up its exercise's "
            "movement and asks: does that movement have a curated "
            "`movement_type` (`movement.type_id` set), **and** does that type "
            "have at least one `movement_audio_track` recorded for it?\n\n"
            "A single check per item, not per item × Morshed — "
            "`resolveAudioTrack()` always falls back to *any* curated track "
            "for the movement's type when the athlete's chosen Morshed has "
            "none, so it never goes silent just because one specific Morshed "
            "is missing a recording. The only way an item has no audio for "
            "literally any Morshed choice is if its type has zero recordings "
            "at all (or no type curated yet)."
        )

    if st.button("▶️ Run check", type="primary", key="run_coverage_check"):
        with st.spinner("Checking every session item…"):
            report = run_coverage_check(get_client())
        st.session_state["coverage_report"] = report

    report = st.session_state.get("coverage_report")
    if report is None:
        st.caption("Not run yet this session.")
        return

    st.divider()
    st.markdown("### Report")

    m1, m2, m3, m4, m5 = st.columns(5)
    m1.metric("Sessions", report["sessions_checked"])
    m2.metric("Items checked", report["items_checked"])
    m3.metric("Exercises", report["exercises_checked"])
    m4.metric("Movements", report["movements_checked"])
    m5.metric("Curated types w/ audio", report["curated_type_count"])

    broken = report["broken"]
    if not broken:
        st.success(
            f"✅ All {report['items_checked']} session items have resolvable "
            "audio, for any Morshed choice."
        )
        return

    st.error(f"❌ {len(broken)} session item(s) would resolve to NO audio for any Morshed.")
    broken_df = pd.DataFrame(broken)[
        ["session_id", "session_title", "position", "exercise_id", "movement_name", "reason"]
    ]
    st.dataframe(
        broken_df,
        column_config={
            "session_id":     st.column_config.NumberColumn("Session ID", width=90),
            "session_title":  st.column_config.TextColumn("Session", width=180),
            "position":       st.column_config.NumberColumn("Position", width=80),
            "exercise_id":    st.column_config.NumberColumn("Exercise ID", width=95),
            "movement_name":  st.column_config.TextColumn("Movement", width=180),
            "reason":         st.column_config.TextColumn("Why", width=260),
        },
        use_container_width=True, hide_index=True,
    )


# ─────────────────────────────────────────────────────────────────────────────
# Tab: Fitness Test Criteria
#
# CRUD over the 4-table rubric hierarchy behind the app's Fitness Test module
# (migration 0039_fitness_test_criteria.sql): chart -> axis -> subtest ->
# level. The app (lib/features/fitness_test/) treats this data as read-only —
# this tab is the only place it's ever written. Drill down chart -> axis ->
# subtest to edit one subtest's up-to-7 levels at a time.
# ─────────────────────────────────────────────────────────────────────────────

def tab_fitness_test_criteria():
    st.header("Fitness Test Criteria")
    st.caption(
        "The Haft Khan self-assessment rubric behind the app's Fitness Test "
        "module. Each axis is a 7-level ladder (or, for scoring_logic="
        "'average', 2 ladders averaged together) — enter each level's "
        "requirement text and matching threshold below."
    )
    if st.button("↺ Reload", key="rel_fitness_test"):
        bust_cache()

    charts_df = load_fitness_test_charts()
    axes_df = load_fitness_test_axes()
    subtests_df = load_fitness_test_subtests()
    levels_df = load_fitness_test_levels()

    # ── Charts ──────────────────────────────────────────────────────────────
    st.subheader("Charts (stages)")
    if not charts_df.empty:
        cfg = {
            "id": st.column_config.NumberColumn("ID", disabled=True, width=55),
            "chart_key": st.column_config.TextColumn("Key ✏️", width=180),
            "title": st.column_config.TextColumn("Title ✏️", width=260),
            "sort_order": st.column_config.NumberColumn("Order ✏️", width=80),
        }
        show = ["id", "chart_key", "title", "sort_order"]
        edited = st.data_editor(
            charts_df[show].copy(), column_config=cfg,
            use_container_width=True, hide_index=True,
            num_rows="fixed", key="ft_chart_ed",
        )
        if st.button("💾 Save charts", key="sv_ft_chart"):
            patches = _changed_rows(charts_df, edited, ["chart_key", "title", "sort_order"])
            if patches:
                save_rows("fitness_test_chart", patches)
                st.success(f"Updated {len(patches)} chart(s).")
                bust_cache()
            else:
                st.info("No changes.")
    else:
        st.caption("No charts yet — add the first one below.")

    with st.form("add_ft_chart_form", clear_on_submit=True):
        st.markdown("**Add a chart**")
        new_key = st.text_input("Key (e.g. 'bodyweight_midline')")
        new_title = st.text_input("Title")
        new_order = st.number_input("Sort order", min_value=0, step=1, value=len(charts_df))
        if st.form_submit_button("＋ Add chart") and new_key.strip() and new_title.strip():
            get_client().table("fitness_test_chart").insert({
                "chart_key": new_key.strip(), "title": new_title.strip(), "sort_order": int(new_order),
            }).execute()
            bust_cache()
            st.rerun()

    st.divider()

    if charts_df.empty:
        st.info("Add a chart above first.")
        return

    # ── Axes ────────────────────────────────────────────────────────────────
    st.subheader("Axes")
    chart_opts = {f"{r['title']} ({r['chart_key']})": int(r["id"]) for _, r in charts_df.iterrows()}
    chart_label = st.selectbox("Chart", list(chart_opts.keys()), key="ft_axis_chart_sel")
    chart_id = chart_opts[chart_label]

    chart_axes_df = axes_df[axes_df["chart_id"] == chart_id] if not axes_df.empty else pd.DataFrame()
    if not chart_axes_df.empty:
        cfg = {
            "id": st.column_config.NumberColumn("ID", disabled=True, width=55),
            "axis_key": st.column_config.TextColumn("Key ✏️", width=160),
            "display_name": st.column_config.TextColumn("Display name ✏️", width=200),
            "scoring_logic": st.column_config.SelectboxColumn("Scoring ✏️", options=["single", "average"], width=110),
            "sort_order": st.column_config.NumberColumn("Order ✏️", width=80),
        }
        show = ["id", "axis_key", "display_name", "scoring_logic", "sort_order"]
        edited = st.data_editor(
            chart_axes_df[show].copy(), column_config=cfg,
            use_container_width=True, hide_index=True,
            num_rows="fixed", key="ft_axis_ed",
        )
        if st.button("💾 Save axes", key="sv_ft_axis"):
            patches = _changed_rows(
                chart_axes_df, edited, ["axis_key", "display_name", "scoring_logic", "sort_order"])
            if patches:
                save_rows("fitness_test_axis", patches)
                st.success(f"Updated {len(patches)} axis(es).")
                bust_cache()
            else:
                st.info("No changes.")
    else:
        st.caption("No axes yet for this chart — add the first one below.")

    with st.form("add_ft_axis_form", clear_on_submit=True):
        st.markdown("**Add an axis to this chart**")
        new_key = st.text_input("Key (e.g. 'horizontal_push')")
        new_name = st.text_input("Display name")
        new_logic = st.selectbox("Scoring logic", ["single", "average"])
        new_order = st.number_input(
            "Sort order", min_value=0, step=1, value=len(chart_axes_df), key="ft_axis_order")
        if st.form_submit_button("＋ Add axis") and new_key.strip() and new_name.strip():
            get_client().table("fitness_test_axis").insert({
                "chart_id": chart_id, "axis_key": new_key.strip(), "display_name": new_name.strip(),
                "scoring_logic": new_logic, "sort_order": int(new_order),
            }).execute()
            bust_cache()
            st.rerun()

    st.divider()

    if chart_axes_df.empty:
        st.info("Add an axis above first.")
        return

    # ── Subtests ────────────────────────────────────────────────────────────
    st.subheader("Subtests")
    axis_opts = {f"{r['display_name']} ({r['axis_key']})": int(r["id"]) for _, r in chart_axes_df.iterrows()}
    axis_label = st.selectbox("Axis", list(axis_opts.keys()), key="ft_subtest_axis_sel")
    axis_id = axis_opts[axis_label]

    axis_subtests_df = subtests_df[subtests_df["axis_id"] == axis_id] if not subtests_df.empty else pd.DataFrame()
    if not axis_subtests_df.empty:
        cfg = {
            "id": st.column_config.NumberColumn("ID", disabled=True, width=55),
            "subtest_key": st.column_config.TextColumn("Key ✏️", width=160),
            "display_name": st.column_config.TextColumn("Display name ✏️", width=180),
            "needs_bodyweight": st.column_config.CheckboxColumn("Needs bodyweight ✏️", width=130),
            "needs_height": st.column_config.CheckboxColumn("Needs height ✏️", width=110),
            "sort_order": st.column_config.NumberColumn("Order ✏️", width=80),
        }
        show = ["id", "subtest_key", "display_name", "needs_bodyweight", "needs_height", "sort_order"]
        edited = st.data_editor(
            axis_subtests_df[show].copy(), column_config=cfg,
            use_container_width=True, hide_index=True,
            num_rows="fixed", key="ft_subtest_ed",
        )
        if st.button("💾 Save subtests", key="sv_ft_subtest"):
            patches = _changed_rows(
                axis_subtests_df, edited,
                ["subtest_key", "display_name", "needs_bodyweight", "needs_height", "sort_order"],
            )
            if patches:
                save_rows("fitness_test_subtest", patches)
                st.success(f"Updated {len(patches)} subtest(s).")
                bust_cache()
            else:
                st.info("No changes.")
    else:
        st.caption(
            "No subtests yet for this axis — add one below. Most axes need "
            "exactly 1 (matching its own key/name); 'average'-scoring axes "
            "need 2."
        )

    with st.form("add_ft_subtest_form", clear_on_submit=True):
        st.markdown("**Add a subtest to this axis**")
        new_key = st.text_input("Key (e.g. 'handstand_hold')")
        new_name = st.text_input("Display name")
        new_bw = st.checkbox("Needs bodyweight")
        new_ht = st.checkbox("Needs height")
        new_order = st.number_input(
            "Sort order", min_value=0, step=1, value=len(axis_subtests_df), key="ft_subtest_order")
        if st.form_submit_button("＋ Add subtest") and new_key.strip() and new_name.strip():
            get_client().table("fitness_test_subtest").insert({
                "axis_id": axis_id, "subtest_key": new_key.strip(), "display_name": new_name.strip(),
                "needs_bodyweight": new_bw, "needs_height": new_ht, "sort_order": int(new_order),
            }).execute()
            bust_cache()
            st.rerun()

    st.divider()

    if axis_subtests_df.empty:
        st.info("Add a subtest above first.")
        return

    # ── Levels ──────────────────────────────────────────────────────────────
    st.subheader("Levels")
    st.caption(
        "One row per level (1-7). ratio_denominator set to 'bodyweight' or "
        "'height' means the real target is threshold_value × that profile "
        "field + ratio_offset (e.g. Broad Jump's 'Height + 30cm' level = "
        "threshold_value 1.0, ratio_offset 30 — leave ratio_offset at 0 for "
        "a plain percentage like '80% of height'). "
        "continuous_from_previous=false marks a level that switches exercise "
        "or unit from the one below it — the app scores that transition as a "
        "whole level rather than interpolating.\n\n"
        "Phrasing tips: for a load-ratio axis (Deadlift, Press, Farmer Carry) "
        "always collect weight — put the rep/distance target as text in "
        "requirement_label, e.g. '0.5x Bodyweight for 8 reps'. For a timed "
        "exercise with a rep target (e.g. Jump Rope), phrase input_label as "
        "'Max reps in X min' rather than mentioning 'unbroken'."
    )
    subtest_opts = {f"{r['display_name']} ({r['subtest_key']})": int(r["id"]) for _, r in axis_subtests_df.iterrows()}
    subtest_label = st.selectbox("Subtest", list(subtest_opts.keys()), key="ft_level_subtest_sel")
    subtest_id = subtest_opts[subtest_label]

    subtest_levels_df = levels_df[levels_df["subtest_id"] == subtest_id] if not levels_df.empty else pd.DataFrame()
    if not subtest_levels_df.empty:
        cfg = {
            "id": st.column_config.NumberColumn("ID", disabled=True, width=55),
            "level_number": st.column_config.NumberColumn("Level", disabled=True, width=60),
            "requirement_label": st.column_config.TextColumn("Requirement ✏️", width=240),
            "input_label": st.column_config.TextColumn("Input label ✏️", width=200),
            "input_unit": st.column_config.TextColumn("Unit ✏️", width=90),
            "threshold_value": st.column_config.NumberColumn("Threshold ✏️", width=100),
            "higher_is_better": st.column_config.CheckboxColumn("Higher=better ✏️", width=110),
            "ratio_denominator": st.column_config.SelectboxColumn(
                "Ratio of ✏️", options=[None, "bodyweight", "height"], width=110),
            "ratio_offset": st.column_config.NumberColumn("Ratio offset ✏️", width=100),
            "continuous_from_previous": st.column_config.CheckboxColumn("Continuous ✏️", width=100),
        }
        show = [
            "id", "level_number", "requirement_label", "input_label", "input_unit",
            "threshold_value", "higher_is_better", "ratio_denominator", "ratio_offset",
            "continuous_from_previous",
        ]
        edited = st.data_editor(
            subtest_levels_df[show].copy(), column_config=cfg,
            use_container_width=True, hide_index=True,
            num_rows="fixed", key="ft_level_ed",
        )
        if st.button("💾 Save levels", key="sv_ft_level"):
            patches = _changed_rows(
                subtest_levels_df, edited,
                ["requirement_label", "input_label", "input_unit", "threshold_value",
                 "higher_is_better", "ratio_denominator", "ratio_offset", "continuous_from_previous"],
            )
            if patches:
                save_rows("fitness_test_level", patches)
                st.success(f"Updated {len(patches)} level(s).")
                bust_cache()
            else:
                st.info("No changes.")
    else:
        st.caption("No levels yet for this subtest.")

    existing_levels = set(subtest_levels_df["level_number"]) if not subtest_levels_df.empty else set()
    missing_levels = [n for n in range(1, 8) if n not in existing_levels]
    if missing_levels:
        with st.form("add_ft_level_form", clear_on_submit=True):
            st.markdown("**Add a level**")
            new_level = st.selectbox("Level number", missing_levels)
            new_req = st.text_input("Requirement label (shown to the test-taker)")
            new_input_label = st.text_input("Input field label")
            new_unit = st.text_input("Unit (reps / seconds / meters / kg / minutes)")
            new_threshold = st.number_input("Threshold value", value=0.0)
            new_higher = st.checkbox("Higher is better", value=True)
            new_ratio = st.selectbox("Ratio of", [None, "bodyweight", "height"])
            new_ratio_offset = st.number_input("Ratio offset (added after the ratio, 0 for a plain percentage)", value=0.0)
            new_continuous = st.checkbox("Continuous from previous level", value=True)
            if st.form_submit_button("＋ Add level") and new_req.strip():
                get_client().table("fitness_test_level").insert({
                    "subtest_id": subtest_id, "level_number": new_level,
                    "requirement_label": new_req.strip(),
                    "input_label": new_input_label.strip() or new_req.strip(),
                    "input_unit": new_unit.strip() or "reps", "threshold_value": new_threshold,
                    "higher_is_better": new_higher, "ratio_denominator": new_ratio,
                    "ratio_offset": new_ratio_offset, "continuous_from_previous": new_continuous,
                }).execute()
                bust_cache()
                st.rerun()
    else:
        st.caption("All 7 levels defined for this subtest.")
# Tab: Onboarding
# ─────────────────────────────────────────────────────────────────────────────

_MIME_BY_EXT = {".png": "image/png", ".jpg": "image/jpeg",
                ".jpeg": "image/jpeg", ".webp": "image/webp"}


def _onboarding_fields(prefix: str, card: OnboardingCard | None) -> dict:
    """Shared inputs for the add and edit forms. Returns the raw values;
    the caller validates them by building an OnboardingCard."""
    c1, c2 = st.columns(2)
    with c1:
        title_en = st.text_input("Title (English) *", value=card.title_en if card else "",
                                 key=f"{prefix}_title_en")
        body_en = st.text_area("Body (English)", value=card.body_en if card else "",
                               height=90, key=f"{prefix}_body_en")
    with c2:
        title_fa = st.text_input("Title (Farsi)", value=(card.title_fa or "") if card else "",
                                 key=f"{prefix}_title_fa")
        body_fa = st.text_area("Body (Farsi)", value=(card.body_fa or "") if card else "",
                               height=90, key=f"{prefix}_body_fa")
    st.caption("Farsi is stored now and shown once the app's Farsi mode exists.")
    builtin = st.selectbox(
        "Built-in picture (used when no image is uploaded, and offline)",
        BUILTIN_IMAGES,
        index=BUILTIN_IMAGES.index(card.builtin_image) if card else 0,
        format_func=lambda v: BUILTIN_IMAGE_LABELS[v],
        key=f"{prefix}_builtin",
    )
    upload = st.file_uploader("Upload an image (optional — PNG, JPG or WebP)",
                              type=["png", "jpg", "jpeg", "webp"],
                              key=f"{prefix}_upload")
    remove_image = False
    if card and card.image_url:
        remove_image = st.checkbox("Remove the uploaded image (use the built-in picture)",
                                   key=f"{prefix}_remove_image")
    links = st.text_area(
        "Buttons (optional, up to 3) — one per line: `label | https://link`",
        value=links_text(card.links) if card else "",
        height=80, key=f"{prefix}_links",
        help="e.g. `Order | https://rahaavi.com/meel/order` — shown under the text.")
    active = st.toggle("Active (shown in the app)", value=card.is_active if card else True,
                       key=f"{prefix}_active")
    return {"title_en": title_en, "body_en": body_en, "title_fa": title_fa,
            "body_fa": body_fa, "builtin_image": builtin, "is_active": active,
            "upload": upload, "remove_image": remove_image, "links": links}


def _resolve_image_url(fields: dict, current: str | None) -> str | None:
    """Uploads a new image to R2 if one was chosen; otherwise keeps or clears
    the current URL."""
    upload = fields["upload"]
    if upload is not None:
        data = upload.getvalue()
        key = r2_key_for(fields["title_en"] or "card", upload.name, data)
        mime = _MIME_BY_EXT[Path(upload.name).suffix.lower()]
        return upload_bytes_to_r2(data, key, mime)
    return None if fields["remove_image"] else current


def _onboarding_preview(card: OnboardingCard) -> None:
    if card.image_url:
        st.image(card.image_url, width=160)
    else:
        st.caption(f"🖼️ Built-in: {BUILTIN_IMAGE_LABELS[card.builtin_image]}")


def tab_onboarding():
    st.header("Onboarding")
    st.caption(
        "The cards a new user sees on first open, after the splash. The app "
        "fetches the **active** cards (in this order) while the splash shows "
        "and caches them — changes need no app update. Offline, it shows the "
        "last cards it fetched, or its built-in ones. People who already "
        "passed onboarding don't see it again."
    )

    if st.button("↺ Reload", key="rel_onb"):
        load_onboarding_cards.clear()

    try:
        rows = load_onboarding_cards()
    except Exception as exc:  # postgrest raises when the table is missing
        st.error(
            "⚠️ Couldn't read `onboarding_cards`. If the table doesn't exist yet, run "
            "`supabase/migrations/0040_onboarding_cards.sql` in the Supabase SQL Editor."
        )
        st.caption(f"{type(exc).__name__}: {exc}")
        return

    cards = [OnboardingCard.from_row(r) for r in rows]
    active = [c for c in cards if c.is_active]
    m1, m2 = st.columns(2)
    m1.metric("Active cards", len(active))
    m2.metric("Inactive", len(cards) - len(active))
    if not active:
        st.warning("No active cards — the app will show its built-in cards.")

    client = get_client()

    for i, card in enumerate(cards):
        status = "🟢" if card.is_active else "⚪"
        with st.expander(f"{status} {i + 1}. {card.title_en}", expanded=False):
            col_preview, col_actions = st.columns([3, 1])
            with col_preview:
                _onboarding_preview(card)
            with col_actions:
                up, down = st.columns(2)
                for col, label, direction in ((up, "⬆️", -1), (down, "⬇️", +1)):
                    patches = move_patches(cards, i, direction)
                    if col.button(label, key=f"onb_move_{card.id}_{direction}",
                                  disabled=not patches):
                        for card_id, position in patches:
                            client.table("onboarding_cards").update(
                                {"position": position, "updated_at": "now()"}
                            ).eq("id", card_id).execute()
                        load_onboarding_cards.clear()
                        st.rerun()

            with st.form(f"onb_edit_{card.id}"):
                fields = _onboarding_fields(f"onb_{card.id}", card)
                if st.form_submit_button("💾 Save card", type="primary"):
                    try:
                        updated = card.with_changes(
                            title_en=fields["title_en"], body_en=fields["body_en"],
                            title_fa=fields["title_fa"], body_fa=fields["body_fa"],
                            builtin_image=fields["builtin_image"],
                            is_active=fields["is_active"],
                            image_url=_resolve_image_url(fields, card.image_url),
                            links=parse_links(fields["links"]),
                        )
                    except ValueError as exc:
                        st.error(str(exc))
                    else:
                        client.table("onboarding_cards").update(
                            {**updated.to_row(), "updated_at": "now()"}
                        ).eq("id", card.id).execute()
                        st.success("✅ Saved.")
                        load_onboarding_cards.clear()
                        st.rerun()

            confirm = st.checkbox("I want to delete this card",
                                  key=f"onb_del_confirm_{card.id}")
            if st.button("🗑️ Delete card", key=f"onb_del_{card.id}",
                         disabled=not confirm):
                client.table("onboarding_cards").delete().eq("id", card.id).execute()
                st.success("Deleted.")
                load_onboarding_cards.clear()
                st.rerun()

    st.divider()
    st.subheader("Add a card")
    with st.form("onb_add", clear_on_submit=True):
        fields = _onboarding_fields("onb_new", None)
        if st.form_submit_button("➕ Add card", type="primary"):
            try:
                new_card = OnboardingCard(
                    title_en=fields["title_en"], body_en=fields["body_en"],
                    title_fa=fields["title_fa"], body_fa=fields["body_fa"],
                    builtin_image=fields["builtin_image"],
                    is_active=fields["is_active"],
                    position=next_position(cards),
                    image_url=_resolve_image_url(fields, None),
                    links=parse_links(fields["links"]),
                )
            except ValueError as exc:
                st.error(str(exc))
            else:
                client.table("onboarding_cards").insert(new_card.to_row()).execute()
                st.success(f"✅ Added “{new_card.title_en}” at the end.")
                load_onboarding_cards.clear()
                st.rerun()


# ─────────────────────────────────────────────────────────────────────────────
# Main
# ─────────────────────────────────────────────────────────────────────────────

def tab_activation():
    st.header("Activation")
    st.caption(
        "Release 1 is for Steady supporters: after signing in, an account needs an "
        "activation code (issue them in **Invite Codes**, one use each). Until then "
        "the app shows the locked screen below, and the database returns no content "
        "(supabase/migrations/0045_activation_gate.sql). Trainers never need a code."
    )
    if st.button("↺ Reload", key="rel_activation"):
        load_locked_screen.clear()
        load_activations.clear()
    try:
        row = load_locked_screen()
        activations = [Activation.from_row(r) for r in load_activations()]
    except Exception as exc:  # postgrest raises when the tables are missing
        st.error(
            "⚠️ Couldn't read the activation tables. If they don't exist yet, run "
            "`supabase/migrations/0045_activation_gate.sql` in the Supabase SQL Editor."
        )
        st.caption(f"{type(exc).__name__}: {exc}")
        return

    st.subheader("Locked screen")
    screen = LockedScreen.from_row(row or {})
    message = st.text_area("Message", value=screen.message, key="locked_message")
    link_label = st.text_input("Button label", value=screen.link_label,
                               key="locked_link_label")
    link_url = st.text_input("Button link (https://…)", value=screen.link_url,
                             key="locked_link_url")
    edited = LockedScreen(message, link_label, link_url)
    problems = edited.problems()
    for problem in problems:
        st.warning(problem)
    if st.button("💾 Save", type="primary", disabled=bool(problems), key="locked_save"):
        get_client().table("activation_gate").upsert(edited.to_row()).execute()
        load_locked_screen.clear()
        st.success("Saved. The locked screen shows it on its next open.")

    st.divider()
    st.subheader("Terms version")
    st.caption(
        "After you update the terms or privacy policy on rahaavi.com, raise the "
        "version and set the date: everyone who agreed to an older version is "
        "asked to agree again on their next launch, with a notice naming the date. "
        "Also update the app's short summaries (consent_texts.dart) when their "
        "meaning changes (supabase/migrations/0049_terms_version_setting.sql)."
    )
    row = row or {}
    if "terms_version" not in row:
        st.warning("Run `supabase/migrations/0049_terms_version_setting.sql` in the "
                   "Supabase SQL Editor first.")
    else:
        current = TermsSetting.from_row(row)
        version = st.number_input("Version", min_value=1, step=1,
                                  value=current.version, key="terms_version")
        updated_on = st.date_input("Published on the website", value=current.updated_on,
                                   key="terms_updated_on")
        edited_terms = TermsSetting(int(version), updated_on)
        terms_problems = edited_terms.problems(current)
        for problem in terms_problems:
            st.warning(problem)
        confirmed = True
        if edited_terms.asks_everyone_again(current):
            confirmed = st.checkbox(
                "Every user will be asked to agree again. Continue?",
                key="terms_confirm")
        if st.button("💾 Save terms version", type="primary",
                     disabled=bool(terms_problems) or not confirmed, key="terms_save"):
            (get_client().table("activation_gate")
             .update(edited_terms.to_row()).eq("id", 1).execute())
            load_locked_screen.clear()
            st.success("Saved. Apps pick it up on their next launch.")

    st.divider()
    st.subheader(f"Activations ({len(activations)})")
    st.caption("Who has access, from a code (never ends) or a Steady membership "
               "(re-checked daily; ends unless renewed).")
    if activations:
        st.dataframe(
            [{"email": a.email, "source": a.source, "code": a.code,
              "activated": a.activated_at,
              "ends": a.expires_at or "never", "steady": a.steady_state}
             for a in activations],
            hide_index=True, use_container_width=True)
        st.download_button("⬇️ Download CSV", activations_csv(activations),
                           file_name="activations.csv", mime="text/csv",
                           key="activations_csv")


def tab_home_card():
    st.header("Home card")
    st.caption(
        "The info card on the app's Home: a title, one line of text and a link to a "
        "page on our website (first use: the meel guide). The app re-reads it on every "
        "start and every 3 hours. When you change the title, text or link, it shows "
        "as **NEW** (raised) until each user opens it — no app update needed."
    )
    if st.button("↺ Reload", key="rel_home_card"):
        load_home_announcement.clear()
    try:
        row = load_home_announcement()
    except Exception as exc:  # postgrest raises when the table is missing
        st.error(
            "⚠️ Couldn't read `home_announcement`. If the table doesn't exist yet, run "
            "`supabase/migrations/0044_home_announcement.sql` in the Supabase SQL Editor."
        )
        st.caption(f"{type(exc).__name__}: {exc}")
        return

    card = HomeAnnouncement.from_row(row or {})
    title = st.text_input("Title", value=card.title, key="home_card_title")
    description = st.text_input("Line of text", value=card.description,
                                key="home_card_description")
    url = st.text_input("Link (https://…)", value=card.url, key="home_card_url")
    is_active = st.checkbox("Show on Home", value=card.is_active, key="home_card_active")

    edited = HomeAnnouncement(title, description, url, is_active)
    problems = edited.problems()
    for problem in problems:
        st.warning(problem)
    if st.button("💾 Save", type="primary", disabled=bool(problems), key="home_card_save"):
        get_client().table("home_announcement").upsert(edited.to_row()).execute()
        load_home_announcement.clear()
        st.success("Saved. Apps pick it up on their next start or within 3 hours.")


def _usage_rows(view: str, user_id: str | None = None, limit: int = 5000) -> list[dict]:
    query = get_client().table(view).select("*")
    if user_id is not None:
        query = query.eq("user_id", user_id)
    return query.limit(limit).execute().data


def tab_usage_study():
    st.header("Usage study")
    st.caption(
        "What testers do in the app (they agreed to it). Pick a tester for their diary, "
        "or open a research question's table. Events and their meaning: "
        "`docs/usage_study/event_catalogue.md`. Needs migrations 0051 + 0052."
    )
    if st.button("↺ Reload", key="usage_reload"):
        load_profiles.clear()

    diary, *rq_tabs = st.tabs(["📔 Tester diary"] + [label for label, _, _ in RQ_VIEWS])

    with diary:
        try:
            profiles = load_profiles()
        except Exception as exc:  # postgrest raises when a table is missing
            st.error("Couldn't read the testers.")
            st.caption(f"{type(exc).__name__}: {exc}")
            return
        by_email = {p.get("email") or p["id"]: p["id"] for p in profiles}
        email = st.selectbox("Tester", list(by_email), key="usage_user")
        if email is None:
            return
        user_id = by_email[email]
        try:
            rows = _usage_rows("usage_timeline", user_id)
            first_use = _usage_rows("usage_rq3_first_use", user_id)
        except Exception as exc:
            st.error("Couldn't read the usage views. Are 0051 and 0052 applied?")
            st.caption(f"{type(exc).__name__}: {exc}")
            return
        if not rows:
            st.info("No usage events from this tester yet.")
            return

        if first_use:
            st.subheader("First use")
            st.dataframe(
                [{"Step": step.label,
                  "When (UTC)": step.at.strftime("%Y-%m-%d %H:%M:%S") if step.at else "—",
                  "Seconds after the previous step": step.seconds_after_previous}
                 for step in first_use_steps(first_use[0])],
                hide_index=True, use_container_width=True)

        visits = group_visits(rows)
        st.subheader(f"{len(visits)} visits")
        for visit in reversed(visits):
            title = (f"{visit.started:%a %d %b %H:%M} · {visit.seconds // 60} min "
                     f"{visit.seconds % 60} s · {len(visit.events)} events")
            with st.expander(title, expanded=visit is visits[-1]):
                st.code("\n".join(timeline_lines(visit)), language=None)

    for tab, (label, view, caption) in zip(rq_tabs, RQ_VIEWS):
        with tab:
            st.caption(caption)
            if st.button(f"Load {label}", key=f"usage_load_{view}"):
                try:
                    st.dataframe(_usage_rows(view), use_container_width=True)
                except Exception as exc:
                    st.error(f"Couldn't read `{view}`.")
                    st.caption(f"{type(exc).__name__}: {exc}")


def main():
    st.set_page_config(page_title="Pahlevani Admin", page_icon="🏛️", layout="wide")
    # Default tab strip is a single scrollable row — wrap onto multiple rows
    # instead once the window is too narrow to show every tab at once.
    st.markdown(
        """
        <style>
        div[data-baseweb="tab-list"] {
            flex-wrap: wrap;
            row-gap: 4px;
        }
        </style>
        """,
        unsafe_allow_html=True,
    )
    st.title("🏛️  Pahlevani Admin")
    project_id = SUPABASE_URL.split("//")[-1].split(".")[0]
    st.caption(f"Supabase · `{project_id}`")

    t1, t2, t3, t4, t5, t6, t7, t8, t9, t10, t11, t12, t13, t14, t15, t16, t17 = st.tabs([
        "🤸  Movements",
        "📋  Sessions",
        "🗺️  Path",
        "🔍  Inspector",
        "🎙️  Movement Types",
        "🎵  Recordings",
        "🚦  Release Gate",
        "🧑‍🏫  Trainer Role",
        "🎟️  Invite Codes",
        "👤  Users",
        "🧰  Utility",
        "🏋️  Fitness Test",
        "👋  Onboarding",
        "📣  Home card",
        "🔓  Activation",
        "🔬  Usage study",
        "🪜  Ladders",
    ])
    with t1: tab_movements()
    with t2: tab_sessions()
    with t3: tab_path()
    with t4: tab_inspector()
    with t5: tab_movement_types()
    with t6: tab_audio_tracks()
    with t7: tab_release_gate()
    with t8: tab_grant_trainer()
    with t9: tab_invite_codes()
    with t10: tab_users()
    with t11: tab_utility()
    with t12: tab_fitness_test_criteria()
    with t13: tab_onboarding()
    with t14: tab_home_card()
    with t15: tab_activation()
    with t16: tab_usage_study()
    with t17: tab_ladders()


if __name__ == "__main__":
    main()
