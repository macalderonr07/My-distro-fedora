#!/usr/bin/env bash
# El manifiesto es la única fuente de verdad sobre qué se versiona. Cada
# aserción de aquí es un requisito literal del spec (§7 y §8.1).
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
source tests/lib/assert.sh
source lib/common.sh 2>/dev/null || true
source lib/manifest.sh 2>/dev/null || true

# --- FORCE: la conf de caelestia entra íntegra, sin excepciones ---

test_caelestia_bak_is_forced() {
    # El spec lo pide explícitamente aunque la regla general excluya *.bak.
    assert_eq "force" "$(manifest_decide '.config/caelestia/monitors.lua.bak')"
}

test_caelestia_shell_json_is_forced() {
    assert_eq "force" "$(manifest_decide '.config/caelestia/shell.json')"
}

test_caelestia_monitor_json_is_forced() {
    assert_eq "force" "$(manifest_decide '.config/caelestia/monitors/eDP-1/shell.json')"
}

test_caelestia_template_is_forced() {
    assert_eq "force" "$(manifest_decide '.config/caelestia/templates/colors.scss')"
}

test_quickshell_own_config_forced() {
    assert_eq "force" "$(manifest_decide '.config/quickshell/config.json')"
}

test_quickshell_modules_forced() {
    assert_eq "force" "$(manifest_decide '.config/quickshell/modules/bar.qml')"
}

test_quickshell_services_forced() {
    assert_eq "force" "$(manifest_decide '.config/quickshell/services/audio.qml')"
}

# --- el clon upstream dentro de quickshell NO entra (ruling pre-flight) ---

test_quickshell_build_is_denied() {
    assert_eq "deny" "$(manifest_decide '.config/quickshell/caelestia/build/x.o')"
}

test_quickshell_clone_is_denied() {
    # Es contenido upstream: se repone con git clone + commit fijado.
    assert_eq "deny" "$(manifest_decide '.config/quickshell/caelestia/modules/bar.qml')"
}

test_quickshell_assets_denied() {
    assert_eq "deny" "$(manifest_decide '.config/quickshell/caelestia/assets/x.png')"
}

# --- secretos ---

test_gh_hosts_is_denied() {
    assert_eq "deny" "$(manifest_decide '.config/gh/hosts.yml')"
}

test_claude_config_is_denied() {
    assert_eq "deny" "$(manifest_decide '.config/Claude/buddy-tokens.json')"
}

test_ssh_denied() {
    assert_eq "deny" "$(manifest_decide '.ssh/id_ed25519')"
}

test_gnupg_denied() {
    assert_eq "deny" "$(manifest_decide '.gnupg/private-keys-v1.d/x.key')"
}

# --- el rice normal ---

test_hypr_conf_is_allowed() {
    assert_eq "allow" "$(manifest_decide '.config/hypr/hyprland.conf')"
}

test_hypr_nested_is_allowed() {
    assert_eq "allow" "$(manifest_decide '.config/hypr/scripts/monitor.sh')"
}

test_waybar_is_allowed() {
    assert_eq "allow" "$(manifest_decide '.config/waybar/config')"
}

test_wallust_is_allowed() {
    assert_eq "allow" "$(manifest_decide '.config/wallust/wallust.toml')"
}

test_local_bin_is_allowed() {
    assert_eq "allow" "$(manifest_decide '.local/bin/wallpaper-app.py')"
}

test_bashrc_is_allowed() {
    assert_eq "allow" "$(manifest_decide '.bashrc')"
}

test_vscode_settings_is_allowed() {
    assert_eq "allow" "$(manifest_decide '.config/Code/User/settings.json')"
}

# --- ruido y estado ---

test_hypr_bak_is_denied() {
    assert_eq "deny" "$(manifest_decide '.config/hypr/hyprland.conf.bak3')"
}

test_hypr_bak_dir_is_denied() {
    assert_eq "deny" "$(manifest_decide '.config/hypr/hypr_bak/x')"
}

test_migration_backup_denied() {
    assert_eq "deny" "$(manifest_decide '.config/hypr.migration-backup-20261123-204152/x')"
}

test_stale_old_copy_denied() {
    # .local/bin/agy.1794864651819783170.old son 201 MB de binario obsoleto.
    assert_eq "deny" "$(manifest_decide '.local/bin/agy.1794864651819783170.old')"
}

test_matugen_not_allowed() {
    # El motor de color real es wallust; .config/matugen está vacío (spec §5).
    assert_eq "deny" "$(manifest_decide '.config/matugen/config.toml')"
}

test_previews_denied() {
    assert_eq "deny" "$(manifest_decide '.local/share/wallpaper-app/previews/a.png')"
}

test_last_state_denied() {
    # Apunta a un id de Steam Workshop que no existirá tras reinstalar.
    assert_eq "deny" "$(manifest_decide '.config/wallpaper-app/last_state.json')"
}

test_vscode_cache_denied() {
    # .config/Code son 816 MB: solo User/ entra.
    assert_eq "deny" "$(manifest_decide '.config/Code/Cache/x.bin')"
}

test_unlisted_is_denied() {
    # Lista blanca: lo que no se nombra, no entra.
    assert_eq "deny" "$(manifest_decide '.config/mozilla/profile/places.sqlite')"
}

test_path_with_space_decides() {
    # Review Focus 1
    assert_eq "deny" "$(manifest_decide '.config/Code/Trust Tokens')"
}

test_node_modules_denied() {
    assert_eq "deny" "$(manifest_decide '.local/bin/node_modules/x/index.js')"
}






test_home_allow_is_not_empty() {
    # Un allowlist accidentalmente vacío daría verde en todo lo demás.
    local n=${#HOME_ALLOW[@]}
    assert_eq "si" "$(((n > 10)) && echo si || echo no)"
}

run_tests
