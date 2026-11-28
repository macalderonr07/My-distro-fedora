"""Punto de entrada unico: `python3 -m wallpaper_app <subcomando>`.

Los submodulos pesados (PyQt6) se importan solo cuando hacen falta, para que
`restore` y `daemon` arranquen sin cargar Qt.
"""

import sys

USAGE = """uso: wallpaper-app <subcomando> [args]

  gui                        interfaz para elegir el fondo
  restore                    restaura el ultimo fondo y su paleta (arranque)
  daemon                     ahorro de recursos + arreglo de ventanas (hotplug)
  colors [IMG] [--force-restart]
                             reaplica la paleta del fondo actual o de IMG
  monitors                   recoloca las ventanas descolocadas, una vez
  status                     que ve el daemon ahora mismo (diagnostico)
"""


def main(argv=None):
    argv = list(sys.argv[1:] if argv is None else argv)
    if not argv or argv[0] in ("-h", "--help", "help"):
        print(USAGE)
        return 0

    cmd, rest = argv[0], argv[1:]

    if cmd == "gui":
        from .gui import main as run
    elif cmd == "restore":
        from .restore import main as run
    elif cmd == "daemon":
        from .daemon import main as run
    elif cmd == "colors":
        from .colors import main as run
    elif cmd == "monitors":
        from .monitors import main as run
    elif cmd == "status":
        from .daemon import status as run
    else:
        print(USAGE)
        return 2

    return run(rest)


if __name__ == "__main__":
    sys.exit(main())
