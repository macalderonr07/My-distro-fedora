#!/usr/bin/env python3
import json
import os
import shutil
import subprocess
import time

# --- ESPERA A QUE EL SISTEMA Y CAELESTIA CARGUEN ---
time.sleep(2.0)

STATE_FILE = os.path.expanduser("~/.config/wallpaper-app/last_state.json")
ASSETS_DIR = os.path.expanduser(
    "~/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/common/wallpaper_engine/assets"
)
WAL_BIN = os.path.expanduser("~/.local/bin/wal")
PERSISTENT_PREVIEW_PATH = os.path.expanduser(
    "~/.cache/caelestia_preview_clean.png"
)

if not os.path.exists(STATE_FILE):
    exit(0)

with open(STATE_FILE, "r") as f:
    state = json.load(f)

path = state.get("path")
preview = state.get("preview")
screen = state.get("screen", "eDP-1")
vol = state.get("vol", 100)
fps = state.get("fps", 60)
auto_color = state.get("auto_color", True)

# --- 1. Sincronización de Colores Dinámicos ---
if auto_color and preview and os.path.exists(preview):
    target_img = os.path.abspath(PERSISTENT_PREVIEW_PATH)

    # Extraer/Copiar preview limpia
    try:
        subprocess.run(
            ["magick", f"{preview}[0]", target_img],
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    except Exception:
        if preview.lower().endswith((".png", ".jpg", ".jpeg", ".webp")):
            shutil.copyfile(preview, target_img)
        else:
            target_img = None

    if target_img and os.path.isfile(target_img) and os.path.getsize(target_img) > 0:
        # IPC directo a Caelestia Shell
        subprocess.run(["caelestia", "shell", "wallpaper", "set", target_img], check=False)
        subprocess.run(["caelestia", "wallpaper", "-f", target_img], check=False)

        # Pywal para la terminal
	wal_bin = os.path.expanduser("~/.local/bin/wal")
	wal_cmd = wal_bin if os.path.exists(wal_bin) else "wal"
	subprocess.run([wal_cmd, "-i", target_img, "-n", "-q"], check=False)

# --- 2. Aplicar Wallpaper Animado ---
def apply_to_screen(sc, v):
    cmd = [
        "linux-wallpaperengine",
        "--screen-root",
        sc,
        "--fps",
        str(fps),
        "--volume",
        str(v),
        "--clamped",
        "--scaling",
        "fill",
        "--assets-dir",
        ASSETS_DIR,
        path,
    ]
    if v == 0:
        cmd.append("--silent")
    
    subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


# Matar instancias colgadas si las hay
subprocess.run(["pkill", "-f", "linux-wallpaperengine"], check=False)
time.sleep(0.1)

if screen == "Todas las pantallas":
    for i, sc in enumerate(["eDP-1", "HDMI-A-1", "DP-1"]):
        apply_to_screen(sc, vol if i == 0 else 0)
else:
    apply_to_screen(screen, vol)
