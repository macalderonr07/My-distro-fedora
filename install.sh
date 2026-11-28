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

# Elementos que no se pudieron instalar en la fase actual. Se reportan al
# final de la fase en vez de abortarla: en Fedora 45 algún COPR estará
# retirado, y morir en el paquete 40 de 500 es peor que seguir y decirlo.
declare -a ITEMS_FALLIDOS=()

# Lee una lista de packages/, sin comentarios ni líneas vacías. Avisa
# nombrando el archivo si no existe, para que no haya listas que se quedan sin
# aplicar en silencio.
leer_lista() {
    local archivo="$REPO_DIR/packages/$1"
    if [[ ! -f "$archivo" ]]; then
        log_warn "no existe la lista, omito: packages/$1"
        return 0
    fi
    grep -v '^[[:space:]]*#' "$archivo" 2>/dev/null | grep -v '^[[:space:]]*$' || true
}

reportar_fallidos() {
    local fase=$1 item
    ((${#ITEMS_FALLIDOS[@]} == 0)) && return 0
    log_warn "$fase: ${#ITEMS_FALLIDOS[@]} elemento(s) no se pudieron instalar:"
    for item in "${ITEMS_FALLIDOS[@]}"; do
        log_warn "  - $item"
    done
    log_warn "$fase: revisa cada uno a mano; puede que ya no exista upstream"
}

# --- fase 1: repos ---

# Tiene que correr ANTES de la fase 2: sin los COPRs habilitados, dnf no
# encuentra hyprland, ghostty, quickshell ni la mitad del rice.
fase_repos() {
    ITEMS_FALLIDOS=()
    local copr archivo base n=0

    # La lista entra por el fd 3: sudo pide la contrasena por stdin y, si la
    # lista estuviera ahi, se comeria un COPR por cada invocacion.
    while IFS= read -r copr <&3; do
        [[ -z $copr ]] && continue
        n=$((n + 1))
        run_priv dnf copr enable -y "$copr" || ITEMS_FALLIDOS+=("copr $copr")
    done 3< <(leer_lista copr.txt)
    log_info "repos: $n copr(s) intentado(s)"

    if [[ -d "$REPO_DIR/packages/repos" ]]; then
        for archivo in "$REPO_DIR/packages/repos"/*.repo; do
            [[ -e "$archivo" ]] || continue
            base=$(basename "$archivo")
            run_priv install -m 644 "$archivo" "/etc/yum.repos.d/$base" ||
                ITEMS_FALLIDOS+=("repo $base")
        done
    else
        log_warn "no existe packages/repos/, sin repos de terceros que copiar"
    fi

    reportar_fallidos repos
    return 0
}

# --- fase 2: paquetes ---

fase_packages() {
    ITEMS_FALLIDOS=()
    instalar_rpms
    instalar_flatpaks
    instalar_snaps
    instalar_menores
    reportar_fallidos packages
    return 0
}

instalar_rpms() {
    local -a lista=()
    local p
    mapfile -t lista < <(leer_lista rpm-explicit.txt)
    ((${#lista[@]} == 0)) && return 0

    log_info "packages: ${#lista[@]} paquete(s) rpm"
    if run_priv dnf install -y "${lista[@]}"; then
        return 0
    fi

    # Un solo paquete desaparecido hace fallar el lote entero. El reintento
    # uno a uno existe para aislar la baja, no para rendirse con el resto.
    log_warn "packages: el lote falló; reintento uno a uno para aislar las bajas"
    for p in "${lista[@]}"; do
        run_priv dnf install -y "$p" || ITEMS_FALLIDOS+=("rpm $p")
    done
}

instalar_flatpaks() {
    local app
    command -v flatpak >/dev/null 2>&1 || {
        log_warn "packages: flatpak no está instalado, omito sus apps"
        return 0
    }
    while IFS= read -r app <&3; do
        [[ -z $app ]] && continue
        run_priv flatpak install -y --noninteractive flathub "$app" ||
            ITEMS_FALLIDOS+=("flatpak $app")
    done 3< <(leer_lista flatpak.txt)
}

instalar_snaps() {
    local nombre marca
    command -v snap >/dev/null 2>&1 || {
        log_warn "packages: snap no está instalado, omito sus paquetes"
        return 0
    }
    while read -r nombre marca <&3; do
        [[ -z $nombre ]] && continue
        # "classic" es una marca del inventario, no parte del nombre: sin el
        # flag, snap install dbeaver-ce falla pidiéndolo.
        if [[ ${marca:-} == classic ]]; then
            run_priv snap install --classic "$nombre" ||
                ITEMS_FALLIDOS+=("snap $nombre")
        else
            run_priv snap install "$nombre" || ITEMS_FALLIDOS+=("snap $nombre")
        fi
    done 3< <(leer_lista snap.txt)
}

# npm, pipx, cargo y las extensiones de VSCode instalan en $HOME: van SIN
# elevar privilegios, porque con sudo dejarían los archivos con dueño root.
instalar_menores() {
    local item

    if command -v npm >/dev/null 2>&1; then
        while IFS= read -r item <&3; do
            [[ -z $item ]] && continue
            run_cmd npm install -g "$item" || ITEMS_FALLIDOS+=("npm $item")
        done 3< <(leer_lista npm-global.txt)
    else
        log_warn "packages: npm no está instalado, omito sus paquetes globales"
    fi

    if command -v pipx >/dev/null 2>&1; then
        while IFS= read -r item <&3; do
            [[ -z $item ]] && continue
            run_cmd pipx install "$item" || ITEMS_FALLIDOS+=("pipx $item")
        done 3< <(leer_lista pipx.txt)
    else
        log_warn "packages: pipx no está instalado, omito sus paquetes"
    fi

    if command -v cargo >/dev/null 2>&1; then
        while IFS= read -r item <&3; do
            [[ -z $item ]] && continue
            run_cmd cargo install "$item" || ITEMS_FALLIDOS+=("cargo $item")
        done 3< <(leer_lista cargo.txt)
    else
        log_warn "packages: cargo no está instalado, omito sus binarios"
    fi

    if command -v code >/dev/null 2>&1; then
        while IFS= read -r item <&3; do
            [[ -z $item ]] && continue
            run_cmd code --install-extension "$item" ||
                ITEMS_FALLIDOS+=("vscode $item")
        done 3< <(leer_lista vscode-extensions.txt)
    else
        log_warn "packages: code no está instalado, omito las extensiones"
    fi
}
# --- fase 3: dotfiles ---

# Despliega home/ sobre $HOME. Todo lo que sobreescribe se respalda primero en
# ~/.distro-backup/<fecha>/, porque la fase 3 es la que puede destruir trabajo
# del usuario: las demás solo instalan cosas.
fase_home() {
    local base="$REPO_DIR/home" ruta rel destino n=0 respaldados=0

    if [[ ! -d "$base" ]]; then
        log_warn "no existe $base, nada que desplegar"
        return 0
    fi

    log_info "home: $base -> $HOME_DIR"

    while IFS= read -r -d '' ruta; do
        rel=${ruta#"$base"/}
        destino="$HOME_DIR/$rel"

        if [[ -e "$destino" || -L "$destino" ]]; then
            # El directorio de respaldo se calcula una sola vez por corrida:
            # una marca de tiempo por archivo sería imposible de deshacer.
            if [[ -z $DIR_RESPALDO ]]; then
                DIR_RESPALDO="$HOME_DIR/.distro-backup/$(date +%Y-%m-%d-%H%M%S)"
            fi
            if [[ ${DISTRO_DRY_RUN:-0} != 1 ]]; then
                HOME=$HOME_DIR backup_file "$destino" "$DIR_RESPALDO" >/dev/null &&
                    respaldados=$((respaldados + 1))
            fi
        fi

        if [[ ${DISTRO_DRY_RUN:-0} == 1 ]]; then
            printf '[dry-run] + %s\n' "$rel" >&2
        else
            mkdir -p "$(dirname "$destino")"
            # rm antes de cp: cp -a no sobreescribe un symlink existente.
            rm -rf "$destino"
            cp -a --no-dereference "$ruta" "$destino" ||
                log_warn "no pude desplegar: $rel"
        fi
        n=$((n + 1))
    done < <(find "$base" \( -type f -o -type l \) -print0 2>/dev/null)

    log_info "home: $n archivo(s) desplegado(s), $respaldados respaldado(s)"

    # El portón antisecretos del repo no corre sin esto.
    if [[ -d "$REPO_DIR/.githooks" ]]; then
        run_cmd git -C "$REPO_DIR" config core.hooksPath .githooks ||
            log_warn "no pude configurar core.hooksPath"
    fi

    if [[ -n $DIR_RESPALDO ]]; then
        log_info "home: lo sobreescrito está en $DIR_RESPALDO"
    fi
    return 0
}

# --- fase 4: fuentes y temas ---

fase_assets() {
    ITEMS_FALLIDOS=()
    procesar_assets "$REPO_DIR/assets/fonts.tsv" fuente
    procesar_assets "$REPO_DIR/assets/themes.tsv" tema

    if command -v fc-cache >/dev/null 2>&1; then
        run_cmd fc-cache -f || log_warn "fc-cache falló"
    else
        log_warn "assets: fc-cache no está, las fuentes nuevas no se verán hasta relogin"
    fi

    reportar_fallidos assets
    return 0
}

procesar_assets() {
    local tsv=$1 tipo=$2 linea nombre metodo origen destino

    if [[ ! -f "$tsv" ]]; then
        log_warn "no existe el manifiesto, omito los $tipo(s): $(basename "$tsv")"
        return 0
    fi

    while IFS= read -r linea <&3 || [[ -n $linea ]]; do
        [[ -z $linea || $linea == \#* ]] && continue
        IFS=$'\t' read -r nombre metodo origen destino <<<"$linea"
        case $metodo in
        zip)
            instalar_zip "$nombre" "$origen" "$destino" ||
                ITEMS_FALLIDOS+=("$tipo $nombre")
            ;;
        git)
            instalar_git "$nombre" "$origen" "$destino" ||
                ITEMS_FALLIDOS+=("$tipo $nombre")
            ;;
        manual)
            # El spec (objetivo 2) pide inventario honesto de lo no
            # automatizable, no fingir que se automatiza.
            log_warn "$tipo A MANO: $nombre"
            log_warn "  de:    $origen"
            log_warn "  a:     ~/$destino"
            ;;
        *) log_warn "método desconocido ($metodo) para $nombre, omito" ;;
        esac
    done 3<"$tsv"
}

instalar_zip() {
    local nombre=$1 url=$2 destino=$3 tmp
    log_info "assets: $nombre <- $url"
    tmp=$(mktemp -d)
    if ! run_cmd curl -fL --retry 2 -o "$tmp/$nombre.zip" "$url"; then
        rm -rf "$tmp"
        return 1
    fi
    [[ ${DISTRO_DRY_RUN:-0} == 1 ]] || mkdir -p "$HOME_DIR/$destino"
    if ! run_cmd unzip -qo "$tmp/$nombre.zip" -d "$HOME_DIR/$destino"; then
        rm -rf "$tmp"
        return 1
    fi
    rm -rf "$tmp"
    return 0
}

instalar_git() {
    local nombre=$1 url=$2 destino=$3 tmp origen
    log_info "assets: $nombre <- $url"
    tmp=$(mktemp -d)
    if ! run_cmd git clone --depth=1 "$url" "$tmp/repo"; then
        rm -rf "$tmp"
        return 1
    fi
    if [[ ${DISTRO_DRY_RUN:-0} == 1 ]]; then
        rm -rf "$tmp"
        return 0
    fi
    # Según el repo, el tema vive en themes/<nombre>, en <nombre> o en la raíz.
    for origen in "$tmp/repo/themes/$nombre" "$tmp/repo/$nombre" "$tmp/repo"; do
        [[ -d "$origen" ]] || continue
        mkdir -p "$(dirname "$HOME_DIR/$destino")"
        rm -rf "$HOME_DIR/$destino"
        if cp -a "$origen" "$HOME_DIR/$destino"; then
            rm -rf "$tmp"
            return 0
        fi
    done
    log_warn "assets: cloné $nombre pero no encontré el tema dentro"
    rm -rf "$tmp"
    return 1
}
# --- fase 5: clones upstream ---

# La fase mas fragil: depende de red, de que el commit siga existiendo y de que
# cada build upstream compile. Por eso cada fallo imprime el comando exacto para
# reintentarlo a mano en vez de obligar a leer este script.
reintento() {
    log_warn "  para reintentarlo a mano:  $*"
}

fase_sources() {
    ITEMS_FALLIDOS=()
    local tsv="$REPO_DIR/sources/upstream.tsv"
    local linea url commit destino build n=0

    if [[ ! -f "$tsv" ]]; then
        log_warn "no existe el manifiesto, omito: sources/upstream.tsv"
        return 0
    fi

    while IFS= read -r linea <&3 || [[ -n $linea ]]; do
        [[ -z $linea || $linea == \#* ]] && continue
        IFS=$'\t' read -r url commit destino build <<<"$linea"
        n=$((n + 1))
        reponer_clon "$url" "$commit" "$destino" "$build" ||
            ITEMS_FALLIDOS+=("upstream $destino")
    done 3<"$tsv"

    depositar_clone_extras
    log_info "sources: $n clon(es) procesado(s)"
    reportar_fallidos sources
    return 0
}

reponer_clon() {
    local url=$1 commit=$2 destino=$3 build=$4
    local ruta="$HOME_DIR/$destino" slug
    slug=$(basename "$url" .git)

    log_info "sources: $slug -> ~/$destino @ $commit"

    if [[ -d "$ruta/.git" ]]; then
        # Idempotencia: ya clonado, solo hay que traer y posicionar.
        if ! run_cmd git -C "$ruta" fetch --all --tags; then
            reintento "git -C '$ruta' fetch --all --tags"
            return 1
        fi
    else
        [[ ${DISTRO_DRY_RUN:-0} == 1 ]] || mkdir -p "$(dirname "$ruta")"
        if ! run_cmd git clone "$url" "$ruta"; then
            reintento "git clone '$url' '$ruta'"
            return 1
        fi
    fi

    if ! run_cmd git -C "$ruta" checkout -q "$commit"; then
        reintento "git -C '$ruta' checkout '$commit'"
        return 1
    fi

    # Despues del checkout, nunca antes: el checkout descartaria el parche.
    aplicar_parche "$slug" "$ruta"

    if [[ -z $build || $build == "-" ]]; then
        return 0
    fi

    if [[ ${DISTRO_DRY_RUN:-0} == 1 ]]; then
        printf '[dry-run] (cd %s && %s)\n' "$ruta" "$build" >&2
        return 0
    fi

    # Subshell con cd: un build que falla no debe arrastrar el directorio de
    # trabajo del resto de la fase.
    if ! (cd "$ruta" && eval "$build"); then
        log_warn "sources: el build de $slug fallo"
        reintento "cd '$ruta' && $build"
        return 1
    fi
    return 0
}

# ms912x lleva un parche propio que adapta el driver a la API DRM del kernel
# nuevo. Sin aplicarlo, el modulo no compila y el restore deja un driver de
# video roto sin decir nada.
aplicar_parche() {
    local slug=$1 ruta=$2
    local parche="$REPO_DIR/sources/patches/$slug.patch"

    [[ -f "$parche" ]] || return 0

    log_info "sources: aplicando sources/patches/$slug.patch"
    if run_cmd git -C "$ruta" apply "$parche"; then
        return 0
    fi

    log_warn "sources: el parche de $slug no aplico sobre este commit."
    log_warn "  sin el, es probable que $slug no compile."
    reintento "git -C '$ruta' apply '$REPO_DIR/sources/patches/$slug.patch'"
    ITEMS_FALLIDOS+=("parche $slug")
    return 0
}

# Los archivos y enlaces propios que viven DENTRO de un clon. Van despues del
# checkout por el mismo motivo que los parches.
depositar_clone_extras() {
    local base="$REPO_DIR/sources/clone-extras" ruta rel destino n=0

    [[ -d "$base" ]] || return 0

    while IFS= read -r -d '' ruta; do
        rel=${ruta#"$base"/}
        destino="$HOME_DIR/$rel"

        if [[ ${DISTRO_DRY_RUN:-0} == 1 ]]; then
            printf '[dry-run] + %s\n' "$rel" >&2
            n=$((n + 1))
            continue
        fi

        mkdir -p "$(dirname "$destino")"
        rm -rf "$destino"
        # --no-dereference: los enlaces de Caelestia/ son lo que conecta el
        # modulo QML con la conf del usuario; seguirlos los rompe.
        if cp -a --no-dereference "$ruta" "$destino"; then
            n=$((n + 1))
        else
            log_warn "sources: no pude depositar $rel"
            ITEMS_FALLIDOS+=("extra $rel")
        fi
    done < <(find "$base" \( -type f -o -type l \) -print0 2>/dev/null)

    ((n > 0)) && log_info "sources: $n extra(s) depositado(s) dentro de los clones"
    return 0
}

# --- fase 6: la app de fondos ---

fase_wallpaper_app() {
    local origen="$REPO_DIR/apps/wallpaper-app"
    local destino="$HOME_DIR/proyectos/wallpaper-app"

    if [[ ! -d "$origen" ]]; then
        log_warn "no existe apps/wallpaper-app en el repo, nada que instalar"
        return 0
    fi

    log_info "wallpaper-app: $origen -> $destino"

    if [[ ${DISTRO_DRY_RUN:-0} == 1 ]]; then
        printf '[dry-run] copiaria %s -> %s y correria su install.sh\n' \
            "$origen" "$destino" >&2
    else
        [[ -d "$destino" ]] && log_warn "wallpaper-app: $destino ya existe, copio encima sin borrar"
        mkdir -p "$destino"
        cp -a "$origen/." "$destino/" || {
            log_warn "wallpaper-app: no pude copiar el proyecto"
            return 1
        }
        # Su propio instalador es el que coloca los shims en ~/.local/bin.
        if [[ -x "$destino/install.sh" ]]; then
            run_cmd "$destino/install.sh" || {
                log_warn "wallpaper-app: su install.sh fallo"
                reintento "$destino/install.sh"
            }
        else
            log_warn "wallpaper-app: no hay install.sh ejecutable en $destino"
        fi
    fi

    # Callarselo deja al usuario pensando que la app se rompio.
    log_warn "wallpaper-app: la biblioteca de fondos NO esta en el repo (1,1 GB)."
    log_warn "  la app queda funcional pero arranca vacia."
    log_warn "  restaurala desde tu backup a ~/Imagenes/wallpapers y revisa"
    log_warn "  docs/MANUAL.md para los fondos de Wallpaper Engine (Steam Workshop)."
    return 0
}
# --- fase 7: /etc (opt-in) ---

# Muestra el diff de cada archivo y pide confirmacion uno por uno. Tocar /etc
# sin mostrar que cambia es pedir fe, no consentimiento; y un /etc restaurado a
# ciegas es la via mas corta a un sistema que no arranca.
fase_system() {
    ITEMS_FALLIDOS=()
    local base="$REPO_DIR/system/etc" ruta rel real n=0 omitidos=0

    if [[ ! -d "$base" ]]; then
        log_warn "no existe system/etc en el repo, nada que aplicar"
        return 0
    fi

    log_warn "system: esta fase toca /etc. Cada archivo se muestra antes."

    # La lista entra por el fd 3: `confirm` pregunta dentro de este bucle y
    # leyendo de stdin se comeria los archivos que todavia no ha ofrecido.
    while IFS= read -r -d '' ruta <&3; do
        rel=${ruta#"$base"/}

        # Las plantillas NUNCA se aplican: llevan marcadores, no valores.
        if [[ "$rel" == *.template ]]; then
            continue
        fi

        real="/etc/$rel"
        log_info "system: /etc/$rel"
        if [[ -f "$real" ]]; then
            run_cmd diff -u "$real" "$ruta" || true
        else
            log_info "  (no existe en el sistema; seria nuevo)"
        fi

        if confirm "  aplicar /etc/$rel?"; then
            run_priv install -D -m 644 "$ruta" "$real" ||
                ITEMS_FALLIDOS+=("etc $rel")
            n=$((n + 1))
        else
            log_info "  omitido"
            omitidos=$((omitidos + 1))
        fi
    done 3< <(find "$base" -type f -print0 2>/dev/null)

    log_info "system: $n aplicado(s), $omitidos omitido(s)"
    imprimir_plantilla_grub
    reportar_fallidos system
    return 0
}

# GRUB se imprime, nunca se aplica: los UUID de LUKS y de root son de la
# instalacion vieja y tras reinstalar son otros.
imprimir_plantilla_grub() {
    local plantilla="$REPO_DIR/system/etc/default/grub.template"
    [[ -f "$plantilla" ]] || return 0

    printf '\n' >&2
    log_warn "system: /etc/default/grub NO se aplica automaticamente."
    log_warn "Abajo va la plantilla. Sustituye los marcadores por los UUID"
    log_warn "nuevos (los saca 'blkid'), copiala a /etc/default/grub y corre:"
    log_warn "  sudo grub2-mkconfig -o /boot/grub2/grub.cfg"
    printf '\n' >&2
    sed 's/^/    /' "$plantilla" >&2
    printf '\n' >&2
}

# --- fase 8: servicios ---

fase_services() {
    ITEMS_FALLIDOS=()
    instalar_timer_sync
    habilitar_unidades_sistema
    habilitar_unidades_usuario
    reportar_fallidos services
    return 0
}

# El timer que corre sync.sh cada semana. Vive en assets/ y no en home/ porque
# alli el podado de sync.sh lo borraria en la primera captura.
instalar_timer_sync() {
    local origen="$REPO_DIR/assets/systemd-user"
    local destino="$HOME_DIR/.config/systemd/user" unidad base

    if [[ ! -d "$origen" ]]; then
        log_warn "no existe assets/systemd-user, sin timer de captura"
        return 0
    fi

    [[ ${DISTRO_DRY_RUN:-0} == 1 ]] || mkdir -p "$destino"

    for unidad in "$origen"/*.service "$origen"/*.timer; do
        [[ -e "$unidad" ]] || continue
        base=$(basename "$unidad")
        if [[ ${DISTRO_DRY_RUN:-0} == 1 ]]; then
            printf '[dry-run] + ~/.config/systemd/user/%s\n' "$base" >&2
            continue
        fi
        # Con __REPO_DIR__ sin sustituir la unidad queda rota.
        if ! sed "s|__REPO_DIR__|$REPO_DIR|g" "$unidad" >"$destino/$base"; then
            log_warn "no pude instalar la unidad $base"
            ITEMS_FALLIDOS+=("unidad $base")
        fi
    done

    run_cmd systemctl --user daemon-reload || log_warn "daemon-reload (user) fallo"
    run_cmd systemctl --user enable distro-sync.timer ||
        ITEMS_FALLIDOS+=("timer distro-sync.timer")
}

habilitar_unidades_sistema() {
    local base="$REPO_DIR/system/etc/systemd/system" unidad nombre
    [[ -d "$base" ]] || return 0
    for unidad in "$base"/*.service "$base"/*.timer; do
        [[ -e "$unidad" ]] || continue
        nombre=$(basename "$unidad")
        run_priv systemctl enable "$nombre" || ITEMS_FALLIDOS+=("unidad $nombre")
    done
}

habilitar_unidades_usuario() {
    local base="$REPO_DIR/home/.config/systemd/user" unidad nombre
    [[ -d "$base" ]] || return 0
    # Solo .service y .timer: un .slice no se habilita y systemctl falla con el.
    for unidad in "$base"/*.service "$base"/*.timer; do
        [[ -e "$unidad" ]] || continue
        nombre=$(basename "$unidad")
        [[ $nombre == distro-sync.* ]] && continue
        run_cmd systemctl --user enable "$nombre" ||
            ITEMS_FALLIDOS+=("unidad de usuario $nombre")
    done
}

# --- fase 9: refrescos finales ---

# Nunca falla: un gtk-update-icon-cache quejandose no puede marcar el restore
# entero como roto.
fase_post() {
    if command -v fc-cache >/dev/null 2>&1; then
        run_cmd fc-cache -f || log_warn "post: fc-cache fallo"
    fi

    if command -v gtk-update-icon-cache >/dev/null 2>&1; then
        run_cmd gtk-update-icon-cache -f -t "$HOME_DIR/.icons" ||
            log_warn "post: gtk-update-icon-cache fallo"
    fi

    if command -v update-desktop-database >/dev/null 2>&1; then
        run_cmd update-desktop-database "$HOME_DIR/.local/share/applications" ||
            log_warn "post: update-desktop-database fallo"
    fi

    if command -v xdg-user-dirs-update >/dev/null 2>&1; then
        run_cmd xdg-user-dirs-update || log_warn "post: xdg-user-dirs-update fallo"
    fi

    printf '\n' >&2
    log_info "post: falta un relogin para que la sesion recoja los cambios."
    log_info "  cierra sesion y entra eligiendo Hyprland en GDM."
    log_info "  lo que queda a mano esta en docs/MANUAL.md"
    return 0
}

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
