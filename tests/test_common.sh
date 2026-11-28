#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
source tests/lib/assert.sh

# Corre un fragmento con lib/common.sh cargada. Los argumentos extra quedan
# en $1, $2... dentro del fragmento.
en_common() {
    local frag=$1
    shift
    bash -c "source lib/common.sh; $frag" _ "$@"
}

# --- logging ---

test_log_info_goes_to_stderr() {
    # sync.sh captura stdout para armar listas: un log en stdout las corrompe.
    local en_stdout
    en_stdout=$(en_common 'log_info hola' 2>/dev/null)
    assert_eq "" "$en_stdout"
}

test_log_info_writes_message() {
    local en_stderr
    en_stderr=$(en_common 'log_info hola' 2>&1 >/dev/null)
    assert_contains "$en_stderr" "==> hola"
}

test_log_warn_is_marked() {
    local out
    out=$(en_common 'log_warn cuidado' 2>&1 >/dev/null)
    # "warn" suelto también aparece en "log_warn: orden no encontrada".
    assert_contains "$out" "warn: cuidado"
}

test_log_err_is_marked() {
    local out
    out=$(en_common 'log_err roto' 2>&1 >/dev/null)
    assert_contains "$out" "error: roto"
}

# --- die ---

test_die_exits_1() {
    assert_status 1 en_common 'die boom'
}

test_die_reports_reason() {
    local out
    out=$(en_common 'die boom' 2>&1 || true)
    assert_contains "$out" "boom"
}

# --- require_cmd ---

test_require_cmd_present() {
    assert_status 0 en_common 'require_cmd ls bash'
}

test_require_cmd_missing_exits_1() {
    assert_status 1 en_common 'require_cmd ls no_existe_xyz'
}

test_require_cmd_names_all_missing() {
    # Nombrar solo el primero obliga a reintentar una vez por herramienta.
    local out
    out=$(en_common 'require_cmd no_existe_a ls no_existe_b' 2>&1 || true)
    assert_contains "$out" "no_existe_a"
    assert_contains "$out" "no_existe_b"
}

# --- confirm ---

test_confirm_assume_yes() {
    assert_status 0 en_common 'DISTRO_ASSUME_YES=1 confirm "seguir?"'
}

# confirm lee de /dev/tty cuando hay terminal, para no comerse la entrada del
# bucle que la invoca (ver el bug critico de la fase 7).
# DISTRO_NO_TTY=1 fuerza la ruta de respaldo, asi que estas pruebas ejercitan
# el caso sin terminal, que es el de cron y las tuberias.
_confirm_sin_tty() {
    local respuesta=$1 prompt=$2
    printf "$respuesta" |
        DISTRO_NO_TTY=1 bash -c 'source lib/common.sh; confirm "$1"' _ "$prompt"
}

test_confirm_accepts_si_via_stdin() {
    assert_status 0 _confirm_sin_tty 's\n' 'seguir?'
}

test_confirm_rejects_no_via_stdin() {
    assert_status 1 _confirm_sin_tty 'n\n' 'seguir?'
}

test_confirm_empty_answer_is_no() {
    # El valor por defecto de una confirmación destructiva nunca es "sí".
    assert_status 1 _confirm_sin_tty '\n' 'borrar /etc?'
}

test_confirm_does_not_eat_loop_input() {
    # El bug critico que esto arregla: con `confirm` leyendo de stdin, un bucle
    # alimentado por una tuberia perdia un elemento por cada pregunta. Aqui el
    # bucle tiene 3 elementos en stdin y debe procesar los 3.
    local n
    n=$(printf 'a\nb\nc\n' | bash -c '
        cd "$1"; source lib/common.sh
        DISTRO_ASSUME_YES=1
        n=0
        while IFS= read -r x <&3; do confirm "y $x?" >/dev/null 2>&1; n=$((n+1)); done 3< <(printf "a\nb\nc\n")
        printf "%s" "$n"' _ "$PWD")
    assert_eq "3" "$n"
}

# --- run_priv / run_cmd ---

test_run_priv_uses_stub() {
    local out
    out=$(DISTRO_PRIV_CMD=echo en_common 'run_priv dnf install foo')
    assert_eq "dnf install foo" "$out"
}

test_run_priv_dry_run_announces() {
    local out
    out=$(DISTRO_DRY_RUN=1 DISTRO_PRIV_CMD=false en_common 'run_priv rm -rf /' 2>&1)
    assert_contains "$out" "[dry-run]"
}

test_run_priv_dry_run_does_not_execute() {
    local marca
    marca=$(mktemp -u)
    DISTRO_DRY_RUN=1 DISTRO_PRIV_CMD="" en_common 'run_priv touch "$1"' "$marca" >/dev/null 2>&1
    assert_file_missing "$marca"
}

test_run_cmd_runs_without_priv() {
    local marca
    marca=$(mktemp -u)
    DISTRO_PRIV_CMD=false en_common 'run_cmd touch "$1"' "$marca" >/dev/null 2>&1
    assert_file_exists "$marca"
    rm -f "$marca"
}

test_run_priv_propagates_failure() {
    assert_status 1 bash -c 'source lib/common.sh; DISTRO_PRIV_CMD=env run_priv false'
}

# --- backup_file ---

test_backup_preserves_path() {
    local fake bk dest
    fake=$(mktemp -d)
    bk=$(mktemp -d)
    mkdir -p "$fake/.config/hypr"
    echo viejo >"$fake/.config/hypr/h.conf"
    dest=$(HOME="$fake" en_common 'backup_file "$1" "$2"' "$fake/.config/hypr/h.conf" "$bk")
    assert_file_exists "$bk/.config/hypr/h.conf"
    assert_eq "viejo" "$(cat "$bk/.config/hypr/h.conf" 2>/dev/null)"
    assert_eq "$bk/.config/hypr/h.conf" "$dest"
    rm -rf "$fake" "$bk"
}

test_backup_path_with_space() {
    # Review Focus 1: ".config/Code/Trust Tokens" existe en este HOME.
    local fake bk
    fake=$(mktemp -d)
    bk=$(mktemp -d)
    mkdir -p "$fake/.config/Trust Tokens"
    echo x >"$fake/.config/Trust Tokens/Imágenes.json"
    HOME="$fake" en_common 'backup_file "$1" "$2"' \
        "$fake/.config/Trust Tokens/Imágenes.json" "$bk" >/dev/null
    assert_file_exists "$bk/.config/Trust Tokens/Imágenes.json"
    rm -rf "$fake" "$bk"
}

test_backup_missing_is_noop() {
    local bk out
    bk=$(mktemp -d)
    out=$(en_common 'backup_file "/no/existe/xyz" "$1"' "$bk")
    assert_eq "" "$out"
    rm -rf "$bk"
}

test_backup_missing_creates_no_dirs() {
    # Un respaldo vacío por cada archivo ausente llenaría ~/.distro-backup
    # de directorios inútiles en una instalación limpia.
    local bk
    bk=$(mktemp -d)
    en_common 'backup_file "/no/existe/xyz" "$1"' "$bk" >/dev/null
    assert_eq "0" "$(find "$bk" -mindepth 1 | wc -l)"
    rm -rf "$bk"
}

# --- herramienta_lista ---

test_herramienta_presente() {
    local a
    a=$(mktemp)
    assert_status 0 en_common 'herramienta_lista ls "$1"' "$a"
    rm -f "$a"
}

test_herramienta_ausente_devuelve_1() {
    local a
    a=$(mktemp)
    assert_status 1 en_common 'herramienta_lista no_existe_xyz "$1"' "$a"
    rm -f "$a"
}

test_herramienta_ausente_la_nombra() {
    # Avisar sin decir cuál obliga a adivinar qué lista quedó vacía.
    local a out
    a=$(mktemp)
    out=$(en_common 'herramienta_lista no_existe_xyz "$1"' "$a" 2>&1 || true)
    assert_contains "$out" "no_existe_xyz"
    rm -f "$a"
}

test_herramienta_ausente_deja_lista_vacia() {
    # install.sh espera que el archivo exista aunque esté vacío.
    local a
    a=$(mktemp)
    printf 'basura previa\n' >"$a"
    en_common 'herramienta_lista no_existe_xyz "$1"' "$a" >/dev/null 2>&1
    assert_file_exists "$a"
    assert_eq "0" "$(stat -c %s "$a")"
    rm -f "$a"
}

run_tests
