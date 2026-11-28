#!/usr/bin/env bash
# Aserciones mínimas, sin dependencias externas.
#
# Cada assert_* devuelve 1 y escribe el motivo en $ASSERT_FAILLOG cuando falla.
# El fallo se señaliza por archivo, no por código de salida, para no depender
# de que `set -e` se propague dentro de subshells — que en bash no ocurre de
# forma fiable cuando el subshell está en la condición de un `if`.

ASSERT_FAILLOG=${ASSERT_FAILLOG:-/dev/stderr}

_assert_fail() {
    printf '%s\n' "$@" >>"$ASSERT_FAILLOG"
    return 1
}

assert_eq() {
    local esperado=$1 obtenido=$2 msg=${3:-}
    [[ "$esperado" == "$obtenido" ]] && return 0
    _assert_fail "esperado: $(printf '%q' "$esperado")" \
        "obtenido: $(printf '%q' "$obtenido")" ${msg:+"nota: $msg"}
}

assert_contains() {
    local cadena=$1 sub=$2 msg=${3:-}
    [[ "$cadena" == *"$sub"* ]] && return 0
    _assert_fail "no contiene: $(printf '%q' "$sub")" \
        "en: $(printf '%q' "${cadena:0:400}")" ${msg:+"nota: $msg"}
}

assert_not_contains() {
    local cadena=$1 sub=$2 msg=${3:-}
    [[ "$cadena" != *"$sub"* ]] && return 0
    _assert_fail "no debía contener: $(printf '%q' "$sub")" \
        "en: $(printf '%q' "${cadena:0:400}")" ${msg:+"nota: $msg"}
}

assert_file_exists() {
    local ruta=$1 msg=${2:-}
    [[ -e "$ruta" ]] && return 0
    _assert_fail "no existe: $(printf '%q' "$ruta")" ${msg:+"nota: $msg"}
}

assert_file_missing() {
    local ruta=$1 msg=${2:-}
    [[ ! -e "$ruta" ]] && return 0
    _assert_fail "no debía existir: $(printf '%q' "$ruta")" ${msg:+"nota: $msg"}
}

assert_status() {
    local esperado=$1
    shift
    local obtenido=0
    "$@" >/dev/null 2>&1 || obtenido=$?
    assert_eq "$esperado" "$obtenido" "comando: $*"
}

# Ejecuta toda función test_* declarada en el archivo que invoca esto.
# Cada prueba corre en su propio subshell: un `exit` o un `cd` no contamina
# a las demás.
run_tests() {
    local -a pruebas=()
    local t tmp fallos=0 total=0
    mapfile -t pruebas < <(declare -F | awk '{print $3}' | grep '^test_' | sort)

    if ((${#pruebas[@]} == 0)); then
        printf '  sin pruebas declaradas\n' >&2
        return 1
    fi

    tmp=$(mktemp -d)
    for t in "${pruebas[@]}"; do
        total=$((total + 1))
        ASSERT_FAILLOG="$tmp/$t.log"
        : >"$ASSERT_FAILLOG"
        (
            set +e
            "$t"
        ) >>"$ASSERT_FAILLOG" 2>&1
        if [[ -s "$ASSERT_FAILLOG" ]]; then
            printf '  FAIL %s\n' "$t"
            sed 's/^/         /' "$ASSERT_FAILLOG"
            fallos=$((fallos + 1))
        else
            printf '  ok   %s\n' "$t"
        fi
    done
    rm -rf "$tmp"

    printf '  %d/%d pruebas pasaron\n' "$((total - fallos))" "$total"
    ((fallos == 0))
}
