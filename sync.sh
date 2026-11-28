#!/usr/bin/env bash
# sync.sh — sistema -> repo.
#
# Vuelca al repo lo que el manifiesto permite. No hace commit ni push: deja el
# árbol sucio para que la persona revise el diff antes de guardar.
#
#   ./sync.sh                      todas las fases
#   ./sync.sh --dry-run            qué haría, sin escribir nada
#   ./sync.sh --only=dotfiles      una sola fase
#   ./sync.sh --home=DIR --repo=DIR   contra otras rutas (lo usan las pruebas)
set -uo pipefail
shopt -s nullglob dotglob

RAIZ_SCRIPT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "$RAIZ_SCRIPT/lib/common.sh"
# shellcheck source=lib/manifest.sh
source "$RAIZ_SCRIPT/lib/manifest.sh"
# shellcheck source=lib/secrets.sh
source "$RAIZ_SCRIPT/lib/secrets.sh"

FASES=(dotfiles app clonefile packages system upstream scan report)

HOME_DIR=$HOME
REPO_DIR=$RAIZ_SCRIPT
REPOS_DIR=/etc/yum.repos.d
SOLO=""
# Tope por archivo. Lo que entra por `allow` y lo supera se omite con un aviso:
# .local/bin tiene un ELF de 254 MB (el CLI de Antigravity) que no es
# configuración y reventaría el objetivo de < 50 MB del spec. `force` está
# exento, porque el spec pide la conf de caelestia íntegra sin excepciones.
TAMANO_MAX=$((4 * 1024 * 1024))

# El start.sh propio que vive dentro del clon upstream de caelestia. Se guarda
# fuera de su carpeta original porque esa carpeta entera es DENY.
CLON_START_ORIGEN=.config/quickshell/caelestia/start.sh
CLON_START_DESTINO=.config/quickshell-caelestia-start.sh

uso() {
    cat <<'EOF'
uso: ./sync.sh [opciones]

  --home=DIR       de dónde leer (por defecto $HOME)
  --repo=DIR       a dónde escribir (por defecto el directorio del script)
  --repos-dir=DIR  dónde están los .repo (por defecto /etc/yum.repos.d)
  --only=FASE      corre solo esa fase
  --max-file-size=N  tope por archivo en bytes (por defecto 4 MiB).
                     No se aplica a las rutas de FORCE.
  --dry-run        no escribe nada, solo informa
  -h, --help       esto

fases: dotfiles app clonefile packages system upstream scan report
EOF
}

while (($# > 0)); do
    case $1 in
    --home=*) HOME_DIR=${1#*=} ;;
    --repo=*) REPO_DIR=${1#*=} ;;
    --repos-dir=*) REPOS_DIR=${1#*=} ;;
    --only=*) SOLO=${1#*=} ;;
    --max-file-size=*) TAMANO_MAX=${1#*=} ;;
    --dry-run) DISTRO_DRY_RUN=1 ;;
    -h | --help)
        uso
        exit 0
        ;;
    *) die "opción desconocida: $1 (./sync.sh --help)" ;;
    esac
    shift
done

[[ -d "$HOME_DIR" ]] || die "no existe el home: $HOME_DIR"
[[ -d "$REPO_DIR" ]] || die "no existe el repo: $REPO_DIR"

if [[ -n $SOLO ]]; then
    fase_valida=0
    for f in "${FASES[@]}"; do [[ $f == "$SOLO" ]] && fase_valida=1; done
    ((fase_valida)) || die "fase desconocida: $SOLO (fases: ${FASES[*]})"
fi

fase_activa() { [[ -z $SOLO || $SOLO == "$1" ]]; }

# --- copia ---

# Copia un archivo o symlink preservando modo y, si es enlace, el enlace
# mismo: seguirlo arrastraría su destino (p. ej. /usr/bin/ls) al repo.
copiar() {
    local origen=$1 destino=$2
    if [[ ${DISTRO_DRY_RUN:-0} == 1 ]]; then
        printf '[dry-run] + %s\n' "${origen#"$HOME_DIR"/}" >&2
        return 0
    fi
    mkdir -p "$(dirname "$destino")" || return 1
    cp -a --no-dereference "$origen" "$destino"
}

# ¿Cabe el archivo bajo el tope? Un symlink siempre cabe: lo que se copia es
# el enlace, no su destino.
dentro_del_tope() {
    local ruta=$1 tam
    [[ -L "$ruta" ]] && return 0
    tam=$(stat -c %s "$ruta" 2>/dev/null) || return 0
    ((tam <= TAMANO_MAX))
}

tamano_legible() {
    local tam
    tam=$(stat -c %s "$1" 2>/dev/null) || tam=0
    if ((tam >= 1048576)); then
        printf '%s MiB' "$((tam / 1048576))"
    else
        printf '%s KiB' "$((tam / 1024))"
    fi
}

# Recorre un árbol emitiendo (NUL) las rutas que el manifiesto no deniega.
# Poda los directorios denegados en vez de recorrerlos: el clon upstream de
# caelestia son 1376 archivos que no hacen falta ni mirar.
recorrer() {
    local ruta=$1 rel hijo
    rel=${ruta#"$HOME_DIR"/}
    manifest_decide_into "$rel"

    if [[ -L "$ruta" ]]; then
        [[ $MANIFEST_DECISION == deny ]] || printf '%s\0' "$ruta"
        return 0
    fi

    if [[ -d "$ruta" ]]; then
        if [[ $MANIFEST_DECISION == deny ]] && ! manifest_force_bajo "$rel"; then
            return 0
        fi
        for hijo in "$ruta"/*; do
            recorrer "$hijo"
        done
        return 0
    fi

    [[ $MANIFEST_DECISION == deny ]] || printf '%s\0' "$ruta"
}

# Quita del repo lo que ya no corresponde: archivos borrados del HOME y
# archivos que dejaron de pasar el manifiesto. Sin esto el repo acumula
# configuración muerta y el restore la repone.
podar_repo() {
    local base="$REPO_DIR/home" ruta rel
    [[ -d "$base" ]] || return 0
    [[ ${DISTRO_DRY_RUN:-0} == 1 ]] && return 0

    while IFS= read -r -d '' ruta; do
        rel=${ruta#"$base"/}
        # No lo produce el recorrido: lo deposita la fase clonefile.
        [[ "$rel" == "$CLON_START_DESTINO" ]] && continue
        manifest_decide_into "$rel"
        if [[ $MANIFEST_DECISION == deny ]] ||
            { [[ ! -e "$HOME_DIR/$rel" ]] && [[ ! -L "$HOME_DIR/$rel" ]]; }; then
            rm -f "$ruta"
            printf '[-] %s\n' "$rel" >&2
        fi
    done < <(find "$base" \( -type f -o -type l \) -print0 2>/dev/null)

    find "$base" -mindepth 1 -type d -empty -delete 2>/dev/null || true
}

# --- fases ---

fase_dotfiles() {
    log_info "dotfiles: $HOME_DIR -> $REPO_DIR/home"
    local entrada origen ruta rel n=0 ausentes=0 gordos=0

    for entrada in "${HOME_ALLOW[@]}"; do
        origen="$HOME_DIR/$entrada"
        if [[ ! -e "$origen" && ! -L "$origen" ]]; then
            log_warn "no existe, omito: $entrada"
            ausentes=$((ausentes + 1))
            continue
        fi
        while IFS= read -r -d '' ruta; do
            rel=${ruta#"$HOME_DIR"/}
            manifest_decide_into "$rel"
            if [[ $MANIFEST_DECISION != force ]] && ! dentro_del_tope "$ruta"; then
                log_warn "omito por tamaño ($(tamano_legible "$ruta")): $rel"
                gordos=$((gordos + 1))
                continue
            fi
            copiar "$ruta" "$REPO_DIR/home/$rel" || log_warn "no pude copiar: $rel"
            n=$((n + 1))
        done < <(recorrer "$origen")
    done

    podar_repo
    log_info "dotfiles: $n archivo(s), $ausentes ausente(s), $gordos omitido(s) por tamaño"
}

fase_app() {
    local origen="$HOME_DIR/proyectos/wallpaper-app"
    local destino="$REPO_DIR/apps/wallpaper-app"

    if [[ ! -d "$origen" ]]; then
        log_warn "no existe el proyecto de la app de fondos: $origen"
        return 0
    fi

    log_info "app de fondos: $origen -> $destino"
    if [[ ${DISTRO_DRY_RUN:-0} == 1 ]]; then
        printf '[dry-run] rsync %s/ -> %s/\n' "$origen" "$destino" >&2
        return 0
    fi

    mkdir -p "$destino"
    # El .gitignore del propio proyecto decide qué es basura (__pycache__ y
    # compañía); .git nunca entra.
    rsync -a --delete \
        --filter=':- .gitignore' \
        --exclude='.git/' \
        "$origen/" "$destino/" || {
        log_warn "rsync de la app de fondos falló"
        return 1
    }
}

fase_clonefile() {
    local origen="$HOME_DIR/$CLON_START_ORIGEN"
    local destino="$REPO_DIR/home/$CLON_START_DESTINO"

    if [[ ! -e "$origen" ]]; then
        log_warn "no existe el start.sh del clon: $CLON_START_ORIGEN"
        return 0
    fi

    log_info "start.sh propio del clon de caelestia -> $CLON_START_DESTINO"
    copiar "$origen" "$destino"
}

fase_packages() {
    local dir="$REPO_DIR/packages"
    log_info "packages: inventario -> $dir"

    if [[ ${DISTRO_DRY_RUN:-0} == 1 ]]; then
        printf '[dry-run] generaría las listas de %s y los .repo de %s\n' \
            "$dir" "$REPOS_DIR" >&2
        return 0
    fi

    mkdir -p "$dir/repos"

    # --- dnf ---
    # `dnf repoquery --userinstalled` sí funciona en dnf5 con -C (caché), al
    # contrario de lo que decía el spec; `dnf history userinstalled` es el que
    # no existe.
    if herramienta_lista dnf "$dir/rpm-explicit.txt"; then
        dnf repoquery --userinstalled --qf '%{name}\n' -C 2>/dev/null |
            grep -v '^$' | sort -u >"$dir/rpm-explicit.txt"
    fi

    # Los paquetes que NO vienen de Fedora: la lista crítica del restore, la
    # que justifica habilitar los COPRs y RPMFusion. Se descartan los repos
    # base (fedora, updates) y el repo de la ISO, que tiene nombre de hash.
    if herramienta_lista dnf "$dir/rpm-thirdparty.txt"; then
        dnf repoquery --installed --qf '%{name}|%{from_repo}\n' -C 2>/dev/null |
            grep -vE '\|(fedora|fedora-updates|fedora-updates-testing|fedora-cisco-openh264|updates|updates-testing|anaconda|@System|@commandline|<desconocido>|<unknown>|[0-9a-f]{32})$' |
            grep -v '^$' | sort -u | tr '|' '\t' >"$dir/rpm-thirdparty.txt"
    fi

    # Red de seguridad: el inventario completo, solo para comparar.
    if herramienta_lista rpm "$dir/rpm-all.txt"; then
        rpm -qa --qf '%{NAME}\n' 2>/dev/null | sort -u >"$dir/rpm-all.txt"
    fi

    # --- flatpak ---
    if herramienta_lista flatpak "$dir/flatpak.txt"; then
        flatpak list --app --columns=application 2>/dev/null |
            grep -v '^$' | sort -u >"$dir/flatpak.txt"
    fi

    # --- snap ---
    # core22 y snapd los pone snapd solo. La marca `classic` es obligatoria:
    # sin ella `snap install dbeaver-ce` falla pidiéndola.
    if herramienta_lista snap "$dir/snap.txt"; then
        snap list 2>/dev/null |
            awk 'NR > 1 && $1 != "snapd" && $1 !~ /^core/ {
                     print $1 ($0 ~ /classic/ ? " classic" : "")
                 }' | sort -u >"$dir/snap.txt"
    fi

    # --- npm global, pipx, cargo ---
    if herramienta_lista npm "$dir/npm-global.txt"; then
        npm ls -g --depth=0 --parseable 2>/dev/null | tail -n +2 |
            xargs -r -n1 basename 2>/dev/null | sort -u >"$dir/npm-global.txt"
    fi

    if herramienta_lista pipx "$dir/pipx.txt"; then
        pipx list --short 2>/dev/null | awk '{print $1}' |
            grep -v '^$' | sort -u >"$dir/pipx.txt"
    fi

    if herramienta_lista cargo "$dir/cargo.txt"; then
        cargo install --list 2>/dev/null |
            awk '/^[^[:space:]]/ {sub(/:$/, "", $1); print $1}' |
            grep -v '^$' | sort -u >"$dir/cargo.txt"
    fi

    # --- extensiones de VSCode ---
    if herramienta_lista code "$dir/vscode-extensions.txt"; then
        code --list-extensions 2>/dev/null | grep -v '^$' |
            sort -u >"$dir/vscode-extensions.txt"
    fi

    # --- COPRs y repos de terceros ---
    if [[ ! -d "$REPOS_DIR" ]]; then
        log_warn "no existe el directorio de repos: $REPOS_DIR"
        : >"$dir/copr.txt"
        return 0
    fi

    # `dnf copr enable` quiere "dueño/proyecto", no el nombre del archivo.
    : >"$dir/copr.txt"
    local f base
    for f in "$REPOS_DIR"/_copr:*.repo; do
        base=$(basename "$f" .repo)
        printf '%s\n' "${base#_copr:copr.fedorainfracloud.org:}" | tr ':' '/'
    done | sort -u >"$dir/copr.txt"

    # Los .repo de terceros sí se copian; los de Fedora ya vienen en la ISO.
    # Se limpia antes para que un repo retirado desaparezca del repo también.
    rm -f "$dir/repos"/*.repo
    for f in "$REPOS_DIR"/*.repo; do
        base=$(basename "$f")
        [[ $base == _copr:* ]] && continue
        [[ $base == fedora*.repo ]] && continue
        cp -a "$f" "$dir/repos/$base" || log_warn "no pude copiar $base"
    done

    log_info "packages: $(grep -c . "$dir/copr.txt" 2>/dev/null || echo 0) copr(s), $(find "$dir/repos" -name '*.repo' | wc -l) repo(s) de terceros"
}
fase_system() { log_info "system: pendiente (tarea 7)"; }
fase_upstream() { log_info "upstream: pendiente (tarea 7)"; }
fase_scan() { log_info "scan: pendiente (tarea 7)"; }
fase_report() { log_info "report: pendiente (tarea 7)"; }

# --- orquestación ---

fallos=0
for fase in "${FASES[@]}"; do
    fase_activa "$fase" || continue
    if ! "fase_$fase"; then
        log_err "la fase $fase falló"
        fallos=$((fallos + 1))
    fi
done

((fallos == 0)) || exit 1
exit 0
