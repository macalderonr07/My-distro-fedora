#!/usr/bin/env bash
# Chequeo de salud de audio. Repara tres problemas reales y objetivos,
# sin forzar nunca un dispositivo fisico especifico (Razer vs parlantes
# vs bluetooth es decision del usuario/WirePlumber):
#
# 1) El grafo de PipeWire trabado (pactl info no responde).
# 2) Streams (tipicamente del wallpaper o Spotify) pegados en
#    "negotiating"/"init" de forma persistente en vez de "active" - el
#    sintoma mas comun de "se murio el audio" visto en este equipo.
# 3) El sink "combined_laptop_hdmi" (la salida combinada laptop+HDMI que
#    se armo a proposito, no es un dispositivo fisico que el usuario
#    pueda elegir por su cuenta) deja de ser el default por una
#    reevaluacion interna de WirePlumber.
#
# Se dispara en dos momentos (ver $MODE mas abajo): al iniciar sesion
# (modo "boot") y al bloquear/desbloquear la pantalla (modo "lock-event",
# invocado por audio-lockwatch.sh), porque ahi tambien se vio romperse
# el audio. Cualquier reparacion es "discreta": silencia los parlantes
# mientras reinicia el stack de audio y relanza el wallpaper, y solo
# restaura el mute/volumen original al final, para que nunca truene de
# golpe en medio del arreglo.
set -uo pipefail

LOGFILE="$HOME/.local/state/audio-healthcheck.log"
MUTE_STATE_FILE="$HOME/.local/state/audio-healthcheck-mutestate.txt"
mkdir -p "$(dirname "$LOGFILE")"

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOGFILE"
}

notify() {
    command -v notify-send >/dev/null 2>&1 && notify-send -a "Audio" "$1" "$2"
}

pipewire_responds() {
    # pactl info habla con el mismo loop de eventos que procesa el grafo:
    # si el grafo esta trabado, este comando tambien se cuelga. Silencioso,
    # no reproduce nada.
    timeout -k 2 4 pactl info >/dev/null 2>&1
}

streams_stuck() {
    # Un stream en negotiating/init al arrancar es normal por un instante;
    # si sigue igual unos segundos despues, esta trabado de verdad.
    local first second
    first=$(timeout -k 2 4 wpctl status 2>/dev/null | grep -cE '\[(negotiating|init)\]')
    [ "$first" -eq 0 ] && return 1
    sleep 5
    second=$(timeout -k 2 4 wpctl status 2>/dev/null | grep -cE '\[(negotiating|init)\]')
    [ "$second" -gt 0 ]
}

combined_sink_exists() {
    timeout -k 2 4 pactl list short sinks 2>/dev/null | grep -q "^[0-9]*[[:space:]]combined_laptop_hdmi[[:space:]]"
}

default_is_combined() {
    [ "$(timeout -k 2 4 pactl get-default-sink 2>/dev/null)" = "combined_laptop_hdmi" ]
}

restore_defaults() {
    combined_sink_exists && timeout -k 2 4 pactl set-default-sink combined_laptop_hdmi >/dev/null 2>&1
    local razer_src
    razer_src=$(wpctl status 2>/dev/null | grep -i "razer barracuda" | grep -i mono | grep -oE '[0-9]+' | head -1)
    [ -n "$razer_src" ] && wpctl set-default "$razer_src" >/dev/null 2>&1
}

restart_spotify_if_running() {
    # Igual que el wallpaper: Spotify (flatpak) se queda con su conexion
    # de audio vieja y muerta cuando se reinicia pipewire, y no se
    # reconecta solo. Si no estaba abierto, no lo abrimos nosotros.
    command -v flatpak >/dev/null 2>&1 || return 0
    pgrep -f "/app/extra/share/spotify/spotify$" >/dev/null 2>&1 || return 0
    flatpak kill com.spotify.Client >/dev/null 2>&1
    sleep 2
    nohup flatpak run com.spotify.Client >/dev/null 2>&1 &
    disown
}

# --- Reparacion discreta: nada debe sonar mientras se arregla el audio ---

save_mute_state() {
    # Guarda el mute de cada sink por NOMBRE (el indice cambia al
    # reiniciar pipewire/wireplumber) para poder restaurarlo tal cual
    # estaba una vez terminada la reparacion.
    pactl list short sinks 2>/dev/null | while read -r idx name _; do
        [ -z "${idx:-}" ] && continue
        local muted
        muted=$(pactl get-sink-mute "$idx" 2>/dev/null | grep -q "yes" && echo yes || echo no)
        echo "$name $muted"
    done > "$MUTE_STATE_FILE"
}

start_silencer() {
    # Mutea cualquier sink (existente o recien creado) cada 0.2s mientras
    # dura la reparacion, para que ni el reinicio del stack ni el
    # wallpaper al relanzarse se escuchen de golpe por los parlantes.
    (
        while true; do
            pactl list short sinks 2>/dev/null | awk '{print $1}' | while read -r idx; do
                [ -n "$idx" ] && pactl set-sink-mute "$idx" 1 2>/dev/null
            done
            sleep 0.2
        done
    ) &
    SILENCER_PID=$!
}

stop_silencer() {
    [ -n "${SILENCER_PID:-}" ] && kill "$SILENCER_PID" 2>/dev/null
    SILENCER_PID=""
}

restore_mute_state() {
    if [ ! -f "$MUTE_STATE_FILE" ]; then
        # Sin estado previo guardado (primera corrida): por defecto, desmutear.
        pactl list short sinks 2>/dev/null | awk '{print $1}' | while read -r idx; do
            [ -n "$idx" ] && pactl set-sink-mute "$idx" 0 2>/dev/null
        done
        return 0
    fi
    while read -r name wasmuted; do
        [ -z "${name:-}" ] && continue
        local idx
        idx=$(pactl list short sinks 2>/dev/null | awk -v n="$name" '$2==n{print $1; exit}')
        [ -z "$idx" ] && continue
        if [ "$wasmuted" = "yes" ]; then
            pactl set-sink-mute "$idx" 1 2>/dev/null
        else
            pactl set-sink-mute "$idx" 0 2>/dev/null
        fi
    done < "$MUTE_STATE_FILE"
    rm -f "$MUTE_STATE_FILE"
}

MODE="${1:-boot}"
case "$MODE" in
    boot)
        # Dar tiempo a que pipewire/wireplumber y las apps de exec-once arranquen.
        sleep 15
        ;;
    lock-event)
        # Disparado justo tras bloquear/desbloquear; un margen chico para
        # que el grafo de audio se asiente antes de chequear.
        sleep 2
        ;;
esac

problem=""
pipewire_responds || problem="pipewire trabado"
if [ -z "$problem" ] && streams_stuck; then
    problem="streams pegados en negotiating/init"
fi
if [ -z "$problem" ] && combined_sink_exists && ! default_is_combined; then
    problem="sink combinado dejo de ser el default"
fi

if [ -z "$problem" ]; then
    log "audio OK"
    exit 0
fi

log "[$MODE] problema detectado: $problem. Reparando (modo discreto, sin sonido)..."

save_mute_state
start_silencer

systemctl --user restart wireplumber pipewire pipewire-pulse
sleep 2

restore_defaults

# El wallpaper pierde su conexion de audio cuando pipewire se reinicia;
# relanzarlo evita que quede con un stream muerto.
pkill -f linux-wallpaperengine 2>/dev/null
sleep 1
pkill -9 -f linux-wallpaperengine 2>/dev/null
python3 "$HOME/.local/bin/wallpaper-restore.py" >/dev/null 2>&1

restart_spotify_if_running

sleep 2
restore_defaults

ok=0
pipewire_responds && ! streams_stuck && ok=1

# Solo ahora se deja de silenciar y se devuelve el mute/volumen original:
# todo quedo asentado, asi que no deberia pegar un salto de volumen.
stop_silencer
restore_mute_state

if [ "$ok" = "1" ]; then
    log "[$MODE] reparado OK"
    notify "Audio reparado" "Se detecto un problema de audio ($problem) y se reparo solo."
else
    log "[$MODE] no se pudo reparar completamente"
    notify "Audio con problemas" "No se pudo reparar del todo. Revisa $LOGFILE"
fi
