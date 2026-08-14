#!/usr/bin/env python3
"""Servidor de notificacoes Freedesktop para a janela Eww do sistema local."""

from __future__ import annotations

import hashlib
import html
import json
import os
from pathlib import Path
import re
import signal
import sys
from urllib.parse import unquote, urlparse

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
import gi

gi.require_version("GdkPixbuf", "2.0")
from gi.repository import GdkPixbuf, GLib


INTERFACE = "org.freedesktop.Notifications"
OBJECT_PATH = "/org/freedesktop/Notifications"
DEFAULT_TIMEOUT_MS = 10_000
MAX_NOTIFICATIONS = 5
MAX_ICON_BYTES = 4 * 1024 * 1024
MAX_FILE_BYTES = 8 * 1024 * 1024
MAX_IMAGE_SIDE = 512
OUTPUT_IMAGE_SIDE = 96

CONFIG_DIR = Path(__file__).resolve().parent.parent
FALLBACK_ICON = CONFIG_DIR / "icons" / "bell-solid.svg"
RUNTIME_ROOT = Path(
    os.environ.get("XDG_RUNTIME_DIR")
    or os.environ.get("XDG_CACHE_HOME")
    or Path.home() / ".cache"
)
CACHE_DIR = RUNTIME_ROOT / "eww-notifications"

APP_ICONS = {
    "app-discord": (
        Path("/usr/share/icons/Papirus/48x48/apps/discord.svg"),
        Path("/usr/share/icons/hicolor/256x256/apps/discord.png"),
    ),
    "app-chrome": (
        Path("/usr/share/icons/Papirus/48x48/apps/google-chrome.svg"),
        Path("/usr/share/icons/hicolor/128x128/apps/google-chrome.png"),
    ),
}

MAIN_LOOP: GLib.MainLoop | None = None


def prepare_cache() -> None:
    CACHE_DIR.mkdir(mode=0o700, parents=True, exist_ok=True)
    CACHE_DIR.chmod(0o700)
    for candidate in CACHE_DIR.glob("notif-*.png"):
        try:
            if candidate.is_file() and not candidate.is_symlink():
                candidate.unlink()
        except OSError:
            pass


def clean_text(value: object, limit: int) -> str:
    text = str(value or "").replace("\x00", "")
    text = re.sub(r"[\x01-\x08\x0b\x0c\x0e-\x1f\x7f]", "", text)
    text = re.sub(r"<[^>]+>", "", text)
    text = html.unescape(text)
    text = " ".join(text.split())
    if len(text) > limit:
        return text[: max(0, limit - 1)].rstrip() + "…"
    return text


def hint_value(hints: dict, *names: str):
    for name in names:
        if name in hints:
            return hints[name]
    return None


def classify_app(app_name: str, desktop_entry: str, app_icon: str) -> tuple[str, str]:
    identity = " ".join((app_name, desktop_entry, app_icon)).lower()
    if "discord" in identity:
        return "app-discord", "Discord"
    if any(token in identity for token in ("chrome", "chromium", "gmail")):
        return "app-chrome", "Google Chrome"
    label = clean_text(app_name or desktop_entry or "Sistema", 40)
    return "app-default", label or "Sistema"


def urgency_name(value: object) -> str:
    try:
        urgency = int(value)
    except (TypeError, ValueError):
        urgency = 1
    return {0: "low", 2: "critical"}.get(urgency, "normal")


def cache_path(notification_id: int, payload: bytes) -> Path:
    digest = hashlib.sha256(payload).hexdigest()[:16]
    return CACHE_DIR / f"notif-{notification_id}-{digest}.png"


def save_pixbuf(pixbuf: GdkPixbuf.Pixbuf, destination: Path) -> str:
    width = pixbuf.get_width()
    height = pixbuf.get_height()
    scale = min(1.0, OUTPUT_IMAGE_SIDE / max(width, height))
    if scale < 1.0:
        pixbuf = pixbuf.scale_simple(
            max(1, round(width * scale)),
            max(1, round(height * scale)),
            GdkPixbuf.InterpType.BILINEAR,
        )

    temporary = destination.with_name(destination.name + ".tmp.png")
    pixbuf.savev(str(temporary), "png", [], [])
    temporary.chmod(0o600)
    os.replace(temporary, destination)
    destination.chmod(0o600)
    return str(destination)


def image_from_raw(value: object, notification_id: int) -> str | None:
    try:
        width, height, rowstride, has_alpha, bits, channels, data = value
        width = int(width)
        height = int(height)
        rowstride = int(rowstride)
        bits = int(bits)
        channels = int(channels)
        raw = bytes(bytearray(data))
    except (TypeError, ValueError):
        return None

    if not (1 <= width <= MAX_IMAGE_SIDE and 1 <= height <= MAX_IMAGE_SIDE):
        return None
    if bits != 8 or channels not in (3, 4) or bool(has_alpha) != (channels == 4):
        return None
    if rowstride < width * channels or len(raw) > MAX_ICON_BYTES:
        return None
    required = rowstride * (height - 1) + width * channels
    if len(raw) < required:
        return None

    try:
        pixels = GLib.Bytes.new(raw)
        pixbuf = GdkPixbuf.Pixbuf.new_from_bytes(
            pixels,
            GdkPixbuf.Colorspace.RGB,
            bool(has_alpha),
            bits,
            width,
            height,
            rowstride,
        )
        return save_pixbuf(pixbuf, cache_path(notification_id, raw))
    except (GLib.Error, OSError, ValueError):
        return None


def local_path(value: object) -> Path | None:
    raw = str(value or "").strip()
    if not raw:
        return None
    parsed = urlparse(raw)
    if parsed.scheme:
        if parsed.scheme != "file" or parsed.netloc not in ("", "localhost"):
            return None
        raw = unquote(parsed.path)
    path = Path(raw).expanduser()
    if not path.is_absolute():
        return None
    try:
        path = path.resolve(strict=True)
    except (OSError, RuntimeError):
        return None
    try:
        if not path.is_file() or path.is_symlink() or path.stat().st_size > MAX_FILE_BYTES:
            return None
    except OSError:
        return None
    return path


def resolve_icon_name(name: object) -> Path | None:
    icon_name = str(name or "").strip()
    if not icon_name or "/" in icon_name:
        return None
    suffixes = (".svg", ".png", ".xpm")
    roots = (
        Path("/usr/share/icons/Papirus/48x48/apps"),
        Path("/usr/share/icons/hicolor/48x48/apps"),
        Path("/usr/share/icons/hicolor/64x64/apps"),
        Path("/usr/share/icons/hicolor/128x128/apps"),
        Path("/usr/share/icons/hicolor/256x256/apps"),
        Path("/usr/share/pixmaps"),
    )
    base = icon_name.removesuffix(".desktop")
    for root in roots:
        for suffix in suffixes:
            candidate = root / (base if base.endswith(suffix) else base + suffix)
            if candidate.is_file():
                return candidate
    return None


def image_from_path(value: object, notification_id: int) -> str | None:
    source = local_path(value)
    if source is None:
        return None
    try:
        payload = source.read_bytes()
        pixbuf = GdkPixbuf.Pixbuf.new_from_file(str(source))
        if pixbuf.get_width() > MAX_IMAGE_SIDE * 8 or pixbuf.get_height() > MAX_IMAGE_SIDE * 8:
            return None
        return save_pixbuf(pixbuf, cache_path(notification_id, payload))
    except (GLib.Error, OSError, ValueError):
        return None


def fallback_icon(app_class: str) -> str:
    for candidate in APP_ICONS.get(app_class, ()):
        if candidate.is_file():
            return str(candidate)
    return str(FALLBACK_ICON)


def choose_icon(
    notification_id: int,
    app_class: str,
    app_icon: object,
    desktop_entry: object,
    hints: dict,
) -> tuple[str, str]:
    raw_image = hint_value(hints, "image-data", "image_data")
    if raw_image is not None:
        path = image_from_raw(raw_image, notification_id)
        if path:
            return path, "sender" if app_class == "app-discord" else "application"

    image_path = hint_value(hints, "image-path", "image_path")
    if image_path:
        path = image_from_path(image_path, notification_id)
        if path:
            return path, "sender" if app_class == "app-discord" else "application"

    if app_icon:
        source = local_path(app_icon) or resolve_icon_name(app_icon)
        if source:
            path = image_from_path(source, notification_id)
            if path:
                return path, "application"

    legacy = hint_value(hints, "icon_data")
    if legacy is not None:
        path = image_from_raw(legacy, notification_id)
        if path:
            return path, "sender" if app_class == "app-discord" else "application"

    source = resolve_icon_name(desktop_entry)
    if source:
        path = image_from_path(source, notification_id)
        if path:
            return path, "application"

    return fallback_icon(app_class), "fallback"


class Notification:
    def __init__(
        self,
        notification_id: int,
        app_class: str,
        app_label: str,
        summary: str,
        body: str,
        icon_path: str,
        icon_kind: str,
        urgency: str,
    ) -> None:
        self.id = notification_id
        self.app_class = app_class
        self.app_label = app_label
        self.summary = summary
        self.body = body
        self.icon_path = icon_path
        self.icon_kind = icon_kind
        self.urgency = urgency
        self.timer_source = 0

    def as_dict(self) -> dict:
        return {
            "id": self.id,
            "app_class": self.app_class,
            "app_label": self.app_label,
            "summary": self.summary,
            "body": self.body,
            "icon_path": self.icon_path,
            "icon_kind": self.icon_kind,
            "urgency": self.urgency,
        }


class NotificationServer(dbus.service.Object):
    def __init__(self) -> None:
        self.bus = dbus.SessionBus()
        self.bus_name = dbus.service.BusName(
            INTERFACE,
            bus=self.bus,
            do_not_queue=True,
        )
        super().__init__(self.bus_name, OBJECT_PATH)
        self.notifications: dict[int, Notification] = {}
        self.order: list[int] = []
        self.next_id = 1
        self.emit_state()

    def allocate_id(self) -> int:
        notification_id = self.next_id
        self.next_id = 1 if notification_id >= 0xFFFFFFFF else notification_id + 1
        while self.next_id in self.notifications:
            self.next_id = 1 if self.next_id >= 0xFFFFFFFF else self.next_id + 1
        return notification_id

    def emit_state(self) -> None:
        payload = [self.notifications[item].as_dict() for item in self.order if item in self.notifications]
        try:
            print(json.dumps(payload, ensure_ascii=False, separators=(",", ":")), flush=True)
        except BrokenPipeError:
            if MAIN_LOOP is not None:
                MAIN_LOOP.quit()

    def remove_cache(self, icon_path: str) -> None:
        try:
            path = Path(icon_path)
            if path.parent == CACHE_DIR and path.name.startswith("notif-"):
                path.unlink(missing_ok=True)
        except OSError:
            pass

    def remove_notification(self, notification_id: int, reason: int, emit: bool = True) -> bool:
        item = self.notifications.pop(notification_id, None)
        if item is None:
            return False
        if item.timer_source:
            try:
                GLib.source_remove(item.timer_source)
            except GLib.Error:
                pass
        if notification_id in self.order:
            self.order.remove(notification_id)
        self.remove_cache(item.icon_path)
        if emit:
            self.NotificationClosed(notification_id, reason)
        return True

    def expire_notification(self, notification_id: int) -> bool:
        if self.remove_notification(notification_id, 1):
            self.emit_state()
        return GLib.SOURCE_REMOVE

    def schedule_timeout(self, item: Notification, timeout: int) -> None:
        if item.urgency == "critical" or timeout == 0:
            return
        timeout_ms = DEFAULT_TIMEOUT_MS if timeout < 0 else max(250, int(timeout))
        item.timer_source = GLib.timeout_add(timeout_ms, self.expire_notification, item.id)

    @dbus.service.method(INTERFACE, out_signature="as")
    def GetCapabilities(self):
        return ["body", "icon-static"]

    @dbus.service.method(
        INTERFACE,
        in_signature="susssasa{sv}i",
        out_signature="u",
    )
    def Notify(self, app_name, replaces_id, app_icon, summary, body, actions, hints, timeout):
        del actions
        requested_id = int(replaces_id)
        notification_id = requested_id if requested_id in self.notifications else self.allocate_id()

        old = self.notifications.get(notification_id)
        if old is not None:
            self.remove_notification(notification_id, 4, emit=False)

        desktop_entry = str(hint_value(hints, "desktop-entry") or "")
        app_class, app_label = classify_app(str(app_name), desktop_entry, str(app_icon))
        icon_path, icon_kind = choose_icon(
            notification_id,
            app_class,
            app_icon,
            desktop_entry,
            hints,
        )
        item = Notification(
            notification_id=notification_id,
            app_class=app_class,
            app_label=app_label,
            summary=clean_text(summary, 120),
            body=clean_text(body, 180),
            icon_path=icon_path,
            icon_kind=icon_kind,
            urgency=urgency_name(hint_value(hints, "urgency")),
        )
        self.notifications[notification_id] = item
        self.order.insert(0, notification_id)
        self.schedule_timeout(item, int(timeout))

        while len(self.order) > MAX_NOTIFICATIONS:
            self.remove_notification(self.order[-1], 4)

        self.emit_state()
        return dbus.UInt32(notification_id)

    @dbus.service.method(INTERFACE, in_signature="u", out_signature="")
    def CloseNotification(self, notification_id):
        if self.remove_notification(int(notification_id), 3):
            self.emit_state()

    @dbus.service.method(INTERFACE, out_signature="ssss")
    def GetServerInformation(self):
        return ("Eww Notifications", "Sistema Local", "2.0", "1.2")

    @dbus.service.signal(INTERFACE, signature="uu")
    def NotificationClosed(self, notification_id, reason):
        pass


def self_test() -> int:
    assert clean_text('A "quoted"\n${value}', 120) == 'A "quoted" ${value}'
    assert classify_app("Discord", "", "")[0] == "app-discord"
    assert classify_app("Google Chrome", "", "")[0] == "app-chrome"
    assert local_path("https://example.com/icon.png") is None
    assert urgency_name(dbus.Byte(0)) == "low"
    assert urgency_name(dbus.Byte(2)) == "critical"
    invalid_raw = (1024, 1, 4, True, 8, 4, bytes(4))
    assert image_from_raw(invalid_raw, 1) is None
    encoded = json.dumps(
        {"summary": clean_text('aspas " e unicode ç', 120)},
        ensure_ascii=False,
    )
    assert '\\"' in encoded and "ç" in encoded
    print("notification-handler-self-test: ok")
    return 0


def main() -> int:
    if "--self-test" in sys.argv:
        return self_test()

    prepare_cache()
    DBusGMainLoop(set_as_default=True)
    NotificationServer()

    global MAIN_LOOP
    MAIN_LOOP = GLib.MainLoop()
    signal.signal(signal.SIGTERM, lambda *_: MAIN_LOOP.quit())
    signal.signal(signal.SIGINT, lambda *_: MAIN_LOOP.quit())
    MAIN_LOOP.run()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
