#!/bin/bash
# rightclick.sh — abre el menú contextual universal en el cursor.
#
# Hyprland intercepta el clic derecho con `bind = , mouse:273` para que el
# menú funcione en CUALQUIER aplicación (muchas no traen menú nativo: foot,
# apps Electron fuera de campos de texto, etc.). Si el menú ya está abierto,
# este clic lo cierra (toggle); también se cierra con Esc o clic fuera.
set -u

MENU="$HOME/.local/bin/context-menu.py"
MENU_PAT="python3? .*/context-menu\\.py"

if pgrep -f "$MENU_PAT" >/dev/null 2>&1; then
    pkill -f "$MENU_PAT" 2>/dev/null || true
    exit 0
fi

exec "$MENU"
