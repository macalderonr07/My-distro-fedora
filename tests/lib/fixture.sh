#!/usr/bin/env bash
# Construye un HOME falso con la forma del real: las rutas que importan de
# cada capa del manifiesto, incluidas las que tienen espacios y un symlink.

# Imprime la ruta de un HOME temporal recién creado.
make_fake_home() {
    local d
    d=$(mktemp -d)

    # FORCE: conf de caelestia íntegra, .bak incluido
    mkdir -p "$d/.config/caelestia/monitors/eDP-1" "$d/.config/caelestia/templates"
    printf '{"bar":1}\n' >"$d/.config/caelestia/shell.json"
    printf 'monitors viejos\n' >"$d/.config/caelestia/monitors.lua.bak"
    printf 'monitors\n' >"$d/.config/caelestia/monitors.lua"
    printf '{"scale":2}\n' >"$d/.config/caelestia/monitors/eDP-1/shell.json"
    printf '$fg\n' >"$d/.config/caelestia/templates/colors.scss"

    # FORCE: lo propio de quickshell, junto al clon upstream que NO entra
    mkdir -p "$d/.config/quickshell/modules" "$d/.config/quickshell/services"
    mkdir -p "$d/.config/quickshell/caelestia/build" "$d/.config/quickshell/caelestia/modules"
    printf '{"shell":1}\n' >"$d/.config/quickshell/config.json"
    printf 'import x\n' >"$d/.config/quickshell/modules/bar.qml"
    printf 'import y\n' >"$d/.config/quickshell/services/audio.qml"
    printf 'binario\n' >"$d/.config/quickshell/caelestia/build/big.o"
    printf 'import upstream\n' >"$d/.config/quickshell/caelestia/modules/bar.qml"
    printf '#!/bin/sh\nexec qs\n' >"$d/.config/quickshell/caelestia/start.sh"
    chmod +x "$d/.config/quickshell/caelestia/start.sh"

    # ALLOW con ruido alrededor
    mkdir -p "$d/.config/hypr/hypr_bak" "$d/.config/hypr/scripts"
    printf 'monitor=,preferred,auto,1\n' >"$d/.config/hypr/hyprland.conf"
    printf 'viejo\n' >"$d/.config/hypr/hyprland.conf.bak3"
    printf 'antiguo\n' >"$d/.config/hypr/hypr_bak/old.conf"
    printf 'echo hola\n' >"$d/.config/hypr/scripts/monitor.sh"

    mkdir -p "$d/.config/wallust/templates"
    printf 'backend = "full"\n' >"$d/.config/wallust/wallust.toml"
    printf '@define-color x\n' >"$d/.config/wallust/templates/colors-waybar.css"

    # DENY: secretos y rutas con espacios
    mkdir -p "$d/.config/gh" "$d/.config/Code/User"
    printf 'github.com:\n  oauth_token: xyz\n' >"$d/.config/gh/hosts.yml"
    printf 'trust\n' >"$d/.config/Code/Trust Tokens"
    printf '{"theme":"dark"}\n' >"$d/.config/Code/User/settings.json"

    # DENY: estado generado
    mkdir -p "$d/.local/share/wallpaper-app/previews"
    printf 'png\n' >"$d/.local/share/wallpaper-app/previews/a.png"

    # ALLOW con un symlink dentro
    mkdir -p "$d/.local/bin"
    printf '#!/bin/sh\necho hola\n' >"$d/.local/bin/script.sh"
    chmod +x "$d/.local/bin/script.sh"
    ln -s /usr/bin/ls "$d/.local/bin/enlace"

    # dotfile de la raíz
    printf 'export EDITOR=micro\n' >"$d/.bashrc"

    # la app de fondos, con su propio .gitignore
    mkdir -p "$d/proyectos/wallpaper-app/wallpaper_app" "$d/proyectos/wallpaper-app/__pycache__"
    printf '' >"$d/proyectos/wallpaper-app/wallpaper_app/__init__.py"
    printf 'def main(): pass\n' >"$d/proyectos/wallpaper-app/wallpaper_app/gui.py"
    printf '#!/bin/sh\necho instalando\n' >"$d/proyectos/wallpaper-app/install.sh"
    printf '__pycache__/\n*.pyc\n' >"$d/proyectos/wallpaper-app/.gitignore"
    printf 'basura\n' >"$d/proyectos/wallpaper-app/__pycache__/x.pyc"

    printf '%s\n' "$d"
}

# Huella del árbol capturado: rutas, tipos y contenido. Sirve para comprobar
# idempotencia entre dos corridas de sync.sh.
huella_repo() {
    local repo=$1
    {
        find "$repo/home" "$repo/apps" -mindepth 1 -printf '%P %y\n' 2>/dev/null | sort
        find "$repo/home" "$repo/apps" -type f -print0 2>/dev/null |
            sort -z | xargs -0 -r md5sum 2>/dev/null | awk '{print $1}'
    } | md5sum | awk '{print $1}'
}

# Imprime la ruta de un /etc/yum.repos.d falso con los mismos nombres que el
# real: 14 COPRs, RPMFusion, Chrome, VSCode, Opera, Azure y los de Fedora.
make_fake_repos_dir() {
    local d c
    d=$(mktemp -d)
    for c in alternateved:eza atim:lazydocker atim:lazygit \
        erikreider:SwayNotificationCenter errornointernet:packages \
        errornointernet:quickshell lihaohong:yazi opuk:bottom \
        phracek:PyCharm scottames:ghostty sdegler:hyprland \
        solopasha:hyprland tofik:nwg-shell wezfurlong:wezterm-nightly; do
        printf '[copr]\nenabled=1\n' >"$d/_copr:copr.fedorainfracloud.org:$c.repo"
    done
    for r in azure-cli google-chrome opera rpmfusion-free rpmfusion-free-updates \
        rpmfusion-nonfree rpmfusion-nonfree-updates rpmfusion-nonfree-nvidia-driver \
        rpmfusion-nonfree-steam vscode; do
        printf '[%s]\nenabled=1\n' "$r" >"$d/$r.repo"
    done
    for r in fedora fedora-updates fedora-updates-testing fedora-cisco-openh264; do
        printf '[%s]\nenabled=1\n' "$r" >"$d/$r.repo"
    done
    printf '%s\n' "$d"
}

# Imprime la ruta de un directorio-PATH con lo mínimo que sync.sh necesita,
# excluyendo las herramientas nombradas como argumentos. Sirve para probar de
# verdad el caso "la herramienta no está instalada" en una máquina que sí las
# tiene todas.
make_path_sin() {
    local d c excluida salta
    d=$(mktemp -d)
    for c in bash sh basename dirname sort grep awk tr find xargs rm cp mkdir \
        tail head wc stat mktemp cat ln sed cut printf env rsync md5sum \
        dnf rpm flatpak snap npm pipx cargo code git; do
        salta=0
        for excluida in "$@"; do
            [[ $c == "$excluida" ]] && salta=1
        done
        ((salta)) && continue
        [[ -x /usr/bin/$c ]] && ln -sf "/usr/bin/$c" "$d/$c"
    done
    printf '%s\n' "$d"
}
