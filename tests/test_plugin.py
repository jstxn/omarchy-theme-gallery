#!/usr/bin/env python3
"""Unit and contract tests for Omarchy Theme Gallery shell plugin."""

from __future__ import annotations

import base64
import importlib.machinery
import importlib.util
import json
import os
import shutil
import stat
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
HELPER_PATH = ROOT / "scripts" / "gallery-helper.py"
SETUP_MENU_PATH = ROOT / "bin" / "setup-menu"


def load_module(name: str, path: Path):
    loader = importlib.machinery.SourceFileLoader(name, str(path))
    spec = importlib.util.spec_from_loader(name, loader)
    assert spec is not None
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


helper = load_module("gallery_helper", HELPER_PATH)
setup_menu = load_module("setup_menu", SETUP_MENU_PATH)


class GalleryHelperParsingTests(unittest.TestCase):
    def test_parse_gallery_filters_non_github_and_unescapes_html(self):
        sample = (
            '<a href="https://github.com/user/omarchy-night-theme">'
            '<img src="/assets/themes/night.webp" alt="Night &amp; Day theme screenshot"></a>'
            '<a href="https://evil.invalid/repo">'
            '<img src="/assets/themes/invalid.webp" alt="Evil"></a>'
            '<a href="https://github.com/user/omarchy-night-theme">'
            '<img src="/assets/themes/night.webp" alt="Duplicate"></a>'
        )
        rows = helper.parse_gallery(sample)
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["slug"], "night")
        self.assertEqual(rows[0]["name"], "Night & Day")
        self.assertEqual(rows[0]["key"], "night")
        self.assertTrue(rows[0]["remote"].endswith("/assets/themes/night.webp"))

    def test_palette_parsing_and_accent_family(self):
        palette = helper.effective_palette(
            helper.read_palette(b"accent = '#F5C2e7'\nbg = \"#1e1e2e\"\n"),
            {},
        )
        self.assertEqual(palette["accent"], "#F5C2E7")
        self.assertEqual(palette["background"], "#1E1E2E")
        self.assertEqual(palette["family"], "pink")
        self.assertEqual(helper.accent_family("#727272"), "neutral")
        self.assertEqual(helper.accent_family("#7FBBB3"), "teal")
        self.assertEqual(helper.accent_family("not-a-color"), "")
        self.assertEqual(
            helper.palette_url("https://github.com/person/theme.git"),
            "https://raw.githubusercontent.com/person/theme/HEAD/colors.toml",
        )
        self.assertEqual(helper.palette_url("https://evil.invalid/a/b"), "")

    def test_solid_png_generation_produces_valid_16x16_png(self):
        b64 = helper.make_solid_png_base64("#1E1E2E")
        raw = base64.b64decode(b64)
        self.assertTrue(raw.startswith(b"\x89PNG\r\n\x1a\n"))
        # Width and height in IHDR chunk (bytes 16..24).
        self.assertEqual(int.from_bytes(raw[16:20], "big"), 16)
        self.assertEqual(int.from_bytes(raw[20:24], "big"), 16)
        with self.assertRaises(ValueError):
            helper.make_solid_png_base64("red")


class GalleryHelperWorkflowTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.home = Path(self.tmp.name) / "home"
        self.stock = Path(self.tmp.name) / "stock-themes"
        self.cache = self.home / ".cache"
        self.config = self.home / ".config"
        self.home.mkdir(parents=True)
        self.stock.mkdir(parents=True)

        # Create a stock theme with colors.toml and preview.png.
        everforest = self.stock / "everforest"
        everforest.mkdir(parents=True)
        (everforest / "colors.toml").write_text(
            'accent = "#7fbbb3"\nbackground = "#2d353b"\n', encoding="utf-8"
        )
        (everforest / "preview.png").write_bytes(
            base64.b64decode(helper.make_solid_png_base64("#2D353B"))
        )

        # Mark active theme.
        current = self.home / ".local/state/omarchy/current"
        current.mkdir(parents=True)
        (current / "theme.name").write_text("everforest\n", encoding="utf-8")

        # Fake omarchy CLI recording invocations.
        self.log_file = Path(self.tmp.name) / "omarchy.log"
        self.fake_omarchy = Path(self.tmp.name) / "fake-omarchy"
        self.fake_omarchy.write_text(
            "#!/usr/bin/env bash\n"
            "set -euo pipefail\n"
            f'printf "%s\\n" "$*" >> "{self.log_file}"\n'
            f'current="{current}"\n'
            'if [[ $1 == "theme" && $2 == "set" ]]; then\n'
            '  printf "%s\\n" "$3" > "$current/theme.name"\n'
            'elif [[ $1 == "theme" && $2 == "bg" && $3 == "set" ]]; then\n'
            '  ln -sf "$4" "$current/background"\n'
            'elif [[ $1 == "theme" && $2 == "bg" && $3 == "next" ]]; then\n'
            '  ln -sf "/tmp/restored-wallpaper.png" "$current/background"\n'
            "fi\n",
            encoding="utf-8",
        )
        self.fake_omarchy.chmod(self.fake_omarchy.stat().st_mode | stat.S_IEXEC)

        self.env = os.environ.copy()
        self.env.update(
            {
                "HOME": str(self.home),
                "XDG_CACHE_HOME": str(self.cache),
                "XDG_CONFIG_HOME": str(self.config),
                "THEME_GALLERY_STOCK_THEMES": str(self.stock),
                "THEME_GALLERY_OMARCHY_BIN": str(self.fake_omarchy),
            }
        )

    def tearDown(self):
        self.tmp.cleanup()

    def run_helper(self, *args: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            ["/usr/bin/python3", str(HELPER_PATH), *args],
            env=self.env,
            capture_output=True,
            text=True,
            check=False,
        )

    def test_scan_migrates_legacy_ini_and_toggles_favorites(self):
        cfg_dir = self.config / "omarchy-theme-gallery"
        cfg_dir.mkdir(parents=True)
        (cfg_dir / "favorites.ini").write_text(
            "[themes]\neverforest=true\n", encoding="utf-8"
        )

        res = self.run_helper("scan")
        self.assertEqual(res.returncode, 0, res.stderr)
        data = json.loads(res.stdout)
        self.assertEqual(data["active"], "everforest")
        self.assertEqual(data["favorites"], ["everforest"])
        self.assertEqual(len(data["entries"]), 1)
        self.assertEqual(
            data["themePalettes"]["local:everforest"]["family"], "teal"
        )

        # Toggle off -> writes favorites.json cleanly.
        res = self.run_helper("favorite", "everforest")
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(json.loads(res.stdout), [])
        self.assertTrue((cfg_dir / "favorites.json").is_file())

    def test_apply_solid_background_and_restore(self):
        # Apply solid background to installed current theme.
        res = self.run_helper(
            "apply",
            "--slug",
            "everforest",
            "--background",
            "#2D353B",
            "--solid",
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        solid_path = (
            self.home
            / ".config/omarchy/backgrounds/everforest/omarchy-theme-gallery-solid.png"
        )
        self.assertTrue(solid_path.is_file())
        self.assertTrue(solid_path.read_bytes().startswith(b"\x89PNG\r\n\x1a\n"))

        # Scan reflects solidBackground = true.
        scan = json.loads(self.run_helper("scan").stdout)
        self.assertTrue(scan["entries"][0]["solidBackground"])

        # Re-apply without --solid restores normal wallpaper and removes solid PNG.
        res = self.run_helper("apply", "--slug", "everforest")
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertFalse(solid_path.exists())
        calls = self.log_file.read_text(encoding="utf-8").splitlines()
        self.assertIn("theme bg next", calls)

    def test_light_dark_modes_save_and_toggle(self):
        latte = self.stock / "latte"
        latte.mkdir()
        (latte / "colors.toml").write_text(
            'accent = "#1e66f5"\nbackground = "#eff1f5"\n', encoding="utf-8"
        )
        current = self.home / ".local/state/omarchy/current"
        solid_path = (
            self.home
            / ".config/omarchy/backgrounds/everforest/omarchy-theme-gallery-solid.png"
        )
        res = self.run_helper(
            "apply", "--slug", "everforest", "--background", "#2D353B", "--solid"
        )
        self.assertEqual(res.returncode, 0, res.stderr)

        self.assertNotEqual(self.run_helper("mode", "toggle").returncode, 0)
        res = self.run_helper(
            "set-modes",
            json.dumps(
                {
                    "light": {"slug": "latte", "repo": ""},
                    "dark": {"slug": "everforest"},
                    "dusk": {"slug": "latte"},
                }
            ),
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        modes = {
            "light": {"slug": "latte", "repo": ""},
            "dark": {"slug": "everforest", "repo": ""},
        }
        self.assertEqual(json.loads(self.run_helper("scan").stdout)["modes"], modes)

        def toggle_to(slug: str) -> None:
            res = self.run_helper("mode", "toggle")
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertEqual((current / "theme.name").read_text().strip(), slug)

        toggle_to("latte")
        # Switching back keeps the solid background chosen for the dark theme.
        toggle_to("everforest")
        self.assertTrue(solid_path.is_file())
        self.assertEqual(
            os.path.realpath(current / "background"), os.path.realpath(solid_path)
        )

        # Neither saved theme active: flip away from the current theme's brightness.
        (current / "theme.name").write_text("flexoki-light\n", encoding="utf-8")
        (current / "theme").mkdir()
        (current / "theme" / "colors.toml").write_text(
            'background = "#FFFCF0"\n', encoding="utf-8"
        )
        toggle_to("everforest")

        # A saved theme that is not installed is never installed by a mode switch.
        res = self.run_helper(
            "set-modes",
            json.dumps({"dark": {"slug": "missing", "repo": "https://github.com/user/omarchy-missing"}}),
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        res = self.run_helper("mode", "dark")
        self.assertNotEqual(res.returncode, 0)
        self.assertIn("not installed", res.stderr)
        self.assertNotIn("install", self.log_file.read_text(encoding="utf-8"))

    def test_apply_times_out_and_stops_the_whole_command(self):
        pids = Path(self.tmp.name) / "pids"
        hanging = Path(self.tmp.name) / "hanging-omarchy"
        hanging.write_text(
            "#!/usr/bin/env bash\n"
            "sleep 60 &\n"
            f'printf "%s %s\\n" "$$" "$!" > "{pids}"\n'
            "wait\n",
            encoding="utf-8",
        )
        hanging.chmod(hanging.stat().st_mode | stat.S_IEXEC)
        self.env.update(
            {"THEME_GALLERY_OMARCHY_BIN": str(hanging), "THEME_GALLERY_APPLY_TIMEOUT": "1"}
        )

        started = time.monotonic()
        res = self.run_helper("apply", "--slug", "everforest")
        self.assertLess(time.monotonic() - started, 10)
        self.assertEqual(res.returncode, 124)
        self.assertIn("Timed out", res.stderr)

        def running(pid: int) -> bool:
            try:
                state = Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()[0]
            except (OSError, IndexError):
                return False
            return state != "Z"

        # Both the command and the child it started are gone, not left running.
        for pid in map(int, pids.read_text().split()):
            deadline = time.monotonic() + 3
            while running(pid) and time.monotonic() < deadline:
                time.sleep(0.05)
            self.assertFalse(running(pid), pid)

    def test_preview_and_apply_reject_unsafe_inputs(self):
        for bad_url in (
            "https://evil.invalid/assets/themes/foo.png",
            "https://omarchy.org/assets/themes/../secret.png",
            "https://omarchy.org/assets/themes/sub/foo.png",
            "https://omarchy.org/assets/themes/foo.svg",
        ):
            res = self.run_helper("preview", bad_url)
            self.assertNotEqual(res.returncode, 0, bad_url)

        # Invalid slug, non-GitHub repo, and missing background color with --solid.
        self.assertNotEqual(self.run_helper("apply", "--slug", "../bad").returncode, 0)
        self.assertNotEqual(
            self.run_helper("apply", "--slug", "newtheme", "--repo", "https://evil.invalid/a/b").returncode,
            0,
        )
        self.assertNotEqual(
            self.run_helper("apply", "--slug", "everforest", "--solid").returncode,
            0,
        )

        # Broken symlink at user theme path must not be overwritten.
        user_themes = self.home / ".config/omarchy/themes"
        user_themes.mkdir(parents=True)
        (user_themes / "broken").symlink_to("/nonexistent/target")
        res = self.run_helper(
            "apply", "--slug", "broken", "--repo", "https://github.com/user/omarchy-broken"
        )
        self.assertNotEqual(res.returncode, 0)

        # Preview links out of a theme checkout are skipped.
        outside = Path(self.tmp.name) / "outside"
        outside.mkdir()
        (outside / "secret.png").write_bytes(b"x")
        linked = user_themes / "linked"
        (linked / "backgrounds").mkdir(parents=True)
        (linked / "preview.png").symlink_to(outside / "secret.png")
        (linked / "backgrounds" / "1.png").symlink_to(outside / "secret.png")
        (linked / "backgrounds" / "2.png").write_bytes(b"x")
        (user_themes / "linkedbg").mkdir()
        (user_themes / "linkedbg" / "backgrounds").symlink_to(outside)
        local = {
            e["slug"]: e["local"]
            for e in json.loads(self.run_helper("scan").stdout)["entries"]
        }
        self.assertEqual(local["linked"], str((linked / "backgrounds" / "2.png").resolve()))
        self.assertEqual(local["linkedbg"], "")

    def test_scan_marks_fresh_palette_cache_as_checked(self):
        cache_dir = self.cache / "omarchy-theme-gallery"
        cache_dir.mkdir(parents=True)
        (cache_dir / "gallery.html").write_text(
            '<a href="https://github.com/user/omarchy-cached-theme">'
            '<img src="/assets/themes/cached.webp" alt="Cached"></a>'
            '<a href="https://github.com/user/omarchy-fresh-theme">'
            '<img src="/assets/themes/fresh.webp" alt="Fresh"></a>',
            encoding="utf-8",
        )
        # Empty 404 cache file for "cached" must count as checked within 1 day.
        cached_url = helper.palette_url("https://github.com/user/omarchy-cached-theme")
        cache_path = helper.palette_cache_path(cache_dir, cached_url)
        cache_path.parent.mkdir(parents=True, exist_ok=True)
        cache_path.write_bytes(b"")

        data = json.loads(self.run_helper("scan").stdout)
        by_key = {row["key"]: row for row in data["entries"]}
        self.assertTrue(by_key["cached"]["paletteChecked"])
        self.assertFalse(by_key["fresh"]["paletteChecked"])


class PluginUpdateTests(unittest.TestCase):
    """A local bare repo stands in for GitHub; `upstream` publishes, `plugin` is the install."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        root = Path(self.tmp.name)
        self.env = dict(
            os.environ,
            GIT_CONFIG_GLOBAL=os.devnull,
            GIT_CONFIG_NOSYSTEM="1",
            GIT_AUTHOR_NAME="t",
            GIT_AUTHOR_EMAIL="t@example.invalid",
            GIT_COMMITTER_NAME="t",
            GIT_COMMITTER_EMAIL="t@example.invalid",
        )
        self.upstream = root / "upstream"
        self.plugin = root / "plugin"
        self.git("init", "-q", "--bare", "-b", "main", str(root / "remote.git"))
        self.git("clone", "-q", str(root / "remote.git"), str(self.upstream))
        self.publish("v1")
        self.git("clone", "-q", str(root / "remote.git"), str(self.plugin))

    def tearDown(self):
        self.tmp.cleanup()

    def git(self, *args: str) -> None:
        subprocess.run(["git", *args], env=self.env, check=True, capture_output=True)

    def publish(self, message: str) -> None:
        self.git("-C", str(self.upstream), "commit", "-q", "--allow-empty", "-m", message)
        self.git("-C", str(self.upstream), "push", "-q", "origin", "main")

    def test_update_available_only_when_origin_has_new_commits(self):
        self.assertFalse(helper.update_available(self.plugin))
        self.publish("v2")
        self.assertTrue(helper.update_available(self.plugin))

        # A development checkout that already has origin's commits and more is not behind.
        self.git("-C", str(self.plugin), "fetch", "-q")
        self.git("-C", str(self.plugin), "merge", "-q", "--ff-only", "origin/main")
        self.git("-C", str(self.plugin), "commit", "-q", "--allow-empty", "-m", "local work")
        self.assertFalse(helper.update_available(self.plugin))
        self.assertFalse(helper.update_available(Path(self.tmp.name)))

    def test_update_script_restarts_shell_only_when_code_changed(self):
        (self.plugin / "scripts").mkdir()
        script = self.plugin / "scripts" / "update-plugin.sh"
        shutil.copy(ROOT / "scripts" / "update-plugin.sh", script)
        stubs = Path(self.tmp.name) / "bin"
        stubs.mkdir()
        log = Path(self.tmp.name) / "calls.log"
        for name, body in {
            "omarchy": (
                f'printf "%s\\n" "$*" >> "{log}"\n'
                'if [[ -n ${FAKE_UPDATE:-} ]]; then\n'
                f'  git -C "{self.plugin}" fetch -q && git -C "{self.plugin}" merge -q --ff-only origin/main\n'
                "fi\n"
            ),
            "omarchy-restart-shell": f'echo restart >> "{log}"\n',
        }.items():
            stub = stubs / name
            stub.write_text("#!/usr/bin/env bash\nset -euo pipefail\n" + body, encoding="utf-8")
            stub.chmod(0o755)
        env = dict(self.env, PATH=f"{stubs}:{os.environ['PATH']}")

        def run(**extra: str) -> list[str]:
            log.unlink(missing_ok=True)
            res = subprocess.run(
                ["/usr/bin/bash", str(script), "jstxn.theme-gallery"],
                env=dict(env, **extra), capture_output=True, text=True, check=False,
            )
            self.assertEqual(res.returncode, 0, res.stderr)
            return log.read_text().splitlines()

        self.assertEqual(run(), ["plugin update jstxn.theme-gallery"])
        self.publish("v2")
        self.assertEqual(run(FAKE_UPDATE="1"), ["plugin update jstxn.theme-gallery", "restart"])


class SetupMenuTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.menu = Path(self.tmp.name) / "omarchy-menu.jsonc"
        self.menu.write_text(
            "{\n"
            "  // User comment that must survive.\n"
            '  "personal.notes": {"icon": "N", "label": "Notes", "action": "nvim"},\n'
            "}\n",
            encoding="utf-8",
        )

    def tearDown(self):
        self.tmp.cleanup()

    def run_setup(self, *args: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [
                "/usr/bin/python3",
                str(SETUP_MENU_PATH),
                "--config",
                str(self.menu),
                "--no-refresh",
                *args,
            ],
            capture_output=True,
            text=True,
            check=False,
        )

    def test_add_replace_and_restore_preserve_comments_and_other_keys(self):
        # 1. Add alongside built-in Theme picker.
        res = self.run_setup("--add-menu-item")
        self.assertEqual(res.returncode, 0, res.stderr)
        raw = self.menu.read_text(encoding="utf-8")
        self.assertIn("// User comment that must survive.", raw)
        parsed = setup_menu.parse_jsonc(raw)
        self.assertIn("personal.notes", parsed)
        self.assertIn("appearance.theme-gallery", parsed)
        self.assertNotIn("appearance.theme", parsed)

        # 2. Upgrade to replace built-in Theme picker (removes duplicate side-by-side item).
        res = self.run_setup("--replace-theme-picker")
        self.assertEqual(res.returncode, 0, res.stderr)
        parsed = setup_menu.parse_jsonc(self.menu.read_text(encoding="utf-8"))
        self.assertIn("personal.notes", parsed)
        self.assertNotIn("appearance.theme-gallery", parsed)
        self.assertEqual(
            parsed["appearance.theme"]["action"],
            "omarchy-shell shell summon jstxn.theme-gallery '{}'",
        )
        self.assertEqual(parsed["appearance.theme"]["label"], "Theme")
        self.assertEqual(parsed["appearance.theme"]["description"], "Theme Gallery")
        self.assertTrue(parsed["appearance.theme"]["icon"])
        self.assertIn("theme", parsed["appearance.theme"]["aliases"])
        self.assertIn("gallery", parsed["appearance.theme"]["aliases"])

        # 3. Restore leaves unrelated user entries and comments intact.
        res = self.run_setup("--restore")
        self.assertEqual(res.returncode, 0, res.stderr)
        raw = self.menu.read_text(encoding="utf-8")
        self.assertIn("// User comment that must survive.", raw)
        parsed = setup_menu.parse_jsonc(raw)
        self.assertEqual(list(parsed.keys()), ["personal.notes"])

    def test_trailing_comment_with_brace_and_missing_config_file(self):
        # Trailing comment (including a '}') right before closing '}' without trailing comma.
        self.menu.write_text(
            "{\n"
            '  "personal.notes": {"icon": "N", "label": "Notes", "action": "nvim"}\n'
            "  // trailing comment with } inside\n"
            "}\n",
            encoding="utf-8",
        )
        res = self.run_setup("--add-menu-item")
        self.assertEqual(res.returncode, 0, res.stderr)
        raw = self.menu.read_text(encoding="utf-8")
        self.assertIn("// trailing comment with } inside", raw)
        parsed = setup_menu.parse_jsonc(raw)
        self.assertIn("personal.notes", parsed)
        self.assertIn("appearance.theme-gallery", parsed)

        # Creating a config file from scratch when none exists yet.
        missing = Path(self.tmp.name) / "nested" / "omarchy-menu.jsonc"
        res = subprocess.run(
            [
                "/usr/bin/python3",
                str(SETUP_MENU_PATH),
                "--config",
                str(missing),
                "--no-refresh",
                "--replace-theme-picker",
            ],
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        parsed = setup_menu.parse_jsonc(missing.read_text(encoding="utf-8"))
        self.assertEqual(list(parsed.keys()), ["appearance.theme"])


class ManifestContractTests(unittest.TestCase):
    def test_omarchy_plugin_validate_passes(self):
        validator = shutil.which("omarchy-plugin-validate")
        if not validator:
            self.skipTest("omarchy-plugin-validate not available")
        res = subprocess.run(
            [validator, str(ROOT)],
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(res.returncode, 0, res.stderr)


if __name__ == "__main__":
    unittest.main()
