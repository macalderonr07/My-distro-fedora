#!/usr/bin/env python3
"""Menú contextual discreto estilo click-derecho (GTK3).

Disparadores en hyprland.conf:
  - click derecho (mouse:273)
  - tecla Menú del teclado (MENU)
  - SUPER+SHIFT+O

Comportamiento:
  - Se abre en la posición del cursor, con aspecto nativo (pequeño).
  - Se cierra al pulsar fuera del menú, con Esc o al elegir una opción.
  - Las opciones de edición (copiar/cortar/...) envían las teclas con
    `hyprctl dispatch sendshortcut` a la ventana que estaba activa al
    abrirse el menú (dirección capturada al inicio, no "active" al final,
    para que una roba de foco no desvíe la acción).
  - "Transparencia…" despliega una barra con un deslizador que aplica el
    nivel a la ventana en vivo mientras se arrastra; se cierra igual
    (clic fuera / Esc) y deja el valor aplicado.

En Wayland un popup de GTK necesita una ventana padre: se crea una
ventana invisible de 1×1 con gtk-layer-shell anclada en el cursor, y el
menú se abre como popup encima.
"""
from __future__ import annotations

import json
import re
import shutil
import subprocess
import sys
import time

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("GtkLayerShell", "0.1")
from gi.repository import Gdk, GLib, Gtk  # noqa: E402
from gi.repository import GtkLayerShell  # noqa: E402

CLAUDE_SEL = "/home/p1chul1n0/.local/bin/claude-selection.sh"

# Rango del deslizador de transparencia
OP_MIN, OP_MAX = 0.20, 1.00
OP_MARKS = (0.55, 0.70, 0.85)  # niveles del ciclo de SUPER+CTRL+O

# (etiqueta, tipo, carga) — None = separador
ITEMS = [
    ("Copiar", "key", "CTRL, c"),
    ("Cortar", "key", "CTRL, x"),
    ("Pegar", "key", "CTRL, v"),
    ("Seleccionar todo", "key", "CTRL, a"),
    ("Deshacer", "key", "CTRL, z"),
    None,
    ("Enviar selección a Claude", "exec", [CLAUDE_SEL]),
    ("Transparencia…", "opacity", None),
    None,
    ("Capturar área de pantalla", "capture", None),
    ("Terminal", "exec", ["foot"]),
]

# Tamaño estimado del menú para no salirse del monitor
MENU_W, MENU_H = 320, 260


def notify(msg: str) -> None:
    if shutil.which("notify-send"):
        subprocess.Popen(
            ["notify-send", "-t", "3000", "Menú", msg],
            start_new_session=True,
        )


def hyprctl_json(*args: str) -> object:
    out = subprocess.run(
        ["hyprctl", *args, "-j"],
        capture_output=True, text=True, timeout=3, check=True,
    ).stdout
    return json.loads(out)


def active_address() -> str | None:
    """Dirección de la ventana activa al abrir el menú (None si no hay)."""
    try:
        win = hyprctl_json("activewindow")
        return win.get("address") or None
    except Exception:
        return None


def cursor_pos() -> tuple[int, int]:
    try:
        out = subprocess.run(
            ["hyprctl", "cursorpos"],
            capture_output=True, text=True, timeout=3, check=True,
        ).stdout
        xs, ys = (int(v) for v in out.replace(" ", "").split(","))
        return xs, ys
    except Exception:
        return 0, 0


def monitor_at(xs: int, ys: int) -> dict | None:
    """Monitor que contiene el punto (xs, ys); si no, el enfocado."""
    try:
        mons = hyprctl_json("monitors")
    except Exception:
        return None
    if not isinstance(mons, list) or not mons:
        return None
    for m in mons:
        if m["x"] <= xs < m["x"] + m["width"] and m["y"] <= ys < m["y"] + m["height"]:
            return m
    for m in mons:
        if m.get("focused"):
            return m
    return mons[0]


def make_parent(xs: int, ys: int) -> Gtk.Window | None:
    """Ventana padre invisible (1×1, transparente) en la posición del cursor."""
    win = None
    try:
        win = Gtk.Window(type=Gtk.WindowType.TOPLEVEL)
        win.set_decorated(False)
        win.set_app_paintable(True)
        rgba = Gdk.Screen.get_default().get_rgba_visual()
        if rgba is not None:
            win.set_visual(rgba)
        win.set_size_request(1, 1)

        def _draw(_w, cr):
            cr.set_source_rgba(0, 0, 0, 0)
            cr.paint()
            return False

        win.connect("draw", _draw)

        GtkLayerShell.init_for_window(win)
        GtkLayerShell.set_layer(win, GtkLayerShell.Layer.OVERLAY)
        GtkLayerShell.set_keyboard_mode(win, GtkLayerShell.KeyboardMode.NONE)
        GtkLayerShell.set_namespace(win, "hypr-context-menu")
        GtkLayerShell.set_anchor(win, GtkLayerShell.Edge.TOP, True)
        GtkLayerShell.set_anchor(win, GtkLayerShell.Edge.LEFT, True)

        # Márgenes relativos al output que contiene el cursor
        mon = monitor_at(xs, ys)
        if mon:
            GtkLayerShell.set_margin(win, GtkLayerShell.Edge.LEFT, xs - mon["x"])
            GtkLayerShell.set_margin(win, GtkLayerShell.Edge.TOP, ys - mon["y"])
        else:
            GtkLayerShell.set_margin(win, GtkLayerShell.Edge.LEFT, xs)
            GtkLayerShell.set_margin(win, GtkLayerShell.Edge.TOP, ys)

        win.show_all()
        return win
    except Exception:
        if win is not None:
            try:
                win.destroy()
            except Exception:
                pass
        return None


def popup_at_cursor(menu: Gtk.Menu, parent: Gtk.Window | None) -> None:
    """Abre el menú en la posición del cursor (padre en el cursor)."""
    rect = Gdk.Rectangle()
    rect.x, rect.y, rect.width, rect.height = 0, 0, 1, 1

    if parent is not None:
        # Ancla según cercanía al borde para que no se salga del monitor
        try:
            xs, ys = cursor_pos()
            mon = monitor_at(xs, ys)
        except Exception:
            mon = None
        if mon:
            near_right = (mon["x"] + mon["width"] - xs) < MENU_W
            near_bottom = (mon["y"] + mon["height"] - ys) < MENU_H
        else:
            near_right = near_bottom = False

        if near_right and near_bottom:
            ga = Gdk.Gravity.SOUTH_EAST
        elif near_right:
            ga = Gdk.Gravity.NORTH_EAST
        elif near_bottom:
            ga = Gdk.Gravity.SOUTH_WEST
        else:
            ga = Gdk.Gravity.NORTH_WEST

        try:
            menu.popup_at_rect(
                parent.get_window(), rect, ga, ga, None,
            )
            return
        except Exception:
            pass

    # Últimos recursos (probablemente no funcionan en Wayland)
    try:
        menu.popup_at_pointer(None)
    except Exception:
        menu.popup(None, None, None, None, 0, Gtk.get_current_event_time())


def run_menu(menu: Gtk.Menu) -> None:
    """Abre el menú en el cursor y bloquea hasta que se cierre.

    Cierra con clic fuera, Esc (deactivate) o a los 30 s por seguridad.
    Crea y destruye la ventana padre layer-shell alrededor del bucle.
    """
    menu.connect("deactivate", lambda _m: Gtk.main_quit())
    menu.show_all()

    parent = None
    safety = None
    try:
        xs, ys = cursor_pos()
        parent = make_parent(xs, ys)

        # Esperar a que el padre esté mapeado por el compositor
        GLib.timeout_add(60, _popup_now, menu, parent)
        # Seguro: si el menú no llega a abrirse, salir en vez de colgar
        GLib.timeout_add(700, _abort_if_unmapped, menu)
        # Seguro: si no se cierra solo, ciérralo a los 30 s
        safety = GLib.timeout_add_seconds(30, _safety_destroy, menu)

        Gtk.main()
    finally:
        if safety is not None:
            try:
                GLib.source_remove(safety)
            except Exception:
                pass
        if parent is not None:
            try:
                parent.destroy()
            except Exception:
                pass


def _popup_now(menu: Gtk.Menu, parent: Gtk.Window | None) -> bool:
    popup_at_cursor(menu, parent)
    return False  # no repetir


def _abort_if_unmapped(menu: Gtk.Menu) -> bool:
    if not menu.get_mapped():
        Gtk.main_quit()
    return False  # no repetir


def _safety_destroy(menu: Gtk.Menu) -> bool:
    try:
        menu.destroy()
    except Exception:
        pass
    return False  # no repetir


# ---------------------------------------------------------------------------
# Acciones
# ---------------------------------------------------------------------------

def _lua_window(addr: str | None) -> str:
    """Expresión Lua que devuelve el objeto HL.Window de la dirección dada.

    En Hyprland >= 0.57 (configProvider=lua) los dispatchers de `hyprctl`
    reciben Lua, y `send_shortcut`/`set_prop` necesitan un objeto ventana,
    no un string `address:…`.
    """
    if not addr:
        return "hl.get_active_window()"
    safe = re.sub(r"[^0-9a-fA-Fx]", "", addr)
    return (
        "(function() for _,w in ipairs(hl.get_windows()) do "
        f"if w.address=='{safe}' then return w end end end)()"
    )


def do_keys(combo: str, addr: str | None) -> None:
    # Espera a que el popup suelte el foco y la ventana original lo recupere
    time.sleep(0.15)
    mods, _, key = combo.partition(",")
    mods = mods.strip() or "NONE"
    key = key.strip()
    if not key:
        notify("No se pudieron enviar las teclas")
        return
    expr = (
        "hl.dsp.send_shortcut({ "
        f"mods='{mods}', key='{key}', window={_lua_window(addr)} "
        "})"
    )
    try:
        r = subprocess.run(
            ["hyprctl", "dispatch", expr],
            capture_output=True, text=True, timeout=5,
        )
    except Exception:
        notify("No se pudieron enviar las teclas")
        return
    out = (r.stdout + r.stderr).strip()
    if r.returncode != 0 or "error" in out.lower():
        notify("No se pudieron enviar las teclas")


def do_capture() -> None:
    if not (shutil.which("grim") and shutil.which("slurp")):
        notify("Faltan grim/slurp para la captura")
        return
    subprocess.Popen(
        [
            "sh",
            "-c",
            'img="$(slurp)" && grim -g "$img" - | wl-copy '
            '&& notify-send -t 3000 "Menú" "Captura copiada al portapapeles" '
            '|| notify-send -t 3000 "Menú" "Captura cancelada"',
        ],
        start_new_session=True,
    )


def target_of(addr: str | None) -> str:
    return f"address:{addr}" if addr else "active"


def get_opacity(addr: str | None) -> float:
    """Opacidad actual de la ventana (0.2–1.0); 1.0 si no se puede leer."""
    try:
        r = subprocess.run(
            ["hyprctl", "getprop", target_of(addr), "opacity"],
            capture_output=True, text=True, timeout=3,
        )
        if r.returncode != 0:
            return 1.0
        m = re.search(r"[-+]?\d*\.?\d+", r.stdout)
        v = float(m.group()) if m else 1.0
        return min(max(v, OP_MIN), OP_MAX)
    except Exception:
        return 1.0


def apply_opacity(addr: str | None, value: float) -> None:
    # opacity = estado activo; opacity_inactive = inactivo (si no se fija,
    # la ventana se vuelve opaca al perder el foco / mover el ratón);
    # opacity_fullscreen para que también aplique en pantalla completa
    win = _lua_window(addr)
    for prop in ("opacity", "opacity_inactive", "opacity_fullscreen"):
        expr = (
            "hl.dsp.window.set_prop({ "
            f"prop='{prop}', value={value:.3f}, window={win} "
            "})"
        )
        try:
            subprocess.run(
                ["hyprctl", "dispatch", expr],
                capture_output=True, timeout=2,
            )
        except Exception:
            pass


def open_opacity_bar(addr: str | None) -> None:
    """Barra con deslizador dentro de un menú emergente en el cursor.

    El ítem del deslizador NO es activable (set_activatable(False)): así,
    hacer clic o arrastrar sobre el deslizador no cierra el menú; este se
    cierra al pulsar fuera, con Esc o a los 30 s (cierre nativo del
    popup). Aplica la opacidad en vivo (activo + inactivo + fullscreen).
    """
    cur = get_opacity(addr)
    state: dict = {"pending": None, "armed": False}

    def flush() -> None:
        if state["pending"] is not None:
            apply_opacity(addr, state["pending"])
            state["pending"] = None

    def schedule(value: float) -> None:
        # Aplica como máximo cada 40 ms con el último valor (sin inundar
        # hyprctl mientras se arrastra y garantizando el valor final)
        state["pending"] = value
        if state["armed"]:
            return
        state["armed"] = True

        def _flush():
            state["armed"] = False
            flush()
            return False  # no repetir

        GLib.timeout_add(40, _flush)

    menu = Gtk.Menu()
    item = Gtk.MenuItem()
    # Clave: sin activable, clicar/arrastrar el deslizador no cierra el menú
    item.set_activatable(False)
    box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
    label = Gtk.Label(label="Opacidad")

    adj = Gtk.Adjustment(
        value=cur, lower=OP_MIN, upper=OP_MAX,
        step_increment=0.05, page_increment=0.10,
    )
    scale = Gtk.Scale(orientation=Gtk.Orientation.HORIZONTAL, adjustment=adj)
    scale.set_size_request(240, -1)
    scale.set_draw_value(True)
    scale.set_value_pos(Gtk.PositionType.RIGHT)
    scale.set_digits(0)
    scale.set_has_origin(True)
    scale.connect("format-value", lambda _s, v: f"{round(v * 100):d}%")
    for mk in OP_MARKS:
        scale.add_mark(mk, Gtk.PositionType.BOTTOM, None)
    scale.connect("value-changed", lambda s: schedule(s.get_value()))

    box.pack_start(label, False, False, 4)
    box.pack_start(scale, True, True, 4)
    item.add(box)
    menu.append(item)

    # Al cerrar (clic fuera / Esc): aplicar el último valor pendiente
    menu.connect("deactivate", lambda _m: flush())

    # Normaliza al abrir: fija también inactivo/fullscreen al valor actual
    # (ventanas configuradas antes del fix quedan consistentes)
    apply_opacity(addr, cur)

    run_menu(menu)
    flush()  # por si quedó algo pendiente tras el bucle


def main() -> int:
    # Barra directa (para pruebas): context-menu.py --opacity
    if "--opacity" in sys.argv:
        if not _init_gtk():
            return 1
        open_opacity_bar(active_address())
        return 0

    if not _init_gtk():
        return 1

    addr = active_address()
    chosen: list = []

    menu = Gtk.Menu()
    for it in ITEMS:
        if it is None:
            menu.append(Gtk.SeparatorMenuItem())
            continue
        label, kind, payload = it
        item = Gtk.MenuItem(label=label)
        item.connect(
            "activate",
            lambda _w, sel=(label, kind, payload): chosen.append(sel),
        )
        menu.append(item)

    run_menu(menu)

    if not chosen:
        return 0

    _label, kind, payload = chosen[0]
    if kind == "key":
        do_keys(payload, addr)
    elif kind == "opacity":
        open_opacity_bar(addr)
    elif kind == "exec":
        if shutil.which(payload[0]):
            subprocess.Popen(payload, start_new_session=True)
        else:
            notify(f"No se encontró {payload[0]}")
    elif kind == "capture":
        do_capture()
    return 0


def _init_gtk() -> bool:
    try:
        res = Gtk.init_check([])
    except TypeError:
        res = Gtk.init_check(None)
    if isinstance(res, tuple):
        res = res[0]
    if not res:
        print("No se pudo inicializar GTK (¿WAYLAND_DISPLAY?)", file=sys.stderr)
        return False
    return True


if __name__ == "__main__":
    sys.exit(main())
