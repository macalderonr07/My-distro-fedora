#!/usr/bin/env bash
# install.sh — repo -> sistema.
#
# Repone este Fedora 44 + Hyprland sobre una instalación limpia. Va por fases
# numeradas, todas idempotentes; una fase que falla no aborta el script, se
# reporta al final.
#
#   ./install.sh                   todas las fases (menos /etc, que es opt-in)
#   ./install.sh --dry-run         imprime cada comando sin ejecutarlo
#   ./install.sh --only=1,2        solo esas fases
#   ./install.sh --from=5          desde esa fase en adelante
#   ./install.sh --with-system     incluye /etc, con diff y confirmación
set -uo pipefail

RAIZ_SCRIPT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "$RAIZ_SCRIPT/lib/common.sh"

# Índice = número de fase. El nombre de la función es el nombre con guiones
# convertidos en guiones bajos: wallpaper-app -> fase_wallpaper_app.
FASES=(
    preflight
    repos
    packages
    home
    assets
    sources
    wallpaper-app
    system
    services
    post
)

HOME_DIR=$HOME
REPO_DIR=$RAIZ_SCRIPT
SOLO=""
DESDE=""
CON_SYSTEM=0
# Directorio de respaldo de esta corrida. Se calcula una sola vez: un respaldo
# por archivo con marca de tiempo distinta sería imposible de deshacer.
DIR_RESPALDO=""

uso() {
    cat <<'EOF'
uso: ./install.sh [opciones]

fases:
  0 preflight       comprueba el terreno antes de tocar nada
  1 repos           habilita los COPRs y copia los .repo de terceros
  2 packages        instala dnf, flatpak, snap, npm, pipx, cargo y VSCode
  3 home            despliega los dotfiles, respaldando lo que sobreescribe
  4 assets          descarga fuentes y temas
  5 sources         clona los upstream, aplica parches y extras
  6 wallpaper-app   instala la app de fondos
  7 system          toca /etc (opt-in, con diff y confirmación por archivo)
  8 services        habilita las unidades de systemd
  9 post            refresca cachés de fuentes, iconos y .desktop

opciones:
  --home=DIR       dónde desplegar (por defecto $HOME)
  --repo=DIR       de dónde leer (por defecto el directorio del script)
  --only=N[,N...]  corre solo esas fases
  --from=N         corre desde esa fase en adelante
  --with-system    habilita la fase 7
  --dry-run        imprime lo que haría, sin ejecutarlo
  --yes            no pregunta nada (asume sí)
  -h, --help       esto
EOF
}

while (($# > 0)); do
    case $1 in
    --home=*) HOME_DIR=${1#*=} ;;
    --repo=*) REPO_DIR=${1#*=} ;;
    --only=*) SOLO=${1#*=} ;;
    --from=*) DESDE=${1#*=} ;;
    --with-system) CON_SYSTEM=1 ;;
    --dry-run) DISTRO_DRY_RUN=1 ;;
    --yes) DISTRO_ASSUME_YES=1 ;;
    -h | --help)
        uso
        exit 0
        ;;
    *) die "opción desconocida: $1 (./install.sh --help)" ;;
    esac
    shift
done

[[ -d "$REPO_DIR" ]] || die "no existe el repo: $REPO_DIR"

# Valida --only y --from antes de empezar: fallar en la fase 7 por un número
# mal escrito es peor que no arrancar.
validar_numero() {
    local n=$1
    [[ $n =~ ^[0-9]+$ ]] || die "número de fase no válido: $n"
    ((n < ${#FASES[@]})) || die "no existe la fase $n (hay ${#FASES[@]}: 0-$((${#FASES[@]} - 1)))"
}

if [[ -n $SOLO ]]; then
    IFS=',' read -ra _solo_lista <<<"$SOLO"
    for _n in "${_solo_lista[@]}"; do validar_numero "$_n"; done
fi
[[ -n $DESDE ]] && validar_numero "$DESDE"

# ¿Corre la fase N? La 7 exige además --with-system.
fase_seleccionada() {
    local n=$1 elegida
    if ((n == 7)) && ((CON_SYSTEM == 0)); then
        return 1
    fi
    if [[ -n $SOLO ]]; then
        for elegida in "${_solo_lista[@]}"; do
            ((elegida == n)) && return 0
        done
        return 1
    fi
    if [[ -n $DESDE ]]; then
        ((n >= DESDE)) && return 0
        return 1
    fi
    return 0
}

# --- fase 0: preflight ---

# Solo una cosa es fatal aquí: correr como root. Lo demás avisa, porque un
# restore a medias en una máquina sin red todavía puede desplegar los dotfiles.
fase_preflight() {
    local uid version libre_gib

    uid=${DISTRO_FAKE_UID:-$EUID}
    if ((uid == 0)); then
        log_err "no corras install.sh como root."
        log_err "escribe en \$HOME: con sudo te deja los dotfiles con dueño root"
        log_err "y la sesión de Hyprland no arranca. Las fases que necesitan"
        log_err "privilegios piden sudo por su cuenta."
        return 1
    fi

    if [[ -r /etc/os-release ]]; then
        version=$(. /etc/os-release && printf '%s' "${VERSION_ID:-?}")
        if [[ $version == 44 ]]; then
            log_info "preflight: Fedora $version, la versión para la que está hecho esto"
        else
            log_warn "preflight: Fedora $version, pero esto se hizo para Fedora 44."
            log_warn "espera paquetes desaparecidos y COPRs sin build para tu versión"
            confirm "¿seguir igual?" || return 1
        fi
    else
        log_warn "preflight: no pude leer /etc/os-release, ¿esto es Fedora?"
    fi

    if getent hosts mirrors.fedoraproject.org >/dev/null 2>&1; then
        log_info "preflight: hay red"
    else
        log_warn "preflight: no resuelvo mirrors.fedoraproject.org; las fases 1, 2, 4 y 5 van a fallar"
    fi

    libre_gib=$(($(stat -f -c '%a * %S' "$HOME_DIR" 2>/dev/null || echo 0) / 1073741824))
    if ((libre_gib < 10)); then
        log_warn "preflight: solo $libre_gib GiB libres en $HOME_DIR; los paquetes y los builds piden más"
    else
        log_info "preflight: $libre_gib GiB libres en $HOME_DIR"
    fi

    log_info "preflight: desplegando en $HOME_DIR desde $REPO_DIR"
    return 0
}

# --- fases 1 a 9: las llenan las tareas 9 a 12 del plan ---

fase_repos() { log_info "repos: pendiente (tarea 9)"; }
fase_packages() { log_info "packages: pendiente (tarea 9)"; }
fase_home() { log_info "home: pendiente (tarea 10)"; }
fase_assets() { log_info "assets: pendiente (tarea 10)"; }
fase_sources() { log_info "sources: pendiente (tarea 11)"; }
fase_wallpaper_app() { log_info "wallpaper-app: pendiente (tarea 11)"; }
fase_system() { log_info "system: pendiente (tarea 12)"; }
fase_services() { log_info "services: pendiente (tarea 12)"; }
fase_post() { log_info "post: pendiente (tarea 12)"; }

# --- orquestación ---

declare -a RESULTADO
FALLOS=0

for i in "${!FASES[@]}"; do
    nombre=${FASES[$i]}
    if ! fase_seleccionada "$i"; then
        RESULTADO[i]="omitida"
        continue
    fi
    log_info "ejecutando fase $i $nombre"
    if "fase_${nombre//-/_}"; then
        RESULTADO[i]="ok"
    else
        RESULTADO[i]="FALLÓ"
        FALLOS=$((FALLOS + 1))
        log_err "la fase $i $nombre falló; sigo con las demás"
    fi
done

printf '\n' >&2
log_info "resumen"
for i in "${!FASES[@]}"; do
    printf '  %d %-15s %s\n' "$i" "${FASES[$i]}" "${RESULTADO[$i]}" >&2
done

if ((FALLOS > 0)); then
    printf '\n' >&2
    log_err "$FALLOS fase(s) fallaron. Puedes reintentar una suelta con --only=N"
    exit 1
fi

if [[ -n $DIR_RESPALDO && -d $DIR_RESPALDO ]]; then
    log_info "lo que se sobreescribió quedó respaldado en $DIR_RESPALDO"
fi

exit 0
