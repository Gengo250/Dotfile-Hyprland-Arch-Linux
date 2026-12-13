#!/usr/bin/env python3

import importlib.util
import json
import os
import stat
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock, patch


ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location("wallpaperctl", ROOT / "wallpaperctl.py")
assert SPEC and SPEC.loader
MODULE = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = MODULE
SPEC.loader.exec_module(MODULE)


def make_controller(base: Path, overrides: dict | None = None):
    """Instancia um Controller isolado em diretorios temporarios."""
    config_home = base / "config-home"
    if overrides:
        overlay = config_home / "wallpaperctl"
        overlay.mkdir(parents=True, exist_ok=True)
        (overlay / "config.json").write_text(json.dumps(overrides), encoding="utf-8")
    environment = {
        "WALLPAPERCTL_STATE_DIR": str(base / "state"),
        "WALLPAPERCTL_DATA_DIR": str(base / "data"),
        "WALLPAPERCTL_RUNTIME_DIR": str(base / "runtime"),
        "XDG_CONFIG_HOME": str(config_home),
    }
    previous = os.environ.copy()
    os.environ.update(environment)
    try:
        return MODULE.Controller()
    finally:
        os.environ.clear()
        os.environ.update(previous)


def make_video(path: Path, size: str = "320x180") -> Path:
    MODULE.subprocess.run(
        [
            "ffmpeg",
            "-nostdin",
            "-hide_banner",
            "-loglevel",
            "error",
            "-f",
            "lavfi",
            "-i",
            f"testsrc2=size={size}:rate=12:duration=1",
            "-c:v",
            "libx264",
            "-pix_fmt",
            "yuv420p",
            str(path),
        ],
        check=True,
    )
    return path


class WallpaperctlTests(unittest.TestCase):
    def test_replace_paths_preserves_structure(self):
        with tempfile.TemporaryDirectory() as directory:
            config = Path(directory) / "hyprpaper.conf"
            config.write_text(
                "ipc = on\nwallpaper {\n  monitor = eDP-1\n  path = /old/a.jpg\n}\n"
                "wallpaper {\n  monitor = HDMI-A-1\n  path = /old/a.jpg\n}\n",
                encoding="utf-8",
            )
            MODULE.Controller.replace_paths(config, Path("/new/poster.jpg"))
            output = config.read_text(encoding="utf-8")
            self.assertEqual(output.count("path = /new/poster.jpg"), 2)
            self.assertIn("monitor = eDP-1", output)
            self.assertIn("monitor = HDMI-A-1", output)

    def test_lock_replaces_only_first_path(self):
        with tempfile.TemporaryDirectory() as directory:
            config = Path(directory) / "hyprlock.conf"
            config.write_text("path = /old/a.jpg\npath = /keep/b.jpg\n", encoding="utf-8")
            MODULE.Controller.replace_paths(config, Path("/new/poster.jpg"), first_only=True)
            self.assertEqual(
                config.read_text(encoding="utf-8"),
                "path = /new/poster.jpg\npath = /keep/b.jpg\n",
            )

    def test_renderer_command_has_one_all_output(self):
        manifest = {
            "backend": "/opt/mpvpaper/bin/mpvpaper",
            "source": "/tmp/video com espaco.mp4",
            "output": "ALL",
            "auto_policy": "pause",
            "auto_mode": "FULL",
            "mpv_options": "no-config no-audio loop-file=inf hwdec=auto-safe terminal=no",
        }
        command = MODULE.Controller.renderer_command(manifest)
        self.assertEqual(command.count("ALL"), 1)
        self.assertEqual(command[-1], "/tmp/video com espaco.mp4")
        self.assertIn("--auto-pause", command)
        self.assertEqual(command[command.index("--auto-mode") + 1], "FULL")
        self.assertIn("terminal=no", command[command.index("--mpv-options") + 1])

    def test_atomic_json_is_private_and_valid(self):
        with tempfile.TemporaryDirectory() as directory:
            target = Path(directory) / "state.json"
            MODULE.atomic_json(target, {"mode": "live", "source": "x"})
            self.assertEqual(json.loads(target.read_text())["mode"], "live")
            self.assertEqual(stat.S_IMODE(target.stat().st_mode), 0o600)

    def test_prepare_real_video_and_reuses_cache(self):
        if not all(MODULE.shutil.which(name) for name in ("ffmpeg", "ffprobe")):
            self.skipTest("ffmpeg/ffprobe ausentes")
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            source = base / "tiny.mp4"
            MODULE.subprocess.run(
                [
                    "ffmpeg",
                    "-nostdin",
                    "-hide_banner",
                    "-loglevel",
                    "error",
                    "-f",
                    "lavfi",
                    "-i",
                    "testsrc2=size=320x180:rate=12:duration=1",
                    "-c:v",
                    "libx264",
                    "-pix_fmt",
                    "yuv420p",
                    str(source),
                ],
                check=True,
            )
            environment = {
                "WALLPAPERCTL_STATE_DIR": str(base / "state"),
                "WALLPAPERCTL_DATA_DIR": str(base / "data"),
                "WALLPAPERCTL_RUNTIME_DIR": str(base / "runtime"),
                "XDG_CONFIG_HOME": str(base / "config-home"),
            }
            previous = os.environ.copy()
            os.environ.update(environment)
            try:
                controller = MODULE.Controller()
                first = controller.prepare_media(source)
                poster = Path(first["poster"])
                modified = poster.stat().st_mtime_ns
                second = controller.prepare_media(source)
            finally:
                os.environ.clear()
                os.environ.update(previous)
            self.assertTrue(poster.is_file())
            self.assertFalse(first["derived"])
            self.assertEqual(first["poster"], second["poster"])
            self.assertEqual(modified, poster.stat().st_mtime_ns)

    def test_show_poster_waits_for_ipc_readiness(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            environment = {
                "WALLPAPERCTL_STATE_DIR": str(base / "state"),
                "WALLPAPERCTL_DATA_DIR": str(base / "data"),
                "WALLPAPERCTL_RUNTIME_DIR": str(base / "runtime"),
                "XDG_CONFIG_HOME": str(base / "config-home"),
            }
            previous = os.environ.copy()
            os.environ.update(environment)
            try:
                controller = MODULE.Controller()
            finally:
                os.environ.clear()
                os.environ.update(previous)
            controller.process_pids = Mock(return_value=[])
            controller.systemctl = Mock()
            controller.monitors = Mock(return_value=["eDP-1"])
            controller.run = Mock(
                side_effect=[
                    MODULE.subprocess.CompletedProcess([], 1, "", "connection refused"),
                    MODULE.subprocess.CompletedProcess([], 0, "ok", ""),
                ]
            )
            with patch.object(MODULE.time, "sleep", return_value=None):
                controller.show_poster(Path("/tmp/poster.jpg"))
            self.assertEqual(controller.run.call_count, 2)

    def test_prepare_media_defers_encode_when_asked(self):
        if not all(MODULE.shutil.which(name) for name in ("ffmpeg", "ffprobe")):
            self.skipTest("ffmpeg/ffprobe ausentes")
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            source = make_video(base / "wide.mp4")
            controller = make_controller(base, {"max_width": 160})

            deferred = controller.prepare_media(source, derive_if_missing=False)
            pending = Path(deferred["derive_pending"])
            self.assertFalse(deferred["derived"])
            self.assertEqual(deferred["effective_source"], str(source))
            self.assertFalse(pending.exists())

            encoded = controller.prepare_media(source)
            self.assertTrue(encoded["derived"])
            self.assertIsNone(encoded["derive_pending"])
            self.assertEqual(encoded["effective_source"], str(pending))
            self.assertTrue(pending.is_file())

            cached = controller.prepare_media(source, derive_if_missing=False)
            self.assertTrue(cached["derived"])
            self.assertIsNone(cached["derive_pending"])
            self.assertEqual(cached["effective_source"], str(pending))

    def test_derive_swaps_running_renderer_via_ipc(self):
        if not all(MODULE.shutil.which(name) for name in ("ffmpeg", "ffprobe")):
            self.skipTest("ffmpeg/ffprobe ausentes")
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            source = make_video(base / "wide.mp4")
            controller = make_controller(base, {"max_width": 160})
            target = controller.derived_target(MODULE.sha256_file(source))
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(b"derivado")
            controller.persist(
                {"mode": "live", "source": str(source), "derived": False}
            )
            controller.ensure_runtime_dir()
            MODULE.atomic_json(controller.pending_file, {"source": str(source)})
            controller.swap_effective_source = Mock(return_value=True)
            controller.live_health = Mock(return_value={"healthy": True})
            controller.encode_derived = Mock(side_effect=AssertionError("nao deve reencodar"))

            result = controller.derive(str(source))

            self.assertTrue(result["swapped"])
            self.assertEqual(result["method"], "ipc")
            state = json.loads(controller.state_file.read_text(encoding="utf-8"))
            self.assertTrue(state["derived"])
            self.assertEqual(state["effective_source"], str(target))
            self.assertIsNone(state["derive_pending"])
            pending = json.loads(controller.pending_file.read_text(encoding="utf-8"))
            self.assertEqual(pending["source"], str(target))

    def test_derive_preserves_frame_count_dimensions_and_original(self):
        if not all(MODULE.shutil.which(name) for name in ("ffmpeg", "ffprobe")):
            self.skipTest("ffmpeg/ffprobe ausentes")
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            source = base / "60fps.mp4"
            MODULE.subprocess.run(
                ["ffmpeg", "-v", "error", "-f", "lavfi", "-i",
                 "testsrc2=size=320x180:rate=60:duration=1", "-c:v", "libx264",
                 "-threads", "2", "-pix_fmt", "yuv420p", str(source)],
                check=True,
            )
            original_hash = MODULE.sha256_file(source)
            controller = make_controller(base, {"max_width": 160, "max_fps": 30})
            media = controller.prepare_media(source)
            probe = MODULE.subprocess.run(
                ["ffprobe", "-v", "error", "-select_streams", "v:0", "-count_frames",
                 "-show_entries", "stream=width,height,r_frame_rate,nb_read_frames,pix_fmt",
                 "-of", "json", media["effective_source"]],
                check=True, capture_output=True, text=True,
            )
            stream = json.loads(probe.stdout)["streams"][0]
            self.assertEqual((stream["width"], stream["height"]), (160, 90))
            self.assertEqual(stream["r_frame_rate"], "30/1")
            self.assertEqual(int(stream["nb_read_frames"]), 30)
            self.assertEqual(stream["pix_fmt"], "yuv420p")
            self.assertEqual(MODULE.sha256_file(source), original_hash)

    def test_derive_does_not_swap_when_selection_changed(self):
        if not all(MODULE.shutil.which(name) for name in ("ffmpeg", "ffprobe")):
            self.skipTest("ffmpeg/ffprobe ausentes")
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            source = make_video(base / "wide.mp4")
            controller = make_controller(base, {"max_width": 160})
            target = controller.derived_target(MODULE.sha256_file(source))
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(b"derivado")
            controller.persist(
                {"mode": "live", "source": str(base / "outro.mp4"), "derived": False}
            )
            controller.swap_effective_source = Mock()
            controller.live = Mock(side_effect=AssertionError("nao deve reaplicar"))

            result = controller.derive(str(source))

            self.assertFalse(result["swapped"])
            self.assertIn("mudou", result["reason"])
            controller.swap_effective_source.assert_not_called()
            state = json.loads(controller.state_file.read_text(encoding="utf-8"))
            self.assertFalse(state["derived"])

    def test_restore_keeps_derived_pipeline_after_async_apply(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            controller = make_controller(base)
            controller.persist(
                {
                    "mode": "live",
                    "source": "/tmp/video.mp4",
                    "derived": False,
                    "original_requested": False,
                }
            )
            controller.live = Mock(return_value={"mode": "live"})
            controller.restore()
            self.assertFalse(controller.live.call_args.kwargs["original"])

    def test_restore_respects_explicit_original_request(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            controller = make_controller(base)
            controller.persist(
                {
                    "mode": "live",
                    "source": "/tmp/video.mp4",
                    "derived": False,
                    "original_requested": True,
                }
            )
            controller.live = Mock(return_value={"mode": "live"})
            controller.restore()
            self.assertTrue(controller.live.call_args.kwargs["original"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
