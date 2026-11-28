"""Control de los procesos `linux-wallpaperengine`.

Un proceso por monitor (`--screen-root`), asi podemos pausar solo el del
monitor que este tapado y dejar el otro corriendo.
"""

import os
import signal
import subprocess
import time

from .state import ASSETS_DIR

BIN = "linux-wallpaperengine"


# --------------------------------------------------------------------------- #
# descubrimiento de procesos
# --------------------------------------------------------------------------- #
def _cmdline(pid):
    try:
        with open("/proc/{}/cmdline".format(pid), "rb") as f:
            return f.read().split(b"\0")
    except OSError:
        return []


def processes():
    """{nombre_monitor: pid} de las instancias vivas."""
    found = {}
    for entry in os.listdir("/proc"):
        if not entry.isdigit():
            continue
        parts = _cmdline(entry)
        if not parts or BIN not in os.path.basename(parts[0].decode(errors="ignore")):
            continue
        args = [p.decode(errors="ignore") for p in parts if p]
        screen = None
        for i, a in enumerate(args):
            if a == "--screen-root" and i + 1 < len(args):
                screen = args[i + 1]
                break
        found[screen or "?"] = int(entry)
    return found


def proc_state(pid):
    """'R'/'S' corriendo, 'T' parado, None si ya no existe."""
    try:
        with open("/proc/{}/stat".format(pid)) as f:
            data = f.read()
        return data[data.rindex(")") + 2]
    except (OSError, ValueError):
        return None


def is_stopped(pid):
    return proc_state(pid) == "T"


def alive(pid):
    return proc_state(pid) is not None


# --------------------------------------------------------------------------- #
# pausa / reanudacion
# --------------------------------------------------------------------------- #
def pause(pid):
    """SIGSTOP: el proceso deja de consumir CPU y de dibujar en la GPU."""
    if alive(pid) and not is_stopped(pid):
        try:
            os.kill(pid, signal.SIGSTOP)
            return True
        except OSError:
            pass
    return False


def resume(pid):
    if alive(pid) and is_stopped(pid):
        try:
            os.kill(pid, signal.SIGCONT)
            return True
        except OSError:
            pass
    return False


def resume_all():
    for pid in processes().values():
        resume(pid)


# --------------------------------------------------------------------------- #
# arranque / parada
# --------------------------------------------------------------------------- #
def build_cmd(screen, path, volume, fps):
    cmd = [
        BIN,
        "--screen-root", screen,
        "--fps", str(fps),
        "--volume", str(volume),
        "--clamped",
        "--scaling", "fill",
        "--assets-dir", ASSETS_DIR,
        "--no-audio-processing",
        path,
    ]
    if volume == 0:
        cmd.append("--silent")
    return cmd


def launch(screen, path, volume, fps):
    try:
        subprocess.Popen(
            build_cmd(screen, path, volume, fps),
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
        return True
    except (OSError, FileNotFoundError):
        return False


def stop_all(timeout=1.5):
    pids = list(processes().values())
    for pid in pids:
        # Un proceso parado ignora SIGTERM hasta reanudarse
        resume(pid)
        try:
            os.kill(pid, signal.SIGTERM)
        except OSError:
            pass
    deadline = time.time() + timeout
    while time.time() < deadline and any(alive(p) for p in pids):
        time.sleep(0.1)
    for pid in pids:
        if alive(pid):
            try:
                os.kill(pid, signal.SIGKILL)
            except OSError:
                pass
