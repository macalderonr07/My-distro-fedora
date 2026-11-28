#!/usr/bin/env bash
# Vigila los cambios de bloqueo/desbloqueo de la sesion (via loginctl) y
# dispara audio-healthcheck.sh en modo "lock-event" en cada transicion,
# porque a veces el audio tambien se rompe justo al bloquear o
# desbloquear la pantalla, no solo al iniciar sesion.
set -uo pipefail

SESSION_ID="${XDG_SESSION_ID:-}"
HEALTHCHECK="$HOME/.local/bin/audio-healthcheck.sh"
LOGFILE="$HOME/.local/state/audio-healthcheck.log"
mkdir -p "$(dirname "$LOGFILE")"

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [lockwatch] $*" >> "$LOGFILE"
}

if [ -z "$SESSION_ID" ]; then
    SESSION_ID=$(loginctl list-sessions --no-legend 2>/dev/null | awk -v u="$(id -un)" '$3==u{print $1; exit}')
fi

if [ -z "$SESSION_ID" ]; then
    log "no se pudo determinar XDG_SESSION_ID, el vigilante no arranca"
    exit 1
fi

locked_hint() {
    loginctl show-session "$SESSION_ID" -p LockedHint --value 2>/dev/null
}

prev="$(locked_hint)"
log "vigilante iniciado (session=$SESSION_ID, estado inicial=${prev:-desconocido})"

while true; do
    sleep 3
    cur="$(locked_hint)"
    if [ -n "$cur" ] && [ "$cur" != "$prev" ]; then
        if [ "$cur" = "yes" ]; then
            log "sesion bloqueada, chequeando audio"
        else
            log "sesion desbloqueada, chequeando audio"
        fi
        "$HEALTHCHECK" lock-event &
        prev="$cur"
    fi
done
