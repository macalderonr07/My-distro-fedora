"""Sincroniza la paleta del sistema (Caelestia + pywal) con un wallpaper.

POR QUE HAY VERIFICACION Y REINTENTOS
-------------------------------------
caelestia-cli protege `apply_colours()` con un lock en
~/.local/state/caelestia/theme.lock, pero su bloque `finally` borra el fichero
de lock TAMBIEN cuando otro proceso lo tiene cogido y esta ejecucion sale por
el `return` temprano. Si dos `caelestia wallpaper -f` se solapan -- y se
solapan, porque los lanza tanto esta app como la propia shell desde
Wallpapers.qml -- uno sale sin aplicar nada y sin avisar. Sintoma: cambias el
fondo varias veces seguidas y en algun momento la paleta deja de seguirlo.

Por eso calculamos con `caelestia wallpaper -p` la paleta que DEBERIA salir de
la imagen, aplicamos, y comprobamos contra scheme.json. Si no cuadra,
reintentamos; como ultimo recurso reiniciamos la shell.
"""

import glob
import hashlib
import json
import os
import shutil
import subprocess
import sys
import time

from .log import make_logger
from .state import PREVIEW_DIR, SCHEME_PATH, THEME_LOCK, WALL_PATH_TXT, load_config

log = make_logger("colors")

KEEP_PREVIEWS = 20
ATTEMPTS = 3
SETTLE_TIMEOUT = 4.0


def _run(cmd, **kw):
    kw.setdefault("stdout", subprocess.DEVNULL)
    kw.setdefault("stderr", subprocess.DEVNULL)
    try:
        return subprocess.run(cmd, check=False, **kw)
    except (OSError, FileNotFoundError):
        return None


def _json_cmd(cmd):
    try:
        res = subprocess.run(cmd, capture_output=True, text=True, check=False)
        return json.loads(res.stdout)
    except (OSError, FileNotFoundError, ValueError):
        return None


# --------------------------------------------------------------------------- #
# previews
# --------------------------------------------------------------------------- #
def _ok(proc, out):
    return (
        proc is not None
        and proc.returncode == 0
        and os.path.isfile(out)
        and os.path.getsize(out) > 0
    )


def extract_preview(raw_path):
    """PNG persistente a partir de la preview del wallpaper (o None).

    Persistente a proposito: Caelestia guarda esta ruta en
    wallpaper/path.txt y la relee al arrancar. Cuando esto vivia en /tmp, el
    esquema dinamico se rompia en cada reinicio.
    """
    if not raw_path or not os.path.exists(raw_path):
        return None

    os.makedirs(PREVIEW_DIR, exist_ok=True)
    key = hashlib.sha1(os.path.abspath(raw_path).encode()).hexdigest()[:16]
    out = os.path.join(PREVIEW_DIR, key + ".png")

    if os.path.isfile(out) and os.path.getsize(out) > 0:
        if os.path.getmtime(out) >= os.path.getmtime(raw_path):
            return out

    for cmd in (
        ["magick", raw_path + "[0]", out],
        ["convert", raw_path + "[0]", out],
        ["ffmpeg", "-y", "-i", raw_path, "-vframes", "1", out],
    ):
        if shutil.which(cmd[0]) and _ok(_run(cmd), out):
            return out

    if raw_path.lower().endswith((".png", ".jpg", ".jpeg", ".webp")):
        try:
            shutil.copyfile(raw_path, out)
            return out
        except OSError:
            return None
    return None


def cleanup_previews(keep_path=None):
    try:
        files = sorted(
            glob.glob(os.path.join(PREVIEW_DIR, "*.png")),
            key=os.path.getmtime,
            reverse=True,
        )
    except OSError:
        return
    keep = os.path.abspath(keep_path) if keep_path else None
    for old in files[KEEP_PREVIEWS:]:
        if keep and os.path.abspath(old) == keep:
            continue
        try:
            os.remove(old)
        except OSError:
            pass


# --------------------------------------------------------------------------- #
# caelestia
# --------------------------------------------------------------------------- #
def current_scheme_name():
    try:
        res = subprocess.run(
            ["caelestia", "scheme", "get", "-n"],
            capture_output=True,
            text=True,
            check=False,
        )
        return res.stdout.strip()
    except (OSError, FileNotFoundError):
        return ""


def applied_colours():
    try:
        with open(SCHEME_PATH) as f:
            return json.load(f).get("colours")
    except (OSError, ValueError):
        return None


def expected_colours(img):
    data = _json_cmd(["caelestia", "wallpaper", "-p", img])
    return data.get("colours") if isinstance(data, dict) else None


def clear_stale_lock(max_age=120):
    try:
        age = time.time() - os.path.getmtime(THEME_LOCK)
    except OSError:
        return False
    if age > max_age:
        try:
            os.remove(THEME_LOCK)
            log("lock huerfano de", int(age), "s eliminado")
            return True
        except OSError:
            pass
    return False


def restart_shell():
    log("reiniciando la shell de Caelestia como ultimo recurso")
    _run(["caelestia", "shell", "-k"])
    time.sleep(0.5)
    try:
        subprocess.Popen(
            ["caelestia", "shell", "-d"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
    except (OSError, FileNotFoundError):
        pass


def apply_and_verify(img, attempts=ATTEMPTS, allow_restart=True):
    want = expected_colours(img)

    for attempt in range(1, attempts + 1):
        clear_stale_lock()
        _run(["caelestia", "wallpaper", "-f", img])

        if want is None:
            time.sleep(0.4)
            try:
                if open(WALL_PATH_TXT).read().strip() == img:
                    return True
            except OSError:
                pass
        else:
            deadline = time.time() + SETTLE_TIMEOUT
            while time.time() < deadline:
                if applied_colours() == want:
                    if attempt > 1:
                        log("paleta aplicada en el intento", attempt)
                    return True
                time.sleep(0.15)

        log(
            "intento {}/{}: caelestia no aplico la paleta "
            "(lock cogido por otro proceso?)".format(attempt, attempts)
        )
        time.sleep(0.5 * attempt)

    log("la paleta NO entro tras", attempts, "intentos")
    if allow_restart:
        restart_shell()
        time.sleep(1.5)
        _run(["caelestia", "wallpaper", "-f", img])
    return False


def sync(raw_preview_path, allow_restart=True):
    """Sincroniza los colores con la preview dada. Devuelve la ruta usada."""
    cfg = load_config()
    if not cfg["syncColours"]:
        return None

    img = extract_preview(raw_preview_path)
    if not img:
        log("no se pudo extraer la preview de", raw_preview_path)
        return None

    if shutil.which("caelestia"):
        if current_scheme_name() != "dynamic":
            _run(["caelestia", "scheme", "set", "-n", "dynamic"])
        if apply_and_verify(img, allow_restart=allow_restart):
            log("colores sincronizados ->", img)
    else:
        log("'caelestia' no esta en el PATH")

    if cfg["usePywal"]:
        wal_bin = os.path.expanduser("~/.local/bin/wal")
        wal_cmd = wal_bin if os.path.exists(wal_bin) else shutil.which("wal")
        if wal_cmd:
            _run([wal_cmd, "-i", img, "-n", "-q"])

    cleanup_previews(img)
    return img


def main(argv=None):
    argv = list(sys.argv[1:] if argv is None else argv)
    allow_restart = "--force-restart" in argv
    args = [a for a in argv if not a.startswith("--")]

    if args:
        target = os.path.abspath(args[0])
    else:
        try:
            target = open(WALL_PATH_TXT).read().strip()
        except OSError:
            target = ""
        if not target or not os.path.exists(target):
            log("no hay fondo actual valido; pasa una imagen como argumento")
            return 1

    img = extract_preview(target) or target
    if current_scheme_name() != "dynamic":
        _run(["caelestia", "scheme", "set", "-n", "dynamic"])
    return 0 if apply_and_verify(img, allow_restart=allow_restart) else 1
