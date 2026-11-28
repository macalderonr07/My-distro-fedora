#!/usr/bin/env bash
# install.sh, fases 7 (system), 8 (services) y 9 (post).
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
RAIZ=$PWD
source tests/lib/assert.sh
source tests/lib/fixture.sh

# Imprime "home repo log". Las fases privilegiadas pasan por el stub.
_inst_sys() {
    local fases=$1 home repo log
    shift
    home=$(mktemp -d)
    repo=$(make_fake_repo_system)
    log=$(mktemp)
    STUB_LOG="$log" PATH="$RAIZ/tests/stubs-install:$PATH" DISTRO_PRIV_CMD="" \
        HOME="$home" "$RAIZ/install.sh" --home="$home" --repo="$repo" \
        --only="$fases" --yes --with-system "$@" >/dev/null 2>&1
    printf '%s %s %s\n' "$home" "$repo" "$log"
}

_inst_sys_out() {
    local fases=$1 home repo log
    shift
    home=$(mktemp -d)
    repo=$(make_fake_repo_system)
    log=$(mktemp)
    STUB_LOG="$log" PATH="$RAIZ/tests/stubs-install:$PATH" DISTRO_PRIV_CMD="" \
        HOME="$home" "$RAIZ/install.sh" --home="$home" --repo="$repo" \
        --only="$fases" --yes --with-system "$@" 2>&1
    rm -rf "$home" "$repo" "$log"
}

# --- fase 7: /etc ---

test_grub_template_never_applied() {
    # Los UUID son de la instalacion vieja: aplicarlo a ciegas es un sistema
    # que no arranca.
    local h r l
    read -r h r l < <(_inst_sys 7)
    assert_not_contains "$(cat "$l")" "/etc/default/grub"
    rm -rf "$h" "$r" "$l"
}

test_grub_template_instructions_printed() {
    local out
    out=$(_inst_sys_out 7)
    assert_contains "$out" "__LUKS_UUID__"
    assert_contains "$out" "grub2-mkconfig"
}

test_shows_diff_before_applying() {
    # Tocar /etc sin mostrar que cambia es pedir fe, no consentimiento.
    local h r l
    read -r h r l < <(_inst_sys 7)
    assert_contains "$(cat "$l")" "diff"
    rm -rf "$h" "$r" "$l"
}

test_applies_dnf_conf() {
    # Sobre el comando `install`, no sobre el log entero: el `diff` previo
    # tambien menciona dnf.conf y haria pasar la prueba sin aplicar nada.
    local h r l n
    read -r h r l < <(_inst_sys 7)
    n=$(grep '^install ' "$l" | grep -c '/etc/dnf/dnf.conf' || true)
    assert_eq "1" "$n"
    rm -rf "$h" "$r" "$l"
}

test_applies_bluetooth_conf() {
    local h r l n
    read -r h r l < <(_inst_sys 7)
    n=$(grep '^install ' "$l" | grep -c '/etc/bluetooth/main.conf' || true)
    assert_eq "1" "$n"
    rm -rf "$h" "$r" "$l"
}

test_declined_file_not_applied() {
    # Sin --yes y respondiendo "n", no debe tocar nada.
    local h r l
    h=$(mktemp -d)
    r=$(make_fake_repo_system)
    l=$(mktemp)
    printf 'n\nn\nn\nn\n' | STUB_LOG="$l" PATH="$RAIZ/tests/stubs-install:$PATH" \
        DISTRO_PRIV_CMD="" HOME="$h" "$RAIZ/install.sh" --home="$h" --repo="$r" \
        --only=7 --with-system >/dev/null 2>&1
    assert_eq "0" "$(grep -c '^install ' "$l" || true)"
    rm -rf "$h" "$r" "$l"
}

test_system_dry_run_applies_nothing() {
    local h r l
    read -r h r l < <(_inst_sys 7 --dry-run)
    assert_eq "0" "$(grep -c '^install ' "$l" || true)"
    rm -rf "$h" "$r" "$l"
}

test_every_etc_file_is_offered() {
    # Si `confirm` lee de stdin, y stdin del bucle es la salida de `find`, cada
    # pregunta se come un archivo de la lista: la mitad de /etc no se ofrece
    # nunca y la respuesta del usuario es una ruta. Son 4 archivos (el
    # .template no cuenta).
    local h r l out n
    h=$(mktemp -d)
    r=$(make_fake_repo_system)
    l=$(mktemp)
    out=$(printf 's\ns\ns\ns\n' | STUB_LOG="$l" PATH="$RAIZ/tests/stubs-install:$PATH" \
        DISTRO_PRIV_CMD="" HOME="$h" "$RAIZ/install.sh" --home="$h" --repo="$r" \
        --only=7 --with-system 2>&1 || true)
    n=$(printf '%s\n' "$out" | grep -c '^==> system: /etc/')
    assert_eq "4" "$n"
    rm -rf "$h" "$r" "$l"
}

# --- fase 8: servicios ---

test_system_units_enabled() {
    local h r l
    read -r h r l < <(_inst_sys 8)
    assert_contains "$(cat "$l")" "enable auto-cpufreq.service"
    assert_contains "$(cat "$l")" "enable ollama.service"
    rm -rf "$h" "$r" "$l"
}

test_user_units_enabled() {
    local h r l
    read -r h r l < <(_inst_sys 8)
    assert_contains "$(cat "$l")" "--user enable aether.service"
    rm -rf "$h" "$r" "$l"
}

test_slice_not_enabled() {
    # Un .slice no se habilita: systemctl enable falla con el.
    local h r l
    read -r h r l < <(_inst_sys 8)
    assert_not_contains "$(cat "$l")" "aether.slice"
    rm -rf "$h" "$r" "$l"
}

test_timer_installed_in_user_dir() {
    local h r l
    read -r h r l < <(_inst_sys 8)
    assert_file_exists "$h/.config/systemd/user/distro-sync.timer"
    assert_file_exists "$h/.config/systemd/user/distro-sync.service"
    rm -rf "$h" "$r" "$l"
}

test_timer_repo_path_substituted() {
    # Con __REPO_DIR__ sin sustituir, la unidad esta rota.
    local h r l contenido
    read -r h r l < <(_inst_sys 8)
    contenido=$(cat "$h/.config/systemd/user/distro-sync.service" 2>/dev/null)
    assert_not_contains "$contenido" "__REPO_DIR__"
    assert_contains "$contenido" "$r/sync.sh"
    rm -rf "$h" "$r" "$l"
}

test_timer_enabled() {
    local h r l
    read -r h r l < <(_inst_sys 8)
    assert_contains "$(cat "$l")" "--user enable distro-sync.timer"
    rm -rf "$h" "$r" "$l"
}

test_timer_is_weekly() {
    assert_contains "$(cat assets/systemd-user/distro-sync.timer)" "OnCalendar=weekly"
}

test_timer_is_persistent() {
    # Si la maquina estaba apagada, la captura debe correr al arrancar.
    assert_contains "$(cat assets/systemd-user/distro-sync.timer)" "Persistent=true"
}

test_timer_service_does_not_commit() {
    # sync.sh no hace commit a proposito; el timer tampoco debe.
    assert_not_contains "$(cat assets/systemd-user/distro-sync.service)" "git commit"
}

test_timer_not_in_home_tree() {
    # Viven en assets/ porque en home/ el rsync --delete de sync.sh los
    # borraria en la primera captura.
    assert_file_missing home/.config/systemd/user/distro-sync.timer
}

# --- fase 9: post ---

test_post_refreshes_caches() {
    local h r l contenido
    read -r h r l < <(_inst_sys 9)
    contenido=$(cat "$l")
    assert_contains "$contenido" "fc-cache"
    assert_contains "$contenido" "update-desktop-database"
    rm -rf "$h" "$r" "$l"
}

test_post_reminds_relogin() {
    local out
    out=$(_inst_sys_out 9)
    assert_contains "$out" "relogin"
}

test_post_never_fails() {
    # Un gtk-update-icon-cache quejandose no puede marcar el restore como roto.
    local out
    out=$(_inst_sys_out 9)
    assert_contains "$out" "9 post            ok"
}

run_tests
