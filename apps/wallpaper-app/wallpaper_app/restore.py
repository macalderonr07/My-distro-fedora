"""Restaura al arrancar el ultimo fondo aplicado y su paleta."""

import os
import time

from . import colors, engine, hypr
from .log import make_logger
from .state import load_config, load_state

log = make_logger("restore")


def wait_for_hyprland(timeout=30):
    deadline = time.time() + timeout
    while time.time() < deadline:
        if hypr.monitors():
            return True
        time.sleep(0.5)
    return False


def main(argv=None):
    state = load_state()
    if not state:
        log("sin estado guardado, nada que restaurar")
        return 0

    cfg = load_config()
    path = state.get("path")
    preview = state.get("preview")
    screen = state.get("screen", "eDP-1")
    vol = state.get("vol", 100)
    fps = state.get("fps", 60)
    auto_color = state.get("auto_color", True)

    if not wait_for_hyprland():
        log("Hyprland no respondio a tiempo, sigo igualmente")

    # 1. Paleta. allow_restart=False: en el arranque la shell puede no existir
    #    todavia y reiniciarla aqui solo genera carreras.
    if auto_color and preview and cfg["syncColours"]:
        log("colores:", colors.sync(preview, allow_restart=False) or "FALLO")

    # 2. Fondo animado
    if not path or not os.path.isdir(path):
        log("wallpaper no encontrado:", path)
        return 1

    engine.stop_all()

    screens = hypr.monitor_names() if screen == "Todas las pantallas" else [screen]
    for i, mon in enumerate(screens):
        engine.launch(mon, path, vol if i == 0 else 0, fps)
        log("lanzado en", mon)

    log("listo")
    return 0
