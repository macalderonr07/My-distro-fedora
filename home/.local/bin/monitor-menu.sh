#!/usr/bin/env bash
# monitor-menu.sh — Configurador de monitores para Caelestia/Hyprland (Lua).
#
# Caelestia no trae una UI de pantallas. Este menú usa fuzzel para elegir
# monitor y acción, escribe ~/.config/caelestia/monitors.lua (validado con
# luac) y recarga Hyprland. hypr-user.lua carga ese archivo si existe.
#
# Uso:
#   monitor-menu.sh            # menú interactivo
#   monitor-menu.sh --list     # lista monitores actuales
#   monitor-menu.sh --print    # imprime el Lua que se generaría (no aplica)
set -euo pipefail

CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/caelestia"
OUT="$CONFIG_DIR/monitors.lua"

die() { printf 'monitor-menu: %s\n' "$*" >&2; exit 1; }

usage() {
    cat <<'EOF'
Uso: monitor-menu.sh [--list|--print|--help]

  (sin opciones)  menú interactivo con fuzzel
  --list          lista los monitores conectados
  --print         imprime el Lua generado sin aplicarlo
  --apply         genera y aplica el estado actual (prueba/recarga)
  --help          muestra esta ayuda

Requiere: hyprctl, jq, fuzzel, luac.
EOF
}

for cmd in hyprctl jq fuzzel luac; do
    command -v "$cmd" >/dev/null 2>&1 || die "falta el comando '$cmd'"
done

[[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] || die "no parece haber una sesión de Hyprland activa"

json=$(hyprctl monitors all -j) || die "no se pudo consultar hyprctl"
count=$(jq 'length' <<<"$json")
(( count > 0 )) || die "no hay monitores detectados"

# --- estado en memoria (se inicializa desde Hyprland) ---
declare -a ORDER=()
declare -A M_CUR=() M_MODE=() M_POS=() M_SCALE=() M_TRANSFORM=() M_DISABLED=() M_MIRROR=()

load_state() {
    local i name w h rr x y scale tr disabled mirror
    for ((i = 0; i < count; i++)); do
        IFS=$'\t' read -r name w h rr x y scale tr disabled mirror < <(
            jq -r --argjson i "$i" '.[$i] | [
                (.name // ""),
                (.width // 0 | tostring),
                (.height // 0 | tostring),
                (.refreshRate // 0 | floor | tostring),
                (.x // 0 | tostring),
                (.y // 0 | tostring),
                (.scale // 1 | tostring),
                (.transform // 0 | tostring),
                (.disabled // false | tostring),
                (.mirrorOf // "none")
            ] | @tsv' <<<"$json"
        )
        [[ -n "$name" ]] || continue
        ORDER+=("$name")
        if [[ "$w" != "0" && "$h" != "0" ]]; then
            M_CUR["$name"]="${w}x${h}@${rr}"
            M_POS["$name"]="${x}x${y}"
        else
            M_CUR["$name"]="desconocido"
            M_POS["$name"]="auto"
        fi
        M_MODE["$name"]="preferred"
        M_SCALE["$name"]="$scale"
        M_TRANSFORM["$name"]="$tr"
        M_DISABLED["$name"]="$disabled"
        M_MIRROR["$name"]="$mirror"
    done
}

load_state

# --- utilidades ---

menu() {
    local prompt="$1"; shift
    (($# > 0)) || return 1
    printf '%s\n' "$@" | fuzzel --dmenu --lines=14 --prompt="$prompt: " || return 1
}

enabled_count() {
    local n c=0
    for n in "${ORDER[@]}"; do
        [[ "${M_DISABLED[$n]}" == "true" ]] || c=$((c + 1))
    done
    printf '%s' "$c"
}

monitor_label() {
    local name="$1" state="ON" mirror=""
    [[ "${M_DISABLED[$name]}" == "true" ]] && state="OFF"
    [[ "${M_MIRROR[$name]}" != "none" && -n "${M_MIRROR[$name]}" ]] && mirror=" espejo:${M_MIRROR[$name]}"
    printf '%s — %s %sx rot:%s @%s%s' \
        "$name" "${M_CUR[$name]}" "${M_SCALE[$name]}" "${M_TRANSFORM[$name]}" "$state" "$mirror"
}

list_monitors() {
    local name
    for name in "${ORDER[@]}"; do
        printf '%s\n' "$(monitor_label "$name")"
    done
}

lua_quote() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }

valid_name() { [[ "$1" =~ ^[A-Za-z0-9._-]+$ ]]; }
valid_mode() { [[ "$1" =~ ^(preferred|highres|highrr|[0-9]+x[0-9]+(@[0-9.]+(Hz)?)?)$ ]]; }
valid_pos() { [[ "$1" =~ ^(auto|auto-right|auto-left|auto-up|auto-down|[0-9-]+x[0-9-]+)$ ]]; }
valid_scale() { [[ "$1" =~ ^[0-9]+([.][0-9]+)?$ ]]; }
valid_transform() { [[ "$1" =~ ^[0-3]$ ]]; }

generate_lua() {
    local name
    printf -- '-- Generado por monitor-menu.sh. No editar a mano.\n'
    printf 'return {\n'
    for name in "${ORDER[@]}"; do
        [[ -n "$name" ]] || continue
        valid_name "$name" || die "nombre de monitor inválido: $name"
        valid_mode "${M_MODE[$name]}" || die "modo inválido para $name: ${M_MODE[$name]}"
        valid_pos "${M_POS[$name]}" || die "posición inválida para $name: ${M_POS[$name]}"
        valid_scale "${M_SCALE[$name]}" || die "escala inválida para $name: ${M_SCALE[$name]}"
        valid_transform "${M_TRANSFORM[$name]}" || die "rotación inválida para $name: ${M_TRANSFORM[$name]}"

        printf '  { output = "%s", mode = "%s", position = "%s", scale = %s, transform = %s' \
            "$(lua_quote "$name")" "$(lua_quote "${M_MODE[$name]}")" \
            "$(lua_quote "${M_POS[$name]}")" "${M_SCALE[$name]}" "${M_TRANSFORM[$name]}"

        [[ "${M_DISABLED[$name]}" == "true" ]] && printf ', disabled = true'
        if [[ "${M_MIRROR[$name]}" != "none" && -n "${M_MIRROR[$name]}" ]]; then
            valid_name "${M_MIRROR[$name]}" || die "espejo inválido para $name"
            printf ', mirror = "%s"' "$(lua_quote "${M_MIRROR[$name]}")"
        fi
        printf ' },\n'
    done
    # Cualquier monitor conectado después usa esta regla.
    printf '  { output = "", mode = "preferred", position = "auto-right", scale = 1 },\n'
    printf '}\n'
}

apply_lua() {
    local tmp before after
    mkdir -p "$CONFIG_DIR"
    tmp=$(mktemp "$CONFIG_DIR/.monitors.lua.XXXXXX")

    generate_lua >"$tmp"
    if ! luac -p "$tmp" 2>/dev/null; then
        rm -f "$tmp"
        die "el Lua generado no es válido; no se aplicó nada"
    fi

    before=$(hyprctl configerrors 2>/dev/null || true)
    [[ -f "$OUT" ]] && cp -a "$OUT" "$OUT.bak"

    mv "$tmp" "$OUT"
    if ! hyprctl reload >/dev/null; then
        [[ -f "$OUT.bak" ]] && mv "$OUT.bak" "$OUT" || rm -f "$OUT"
        die "hyprctl reload falló; no se aplicó nada"
    fi

    after=$(hyprctl configerrors 2>/dev/null || true)
    if [[ -n "$after" && "$after" != "$before" ]]; then
        [[ -f "$OUT.bak" ]] && mv "$OUT.bak" "$OUT" || rm -f "$OUT"
        hyprctl reload >/dev/null 2>&1 || true
        die "Hyprland reportó errores; se restauró la configuración anterior:
$after"
    fi

    if command -v notify-send >/dev/null 2>&1; then
        notify-send -a "Monitores" "Configuración de pantallas aplicada" 2>/dev/null || true
    fi
}

# --- modos no interactivos ---
case "${1:-}" in
    --list)  list_monitors; exit 0 ;;
    --print) generate_lua; exit 0 ;;
    --apply) apply_lua; exit 0 ;;
    -h|--help) usage; exit 0 ;;
    "") ;;
    *) die "opción desconocida: $1 (usa --help)" ;;
esac

# --- flujo interactivo ---

options=()
for name in "${ORDER[@]}"; do
    options+=("$name|$(monitor_label "$name")")
done

selected=$(menu "Monitor" "${options[@]}") || exit 0
sel_name=${selected%%|*}
[[ -n "$sel_name" ]] || die "no se pudo identificar el monitor seleccionado"

action_line=$(menu "Acción para $sel_name" \
    "resolution|Resolución" \
    "scale|Escala" \
    "position|Posición" \
    "rotation|Rotación" \
    "mirror|Espejo" \
    "toggle|Activar / desactivar" \
    "reset|Restablecer") || exit 0
action=${action_line%%|*}

case "$action" in
    resolution)
        mapfile -t modes < <(jq -r --arg name "$sel_name" \
            '.[] | select(.name == $name) | .availableModes[]?' <<<"$json")
        opts=("preferred|Preferida (recomendada)"
              "highres|Máxima resolución"
              "highrr|Máxima frecuencia")
        for m in "${modes[@]}"; do
            [[ "$m" == "preferred" ]] || opts+=("$m|$m")
        done
        choice=$(menu "Resolución" "${opts[@]}") || exit 0
        val=${choice%%|*}
        valid_mode "$val" || die "resolución inválida: $val"
        M_MODE["$sel_name"]="$val"
        M_CUR["$sel_name"]="${val}"
        ;;
    scale)
        choice=$(menu "Escala" "1|1.00" "1.25|1.25" "1.5|1.50" "1.75|1.75" "2|2.00") || exit 0
        val=${choice%%|*}
        valid_scale "$val" || die "escala inválida: $val"
        M_SCALE["$sel_name"]="$val"
        ;;
    position)
        opts=("auto|Automática"
              "auto-right|Automática a la derecha"
              "auto-left|Automática a la izquierda"
              "auto-up|Automática arriba"
              "auto-down|Automática abajo"
              "0x0|Esquina superior izquierda")
        for other in "${ORDER[@]}"; do
            [[ "$other" == "$sel_name" ]] && continue
            opts+=("right:$other|A la derecha de $other"
                   "left:$other|A la izquierda de $other"
                   "below:$other|Debajo de $other"
                   "above:$other|Encima de $other")
        done
        choice=$(menu "Posición" "${opts[@]}") || exit 0
        val=${choice%%|*}
        if valid_pos "$val"; then
            M_POS["$sel_name"]="$val"
        else
            side=${val%%:*}
            other=${val#*:}
            read -r ox oy ow oh tw th < <(
                jq -r --arg o "$other" --arg t "$sel_name" '
                    (.[] | select(.name == $t)) as $target |
                    (.[] | select(.name == $o)) as $other |
                    [$other.x, $other.y, $other.width, $other.height, $target.width, $target.height] | @tsv' <<<"$json"
            )
            case "$side" in
                right) M_POS["$sel_name"]="$((ox + ow))x${oy}" ;;
                left)  M_POS["$sel_name"]="$((ox - tw))x${oy}" ;;
                below) M_POS["$sel_name"]="${ox}x$((oy + oh))" ;;
                above) M_POS["$sel_name"]="${ox}x$((oy - th))" ;;
                *) die "posición relativa inválida: $val" ;;
            esac
        fi
        ;;
    rotation)
        choice=$(menu "Rotación" "0|Normal" "1|90°" "2|180°" "3|270°") || exit 0
        val=${choice%%|*}
        valid_transform "$val" || die "rotación inválida: $val"
        M_TRANSFORM["$sel_name"]="$val"
        ;;
    mirror)
        opts=("none|Sin espejo")
        for other in "${ORDER[@]}"; do
            [[ "$other" == "$sel_name" ]] && continue
            opts+=("$other|Espejo de $other")
        done
        choice=$(menu "Espejo" "${opts[@]}") || exit 0
        M_MIRROR["$sel_name"]="${choice%%|*}"
        ;;
    toggle)
        if [[ "${M_DISABLED[$sel_name]}" == "true" ]]; then
            M_DISABLED["$sel_name"]="false"
        else
            (( $(enabled_count) > 1 )) || die "no puedes desactivar el único monitor activo"
            M_DISABLED["$sel_name"]="true"
        fi
        ;;
    reset)
        M_MODE["$sel_name"]="preferred"
        M_POS["$sel_name"]="auto-right"
        M_SCALE["$sel_name"]="1"
        M_TRANSFORM["$sel_name"]="0"
        M_DISABLED["$sel_name"]="false"
        M_MIRROR["$sel_name"]="none"
        ;;
    *)
        die "acción desconocida: $action"
        ;;
esac

apply_lua
