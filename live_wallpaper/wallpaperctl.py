#!/usr/bin/env python3
"""Controlador transacional de wallpaper estatico/live para Hyprland."""

from __future__ import annotations

import argparse
import fcntl
import hashlib
import json
import os
import re
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import time
from contextlib import contextmanager
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Iterable


SELF = Path(__file__).resolve()
ROOT = SELF.parent
DEFAULT_CONFIG = ROOT / "config" / "wallpaperctl.json"
LIVE_UNIT = "wallpaper-live.service"
STATIC_UNIT = "wallpaper-static.service"
DERIVE_UNIT = "wallpaper-derive.service"
DERIVE_ENVIRONMENT = (
    "HYPRLAND_INSTANCE_SIGNATURE",
    "WAYLAND_DISPLAY",
    "XDG_RUNTIME_DIR",
    "XDG_STATE_HOME",
    "XDG_DATA_HOME",
    "XDG_CONFIG_HOME",
    "PATH",
    "WALLPAPERCTL_STATE_DIR",
    "WALLPAPERCTL_DATA_DIR",
    "WALLPAPERCTL_RUNTIME_DIR",
)


class WallpaperError(RuntimeError):
    pass


def log(message: str) -> None:
    print(f"wallpaperctl: {message}", file=sys.stderr)


def atomic_write(path: Path, data: str, mode: int = 0o600) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, temporary_name = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
    temporary = Path(temporary_name)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(data)
            handle.flush()
            os.fsync(handle.fileno())
        os.chmod(temporary, mode)
        os.replace(temporary, path)
    finally:
        temporary.unlink(missing_ok=True)


def atomic_json(path: Path, payload: dict[str, Any]) -> None:
    atomic_write(path, json.dumps(payload, ensure_ascii=False, indent=2) + "\n")


def read_json(path: Path, default: dict[str, Any] | None = None) -> dict[str, Any]:
    if not path.is_file():
        return {} if default is None else default.copy()
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        raise WallpaperError(f"JSON invalido em {path}: {error}") from error
    if not isinstance(value, dict):
        raise WallpaperError(f"objeto JSON esperado em {path}")
    return value


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def resolve_file(value: str | Path) -> Path:
    path = Path(value).expanduser().resolve(strict=True)
    if not path.is_file():
        raise WallpaperError(f"arquivo regular esperado: {path}")
    return path


def merge_config() -> dict[str, Any]:
    config: dict[str, Any] = {
        "auto_policy": "pause",
        "auto_mode": "FULL",
        "derive_video": True,
        "derive_async": True,
        "derive_threads": 2,
        "derive_cpu_quota": 200,
        "derive_timeout": 1800,
        "max_width": 1920,
        "max_fps": 30.0,
        "poster_at": 1.0,
        "fit_mode": "cover",
        "require_hwdec": True,
        "apply_theme": True,
        "sync_sddm": True,
        "health_timeout": 12.0,
    }
    for path in (
        DEFAULT_CONFIG,
        Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config"))
        / "wallpaperctl"
        / "config.json",
    ):
        if path.is_file():
            config.update(read_json(path))
    return config


@dataclass(frozen=True)
class Paths:
    state_dir: Path
    data_dir: Path
    runtime_dir: Path
    paper_conf: Path
    lock_conf: Path
    update_color: Path
    sync_sddm: Path

    @classmethod
    def from_environment(cls) -> "Paths":
        home = Path.home()
        state_home = Path(os.environ.get("XDG_STATE_HOME", home / ".local/state"))
        data_home = Path(os.environ.get("XDG_DATA_HOME", home / ".local/share"))
        runtime_home = Path(os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}"))
        return cls(
            state_dir=Path(
                os.environ.get("WALLPAPERCTL_STATE_DIR", state_home / "wallpaperctl")
            ),
            data_dir=Path(
                os.environ.get("WALLPAPERCTL_DATA_DIR", data_home / "wallpaperctl")
            ),
            runtime_dir=Path(
                os.environ.get("WALLPAPERCTL_RUNTIME_DIR", runtime_home / "wallpaperctl")
            ),
            paper_conf=Path(
                os.environ.get(
                    "WALLPAPERCTL_HYPRPAPER_CONF",
                    home / ".config/hypr/hyprpaper.conf",
                )
            ).resolve(),
            lock_conf=Path(
                os.environ.get(
                    "WALLPAPERCTL_HYPRLOCK_CONF",
                    home / ".config/hypr/hyprlock.conf",
                )
            ).resolve(),
            update_color=Path(
                os.environ.get(
                    "WALLPAPERCTL_UPDATE_COLOR",
                    home / "zenities/.config/eww/scripts/update-color.sh",
                )
            ),
            sync_sddm=Path(
                os.environ.get(
                    "WALLPAPERCTL_SYNC_SDDM",
                    home / "scripts/sync-sddm-wallpaper.sh",
                )
            ),
        )


class Controller:
    def __init__(self) -> None:
        self.config = merge_config()
        self.paths = Paths.from_environment()
        self.paths.state_dir.mkdir(parents=True, exist_ok=True)
        self.paths.data_dir.mkdir(parents=True, exist_ok=True)
        os.chmod(self.paths.state_dir, 0o700)
        os.chmod(self.paths.data_dir, 0o700)
        self.state_file = self.paths.state_dir / "current.json"
        self.pending_file = self.paths.runtime_dir / "live.json"
        self.ipc_socket = self.paths.runtime_dir / "mpv.sock"
        self.lock_file = self.paths.state_dir / "controller.lock"

    def ensure_runtime_dir(self) -> None:
        try:
            self.paths.runtime_dir.mkdir(parents=True, exist_ok=True)
            os.chmod(self.paths.runtime_dir, 0o700)
        except OSError as error:
            raise WallpaperError(
                f"runtime indisponivel em {self.paths.runtime_dir}: {error}"
            ) from error

    @contextmanager
    def locked(self) -> Iterable[None]:
        with self.lock_file.open("a+", encoding="utf-8") as handle:
            fcntl.flock(handle.fileno(), fcntl.LOCK_EX)
            try:
                yield
            finally:
                fcntl.flock(handle.fileno(), fcntl.LOCK_UN)

    @staticmethod
    def run(
        command: list[str],
        *,
        check: bool = True,
        capture: bool = True,
        timeout: float | None = None,
    ) -> subprocess.CompletedProcess[str]:
        try:
            return subprocess.run(
                command,
                check=check,
                text=True,
                capture_output=capture,
                timeout=timeout,
            )
        except FileNotFoundError as error:
            raise WallpaperError(f"dependencia ausente: {command[0]}") from error
        except subprocess.TimeoutExpired as error:
            raise WallpaperError(f"timeout executando: {command[0]}") from error
        except subprocess.CalledProcessError as error:
            detail = (error.stderr or error.stdout or "sem detalhes").strip()
            raise WallpaperError(f"falha em {' '.join(command[:3])}: {detail}") from error

    def backend(self) -> Path:
        requested = os.environ.get("MPVPAPER_BIN", "")
        bundled = ROOT / "vendor/mpvpaper-1.9/bin/mpvpaper"
        candidate = Path(requested).expanduser() if requested else bundled
        if candidate.is_file() and os.access(candidate, os.X_OK):
            return candidate.resolve()
        system = shutil.which("mpvpaper")
        if system:
            return Path(system).resolve()
        raise WallpaperError("mpvpaper nao encontrado")

    def backend_features(self, backend: Path | None = None) -> dict[str, bool]:
        binary = backend or self.backend()
        result = self.run([str(binary), "--help"], check=False)
        output = f"{result.stdout}\n{result.stderr}"
        return {
            "all_outputs": True,
            "auto_pause": "--auto-pause" in output,
            "auto_stop": "--auto-stop" in output,
            "auto_mode": "--auto-mode" in output,
        }

    def service_exists(self, unit: str) -> bool:
        result = self.run(
            ["systemctl", "--user", "cat", unit], check=False, timeout=5
        )
        return result.returncode == 0

    def doctor(self, source: str | None = None) -> int:
        dependencies = ["ffmpeg", "ffprobe", "hyprctl", "hyprpaper", "jq", "systemctl"]
        missing = [name for name in dependencies if shutil.which(name) is None]
        backend: Path | None = None
        features: dict[str, bool] = {}
        try:
            backend = self.backend()
            features = self.backend_features(backend)
        except WallpaperError:
            missing.append("mpvpaper")

        report: dict[str, Any] = {
            "ok": not missing,
            "missing": missing,
            "backend": str(backend) if backend else None,
            "backend_features": features,
            "units": {
                LIVE_UNIT: self.service_exists(LIVE_UNIT),
                STATIC_UNIT: self.service_exists(STATIC_UNIT),
            },
            "paths": {
                "state": str(self.paths.state_dir),
                "data": str(self.paths.data_dir),
                "runtime": str(self.paths.runtime_dir),
                "hyprpaper_conf": str(self.paths.paper_conf),
                "hyprlock_conf": str(self.paths.lock_conf),
            },
        }
        if source:
            try:
                report["source"] = self.probe_video(resolve_file(source))
            except WallpaperError as error:
                report["source_error"] = str(error)
                report["ok"] = False
        if backend and not features.get("auto_mode"):
            report["ok"] = False
            report["backend_error"] = "mpvpaper 1.9+ necessario (--auto-mode ausente)"
        if not all(report["units"].values()):
            report["ok"] = False
            report["units_error"] = "execute scripts/install-user.sh"
        print(json.dumps(report, ensure_ascii=False, indent=2))
        return 0 if report["ok"] else 1

    def probe_video(self, source: Path) -> dict[str, Any]:
        result = self.run(
            [
                "ffprobe",
                "-v",
                "error",
                "-select_streams",
                "v:0",
                "-show_entries",
                "stream=codec_name,width,height,r_frame_rate:format=duration",
                "-of",
                "json",
                str(source),
            ]
        )
        try:
            payload = json.loads(result.stdout)
            stream = payload["streams"][0]
            duration = float(payload["format"].get("duration", 0.0))
        except (KeyError, IndexError, TypeError, ValueError, json.JSONDecodeError) as error:
            raise WallpaperError(f"video invalido ou sem stream: {source}") from error
        numerator, denominator = str(stream.get("r_frame_rate", "0/1")).split("/", 1)
        fps = float(numerator) / max(float(denominator), 1.0)
        return {
            "source": str(source),
            "codec": stream.get("codec_name"),
            "width": int(stream["width"]),
            "height": int(stream["height"]),
            "fps": fps,
            "duration": duration,
        }

    def derived_target(self, digest: str) -> Path:
        max_width = int(self.config["max_width"])
        max_fps = float(self.config["max_fps"])
        return self.paths.data_dir / "videos" / f"{digest}-{max_width}w-{max_fps:g}fps.mp4"

    def encode_derived(self, source: Path, target: Path) -> Path:
        max_width = int(self.config["max_width"])
        max_fps = float(self.config["max_fps"])
        threads = int(self.config["derive_threads"])
        if threads < 1:
            raise WallpaperError("derive_threads deve ser maior que zero")
        target.parent.mkdir(parents=True, exist_ok=True)
        temporary = target.with_name(f".{target.name}.{os.getpid()}.tmp.mp4")
        temporary.unlink(missing_ok=True)
        try:
            # Selecionar os mesmos frames antes do resize evita escalar os descartados.
            filters = f"fps={max_fps:g},scale={max_width}:-2:flags=lanczos"
            self.run(
                [
                    "ffmpeg",
                    "-nostdin",
                    "-hide_banner",
                    "-loglevel",
                    "error",
                    "-y",
                    "-filter_threads",
                    "1",
                    "-threads",
                    str(threads),
                    "-i",
                    str(source),
                    "-vf",
                    filters,
                    "-an",
                    "-c:v",
                    "libx264",
                    "-threads",
                    str(threads),
                    "-preset",
                    "medium",
                    "-crf",
                    "20",
                    "-pix_fmt",
                    "yuv420p",
                    "-movflags",
                    "+faststart",
                    str(temporary),
                ],
                timeout=float(self.config["derive_timeout"]),
            )
            self.probe_video(temporary)
            os.replace(temporary, target)
        finally:
            temporary.unlink(missing_ok=True)
        return target

    def prepare_media(
        self,
        source: Path,
        *,
        original: bool = False,
        derive_if_missing: bool = True,
    ) -> dict[str, Any]:
        probe = self.probe_video(source)
        digest = sha256_file(source)
        video_dir = self.paths.data_dir / "videos"
        poster_dir = self.paths.data_dir / "posters"
        video_dir.mkdir(parents=True, exist_ok=True)
        poster_dir.mkdir(parents=True, exist_ok=True)
        max_width = int(self.config["max_width"])
        max_fps = float(self.config["max_fps"])
        effective_source = source
        derive_pending: Path | None = None
        should_derive = (
            bool(self.config["derive_video"])
            and not original
            and (probe["width"] > max_width or probe["fps"] > max_fps)
        )
        if should_derive:
            derived = self.derived_target(digest)
            if derived.is_file():
                effective_source = derived
            elif derive_if_missing:
                effective_source = self.encode_derived(source, derived)
            else:
                derive_pending = derived

        poster_at = min(float(self.config["poster_at"]), max(probe["duration"] / 2, 0.0))
        poster = poster_dir / f"{digest}-at-{poster_at:.3f}.jpg"
        if not poster.is_file():
            temporary = poster.with_name(f".{poster.name}.{os.getpid()}.tmp.jpg")
            temporary.unlink(missing_ok=True)
            try:
                self.run(
                    [
                        "ffmpeg",
                        "-nostdin",
                        "-hide_banner",
                        "-loglevel",
                        "error",
                        "-y",
                        "-ss",
                        f"{poster_at:.3f}",
                        "-i",
                        str(source),
                        "-frames:v",
                        "1",
                        "-vf",
                        f"scale='min({max_width},iw)':-2:flags=lanczos",
                        "-q:v",
                        "2",
                        str(temporary),
                    ],
                    timeout=120,
                )
                if temporary.stat().st_size == 0:
                    raise WallpaperError("poster vazio gerado pelo ffmpeg")
                os.replace(temporary, poster)
            finally:
                temporary.unlink(missing_ok=True)

        return {
            **probe,
            "source_sha256": digest,
            "effective_source": str(effective_source),
            "poster": str(poster),
            "poster_at": poster_at,
            "derived": effective_source != source,
            "derive_pending": str(derive_pending) if derive_pending else None,
        }

    @staticmethod
    def extract_first_path(config_path: Path) -> Path | None:
        if not config_path.is_file():
            return None
        pattern = re.compile(r"^\s*path\s*=\s*(.*?)\s*$")
        for line in config_path.read_text(encoding="utf-8").splitlines():
            match = pattern.match(line)
            if match:
                candidate = Path(match.group(1)).expanduser()
                return candidate.resolve() if candidate.exists() else candidate
        return None

    @staticmethod
    def replace_paths(config_path: Path, image: Path, *, first_only: bool = False) -> None:
        if not config_path.is_file():
            raise WallpaperError(f"config ausente: {config_path}")
        original = config_path.read_text(encoding="utf-8")
        pattern = re.compile(r"^(\s*path\s*=\s*).*$", re.MULTILINE)
        count = 1 if first_only else 0
        updated, replacements = pattern.subn(lambda match: f"{match.group(1)}{image}", original, count=count)
        if replacements == 0:
            raise WallpaperError(f"nenhum campo path encontrado em {config_path}")
        atomic_write(config_path, updated, mode=config_path.stat().st_mode & 0o777)

    def monitors(self) -> list[str]:
        result = self.run(["hyprctl", "monitors", "-j"], timeout=5)
        try:
            payload = json.loads(result.stdout)
            return [item["name"] for item in payload if not item.get("disabled")]
        except (TypeError, KeyError, json.JSONDecodeError) as error:
            raise WallpaperError("saida invalida de hyprctl monitors -j") from error

    def set_configs(self, image: Path) -> None:
        self.replace_paths(self.paths.paper_conf, image)
        self.replace_paths(self.paths.lock_conf, image, first_only=True)

    def apply_integrations(self, image: Path) -> list[str]:
        warnings: list[str] = []
        if self.config["sync_sddm"] and os.access(self.paths.sync_sddm, os.X_OK):
            result = self.run([str(self.paths.sync_sddm), str(image)], check=False, timeout=60)
            if result.returncode != 0:
                warnings.append(f"SDDM: {(result.stderr or result.stdout).strip()}")
        if self.config["apply_theme"] and os.access(self.paths.update_color, os.X_OK):
            result = self.run([str(self.paths.update_color), str(image)], check=False, timeout=120)
            if result.returncode != 0:
                warnings.append(f"tema: {(result.stderr or result.stdout).strip()}")
        for warning in warnings:
            log(f"aviso nao fatal: {warning}")
        return warnings

    def systemctl(self, *arguments: str, check: bool = True) -> subprocess.CompletedProcess[str]:
        return self.run(["systemctl", "--user", *arguments], check=check, timeout=20)

    def service_pid(self, unit: str) -> int:
        result = self.systemctl("show", unit, "--property=MainPID", "--value", check=False)
        try:
            return int(result.stdout.strip())
        except ValueError:
            return 0

    @staticmethod
    def process_pids(name: str) -> list[int]:
        pids: list[int] = []
        for entry in Path("/proc").iterdir():
            if not entry.name.isdigit():
                continue
            try:
                if (entry / "comm").read_text(encoding="utf-8").strip() == name:
                    pids.append(int(entry.name))
            except (FileNotFoundError, PermissionError, ProcessLookupError):
                continue
        return pids

    def terminate_processes(self, name: str, *, preserve: set[int] | None = None) -> None:
        preserve = preserve or set()
        targets = [pid for pid in self.process_pids(name) if pid not in preserve]
        for pid in targets:
            try:
                os.kill(pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
        deadline = time.monotonic() + 5
        while targets and time.monotonic() < deadline:
            targets = [pid for pid in targets if Path(f"/proc/{pid}").exists()]
            time.sleep(0.1)
        if targets:
            raise WallpaperError(f"processos {name} nao encerraram: {targets}")

    def show_poster(self, image: Path) -> None:
        if not self.process_pids("hyprpaper"):
            self.systemctl("start", STATIC_UNIT)
        monitors = self.monitors()
        deadline = time.monotonic() + 8
        last_error = "socket IPC ainda indisponivel"
        while time.monotonic() < deadline:
            ready = True
            for monitor in monitors:
                result = self.run(
                    [
                        "hyprctl",
                        "hyprpaper",
                        "wallpaper",
                        f"{monitor},{image},{self.config['fit_mode']}",
                    ],
                    check=False,
                    timeout=3,
                )
                if result.returncode != 0:
                    ready = False
                    last_error = (result.stderr or result.stdout).strip()
                    break
            if ready:
                return
            time.sleep(0.2)
        raise WallpaperError(f"Hyprpaper nao confirmou poster: {last_error}")

    def renderer_manifest(self, media: dict[str, Any]) -> dict[str, Any]:
        backend = self.backend()
        features = self.backend_features(backend)
        if not features.get("auto_mode"):
            raise WallpaperError("mpvpaper 1.9+ necessario; --auto-mode nao encontrado")
        policy = str(self.config["auto_policy"]).lower()
        if policy not in {"pause", "stop", "none"}:
            raise WallpaperError(f"auto_policy invalida: {policy}")
        auto_mode = str(self.config["auto_mode"]).upper()
        if auto_mode not in {"FULL", "MAX", "ACTIVE", "NONE"}:
            raise WallpaperError(f"auto_mode invalido: {auto_mode}")
        options = " ".join(
            [
                "no-config",
                "no-audio",
                "loop-file=inf",
                "hwdec=auto-safe",
                "panscan=1",
                "osc=no",
                "terminal=no",
                "input-default-bindings=no",
                f"input-ipc-server={self.ipc_socket}",
            ]
        )
        return {
            "backend": str(backend),
            "source": media["effective_source"],
            "output": "ALL",
            "auto_policy": policy,
            "auto_mode": auto_mode,
            "mpv_options": options,
        }

    @staticmethod
    def renderer_command(manifest: dict[str, Any]) -> list[str]:
        command = [str(manifest["backend"])]
        policy = manifest.get("auto_policy")
        if policy == "pause":
            command.append("--auto-pause")
        elif policy == "stop":
            command.append("--auto-stop")
        auto_mode = manifest.get("auto_mode")
        if auto_mode and auto_mode != "NONE":
            command.extend(["--auto-mode", str(auto_mode)])
        command.extend(
            [
                "--mpv-options",
                str(manifest["mpv_options"]),
                str(manifest.get("output", "ALL")),
                str(manifest["source"]),
            ]
        )
        return command

    def write_pending(self, manifest: dict[str, Any]) -> None:
        self.ensure_runtime_dir()
        self.ipc_socket.unlink(missing_ok=True)
        atomic_json(self.pending_file, manifest)

    def mpv_command(self, *arguments: Any) -> Any:
        request = json.dumps({"command": list(arguments)}) + "\n"
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as client:
            client.settimeout(1.5)
            client.connect(str(self.ipc_socket))
            client.sendall(request.encode())
            response = b""
            while b"\n" not in response:
                chunk = client.recv(65536)
                if not chunk:
                    break
                response += chunk
        payload = json.loads(response.splitlines()[0])
        if payload.get("error") != "success":
            raise WallpaperError(
                f"mpv IPC falhou para {arguments[0]}: {payload.get('error')}"
            )
        return payload.get("data")

    def mpv_property(self, name: str) -> Any:
        return self.mpv_command("get_property", name)

    @staticmethod
    def layer_entries(value: Any) -> list[dict[str, Any]]:
        found: list[dict[str, Any]] = []
        if isinstance(value, dict):
            if value.get("namespace") == "mpvpaper":
                found.append(value)
            for child in value.values():
                found.extend(Controller.layer_entries(child))
        elif isinstance(value, list):
            for child in value:
                found.extend(Controller.layer_entries(child))
        return found

    def live_health(self) -> dict[str, Any]:
        active = self.systemctl("is-active", LIVE_UNIT, check=False).stdout.strip() == "active"
        layers_result = self.run(["hyprctl", "layers", "-j"], check=False, timeout=5)
        layers: list[dict[str, Any]] = []
        if layers_result.returncode == 0:
            try:
                layers = self.layer_entries(json.loads(layers_result.stdout))
            except json.JSONDecodeError:
                pass
        layer_pids = sorted({int(item["pid"]) for item in layers if item.get("pid")})
        hwdec = None
        paused = None
        if self.ipc_socket.exists():
            try:
                hwdec = self.mpv_property("hwdec-current")
                paused = self.mpv_property("pause")
            except (OSError, WallpaperError, json.JSONDecodeError, IndexError):
                pass
        expected_layers = len(self.monitors())
        healthy = active and len(layer_pids) == 1 and len(layers) >= expected_layers
        if self.config["require_hwdec"]:
            healthy = healthy and bool(hwdec) and str(hwdec).lower() not in {"no", "none"}
        return {
            "healthy": healthy,
            "service_active": active,
            "main_pid": self.service_pid(LIVE_UNIT),
            "layers": len(layers),
            "layer_pids": layer_pids,
            "expected_layers": expected_layers,
            "hwdec": hwdec,
            "paused": paused,
        }

    def wait_live_health(self) -> dict[str, Any]:
        deadline = time.monotonic() + float(self.config["health_timeout"])
        last: dict[str, Any] = {}
        while time.monotonic() < deadline:
            last = self.live_health()
            if last["healthy"]:
                return last
            time.sleep(0.4)
        raise WallpaperError(f"renderer nao ficou saudavel: {json.dumps(last, ensure_ascii=False)}")

    def persist(self, payload: dict[str, Any]) -> None:
        atomic_json(self.state_file, payload)

    def live(
        self,
        source_value: str,
        *,
        original: bool = False,
        integrations: bool = True,
    ) -> dict[str, Any]:
        source = resolve_file(source_value)
        with self.locked():
            previous = read_json(self.state_file)
            previous_static = previous.get("static_source")
            if not previous_static:
                current_path = self.extract_first_path(self.paths.paper_conf)
                if current_path and current_path.is_file():
                    previous_static = str(current_path)
            media = self.prepare_media(
                source,
                original=original,
                derive_if_missing=not bool(self.config["derive_async"]),
            )
            poster = Path(media["poster"])
            manifest = self.renderer_manifest(media)
            self.set_configs(poster)
            self.show_poster(poster)
            warnings = self.apply_integrations(poster) if integrations else []
            self.systemctl("stop", LIVE_UNIT, check=False)
            self.terminate_processes("mpvpaper")
            self.write_pending(manifest)
            self.systemctl("start", LIVE_UNIT)
            try:
                health = self.wait_live_health()
            except WallpaperError:
                self.systemctl("stop", LIVE_UNIT, check=False)
                self.ensure_static_service()
                raise
            self.systemctl("stop", STATIC_UNIT, check=False)
            self.terminate_processes("hyprpaper")
            state = {
                "mode": "live",
                "source": str(source),
                "source_sha256": media["source_sha256"],
                "effective_source": media["effective_source"],
                "derived": media["derived"],
                "original_requested": bool(original),
                "derive_pending": media.get("derive_pending"),
                "poster": media["poster"],
                "poster_at": media["poster_at"],
                "backend": manifest["backend"],
                "fit_mode": self.config["fit_mode"],
                "auto_policy": manifest["auto_policy"],
                "auto_mode": manifest["auto_mode"],
                "theme_engine": "pywal" if self.config["apply_theme"] else "disabled",
                "started_at": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
                "static_source": previous_static,
                "warnings": warnings,
                "health": health,
            }
            self.persist(state)
        if state.get("derive_pending"):
            state["derive_unit"] = self.schedule_derive(source)
            self.persist(state)
        return state

    def schedule_derive(self, source: Path) -> str | None:
        """Gera o derivado 1080p fora do caminho critico da aplicacao."""
        cpu_quota = int(self.config["derive_cpu_quota"])
        if cpu_quota < 1:
            raise WallpaperError("derive_cpu_quota deve ser maior que zero")
        if not shutil.which("systemd-run"):
            log("systemd-run ausente: derivado so sera gerado sob demanda")
            return None
        self.systemctl("stop", DERIVE_UNIT, check=False)
        command = [
            "systemd-run",
            "--user",
            "--quiet",
            "--collect",
            f"--unit={DERIVE_UNIT}",
            "--description=Derivacao do live wallpaper em segundo plano",
            "--nice=15",
            "--property=CPUWeight=10",
            f"--property=CPUQuota={cpu_quota}%",
            "--property=IOWeight=10",
        ]
        for name in DERIVE_ENVIRONMENT:
            value = os.environ.get(name)
            if value:
                command.extend(["--setenv", f"{name}={value}"])
        command.extend([str(SELF), "_derive", str(source)])
        result = self.run(command, check=False, timeout=20)
        if result.returncode != 0:
            log(f"derivacao nao agendada: {(result.stderr or result.stdout).strip()}")
            return None
        return DERIVE_UNIT

    def update_pending_source(self, video: Path) -> None:
        manifest = read_json(self.pending_file)
        if not manifest:
            return
        manifest["source"] = str(video)
        atomic_json(self.pending_file, manifest)

    def swap_effective_source(self, video: Path) -> bool:
        """Troca a fonte no mpv em execucao, sem reiniciar o renderer."""
        if not self.ipc_socket.exists():
            return False
        try:
            self.mpv_command("loadfile", str(video), "replace")
        except (OSError, WallpaperError, json.JSONDecodeError, IndexError) as error:
            log(f"troca por IPC falhou: {error}")
            return False
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            try:
                if Path(str(self.mpv_property("path"))) == video:
                    return True
            except (OSError, WallpaperError, json.JSONDecodeError, IndexError):
                pass
            time.sleep(0.2)
        log("mpv nao confirmou o derivado apos loadfile")
        return False

    def derive(self, source_value: str) -> dict[str, Any]:
        source = resolve_file(source_value)
        target = self.derived_target(sha256_file(source))
        if not target.is_file():
            self.encode_derived(source, target)
        with self.locked():
            state = read_json(self.state_file)
            if (
                state.get("mode") != "live"
                or state.get("source") != str(source)
                or state.get("derived")
            ):
                return {
                    "derived_file": str(target),
                    "swapped": False,
                    "reason": "selecao atual mudou; derivado apenas cacheado",
                }
            swapped = self.swap_effective_source(target)
            self.update_pending_source(target)
            if swapped:
                state.update(
                    {
                        "effective_source": str(target),
                        "derived": True,
                        "derive_pending": None,
                        "derived_at": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
                        "health": self.live_health(),
                    }
                )
                self.persist(state)
                return {"derived_file": str(target), "swapped": True, "method": "ipc"}
        applied = self.live(str(source), integrations=False)
        return {
            "derived_file": str(target),
            "swapped": applied.get("derived", False),
            "method": "reapply",
        }

    def validate_image(self, value: str | Path) -> Path:
        path = resolve_file(value)
        result = self.run(["file", "--brief", "--mime-type", str(path)])
        if not result.stdout.strip().startswith("image/"):
            raise WallpaperError(f"imagem esperada, recebido {result.stdout.strip()}: {path}")
        return path

    def ensure_static_service(self) -> None:
        self.systemctl("stop", LIVE_UNIT, check=False)
        self.terminate_processes("mpvpaper")
        self.systemctl("restart", STATIC_UNIT)

    def static(self, source_value: str | None = None, *, integrations: bool = True) -> dict[str, Any]:
        with self.locked():
            previous = read_json(self.state_file)
            selected = source_value or previous.get("static_source")
            if not selected:
                current = self.extract_first_path(self.paths.paper_conf)
                selected = str(current) if current else None
            if not selected:
                raise WallpaperError("informe a imagem para o modo static")
            image = self.validate_image(selected)
            self.systemctl("stop", LIVE_UNIT, check=False)
            self.terminate_processes("mpvpaper")
            self.set_configs(image)
            self.systemctl("stop", STATIC_UNIT, check=False)
            self.terminate_processes("hyprpaper")
            self.systemctl("start", STATIC_UNIT)
            deadline = time.monotonic() + 8
            while time.monotonic() < deadline and not self.process_pids("hyprpaper"):
                time.sleep(0.2)
            self.show_poster(image)
            warnings = self.apply_integrations(image) if integrations else []
            state = {
                "mode": "static",
                "source": str(image),
                "static_source": str(image),
                "fit_mode": self.config["fit_mode"],
                "started_at": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
                "warnings": warnings,
            }
            self.persist(state)
            return state

    def stop(self) -> dict[str, Any]:
        with self.locked():
            self.systemctl("stop", LIVE_UNIT, check=False)
            self.systemctl("stop", STATIC_UNIT, check=False)
            self.terminate_processes("mpvpaper")
            self.terminate_processes("hyprpaper")
            state = {"mode": "off", "started_at": time.strftime("%Y-%m-%dT%H:%M:%S%z")}
            self.persist(state)
            return state

    def restore(self) -> dict[str, Any]:
        state = read_json(self.state_file)
        if state.get("mode") == "live" and state.get("source"):
            return self.live(
                str(state["source"]),
                original=bool(
                    state.get("original_requested", not state.get("derived", True))
                ),
                integrations=False,
            )
        return self.static(state.get("static_source") or state.get("source"), integrations=False)

    def restart(self) -> dict[str, Any]:
        state = read_json(self.state_file)
        if state.get("mode") == "live" and state.get("source"):
            return self.live(
                str(state["source"]),
                original=bool(
                    state.get("original_requested", not state.get("derived", True))
                ),
                integrations=False,
            )
        return self.static(state.get("static_source") or state.get("source"), integrations=False)

    def fallback(self) -> dict[str, Any]:
        with self.locked():
            state = read_json(self.state_file)
            poster_value = state.get("poster") or state.get("static_source")
            if not poster_value:
                current = self.extract_first_path(self.paths.paper_conf)
                poster_value = str(current) if current else None
            if not poster_value:
                raise WallpaperError("fallback sem poster disponivel")
            poster = self.validate_image(poster_value)
            self.set_configs(poster)
            self.terminate_processes("hyprpaper")
            self.systemctl("restart", STATIC_UNIT)
            fallback_state = {
                **state,
                "mode": "fallback",
                "source": str(poster),
                "static_source": state.get("static_source") or str(poster),
                "fallback_at": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
            }
            self.persist(fallback_state)
            return fallback_state

    def renderer(self) -> int:
        self.ensure_runtime_dir()
        manifest = read_json(self.pending_file)
        if not manifest:
            raise WallpaperError(f"manifesto runtime ausente: {self.pending_file}")
        command = self.renderer_command(manifest)
        backend_dir = str(Path(command[0]).resolve().parent)
        os.environ["PATH"] = f"{backend_dir}:{os.environ.get('PATH', '')}"
        os.execvpe(command[0], command, os.environ)
        return 127

    @staticmethod
    def pid_cpu_ticks(pid: int) -> int:
        content = Path(f"/proc/{pid}/stat").read_text(encoding="utf-8")
        fields = content[content.rfind(")") + 2 :].split()
        return int(fields[11]) + int(fields[12])

    @staticmethod
    def pid_pss_kib(pid: int) -> int:
        for line in Path(f"/proc/{pid}/smaps_rollup").read_text(encoding="utf-8").splitlines():
            if line.startswith("Pss:"):
                return int(line.split()[1])
        return 0

    def cgroup_pids(self, unit: str) -> list[int]:
        result = self.systemctl("show", unit, "--property=ControlGroup", "--value", check=False)
        cgroup = result.stdout.strip()
        if not cgroup:
            return []
        pids: list[int] = []
        for entry in Path("/proc").iterdir():
            if not entry.name.isdigit():
                continue
            try:
                if cgroup in (entry / "cgroup").read_text(encoding="utf-8"):
                    pids.append(int(entry.name))
            except (FileNotFoundError, PermissionError, ProcessLookupError):
                continue
        return pids

    def benchmark(self, seconds: float, label: str) -> dict[str, Any]:
        state = read_json(self.state_file)
        mode = state.get("mode", "unknown")
        unit = LIVE_UNIT if mode == "live" else STATIC_UNIT
        pids = self.cgroup_pids(unit)
        if not pids:
            name = "mpvpaper" if mode == "live" else "hyprpaper"
            pids = self.process_pids(name)
        if not pids:
            raise WallpaperError(f"nenhum processo encontrado para modo {mode}")
        before_ticks = {pid: self.pid_cpu_ticks(pid) for pid in pids}
        started = time.monotonic()
        time.sleep(seconds)
        elapsed = time.monotonic() - started
        surviving = [pid for pid in pids if Path(f"/proc/{pid}").exists()]
        after_ticks = {pid: self.pid_cpu_ticks(pid) for pid in surviving}
        tick_delta = sum(after_ticks[pid] - before_ticks.get(pid, after_ticks[pid]) for pid in surviving)
        cpu_percent = tick_delta / (os.sysconf("SC_CLK_TCK") * elapsed) * 100
        pss_kib = sum(self.pid_pss_kib(pid) for pid in surviving)
        mpv: dict[str, Any] = {}
        if mode == "live" and self.ipc_socket.exists():
            for prop in (
                "hwdec-current",
                "estimated-vf-fps",
                "mistimed-frame-count",
                "vo-drop-frame-count",
            ):
                try:
                    mpv[prop] = self.mpv_property(prop)
                except (OSError, WallpaperError, json.JSONDecodeError, IndexError):
                    mpv[prop] = None
        result = {
            "timestamp": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
            "label": label,
            "mode": mode,
            "seconds": elapsed,
            "pids": surviving,
            "processes": len(surviving),
            "pss_kib": pss_kib,
            "cpu_percent_one_core": cpu_percent,
            "mpv": mpv,
        }
        benchmark_file = self.paths.state_dir / "benchmarks.jsonl"
        with benchmark_file.open("a", encoding="utf-8") as handle:
            handle.write(json.dumps(result, ensure_ascii=False) + "\n")
        return result


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__)
    subparsers = parser.add_subparsers(dest="command", required=True)
    doctor = subparsers.add_parser("doctor", help="valida dependencias e unidades")
    doctor.add_argument("source", nargs="?")
    prepare = subparsers.add_parser("prepare", help="gera derivado e poster em cache")
    prepare.add_argument("source")
    prepare.add_argument("--original", action="store_true")
    live = subparsers.add_parser("live", help="ativa video supervisionado")
    live.add_argument("source")
    live.add_argument("--original", action="store_true")
    static = subparsers.add_parser("static", help="ativa Hyprpaper estatico")
    static.add_argument("source", nargs="?")
    static.add_argument("--no-integrations", action="store_true")
    subparsers.add_parser("stop", help="desliga os dois renderers")
    subparsers.add_parser("status", help="exibe manifesto e saude")
    subparsers.add_parser("restore", help="restaura o ultimo modo")
    subparsers.add_parser("restart", help="reinicia o modo atual")
    benchmark = subparsers.add_parser("benchmark", help="mede PSS, CPU e mpv IPC")
    benchmark.add_argument("--seconds", type=float, default=10.0)
    benchmark.add_argument("--label", default="manual")
    subparsers.add_parser("_renderer", help=argparse.SUPPRESS)
    derive = subparsers.add_parser("_derive", help=argparse.SUPPRESS)
    derive.add_argument("source")
    subparsers.add_parser("_fallback", help=argparse.SUPPRESS)
    return parser


def main() -> int:
    args = build_parser().parse_args()
    controller = Controller()
    try:
        if args.command == "doctor":
            return controller.doctor(args.source)
        if args.command == "prepare":
            result = controller.prepare_media(resolve_file(args.source), original=args.original)
        elif args.command == "live":
            result = controller.live(args.source, original=args.original)
        elif args.command == "static":
            result = controller.static(args.source, integrations=not args.no_integrations)
        elif args.command == "stop":
            result = controller.stop()
        elif args.command == "status":
            result = read_json(controller.state_file, {"mode": "unknown"})
            if result.get("mode") == "live":
                result = {**result, "runtime_health": controller.live_health()}
        elif args.command == "restore":
            result = controller.restore()
        elif args.command == "restart":
            result = controller.restart()
        elif args.command == "benchmark":
            if args.seconds <= 0:
                raise WallpaperError("--seconds deve ser positivo")
            result = controller.benchmark(args.seconds, args.label)
        elif args.command == "_renderer":
            return controller.renderer()
        elif args.command == "_derive":
            result = controller.derive(args.source)
        elif args.command == "_fallback":
            result = controller.fallback()
        else:
            raise WallpaperError(f"comando desconhecido: {args.command}")
        print(json.dumps(result, ensure_ascii=False, indent=2))
        return 0
    except (WallpaperError, OSError) as error:
        log(str(error))
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
