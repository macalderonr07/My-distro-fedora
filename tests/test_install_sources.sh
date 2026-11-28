#!/usr/bin/env bash
# install.sh, fases 5 (sources) y 6 (wallpaper-app).
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
RAIZ=$PWD
source tests/lib/assert.sh
source tests/lib/fixture.sh

# Imprime "home repo log".
_inst_src() {
    local fases=$1 home repo log
    shift
    home=$(mktemp -d)
    repo=$(make_fake_repo_sources)
    log=$(mktemp)
    STUB_LOG="$log" PATH="$RAIZ/tests/stubs-install:$PATH" DISTRO_PRIV_CMD="" \
        HOME="$home" "$RAIZ/install.sh" --home="$home" --repo="$repo" \
        --only="$fases" --yes "$@" >/dev/null 2>&1
    printf '%s %s %s\n' "$home" "$repo" "$log"
}

_inst_src_out() {
    local fases=$1 home repo log
    shift
    home=$(mktemp -d)
    repo=$(make_fake_repo_sources)
    log=$(mktemp)
    STUB_LOG="$log" PATH="$RAIZ/tests/stubs-install:$PATH" DISTRO_PRIV_CMD="" \
        HOME="$home" "$RAIZ/install.sh" --home="$home" --repo="$repo" \
        --only="$fases" --yes "$@" 2>&1
    rm -rf "$home" "$repo" "$log"
}

# --- clonado y commit fijado ---

test_clones_every_row() {
    local h r l
    read -r h r l < <(_inst_src 5)
    assert_eq "3" "$(grep -c 'git clone' "$l")"
    rm -rf "$h" "$r" "$l"
}

test_skips_comment_rows() {
    local h r l
    read -r h r l < <(_inst_src 5)
    assert_not_contains "$(cat "$l")" "comentario"
    rm -rf "$h" "$r" "$l"
}

test_checks_out_pinned_commit() {
    # Clonar sin fijar el commit reproduce un main que puede estar roto.
    local h r l
    read -r h r l < <(_inst_src 5)
    assert_contains "$(cat "$l")" "checkout -q fbb3d1be07"
    rm -rf "$h" "$r" "$l"
}

test_clone_lands_in_home() {
    local h r l
    read -r h r l < <(_inst_src 5)
    assert_contains "$(cat "$l")" "$h/ms912x"
    rm -rf "$h" "$r" "$l"
}

# --- parches ---

test_patch_applied() {
    # Sin esto, el checkout descarta el parche de ms912x y el modulo de kernel
    # no compila: un driver de video roto, en silencio.
    local h r l
    read -r h r l < <(_inst_src 5)
    assert_contains "$(cat "$l")" "apply"
    assert_contains "$(cat "$l")" "ms912x.patch"
    rm -rf "$h" "$r" "$l"
}

test_patch_applied_after_checkout() {
    local h r l linea_checkout linea_apply
    read -r h r l < <(_inst_src 5)
    linea_checkout=$(grep -n 'checkout -q b502d3f2d7' "$l" | head -1 | cut -d: -f1)
    linea_apply=$(grep -n 'ms912x.patch' "$l" | head -1 | cut -d: -f1)
    assert_status 0 bash -c '(($1 < $2))' _ "$linea_checkout" "$linea_apply"
    rm -rf "$h" "$r" "$l"
}

test_no_patch_no_apply_for_others() {
    local h r l n
    read -r h r l < <(_inst_src 5)
    n=$(grep -c 'apply' "$l" || true)
    assert_eq "1" "$n"
    rm -rf "$h" "$r" "$l"
}

# --- extras dentro del clon ---

test_clone_extras_deposited() {
    local h r l
    read -r h r l < <(_inst_src 5)
    assert_file_exists "$h/.config/quickshell/caelestia/start.sh"
    rm -rf "$h" "$r" "$l"
}

test_clone_extras_preserve_symlink() {
    # Los enlaces de Caelestia/ conectan el modulo QML con la conf del usuario.
    local h r l
    read -r h r l < <(_inst_src 5)
    assert_status 0 test -L "$h/.config/quickshell/caelestia/Caelestia/Config"
    rm -rf "$h" "$r" "$l"
}

# --- builds ---

test_build_command_run() {
    local h r l
    read -r h r l < <(_inst_src 5)
    assert_contains "$(cat "$l")" "cmake -B build"
    rm -rf "$h" "$r" "$l"
}

test_dash_build_is_skipped() {
    # Un "-" en el TSV significa que no hay nada que compilar.
    local h r l
    read -r h r l < <(_inst_src 5)
    assert_not_contains "$(cat "$l")" "sin-build && -"
    rm -rf "$h" "$r" "$l"
}

# --- idempotencia y fallos ---

test_existing_clone_fetches_instead() {
    local h r l
    h=$(mktemp -d)
    r=$(make_fake_repo_sources)
    l=$(mktemp)
    mkdir -p "$h/ms912x/.git"
    STUB_LOG="$l" PATH="$RAIZ/tests/stubs-install:$PATH" DISTRO_PRIV_CMD="" \
        HOME="$h" "$RAIZ/install.sh" --home="$h" --repo="$r" --only=5 --yes >/dev/null 2>&1
    assert_contains "$(cat "$l")" "fetch"
    assert_not_contains "$(cat "$l")" "clone https://github.com/rhgndf/ms912x.git"
    rm -rf "$h" "$r" "$l"
}

test_failed_clone_does_not_abort() {
    local h r l out
    h=$(mktemp -d)
    r=$(make_fake_repo_sources)
    l=$(mktemp)
    printf 'https://example.com/url-que-falla.git\t0000000\tcae\t-\n' >>"$r/sources/upstream.tsv"
    out=$(STUB_LOG="$l" PATH="$RAIZ/tests/stubs-install:$PATH" DISTRO_PRIV_CMD="" \
        HOME="$h" "$RAIZ/install.sh" --home="$h" --repo="$r" --only=5 --yes 2>&1 || true)
    assert_contains "$out" "5 sources         ok"
    rm -rf "$h" "$r" "$l"
}

test_failed_clone_prints_retry_command() {
    # Un fallo sin el comando para reintentarlo obliga a leer el script.
    local h r l out
    h=$(mktemp -d)
    r=$(make_fake_repo_sources)
    l=$(mktemp)
    printf 'https://example.com/url-que-falla.git\t0000000\tcae\t-\n' >>"$r/sources/upstream.tsv"
    out=$(STUB_LOG="$l" PATH="$RAIZ/tests/stubs-install:$PATH" DISTRO_PRIV_CMD="" \
        HOME="$h" "$RAIZ/install.sh" --home="$h" --repo="$r" --only=5 --yes 2>&1 || true)
    assert_contains "$out" "reintentarlo"
    assert_contains "$out" "git clone"
    rm -rf "$h" "$r" "$l"
}

test_missing_upstream_tsv_warns() {
    local h r l out
    h=$(mktemp -d)
    r=$(make_fake_repo_sources)
    l=$(mktemp)
    rm -f "$r/sources/upstream.tsv"
    out=$(STUB_LOG="$l" PATH="$RAIZ/tests/stubs-install:$PATH" DISTRO_PRIV_CMD="" \
        HOME="$h" "$RAIZ/install.sh" --home="$h" --repo="$r" --only=5 --yes 2>&1 || true)
    assert_contains "$out" "upstream.tsv"
    rm -rf "$h" "$r" "$l"
}

test_sources_dry_run_does_nothing() {
    local h r l
    read -r h r l < <(_inst_src 5 --dry-run)
    assert_eq "0" "$(wc -l < "$l")"
    assert_file_missing "$h/ms912x"
    rm -rf "$h" "$r" "$l"
}

# --- fase 6: la app de fondos ---

test_app_copied_to_proyectos() {
    local h r l
    read -r h r l < <(_inst_src 6)
    assert_file_exists "$h/proyectos/wallpaper-app/wallpaper_app/__init__.py"
    assert_file_exists "$h/proyectos/wallpaper-app/wallpaper_app/gui.py"
    rm -rf "$h" "$r" "$l"
}

test_app_own_installer_ran() {
    # Es su install.sh el que coloca los shims en .local/bin.
    local h r l
    read -r h r l < <(_inst_src 6)
    assert_file_exists "$h/.marca-instalador-app"
    rm -rf "$h" "$r" "$l"
}

test_warns_about_wallpaper_library() {
    # La app se restaura funcional pero arranca vacia: 1,1 GB de fondos que el
    # repo no guarda. Callarselo deja al usuario pensando que algo se rompio.
    local out
    out=$(_inst_src_out 6)
    assert_contains "$out" "biblioteca de fondos"
}

test_app_dry_run_copies_nothing() {
    local h r l
    read -r h r l < <(_inst_src 6 --dry-run)
    assert_file_missing "$h/proyectos"
    rm -rf "$h" "$r" "$l"
}

test_missing_app_dir_warns() {
    local h r l out
    h=$(mktemp -d)
    r=$(make_fake_repo_sources)
    l=$(mktemp)
    rm -rf "$r/apps/wallpaper-app"
    out=$(STUB_LOG="$l" PATH="$RAIZ/tests/stubs-install:$PATH" DISTRO_PRIV_CMD="" \
        HOME="$h" "$RAIZ/install.sh" --home="$h" --repo="$r" --only=6 --yes 2>&1 || true)
    assert_contains "$out" "wallpaper-app"
    rm -rf "$h" "$r" "$l"
}

run_tests
