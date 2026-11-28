#!/usr/bin/env bash
# install.sh, fases 1 (repos) y 2 (packages). Contra stubs: nada de red ni sudo.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
RAIZ=$PWD
source tests/lib/assert.sh
source tests/lib/fixture.sh

# Corre una fase y deja el registro de llamadas en el archivo que imprime.
# Imprime "home repo log".
_inst_pkg() {
    local fases=$1 home repo log
    shift
    home=$(mktemp -d)
    repo=$(make_fake_repo_pkgs)
    log=$(mktemp)
    STUB_LOG="$log" PATH="$RAIZ/tests/stubs-install:$PATH" DISTRO_PRIV_CMD="" \
        "$RAIZ/install.sh" --home="$home" --repo="$repo" --only="$fases" --yes \
        "$@" >/dev/null 2>&1
    printf '%s %s %s\n' "$home" "$repo" "$log"
}

# Igual, pero devolviendo la salida en vez del registro.
_inst_pkg_out() {
    local fases=$1 home repo log
    shift
    home=$(mktemp -d)
    repo=$(make_fake_repo_pkgs)
    log=$(mktemp)
    STUB_LOG="$log" PATH="$RAIZ/tests/stubs-install:$PATH" DISTRO_PRIV_CMD="" \
        "$RAIZ/install.sh" --home="$home" --repo="$repo" --only="$fases" --yes \
        "$@" 2>&1
    rm -rf "$home" "$repo" "$log"
}

# --- fase 1: repos ---

test_all_coprs_attempted() {
    local h r l
    read -r h r l < <(_inst_pkg 1)
    assert_eq "3" "$(grep -c 'copr enable' "$l")"
    rm -rf "$h" "$r" "$l"
}

test_copr_uses_owner_project_form() {
    local h r l
    read -r h r l < <(_inst_pkg 1)
    assert_contains "$(cat "$l")" "solopasha/hyprland"
    rm -rf "$h" "$r" "$l"
}

test_repo_files_installed() {
    local h r l
    read -r h r l < <(_inst_pkg 1)
    assert_contains "$(cat "$l")" "rpmfusion-free.repo"
    assert_contains "$(cat "$l")" "vscode.repo"
    rm -rf "$h" "$r" "$l"
}

test_coprs_before_repo_files() {
    # Si los repos no están habilitados antes de instalar, la fase 2 falla
    # entera. Dentro de la fase 1 el orden también importa menos, pero fijarlo
    # documenta la intención.
    local h r l linea_copr linea_repo
    read -r h r l < <(_inst_pkg 1)
    linea_copr=$(grep -n 'copr enable' "$l" | head -1 | cut -d: -f1)
    linea_repo=$(grep -n '\.repo' "$l" | head -1 | cut -d: -f1)
    assert_status 0 bash -c '(($1 < $2))' _ "$linea_copr" "$linea_repo"
    rm -rf "$h" "$r" "$l"
}

# Review Focus 4: un COPR retirado no puede matar la instalación
test_dead_copr_does_not_abort_phase() {
    local out
    out=$(_inst_pkg_out 1)
    assert_contains "$out" "1 repos           ok"
}

test_dead_copr_is_reported() {
    # Omitirlo en silencio deja al usuario sin saber qué paquetes no va a tener.
    local out
    out=$(_inst_pkg_out 1)
    assert_contains "$out" "retirado/muerto"
}

test_live_coprs_still_enabled_after_failure() {
    local h r l
    read -r h r l < <(_inst_pkg 1)
    assert_contains "$(cat "$l")" "scottames/ghostty"
    rm -rf "$h" "$r" "$l"
}

test_all_coprs_attempted_when_priv_reads_stdin() {
    # sudo pide la contrasena por stdin. Si el bucle tiene la lista de COPRs en
    # stdin, sudo se come un COPR por cada invocacion y la mitad no se habilita.
    local h r l
    h=$(mktemp -d)
    r=$(make_fake_repo_pkgs)
    l=$(mktemp)
    STUB_LOG="$l" PATH="$RAIZ/tests/stubs-install:$PATH" \
        DISTRO_PRIV_CMD="$RAIZ/tests/stubs-install/_tragastdin" \
        "$RAIZ/install.sh" --home="$h" --repo="$r" --only=1 --yes >/dev/null 2>&1
    assert_eq "3" "$(grep -c 'copr enable' "$l")"
    rm -rf "$h" "$r" "$l"
}

# --- fase 2: paquetes ---

test_dnf_install_called() {
    local h r l
    read -r h r l < <(_inst_pkg 2)
    assert_contains "$(cat "$l")" "dnf install"
    rm -rf "$h" "$r" "$l"
}

test_flatpak_installed() {
    local h r l
    read -r h r l < <(_inst_pkg 2)
    assert_contains "$(cat "$l")" "md.obsidian.Obsidian"
    rm -rf "$h" "$r" "$l"
}

test_snap_classic_flag_passed() {
    # Sin --classic, snap install dbeaver-ce falla pidiéndolo.
    local h r l
    read -r h r l < <(_inst_pkg 2)
    assert_contains "$(cat "$l")" "--classic"
    rm -rf "$h" "$r" "$l"
}

test_snap_name_without_marker() {
    # La palabra "classic" del archivo es una marca, no parte del nombre.
    local h r l
    read -r h r l < <(_inst_pkg 2)
    assert_not_contains "$(cat "$l")" "dbeaver-ce classic"
    rm -rf "$h" "$r" "$l"
}

test_npm_global_installed() {
    local h r l
    read -r h r l < <(_inst_pkg 2)
    assert_contains "$(cat "$l")" "firebase-tools"
    rm -rf "$h" "$r" "$l"
}

test_pipx_installed() {
    local h r l
    read -r h r l < <(_inst_pkg 2)
    assert_contains "$(cat "$l")" "pywal"
    rm -rf "$h" "$r" "$l"
}

test_cargo_installed() {
    local h r l
    read -r h r l < <(_inst_pkg 2)
    assert_contains "$(cat "$l")" "wayland-pipewire-idle-inhibit"
    rm -rf "$h" "$r" "$l"
}

test_vscode_extensions_installed() {
    local h r l
    read -r h r l < <(_inst_pkg 2)
    assert_contains "$(cat "$l")" "--install-extension"
    rm -rf "$h" "$r" "$l"
}

test_npm_and_cargo_without_privileges() {
    # Instalan en $HOME: elevarlos deja los archivos con dueño root.
    local h r l
    read -r h r l < <(_inst_pkg 2)
    assert_not_contains "$(cat "$l")" "sudo npm"
    rm -rf "$h" "$r" "$l"
}

# Review Focus 4: un paquete desaparecido no puede matar la instalación
test_missing_package_does_not_abort() {
    local out
    out=$(_inst_pkg_out 2)
    assert_contains "$out" "2 packages        ok"
}

test_missing_package_is_reported() {
    local out
    out=$(_inst_pkg_out 2)
    assert_contains "$out" "paquete-fantasma"
}

test_other_packages_installed_after_failure() {
    # El reintento uno a uno existe para aislar al fantasma, no para rendirse.
    local h r l
    read -r h r l < <(_inst_pkg 2)
    assert_contains "$(cat "$l")" "dnf install -y hyprland"
    rm -rf "$h" "$r" "$l"
}

test_empty_list_is_skipped() {
    local h r l
    h=$(mktemp -d)
    r=$(make_fake_repo_pkgs)
    l=$(mktemp)
    : >"$r/packages/cargo.txt"
    STUB_LOG="$l" PATH="$RAIZ/tests/stubs-install:$PATH" DISTRO_PRIV_CMD="" \
        "$RAIZ/install.sh" --home="$h" --repo="$r" --only=2 --yes >/dev/null 2>&1
    assert_not_contains "$(cat "$l")" "cargo install"
    rm -rf "$h" "$r" "$l"
}

test_missing_list_file_warns() {
    local h r l out
    h=$(mktemp -d)
    r=$(make_fake_repo_pkgs)
    l=$(mktemp)
    rm -f "$r/packages/pipx.txt"
    out=$(STUB_LOG="$l" PATH="$RAIZ/tests/stubs-install:$PATH" DISTRO_PRIV_CMD="" \
        "$RAIZ/install.sh" --home="$h" --repo="$r" --only=2 --yes 2>&1 || true)
    assert_contains "$out" "pipx.txt"
    rm -rf "$h" "$r" "$l"
}

test_dry_run_calls_nothing() {
    local h r l
    h=$(mktemp -d)
    r=$(make_fake_repo_pkgs)
    l=$(mktemp)
    STUB_LOG="$l" PATH="$RAIZ/tests/stubs-install:$PATH" DISTRO_PRIV_CMD="" \
        "$RAIZ/install.sh" --home="$h" --repo="$r" --only=1,2 --yes --dry-run >/dev/null 2>&1
    assert_eq "0" "$(wc -l < "$l")"
    rm -rf "$h" "$r" "$l"
}

run_tests
