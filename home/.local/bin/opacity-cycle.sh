#!/usr/bin/env bash
# Cicla la opacidad de la ventana activa: 1.0 → 0.85 → 0.7 → 0.55 → 1.0
# Atajo: SUPER + CTRL + O
set -euo pipefail

STEPS=(1.0 0.85 0.7 0.55)

notify() { command -v notify-send >/dev/null 2>&1 && notify-send -t 800 "Transparencia" "$1" || true; }

# Leer opacidad actual (nombres según versión: opacity ≥0.54 / alpha anterior)
cur="$(hyprctl getprop active opacity 2>/dev/null || hyprctl getprop active alpha 2>/dev/null || echo "")"
cur_num="$(printf '%s' "$cur" | grep -oE '[0-9]+(\.[0-9]+)?' | tail -n1 || true)"

next="0.85"
if [ -n "$cur_num" ]; then
    found=""
    for s in "${STEPS[@]}"; do
        if awk -v c="$cur_num" -v s="$s" 'BEGIN { exit !((s + 0) < (c + 0) - 0.001) }'; then
            found="$s"
            break
        fi
    done
    next="${found:-1.0}"
fi

# Validación estricta: nunca dejar la ventana invisible
case "$next" in
    1.0|0.85|0.7|0.55) ;;
    *) next="1.0" ;;
esac

# Fija el valor ACTIVO y el INACTIVO: si solo se fija el activo, la ventana
# se vuelve opaca de nuevo al perder el foco (el ratón se va a otra ventana).
# Hyprland >= 0.57 (configProvider=lua): los dispatchers reciben Lua y
# setprop necesita un objeto ventana, no la sintaxis antigua "active opacity".
lua_set() {
    local prop="$1" val="$2" out
    out="$(hyprctl dispatch \
        "hl.dsp.window.set_prop({ prop='$prop', value=$val, window=hl.get_active_window() })" \
        2>&1)" || return 1
    ! printf '%s' "$out" | grep -qi 'error'
}

if lua_set opacity "$next"; then
    lua_set opacity_inactive "$next" || true
    lua_set opacity_fullscreen "$next" || true
else
    notify "setprop no soportado en esta versión de Hyprland"
    exit 1
fi

notify "Opacidad: $next"
