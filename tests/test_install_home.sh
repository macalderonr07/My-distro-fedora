#!/usr/bin/env bash
# install.sh, fases 3 (home) y 4 (assets).
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
RAIZ=$PWD
source tests/lib/assert.sh
source tests/lib/fixture.sh

# Corre fases contra un HOME falso. Imprime "home repo log".
_inst_home() {
    local fases=$1 home repo log
    shift
    home=$(mktemp -d)
    repo=$(make_fake_repo_home)
    log=$(mktemp)
    STUB_LOG="$log" PATH="$RAIZ/tests/stubs-install:$PATH" DISTRO_PRIV_CMD="" \
        "$RAIZ/install.sh" --home="$home" --repo="$repo" --only="$fases" --yes \
        "$@" >/dev/null 2>&1
    printf '%s %s %s\n' "$home" "$repo" "$log"
}

# --- fase 3: despliegue ---

test_deploys_caelestia() {
    local h r l
    read -r h r l < <(_inst_home 3)
    assert_file_exists "$h/.config/caelestia/shell.json"
    assert_file_exists "$h/.config/caelestia/monitors.lua.bak"
    rm -rf "$h" "$r" "$l"
}

test_deploys_hypr_and_bashrc() {
    local h r l
    read -r h r l < <(_inst_home 3)
    assert_file_exists "$h/.config/hypr/hyprland.conf"
    assert_file_exists "$h/.bashrc"
    rm -rf "$h" "$r" "$l"
}

test_preserves_exec_bit() {
    # Un script de .local/bin sin permiso de ejecución no sirve de nada.
    local h r l
    read -r h r l < <(_inst_home 3)
    assert_status 0 test -x "$h/.local/bin/script.sh"
    rm -rf "$h" "$r" "$l"
}

test_preserves_symlinks() {
    local h r l
    read -r h r l < <(_inst_home 3)
    assert_status 0 test -L "$h/.local/bin/enlace"
    rm -rf "$h" "$r" "$l"
}

test_does_not_deploy_clone_extras() {
    # Son trabajo de la fase 5: el directorio del clon todavia no existe.
    local h r l
    read -r h r l < <(_inst_home 3)
    assert_file_missing "$h/.config/quickshell/caelestia/start.sh"
    rm -rf "$h" "$r" "$l"
}

test_does_not_deploy_sources_dir() {
    local h r l
    read -r h r l < <(_inst_home 3)
    assert_file_missing "$h/sources"
    rm -rf "$h" "$r" "$l"
}

# --- respaldo ---

test_backs_up_before_overwrite() {
    local h r l viejo
    h=$(mktemp -d)
    r=$(make_fake_repo_home)
    l=$(mktemp)
    mkdir -p "$h/.config/hypr"
    printf 'configuracion vieja\n' >"$h/.config/hypr/hyprland.conf"
    STUB_LOG="$l" PATH="$RAIZ/tests/stubs-install:$PATH" DISTRO_PRIV_CMD="" \
        "$RAIZ/install.sh" --home="$h" --repo="$r" --only=3 --yes >/dev/null 2>&1
    viejo=$(find "$h/.distro-backup" -name hyprland.conf 2>/dev/null | head -1)
    assert_contains "$(cat "$viejo" 2>/dev/null)" "configuracion vieja"
    rm -rf "$h" "$r" "$l"
}

test_backup_dir_is_dated() {
    local h r l
    h=$(mktemp -d)
    r=$(make_fake_repo_home)
    l=$(mktemp)
    mkdir -p "$h/.config/hypr"
    printf 'vieja\n' >"$h/.config/hypr/hyprland.conf"
    STUB_LOG="$l" PATH="$RAIZ/tests/stubs-install:$PATH" DISTRO_PRIV_CMD="" \
        "$RAIZ/install.sh" --home="$h" --repo="$r" --only=3 --yes >/dev/null 2>&1
    assert_eq "1" "$(find "$h/.distro-backup" -maxdepth 1 -mindepth 1 -type d -regextype posix-extended -regex '.*/[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{6}' 2>/dev/null | wc -l)"
    rm -rf "$h" "$r" "$l"
}

test_backup_dir_reported() {
    local h r l out
    h=$(mktemp -d)
    r=$(make_fake_repo_home)
    l=$(mktemp)
    mkdir -p "$h/.config/hypr"
    printf 'vieja\n' >"$h/.config/hypr/hyprland.conf"
    out=$(STUB_LOG="$l" PATH="$RAIZ/tests/stubs-install:$PATH" DISTRO_PRIV_CMD="" \
        "$RAIZ/install.sh" --home="$h" --repo="$r" --only=3 --yes 2>&1 || true)
    assert_contains "$out" ".distro-backup"
    rm -rf "$h" "$r" "$l"
}

test_no_backup_dir_on_clean_home() {
    # Un HOME limpio no tiene nada que respaldar: crear el directorio igual
    # llena ~/.distro-backup de carpetas vacias en cada restore.
    local h r l
    read -r h r l < <(_inst_home 3)
    assert_file_missing "$h/.distro-backup"
    rm -rf "$h" "$r" "$l"
}

test_home_is_idempotent() {
    local h r l n
    read -r h r l < <(_inst_home 3)
    STUB_LOG="$l" PATH="$RAIZ/tests/stubs-install:$PATH" DISTRO_PRIV_CMD="" \
        "$RAIZ/install.sh" --home="$h" --repo="$r" --only=3 --yes >/dev/null 2>&1
    # La segunda corrida respalda lo que ella misma puso, pero no debe
    # duplicar ni romper nada.
    n=$(find "$h/.config/caelestia" -type f | wc -l)
    assert_eq "2" "$n"
    rm -rf "$h" "$r" "$l"
}

test_dry_run_deploys_nothing() {
    local h r l
    read -r h r l < <(_inst_home 3 --dry-run)
    assert_file_missing "$h/.config"
    rm -rf "$h" "$r" "$l"
}

test_sets_hooks_path() {
    # Sin core.hooksPath, el porton antisecretos del repo no corre.
    local h r l
    read -r h r l < <(_inst_home 3)
    assert_contains "$(cat "$l")" "core.hooksPath"
    rm -rf "$h" "$r" "$l"
}

# --- fase 4: assets ---

test_font_zip_downloaded() {
    local h r l
    read -r h r l < <(_inst_home 4)
    assert_contains "$(cat "$l")" "JetBrainsMono.zip"
    rm -rf "$h" "$r" "$l"
}

test_font_extracted_to_destination() {
    local h r l
    read -r h r l < <(_inst_home 4)
    assert_contains "$(cat "$l")" ".local/share/fonts/JetBrainsMonoNerd"
    rm -rf "$h" "$r" "$l"
}

test_manual_font_is_not_downloaded() {
    local h r l
    read -r h r l < <(_inst_home 4)
    assert_not_contains "$(cat "$l")" "fonts.google.com"
    rm -rf "$h" "$r" "$l"
}

test_manual_font_prints_instruction() {
    # El spec (objetivo 2) pide inventario honesto de lo no automatizable.
    local h r l out
    h=$(mktemp -d)
    r=$(make_fake_repo_home)
    l=$(mktemp)
    out=$(STUB_LOG="$l" PATH="$RAIZ/tests/stubs-install:$PATH" DISTRO_PRIV_CMD="" \
        "$RAIZ/install.sh" --home="$h" --repo="$r" --only=4 --yes 2>&1 || true)
    assert_contains "$out" "MaterialSymbols"
    assert_contains "$out" "fonts.google.com"
    rm -rf "$h" "$r" "$l"
}

test_theme_cloned() {
    local h r l
    read -r h r l < <(_inst_home 4)
    assert_contains "$(cat "$l")" "flat-remix-gtk.git"
    rm -rf "$h" "$r" "$l"
}

test_fc_cache_called() {
    local h r l
    read -r h r l < <(_inst_home 4)
    assert_contains "$(cat "$l")" "fc-cache"
    rm -rf "$h" "$r" "$l"
}

test_missing_fonts_tsv_warns() {
    local h r l out
    h=$(mktemp -d)
    r=$(make_fake_repo_home)
    l=$(mktemp)
    rm -f "$r/assets/fonts.tsv"
    out=$(STUB_LOG="$l" PATH="$RAIZ/tests/stubs-install:$PATH" DISTRO_PRIV_CMD="" \
        "$RAIZ/install.sh" --home="$h" --repo="$r" --only=4 --yes 2>&1 || true)
    assert_contains "$out" "fonts.tsv"
    rm -rf "$h" "$r" "$l"
}

test_assets_dry_run_downloads_nothing() {
    local h r l
    read -r h r l < <(_inst_home 4 --dry-run)
    assert_eq "0" "$(wc -l < "$l")"
    rm -rf "$h" "$r" "$l"
}

run_tests
