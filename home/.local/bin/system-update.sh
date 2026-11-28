#!/usr/bin/env bash
# Actualiza sistema (dnf), Flatpak, Snap y firmware al iniciar sesion en Hyprland.
# Se lanza dentro de una terminal (kitty) via exec-once para poder pedir la
# contrasena de sudo de forma interactiva.
set -uo pipefail

LOCKFILE="/tmp/system-update-$(id -u).lock"
LOGFILE="$HOME/.local/state/system-update.log"
mkdir -p "$(dirname "$LOGFILE")"

if [ -e "$LOCKFILE" ]; then
    echo "Ya hay una actualizacion en curso (o quedo un lock viejo en $LOCKFILE)."
    read -rp "Presiona Enter para salir..."
    exit 0
fi
trap 'rm -f "$LOCKFILE"' EXIT
touch "$LOCKFILE"

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$LOGFILE"
}

notify() {
    command -v notify-send >/dev/null 2>&1 && notify-send -a "Actualizacion del sistema" "$1" "$2"
}

FAILED=()

echo "==================================================="
echo " Actualizacion de sistema - $(date '+%Y-%m-%d %H:%M:%S')"
echo "==================================================="

if command -v dnf >/dev/null 2>&1; then
    log "Actualizando paquetes del sistema (dnf)..."
    if sudo dnf upgrade --refresh -y; then
        log "dnf: OK"
    else
        log "dnf: FALLO"
        FAILED+=("dnf")
    fi
else
    log "dnf no encontrado, se omite."
fi

if command -v flatpak >/dev/null 2>&1; then
    log "Actualizando Flatpak..."
    if flatpak update -y; then
        log "flatpak: OK"
    else
        log "flatpak: FALLO"
        FAILED+=("flatpak")
    fi
else
    log "flatpak no encontrado, se omite."
fi

if command -v snap >/dev/null 2>&1; then
    log "Actualizando Snap..."
    if sudo snap refresh; then
        log "snap: OK"
    else
        log "snap: FALLO"
        FAILED+=("snap")
    fi
else
    log "snap no encontrado, se omite."
fi

if command -v fwupdmgr >/dev/null 2>&1; then
    log "Revisando firmware (fwupdmgr)..."
    fwupdmgr refresh --force >/dev/null 2>&1
    if fwupdmgr update -y; then
        log "fwupdmgr: OK"
    else
        log "fwupdmgr: sin cambios o fallo (no critico)"
    fi
else
    log "fwupdmgr no encontrado, se omite."
fi

echo "==================================================="
if [ "${#FAILED[@]}" -eq 0 ]; then
    log "Actualizacion completa sin errores."
    notify "Actualizacion completa" "Sistema, Flatpak, Snap y firmware actualizados sin errores."
else
    log "Actualizacion terminada con errores en: ${FAILED[*]}"
    notify "Actualizacion con errores" "Fallaron: ${FAILED[*]}. Ver $LOGFILE"
fi
echo "==================================================="
echo "Esta ventana se cierra en 8 segundos (Ctrl+C para dejarla abierta)."
sleep 8
