"""Behavioral checks for hotplug, Bluetooth priority and non-destructive routing."""
import importlib.util
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from types import SimpleNamespace

spec = importlib.util.spec_from_file_location(
    "audio_output", Path(__file__).resolve().parents[1] / "audio-output.py")
audio = importlib.util.module_from_spec(spec)
spec.loader.exec_module(audio)


def fixtures():
    sinks = [
        {"index": i, "card": 51, "name": f"hdmi{i}", "active_port": f"HDMI{i}",
         "ports": [{"name": f"HDMI{i}", "type": "HDMI", "availability": "available"}],
         "properties": {"node.nick": "Generic HDMI"}}
        for i in (1, 2, 3)
    ]
    cards = [{"index": 51, "name": "alsa_card", "ports": {
        "HDMI1": {"availability": "available", "properties": {"device.product.name": "REALTEK"}},
        "HDMI2": {"availability": "available", "properties": {"device.product.name": "M3422AUC Pro"}},
        "HDMI3": {"availability": "not available", "properties": {}},
    }}]
    return sinks, cards


class OutputTests(unittest.TestCase):
    def test_only_connected_outputs_and_card_monitor_names(self):
        sinks, cards = fixtures()
        choices = audio.outputs(sinks, cards, "hdmi2")
        self.assertEqual({x["name"] for x in choices}, {"hdmi1", "hdmi2"})
        selected = next(x for x in choices if x["selected"])
        self.assertIn("M3422AUC Pro", selected["label"])

    def test_stable_card_name_when_card_index_absent(self):
        sinks, cards = fixtures()
        del sinks[1]["card"]
        sinks[1]["properties"]["device.name"] = "alsa_card"
        self.assertIn("M3422AUC Pro", audio.outputs([sinks[1]], cards, "hdmi2")[0]["label"])

    def test_bluetooth_blocks_even_while_profile_has_no_sink(self):
        self.assertTrue(audio.has_bluetooth([], [{"name": "bluez_card.TEST"}]))
        self.assertTrue(audio.has_bluetooth([
            {"name": "headset", "properties": {"device.api": "bluez5"}}], []))
        self.assertFalse(audio.has_bluetooth(*fixtures()))

    def test_bluetooth_connected_after_menu_snapshot_cannot_be_overridden(self):
        state = {"bluetooth": True, "outputs": [{"name": "hdmi1"}]}
        with patch.object(audio, "snapshot", return_value=state), patch.object(audio, "pactl") as cmd:
            with self.assertRaisesRegex(audio.AudioError, "Bluetooth"):
                audio.select_output("hdmi1")
        cmd.assert_not_called()

    def test_hot_unplug_rejects_stale_choice_without_any_mutation(self):
        with patch.object(audio, "snapshot", return_value={"bluetooth": False, "outputs": []}), \
                patch.object(audio, "pactl") as cmd:
            with self.assertRaisesRegex(audio.AudioError, "desconectado"):
                audio.select_output("hdmi1")
        cmd.assert_not_called()

    def test_selection_changes_only_default_never_volumes_profiles_or_stream_targets(self):
        before = {"bluetooth": False, "default": "hdmi1",
                  "outputs": [{"name": "hdmi2", "label": "Monitor 2"}]}
        after = {**before, "default": "hdmi2"}
        with patch.object(audio, "snapshot", side_effect=[before, after]), \
                patch.object(audio, "pactl") as cmd:
            self.assertEqual(audio.select_output("hdmi2"), "Monitor 2")
        cmd.assert_called_once_with("set-default-sink", "hdmi2")

    def test_bt_arriving_during_apply_stops_retries(self):
        before = {"bluetooth": False, "default": "hdmi1",
                  "outputs": [{"name": "hdmi2", "label": "Monitor 2"}]}
        with patch.object(audio, "snapshot", side_effect=[before, {"bluetooth": True}]), \
                patch.object(audio, "pactl") as cmd:
            self.assertIn("Bluetooth", audio.select_output("hdmi2"))
        self.assertEqual(cmd.call_count, 1)

    def test_cancel_does_not_select_output(self):
        state = {"bluetooth": False, "outputs": [{"name": "hdmi1", "label": "Monitor", "selected": True}]}
        with tempfile.TemporaryDirectory() as runtime, \
                patch.dict(audio.os.environ, {"XDG_RUNTIME_DIR": runtime}), \
                patch.object(audio, "snapshot", return_value=state), \
                patch.object(audio.subprocess, "run", return_value=SimpleNamespace(returncode=1)), \
                patch.object(audio, "select_output") as select:
            audio.menu()
        select.assert_not_called()

    def test_menu_maps_duplicate_display_labels_by_index(self):
        state = {"bluetooth": False, "outputs": [
            {"name": name, "label": "Same monitor", "selected": False} for name in ("hdmi1", "hdmi2")]}
        with tempfile.TemporaryDirectory() as runtime, \
                patch.dict(audio.os.environ, {"XDG_RUNTIME_DIR": runtime}), \
                patch.object(audio, "snapshot", return_value=state), \
                patch.object(audio.subprocess, "run", return_value=SimpleNamespace(returncode=0, stdout="1\n")), \
                patch.object(audio, "select_output") as select:
            audio.menu()
        select.assert_called_once_with("hdmi2")


if __name__ == "__main__":
    unittest.main()
