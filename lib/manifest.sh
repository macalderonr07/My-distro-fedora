#!/usr/bin/env bash
# La única fuente de verdad sobre qué se versiona (spec §8.1).
#
# Tres capas, prioridad creciente:
#   HOME_ALLOW  lo que se considera
#   DENY        lo que se poda, gana sobre HOME_ALLOW
#   FORCE       lo que se rescata, gana sobre DENY
#
# FORCE existe por un requisito explícito: la conf de caelestia y los archivos
# propios de quickshell entran íntegros, sin que una regla genérica como
# *.bak o */build/* los pode por accidente. Se mantiene corto a propósito: si
# crece, es señal de que DENY está mal escrito y hay que arreglar DENY.
#
# La única capa que gana sobre FORCE es el escaneo de secretos (lib/secrets.sh):
# nada entra al repo con un token dentro, venga de donde venga.
#
# Todas las rutas son relativas a $HOME. Un patrón que nombra un directorio
# cubre todo lo que haya debajo.

# shellcheck disable=SC2034
HOME_ALLOW=(
    # dotfiles de la raíz
    .bashrc
    .bash_profile
    .gitconfig
    .gtkrc-2.0
    .npmrc

    # el rice: compositor, barra, notificaciones, lanzadores
    .config/hypr
    .config/waybar
    .config/swaync
    .config/rofi
    .config/fuzzel
    .config/wlogout
    .config/caelestia
    .config/quickshell

    # terminales
    .config/kitty
    .config/ghostty
    .config/foot
    .config/wezterm

    # tematizado y color
    .config/wallust
    .config/wal
    .config/Kvantum
    .config/qt5ct
    .config/qt6ct
    .config/gtk-3.0
    .config/gtk-4.0
    .config/nwg-look
    .config/nwg-panel
    .config/nwg-displays
    .config/waypaper
    .config/swappy

    # utilidades y shell
    .config/cava
    .config/btop
    .config/fastfetch
    .config/starship.toml
    .config/micro
    .config/zed
    .config/fish
    .config/uwsm
    .config/mimeapps.list
    .config/user-dirs.dirs
    .config/systemd/user
    .config/autostart

    # VSCode: solo la conf del usuario, no los 816 MB de caché
    .config/Code/User/settings.json
    .config/Code/User/keybindings.json
    .config/Code/User/snippets

    # scripts propios y lanzadores
    .local/bin
    .local/share/applications
    .local/share/icons
    .local/share/backgrounds
)

# shellcheck disable=SC2034
DENY=(
    # artefactos de build y dependencias
    '*/node_modules/*'
    '*/__pycache__/*'
    '*/.venv/*'
    '*/build/*'
    '*/build-local/*'
    '*/target/*'
    '*/dist/*'
    '*/.git/*'

    # el clon upstream de caelestia: se repone con git clone + commit fijado
    # (spec §5), no se copia. Su único archivo propio, start.sh, lo extrae la
    # fase `clonefile` de sync.sh aparte.
    '.config/quickshell/caelestia/*'

    # caché y estado efímero
    '*/Cache*/*'
    '*/cache/*'
    '*/logs/*'
    '*/Crash*/*'
    '.local/share/wallpaper-app/previews/*'
    '.config/wallpaper-app/last_state.json'

    # ruido histórico de esta máquina
    '*hypr_bak*'
    '*hypr.migration-backup-*'
    '*pre-update-*'
    '*.bak'
    '*.bak[0-9]'

    # secretos: primera de las tres capas del spec §8.4
    '.config/gh/hosts.yml'
    '.config/gh/config.yml'
    '.claude.json*'
    '.config/Claude/*'
    '.config/opencode/*'
    '*/Cookies*'
    '*/Trust?Tokens*'
    '*token*'
    '*secret*'
    '*credential*'
    '*.key'
    '*.pem'
    '.ssh/*'
    '.gnupg/*'
    '.netrc'
    '.pki/*'
    '.config/pulse/cookie'
)

# shellcheck disable=SC2034
FORCE=(
    .config/caelestia
    .config/quickshell/config.json
    .config/quickshell/qml_color.json
    .config/quickshell/GlobalStates.qml
    .config/quickshell/start_caelestia.sh
    .config/quickshell/Caelestia
    .config/quickshell/modules
    .config/quickshell/overview
    .config/quickshell/services
)

# ¿Coincide <ruta> con alguno de los patrones restantes?
# El patrón va sin comillas para que el glob actúe; la ruta con comillas para
# que los espacios y acentos de este HOME no la partan.
_manifest_match() {
    local ruta=$1 p
    shift
    for p in "$@"; do
        [[ "$ruta" == $p ]] && return 0
        # Un patrón que nombra un directorio cubre su contenido.
        [[ "$ruta" == ${p%/}/* ]] && return 0
    done
    return 1
}

# Imprime exactamente force, allow o deny para una ruta relativa a $HOME.
# Lo que no se nombra en HOME_ALLOW es deny: es una lista blanca.
manifest_decide() {
    local ruta=$1
    _manifest_match "$ruta" "${FORCE[@]}" && {
        printf 'force\n'
        return 0
    }
    _manifest_match "$ruta" "${DENY[@]}" && {
        printf 'deny\n'
        return 0
    }
    _manifest_match "$ruta" "${HOME_ALLOW[@]}" && {
        printf 'allow\n'
        return 0
    }
    printf 'deny\n'
}

# Escribe <dir>/include.txt y <dir>/exclude.txt para rsync, con rutas
# relativas a $HOME (el origen de la transferencia).
#
# rsync evalúa las reglas en orden y nunca desciende a un directorio que ya
# excluyó, así que cada ruta de FORCE necesita además sus directorios padre
# incluidos explícitamente. `/***` significa "el directorio y su contenido".
manifest_rsync_filters() {
    local dir=$1 inc="$1/include.txt" exc="$1/exclude.txt"
    local ruta parcial segmento p

    mkdir -p "$dir"
    : >"$inc"
    : >"$exc"

    for ruta in "${FORCE[@]}"; do
        # Cadena de padres: .config/caelestia -> /.config/ , /.config/caelestia/
        parcial=""
        while IFS= read -r segmento; do
            [[ -z $segmento ]] && continue
            parcial="$parcial/$segmento"
            printf '%s/\n' "$parcial" >>"$inc"
        done < <(printf '%s\n' "${ruta%/*}" | tr '/' '\n')
        # Dos reglas por entrada, porque aquí no se sabe si es archivo o
        # directorio: la desnuda es la que casa con un archivo suelto (rsync
        # descarta "/ruta/archivo/***", que solo casa con directorios), y la
        # recursiva es la que arrastra el contenido de un directorio.
        printf '/%s\n' "${ruta#/}" >>"$inc"
        printf '/%s/***\n' "${ruta#/}" >>"$inc"
    done
    # Sin duplicados, preservando el orden de aparición.
    awk '!visto[$0]++' "$inc" >"$inc.tmp" && mv "$inc.tmp" "$inc"

    for p in "${DENY[@]}"; do
        # Un patrón que empieza por un segmento literal se ancla en la raíz de
        # la transferencia; los que empiezan por * se dejan sin anclar para que
        # rsync los compare contra cualquier componente de la ruta.
        if [[ $p == \** ]]; then
            printf '%s\n' "$p" >>"$exc"
        else
            printf '/%s\n' "$p" >>"$exc"
        fi
    done
}
