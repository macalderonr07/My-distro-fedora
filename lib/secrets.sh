#!/usr/bin/env bash
# Tercera y última capa contra secretos (spec §8.4). Es la única que gana
# sobre FORCE: nada entra al repo con un token dentro, venga de donde venga.
#
# Deliberadamente no sabe nada del manifiesto. Si lib/manifest.sh tiene un
# agujero, este archivo es lo único que queda entre un token y un repo público.

# Una línea que contenga este marcador se ignora. Existe porque los propios
# patrones y las pruebas hablan de tokens: sin él, el escáner bloquearía el
# commit de su propio código para siempre. Un token filtrado de verdad no
# lleva el marcador.
SECRET_ALLOW_MARKER='distro-scan-ok'

# shellcheck disable=SC2034
SECRET_PATTERNS=(
    'gh[pousr]_[A-Za-z0-9]{20,}'
    'sk-ant-[A-Za-z0-9-]{10,}'
    'AKIA[0-9A-Z]{16}'
    '-----BEGIN [A-Z ]*PRIVATE KEY-----'
    'xox[baprs]-[A-Za-z0-9-]{10,}'
    'eyJ[A-Za-z0-9_-]{20,}'
)

# Escanea <dir> y escribe una línea "<ruta>:<nlinea>:<texto>" por hallazgo.
# Devuelve 1 si encontró algo, 0 si está limpio.
#
# Dos directorios quedan fuera, por el mismo motivo: no son contenido
# versionado y escanearlos daría falsos positivos permanentes.
#   .git          objetos comprimidos y la config del credential helper
#   .superpowers  scratch ignorado por git (briefs extraídos del plan)
# Quien de verdad gobierna el commit es secrets_scan_staged, que solo ve lo
# que está en el índice: un archivo ignorado nunca llega ahí.
secrets_scan() {
    local dir=${1:-.} hallazgos
    [[ -d "$dir" ]] || return 0

    hallazgos=$(
        grep -rnIE --exclude-dir=.git --exclude-dir=.superpowers \
            -e "$(
                IFS='|'
                printf '%s' "${SECRET_PATTERNS[*]}"
            )" \
            -- "$dir" 2>/dev/null | grep -vF "$SECRET_ALLOW_MARKER" || true
    )

    [[ -z "$hallazgos" ]] && return 0
    printf '%s\n' "$hallazgos"
    return 1
}

# Igual, pero sobre lo que está en el índice de git: exactamente lo que el
# commit va a publicar. Es lo que usa .githooks/pre-commit.
#
# Recorre archivo por archivo en vez de escanear el diff entero, porque el
# diff no dice a qué archivo pertenece cada línea y un aviso sin ruta obliga a
# buscar el token a mano por todo el índice. El formato de salida es el mismo
# que el de secrets_scan: <ruta>:<nlinea>:<texto>.
secrets_scan_staged() {
    local patron f encontrado hallazgos=""
    patron=$(
        IFS='|'
        printf '%s' "${SECRET_PATTERNS[*]}"
    )

    while IFS= read -r -d '' f; do
        encontrado=$(
            git show ":$f" 2>/dev/null |
                grep -nIE -e "$patron" |
                grep -vF "$SECRET_ALLOW_MARKER" || true
        )
        [[ -n "$encontrado" ]] &&
            hallazgos+=$(printf '%s\n' "$encontrado" | sed "s|^|$f:|")$'\n'
    done < <(git diff --cached --name-only -z --diff-filter=ACM 2>/dev/null)

    [[ -z "$hallazgos" ]] && return 0
    printf '%s' "$hallazgos"
    return 1
}
