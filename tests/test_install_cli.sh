#!/usr/bin/env bash
# install.sh: esqueleto, preflight y selección de fases.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
RAIZ=$PWD
source tests/lib/assert.sh
source tests/lib/fixture.sh

# install.sh en seco contra un HOME falso, sin tocar nada.
_inst() {
    local home
    home=$(mktemp -d)
    DISTRO_PRIV_CMD=echo "$RAIZ/install.sh" --home="$home" --repo="$RAIZ" \
        --dry-run --yes "$@" 2>&1
    rm -rf "$home"
}

# --- ayuda y fases ---

test_help_lists_10_phases() {
    assert_eq "10" "$("$RAIZ/install.sh" --help | grep -c '^  [0-9] ')"
}

test_help_exits_0() {
    assert_status 0 "$RAIZ/install.sh" --help
}

test_phase_names_match_spec() {
    local ayuda
    ayuda=$("$RAIZ/install.sh" --help)
    assert_contains "$ayuda" "0 preflight"
    assert_contains "$ayuda" "1 repos"
    assert_contains "$ayuda" "2 packages"
    assert_contains "$ayuda" "3 home"
    assert_contains "$ayuda" "4 assets"
    assert_contains "$ayuda" "5 sources"
    assert_contains "$ayuda" "6 wallpaper-app"
    assert_contains "$ayuda" "7 system"
    assert_contains "$ayuda" "8 services"
    assert_contains "$ayuda" "9 post"
}

# --- selección ---

test_only_runs_one() {
    local out
    out=$(_inst --only=0)
    assert_contains "$out" "preflight"
    assert_not_contains "$out" "fase 2"
}

test_only_accepts_list() {
    local out
    out=$(_inst --only=0,3)
    assert_contains "$out" "preflight"
    assert_contains "$out" "home"
}

test_from_skips_earlier() {
    local out
    out=$(_inst --from=8)
    assert_contains "$out" "services"
    assert_not_contains "$out" "ejecutando fase 1"
}

test_bad_phase_number_dies() {
    assert_status 1 "$RAIZ/install.sh" --repo="$RAIZ" --only=99 --dry-run --yes
}

test_bad_phase_number_names_it() {
    local out
    out=$("$RAIZ/install.sh" --repo="$RAIZ" --only=99 --dry-run --yes 2>&1 || true)
    assert_contains "$out" "99"
}

test_unknown_flag_dies() {
    assert_status 1 "$RAIZ/install.sh" --repo="$RAIZ" --inventada
}

test_unknown_flag_names_it() {
    local out
    out=$("$RAIZ/install.sh" --repo="$RAIZ" --inventada 2>&1 || true)
    assert_contains "$out" "--inventada"
}

# --- /etc es opt-in ---

test_system_phase_needs_optin() {
    # Un /etc restaurado a ciegas es la vía más corta a un sistema que no
    # arranca: la fase 7 no corre sin pedirla explícitamente.
    local out
    out=$(_inst --only=7)
    assert_contains "$out" "omitida"
}

test_system_phase_with_optin_runs() {
    local out
    out=$(_inst --only=7 --with-system)
    assert_contains "$out" "system"
    assert_not_contains "$out" "7 system          omitida"
}

# --- preflight ---

test_refuses_root() {
    # install.sh escribe en $HOME: corriéndolo como root deja los dotfiles
    # del usuario con dueño root y la sesión no arranca.
    assert_status 1 env DISTRO_FAKE_UID=0 "$RAIZ/install.sh" --repo="$RAIZ" \
        --only=0 --dry-run --yes
}

test_refuses_root_explains() {
    local out
    out=$(env DISTRO_FAKE_UID=0 "$RAIZ/install.sh" --repo="$RAIZ" --only=0 \
        --dry-run --yes 2>&1 || true)
    assert_contains "$out" "root"
}

test_preflight_reports_fedora_version() {
    local out
    out=$(_inst --only=0)
    assert_contains "$out" "Fedora"
}

test_preflight_passes_on_this_machine() {
    # Esta es una Fedora 44 con red y espacio: el preflight debe pasar.
    local out
    out=$(_inst --only=0)
    assert_contains "$out" "preflight"
    assert_not_contains "$out" "FALLÓ"
}

test_missing_repo_dies() {
    assert_status 1 "$RAIZ/install.sh" --repo=/no/existe/aqui --only=0 --dry-run --yes
}

# --- resumen ---

test_summary_has_a_line_per_phase() {
    local out n
    out=$(_inst)
    n=$(printf '%s\n' "$out" | grep -cE '^  [0-9] [a-z-]+ +(ok|omitida|FALLÓ)')
    assert_eq "10" "$n"
}

test_summary_marks_skipped() {
    local out
    out=$(_inst --only=0)
    assert_contains "$out" "omitida"
}

test_dry_run_does_not_write_home() {
    local home
    home=$(mktemp -d)
    DISTRO_PRIV_CMD=echo "$RAIZ/install.sh" --home="$home" --repo="$RAIZ" \
        --dry-run --yes >/dev/null 2>&1
    assert_eq "0" "$(find "$home" -mindepth 1 | wc -l)"
    rm -rf "$home"
}

test_exits_0_when_all_pass() {
    local home
    home=$(mktemp -d)
    assert_status 0 env DISTRO_PRIV_CMD=echo "$RAIZ/install.sh" \
        --home="$home" --repo="$RAIZ" --dry-run --yes
    rm -rf "$home"
}

run_tests
