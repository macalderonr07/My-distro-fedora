#!/usr/bin/env bash
# Prueba del arnés mismo: si estas fallan, ninguna otra prueba es creíble.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
source tests/lib/assert.sh

test_assert_eq_passes() { assert_eq "a" "a"; }

test_assert_eq_detects_difference() {
    # Una aserción que falla debe reportarse, no pasar en silencio.
    local log
    log=$(mktemp)
    ASSERT_FAILLOG="$log" assert_eq "a" "b" || true
    assert_contains "$(cat "$log")" "esperado"
    rm -f "$log"
}

test_assert_contains() { assert_contains "hola mundo" "mundo"; }

test_assert_not_contains() { assert_not_contains "hola mundo" "adios"; }

test_assert_file_exists() { assert_file_exists "$0"; }

test_assert_file_missing() { assert_file_missing "/no/existe/$$"; }

test_assert_status() { assert_status 1 false; }

test_assert_status_zero() { assert_status 0 true; }

test_path_with_spaces() {
    # Review Focus 1: este HOME tiene rutas con espacios y acentos.
    local d
    d=$(mktemp -d)
    mkdir -p "$d/Trust Tokens/Imágenes"
    assert_file_exists "$d/Trust Tokens/Imágenes"
    rm -rf "$d"
}

run_tests
