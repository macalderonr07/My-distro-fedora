"""Rutas, estado persistente y configuracion del usuario."""

import json
import os

HOME = os.path.expanduser("~")

# --- rutas propias -------------------------------------------------------- #
CONFIG_DIR = os.path.join(HOME, ".config/wallpaper-app")
DATA_DIR = os.path.join(HOME, ".local/share/wallpaper-app")
CACHE_DIR = os.path.join(HOME, ".cache/wallpaper-app")

STATE_FILE = os.path.join(CONFIG_DIR, "last_state.json")
CONFIG_FILE = os.path.join(CONFIG_DIR, "config.json")
PREVIEW_DIR = os.path.join(DATA_DIR, "previews")

# --- rutas de terceros ---------------------------------------------------- #
WORKSHOP_DIR = os.path.join(
    HOME,
    ".var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/"
    "workshop/content/431960",
)
ASSETS_DIR = os.path.join(
    HOME,
    ".var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/"
    "common/wallpaper_engine/assets",
)
CAELESTIA_STATE = os.path.join(HOME, ".local/state/caelestia")
SCHEME_PATH = os.path.join(CAELESTIA_STATE, "scheme.json")
WALL_PATH_TXT = os.path.join(CAELESTIA_STATE, "wallpaper/path.txt")
THEME_LOCK = os.path.join(CAELESTIA_STATE, "theme.lock")

DEFAULT_CONFIG = {
    # Ahorro de recursos
    "pauseWhenCovered": True,      # SIGSTOP si el fondo no se ve
    "pauseOnFullscreen": True,     # SIGSTOP con una ventana a pantalla completa
    "coverageThreshold": 0.95,     # % del area util tapada para considerarlo oculto
    "gapSlack": 16,                # px que se dilatan las ventanas (gaps de Hyprland)
    "batteryFps": 24,              # FPS con bateria (0 = pausar del todo)
    "lowerFpsOnBattery": True,
    "debounceMs": 250,             # antiespasmos para la rafaga de eventos de Hypr
    "powerPollSeconds": 20,
    # Colores
    "syncColours": True,
    "usePywal": True,
}


def _read_json(path, default=None):
    try:
        with open(path) as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


def _write_json(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(data, f, indent=2)
    os.replace(tmp, path)


def load_config():
    cfg = dict(DEFAULT_CONFIG)
    user = _read_json(CONFIG_FILE)
    if isinstance(user, dict):
        cfg.update(user)
    return cfg


def load_state():
    return _read_json(STATE_FILE) or {}


def save_state(**kwargs):
    state = load_state()
    state.update(kwargs)
    _write_json(STATE_FILE, state)
    return state
