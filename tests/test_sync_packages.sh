#!/usr/bin/env bash
# sync.sh, fase packages: el inventario de las seis fuentes de paquetes más
# los repos de terceros. Corre contra stubs: nada de red.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
RAIZ=$PWD
source tests/lib/assert.sh
source tests/lib/fixture.sh

# Corre la fase packages con los stubs al frente del PATH. Imprime "home repo repos".
_sync_pkg() {
    local home repo repos
    home=$(make_fake_home)
    repo=$(mktemp -d)
    repos=$(make_fake_repos_dir)
    PATH="$RAIZ/tests/stubs:$PATH" \
        "$RAIZ/sync.sh" --home="$home" --repo="$repo" --repos-dir="$repos" \
        --only=packages "$@" >/dev/null 2>&1
    printf '%s %s %s\n' "$home" "$repo" "$repos"
}

# --- COPRs ---

test_copr_format() {
    local h r d
    read -r h r d < <(_sync_pkg)
    assert_contains "$(cat "$r/packages/copr.txt" 2>/dev/null)" "solopasha/hyprland"
    rm -rf "$h" "$r" "$d"
}

test_copr_count() {
    # El sistema real tiene 14.
    local h r d n
    read -r h r d < <(_sync_pkg)
    n=$(grep -c . "$r/packages/copr.txt" 2>/dev/null || echo 0)
    assert_eq "14" "$n"
    rm -rf "$h" "$r" "$d"
}

test_copr_has_no_prefix_junk() {
    # "copr:copr.fedorainfracloud.org:x:y" no sirve para `dnf copr enable`.
    local h r d
    read -r h r d < <(_sync_pkg)
    assert_not_contains "$(cat "$r/packages/copr.txt" 2>/dev/null)" "fedorainfracloud"
    rm -rf "$h" "$r" "$d"
}

# --- repos de terceros ---

test_third_party_repos_copied() {
    local h r d
    read -r h r d < <(_sync_pkg)
    assert_file_exists "$r/packages/repos/rpmfusion-free.repo"
    assert_file_exists "$r/packages/repos/vscode.repo"
    assert_file_exists "$r/packages/repos/google-chrome.repo"
    rm -rf "$h" "$r" "$d"
}

test_fedora_repos_skipped() {
    # Los repos de Fedora ya vienen en la ISO: copiarlos solo añade ruido.
    local h r d
    read -r h r d < <(_sync_pkg)
    assert_file_missing "$r/packages/repos/fedora.repo"
    assert_file_missing "$r/packages/repos/fedora-updates.repo"
    rm -rf "$h" "$r" "$d"
}

test_copr_repos_not_copied_as_files() {
    # Los COPRs se reponen con `dnf copr enable`, no copiando su .repo.
    local h r d n
    read -r h r d < <(_sync_pkg)
    n=$(find "$r/packages/repos" -name '_copr*' 2>/dev/null | wc -l)
    assert_eq "0" "$n"
    rm -rf "$h" "$r" "$d"
}

# --- las seis fuentes ---

test_rpm_explicit_written() {
    local h r d
    read -r h r d < <(_sync_pkg)
    assert_contains "$(cat "$r/packages/rpm-explicit.txt" 2>/dev/null)" "hyprland"
    rm -rf "$h" "$r" "$d"
}

test_rpm_all_written() {
    local h r d
    read -r h r d < <(_sync_pkg)
    assert_contains "$(cat "$r/packages/rpm-all.txt" 2>/dev/null)" "systemd"
    rm -rf "$h" "$r" "$d"
}

test_thirdparty_list_excludes_base() {
    # El repo con nombre de hash es el de la ISO: sus paquetes son base, no
    # terceros, y meterlos en la lista crítica la vuelve inútil.
    local h r d contenido
    read -r h r d < <(_sync_pkg)
    contenido=$(cat "$r/packages/rpm-thirdparty.txt" 2>/dev/null)
    assert_contains "$contenido" "xorg-x11-drv-nvidia"
    assert_not_contains "$contenido" "kernel"
    assert_not_contains "$contenido" "bash"
    rm -rf "$h" "$r" "$d"
}

test_flatpak_list() {
    local h r d
    read -r h r d < <(_sync_pkg)
    assert_contains "$(cat "$r/packages/flatpak.txt" 2>/dev/null)" "md.obsidian.Obsidian"
    rm -rf "$h" "$r" "$d"
}

test_flatpak_no_dupes() {
    # pupgui2 aparece dos veces en la salida real de flatpak list.
    local h r d n
    read -r h r d < <(_sync_pkg)
    n=$(grep -c 'pupgui2' "$r/packages/flatpak.txt" 2>/dev/null || echo 0)
    assert_eq "1" "$n"
    rm -rf "$h" "$r" "$d"
}

test_snap_list_names_only() {
    local h r d contenido
    read -r h r d < <(_sync_pkg)
    contenido=$(cat "$r/packages/snap.txt" 2>/dev/null)
    assert_contains "$contenido" "dbeaver-ce"
    # La cabecera de `snap list` no es un paquete.
    assert_not_contains "$contenido" "Name"
    assert_not_contains "$contenido" "Tracking"
    rm -rf "$h" "$r" "$d"
}

test_snap_classic_marked() {
    # Sin la marca, `snap install dbeaver-ce` falla pidiendo --classic.
    local h r d
    read -r h r d < <(_sync_pkg)
    assert_contains "$(cat "$r/packages/snap.txt" 2>/dev/null)" "dbeaver-ce classic"
    rm -rf "$h" "$r" "$d"
}

test_snap_base_not_listed() {
    # core22 y snapd los instala snapd solo: pedirlos explícitamente sobra.
    local h r d
    read -r h r d < <(_sync_pkg)
    assert_not_contains "$(cat "$r/packages/snap.txt" 2>/dev/null)" "core22"
    rm -rf "$h" "$r" "$d"
}

test_npm_global_list() {
    local h r d
    read -r h r d < <(_sync_pkg)
    assert_eq "firebase-tools" "$(cat "$r/packages/npm-global.txt" 2>/dev/null)"
    rm -rf "$h" "$r" "$d"
}

test_pipx_list() {
    local h r d
    read -r h r d < <(_sync_pkg)
    assert_eq "pywal" "$(cat "$r/packages/pipx.txt" 2>/dev/null)"
    rm -rf "$h" "$r" "$d"
}

test_cargo_list() {
    local h r d
    read -r h r d < <(_sync_pkg)
    assert_eq "wayland-pipewire-idle-inhibit" "$(cat "$r/packages/cargo.txt" 2>/dev/null)"
    rm -rf "$h" "$r" "$d"
}

test_vscode_extensions_list() {
    local h r d
    read -r h r d < <(_sync_pkg)
    assert_contains "$(cat "$r/packages/vscode-extensions.txt" 2>/dev/null)" "anthropic.claude-code"
    rm -rf "$h" "$r" "$d"
}

# --- orden y robustez ---

test_lists_are_sorted() {
    local h r d archivo
    read -r h r d < <(_sync_pkg)
    archivo="$r/packages/flatpak.txt"
    assert_eq "$(sort "$archivo" 2>/dev/null)" "$(cat "$archivo" 2>/dev/null)"
    rm -rf "$h" "$r" "$d"
}

test_missing_tool_does_not_abort() {
    # En un Fedora limpio puede no haber snap ni cargo todavía.
    local h r d p
    h=$(make_fake_home)
    r=$(mktemp -d)
    d=$(make_fake_repos_dir)
    p=$(make_path_sin cargo snap)
    assert_status 0 env PATH="$p" \
        "$RAIZ/sync.sh" --home="$h" --repo="$r" --repos-dir="$d" --only=packages
    rm -rf "$h" "$r" "$d" "$p"
}

test_missing_tool_warns() {
    local h r d p out
    h=$(make_fake_home)
    r=$(mktemp -d)
    d=$(make_fake_repos_dir)
    p=$(make_path_sin cargo snap)
    out=$(env PATH="$p" \
        "$RAIZ/sync.sh" --home="$h" --repo="$r" --repos-dir="$d" --only=packages 2>&1 || true)
    assert_contains "$out" "cargo"
    rm -rf "$h" "$r" "$d" "$p"
}

test_missing_tool_leaves_empty_list() {
    local h r d p
    h=$(make_fake_home)
    r=$(mktemp -d)
    d=$(make_fake_repos_dir)
    p=$(make_path_sin cargo snap)
    env PATH="$p" "$RAIZ/sync.sh" --home="$h" --repo="$r" --repos-dir="$d" \
        --only=packages >/dev/null 2>&1
    assert_file_exists "$r/packages/cargo.txt"
    assert_eq "0" "$(stat -c %s "$r/packages/cargo.txt" 2>/dev/null || echo 999)"
    rm -rf "$h" "$r" "$d" "$p"
}

test_missing_repos_dir_warns() {
    local h r out
    h=$(make_fake_home)
    r=$(mktemp -d)
    out=$(PATH="$RAIZ/tests/stubs:$PATH" \
        "$RAIZ/sync.sh" --home="$h" --repo="$r" --repos-dir=/no/existe --only=packages 2>&1 || true)
    assert_contains "$out" "/no/existe"
    rm -rf "$h" "$r"
}

test_dry_run_writes_no_lists() {
    local h r d
    h=$(make_fake_home)
    r=$(mktemp -d)
    d=$(make_fake_repos_dir)
    PATH="$RAIZ/tests/stubs:$PATH" \
        "$RAIZ/sync.sh" --home="$h" --repo="$r" --repos-dir="$d" --only=packages --dry-run >/dev/null 2>&1
    assert_file_missing "$r/packages/copr.txt"
    rm -rf "$h" "$r" "$d"
}

test_packages_is_idempotent() {
    local h r d a b
    read -r h r d < <(_sync_pkg)
    a=$(md5sum "$r"/packages/*.txt | md5sum)
    PATH="$RAIZ/tests/stubs:$PATH" \
        "$RAIZ/sync.sh" --home="$h" --repo="$r" --repos-dir="$d" --only=packages >/dev/null 2>&1
    b=$(md5sum "$r"/packages/*.txt | md5sum)
    assert_eq "$a" "$b"
    rm -rf "$h" "$r" "$d"
}

run_tests
