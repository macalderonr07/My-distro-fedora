#!/usr/bin/env bash
# Deja en ~/.local/bin lanzadores finos que apuntan a este proyecto.
# Se sobrescriben en sitio (no se borra nada), asi que es idempotente.
set -euo pipefail

PROJECT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="$HOME/.local/bin"
mkdir -p "$BIN"

make_launcher() {
    local name="$1" sub="$2"
    cat > "$BIN/$name" <<LAUNCHER
#!/usr/bin/env python3
# Lanzador generado por install.sh -> $PROJECT
import os, sys
sys.path.insert(0, "$PROJECT")
os.environ["PATH"] = os.path.expanduser("~/.local/bin") + os.pathsep + os.environ.get("PATH", "")
from wallpaper_app.__main__ import main
sys.exit(main(["$sub"] + sys.argv[1:]))
LAUNCHER
    chmod +x "$BIN/$name"
    echo "  $BIN/$name -> $sub"
}

echo "Instalando lanzadores:"
make_launcher wallpaper-app.py      gui
make_launcher wallpaper-restore.py  restore
make_launcher wallpaper-daemon.py   daemon
make_launcher wallpaper_colors.py   colors
make_launcher hypr-monitor-fix.py   monitors

APPS_DIR="$HOME/.local/share/applications"
mkdir -p "$APPS_DIR"
cat > "$APPS_DIR/wallpaper-app.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Wallpaper Engine Caelestia
Comment=Elegir y aplicar fondos animados de Wallpaper Engine
Exec=$BIN/wallpaper-app.py
Icon=preferences-desktop-wallpaper
Categories=Utility;
Terminal=false
StartupNotify=true
DESKTOP
echo "  $APPS_DIR/wallpaper-app.desktop -> gui (buscador/launcher de apps)"

echo "Listo. Recuerda: hyprctl reload"
