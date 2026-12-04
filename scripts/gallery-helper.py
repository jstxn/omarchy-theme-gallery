#!/usr/bin/env python3
"""Backend helper for the Omarchy Theme Gallery shell plugin.

Uses only the Python 3 standard library plus system curl and bash so the
plugin installs and runs with zero compilation on any Omarchy machine.
"""

from __future__ import annotations

import argparse
import base64
import colorsys
import concurrent.futures
import configparser
import hashlib
import html
import json
import os
import re
import shutil
import signal
import struct
import subprocess
import sys
import tempfile
import time
import zlib
from pathlib import Path

SITE = os.environ.get("THEME_GALLERY_SITE", "https://omarchy.org").rstrip("/")
SLUG_RE = re.compile(r"^[a-z0-9_][a-z0-9._+-]*$")
HEX_RE = re.compile(r"^#[0-9a-fA-F]{6}$")
ANCHOR_RE = re.compile(
    r'<a\b[^>]*\bhref="(https://github\.com/[A-Za-z0-9-]+/[A-Za-z0-9][A-Za-z0-9_.-]*/?)"[^>]*>\s*(<img\b[^>]*>)'
)
IMAGE_RE = re.compile(
    r"/assets/themes/([a-zA-Z0-9][a-zA-Z0-9._+-]*)\.(?:webp|png|jpe?g|gif|avif)"
)
ALT_RE = re.compile(r'\balt="([^"]*)"')
PREFIX_RE = re.compile(r"^omarchy-")
SUFFIX_RE = re.compile(r"(?:-theme)?(?:\.git)?/?$")
GITHUB_REPO_RE = re.compile(
    r"^https://github\.com/([A-Za-z0-9-]+)/([A-Za-z0-9][A-Za-z0-9_.-]*)/?$"
)
PALETTE_ASSIGN_RE = re.compile(
    r"""^[ \t]*(accent|background|bg|color0)[ \t]*=[ \t]*["'](#[a-fA-F0-9]{6})["']""",
    re.MULTILINE,
)

MODES = ("light", "dark")
# Upper bound for one apply or install, including the theme clone.
APPLY_TIMEOUT = float(os.environ.get("THEME_GALLERY_APPLY_TIMEOUT") or 180)

MAX_CATALOG_BYTES = 2_500_000
MAX_PREVIEW_BYTES = 4_000_000
MAX_PALETTE_BYTES = 32 * 1024
MAX_CATALOG_ENTRIES = 2000
IMAGE_EXTENSIONS = (".webp", ".png", ".jpg", ".jpeg", ".gif", ".bmp")
PREVIEW_NAMES = tuple("preview" + ext for ext in IMAGE_EXTENSIONS)


def env_paths() -> dict[str, Path]:
    home = Path(os.environ.get("HOME", str(Path.home())))
    xdg_cache = Path(os.environ.get("XDG_CACHE_HOME") or (home / ".cache"))
    xdg_config = Path(os.environ.get("XDG_CONFIG_HOME") or (home / ".config"))
    omarchy_path = Path(os.environ.get("OMARCHY_PATH", "/usr/share/omarchy"))
    stock_override = os.environ.get("THEME_GALLERY_STOCK_THEMES")
    stock_themes = Path(stock_override) if stock_override else (omarchy_path / "themes")
    omarchy_bin = Path(
        os.environ.get("THEME_GALLERY_OMARCHY_BIN")
        or str(omarchy_path / "bin" / "omarchy")
    )
    return {
        "home": home,
        "cache": xdg_cache / "omarchy-theme-gallery",
        "config": xdg_config / "omarchy-theme-gallery",
        "current": home / ".local/state/omarchy/current",
        "user_themes": home / ".config/omarchy/themes",
        "stock_themes": stock_themes,
        "omarchy_bin": omarchy_bin,
    }


def pretty_name(slug: str) -> str:
    return " ".join(word[:1].upper() + word[1:] for word in slug.split("-"))


def parse_gallery(raw_html: str) -> list[dict[str, str]]:
    seen: set[str] = set()
    rows: list[dict[str, str]] = []
    for match in ANCHOR_RE.finditer(raw_html):
        repo = match.group(1)
        img_tag = match.group(2)
        preview = IMAGE_RE.search(img_tag)
        if not preview:
            continue

        key = preview.group(1).lower()
        tail = repo[:-1] if repo.endswith("/") else repo
        slug = tail.rsplit("/", 1)[-1].lower()
        slug = SUFFIX_RE.sub("", PREFIX_RE.sub("", slug))
        if not SLUG_RE.match(slug) or key in seen:
            continue

        alt_match = ALT_RE.search(img_tag)
        name = html.unescape(alt_match.group(1)).strip() if alt_match else ""
        if name.lower().endswith(" theme screenshot"):
            name = name[:-17].strip()
        if not name or len(name) > 120:
            name = pretty_name(key)

        seen.add(key)
        rows.append(
            {
                "key": key,
                "name": name,
                "slug": slug,
                "repo": repo,
                "remote": SITE + preview.group(0),
            }
        )
        if len(rows) == MAX_CATALOG_ENTRIES:
            break
    return rows


def accent_family(hex_color: str) -> str:
    if not hex_color or not HEX_RE.match(hex_color):
        return ""
    r = int(hex_color[1:3], 16) / 255.0
    g = int(hex_color[3:5], 16) / 255.0
    b = int(hex_color[5:7], 16) / 255.0
    h, lightness, saturation = colorsys.rgb_to_hls(r, g, b)
    if saturation < 0.16 or lightness < 0.08 or lightness > 0.94:
        return "neutral"
    hue = h * 360.0
    if hue < 15.0 or hue >= 345.0:
        return "red"
    if hue < 43.0:
        return "orange"
    if hue < 70.0:
        return "yellow"
    if hue < 160.0:
        return "green"
    if hue < 198.0:
        return "teal"
    if hue < 252.0:
        return "blue"
    if hue < 295.0:
        return "purple"
    return "pink"


def read_palette(data: bytes) -> dict[str, str]:
    if len(data) > MAX_PALETTE_BYTES:
        return {}
    text = data.decode("utf-8", errors="replace")
    found: dict[str, str] = {}
    for match in PALETTE_ASSIGN_RE.finditer(text):
        found[match.group(1)] = match.group(2).upper()

    colors: dict[str, str] = {}
    background = found.get("background") or found.get("bg") or found.get("color0")
    if background:
        colors["background"] = background
    if "accent" in found:
        colors["accent"] = found["accent"]
    return colors


def read_palette_file(path: Path) -> dict[str, str]:
    try:
        with path.open("rb") as handle:
            return read_palette(handle.read(MAX_PALETTE_BYTES + 1))
    except OSError:
        return {}


def effective_palette(remote: dict[str, str], local: dict[str, str]) -> dict[str, str]:
    merged = dict(remote)
    merged.update(local)
    accent = merged.get("accent")
    if accent:
        merged["family"] = accent_family(accent)
    return merged


def palette_url(repo: str) -> str:
    match = GITHUB_REPO_RE.match(repo or "")
    if not match:
        return ""
    owner, name = match.group(1), match.group(2)
    if name.lower().endswith(".git"):
        name = name[:-4]
    return f"https://raw.githubusercontent.com/{owner}/{name}/HEAD/colors.toml"


def palette_cache_path(cache_dir: Path, url: str) -> Path:
    digest = hashlib.sha256(url.encode("utf-8")).hexdigest()
    return cache_dir / "palettes" / f"{digest}.toml"


def solid_background_path(home: Path, slug: str) -> Path:
    return home / ".config/omarchy/backgrounds" / slug / "omarchy-theme-gallery-solid.png"


def atomic_write(path: Path, data: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=".tmp-", dir=str(path.parent))
    tmp_path = Path(tmp_name)
    try:
        with os.fdopen(fd, "wb") as handle:
            handle.write(data)
        os.replace(tmp_path, path)
    except Exception:
        try:
            tmp_path.unlink(missing_ok=True)
        except OSError:
            pass
        raise


def is_own_file(path: Path) -> bool:
    """A regular file inside the theme folder itself; a theme checkout's symlink could point anywhere."""
    return path.is_file() and not path.is_symlink()


def find_preview(theme_dir: Path) -> str:
    try:
        entries = sorted(p for p in theme_dir.iterdir() if is_own_file(p))
    except OSError:
        return ""
    by_lower = {p.name.lower(): p for p in entries}
    for name in PREVIEW_NAMES:
        if name in by_lower:
            return str(by_lower[name].resolve())
    bg_dir = theme_dir / "backgrounds"
    if bg_dir.is_symlink():
        return ""
    try:
        backgrounds = sorted(
            p
            for p in bg_dir.iterdir()
            if is_own_file(p) and p.suffix.lower() in IMAGE_EXTENSIONS
        )
    except OSError:
        return ""
    return str(backgrounds[0].resolve()) if backgrounds else ""


def load_favorites(config_dir: Path) -> list[str]:
    json_path = config_dir / "favorites.json"
    if json_path.is_file():
        try:
            raw = json.loads(json_path.read_text(encoding="utf-8"))
            if isinstance(raw, list):
                return sorted(
                    {s for s in raw if isinstance(s, str) and SLUG_RE.match(s)}
                )
        except (OSError, json.JSONDecodeError):
            pass

    # Migrate legacy favorites.ini from the standalone Qt app if present.
    ini_path = config_dir / "favorites.ini"
    if ini_path.is_file():
        parser = configparser.ConfigParser(interpolation=None)
        try:
            parser.read(ini_path, encoding="utf-8")
            if parser.has_section("themes"):
                return sorted(
                    {
                        k
                        for k, v in parser.items("themes")
                        if SLUG_RE.match(k) and v.strip().lower() != "false"
                    }
                )
        except (OSError, configparser.Error):
            pass
    return []


def save_favorites(config_dir: Path, slugs: list[str]) -> list[str]:
    clean = sorted({s for s in slugs if isinstance(s, str) and SLUG_RE.match(s)})
    atomic_write(
        config_dir / "favorites.json",
        (json.dumps(clean, indent=2) + "\n").encode("utf-8"),
    )
    return clean


def clean_modes(raw: object) -> dict[str, dict[str, str]]:
    modes: dict[str, dict[str, str]] = {}
    if not isinstance(raw, dict):
        return modes
    for name in MODES:
        item = raw.get(name)
        if not isinstance(item, dict):
            continue
        slug = item.get("slug")
        repo = item.get("repo") or ""
        if (
            isinstance(slug, str)
            and SLUG_RE.match(slug)
            and isinstance(repo, str)
            and (not repo or GITHUB_REPO_RE.match(repo))
        ):
            modes[name] = {"slug": slug, "repo": repo}
    return modes


def load_modes(config_dir: Path) -> dict[str, dict[str, str]]:
    try:
        raw = json.loads((config_dir / "modes.json").read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return {}
    return clean_modes(raw)


def is_light(hex_color: str) -> bool:
    r, g, b = (int(hex_color[i : i + 2], 16) / 255.0 for i in (1, 3, 5))
    return 0.2126 * r + 0.7152 * g + 0.0722 * b > 0.5


def scan_installed_dirs(paths: dict[str, Path]) -> dict[str, Path]:
    installed: dict[str, Path] = {}
    for root in (paths["stock_themes"], paths["user_themes"]):
        if not root.is_dir():
            continue
        try:
            children = sorted(root.iterdir(), key=lambda p: p.name)
        except OSError:
            continue
        for child in children:
            if child.is_dir() and SLUG_RE.match(child.name):
                installed[child.name] = child
    return installed


def read_active_theme(paths: dict[str, Path]) -> str:
    try:
        return (paths["current"] / "theme.name").read_text(encoding="utf-8").strip()
    except OSError:
        return ""


def build_snapshot(paths: dict[str, Path], catalog: list[dict[str, str]]) -> dict:
    installed_dirs = scan_installed_dirs(paths)
    cache_dir = paths["cache"]
    home = paths["home"]

    listed: set[str] = set()
    entries: list[dict] = []
    theme_palettes: dict[str, dict[str, str]] = {}

    def record_palette(row: dict, directory: Path | None) -> None:
        key = row["key"]
        url = palette_url(row.get("repo", ""))
        local = read_palette_file(directory / "colors.toml") if directory else {}
        cache_path = palette_cache_path(cache_dir, url) if url else None
        remote = (
            {}
            if (not cache_path or len(local) == 2)
            else read_palette_file(cache_path)
        )
        theme_palettes[key] = effective_palette(remote, local)
        row["paletteChecked"] = (
            not url or len(local) == 2 or is_palette_cache_fresh(cache_path)
        )

    for raw in catalog:
        row = dict(raw)
        slug = row["slug"]
        key = row["key"]
        local_slug = slug if slug in installed_dirs else key
        is_installed = local_slug in installed_dirs
        row["installed"] = is_installed
        row["local"] = find_preview(installed_dirs[local_slug]) if is_installed else ""
        remote_name = row.get("remote", "").rsplit("/", 1)[-1]
        cached_preview = cache_dir / remote_name if remote_name else None
        row["cachedPreview"] = (
            str(cached_preview)
            if (cached_preview and cached_preview.is_file() and cached_preview.stat().st_size > 0)
            else ""
        )
        if is_installed:
            row["slug"] = local_slug
            row["solidBackground"] = solid_background_path(home, local_slug).is_file()
            listed.add(local_slug)
        else:
            row["solidBackground"] = False
        record_palette(row, installed_dirs[local_slug] if is_installed else None)
        entries.append(row)

    for slug, directory in installed_dirs.items():
        if slug in listed:
            continue
        row = {
            "key": "local:" + slug,
            "slug": slug,
            "name": pretty_name(slug),
            "repo": "",
            "remote": "",
            "local": find_preview(directory),
            "installed": True,
            "solidBackground": solid_background_path(home, slug).is_file(),
        }
        record_palette(row, directory)
        entries.append(row)

    entries.sort(key=lambda item: (item["name"].casefold(), item["name"]))
    return {
        "active": read_active_theme(paths),
        "entries": entries,
        "themePalettes": theme_palettes,
        "favorites": load_favorites(paths["config"]),
        "modes": load_modes(paths["config"]),
    }


def load_cached_catalog(paths: dict[str, Path]) -> list[dict[str, str]]:
    gallery_html = paths["cache"] / "gallery.html"
    try:
        return parse_gallery(gallery_html.read_text(encoding="utf-8", errors="replace"))
    except OSError:
        return []


def curl_fetch(url: str, max_bytes: int, timeout: int) -> tuple[int, bytes, str]:
    """Fetch an HTTPS URL using system curl with strict protocol/size limits."""
    with tempfile.NamedTemporaryFile(delete=False) as tmp:
        tmp_path = Path(tmp.name)
    try:
        proc = subprocess.run(
            [
                "/usr/bin/curl",
                "--silent",
                "--show-error",
                "--location",
                "--proto",
                "=https",
                "--proto-redir",
                "=https",
                "--max-time",
                str(timeout),
                "--max-filesize",
                str(max_bytes),
                "--output",
                str(tmp_path),
                "--write-out",
                "%{http_code}",
                url,
            ],
            capture_output=True,
            text=True,
            check=False,
        )
        status_str = proc.stdout.strip()
        status = int(status_str) if status_str.isdigit() else 0
        if proc.returncode != 0:
            return status, b"", proc.stderr.strip() or f"curl exited {proc.returncode}"
        data = tmp_path.read_bytes()
        if len(data) > max_bytes:
            return status, b"", "response exceeded size limit"
        return status, data, ""
    finally:
        tmp_path.unlink(missing_ok=True)


def make_solid_png_base64(hex_color: str) -> str:
    if not HEX_RE.match(hex_color):
        raise ValueError("Invalid hex color")
    r = int(hex_color[1:3], 16)
    g = int(hex_color[3:5], 16)
    b = int(hex_color[5:7], 16)
    width = height = 16
    row = b"\x00" + bytes((r, g, b)) * width
    raw = row * height

    def chunk(tag: bytes, payload: bytes) -> bytes:
        crc = zlib.crc32(tag + payload) & 0xFFFFFFFF
        return struct.pack(">I", len(payload)) + tag + payload + struct.pack(">I", crc)

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    png = (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"IDAT", zlib.compress(raw, level=6))
        + chunk(b"IEND", b"")
    )
    return base64.b64encode(png).decode("ascii")


def is_palette_cache_fresh(path: Path) -> bool:
    try:
        st = path.stat()
    except OSError:
        return False
    age = time.time() - st.st_mtime
    ttl = (7 if st.st_size > 0 else 1) * 86400
    return 0 <= age < ttl


def resolve_palette_target(
    paths: dict[str, Path],
    installed_dirs: dict[str, Path],
    key: str,
    slug: str,
    repo: str,
) -> tuple[str, dict[str, str], Path] | None:
    """Return (url, local_palette, cache_path) if a remote palette fetch is needed."""
    url = palette_url(repo)
    if not url:
        return None
    local_slug = slug if slug in installed_dirs else key
    local_dir = installed_dirs.get(local_slug)
    local = read_palette_file(local_dir / "colors.toml") if local_dir else {}
    if len(local) == 2:
        return None
    cache_path = palette_cache_path(paths["cache"], url)
    if is_palette_cache_fresh(cache_path):
        return None
    return url, local, cache_path


def fetch_resolved_palette(
    key: str,
    url: str,
    local: dict[str, str],
    cache_path: Path,
) -> tuple[str, dict[str, str]] | None:
    status, data, err = curl_fetch(url, MAX_PALETTE_BYTES, timeout=7)
    if err:
        return None
    if status == 200:
        atomic_write(cache_path, data)
        return key, effective_palette(read_palette(data), local)
    if status == 404:
        atomic_write(cache_path, b"")
        return key, effective_palette({}, local)
    return None


def cmd_scan(paths: dict[str, Path]) -> int:
    catalog = load_cached_catalog(paths)
    print(json.dumps(build_snapshot(paths, catalog)))
    return 0


def cmd_refresh(paths: dict[str, Path]) -> int:
    status, data, err = curl_fetch(SITE + "/themes/", MAX_CATALOG_BYTES, timeout=15)
    if err or status != 200:
        print(err or f"HTTP {status}", file=sys.stderr)
        return 1
    parsed = parse_gallery(data.decode("utf-8", errors="replace"))
    if not parsed:
        print("No themes found in gallery response.", file=sys.stderr)
        return 1
    atomic_write(paths["cache"] / "gallery.html", data)
    print(json.dumps(build_snapshot(paths, parsed)))
    return 0


def cmd_preview(paths: dict[str, Path], remote_url: str) -> int:
    prefix = SITE + "/assets/themes/"
    if not remote_url.startswith(prefix):
        print("Invalid preview URL.", file=sys.stderr)
        return 1
    filename = remote_url[len(prefix) :]
    if not filename or "/" in filename or ".." in filename or not re.match(
        r"^[a-zA-Z0-9][a-zA-Z0-9._+-]*\.(?:webp|png|jpe?g|gif|avif)$", filename
    ):
        print("Invalid preview filename.", file=sys.stderr)
        return 1
    target = paths["cache"] / filename
    if target.is_file() and target.stat().st_size > 0:
        print(str(target))
        return 0
    status, data, err = curl_fetch(remote_url, MAX_PREVIEW_BYTES, timeout=15)
    if err or status != 200 or not data:
        print(err or f"HTTP {status}", file=sys.stderr)
        return 1
    atomic_write(target, data)
    print(str(target))
    return 0


def cmd_palette_one(paths: dict[str, Path], key: str, slug: str, repo: str) -> int:
    installed_dirs = scan_installed_dirs(paths)
    target = resolve_palette_target(paths, installed_dirs, key, slug, repo)
    if not target:
        return 0
    result = fetch_resolved_palette(key, *target)
    if result:
        r_key, palette = result
        print(json.dumps({"updates": {r_key: palette}}), flush=True)
    return 0


def cmd_palettes(paths: dict[str, Path]) -> int:
    catalog = load_cached_catalog(paths)
    installed_dirs = scan_installed_dirs(paths)
    pending: list[tuple[str, str, dict[str, str], Path]] = []
    seen_keys: set[str] = set()
    for row in catalog:
        key = row["key"]
        if key in seen_keys:
            continue
        target = resolve_palette_target(
            paths, installed_dirs, key, row["slug"], row["repo"]
        )
        if not target:
            continue
        seen_keys.add(key)
        pending.append((key, *target))

    if not pending:
        return 0

    batch: dict[str, dict[str, str]] = {}
    last_flush = time.monotonic()

    def flush() -> None:
        nonlocal last_flush
        if batch:
            print(json.dumps({"updates": batch}), flush=True)
            batch.clear()
            last_flush = time.monotonic()

    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        futures = [
            pool.submit(fetch_resolved_palette, key, url, local, cache_path)
            for key, url, local, cache_path in pending
        ]
        for fut in concurrent.futures.as_completed(futures):
            try:
                res = fut.result()
            except Exception:
                continue
            if res:
                r_key, palette = res
                batch[r_key] = palette
                if len(batch) >= 8 or (time.monotonic() - last_flush) >= 0.12:
                    flush()
    flush()
    return 0


def cmd_favorite(paths: dict[str, Path], slug: str) -> int:
    if not SLUG_RE.match(slug):
        print("Invalid theme slug.", file=sys.stderr)
        return 1
    favorites = load_favorites(paths["config"])
    if slug in favorites:
        favorites.remove(slug)
    else:
        favorites.append(slug)
    updated = save_favorites(paths["config"], favorites)
    print(json.dumps(updated))
    return 0


def run_bounded(args: list[str]) -> int:
    """Run a command in its own process group and stop the whole group if it outlives APPLY_TIMEOUT."""
    proc = subprocess.Popen(args, start_new_session=True)
    try:
        return proc.wait(timeout=APPLY_TIMEOUT)
    except subprocess.TimeoutExpired:
        # SIGKILL catches anything in the group that ignored SIGTERM.
        for sig in (signal.SIGTERM, signal.SIGKILL):
            try:
                os.killpg(proc.pid, sig)
            except ProcessLookupError:
                break
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                pass
        proc.wait()
        print(f"Timed out after {APPLY_TIMEOUT:g} seconds.", file=sys.stderr)
        return 124


def cmd_apply(
    paths: dict[str, Path],
    slug: str,
    repo: str,
    background: str,
    solid: bool,
) -> int:
    if not SLUG_RE.match(slug):
        print("Invalid theme slug.", file=sys.stderr)
        return 1
    if repo and not GITHUB_REPO_RE.match(repo):
        print("Invalid repository URL.", file=sys.stderr)
        return 1

    user_dir = paths["user_themes"] / slug
    stock_dir = paths["stock_themes"] / slug
    is_installed = user_dir.is_dir() or stock_dir.is_dir()
    if not is_installed and (user_dir.exists() or user_dir.is_symlink() or not repo):
        print(
            "The local theme folder already exists or the gallery link is unavailable.",
            file=sys.stderr,
        )
        return 1

    png_b64 = ""
    if solid:
        if not background or not HEX_RE.match(background):
            print("This theme has no known background color.", file=sys.stderr)
            return 1
        png_b64 = make_solid_png_base64(background)

    omarchy = str(paths["omarchy_bin"])
    if not os.access(omarchy, os.X_OK):
        resolved = shutil.which("omarchy")
        if not resolved:
            print("Could not find the Omarchy theme command.", file=sys.stderr)
            return 1
        omarchy = resolved

    solid_path = solid_background_path(paths["home"], slug)
    marker = user_dir / ".git" / "theme-gallery-no-wallpapers"
    if solid or solid_path.is_file() or marker.is_file():
        apply_script = Path(__file__).resolve().parent / "apply-background.sh"
        return run_bounded(
            [
                "/usr/bin/bash",
                str(apply_script),
                str(paths["home"]),
                omarchy,
                slug,
                "" if is_installed else repo,
                str(solid_path),
                png_b64,
            ]
        )

    return run_bounded(
        [omarchy, "theme", "set", slug]
        if is_installed
        else [omarchy, "theme", "install", repo]
    )


def cmd_set_modes(paths: dict[str, Path], raw: str) -> int:
    try:
        modes = clean_modes(json.loads(raw))
    except json.JSONDecodeError:
        print("Invalid light and dark mode themes.", file=sys.stderr)
        return 1
    atomic_write(
        paths["config"] / "modes.json",
        (json.dumps(modes, indent=2) + "\n").encode("utf-8"),
    )
    print(json.dumps(modes))
    return 0


def cmd_mode(paths: dict[str, Path], name: str) -> int:
    modes = load_modes(paths["config"])
    if name == "toggle":
        active = read_active_theme(paths)
        if active == modes.get("dark", {}).get("slug"):
            name = "light"
        elif active == modes.get("light", {}).get("slug"):
            name = "dark"
        else:
            # Neither saved theme is active: switch away from the current theme's brightness.
            current = read_palette_file(paths["current"] / "theme" / "colors.toml")
            background = current.get("background", "")
            name = "dark" if background and is_light(background) else "light"

    target = modes.get(name)
    if not target:
        print(f"No {name} mode theme is set.", file=sys.stderr)
        return 1
    slug = target["slug"]
    directory = scan_installed_dirs(paths).get(slug)
    # Switching modes never installs: it often runs from a key binding with the gallery closed.
    if not directory:
        print(
            f"The {name} mode theme “{slug}” is not installed. Install it from the gallery first.",
            file=sys.stderr,
        )
        return 1
    palette = read_palette_file(directory / "colors.toml")
    # Keep a solid background the user already chose for this theme; apply without --solid removes it.
    solid = solid_background_path(paths["home"], slug).is_file()
    return cmd_apply(paths, slug, "", palette.get("background", ""), solid)


def update_available(plugin_dir: Path) -> bool:
    """True when the checkout's origin default branch has a commit that HEAD does not contain."""
    if not (plugin_dir / ".git").exists():
        return False
    env = dict(
        os.environ,
        GIT_TERMINAL_PROMPT="0",
        GIT_SSH_COMMAND=os.environ.get("GIT_SSH_COMMAND", "ssh -oBatchMode=yes"),
    )

    def git(*args: str, timeout: float | None = None) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            ["git", "-C", str(plugin_dir), *args],
            capture_output=True,
            text=True,
            env=env,
            timeout=timeout,
            check=False,
        )

    try:
        remote = git("ls-remote", "origin", "HEAD", timeout=10)
    except subprocess.TimeoutExpired:
        return False
    fields = remote.stdout.split()
    if remote.returncode != 0 or not fields:
        return False
    # Already in HEAD's history means nothing new, e.g. a development checkout that is ahead.
    return git("merge-base", "--is-ancestor", fields[0], "HEAD").returncode != 0


def cmd_update_check() -> int:
    plugin_dir = Path(__file__).resolve().parent.parent
    print(json.dumps({"available": update_available(plugin_dir)}))
    return 0


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(prog="gallery-helper")
    sub = parser.add_subparsers(dest="cmd", required=True)
    sub.add_parser("scan")
    sub.add_parser("refresh")
    p_prev = sub.add_parser("preview")
    p_prev.add_argument("url")
    p_one = sub.add_parser("palette-one")
    p_one.add_argument("--key", required=True)
    p_one.add_argument("--slug", required=True)
    p_one.add_argument("--repo", required=True)
    sub.add_parser("palettes")
    p_fav = sub.add_parser("favorite")
    p_fav.add_argument("slug")
    p_apply = sub.add_parser("apply")
    p_apply.add_argument("--slug", required=True)
    p_apply.add_argument("--repo", default="")
    p_apply.add_argument("--background", default="")
    p_apply.add_argument("--solid", action="store_true")
    p_modes = sub.add_parser("set-modes")
    p_modes.add_argument("modes")
    p_mode = sub.add_parser("mode")
    p_mode.add_argument("name", choices=(*MODES, "toggle"))
    sub.add_parser("update-check")

    args = parser.parse_args(argv)
    paths = env_paths()
    if args.cmd == "scan":
        return cmd_scan(paths)
    if args.cmd == "refresh":
        return cmd_refresh(paths)
    if args.cmd == "preview":
        return cmd_preview(paths, args.url)
    if args.cmd == "palette-one":
        return cmd_palette_one(paths, args.key, args.slug, args.repo)
    if args.cmd == "palettes":
        return cmd_palettes(paths)
    if args.cmd == "favorite":
        return cmd_favorite(paths, args.slug)
    if args.cmd == "apply":
        return cmd_apply(paths, args.slug, args.repo, args.background, args.solid)
    if args.cmd == "set-modes":
        return cmd_set_modes(paths, args.modes)
    if args.cmd == "mode":
        return cmd_mode(paths, args.name)
    if args.cmd == "update-check":
        return cmd_update_check()
    return 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
