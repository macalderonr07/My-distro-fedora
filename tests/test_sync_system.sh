#!/usr/bin/env bash
# sync.sh, fases system, upstream, scan y report.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
RAIZ=$PWD
source tests/lib/assert.sh
source tests/lib/fixture.sh

# Corre una fase contra un /etc falso. Imprime "home repo etc".
_sync_sys() {
    local fase=$1 home repo etc
    shift
    home=$(make_fake_home)
    repo=$(mktemp -d)
    etc=$(make_fake_etc)
    "$RAIZ/sync.sh" --home="$home" --repo="$repo" --etc-dir="$etc" \
        --only="$fase" "$@" >/dev/null 2>&1
    printf '%s %s %s\n' "$home" "$repo" "$etc"
}

# --- fase system: /etc ---

test_dnf_conf_copied() {
    local h r e
    read -r h r e < <(_sync_sys system)
    assert_file_exists "$r/system/etc/dnf/dnf.conf"
    rm -rf "$h" "$r" "$e"
}

test_bluetooth_conf_copied() {
    local h r e
    read -r h r e < <(_sync_sys system)
    assert_contains "$(cat "$r/system/etc/bluetooth/main.conf" 2>/dev/null)" "AutoEnable=false"
    rm -rf "$h" "$r" "$e"
}

test_gdm_and_units_copied() {
    # Sin GDM no hay sesión de Hyprland que arrancar.
    local h r e
    read -r h r e < <(_sync_sys system)
    assert_file_exists "$r/system/etc/gdm/custom.conf"
    assert_file_exists "$r/system/etc/systemd/system/auto-cpufreq.service"
    assert_file_exists "$r/system/etc/systemd/system/ollama.service"
    assert_file_exists "$r/system/etc/modprobe.d/nvidia.conf"
    rm -rf "$h" "$r" "$e"
}

test_livesys_excluded() {
    # Residuo del instalador de la ISO, no configuración.
    local h r e
    read -r h r e < <(_sync_sys system)
    assert_file_missing "$r/system/etc/sysconfig/livesys"
    rm -rf "$h" "$r" "$e"
}

# --- fase system: GRUB ---

test_grub_saved_as_template() {
    # El nombre importa: install.sh nunca aplica un .template.
    local h r e
    read -r h r e < <(_sync_sys system)
    assert_file_exists "$r/system/etc/default/grub.template"
    assert_file_missing "$r/system/etc/default/grub"
    rm -rf "$h" "$r" "$e"
}

test_grub_luks_uuid_redacted() {
    local h r e contenido
    read -r h r e < <(_sync_sys system)
    contenido=$(cat "$r/system/etc/default/grub.template" 2>/dev/null)
    assert_contains "$contenido" "__LUKS_UUID__"
    rm -rf "$h" "$r" "$e"
}

test_grub_no_real_uuid_leaks() {
    # Tras reinstalar el UUID es otro: dejarlo escrito es un sistema que no
    # arranca, y además es un dato de esta instalación en un repo público.
    local h r e contenido
    read -r h r e < <(_sync_sys system)
    contenido=$(cat "$r/system/etc/default/grub.template" 2>/dev/null)
    assert_not_contains "$contenido" "985175ff"
    rm -rf "$h" "$r" "$e"
}

test_grub_keeps_nvidia_args() {
    # Lo que SÍ es portable entre instalaciones debe sobrevivir.
    local h r e contenido
    read -r h r e < <(_sync_sys system)
    contenido=$(cat "$r/system/etc/default/grub.template" 2>/dev/null)
    assert_contains "$contenido" "nvidia-drm.modeset=1"
    assert_contains "$contenido" "blacklist=nouveau"
    rm -rf "$h" "$r" "$e"
}

test_grub_template_explains_itself() {
    # Quien lo lea dentro de un año tiene que saber que no se aplica solo.
    local h r e contenido
    read -r h r e < <(_sync_sys system)
    contenido=$(cat "$r/system/etc/default/grub.template" 2>/dev/null)
    assert_contains "$contenido" "grub2-mkconfig"
    rm -rf "$h" "$r" "$e"
}

test_missing_etc_file_does_not_abort() {
    local h r e
    h=$(make_fake_home)
    r=$(mktemp -d)
    e=$(mktemp -d) # /etc vacío
    assert_status 0 "$RAIZ/sync.sh" --home="$h" --repo="$r" --etc-dir="$e" --only=system
    rm -rf "$h" "$r" "$e"
}

test_system_dry_run_writes_nothing() {
    local h r e
    h=$(make_fake_home)
    r=$(mktemp -d)
    e=$(make_fake_etc)
    "$RAIZ/sync.sh" --home="$h" --repo="$r" --etc-dir="$e" --only=system --dry-run >/dev/null 2>&1
    assert_file_missing "$r/system"
    rm -rf "$h" "$r" "$e"
}

# --- sources/upstream.tsv ---

test_upstream_tsv_exists() {
    assert_file_exists sources/upstream.tsv
}

test_upstream_has_8_rows() {
    assert_eq "8" "$(grep -cv '^#' sources/upstream.tsv)"
}

test_upstream_has_four_columns() {
    local malas
    malas=$(awk -F'\t' '!/^#/ && NF != 4 {n++} END {print n + 0}' sources/upstream.tsv)
    assert_eq "0" "$malas"
}

test_upstream_commits_pinned() {
    # Un clon sin commit fijado reproduce un main que puede estar roto.
    local sin_fijar
    sin_fijar=$(awk -F'\t' '!/^#/ && $2 !~ /^[0-9a-f]{7,40}$/ {n++} END {print n + 0}' \
        sources/upstream.tsv)
    assert_eq "0" "$sin_fijar"
}

test_upstream_caelestia_shell_pinned() {
    assert_contains "$(grep 'caelestia-dots/shell' sources/upstream.tsv)" "fbb3d1be"
}

test_upstream_has_all_eight_repos() {
    local contenido
    contenido=$(cat sources/upstream.tsv)
    assert_contains "$contenido" "caelestia-dots/shell"
    assert_contains "$contenido" "caelestia-dots/caelestia"
    assert_contains "$contenido" "caelestia-dots/cli"
    assert_contains "$contenido" "quickshell"
    assert_contains "$contenido" "auto-cpufreq"
    assert_contains "$contenido" "envycontrol"
    assert_contains "$contenido" "linux-wallpaperengine"
    assert_contains "$contenido" "ms912x"
}

test_upstream_build_commands_present() {
    # Los builds reales verificados: 3 cmake, 1 make, 2 pip, 1 installer, 1 sin build.
    local contenido
    contenido=$(cat sources/upstream.tsv)
    assert_contains "$contenido" "cmake"
    assert_contains "$contenido" "make"
}

# --- fase upstream ---

test_upstream_phase_updates_commit() {
    # Fija el commit que hoy funciona, no el que había cuando se escribió el TSV.
    local h r clon esperado obtenido
    h=$(make_fake_home)
    r=$(mktemp -d)
    clon=$(make_fake_clone)
    mkdir -p "$r/sources"
    esperado=$(git -C "$clon" rev-parse HEAD)
    printf 'https://example.com/x.git\t0000000\t%s\tmake\n' "${clon#/}" >"$r/sources/upstream.tsv"
    "$RAIZ/sync.sh" --home=/ --repo="$r" --only=upstream >/dev/null 2>&1
    obtenido=$(awk -F'\t' '{print $2}' "$r/sources/upstream.tsv")
    assert_eq "${esperado:0:10}" "$obtenido"
    rm -rf "$h" "$r" "$clon"
}


test_upstream_phase_warns_on_missing_clone() {
    local h r out
    h=$(make_fake_home)
    r=$(mktemp -d)
    mkdir -p "$r/sources"
    printf 'https://example.com/x.git\t0000000\tno/existe/aqui\tmake\n' >"$r/sources/upstream.tsv"
    out=$("$RAIZ/sync.sh" --home="$h" --repo="$r" --only=upstream 2>&1 || true)
    assert_contains "$out" "no/existe/aqui"
    rm -rf "$h" "$r"
}

# --- parches de los clones ---

test_upstream_phase_saves_patch() {
    # ms912x tiene un parche real de 10 lineas que adapta el driver a la API
    # DRM del kernel nuevo. Un git checkout a secas lo descarta y el modulo no
    # compila: el restore produciria un driver de video roto, en silencio.
    local h r clon
    h=$(make_fake_home)
    r=$(mktemp -d)
    clon=$(make_fake_clone)
    printf 'linea parcheada\n' >>"$clon/archivo.txt"
    mkdir -p "$r/sources"
    printf 'https://example.com/ms912x.git\t0000000\t%s\tmake\n' "${clon#/}" >"$r/sources/upstream.tsv"
    "$RAIZ/sync.sh" --home=/ --repo="$r" --only=upstream >/dev/null 2>&1
    assert_file_exists "$r/sources/patches/ms912x.patch"
    assert_contains "$(cat "$r/sources/patches/ms912x.patch" 2>/dev/null)" "linea parcheada"
    rm -rf "$h" "$r" "$clon"
}

test_upstream_phase_no_patch_when_clean() {
    local h r clon
    h=$(make_fake_home)
    r=$(mktemp -d)
    clon=$(make_fake_clone)
    mkdir -p "$r/sources"
    printf 'https://example.com/limpio.git\t0000000\t%s\tmake\n' "${clon#/}" >"$r/sources/upstream.tsv"
    "$RAIZ/sync.sh" --home=/ --repo="$r" --only=upstream >/dev/null 2>&1
    assert_file_missing "$r/sources/patches/limpio.patch"
    rm -rf "$h" "$r" "$clon"
}

test_upstream_distinguishes_modified_from_untracked() {
    # Un archivo sin seguimiento no se pierde en un checkout; uno modificado si.
    # Avisar igual de los dos convierte el aviso en ruido.
    local h r clon out
    h=$(make_fake_home)
    r=$(mktemp -d)
    clon=$(make_fake_clone)
    printf 'nuevo\n' >"$clon/sin-seguimiento.txt"
    mkdir -p "$r/sources"
    printf 'https://example.com/x.git\t0000000\t%s\tmake\n' "${clon#/}" >"$r/sources/upstream.tsv"
    out=$("$RAIZ/sync.sh" --home=/ --repo="$r" --only=upstream 2>&1 || true)
    assert_contains "$out" "sin seguimiento"
    assert_not_contains "$out" "modificaciones sin commitear"
    rm -rf "$h" "$r" "$clon"
}

test_upstream_warns_on_real_modification() {
    local h r clon out
    h=$(make_fake_home)
    r=$(mktemp -d)
    clon=$(make_fake_clone)
    printf 'parche\n' >>"$clon/archivo.txt"
    mkdir -p "$r/sources"
    printf 'https://example.com/x.git\t0000000\t%s\tmake\n' "${clon#/}" >"$r/sources/upstream.tsv"
    out=$("$RAIZ/sync.sh" --home=/ --repo="$r" --only=upstream 2>&1 || true)
    assert_contains "$out" "modificaciones sin commitear"
    rm -rf "$h" "$r" "$clon"
}

# --- extras dentro de los clones ---

test_clone_extras_tsv_lists_symlinks() {
    local contenido
    contenido=$(grep -v '^#' sources/clone-extras.tsv)
    assert_contains "$contenido" "caelestia/start.sh"
    assert_contains "$contenido" "Caelestia/Config"
    assert_contains "$contenido" "Caelestia/Modules"
    assert_contains "$contenido" "Caelestia/Services"
}

# --- assets ---

test_fonts_tsv_exists() {
    assert_file_exists assets/fonts.tsv
}

test_fonts_tsv_has_four_columns() {
    local malas
    malas=$(awk -F'\t' '!/^#/ && NF != 4 {n++} END {print n + 0}' assets/fonts.tsv)
    assert_eq "0" "$malas"
}

test_fonts_tsv_lists_real_fonts() {
    local contenido
    contenido=$(cat assets/fonts.tsv)
    assert_contains "$contenido" "JetBrainsMonoNerd"
    assert_contains "$contenido" "FantasqueSansMono"
    assert_contains "$contenido" "MaterialSymbols"
    assert_contains "$contenido" "VictorMono"
}

test_fonts_tsv_skips_empty_dir() {
    # .local/share/fonts/FantasqueSansMonoNerd está vacío en el sistema real.
    # Solo las filas de datos: los comentarios del TSV sí la mencionan, para
    # explicar por qué no está.
    local n
    n=$(grep -v '^#' assets/fonts.tsv | grep -c 'FantasqueSansMonoNerd' || true)
    assert_eq "0" "$n"
}

test_themes_tsv_lists_real_themes() {
    local contenido
    contenido=$(cat assets/themes.tsv)
    assert_contains "$contenido" "Flat-Remix-GTK-Blue-Dark"
    assert_contains "$contenido" "Flat-Remix-Blue-Dark"
    assert_contains "$contenido" "Bibata-Modern-Ice"
}

# --- fase scan ---

test_scan_passes_on_clean_repo() {
    local h r
    h=$(make_fake_home)
    r=$(mktemp -d)
    printf 'nada que ver\n' >"$r/archivo.txt"
    assert_status 0 "$RAIZ/sync.sh" --home="$h" --repo="$r" --only=scan
    rm -rf "$h" "$r"
}

test_scan_aborts_on_token() {
    local h r
    h=$(make_fake_home)
    r=$(mktemp -d)
    mkdir -p "$r/home/.config/caelestia"
    printf 'k=%s\n' "gh""p_0123456789abcdefghijABCDEFGHIJ0123" \
        >"$r/home/.config/caelestia/shell.json"
    assert_status 1 "$RAIZ/sync.sh" --home="$h" --repo="$r" --only=scan
    rm -rf "$h" "$r"
}

test_scan_names_the_file() {
    local h r out
    h=$(make_fake_home)
    r=$(mktemp -d)
    mkdir -p "$r/home/.config/hypr"
    printf 'k=%s\n' "gh""p_0123456789abcdefghijABCDEFGHIJ0123" >"$r/home/.config/hypr/x.conf"
    out=$("$RAIZ/sync.sh" --home="$h" --repo="$r" --only=scan 2>&1 || true)
    assert_contains "$out" "x.conf"
    rm -rf "$h" "$r"
}

# --- fase report ---

test_report_prints_size() {
    local h r out
    h=$(make_fake_home)
    r=$(mktemp -d)
    out=$("$RAIZ/sync.sh" --home="$h" --repo="$r" --only=report 2>&1 || true)
    assert_contains "$out" "tamaño"
    rm -rf "$h" "$r"
}

test_report_prints_file_count() {
    local h r out
    h=$(make_fake_home)
    r=$(mktemp -d)
    mkdir -p "$r/home"
    printf 'x\n' >"$r/home/a.conf"
    out=$("$RAIZ/sync.sh" --home="$h" --repo="$r" --only=report 2>&1 || true)
    assert_contains "$out" "archivo"
    rm -rf "$h" "$r"
}

run_tests
