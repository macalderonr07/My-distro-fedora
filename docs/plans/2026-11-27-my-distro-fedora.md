# My-distro-fedora — Plan de implementación

> **Para agentes ejecutores:** SUB-SKILL REQUERIDA: usar
> superpowers:subagent-driven-development (recomendada) o
> superpowers:executing-plans para implementar este plan tarea por tarea.
> Los pasos usan sintaxis de checkbox (`- [ ]`) para seguimiento.

**Goal:** Construir el kit de restauración personal de Fedora 44 + Hyprland
en `https://github.com/macalderonr07/My-distro-fedora.git`: un allowlist
curado, `sync.sh` para capturar el sistema en el repo e `install.sh` para
reponerlo en un Fedora limpio.

**Architecture:** Bash puro, sin dependencias externas. Tres bibliotecas
(`lib/common.sh`, `lib/manifest.sh`, `lib/secrets.sh`) que los dos scripts de
entrada consumen. `manifest.sh` es la única fuente de verdad sobre qué se
versiona, en tres capas de prioridad creciente: `HOME_ALLOW` < `DENY` <
`FORCE`. Toda operación privilegiada pasa por `run_priv()` y toda ruta de
origen/destino es inyectable (`--home`, `--repo`), lo que hace ambos scripts
probables sin tocar el sistema real.

**Tech Stack:** bash 5, rsync, git, dnf5, flatpak, snap, systemd (user y
system). Arnés de pruebas propio en bash (no hay `bats` ni `shellcheck`
instalados y el diseño prohíbe dependencias nuevas).

**Spec:** `docs/specs/2026-11-27-my-distro-fedora-design.md` (hoy en
`/home/p1chul1n0/Documentos/My-distro-fedora-design.md`; la Tarea 1 lo mueve
al repo).

## Global Constraints

- Bash puro. Ninguna dependencia que no venga en un Fedora Workstation
  mínimo. Prohibido `bats`, `shellcheck`, `stow`, `chezmoi`, `ansible`.
- Todo script arranca con `set -euo pipefail`.
- Objetivo de tamaño del repo: **< 50 MB**.
- El repo es **público**. Cero secretos versionados.
- Rutas absolutas de esta máquina: `HOME=/home/p1chul1n0`, usuario
  `p1chul1n0`, Fedora `44`.
- `/etc/default/grub` **nunca** se aplica automáticamente.
- Ninguna capa `FORCE` puede saltarse el escaneo de secretos.
- Toda operación con `sudo` pasa por `run_priv()`; ningún `sudo` literal
  en el cuerpo de los scripts.
- Mensajes de commit en inglés, prefijo convencional (`feat:`, `test:`,
  `docs:`, `chore:`). Documentación y comentarios de usuario en español.

## Review Focus

Cinco clases de entrada que el diseño implica y que conviene fijar con una
prueba explícita, de más a menos probable que muerdan:

1. **Rutas con espacios y acentos.** `Trust Tokens`, `Imágenes`, `Música`
   existen en este HOME. Un `for f in $(...)` sin comillas las parte en dos.
   Prueba en Tarea 3 y Tarea 5.
2. **Un archivo borrado de HOME debe desaparecer del repo.** Sin
   `rsync --delete`, el repo acumula configs muertas para siempre y el
   restore las repone. Prueba en Tarea 5.
3. **Una entrada del allowlist que no existe.** `.config/waypaper` está
   vacío hoy y `.config/matugen` no tiene archivos; mañana puede faltar otra.
   `sync.sh` debe omitirla y seguir, no abortar. Prueba en Tarea 5.
4. **Un paquete o COPR que ya no existe.** En Fedora 45 algún COPR estará
   retirado. `install.sh` debe reportarlo al final y continuar, no morir en
   el paquete 40 de 300. Prueba en Tarea 9.
5. **Un symlink que apunta fuera de HOME.** `.local/bin` tiene ejecutables y
   `.icons/default` suele ser un enlace. Hay que copiar el enlace, no seguirlo
   y arrastrar su destino. Prueba en Tarea 5.

---

## Estructura de archivos

| Archivo | Responsabilidad |
|---|---|
| `lib/common.sh` | Logging, aborto, confirmación, backup de archivos, `run_priv()`, modo dry-run. Cero conocimiento del dominio. |
| `lib/manifest.sh` | Las tres listas y la decisión por ruta. Única fuente de verdad sobre qué se versiona. Sin efectos secundarios. |
| `lib/secrets.sh` | Patrones de token y escáner. Independiente del manifiesto a propósito: es el último portón. |
| `sync.sh` | Sistema → repo. Siete fases. |
| `install.sh` | Repo → sistema. Diez fases (0-9). |
| `tests/lib/assert.sh` | Aserciones y `run_tests`. |
| `tests/lib/fixture.sh` | Construcción de un HOME falso realista. |
| `tests/stubs/*` | Ejecutables falsos (`dnf`, `flatpak`, `snap`, `npm`, `pipx`, `cargo`, `code`) para probar las fases de paquetes sin red. |
| `tests/test_*.sh` | Una prueba por unidad. |
| `tests/run.sh` | Descubre y corre `tests/test_*.sh`. |
| `packages/`, `home/`, `apps/`, `system/`, `sources/`, `assets/` | Datos generados por `sync.sh`, consumidos por `install.sh`. |
| `docs/` | Spec, plan, runbook, manual. |
| `.githooks/pre-commit` | Segundo portón de secretos. |

---

### Task 1: Bootstrap del repo y arnés de pruebas

**Files:**
- Create: `README.md`, `.gitignore`, `tests/run.sh`, `tests/lib/assert.sh`,
  `tests/test_harness.sh`
- Create: `docs/specs/2026-11-27-my-distro-fedora-design.md` (movido desde
  `/home/p1chul1n0/Documentos/My-distro-fedora-design.md`)
- Create: `docs/plans/2026-11-27-my-distro-fedora.md` (movido desde
  `/home/p1chul1n0/Documentos/My-distro-fedora-plan.md`)

**Interfaces:**
- Consumes: nada.
- Produces: `tests/lib/assert.sh` expone
  `assert_eq <esperado> <obtenido> [msg]`,
  `assert_contains <cadena> <subcadena> [msg]`,
  `assert_not_contains <cadena> <subcadena> [msg]`,
  `assert_file_exists <ruta>`, `assert_file_missing <ruta>`,
  `assert_status <codigo_esperado> <cmd...>`,
  y `run_tests` — que ejecuta toda función declarada en el archivo que la
  invoca cuyo nombre empiece por `test_`, imprime `ok`/`FAIL` por cada una y
  sale 1 si alguna falló. Cada fallo imprime esperado y obtenido.
  `tests/run.sh` ejecuta cada `tests/test_*.sh` en un subproceso y sale 1 si
  alguno falla.

- [ ] **Step 1: Clonar el repo vacío**

```bash
git clone https://github.com/macalderonr07/My-distro-fedora.git ~/My-distro-fedora
cd ~/My-distro-fedora
git config core.hooksPath .githooks
```

Si el clon avisa de repositorio vacío, es lo esperado. Crear la rama por
defecto `main` si no existe.

- [ ] **Step 2: Escribir la prueba del arnés, que debe fallar**

`tests/test_harness.sh`:

```bash
test_assert_eq_passes()      { assert_eq "a" "a"; }
test_assert_contains()       { assert_contains "hola mundo" "mundo"; }
test_assert_file_exists()    { assert_file_exists "$0"; }
test_assert_file_missing()   { assert_file_missing "/no/existe/$$"; }
test_assert_status()         { assert_status 1 false; }
test_path_with_spaces()      { local d; d=$(mktemp -d); mkdir -p "$d/Trust Tokens"; assert_file_exists "$d/Trust Tokens"; rm -rf "$d"; }
```

- [ ] **Step 3: Correr y verificar que falla**

Run: `./tests/run.sh`
Expected: FAIL — `tests/lib/assert.sh: No such file or directory`

- [ ] **Step 4: Implementar `tests/lib/assert.sh` y `tests/run.sh`**

`run_tests` descubre las funciones con
`declare -F | awk '{print $3}' | grep '^test_'`. Cada prueba corre en su
propio subproceso para que un `exit` no mate la tanda.

- [ ] **Step 5: Correr y verificar que pasa**

Run: `./tests/run.sh`
Expected: PASS, 6 pruebas ok.

- [ ] **Step 6: Escribir `README.md`, `.gitignore` y mover los documentos**

`README.md`: qué es, advertencia de que es de una sola máquina, y el restore
en tres comandos. `.gitignore` con los patrones de secreto de §8.4 del
diseño más `*.pyc`, `__pycache__/`, `node_modules/`.

- [ ] **Step 7: Commit**

```bash
git add README.md .gitignore tests docs
git commit -m "chore: bootstrap repo, test harness and design docs"
```

---

### Task 2: `lib/common.sh`

**Files:**
- Create: `lib/common.sh`
- Test: `tests/test_common.sh`

**Interfaces:**
- Consumes: nada.
- Produces:
  - `log_info <msg>`, `log_warn <msg>`, `log_err <msg>` — a stderr, con
    prefijo `==>`, `warn:`, `error:`.
  - `die <msg>` — `log_err` y `exit 1`.
  - `require_cmd <cmd>...` — `die` nombrando todos los que falten.
  - `confirm <prompt>` — devuelve 0/1; devuelve 0 sin preguntar si
    `DISTRO_ASSUME_YES=1`.
  - `backup_file <ruta> <raiz_backup>` — copia `<ruta>` dentro de
    `<raiz_backup>` preservando la ruta relativa a `$HOME`, crea los
    directorios intermedios, e imprime el destino. No hace nada e imprime
    cadena vacía si `<ruta>` no existe.
  - `run_priv <cmd>...` — ejecuta con `${DISTRO_PRIV_CMD:-sudo}`. Si
    `DISTRO_DRY_RUN=1`, imprime `[dry-run] <cmd>` y devuelve 0 sin ejecutar.
  - `run_cmd <cmd>...` — igual que `run_priv` pero sin privilegios.

- [ ] **Step 1: Escribir las pruebas que fallan**

`tests/test_common.sh`:

```bash
test_die_exits_1()           { assert_status 1 bash -c 'source lib/common.sh; die boom'; }
test_require_cmd_missing()   { local out; out=$(bash -c 'source lib/common.sh; require_cmd ls no_existe_xyz' 2>&1); assert_contains "$out" "no_existe_xyz"; }
test_require_cmd_present()   { assert_status 0 bash -c 'source lib/common.sh; require_cmd ls bash'; }
test_confirm_assume_yes()    { assert_status 0 bash -c 'DISTRO_ASSUME_YES=1; source lib/common.sh; confirm "seguir?"'; }
test_run_priv_uses_stub()    { local out; out=$(DISTRO_PRIV_CMD=echo bash -c 'source lib/common.sh; run_priv dnf install foo'); assert_eq "dnf install foo" "$out"; }
test_run_priv_dry_run()      { local out; out=$(DISTRO_DRY_RUN=1 DISTRO_PRIV_CMD=false bash -c 'source lib/common.sh; run_priv rm -rf /'); assert_contains "$out" "[dry-run]"; }
test_backup_preserves_path() { ... }   # crea $fake/.config/hypr/h.conf, respalda, afirma que existe en $bk/.config/hypr/h.conf
test_backup_path_with_space(){ ... }   # igual con ".config/Trust Tokens/x" — cubre Review Focus 1
test_backup_missing_is_noop(){ local out; out=$(... backup_file "/no/existe" "$bk"); assert_eq "" "$out"; }
```

- [ ] **Step 2: Correr y verificar que fallan**

Run: `./tests/run.sh`
Expected: FAIL — `lib/common.sh: No such file or directory`

- [ ] **Step 3: Implementar `lib/common.sh`**

`backup_file` deriva la ruta relativa con `${ruta#$HOME/}` y usa
`install -D` para crear el árbol en un solo paso. Todas las expansiones de
ruta entre comillas.

- [ ] **Step 4: Correr y verificar que pasan**

Run: `./tests/run.sh`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add lib/common.sh tests/test_common.sh
git commit -m "feat: add lib/common.sh with logging, backup and privilege wrapper"
```

---

### Task 3: `lib/manifest.sh` — las tres capas

**Files:**
- Create: `lib/manifest.sh`
- Test: `tests/test_manifest.sh`

**Interfaces:**
- Consumes: `lib/common.sh`.
- Produces:
  - Arrays `HOME_ALLOW`, `DENY`, `FORCE` con el contenido literal de §7 y
    §8.1 del diseño.
  - `manifest_decide <ruta_relativa_a_home>` — imprime exactamente
    `force`, `allow` o `deny`. Orden de evaluación: `FORCE` primero,
    luego `DENY`, luego `HOME_ALLOW`, y `deny` si nada coincide.
  - `manifest_rsync_filters <dir_salida>` — escribe
    `<dir_salida>/include.txt` (desde `FORCE`) y
    `<dir_salida>/exclude.txt` (desde `DENY`), en el formato que espera
    `rsync --include-from` / `--exclude-from`.

- [ ] **Step 1: Escribir las pruebas que fallan**

`tests/test_manifest.sh` — cada aserción es un requisito del diseño:

```bash
test_caelestia_bak_is_forced()      { assert_eq "force" "$(manifest_decide '.config/caelestia/monitors.lua.bak')"; }
test_caelestia_monitor_json()       { assert_eq "force" "$(manifest_decide '.config/caelestia/monitors/eDP-1/shell.json')"; }
test_quickshell_build_is_denied()   { assert_eq "deny"  "$(manifest_decide '.config/quickshell/caelestia/build/x.o')"; }
test_quickshell_clone_is_denied()   { assert_eq "deny"  "$(manifest_decide '.config/quickshell/caelestia/modules/bar.qml')"; }
test_quickshell_assets_denied()     { assert_eq "deny"  "$(manifest_decide '.config/quickshell/caelestia/assets/x.png')"; }
test_quickshell_own_config_forced() { assert_eq "force" "$(manifest_decide '.config/quickshell/config.json')"; }
test_quickshell_modules_forced()    { assert_eq "force" "$(manifest_decide '.config/quickshell/modules/bar.qml')"; }
test_gh_hosts_is_denied()           { assert_eq "deny"  "$(manifest_decide '.config/gh/hosts.yml')"; }
test_claude_config_is_denied()      { assert_eq "deny"  "$(manifest_decide '.config/Claude/buddy-tokens.json')"; }
test_hypr_conf_is_allowed()         { assert_eq "allow" "$(manifest_decide '.config/hypr/hyprland.conf')"; }
test_hypr_bak_is_denied()           { assert_eq "deny"  "$(manifest_decide '.config/hypr/hyprland.conf.bak3')"; }
test_hypr_bak_dir_is_denied()       { assert_eq "deny"  "$(manifest_decide '.config/hypr/hypr_bak/x')"; }
test_matugen_not_allowed()          { assert_eq "deny"  "$(manifest_decide '.config/matugen/config.toml')"; }
test_wallust_is_allowed()           { assert_eq "allow" "$(manifest_decide '.config/wallust/wallust.toml')"; }
test_previews_denied()              { assert_eq "deny"  "$(manifest_decide '.local/share/wallpaper-app/previews/a.png')"; }
test_last_state_denied()            { assert_eq "deny"  "$(manifest_decide '.config/wallpaper-app/last_state.json')"; }
test_ssh_denied()                   { assert_eq "deny"  "$(manifest_decide '.ssh/id_ed25519')"; }
test_unlisted_is_denied()           { assert_eq "deny"  "$(manifest_decide '.config/mozilla/profile/places.sqlite')"; }
test_path_with_space_decides()      { assert_eq "deny"  "$(manifest_decide '.config/Code/Trust Tokens')"; }   # Review Focus 1
test_filters_written()              { ... }  # manifest_rsync_filters en un tmpdir; afirma que include.txt menciona caelestia y exclude.txt menciona build
```

- [ ] **Step 2: Correr y verificar que fallan**

Run: `./tests/run.sh`
Expected: FAIL — `manifest_decide: command not found`

- [ ] **Step 3: Implementar `lib/manifest.sh`**

La comparación de patrones usa `[[ $ruta == $patron ]]` con el patrón **sin**
comillas (para que el glob actúe) y la ruta **con** comillas. Un patrón que
nombra un directorio coincide con todo lo que haya debajo: normalizar
añadiendo `/*` cuando el patrón no lo traiga.

- [ ] **Step 4: Correr y verificar que pasan**

Run: `./tests/run.sh`
Expected: PASS, 20 pruebas de manifiesto ok.

- [ ] **Step 5: Commit**

```bash
git add lib/manifest.sh tests/test_manifest.sh
git commit -m "feat: add manifest with allow/deny/force layers"
```

---

### Task 4: `lib/secrets.sh` y el hook de pre-commit

**Files:**
- Create: `lib/secrets.sh`, `.githooks/pre-commit`
- Test: `tests/test_secrets.sh`

**Interfaces:**
- Consumes: `lib/common.sh`.
- Produces:
  - Array `SECRET_PATTERNS` con los seis patrones de §8.4:
    `gh[pousr]_`, `sk-ant-`, `AKIA`, `-----BEGIN .*PRIVATE KEY-----`,
    `xox[baprs]-`, `eyJ[A-Za-z0-9_-]{20,}`.
  - `secrets_scan <dir>` — imprime una línea `<ruta>:<nlinea>:<patron>` por
    hallazgo; devuelve 1 si hubo alguno, 0 si no. Usa `grep -rnE` y omite
    `.git/`.
  - `secrets_scan_staged` — igual pero sobre `git diff --cached` del repo
    actual.

- [ ] **Step 1: Escribir las pruebas que fallan**

```bash
test_clean_dir_passes()      { local d; d=$(mktemp -d); echo "hola" > "$d/a.txt"; assert_status 0 secrets_scan "$d"; rm -rf "$d"; }
test_detects_gh_token()      { ... echo 'token=ghp_0123456789abcdefghijABCDEFGHIJ0123' ... ; assert_status 1 secrets_scan "$d"; }  # distro-scan-ok
test_detects_anthropic_key() { ... 'sk-ant-api03-xxxx' ... assert_status 1 ... }  # distro-scan-ok
test_detects_private_key()   { ... '-----BEGIN OPENSSH PRIVATE KEY-----' ... assert_status 1 ... }  # distro-scan-ok
test_detects_jwt()           { ... 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9' ... assert_status 1 ... }  # distro-scan-ok
test_reports_file_and_line() { local out; out=$(secrets_scan "$d" || true); assert_contains "$out" "a.txt:1"; }
test_skips_dot_git()         { ... crea "$d/.git/config" con un token ...; assert_status 0 secrets_scan "$d"; }
test_forced_path_not_exempt(){ ... crea "$d/.config/caelestia/shell.json" con un token; assert_status 1 secrets_scan "$d"; }  # FORCE no exime
```

- [ ] **Step 2: Correr y verificar que fallan**

Run: `./tests/run.sh`
Expected: FAIL — `secrets_scan: command not found`

- [ ] **Step 3: Implementar `lib/secrets.sh` y `.githooks/pre-commit`**

El hook es ejecutable, llama a `secrets_scan_staged`, y al fallar imprime el
hallazgo más la línea `para saltarlo a conciencia: git commit --no-verify`.

- [ ] **Step 4: Correr y verificar que pasan**

Run: `./tests/run.sh`
Expected: PASS

- [ ] **Step 5: Verificar el hook de verdad**

```bash
echo 'ghp_0123456789abcdefghijABCDEFGHIJ0123' > /tmp/leak.txt  # distro-scan-ok
cp /tmp/leak.txt ./leak.txt && git add leak.txt
git commit -m "test: should be blocked"
```
Expected: el commit falla nombrando `leak.txt`. Luego
`git reset leak.txt && rm leak.txt`.

- [ ] **Step 6: Commit**

```bash
git add lib/secrets.sh .githooks/pre-commit tests/test_secrets.sh
git commit -m "feat: add secret scanner and pre-commit gate"
```

---

### Task 5: `sync.sh` — dotfiles, app de fondos y el `start.sh` del clon

**Files:**
- Create: `sync.sh`, `tests/lib/fixture.sh`
- Test: `tests/test_sync_dotfiles.sh`

**Interfaces:**
- Consumes: `lib/common.sh`, `lib/manifest.sh`.
- Produces:
  - `sync.sh [--home=DIR] [--repo=DIR] [--dry-run] [--only=FASE]`. `--home`
    por defecto `$HOME`, `--repo` por defecto el directorio del script.
    Fases: `dotfiles app clonefile packages system upstream scan report`.
    Una bandera desconocida produce `die` nombrándola.
  - `tests/lib/fixture.sh` expone `make_fake_home` — imprime la ruta de un
    HOME temporal que contiene, como mínimo:
    `.config/caelestia/{shell.json,monitors.lua.bak,monitors/eDP-1/shell.json}`,
    `.config/quickshell/{config.json,caelestia/build/big.o,caelestia/start.sh}`,
    `.config/hypr/{hyprland.conf,hyprland.conf.bak3,hypr_bak/old.conf}`,
    `.config/gh/hosts.yml`, `.config/Code/Trust Tokens`,
    `.config/wallust/wallust.toml`, `.local/bin/script.sh`,
    `.local/bin/enlace -> /usr/bin/ls`,
    `.local/share/wallpaper-app/previews/a.png`,
    y `proyectos/wallpaper-app/wallpaper_app/__init__.py`.

- [ ] **Step 1: Escribir las pruebas que fallan**

`tests/test_sync_dotfiles.sh`:

```bash
test_caelestia_copied_whole()   { assert_file_exists "$repo/home/.config/caelestia/monitors.lua.bak"; }
test_monitor_json_copied()      { assert_file_exists "$repo/home/.config/caelestia/monitors/eDP-1/shell.json"; }
test_build_not_copied()         { assert_file_missing "$repo/home/.config/quickshell/caelestia/build/big.o"; }
test_quickshell_config_copied() { assert_file_exists "$repo/home/.config/quickshell/config.json"; }
test_gh_hosts_not_copied()      { assert_file_missing "$repo/home/.config/gh/hosts.yml"; }
test_hypr_conf_copied()         { assert_file_exists "$repo/home/.config/hypr/hyprland.conf"; }
test_hypr_bak_not_copied()      { assert_file_missing "$repo/home/.config/hypr/hyprland.conf.bak3"; }
test_previews_not_copied()      { assert_file_missing "$repo/home/.local/share/wallpaper-app/previews/a.png"; }
test_app_vendored()             { assert_file_exists "$repo/apps/wallpaper-app/wallpaper_app/__init__.py"; }
test_clone_start_sh_extracted() { assert_file_exists "$repo/home/.config/quickshell-caelestia-start.sh"; }

# Review Focus
test_space_path_not_copied()    { assert_file_missing "$repo/home/.config/Code/Trust Tokens"; }                 # RF1
test_deleted_file_is_removed()  { ... 2do sync tras borrar hyprland.conf del fake home; assert_file_missing ... } # RF2
test_missing_allow_entry_ok()   { ... fake home sin .config/waypaper; assert_status 0 sync ... }                 # RF3
test_symlink_stays_symlink()    { assert_eq "link" "$(stat -c %F "$repo/home/.local/bin/enlace" | ...)"; }       # RF5
test_dry_run_writes_nothing()   { ... --dry-run sobre repo vacío; assert_file_missing "$repo/home"; }
test_sync_is_idempotent()       { ... dos corridas; assert_eq "$(md5 tras 1)" "$(md5 tras 2)"; }
```

- [ ] **Step 2: Correr y verificar que fallan**

Run: `./tests/run.sh`
Expected: FAIL — `sync.sh: No such file or directory`

- [ ] **Step 3: Implementar el parseo de argumentos y la fase `dotfiles`**

Un `rsync -a --delete --links` por entrada de `HOME_ALLOW`, con
`--include-from` y `--exclude-from` generados por
`manifest_rsync_filters`. `--links` (no `--copy-links`) resuelve RF5;
`--delete` resuelve RF2; un `[[ -e ]]` antes de cada entrada resuelve RF3.
`--dry-run` añade `-n` a rsync y activa `DISTRO_DRY_RUN=1`.

- [ ] **Step 4: Implementar las fases `app` y `clonefile`**

`app`: `rsync -a --delete --filter=':- .gitignore'` de
`<home>/proyectos/wallpaper-app/` a `<repo>/apps/wallpaper-app/`.
`clonefile`: copia `<home>/.config/quickshell/caelestia/start.sh` a
`<repo>/home/.config/quickshell-caelestia-start.sh`; omite con `log_warn` si
no existe.

- [ ] **Step 5: Correr y verificar que pasan**

Run: `./tests/run.sh`
Expected: PASS, 16 pruebas de sync ok.

- [ ] **Step 6: Commit**

```bash
git add sync.sh tests/lib/fixture.sh tests/test_sync_dotfiles.sh
git commit -m "feat: add sync.sh dotfile, app and clone-file phases"
```

---

### Task 6: `sync.sh` — fase de paquetes

**Files:**
- Modify: `sync.sh`
- Create: `tests/stubs/{dnf,flatpak,snap,npm,pipx,cargo,code}`
- Test: `tests/test_sync_packages.sh`

**Interfaces:**
- Consumes: `sync.sh` de la Tarea 5.
- Produces: tras la fase `packages`, estos archivos en `<repo>/packages/`,
  todos ordenados y uno por línea: `rpm-explicit.txt`, `rpm-all.txt`,
  `flatpak.txt`, `snap.txt`, `npm-global.txt`, `pipx.txt`, `cargo.txt`,
  `vscode-extensions.txt`, `copr.txt`, y los `.repo` en `packages/repos/`.
  `copr.txt` lleva una línea por COPR en formato `owner/project`.

- [ ] **Step 1: Escribir las pruebas que fallan**

Los stubs se añaden al PATH; cada uno imprime una salida canónica fija.
`sync.sh` acepta `--repos-dir=DIR` para que la prueba apunte a un
`/etc/yum.repos.d` falso.

```bash
test_copr_format()        { assert_contains "$(cat $repo/packages/copr.txt)" "solopasha/hyprland"; }
test_copr_count()         { assert_eq 14 "$(wc -l < $repo/packages/copr.txt)"; }
test_third_party_repos()  { assert_file_exists "$repo/packages/repos/rpmfusion-free.repo"; }
test_fedora_repo_skipped(){ assert_file_missing "$repo/packages/repos/fedora.repo"; }
test_flatpak_list()       { assert_contains "$(cat $repo/packages/flatpak.txt)" "md.obsidian.Obsidian"; }
test_snap_list()          { assert_contains "$(cat $repo/packages/snap.txt)" "dbeaver-ce"; }
test_lists_are_sorted()   { assert_eq "$(sort $repo/packages/flatpak.txt)" "$(cat $repo/packages/flatpak.txt)"; }
test_no_dupes()           { assert_eq "$(sort -u ...| wc -l)" "$(wc -l < ...)"; }  # pupgui2 sale 2 veces en flatpak list
test_missing_tool_warns() { ... PATH sin 'snap'; assert_status 0 sync --only=packages; y snap.txt queda vacío con un warning }
```

- [ ] **Step 2: Correr y verificar que fallan**

Run: `./tests/run.sh`
Expected: FAIL — `packages/copr.txt` no existe

- [ ] **Step 3: Implementar la fase `packages`**

`rpm-explicit.txt`: intentar `dnf history userinstalled`; si devuelve vacío
(es el caso en esta máquina), caer a `dnf repoquery --qf '%{name}'
--installed` restando los paquetes del grupo
`@workstation-product-environment`. Dejar el método usado anotado como
comentario en la primera línea del archivo.
Cada herramienta ausente produce `log_warn` y un archivo vacío, nunca un
aborto. Todas las listas pasan por `sort -u`.

- [ ] **Step 4: Correr y verificar que pasan**

Run: `./tests/run.sh`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add sync.sh tests/stubs tests/test_sync_packages.sh
git commit -m "feat: add sync.sh package inventory phase"
```

---

### Task 7: `sync.sh` — sistema, upstream, portón de secretos y reporte

**Files:**
- Modify: `sync.sh`
- Create: `sources/upstream.tsv`, `assets/fonts.tsv`, `assets/themes.tsv`
- Test: `tests/test_sync_system.sh`

**Interfaces:**
- Consumes: `lib/secrets.sh`, `sync.sh` de las Tareas 5-6.
- Produces:
  - `system/etc/default/grub.template` con los UUID sustituidos por
    `__LUKS_UUID__` y `__ROOT_UUID__`.
  - `sources/upstream.tsv`, cuatro columnas separadas por tabulador:
    `url <TAB> commit <TAB> destino_relativo_a_home <TAB> comando_build`.
    Ocho filas, con los commits ya verificados:
    `caelestia-dots/shell fbb3d1be07 .config/quickshell/caelestia`,
    `caelestia-dots/caelestia f6d5250c75 .config/caelestia_app`,
    `caelestia-dots/cli 9c3b980c70 caelestia-cli`,
    `outfoxxed/quickshell 2d3b3e9c70 quickshell`,
    `AdnanHodzic/auto-cpufreq 09a605d929 auto-cpufreq`,
    `bayasdev/envycontrol 45554a505b envycontrol`,
    `Almamu/linux-wallpaperengine b016d7d1fd linux-wallpaperengine`,
    `rhgndf/ms912x b502d3f2d7 ms912x`.
  - `assets/fonts.tsv`: seis filas (`JetBrainsMono`, `JetBrainsMonoNerd`,
    `FantasqueSansMono`, `FantasqueSansMonoNerd`, `MaterialSymbols`,
    `VictorMono`), columnas `nombre <TAB> url <TAB> destino`.
  - La fase `scan` aborta `sync.sh` con código 1 si `secrets_scan` halla algo.

- [ ] **Step 1: Escribir las pruebas que fallan**

```bash
test_grub_luks_redacted()   { assert_contains "$(cat $repo/system/etc/default/grub.template)" "__LUKS_UUID__"; }
test_grub_no_real_uuid()    { assert_not_contains "$(cat $repo/system/etc/default/grub.template)" "985175ff"; }
test_grub_root_redacted()   { assert_not_contains "$(cat $repo/system/etc/default/grub.template)" "7c9dda65"; }
test_grub_keeps_nvidia()    { assert_contains "$(cat $repo/system/etc/default/grub.template)" "nvidia-drm.modeset=1"; }
test_livesys_excluded()     { assert_file_missing "$repo/system/etc/sysconfig/livesys"; }
test_upstream_has_8_rows()  { assert_eq 8 "$(grep -cv '^#' sources/upstream.tsv)"; }
test_upstream_commit_pinned(){ assert_contains "$(grep caelestia-dots/shell sources/upstream.tsv)" "fbb3d1be"; }
test_upstream_dirty_warns() { ... clon falso con cambios sin commitear; assert_contains "$out" "cambios locales"; }
test_scan_aborts_sync()     { ... planta un token en el fake home dentro de .config/caelestia; assert_status 1 sync; }
test_report_prints_size()   { assert_contains "$out" "MB"; }
```

- [ ] **Step 2: Correr y verificar que fallan**

Run: `./tests/run.sh`
Expected: FAIL — `grub.template` no existe

- [ ] **Step 3: Implementar las fases `system`, `upstream`, `scan` y `report`**

La redacción de GRUB sustituye por expresión regular de UUID
(`[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}`), no por el
valor literal, para que siga funcionando si el UUID cambia. La fase
`upstream` recorre `upstream.tsv`, hace `git -C <destino> rev-parse HEAD`,
reescribe la columna de commit, y avisa si `git status --porcelain` no está
vacío. `report` imprime `git status --short`, el número de archivos y
`du -sh` del repo.

- [ ] **Step 4: Correr y verificar que pasan**

Run: `./tests/run.sh`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add sync.sh sources assets tests/test_sync_system.sh
git commit -m "feat: add sync.sh system, upstream, scan and report phases"
```

---

### Task 8: `install.sh` — esqueleto, preflight y selección de fases

**Files:**
- Create: `install.sh`
- Test: `tests/test_install_cli.sh`

**Interfaces:**
- Consumes: `lib/common.sh`.
- Produces:
  - `install.sh [--home=DIR] [--repo=DIR] [--dry-run] [--only=N,...]
    [--from=N] [--with-system] [--yes]`.
  - Registro de fases: array `PHASES` indexado 0-9 con el nombre de cada
    fase, y una función `phase_<nombre>` por cada una.
  - `phase_selected <n>` — devuelve 0 si la fase n debe correr según
    `--only`/`--from`; la fase 7 (`system`) además exige `--with-system`.
  - Al terminar imprime un resumen con una línea por fase:
    `ok`, `omitida` o `FALLÓ`. Sale 1 si alguna falló.

- [ ] **Step 1: Escribir las pruebas que fallan**

```bash
test_help_lists_10_phases()  { assert_eq 10 "$(./install.sh --help | grep -c '^  [0-9] ')"; }
test_only_runs_one()         { local out; out=$(./install.sh --only=0 --dry-run); assert_contains "$out" "preflight"; assert_not_contains "$out" "packages"; }
test_from_runs_tail()        { local out; out=$(./install.sh --from=8 --dry-run); assert_not_contains "$out" "repos"; }
test_system_needs_optin()    { local out; out=$(./install.sh --only=7 --dry-run); assert_contains "$out" "omitida"; }
test_system_with_optin()     { local out; out=$(./install.sh --only=7 --with-system --dry-run --yes); assert_contains "$out" "system"; }
test_refuses_root()          { assert_status 1 bash -c 'DISTRO_FAKE_UID=0 ./install.sh --only=0'; }
test_bad_phase_errors()      { assert_status 1 ./install.sh --only=99; }
test_summary_has_a_line_per_phase() { local out; out=$(./install.sh --dry-run --yes); assert_eq 10 "$(echo "$out" | grep -cE 'ok|omitida|FALLÓ')"; }
test_failed_phase_exits_1()  { ... una fase stub que devuelve 1; assert_status 1 ... }
```

- [ ] **Step 2: Correr y verificar que fallan**

Run: `./tests/run.sh`
Expected: FAIL — `install.sh: No such file or directory`

- [ ] **Step 3: Implementar el esqueleto y `phase_preflight`**

`preflight` comprueba: no correr como root (lee `${DISTRO_FAKE_UID:-$EUID}`
para ser probable), `VERSION_ID` de `/etc/os-release` igual a `44` — si no,
`log_warn` y `confirm`, no aborto —, red con un `getent hosts` a un host de
Fedora, y al menos 10 GB libres en `$HOME`. Las fases 1-9 quedan como
funciones vacías que devuelven 0; las tareas siguientes las llenan.

- [ ] **Step 4: Correr y verificar que pasan**

Run: `./tests/run.sh`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add install.sh tests/test_install_cli.sh
git commit -m "feat: add install.sh phase runner and preflight"
```

---

### Task 9: `install.sh` — fases 1 y 2 (repos y paquetes)

**Files:**
- Modify: `install.sh`
- Test: `tests/test_install_packages.sh`

**Interfaces:**
- Consumes: `install.sh` de la Tarea 8, `packages/` de la Tarea 6.
- Produces: `phase_repos` y `phase_packages` llenas. `phase_packages` repone
  las **seis** fuentes que `sync.sh` inventaría: dnf, flatpak, snap, npm
  global, pipx, cargo y las extensiones de VSCode. Ambas fases acumulan los
  fallos en el array `FAILED_ITEMS` y lo imprimen al final de la fase sin
  abortarla.

- [ ] **Step 1: Escribir las pruebas que fallan**

Con `DISTRO_PRIV_CMD` apuntando a un stub que registra sus argumentos en un
archivo, y un stub de `dnf` que falla a propósito para `copr enable
retirado/muerto` y para el paquete `paquete-fantasma`.

```bash
test_coprs_enabled_before_pkgs(){ ... assert que la línea 'copr enable' aparece antes que 'install' en el log del stub }
test_all_14_coprs_attempted()   { assert_eq 14 "$(grep -c 'copr enable' $log)"; }
test_repo_files_copied()        { assert_contains "$(cat $log)" "rpmfusion-free.repo"; }
test_flatpak_installed()        { assert_contains "$(cat $log)" "md.obsidian.Obsidian"; }
test_snap_classic_flag()        { assert_contains "$(cat $log)" "--classic"; }
test_npm_global_installed()     { assert_contains "$(cat $log)" "firebase-tools"; }
test_pipx_installed()           { assert_contains "$(cat $log)" "pywal"; }
test_cargo_installed()          { assert_contains "$(cat $log)" "wayland-pipewire-idle-inhibit"; }
test_vscode_ext_installed()     { assert_contains "$(cat $log)" "--install-extension"; }
test_empty_list_is_skipped()    { ... cargo.txt vacío; assert_not_contains "$(cat $log)" "cargo install"; }

# Review Focus 4
test_dead_copr_does_not_abort() { assert_status 0 ./install.sh --only=1 --yes; }
test_dead_copr_is_reported()    { local out; out=$(./install.sh --only=1 --yes); assert_contains "$out" "retirado/muerto"; }
test_missing_pkg_continues()    { local out; out=$(./install.sh --only=2 --yes); assert_contains "$out" "paquete-fantasma"; assert_contains "$out" "instalados"; }
```

- [ ] **Step 2: Correr y verificar que fallan**

Run: `./tests/run.sh`
Expected: FAIL — el log del stub queda vacío

- [ ] **Step 3: Implementar `phase_repos` y `phase_packages`**

`phase_repos` itera `copr.txt` con un `copr enable -y` por línea, luego copia
`packages/repos/*.repo` con `run_priv install -m644`. `phase_packages` hace
un primer `dnf install -y` con la lista entera; si falla, reintenta paquete a
paquete para aislar los que no existen y los acumula en `FAILED_ITEMS`.
`snap.txt` lleva una marca de `classic` por línea que se traduce en el flag.

Las cuatro fuentes menores (`npm-global.txt`, `pipx.txt`, `cargo.txt`,
`vscode-extensions.txt`) se reponen en un bucle común: una lista vacía o una
herramienta ausente se omiten con `log_warn`, nunca abortan. `npm` y `cargo`
corren sin privilegios (instalan en `$HOME`); `code` se invoca una vez por
extensión con `--install-extension`.

- [ ] **Step 4: Correr y verificar que pasan**

Run: `./tests/run.sh`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add install.sh tests/test_install_packages.sh
git commit -m "feat: add install.sh repo and package phases with failure tolerance"
```

---

### Task 10: `install.sh` — fases 3 y 4 (home y assets)

**Files:**
- Modify: `install.sh`
- Test: `tests/test_install_home.sh`

**Interfaces:**
- Consumes: `install.sh` de la Tarea 9, `backup_file` de la Tarea 2,
  `home/` y `assets/` del repo.
- Produces: `phase_home` y `phase_assets` llenas. `phase_home` imprime la
  ruta del directorio de respaldo que creó, con el formato
  `~/.distro-backup/YYYY-MM-DD-HHMMSS/`.

- [ ] **Step 1: Escribir las pruebas que fallan**

```bash
test_deploys_caelestia()      { assert_file_exists "$fakehome/.config/caelestia/shell.json"; }
test_deploys_clone_start_sh() { assert_file_exists "$fakehome/.config/quickshell-caelestia-start.sh"; }
test_backs_up_before_overwrite(){ ... pre-crea .config/hypr/hyprland.conf con "viejo"; tras instalar, assert_contains "$(cat $bk/.config/hypr/hyprland.conf)" "viejo"; }
test_backup_dir_reported()    { assert_contains "$out" ".distro-backup/"; }
test_no_backup_if_absent()    { ... fake home vacío; assert_file_missing "$fakehome/.distro-backup"; }
test_sets_hooks_path()        { assert_eq ".githooks" "$(git -C $repo config core.hooksPath)"; }
test_fonts_downloaded()       { ... stub de curl que escribe un archivo; assert_file_exists "$fakehome/.local/share/fonts/JetBrainsMono/x.ttf"; }
test_fc_cache_called()        { assert_contains "$(cat $log)" "fc-cache"; }
test_dry_run_touches_nothing(){ assert_file_missing "$fakehome/.config/caelestia"; }
```

- [ ] **Step 2: Correr y verificar que fallan**

Run: `./tests/run.sh`
Expected: FAIL

- [ ] **Step 3: Implementar `phase_home` y `phase_assets`**

`phase_home` recorre `home/` con `find -type f`, y por cada archivo llama a
`backup_file` antes de `install -D`. El directorio de respaldo se calcula una
sola vez por corrida. `phase_assets` recorre los TSV con
`while IFS=$'\t' read -r`, descarga con `curl -fL`, descomprime y termina con
`fc-cache -f`.

- [ ] **Step 4: Correr y verificar que pasan**

Run: `./tests/run.sh`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add install.sh tests/test_install_home.sh
git commit -m "feat: add install.sh home deploy with backup, and asset phase"
```

---

### Task 11: `install.sh` — fases 5 y 6 (sources y wallpaper-app)

**Files:**
- Modify: `install.sh`
- Test: `tests/test_install_sources.sh`

**Interfaces:**
- Consumes: `install.sh` de la Tarea 10, `sources/upstream.tsv`,
  `apps/wallpaper-app/`.
- Produces: `phase_sources` y `phase_wallpaper_app` llenas. `phase_sources`
  deposita `start.sh` dentro del clon de caelestia **después** del checkout,
  y por cada fallo imprime el comando exacto para reintentarlo a mano.

- [ ] **Step 1: Escribir las pruebas que fallan**

Con stubs de `git`, `make` y `cmake` que registran argumentos.

```bash
test_clones_all_8()            { assert_eq 8 "$(grep -c 'clone' $log)"; }
test_checks_out_pinned_commit(){ assert_contains "$(cat $log)" "checkout fbb3d1be07"; }
test_start_sh_after_checkout() { ... assert que start.sh existe en el destino Y que su copia ocurre después del checkout en el log }
test_build_cmd_run()           { assert_contains "$(cat $log)" "cmake"; }
test_failed_clone_reported()   { local out; out=$(...stub git que falla en ms912x...); assert_contains "$out" "ms912x"; assert_contains "$out" "git clone"; }
test_failed_clone_no_abort()   { assert_status 0 ./install.sh --only=5 --yes; }
test_existing_clone_skipped()  { ... destino ya clonado; assert_not_contains "$(cat $log)" "clone"; y sí contiene "fetch" }
test_app_copied_to_proyectos() { assert_file_exists "$fakehome/proyectos/wallpaper-app/wallpaper_app/__init__.py"; }
test_app_installer_run()       { assert_contains "$(cat $log)" "proyectos/wallpaper-app/install.sh"; }
test_warns_about_wallpapers()  { local out; out=$(./install.sh --only=6 --yes); assert_contains "$out" "biblioteca de fondos"; }
```

- [ ] **Step 2: Correr y verificar que fallan**

Run: `./tests/run.sh`
Expected: FAIL

- [ ] **Step 3: Implementar `phase_sources` y `phase_wallpaper_app`**

Si el destino ya es un clon, `git fetch` + `checkout` en vez de `clone`, para
que la fase sea idempotente. Cada build corre en un subshell con `cd` al
destino, para que un fallo no arrastre el directorio de trabajo.

- [ ] **Step 4: Correr y verificar que pasan**

Run: `./tests/run.sh`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add install.sh tests/test_install_sources.sh
git commit -m "feat: add install.sh upstream sources and wallpaper-app phases"
```

---

### Task 12: `install.sh` — fases 7, 8 y 9 (system, services, post)

**Files:**
- Modify: `install.sh`
- Create: `assets/systemd-user/distro-sync.service`,
  `assets/systemd-user/distro-sync.timer`
- Test: `tests/test_install_system.sh`

**Interfaces:**
- Consumes: `install.sh` de la Tarea 11, `system/` de la Tarea 7.
- Produces: `phase_system`, `phase_services`, `phase_post` llenas.
  `distro-sync.timer` corre semanalmente con `Persistent=true` e invoca
  `sync.sh` sin commitear.

- [ ] **Step 1: Escribir las pruebas que fallan**

```bash
test_grub_never_applied()      { local out; out=$(./install.sh --only=7 --with-system --yes); assert_not_contains "$(cat $log)" "/etc/default/grub"; }
test_grub_prints_instructions(){ assert_contains "$out" "__LUKS_UUID__"; }
test_shows_diff_before_apply() { assert_contains "$(cat $log)" "diff"; }
test_declined_file_not_applied(){ ... DISTRO_ASSUME_YES ausente y respuesta 'n'; assert_not_contains "$(cat $log)" "dnf.conf"; }
test_applies_bluetooth_conf()  { assert_contains "$(cat $log)" "bluetooth/main.conf"; }
test_enables_user_timer()      { assert_contains "$(cat $log)" "--user enable distro-sync.timer"; }
test_enables_system_units()    { assert_contains "$(cat $log)" "enable auto-cpufreq.service"; }
test_timer_is_weekly()         { assert_contains "$(cat assets/systemd-user/distro-sync.timer)" "OnCalendar=weekly"; }
test_timer_does_not_commit()   { assert_not_contains "$(cat assets/systemd-user/distro-sync.service)" "git commit"; }
test_timer_not_in_home_tree()  { assert_file_missing "home/.config/systemd/user/distro-sync.timer"; }
test_post_updates_caches()     { local l; l=$(cat $log); assert_contains "$l" "fc-cache"; assert_contains "$l" "update-desktop-database"; }
test_post_reminds_relogin()    { assert_contains "$out" "relogin"; }
```

- [ ] **Step 2: Correr y verificar que fallan**

Run: `./tests/run.sh`
Expected: FAIL

- [ ] **Step 3: Implementar las tres fases y las unidades del timer**

`phase_system` recorre `system/etc`, salta cualquier archivo que acabe en
`.template`, muestra `diff -u` contra el archivo real y pide `confirm` uno
por uno. Al final imprime el contenido de `grub.template` con las
instrucciones para editar los UUID. `phase_post` nunca falla: cada comando de
caché va con `|| log_warn`.

- [ ] **Step 4: Correr y verificar que pasan**

Run: `./tests/run.sh`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add install.sh assets/systemd-user tests/test_install_system.sh
git commit -m "feat: add install.sh system, services and post phases with sync timer"
```

---

### Task 13: Captura inicial real y verificación de tamaño

**Files:**
- Create: todo el contenido real de `home/`, `apps/`, `packages/`,
  `system/`, `sources/`

**Interfaces:**
- Consumes: `sync.sh` completo (Tareas 5-7).

- [ ] **Step 1: Correr `sync.sh` en seco contra el sistema real**

```bash
./sync.sh --dry-run 2>&1 | tee /tmp/sync-dryrun.log
```
Revisar la lista a ojo: nada de `.config/Claude`, nada de `build/`, nada de
`hosts.yml`.

- [ ] **Step 2: Correr `sync.sh` de verdad**

```bash
./sync.sh
```
Expected: termina con código 0 y el escaneo de secretos limpio.

- [ ] **Step 3: Verificar los conteos del diseño §11**

```bash
find home/.config/caelestia -type f | wc -l      # esperado: 10
find apps/wallpaper-app -type f | wc -l          # esperado: 18
du -sh --exclude=.git .                          # esperado: < 50 MB
grep -c '' packages/copr.txt                     # esperado: 14
grep -cv '^#' sources/upstream.tsv               # esperado: 8
```
Si el tamaño supera 50 MB, encontrar al culpable con
`du -sh home/* apps/* | sort -rh | head` y añadir el patrón a `DENY` antes de
seguir. No commitear por encima del límite.

- [ ] **Step 4: Correr la tanda completa de pruebas**

Run: `./tests/run.sh && bash -n sync.sh install.sh lib/*.sh`
Expected: PASS, sin errores de sintaxis.

- [ ] **Step 5: Commit y push**

```bash
git add -A
git commit -m "feat: initial capture of Fedora 44 + Hyprland configuration"
git push -u origin main
```
El hook de pre-commit debe pasar. Si bloquea, **no** usar `--no-verify`:
arreglar `DENY`, volver a correr `sync.sh` y repetir.

---

### Task 14: Documentación de restauración

**Files:**
- Create: `docs/RESTORE.md`, `docs/MANUAL.md`
- Modify: `README.md`

**Interfaces:**
- Consumes: el repo completo.

- [ ] **Step 1: Escribir `docs/RESTORE.md`**

El runbook en orden, desde una ISO de Fedora 44 Workstation hasta la sesión
de Hyprland funcionando. Debe cubrir, en este orden: instalar Fedora con
cifrado LUKS; primer arranque y `dnf update`; clonar el repo; `./install.sh`;
qué hacer en la fase 7 con `grub.template` (editar el UUID nuevo a mano y
`grub2-mkconfig`); reponer la biblioteca de fondos; relogin eligiendo la
sesión de Hyprland en GDM. Cada paso con el comando literal.

- [ ] **Step 2: Escribir `docs/MANUAL.md`**

Lo que no se automatiza, con el motivo de cada uno: UUID de LUKS y GRUB;
ajustes de BIOS/UEFI; `gh auth login`; login de Claude Code; claves SSH y GPG
(desde backup cifrado propio, fuera de este repo); logins de Steam, Spotify y
Discord; la biblioteca de fondos (1,1 GB en `Imágenes/wallpapers` más el
contenido de Steam Workshop); modelos de Ollama; `envycontrol` (modo híbrido
se fija tras instalar); la base `JaKooLit/Fedora-Hyprland` como referencia
histórica.

- [ ] **Step 3: Completar `README.md`**

El restore en tres comandos, el aviso de que es específico de una máquina, un
enlace a los tres documentos de `docs/`, y cómo correr `./sync.sh` y
`./tests/run.sh`.

- [ ] **Step 4: Verificar que los comandos documentados existen**

```bash
grep -oE '\./(install|sync|tests/run)\.sh[^ ]*' docs/*.md README.md | sort -u
./install.sh --help
```
Expected: toda bandera citada en la documentación aparece en `--help`.

- [ ] **Step 5: Commit y push**

```bash
git add README.md docs
git commit -m "docs: add restore runbook and manual-steps inventory"
git push
```
