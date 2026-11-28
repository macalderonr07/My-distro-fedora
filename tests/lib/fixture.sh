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
    # Los tres enlaces propios que viven dentro del clon upstream.
    mkdir -p "$d/.config/quickshell/caelestia/Caelestia"
    ln -s "$d/.config/caelestia/Caelestia/Config" "$d/.config/quickshell/caelestia/Caelestia/Config"
    ln -s "$d/.config/quickshell/caelestia/modules" "$d/.config/quickshell/caelestia/Caelestia/Modules"
    ln -s "$d/.config/quickshell/caelestia/services" "$d/.config/quickshell/caelestia/Caelestia/Services"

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

# Imprime la ruta de un /etc falso con los archivos que el spec nombra como
# realmente modificados, más el grub de esta máquina (con UUID de LUKS) y el
# livesys que debe quedar fuera.
make_fake_etc() {
    local d
    d=$(mktemp -d)
    mkdir -p "$d/dnf" "$d/bluetooth" "$d/gdm" "$d/modprobe.d" \
        "$d/systemd/system" "$d/sysconfig" "$d/default"

    printf '[main]\nmax_parallel_downloads=5\nfastestmirror=True\ndefaultyes=True\n' \
        >"$d/dnf/dnf.conf"
    printf '[General]\n[Policy]\nAutoEnable=false\n' >"$d/bluetooth/main.conf"
    printf '[daemon]\nWaylandEnable=true\n' >"$d/gdm/custom.conf"
    printf 'options nvidia_drm modeset=1\n' >"$d/modprobe.d/nvidia.conf"
    printf '[Unit]\nDescription=auto-cpufreq\n' >"$d/systemd/system/auto-cpufreq.service"
    printf '[Unit]\nDescription=Ollama\n' >"$d/systemd/system/ollama.service"
    printf 'residuo del instalador\n' >"$d/sysconfig/livesys"

    cat >"$d/default/grub" <<'GRUB'
GRUB_TIMEOUT=5
GRUB_DEFAULT=saved
GRUB_CMDLINE_LINUX="rd.driver.blacklist=nouveau nvidia-drm.modeset=1 rd.luks.uuid=luks-985175ff-4fe9-4ad4-9734-7bb5142d9fb9 rhgb quiet"
GRUB_ENABLE_BLSCFG=true
GRUB
    printf '%s\n' "$d"
}

# Imprime la ruta de un directorio que es un clon de git con un commit.
make_fake_clone() {
    local d
    d=$(mktemp -d)
    git -C "$d" init -q
    git -C "$d" config user.email t@t
    git -C "$d" config user.name t
    printf 'contenido\n' >"$d/archivo.txt"
    git -C "$d" add -A
    git -C "$d" commit -qm "inicial"
    printf '%s\n' "$d"
}

# Imprime la ruta de un repo falso con las listas de paquetes que install.sh
# consume, incluyendo un COPR retirado y un paquete inexistente para poder
# comprobar que una baja no mata la instalación (Review Focus 4).
make_fake_repo_pkgs() {
    local d
    d=$(mktemp -d)
    mkdir -p "$d/packages/repos"

    printf '%s\n' solopasha/hyprland scottames/ghostty retirado/muerto \
        >"$d/packages/copr.txt"
    printf '[rpmfusion-free]\nenabled=1\n' >"$d/packages/repos/rpmfusion-free.repo"
    printf '[vscode]\nenabled=1\n' >"$d/packages/repos/vscode.repo"

    printf '%s\n' hyprland waybar paquete-fantasma ghostty \
        >"$d/packages/rpm-explicit.txt"
    printf '%s\n' md.obsidian.Obsidian com.spotify.Client >"$d/packages/flatpak.txt"
    printf 'dbeaver-ce classic\n' >"$d/packages/snap.txt"
    printf 'firebase-tools\n' >"$d/packages/npm-global.txt"
    printf 'pywal\n' >"$d/packages/pipx.txt"
    printf 'wayland-pipewire-idle-inhibit\n' >"$d/packages/cargo.txt"
    printf '%s\n' anthropic.claude-code dbaeumer.vscode-eslint \
        >"$d/packages/vscode-extensions.txt"
    : >"$d/packages/rpm-thirdparty.txt"
    printf '%s\n' bash systemd >"$d/packages/rpm-all.txt"

    printf '%s\n' "$d"
}

# Imprime la ruta de un repo falso con un árbol home/ listo para desplegar,
# incluyendo un symlink y los manifiestos de assets.
make_fake_repo_home() {
    local d
    d=$(mktemp -d)
    mkdir -p "$d/home/.config/hypr" "$d/home/.config/caelestia" "$d/home/.local/bin"
    mkdir -p "$d/assets" "$d/sources/clone-extras/.config/quickshell/caelestia"
    mkdir -p "$d/.githooks"
    printf '#!/bin/sh\nexit 0\n' >"$d/.githooks/pre-commit"

    printf 'monitor=,preferred,auto,1\n' >"$d/home/.config/hypr/hyprland.conf"
    printf '{"bar":1}\n' >"$d/home/.config/caelestia/shell.json"
    printf 'monitors viejos\n' >"$d/home/.config/caelestia/monitors.lua.bak"
    printf '#!/bin/sh\necho hola\n' >"$d/home/.local/bin/script.sh"
    chmod +x "$d/home/.local/bin/script.sh"
    ln -s /usr/bin/ls "$d/home/.local/bin/enlace"
    printf 'export EDITOR=micro\n' >"$d/home/.bashrc"

    # Esto NO lo despliega la fase 3: es trabajo de la fase 5, tras clonar.
    printf '#!/bin/sh\nexec qs\n' >"$d/sources/clone-extras/.config/quickshell/caelestia/start.sh"

    printf 'JetBrainsMonoNerd\tzip\thttps://example.com/JetBrainsMono.zip\t.local/share/fonts/JetBrainsMonoNerd\n' >"$d/assets/fonts.tsv"
    printf 'MaterialSymbols\tmanual\thttps://fonts.google.com/icons\t.local/share/fonts/MaterialSymbols\n' >>"$d/assets/fonts.tsv"
    printf 'Flat-Remix-GTK-Blue-Dark\tgit\thttps://example.com/flat-remix-gtk.git\t.themes/Flat-Remix-GTK-Blue-Dark\n' >"$d/assets/themes.tsv"
    printf 'Bibata-Modern-Ice\tmanual\thttps://example.com/bibata\t.icons/Bibata-Modern-Ice\n' >>"$d/assets/themes.tsv"

    printf '%s\n' "$d"
}

# Imprime la ruta de un repo falso con los manifiestos de upstream, un parche,
# los extras de clon y la app de fondos vendorizada.
make_fake_repo_sources() {
    local d
    d=$(mktemp -d)
    mkdir -p "$d/sources/patches" "$d/apps/wallpaper-app/wallpaper_app"
    mkdir -p "$d/sources/clone-extras/.config/quickshell/caelestia/Caelestia"

    # Dos clones: uno con build cmake, otro con parche y build make.
    {
        printf '# comentario\n'
        printf 'https://github.com/caelestia-dots/shell.git\tfbb3d1be07\t.config/quickshell/caelestia\tcmake -B build\n'
        printf 'https://github.com/rhgndf/ms912x.git\tb502d3f2d7\tms912x\tmake\n'
        printf 'https://github.com/x/sin-build.git\t0123456789\tsin-build\t-\n'
    } >"$d/sources/upstream.tsv"

    printf 'diff --git a/x.c b/x.c\n--- a/x.c\n+++ b/x.c\n' >"$d/sources/patches/ms912x.patch"

    printf '#!/bin/sh\nexec qs\n' >"$d/sources/clone-extras/.config/quickshell/caelestia/start.sh"
    ln -s /tmp/destino-config "$d/sources/clone-extras/.config/quickshell/caelestia/Caelestia/Config"

    printf '' >"$d/apps/wallpaper-app/wallpaper_app/__init__.py"
    printf 'def main(): pass\n' >"$d/apps/wallpaper-app/wallpaper_app/gui.py"
    # Su instalador real deja una marca, para poder comprobar que corrio.
    printf '#!/bin/sh\ntouch "$HOME/.marca-instalador-app"\n' >"$d/apps/wallpaper-app/install.sh"
    chmod +x "$d/apps/wallpaper-app/install.sh"

    printf '%s\n' "$d"
}

# Imprime la ruta de un repo falso con system/etc, las unidades del timer y
# unidades de usuario capturadas.
make_fake_repo_system() {
    local d
    d=$(mktemp -d)
    mkdir -p "$d/system/etc/dnf" "$d/system/etc/bluetooth" "$d/system/etc/default"
    mkdir -p "$d/system/etc/systemd/system" "$d/assets/systemd-user"
    mkdir -p "$d/home/.config/systemd/user"

    printf '[main]\nmax_parallel_downloads=5\n' >"$d/system/etc/dnf/dnf.conf"
    printf '[Policy]\nAutoEnable=false\n' >"$d/system/etc/bluetooth/main.conf"
    printf '[Unit]\nDescription=auto-cpufreq\n' >"$d/system/etc/systemd/system/auto-cpufreq.service"
    printf '[Unit]\nDescription=Ollama\n' >"$d/system/etc/systemd/system/ollama.service"
    printf '# PLANTILLA\nGRUB_CMDLINE_LINUX="rd.luks.uuid=luks-__LUKS_UUID__"\n# grub2-mkconfig\n' \
        >"$d/system/etc/default/grub.template"

    printf '[Unit]\nDescription=Aether\n[Install]\nWantedBy=default.target\n' \
        >"$d/home/.config/systemd/user/aether.service"
    printf '[Slice]\n' >"$d/home/.config/systemd/user/aether.slice"

    cp "$PWD/assets/systemd-user/distro-sync.service" "$d/assets/systemd-user/" 2>/dev/null || true
    cp "$PWD/assets/systemd-user/distro-sync.timer" "$d/assets/systemd-user/" 2>/dev/null || true

    printf '%s\n' "$d"
}
