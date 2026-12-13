#!/usr/bin/env python3
"""On-demand monitor output chooser; PipeWire remains the source of truth."""

import argparse
import fcntl
import json
import os
from pathlib import Path
import subprocess
import sys
import time

THEME = Path(__file__).resolve().parent.parent / "audio-output.rasi"


class AudioError(Exception):
    pass


def pactl(*args):
    try:
        result = subprocess.run(
            ["pactl", *args], capture_output=True, text=True, timeout=4,
            env={**os.environ, "LC_ALL": "C"}, check=True,
        )
    except (OSError, subprocess.SubprocessError) as exc:
        raise AudioError("Não foi possível acessar o áudio. Tente novamente.") from exc
    return result.stdout.strip()


def listing(kind):
    try:
        return json.loads(pactl("--format=json", "list", kind))
    except (ValueError, TypeError) as exc:
        raise AudioError("O servidor de áudio retornou uma lista inválida.") from exc


def is_bluetooth(item):
    props = item.get("properties", {})
    return (
        item.get("name", "").startswith(("bluez_", "bluez."))
        or props.get("device.api") == "bluez5"
        or props.get("device.bus") == "bluetooth"
    )


def has_bluetooth(sinks, cards):
    # BlueZ audio cards only exist while connected, unlike paired devices or
    # the Bluetooth adapter itself. Also covers an audio profile in transition.
    return any(is_bluetooth(item) for item in sinks + cards)


def clean_label(value):
    # Keep device strings out of Rofi row metadata and markup/control syntax.
    return " ".join(str(value).replace("\x00", " ").split())


def outputs(sinks, cards, default):
    choices = []
    for sink in sinks:
        if is_bluetooth(sink):
            continue
        props = sink.get("properties", {})
        card = next((card for card in cards if
                     card.get("index") == sink.get("card") or
                     card.get("name") == props.get("device.name")), {})
        port_name = sink.get("active_port")
        port = next((p for p in sink.get("ports", [])
                     if p.get("name") == port_name), {})
        card_port = card.get("ports", {}).get(port_name, {})
        port_props = card_port.get("properties", {})
        availability = card_port.get("availability", port.get("availability", ""))
        if availability.lower() in ("not available", "no"):
            continue
        is_monitor = (
            port.get("type", "").lower() in ("hdmi", "displayport")
            or port_props.get("port.type") in ("hdmi", "displayport")
            or props.get("device.icon_name") == "video-display"
        )
        is_speaker = port.get("type", "").lower() == "speaker"
        if not (is_monitor or is_speaker):
            continue
        if is_monitor:
            name = (port_props.get("device.product.name")
                    or props.get("node.nick") or sink.get("description"))
            connector = (port_name or "HDMI / DisplayPort").removeprefix("[Out] ")
            label = f"󰍹  {clean_label(name)} · {clean_label(connector)}"
        else:
            label = "󰌢  Alto-falantes do notebook"
        choices.append({
            "name": sink["name"], "index": sink["index"], "label": label,
            "selected": sink["name"] == default, "monitor": is_monitor,
        })
    return sorted(choices, key=lambda choice: (not choice["monitor"], choice["label"]))


def snapshot():
    sinks, cards = listing("sinks"), listing("cards")
    default = pactl("get-default-sink")
    return {"bluetooth": has_bluetooth(sinks, cards), "default": default,
            "outputs": outputs(sinks, cards, default)}


def select_output(name):
    state = snapshot()  # Recheck after the user has spent time in the menu.
    if state["bluetooth"]:
        raise AudioError("Áudio Bluetooth conectado. A saída continua automática.")
    choice = next((out for out in state["outputs"] if out["name"] == name), None)
    if choice is None:
        raise AudioError("Esse monitor foi desconectado. Abra a lista novamente.")
    # Do not pin streams to a monitor: WirePlumber must remain free to follow
    # subsequent default changes, including automatic Bluetooth routing.
    pactl("set-default-sink", name)
    for _ in range(10):
        state = snapshot()
        if state["bluetooth"]:
            return "Áudio Bluetooth conectado. A saída continua automática."
        if state["default"] == name:
            return choice["label"]
        time.sleep(0.05)
    raise AudioError("A saída mudou durante a seleção. Abra a lista novamente.")


def dialog(message):
    subprocess.run(["rofi", "-no-config", "-theme", str(THEME), "-e", message],
                   check=False)


def menu():
    # A second click cannot start a competing chooser. This file is only a lock;
    # it never stores the selected output, volume or connection state.
    runtime = Path(os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}"))
    with (runtime / "eww-audio-output.lock").open("w") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return
        state = snapshot()
        if state["bluetooth"]:
            dialog("Áudio Bluetooth conectado.\nA saída é automática.\nDesconecte-o para escolher um monitor.")
            return
        choices = state["outputs"]
        if not choices:
            dialog("Nenhuma saída de monitor disponível.")
            return
        rows = [f"{'✓' if out['selected'] else ' '}  {out['label']}" for out in choices]
        selected = next((i for i, out in enumerate(choices) if out["selected"]), 0)
        result = subprocess.run(
            ["rofi", "-no-config", "-theme", str(THEME), "-dmenu", "-i",
             "-no-custom", "-format", "i", "-selected-row", str(selected),
             "-p", "󰍹  Saída de áudio", "-mesg",
             "Escolha onde ouvir · Bluetooth mantém a troca automática",
             "-me-select-entry", "", "-me-accept-entry", "MousePrimary"],
            input="\n".join(rows), capture_output=True, text=True, check=False,
        )
        if result.returncode == 1:  # Escape/cancel: no audio commands.
            return
        if result.returncode != 0:
            raise AudioError("Não foi possível abrir o seletor de áudio.")
        index = result.stdout.strip()
        if not index.isdecimal() or int(index) >= len(choices):
            return
        select_output(choices[int(index)]["name"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--list", action="store_true", help="Read-only JSON state")
    action.add_argument("--select", metavar="SINK", help="Select an available output")
    action.add_argument("--menu", action="store_true", help="Open the monitor chooser")
    args = parser.parse_args()
    try:
        if args.list:
            print(json.dumps(snapshot(), ensure_ascii=False))
        elif args.select:
            print(select_output(args.select))
        else:
            menu()
    except AudioError as exc:
        if args.list or args.select:
            print(str(exc), file=sys.stderr)
        else:
            dialog(str(exc))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
