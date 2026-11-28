#!/usr/bin/env bash
# Corre cada tests/test_*.sh en su propio proceso. Sale 1 si alguno falla.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

solo=${1:-}
fallos=0
archivos=0

for f in tests/test_*.sh; do
    [[ -e $f ]] || continue
    if [[ -n $solo && $f != *"$solo"* ]]; then continue; fi
    archivos=$((archivos + 1))
    printf '== %s\n' "$f"
    if ! bash "$f"; then
        fallos=$((fallos + 1))
    fi
done

printf '\n'
if ((fallos == 0)); then
    printf 'TODO VERDE — %d archivo(s) de prueba\n' "$archivos"
else
    printf 'FALLARON %d de %d archivo(s) de prueba\n' "$fallos" "$archivos"
fi
exit $((fallos > 0))
