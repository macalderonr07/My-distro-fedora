#!/usr/bin/env bash
# sync.sh: sistema -> repo. Fases dotfiles, app y clonefile.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
RAIZ=$PWD
source tests/lib/assert.sh
source tests/lib/fixture.sh

# Corre sync.sh contra un HOME falso y un repo vacío. Imprime "home repo".
_sync() {
    local home repo
    home=$(make_fake_home)
    repo=$(mktemp -d)
    # Un repo real trae sus manifiestos; el temporal también debe traerlos.
    mkdir -p "$repo/sources"
    cp "$RAIZ/sources/clone-extras.tsv" "$repo/sources/"
    "$RAIZ/sync.sh" --home="$home" --repo="$repo" "$@" >/dev/null 2>&1
    printf '%s %s\n' "$home" "$repo"
}

# --- FORCE: la conf de caelestia entra íntegra ---

test_caelestia_copied_whole() {
    local h r
    read -r h r < <(_sync --only=dotfiles)
    assert_file_exists "$r/home/.config/caelestia/monitors.lua.bak"
    assert_file_exists "$r/home/.config/caelestia/shell.json"
    assert_file_exists "$r/home/.config/caelestia/templates/colors.scss"
    rm -rf "$h" "$r"
}

test_monitor_json_copied() {
    local h r
    read -r h r < <(_sync --only=dotfiles)
    assert_file_exists "$r/home/.config/caelestia/monitors/eDP-1/shell.json"
    rm -rf "$h" "$r"
}

test_caelestia_file_count() {
    # El spec §11 fija el conteo: si cae, algo se está podando de más.
    local h r n
    read -r h r < <(_sync --only=dotfiles)
    n=$(find "$r/home/.config/caelestia" -type f | wc -l)
    assert_eq "5" "$n"
    rm -rf "$h" "$r"
}

test_quickshell_config_copied() {
    local h r
    read -r h r < <(_sync --only=dotfiles)
    assert_file_exists "$r/home/.config/quickshell/config.json"
    assert_file_exists "$r/home/.config/quickshell/modules/bar.qml"
    assert_file_exists "$r/home/.config/quickshell/services/audio.qml"
    rm -rf "$h" "$r"
}

# --- el clon upstream no entra ---

test_build_not_copied() {
    local h r
    read -r h r < <(_sync --only=dotfiles)
    assert_file_missing "$r/home/.config/quickshell/caelestia/build/big.o"
    rm -rf "$h" "$r"
}

test_upstream_clone_not_copied() {
    local h r
    read -r h r < <(_sync --only=dotfiles)
    assert_file_missing "$r/home/.config/quickshell/caelestia/modules/bar.qml"
    rm -rf "$h" "$r"
}

# --- ALLOW y ruido ---

test_hypr_conf_copied() {
    local h r
    read -r h r < <(_sync --only=dotfiles)
    assert_file_exists "$r/home/.config/hypr/hyprland.conf"
    assert_file_exists "$r/home/.config/hypr/scripts/monitor.sh"
    rm -rf "$h" "$r"
}

test_hypr_bak_not_copied() {
    local h r
    read -r h r < <(_sync --only=dotfiles)
    assert_file_missing "$r/home/.config/hypr/hyprland.conf.bak3"
    assert_file_missing "$r/home/.config/hypr/hypr_bak/old.conf"
    rm -rf "$h" "$r"
}

test_bashrc_copied() {
    local h r
    read -r h r < <(_sync --only=dotfiles)
    assert_file_exists "$r/home/.bashrc"
    rm -rf "$h" "$r"
}

test_vscode_user_settings_copied() {
    local h r
    read -r h r < <(_sync --only=dotfiles)
    assert_file_exists "$r/home/.config/Code/User/settings.json"
    rm -rf "$h" "$r"
}

# --- secretos ---

test_gh_hosts_not_copied() {
    local h r
    read -r h r < <(_sync --only=dotfiles)
    assert_file_missing "$r/home/.config/gh/hosts.yml"
    rm -rf "$h" "$r"
}

test_previews_not_copied() {
    local h r
    read -r h r < <(_sync --only=dotfiles)
    assert_file_missing "$r/home/.local/share/wallpaper-app/previews/a.png"
    rm -rf "$h" "$r"
}

# --- la app de fondos ---

test_app_vendored() {
    local h r
    read -r h r < <(_sync --only=app)
    assert_file_exists "$r/apps/wallpaper-app/wallpaper_app/__init__.py"
    assert_file_exists "$r/apps/wallpaper-app/install.sh"
    rm -rf "$h" "$r"
}

test_app_respects_own_gitignore() {
    local h r
    read -r h r < <(_sync --only=app)
    assert_file_missing "$r/apps/wallpaper-app/__pycache__/x.pyc"
    rm -rf "$h" "$r"
}

# --- el start.sh propio que vive dentro del clon ---

test_clone_extras_extracted() {
    local h r
    read -r h r < <(_sync --only=clonefile)
    assert_file_exists "$r/sources/clone-extras/.config/quickshell/caelestia/start.sh"
    rm -rf "$h" "$r"
}

test_clone_extras_keep_content() {
    local h r
    read -r h r < <(_sync --only=clonefile)
    assert_contains "$(cat "$r/sources/clone-extras/.config/quickshell/caelestia/start.sh" 2>/dev/null)" "exec qs"
    rm -rf "$h" "$r"
}

test_clone_extras_preserve_symlinks() {
    # Los tres enlaces de Caelestia/ son lo que conecta el modulo QML con la
    # conf del usuario: seguirlos en vez de copiarlos los rompe.
    local h r
    read -r h r < <(_sync --only=clonefile)
    assert_status 0 test -L "$r/sources/clone-extras/.config/quickshell/caelestia/Caelestia/Config"
    rm -rf "$h" "$r"
}

test_clone_extras_not_pruned_by_dotfiles() {
    # Viven fuera de home/ a proposito: podar_repo los borraria si estuvieran
    # dentro, porque el manifiesto deniega todo el clon.
    local h r
    read -r h r < <(_sync --only=clonefile)
    "$RAIZ/sync.sh" --home="$h" --repo="$r" --only=dotfiles >/dev/null 2>&1
    assert_file_exists "$r/sources/clone-extras/.config/quickshell/caelestia/start.sh"
    rm -rf "$h" "$r"
}

# --- Review Focus ---

test_space_path_not_copied() {
    # RF1: ".config/Code/Trust Tokens" existe en el HOME real.
    local h r
    read -r h r < <(_sync --only=dotfiles)
    assert_file_missing "$r/home/.config/Code/Trust Tokens"
    rm -rf "$h" "$r"
}

test_space_path_does_not_break_walk() {
    # RF1: el recorrido no debe partirse por un espacio; si lo hace, los
    # archivos posteriores del mismo directorio se pierden.
    local h r
    read -r h r < <(_sync --only=dotfiles)
    assert_file_exists "$r/home/.config/Code/User/settings.json"
    rm -rf "$h" "$r"
}

test_deleted_file_is_removed() {
    # RF2: sin esto el repo acumula configs muertas y el restore las repone.
    local h r
    read -r h r < <(_sync --only=dotfiles)
    assert_file_exists "$r/home/.config/hypr/hyprland.conf"
    rm -f "$h/.config/hypr/hyprland.conf"
    "$RAIZ/sync.sh" --home="$h" --repo="$r" --only=dotfiles >/dev/null 2>&1
    assert_file_missing "$r/home/.config/hypr/hyprland.conf"
    rm -rf "$h" "$r"
}

test_newly_denied_file_is_removed() {
    # RF2, variante: un archivo que deja de pasar el manifiesto también sale.
    local h r
    read -r h r < <(_sync --only=dotfiles)
    mv "$h/.config/hypr/hyprland.conf" "$h/.config/hypr/hyprland.conf.bak"
    "$RAIZ/sync.sh" --home="$h" --repo="$r" --only=dotfiles >/dev/null 2>&1
    assert_file_missing "$r/home/.config/hypr/hyprland.conf"
    assert_file_missing "$r/home/.config/hypr/hyprland.conf.bak"
    rm -rf "$h" "$r"
}

test_missing_allow_entry_ok() {
    # RF3: .config/waypaper está vacío y .config/matugen no existe.
    local h r
    h=$(make_fake_home)
    r=$(mktemp -d)
    assert_status 0 "$RAIZ/sync.sh" --home="$h" --repo="$r" --only=dotfiles
    rm -rf "$h" "$r"
}

test_missing_allow_entry_warns() {
    local h r out
    h=$(make_fake_home)
    r=$(mktemp -d)
    out=$("$RAIZ/sync.sh" --home="$h" --repo="$r" --only=dotfiles 2>&1 || true)
    assert_contains "$out" "waybar"
    rm -rf "$h" "$r"
}

test_symlink_stays_symlink() {
    # RF5: seguirlo arrastraría /usr/bin/ls al repo.
    local h r
    read -r h r < <(_sync --only=dotfiles)
    assert_status 0 test -L "$r/home/.local/bin/enlace"
    rm -rf "$h" "$r"
}

test_symlink_target_not_copied() {
    local h r tam
    read -r h r < <(_sync --only=dotfiles)
    tam=$(stat -c %s "$r/home/.local/bin/enlace" 2>/dev/null || echo 999999)
    assert_status 0 bash -c '(($1 < 100))' _ "$tam"
    rm -rf "$h" "$r"
}

# --- tope de tamaño ---

test_big_allow_file_is_skipped() {
    # .local/bin/agy es un ELF de 254 MB: no es configuracion y reventaria el
    # objetivo de < 50 MB del spec.
    local h r
    h=$(make_fake_home)
    r=$(mktemp -d)
    head -c 300000 /dev/zero >"$h/.local/bin/binario-gordo"
    "$RAIZ/sync.sh" --home="$h" --repo="$r" --only=dotfiles --max-file-size=100000 >/dev/null 2>&1
    assert_file_missing "$r/home/.local/bin/binario-gordo"
    rm -rf "$h" "$r"
}

test_big_allow_file_is_reported() {
    # Omitirlo en silencio es peor que no omitirlo: nadie sabria que falta.
    local h r out
    h=$(make_fake_home)
    r=$(mktemp -d)
    head -c 300000 /dev/zero >"$h/.local/bin/binario-gordo"
    out=$("$RAIZ/sync.sh" --home="$h" --repo="$r" --only=dotfiles --max-file-size=100000 2>&1)
    assert_contains "$out" "binario-gordo"
    rm -rf "$h" "$r"
}

test_small_file_passes_the_cap() {
    local h r
    h=$(make_fake_home)
    r=$(mktemp -d)
    "$RAIZ/sync.sh" --home="$h" --repo="$r" --only=dotfiles --max-file-size=100000 >/dev/null 2>&1
    assert_file_exists "$r/home/.local/bin/script.sh"
    rm -rf "$h" "$r"
}

test_force_file_is_exempt_from_cap() {
    # El spec dice "caelestia integro, sin excepciones": el tope no puede
    # convertirse en una segunda excepcion a FORCE.
    local h r
    h=$(make_fake_home)
    r=$(mktemp -d)
    head -c 300000 /dev/zero >"$h/.config/caelestia/recurso-grande.png"
    "$RAIZ/sync.sh" --home="$h" --repo="$r" --only=dotfiles --max-file-size=100000 >/dev/null 2>&1
    assert_file_exists "$r/home/.config/caelestia/recurso-grande.png"
    rm -rf "$h" "$r"
}

# --- modo seco e idempotencia ---

test_dry_run_writes_nothing() {
    local h r
    h=$(make_fake_home)
    r=$(mktemp -d)
    "$RAIZ/sync.sh" --home="$h" --repo="$r" --dry-run >/dev/null 2>&1
    assert_file_missing "$r/home"
    rm -rf "$h" "$r"
}

test_dry_run_reports_what_it_would_do() {
    local h r out
    h=$(make_fake_home)
    r=$(mktemp -d)
    out=$("$RAIZ/sync.sh" --home="$h" --repo="$r" --dry-run --only=dotfiles 2>&1)
    assert_contains "$out" "caelestia"
    rm -rf "$h" "$r"
}

test_sync_is_idempotent() {
    local h r a b
    read -r h r < <(_sync --only=dotfiles)
    a=$(huella_repo "$r")
    "$RAIZ/sync.sh" --home="$h" --repo="$r" --only=dotfiles >/dev/null 2>&1
    b=$(huella_repo "$r")
    assert_eq "$a" "$b"
    rm -rf "$h" "$r"
}

# --- interfaz de línea de comandos ---

test_unknown_flag_dies() {
    local h r
    h=$(make_fake_home)
    r=$(mktemp -d)
    assert_status 1 "$RAIZ/sync.sh" --home="$h" --repo="$r" --inventada
    rm -rf "$h" "$r"
}

test_unknown_flag_names_it() {
    local h r out
    h=$(make_fake_home)
    r=$(mktemp -d)
    out=$("$RAIZ/sync.sh" --home="$h" --repo="$r" --inventada 2>&1 || true)
    assert_contains "$out" "--inventada"
    rm -rf "$h" "$r"
}

test_unknown_phase_dies() {
    local h r
    h=$(make_fake_home)
    r=$(mktemp -d)
    assert_status 1 "$RAIZ/sync.sh" --home="$h" --repo="$r" --only=noexiste
    rm -rf "$h" "$r"
}

run_tests
