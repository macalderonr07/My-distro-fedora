"""Deteccion de bateria por sysfs (sin dbus, sin upower, coste ~0)."""

import glob
import os


def on_battery():
    """True si estamos con bateria. None si no hay como saberlo."""
    for ac in glob.glob("/sys/class/power_supply/*/online"):
        kind_path = os.path.join(os.path.dirname(ac), "type")
        try:
            with open(kind_path) as f:
                if f.read().strip() != "Mains":
                    continue
            with open(ac) as f:
                return f.read().strip() == "0"
        except OSError:
            continue

    for bat in glob.glob("/sys/class/power_supply/BAT*/status"):
        try:
            with open(bat) as f:
                return f.read().strip() == "Discharging"
        except OSError:
            continue
    return None
