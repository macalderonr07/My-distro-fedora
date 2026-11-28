#!/usr/bin/env bash
# Utilidades compartidas por sync.sh e install.sh. Sin conocimiento del
# dominio: aquí no se decide qué se versiona ni qué se instala.
#
# Variables de entorno que gobiernan el comportamiento:
#   DISTRO_DRY_RUN=1      run_priv/run_cmd anuncian en vez de ejecutar
#   DISTRO_ASSUME_YES=1   confirm devuelve 0 sin preguntar
#   DISTRO_NO_TTY=1       confirm lee de stdin en vez de /dev/tty
#   DISTRO_PRIV_CMD=...   con qué elevar privilegios (por defecto sudo).
#                         Vacío = ejecutar sin elevar. Las pruebas lo usan
#                         para interceptar todo lo que tocaría el sistema.

DISTRO_DRY_RUN=${DISTRO_DRY_RUN:-0}
DISTRO_ASSUME_YES=${DISTRO_ASSUME_YES:-0}

# --- logging: siempre a stderr ---
# stdout queda libre para que las funciones devuelvan datos por tubería.

log_info() { printf '==> %s\n' "$*" >&2; }
log_warn() { printf 'warn: %s\n' "$*" >&2; }
log_err() { printf 'error: %s\n' "$*" >&2; }

die() {
    log_err "$*"
    exit 1
}

# Aborta nombrando TODAS las herramientas que falten, no solo la primera:
# así no hay que reintentar una vez por dependencia.
require_cmd() {
    local faltan=() c
    for c in "$@"; do
        command -v "$c" >/dev/null 2>&1 || faltan+=("$c")
    done
    ((${#faltan[@]} == 0)) || die "faltan herramientas: ${faltan[*]}"
}

# Pregunta sí/no. El defecto es NO: install.sh la usa antes de sobreescribir
# archivos de /etc, y ahí un "enter" distraído no puede significar "adelante".
# Lee de /dev/tty, no de stdin. install.sh pregunta dentro de bucles cuya
# entrada es la lista de archivos: leyendo de stdin, la "respuesta" del usuario
# seria una ruta y cada pregunta se comeria un elemento de la lista. Si no hay
# terminal (cron, tuberia), cae a stdin.
confirm() {
    [[ ${DISTRO_ASSUME_YES:-0} == 1 ]] && return 0
    local resp
    printf '%s [s/N] ' "$*" >&2
    # DISTRO_NO_TTY=1 fuerza la ruta de stdin: es la costura con la que las
    # pruebas ejercitan el caso sin terminal (cron, tuberia).
    if [[ ${DISTRO_NO_TTY:-0} != 1 && -r /dev/tty ]]; then
        read -r resp </dev/tty || resp=""
    else
        read -r resp || resp=""
    fi
    [[ $resp == [sSyY]* ]]
}

# --- ejecución ---

# Sin elevar privilegios. Respeta el modo dry-run.
run_cmd() {
    if [[ ${DISTRO_DRY_RUN:-0} == 1 ]]; then
        printf '[dry-run] %s\n' "$*" >&2
        return 0
    fi
    "$@"
}

# Elevando privilegios. Todo sudo del proyecto pasa por aquí: es el único
# punto que las pruebas necesitan interceptar para no tocar el sistema real.
run_priv() {
    if [[ ${DISTRO_DRY_RUN:-0} == 1 ]]; then
        printf '[dry-run] %s\n' "$*" >&2
        return 0
    fi
    local priv=${DISTRO_PRIV_CMD-sudo}
    if [[ -z $priv ]]; then
        "$@"
    else
        $priv "$@"
    fi
}

# --- respaldo ---

# Copia <ruta> dentro de <raiz_backup> preservando su ruta relativa a $HOME
# y su modo, e imprime el destino. Si <ruta> no existe, no hace nada y no
# imprime nada — sin eso, una instalación limpia dejaría ~/.distro-backup
# lleno de directorios vacíos, uno por archivo ausente.
backup_file() {
    local ruta=$1 raiz=$2 rel dest
    [[ -e "$ruta" ]] || return 0
    if [[ -d "$ruta" ]]; then
        log_warn "backup_file ignora directorios: $ruta"
        return 0
    fi

    rel=${ruta#"$HOME"/}
    # Fuera de HOME (p. ej. /etc): cuelga de la ruta absoluta sin la barra.
    [[ "$rel" == "$ruta" ]] && rel=${ruta#/}
    dest="$raiz/$rel"

    # mkdir + cp en vez de `install -D`: una dependencia menos en un proyecto
    # cuya premisa es no necesitar herramientas extra, y cp -a preserva modo,
    # fecha y los symlinks (un dotfile puede ser un enlace).
    mkdir -p "$(dirname "$dest")" || return 1
    cp -a --no-dereference "$ruta" "$dest" || return 1
    printf '%s\n' "$dest"
}

# --- inventario ---

# ¿Está la herramienta? Si no, avisa nombrándola y deja el archivo vacío. En un
# Fedora recién instalado puede faltar cualquiera de los gestores de paquetes,
# y eso no es motivo para abortar el inventario completo ni para dejar al
# usuario sin saber qué lista quedó sin llenar.
herramienta_lista() {
    local herramienta=$1 archivo=$2
    if command -v "$herramienta" >/dev/null 2>&1; then
        return 0
    fi
    log_warn "no está instalado, lista vacía: $herramienta"
    : >"$archivo"
    return 1
}
