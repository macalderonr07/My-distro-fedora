"""Daemon unico: ahorro de recursos + arreglo de ventanas en hotplug.

Un solo proceso escuchando el socket2 de Hyprland en vez de dos daemons.
Bloqueado en select(), su consumo en reposo es cero.

Que hace
--------
1. AHORRO. `linux-wallpaperengine` renderiza a 60 FPS aunque no se vea nada.
   Cuando las ventanas tapan un monitor por completo (o hay algo a pantalla
   completa), le mandamos SIGSTOP al proceso de ESE monitor; al destaparse,
   SIGCONT. El proceso parado no consume CPU ni GPU.
2. BATERIA. Al desenchufar, relanza el fondo a menos FPS (config
   `batteryFps`, 0 = pausar del todo). Al enchufar, vuelve a los originales.
3. HOTPLUG. Al anadir/quitar un monitor, recoloca las ventanas flotantes que
   se hayan quedado fuera de pantalla.

Siempre reanuda los procesos al salir: dejarlos en SIGSTOP seria dejar el
escritorio congelado.
"""

import atexit
import select
import signal
import socket
import sys
import time

from . import engine, hypr, monitors, power
from .geometry import clip, union_area
from .log import make_logger
from .state import load_config, load_state

log = make_logger("daemon")

WINDOW_EVENTS = {
    "openwindow", "closewindow", "movewindow", "movewindowv2",
    "changefloatingmode", "fullscreen", "workspace", "workspacev2",
    "focusedmon", "focusedmonv2", "activewindow", "activewindowv2",
    "activespecial", "activespecialv2",
}
MONITOR_EVENTS = {
    "monitoradded", "monitoraddedv2", "monitorremoved", "monitorremovedv2",
}


def visible_rects_by_monitor():
    """{nombre_monitor: (rect_monitor, [rects de ventanas visibles])}"""
    mons = hypr.monitors()
    if not mons:
        return {}

    cfg = load_config()
    slack = cfg["gapSlack"]

    wanted = {}
    for m in mons:
        scale = m.get("scale") or 1
        x, y = int(m["x"]), int(m["y"])
        w, h = int(m["width"] / scale), int(m["height"] / scale)
        # `reserved` = [arriba, abajo, izquierda, derecha] que se come la barra.
        # Ese trozo ya lo tapa la propia barra de Caelestia, no cuenta como
        # fondo visible, asi que medimos solo sobre el area util.
        res = m.get("reserved") or [0, 0, 0, 0]
        top, bottom, left, right = (int(v) for v in (res + [0, 0, 0, 0])[:4])
        rect = (x + left, y + top, max(1, w - left - right), max(1, h - top - bottom))
        ws = set()
        active = m.get("activeWorkspace") or {}
        if "id" in active:
            ws.add(active["id"])
        special = m.get("specialWorkspace") or {}
        if special.get("id"):
            ws.add(special["id"])
        wanted[m["name"]] = {"rect": rect, "ws": ws, "wins": [], "full": False}

    by_id = {m["id"]: m["name"] for m in mons}

    for c in hypr.clients():
        if not c.get("mapped") or c.get("hidden"):
            continue
        name = by_id.get(c.get("monitor"))
        entry = wanted.get(name)
        if not entry:
            continue
        wsid = (c.get("workspace") or {}).get("id")
        if wsid not in entry["ws"]:
            continue
        if int(c.get("fullscreen") or 0) >= 1:
            entry["full"] = True
        x, y = c["at"]
        w, h = c["size"]
        # Los gaps de Hyprland dejan tiras de fondo de unos pocos px entre
        # ventanas y contra el borde. Sin este margen, una ventana maximizada
        # solo cubre ~94 % y nunca se llegaria al umbral.
        entry["wins"].append(
            (x - slack, y - slack, w + 2 * slack, h + 2 * slack)
        )

    return wanted


def coverage(entry):
    """Fraccion del area util del monitor tapada por ventanas visibles."""
    rect = entry["rect"]
    area = rect[2] * rect[3]
    if area <= 0:
        return 0.0
    clipped = [clip(w, rect) for w in entry["wins"]]
    return union_area(clipped) / area


def should_pause(entry, cfg):
    if cfg["pauseOnFullscreen"] and entry["full"]:
        return True
    if not cfg["pauseWhenCovered"]:
        return False
    return coverage(entry) >= cfg["coverageThreshold"]


def status(argv=None):
    """Diagnostico: que ve el daemon ahora mismo."""
    cfg = load_config()
    procs = engine.processes()
    print("procesos linux-wallpaperengine:", procs or "(ninguno)")
    for name, pid in procs.items():
        st = engine.proc_state(pid)
        print("  {}: pid {} estado {} {}".format(
            name, pid, st, "<- PARADO" if st == "T" else ""))
    print("umbral de tapado: {:.0%} | margen de gaps: {} px".format(
        cfg["coverageThreshold"], cfg["gapSlack"]))
    for name, entry in visible_rects_by_monitor().items():
        print("  {}: area util {}x{} | ventanas {} | tapado {:.1%}{}".format(
            name, entry["rect"][2], entry["rect"][3], len(entry["wins"]),
            coverage(entry), " | PANTALLA COMPLETA" if entry["full"] else ""))
        print("    -> deberia estar", "PAUSADO" if should_pause(entry, cfg) else "corriendo")
    print("bateria:", power.on_battery())
    return 0


class Daemon:
    def __init__(self):
        self.cfg = load_config()
        self.battery = None
        self.last_power_check = 0.0
        self.paused = {}

    # ------------------------------------------------------------------ #
    def update_windows(self):
        procs = engine.processes()
        if not procs:
            return
        for name, entry in visible_rects_by_monitor().items():
            pid = procs.get(name)
            if pid is None:
                continue
            want = should_pause(entry, self.cfg)
            if want and engine.pause(pid):
                log("pausado {} (pid {})".format(name, pid))
            elif not want and engine.resume(pid):
                log("reanudado {} (pid {})".format(name, pid))

    # ------------------------------------------------------------------ #
    def update_power(self):
        if not self.cfg["lowerFpsOnBattery"]:
            return
        now = time.time()
        if now - self.last_power_check < self.cfg["powerPollSeconds"]:
            return
        self.last_power_check = now

        state = power.on_battery()
        if state is None or state == self.battery:
            return
        first = self.battery is None
        self.battery = state
        if first:
            return  # arranque: respetamos lo que ya hubiera

        st = load_state()
        path = st.get("path")
        if not path:
            return
        base_fps = st.get("fps", 60)
        fps = self.cfg["batteryFps"] if state else base_fps

        if state and fps <= 0:
            log("con bateria: pausando el fondo")
            for pid in engine.processes().values():
                engine.pause(pid)
            return

        log("cambio de alimentacion ->", "bateria" if state else "red", "| fps:", fps)
        vol = st.get("vol", 100)
        screen = st.get("screen", "eDP-1")
        screens = hypr.monitor_names() if screen == "Todas las pantallas" else [screen]
        engine.stop_all()
        for i, mon in enumerate(screens):
            engine.launch(mon, path, vol if i == 0 else 0, fps)

    # ------------------------------------------------------------------ #
    def run(self):
        path = hypr.socket_path(".socket2.sock")
        if not path:
            log("no encuentro el socket2 de Hyprland; no hay nada que escuchar")
            return 1

        sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        sock.connect(path)
        log("escuchando", path)

        atexit.register(engine.resume_all)
        for sig in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
            signal.signal(sig, lambda *_: sys.exit(0))

        debounce = self.cfg["debounceMs"] / 1000.0
        buf = b""
        pending_windows = False
        pending_monitors = False
        deadline = None

        self.update_windows()

        while True:
            timeout = self.cfg["powerPollSeconds"]
            if deadline is not None:
                timeout = max(0.0, min(timeout, deadline - time.time()))

            ready, _, _ = select.select([sock], [], [], timeout)

            if ready:
                data = sock.recv(8192)
                if not data:
                    log("Hyprland cerro el socket, saliendo")
                    return 0
                buf += data
                while b"\n" in buf:
                    line, buf = buf.split(b"\n", 1)
                    name = line.decode(errors="ignore").split(">>", 1)[0]
                    if name in MONITOR_EVENTS:
                        pending_monitors = True
                        pending_windows = True
                    elif name in WINDOW_EVENTS:
                        pending_windows = True
                if pending_windows or pending_monitors:
                    deadline = time.time() + (
                        1.2 if pending_monitors else debounce
                    )

            if deadline is not None and time.time() >= deadline:
                deadline = None
                if pending_monitors:
                    pending_monitors = False
                    log("hotplug: ventanas arregladas ->", monitors.fix_once())
                if pending_windows:
                    pending_windows = False
                    self.update_windows()

            self.update_power()


def main(argv=None):
    return Daemon().run()
