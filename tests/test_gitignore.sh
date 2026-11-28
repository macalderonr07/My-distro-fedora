#!/usr/bin/env bash
# .gitignore es la segunda capa contra secretos (spec §8.4), pero sus patrones
# genéricos (*.bak, *token*) chocan con la capa FORCE (§8.1), que manda
# versionar la conf de caelestia íntegra. Estas pruebas fijan ese equilibrio.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
source tests/lib/assert.sh

# Devuelve "si" si git ignoraría la ruta, "no" si no.
ignorado() {
    if git check-ignore -q "$1" 2>/dev/null; then echo "si"; else echo "no"; fi
}

# --- FORCE: deben versionarse aunque un patrón genérico los capture ---

test_caelestia_bak_not_ignored() {
    assert_eq "no" "$(ignorado home/.config/caelestia/monitors.lua.bak)"
}

test_caelestia_shell_json_not_ignored() {
    assert_eq "no" "$(ignorado home/.config/caelestia/shell.json)"
}

test_caelestia_monitor_json_not_ignored() {
    assert_eq "no" "$(ignorado home/.config/caelestia/monitors/eDP-1/shell.json)"
}

test_quickshell_own_config_not_ignored() {
    assert_eq "no" "$(ignorado home/.config/quickshell/config.json)"
}

test_quickshell_modules_not_ignored() {
    assert_eq "no" "$(ignorado home/.config/quickshell/modules/bar.qml)"
}

test_wallpaper_app_not_ignored() {
    assert_eq "no" "$(ignorado apps/wallpaper-app/wallpaper_app/state.py)"
}

test_secrets_lib_not_ignored() {
    # El patrón genérico *secret* ignoraba el propio escáner: nunca se habría
    # commiteado y el repo se habría quedado sin su última capa de defensa.
    assert_eq "no" "$(ignorado lib/secrets.sh)"
}

test_secrets_tests_not_ignored() {
    assert_eq "no" "$(ignorado tests/test_secrets.sh)"
}

test_project_sources_not_ignored() {
    # Red general: ningún archivo propio del proyecto debe caer en un patrón
    # genérico de secreto.
    local ignorados
    ignorados=$(git ls-files --others --ignored --exclude-standard \
        -- lib tests install.sh sync.sh 2>/dev/null | grep -v '^$' || true)
    assert_eq "" "$ignorados"
}

# --- DENY: deben quedar fuera ---

test_gh_hosts_ignored() {
    assert_eq "si" "$(ignorado home/.config/gh/hosts.yml)"
}

test_claude_tokens_ignored() {
    assert_eq "si" "$(ignorado home/.config/Claude/buddy-tokens.json)"
}

test_hypr_bak_ignored() {
    assert_eq "si" "$(ignorado home/.config/hypr/hyprland.conf.bak3)"
}

test_previews_ignored() {
    assert_eq "si" "$(ignorado home/.local/share/wallpaper-app/previews/a.png)"
}

test_upstream_clone_build_ignored() {
    assert_eq "si" "$(ignorado home/.config/quickshell/caelestia/build/x.o)"
}

test_ssh_key_ignored() {
    assert_eq "si" "$(ignorado home/.ssh/id_ed25519)"
}

test_superpowers_workspace_ignored() {
    assert_eq "si" "$(ignorado .superpowers/sdd/x/progress.md)"
}

run_tests
