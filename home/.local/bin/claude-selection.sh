#!/usr/bin/env bash
# Envía el texto seleccionado (selección primaria) a Claude Code.
# Atajos: CONTROL + clic derecho  |  SUPER + SHIFT + A
set -euo pipefail

CLAUDE_BIN="$HOME/.local/bin/claude"
MAX_CHARS=12000
SELF="$(readlink -f "$0")"

notify() { command -v notify-send >/dev/null 2>&1 && notify-send -t 3000 "Claude" "$1" || true; }

# --- Modo interno: corre DENTRO de la terminal ---
if [ "${1:-}" = "--run" ]; then
    f="$2"
    trap 'rm -f "$f"' EXIT
    if ! "$CLAUDE_BIN" --print <"$f"; then
        echo
        echo "Error al ejecutar claude. Verifica: claude --help (¿auth/flags?)"
    fi
    echo
    printf 'Pulsa Enter para cerrar...'
    read -r || true
    exit 0
fi

[ -x "$CLAUDE_BIN" ] || { notify "No se encontró $CLAUDE_BIN"; exit 1; }
command -v wl-paste >/dev/null 2>&1 || { notify "wl-paste no instalado"; exit 1; }

# Selección primaria (texto resaltado); si está vacía, portapapeles normal
selection="$(wl-paste --primary --type text --no-newline 2>/dev/null || true)"
if [ -z "${selection//[[:space:]]/}" ]; then
    selection="$(wl-paste --type text --no-newline 2>/dev/null || true)"
fi
[ -n "${selection//[[:space:]]/}" ] || { notify "No hay texto seleccionado"; exit 0; }

# Límite defensivo para no enviar prompts gigantes
selection="${selection:0:$MAX_CHARS}"

# El texto viaja por temporal (permisos 600), nunca por argv → no aparece en ps
tmp="$(umask 077; mktemp)"
trap 'rm -f "$tmp"' EXIT
printf '%s' "$selection" >"$tmp"

if command -v kitty >/dev/null 2>&1; then
    kitty --title "Claude · selección" -e "$SELF" --run "$tmp" || exit 1
elif command -v foot >/dev/null 2>&1; then
    foot --title="Claude · selección" -e "$SELF" --run "$tmp" || exit 1
else
    bash "$SELF" --run "$tmp" || exit 1
fi
