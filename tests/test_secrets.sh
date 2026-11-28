#!/usr/bin/env bash
# Tercera capa del spec §8.4: el portón que ninguna otra capa puede saltarse,
# ni siquiera FORCE. El repo es público.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
source tests/lib/assert.sh
source lib/common.sh 2>/dev/null || true
source lib/secrets.sh 2>/dev/null || true

# Los tokens falsos se arman por concatenación para que el literal completo no
# aparezca nunca en este archivo: si apareciera, el propio hook de pre-commit
# bloquearía el commit de las pruebas.
_fixture() {
    local d
    d=$(mktemp -d)
    printf '%s\n' "$1" >"$d/archivo.txt"
    printf '%s\n' "$d"
}

test_clean_dir_passes() {
    local d
    d=$(_fixture "hola mundo, nada que ver aquí")
    assert_status 0 secrets_scan "$d"
    rm -rf "$d"
}

test_detects_gh_token() {
    local d
    d=$(_fixture "token=gh""p_0123456789abcdefghijABCDEFGHIJ0123")
    assert_status 1 secrets_scan "$d"
    rm -rf "$d"
}

test_detects_gh_oauth_token() {
    local d
    d=$(_fixture "gh""o_0123456789abcdefghijABCDEFGHIJ0123")
    assert_status 1 secrets_scan "$d"
    rm -rf "$d"
}

test_detects_anthropic_key() {
    local d
    d=$(_fixture "ANTHROPIC_API_KEY=sk-""ant-api03-abcdefghij")
    assert_status 1 secrets_scan "$d"
    rm -rf "$d"
}

test_detects_aws_key() {
    local d
    d=$(_fixture "AKI""AIOSFODNN7EXAMPLE")
    assert_status 1 secrets_scan "$d"
    rm -rf "$d"
}

test_detects_private_key() {
    local d
    d=$(_fixture "-----BEGIN OPENSSH PRIV""ATE KEY-----")
    assert_status 1 secrets_scan "$d"
    rm -rf "$d"
}

test_detects_slack_token() {
    local d
    d=$(_fixture "xox""b-123456789012-abcdefghijklmnop")
    assert_status 1 secrets_scan "$d"
    rm -rf "$d"
}

test_detects_jwt() {
    local d
    d=$(_fixture "Authorization: Bearer ey""JhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.abc")
    assert_status 1 secrets_scan "$d"
    rm -rf "$d"
}

test_reports_file_and_line() {
    # Sin la ruta y la línea, el aviso obliga a buscar a mano en todo el repo.
    local d out
    d=$(_fixture "gh""p_0123456789abcdefghijABCDEFGHIJ0123")
    out=$(secrets_scan "$d" || true)
    assert_contains "$out" "archivo.txt:1"
    rm -rf "$d"
}

test_skips_dot_git() {
    # .git guarda objetos y config con credenciales del helper: no es contenido
    # versionado y escanearlo daría falsos positivos permanentes.
    local d
    d=$(mktemp -d)
    mkdir -p "$d/.git"
    printf '%s\n' "gh""p_0123456789abcdefghijABCDEFGHIJ0123" >"$d/.git/config"
    assert_status 0 secrets_scan "$d"
    rm -rf "$d"
}

test_skips_superpowers_workspace() {
    # .superpowers es scratch ignorado por git (briefs extraídos del plan):
    # nunca se publica, igual que .git, y escanearlo da falsos positivos.
    local d
    d=$(mktemp -d)
    mkdir -p "$d/.superpowers/sdd/x"
    printf '%s\n' "gh""p_0123456789abcdefghijABCDEFGHIJ0123" >"$d/.superpowers/sdd/x/brief.md"
    assert_status 0 secrets_scan "$d"
    rm -rf "$d"
}

test_forced_path_not_exempt() {
    # La capa FORCE del manifiesto NO exime del escaneo (spec §8.1).
    local d
    d=$(mktemp -d)
    mkdir -p "$d/.config/caelestia"
    printf '%s\n' "gh""p_0123456789abcdefghijABCDEFGHIJ0123" >"$d/.config/caelestia/shell.json"
    assert_status 1 secrets_scan "$d"
    rm -rf "$d"
}

test_marker_suppresses_finding() {
    # lib/secrets.sh contiene los patrones y estas pruebas contienen tokens
    # falsos: sin un marcador explícito, el escáner se delataría a sí mismo y
    # bloquearía su propio commit para siempre.
    local d
    d=$(mktemp -d)
    printf '%s %s\n' "gh""p_0123456789abcdefghijABCDEFGHIJ0123" "distro-scan-ok" >"$d/a.txt"
    assert_status 0 secrets_scan "$d"
    rm -rf "$d"
}

test_marker_does_not_suppress_other_lines() {
    local d
    d=$(mktemp -d)
    printf '%s distro-scan-ok\n%s\n' \
        "gh""p_0000000000abcdefghijABCDEFGHIJ0000" \
        "gh""p_1111111111abcdefghijABCDEFGHIJ1111" >"$d/a.txt"
    assert_status 1 secrets_scan "$d"
    rm -rf "$d"
}

# Repo de git temporal con <contenido> en <nombre>, ya en el índice.
_repo_staged() {
    local d=$1 nombre=$2 contenido=$3
    git -C "$d" init -q 2>/dev/null
    git -C "$d" config user.email t@t
    git -C "$d" config user.name t
    mkdir -p "$d/$(dirname "$nombre")"
    printf '%s\n' "$contenido" >"$d/$nombre"
    git -C "$d" add -A
}

test_staged_scan_detects_token() {
    local d
    d=$(mktemp -d)
    _repo_staged "$d" "home/.bashrc" "export T=gh""p_0123456789abcdefghijABCDEFGHIJ0123"
    assert_status 1 bash -c 'cd "$1"; source "$2/lib/secrets.sh"; secrets_scan_staged' _ "$d" "$PWD"
    rm -rf "$d"
}

test_staged_scan_names_the_file() {
    # Sin la ruta, el aviso obliga a buscar el token a mano en todo el índice.
    local d out
    d=$(mktemp -d)
    _repo_staged "$d" "home/.config/hypr/secreto.conf" "k=gh""p_0123456789abcdefghijABCDEFGHIJ0123"
    out=$(bash -c 'cd "$1"; source "$2/lib/secrets.sh"; secrets_scan_staged' _ "$d" "$PWD" || true)
    assert_contains "$out" "home/.config/hypr/secreto.conf"
    rm -rf "$d"
}

test_staged_scan_clean_repo_passes() {
    local d
    d=$(mktemp -d)
    _repo_staged "$d" "home/.bashrc" "export EDITOR=micro"
    assert_status 0 bash -c 'cd "$1"; source "$2/lib/secrets.sh"; secrets_scan_staged' _ "$d" "$PWD"
    rm -rf "$d"
}

test_repo_itself_scans_clean() {
    # La prueba que de verdad importa: este repo, ahora mismo, está limpio.
    assert_status 0 secrets_scan .
}

test_patterns_are_six() {
    local n=${#SECRET_PATTERNS[@]}
    assert_eq "6" "$n"
}

test_hook_is_executable() {
    assert_status 0 test -x .githooks/pre-commit
}

test_hooks_path_configured() {
    assert_eq ".githooks" "$(git config core.hooksPath)"
}

run_tests
