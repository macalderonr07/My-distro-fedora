"""Recoloca ventanas que quedan mal tras conectar/desconectar un monitor.

Al enchufar un monitor en caliente, Hyprland le asigna el primer workspace
libre y las ventanas que estaban ahi se mudan a una pantalla de otra
resolucion: las flotantes conservan coordenadas viejas (acaban fuera de
pantalla) y a veces con tamanos imposibles. Las tiladas las recoloca Hyprland
solo; estas son las otras.

NOTA: aqui NO se llama a `forcerendererreload`. Reinicia el renderer y con el
las capas layer-shell de Quickshell, que es donde vive la barra de Caelestia:
la dejaba tonta (dejaba de seguir los colores).
"""

from . import hypr
from .log import make_logger

log = make_logger("monitors")

MARGIN = 0.92  # tamano maximo de una flotante respecto a su monitor


def monitor_rects():
    """{id: (x, y, ancho_logico, alto_logico)}"""
    out = {}
    for m in hypr.monitors():
        scale = m.get("scale") or 1
        out[m["id"]] = (
            int(m["x"]),
            int(m["y"]),
            int(m["width"] / scale),
            int(m["height"] / scale),
        )
    return out


def fix_once(verbose=True):
    rects = monitor_rects()
    if not rects:
        return 0

    cmds = []
    fixed = 0

    for c in hypr.clients():
        if not c.get("mapped") or c.get("hidden") or not c.get("floating"):
            continue

        rect = rects.get(c.get("monitor")) or next(iter(rects.values()))
        mx, my, mw, mh = rect
        x, y = c["at"]
        w, h = c["size"]

        new_w = min(w, int(mw * MARGIN))
        new_h = min(h, int(mh * MARGIN))
        new_x = max(mx, min(x, mx + mw - new_w))
        new_y = max(my, min(y, my + mh - new_h))

        if (new_w, new_h) == (w, h) and (new_x, new_y) == (x, y):
            continue

        addr = c["address"]
        if (new_w, new_h) != (w, h):
            cmds.append(
                "resizewindowpixel exact {} {},address:{}".format(new_w, new_h, addr)
            )
        cmds.append(
            "movewindowpixel exact {} {},address:{}".format(new_x, new_y, addr)
        )
        fixed += 1
        if verbose:
            log(
                "recolocada {}: {}x{}+{}+{} -> {}x{}+{}+{}".format(
                    c.get("class") or addr, w, h, x, y, new_w, new_h, new_x, new_y
                )
            )

    hypr.dispatch(*cmds)
    return fixed


def main(argv=None):
    n = fix_once()
    log("ventanas arregladas:", n)
    return 0
