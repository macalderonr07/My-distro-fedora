# My-distro-fedora — Diseño

**Fecha:** 2026-11-27
**Autor:** Matías Calderón (macalderonr07)
**Repo:** https://github.com/macalderonr07/My-distro-fedora.git
**Estado:** aprobado por Matías el 2026-11-27

---

## 1. Intención y por qué

Un kit de restauración personal para **una sola máquina**: el Fedora 44
Workstation + Hyprland de Matías. El objetivo es que, tras una reinstalación
limpia de Fedora, un clon del repo y un script devuelvan el sistema a su
estado actual sin tener que recordar nada ni rehacer el rice a mano.

No es una distro para distribuir. La palabra "distro" describe la ambición
(el sistema completo, no solo dotfiles), no el formato de entrega.

## 2. Objetivos

1. **Restauración desatendida de lo automatizable.** Repos, paquetes,
   dotfiles, scripts, fuentes, temas y servicios se reponen con un comando.
2. **Inventario honesto de lo no automatizable.** Lo que requiere manos
   (LUKS, BIOS, logins, licencias) queda documentado en un runbook, no
   fingido como automático.
3. **Repo liviano.** Objetivo: < 50 MB. Hoy `.config` pesa 18 GB y
   `.local/share` 34 GB; el repo guarda configuración, no estado ni caché.
4. **Cero secretos versionados.** Garantizado por denylist + hook de
   pre-commit, no por disciplina.
5. **Captura incremental.** `sync.sh` recoge los cambios del rice sin
   re-curar la lista cada vez.
6. **Dos piezas son intocables** (requisito explícito de Matías): la
   configuración completa de caelestia y la aplicación de administración de
   fondos. Van íntegras al repo y ninguna regla de exclusión las poda.

## 3. No objetivos

- No es una ISO ni un medio arrancable.
- No es portable a otra máquina ni a otro usuario (rutas `/home/p1chul1n0`
  y hardware NVIDIA/LUKS asumidos).
- No respalda datos personales: `Documentos`, `Imágenes`, `Vídeos`,
  `proyectos` (salvo `wallpaper-app`, ver §5), juegos de Steam, modelos de
  Ollama. Eso es trabajo de un backup, no de este repo.
- No respalda estado de aplicaciones: perfiles de Firefox, historial,
  sesiones de Electron, cachés de build.
- No gestiona secretos (ni cifrados). Los secretos se reponen a mano; el
  runbook dice cuáles.

## 4. Anti-objetivos

Esto fracasa, aunque técnicamente funcione, si:

- Un token termina en el repo (es público).
- El repo crece a gigabytes y cada `git status` tarda.
- `install.sh` se cae a mitad y deja el sistema en un estado peor que el
  Fedora limpio del que partió.
- `install.sh` copia a ciegas UUIDs de LUKS o argumentos de kernel de otra
  máquina y el sistema no arranca.
- Se pierde la conf de caelestia o la app de fondos por una regla de
  exclusión genérica.
- Hay que leer los scripts para saber qué va a pasar.

## 5. Restricciones (del sistema real, ya verificadas)

| Hecho | Consecuencia de diseño |
|---|---|
| `.config` = 18 GB, `.config/Claude` = 15 GB | Allowlist explícito. Jamás un volcado de `.config`. |
| `.config/quickshell/caelestia/build` = 1,5 GB | Excluir artefactos de build. |
| `.local/share/fonts` = 511 MB (JetBrainsMono ×2 = 446 MB) | Fuentes como manifiesto + descarga, no como blobs. |
| Tokens reales en `.config/gh/hosts.yml`, `.claude.json`, `.config/Claude/buddy-tokens.json`, cookies de Electron | Denylist obligatorio. Repo es público. |
| Root en **LUKS** + btrfs `subvol=root`; `GRUB_CMDLINE_LINUX` contiene el UUID de LUKS | `/etc/default/grub` se guarda como plantilla con el UUID redactado. Nunca se aplica tal cual. |
| NVIDIA híbrido vía `envycontrol` en `/usr/local/bin` (no es un RPM) | Va en "fuentes upstream", no en la lista de paquetes. |
| 8 piezas son clones de git upstream (caelestia shell/app/cli, quickshell, auto-cpufreq, envycontrol, linux-wallpaperengine, ms912x) | Se registran como repo + commit fijado + comando de build, no se copian. |
| Los 4 clones de caelestia/quickshell no tienen modificaciones sobre archivos versionados (`git diff` vacío), solo archivos sin seguimiento | Clonar un commit fijado es seguro, no se pierde trabajo. Commits: shell `fbb3d1be`, app `f6d5250`, cli `9c3b980`, quickshell `2d3b3e9`. |
| Dentro del clon `.config/quickshell/caelestia` hay contenido **propio** sin seguimiento: `start.sh` y los tres enlaces `Caelestia/{Config,Modules,Services}`, que conectan el módulo QML con la conf del usuario | Se versionan aparte en `sources/clone-extras/` (fuera de `home/`, porque `podar_repo` los borraría) y `install.sh` los deposita **después** de clonar. Sin los enlaces, el shell de caelestia arranca roto. |
| El clon `ms912x` tiene **modificaciones propias sobre archivos versionados**: un parche de 10 líneas que adapta el driver a la API DRM del kernel 7.3 (`DRM_FBDEV_TTM_DRIVER_OPS`) | Un `git checkout` del commit fijado lo descartaría y el módulo no compilaría, en silencio. La fase `upstream` guarda `git diff` en `sources/patches/<repo>.patch` y `install.sh` lo aplica tras el checkout. |
| La conf propia de caelestia vive en `.config/caelestia/` (44 KB, sin git): `shell.json`, `monitors.lua`, `hypr-vars.lua`, `hypr-user.lua`, `user-config.fish`, `templates/colors.scss`, `Caelestia/Config/qmldir` y un `shell.json` por monitor (`eDP-1`, `HDMI-A-1`) | Entra completa, vía la capa `FORCE` (§8.1). Incluido `monitors.lua.bak`, aunque la regla general excluya `*.bak`. |
| La app de fondos es un proyecto Python en `~/proyectos/wallpaper-app` (496 KB, 13 módulos, `install.sh` y `config.example.json` propios, **no es repo git**); lo de `.local/bin` son shims de ~355 B que lo invocan | Se vendoriza íntegra en `apps/wallpaper-app/`. Si no, se pierde: no existe copia remota en ninguna parte. |
| `.local/share/wallpaper-app/previews` = 13 MB de miniaturas generadas | Excluido, se regenera al primer uso. |
| `.config/wallpaper-app/last_state.json` apunta a contenido de Steam Workshop (`.var/app/com.valvesoftware.Steam/.../431960/2234611184`) | Excluido: tras reinstalar esa ruta no existe y el estado sería inválido. |
| La biblioteca de fondos (`Imágenes/wallpapers`) son 1,1 GB / 161 imágenes, más fondos de Wallpaper Engine en Steam Workshop | Fuera del repo. Va en `docs/MANUAL.md` como restauración desde backup propio: la app sin fondos arranca pero queda vacía. |
| `.config/matugen` está vacío; el motor de color real es `wallust` (8 plantillas: hyprland, waybar, kitty, ghostty, rofi, swaync, cava, qml) + `.config/wal` | `wallust` y `wal` al allowlist; `matugen` fuera. |
| Sesión gráfica: **GDM** lanza Hyprland vía `uwsm` (`.config/uwsm/env`, `env-hyprland`) | `uwsm` al allowlist; GDM y su `custom.conf` se documentan en el runbook: sin eso no hay sesión que arrancar. |
| `snapd` activo con `dbeaver-ce` (classic) | Cuarta fuente de paquetes, además de dnf, flatpak y los builds upstream. |
| `/etc` realmente modificado (verificado con `rpm -Va`): `dnf.conf`, `bluetooth/main.conf` (`AutoEnable=false`), `sysconfig/livesys`, 4 `.repo` | Confirma que `system/` es corto y acotado. `livesys` es residuo del instalador y se excluye. |
| 14 COPRs + RPMFusion + Chrome + VSCode + Opera + Azure CLI | Los repos se habilitan **antes** de instalar paquetes, o la instalación falla. |
| `dnf repoquery --userinstalled -C` devuelve 524 paquetes (verificado en la Tarea 6; lo que no existe en dnf5 es `dnf history userinstalled`) | Esa es la fuente de `rpm-explicit.txt`, con `rpm -qa` como red de seguridad. |
| 78 paquetes vienen de repos de terceros (COPRs, RPMFusion, code), derivables de `%{from_repo}` descartando los repos base y el de la ISO, que tiene nombre de hash | Se añade `packages/rpm-thirdparty.txt`: es la lista corta y de alta señal que justifica habilitar cada COPR. |
| Ruido acumulado: `hypr_bak`, `hypr.migration-backup-*`, `hyprland.conf.bak{,2,3}`, `pre-update-*` | No entran al repo. Se excluyen en el allowlist. |
| Base del rice: `JaKooLit/Fedora-Hyprland` | Se documenta como punto de partida en el runbook. |

## 6. Enfoques considerados

**A) Copia curada + scripts — ELEGIDO**
El repo contiene copias de los archivos. `sync.sh` va del sistema al repo,
`install.sh` del repo al sistema. Un allowlist explícito decide qué entra.
- *A favor:* no depende de ninguna herramienta extra — corre sobre un Fedora
  recién instalado sin instalar nada primero, que es exactamente el momento
  en que se necesita. El allowlist es la defensa contra los 18 GB y contra
  los archivos que `wallust` reescribe solo. El restore es un script legible
  y depurable a mano.
- *En contra:* hay que acordarse de correr `sync.sh`. Se mitiga con un timer
  de systemd semanal (ver §8.5).

**B) Symlinks con GNU Stow — descartado**
`~/.config/hypr` pasa a ser un enlace al repo; editar en vivo es editar el
repo. Cero deriva y `git status` delata los cambios al instante. Pero hay
que instalar stow antes de poder restaurar, y todo archivo generado dentro
de una carpeta enlazada (colores de wallust, cachés de quickshell) deja el
árbol permanentemente sucio. Con este rice generativo, eso es ruido diario.

**C) chezmoi — descartado**
Resuelve bien plantillas por máquina y secretos. Pero esas dos ventajas no
aplican con una sola máquina y cero secretos versionados, y sigue exigiendo
un `chezmoi add` manual igual que A — se paga una herramienta nueva sin
ganar nada.

**D) Ansible — descartado**
Mucho andamiaje declarativo para un equipo solo. El coste de mantenimiento
supera al de un script bash que el autor lee de un vistazo.

**Decisión:** A, aprobado por Matías el 2026-11-27.

## 7. Estructura del repo

```
My-distro-fedora/
├── README.md                  # qué es, cómo restaurar en 3 comandos
├── install.sh                 # orquestador por fases
├── sync.sh                    # sistema -> repo
├── lib/
│   ├── common.sh              # log/die/confirm/require_cmd/backup_file
│   └── manifest.sh            # allowlist + denylist + force (fuente de verdad)
├── packages/
│   ├── rpm-explicit.txt       # lo que se instala (derivado del historial)
│   ├── rpm-all.txt            # snapshot completo, solo para diff
│   ├── rpm-thirdparty.txt     # 78 paquetes que NO vienen de Fedora
│   ├── flatpak.txt            # 16 apps
│   ├── snap.txt               # core22, snapd, dbeaver-ce (classic)
│   ├── copr.txt               # 14 coprs a habilitar
│   ├── repos/*.repo           # RPMFusion, Chrome, VSCode, Opera, Azure
│   ├── npm-global.txt
│   ├── pipx.txt
│   ├── cargo.txt
│   └── vscode-extensions.txt
├── home/                      # espejo literal de $HOME (solo allowlist)
│   ├── .bashrc .bash_profile .gitconfig .gtkrc-2.0 .npmrc
│   ├── .config/caelestia/           # FORCE: íntegro, sin excepciones
│   ├── .config/quickshell/          # solo lo propio: config.json, qml_color.json,
│   │                                # GlobalStates.qml, start_caelestia.sh,
│   │                                # Caelestia/, modules/, overview/, services/
│   ├── .config/quickshell-caelestia-start.sh   # el start.sh de dentro del clon
│   ├── .config/{hypr,waybar,swaync,rofi,kitty,ghostty,foot,wezterm,
│   │            wlogout,fuzzel,cava,btop,fastfetch,starship.toml,
│   │            wallust,wal,Kvantum,qt5ct,qt6ct,gtk-3.0,gtk-4.0,
│   │            nwg-look,nwg-panel,nwg-displays,waypaper,swappy,
│   │            micro,zed,fish,uwsm,mimeapps.list,user-dirs.dirs,
│   │            systemd/user,autostart}
│   ├── .config/Code/User/{settings.json,keybindings.json,snippets}
│   └── .local/{bin,share/applications,share/icons,share/backgrounds}
├── apps/
│   └── wallpaper-app/         # proyecto Python vendorizado desde ~/proyectos
│                              # (13 módulos + install.sh + config.example.json)
├── system/                    # espejo de /etc — se aplica con revisión
│   └── etc/{dnf/dnf.conf,default/grub.template,modprobe.d/nvidia.conf,
│            bluetooth/main.conf,gdm/custom.conf,
│            systemd/system/{auto-cpufreq.service,ollama.service}}
├── sources/
│   ├── upstream.tsv           # repo \t commit \t destino \t build
│   ├── clone-extras.tsv       # archivos/enlaces propios dentro de un clon
│   ├── clone-extras/          # su contenido, con los enlaces preservados
│   └── patches/*.patch        # modificaciones propias sobre un clon
├── assets/
│   ├── fonts.tsv              # nombre \t origen \t destino
│   ├── themes.tsv             # Flat-Remix-GTK, Bibata-Modern-Ice
│   └── systemd-user/          # unidades que el repo provee (no capturadas)
│       └── distro-sync.{service,timer}
├── docs/
│   ├── specs/2026-11-27-my-distro-fedora-design.md   # este documento
│   ├── RESTORE.md             # runbook ordenado
│   └── MANUAL.md              # lo que NO se automatiza
├── .githooks/pre-commit       # escaneo de secretos
└── .gitignore
```

## 8. Diseño de los componentes

### 8.1 `lib/manifest.sh` — la fuente de verdad

Tres arrays bash, en orden de prioridad creciente. Nada más decide qué se
versiona.

- `HOME_ALLOW`: rutas relativas a `$HOME`, archivos o directorios.
- `DENY`: patrones glob que ganan sobre `HOME_ALLOW`, se evalúan en
  `sync.sh` y en el hook de pre-commit.
- `FORCE`: rutas que ganan sobre `DENY`. Existe por el requisito de que la
  conf de caelestia y la app de fondos entren íntegras, sin que una regla
  genérica (`*.bak`, `*/build/*`) las pode por accidente.

`DENY` cubre, como mínimo:
```
*/node_modules/* */__pycache__/* */.venv/*
*/build/* */build-local/* */target/* */dist/*
*/.git/*
.config/quickshell/caelestia/*
*/Cache*/* */cache/* */logs/* */Crash*/*
.local/share/wallpaper-app/previews/*
.config/wallpaper-app/last_state.json
*hypr_bak* *hypr.migration-backup-* *pre-update-* *.bak *.bak[0-9]
.config/gh/hosts.yml .config/gh/config.yml
.claude.json* .config/Claude/* .config/opencode/*
*/Cookies* */Trust?Tokens* *token* *secret* *credential* *.key *.pem
.ssh/* .gnupg/* .netrc .pki/* .config/pulse/cookie
```

`FORCE` contiene:
```
.config/caelestia/**
.config/quickshell/{config.json,qml_color.json,GlobalStates.qml,
                    start_caelestia.sh,Caelestia/**,modules/**,
                    overview/**,services/**}
```

La única excepción al `FORCE` es el escaneo de secretos (§8.4): ese aborta
siempre, sin importar la capa. Nada entra al repo con un token dentro.

`FORCE` se mantiene corto a propósito. Si crece, es señal de que `DENY` está
mal escrito y hay que arreglar `DENY`, no añadir excepciones.

Regla de oro: el allowlist nombra directorios, el denylist los poda, el
force rescata. Así `.config/quickshell` entra (1,6 MB de config real) sin
arrastrar su `build/` de 1,5 GB, y `.config/caelestia` entra sin perder un
solo archivo.

### 8.2 `sync.sh` — sistema → repo

Fases, todas idempotentes:

1. **Dotfiles.** `rsync` de cada entrada de `HOME_ALLOW` hacia `home/`,
   con `--exclude-from` generado desde `DENY` y `--include-from` desde
   `FORCE` (el include va primero, para que gane).
2. **App de fondos.** `rsync` de `~/proyectos/wallpaper-app` hacia
   `apps/wallpaper-app/`, respetando el `.gitignore` del propio proyecto.
3. **Archivo propio dentro del clon.** Copia
   `.config/quickshell/caelestia/start.sh` a
   `home/.config/quickshell-caelestia-start.sh`.
4. **Paquetes.** Regenera `packages/*.txt`:
   - `rpm-explicit.txt` del historial de dnf (`dnf history userinstalled`
     con fallback a parsear `dnf history list`), restando el grupo base de
     Fedora Workstation para que la lista sea lo que *tú* añadiste.
   - `rpm-all.txt` con `rpm -qa --qf '%{NAME}\n' | sort`.
   - `flatpak.txt`, `snap.txt`, `npm-global.txt`, `pipx.txt`, `cargo.txt`,
     `vscode-extensions.txt`.
   - `copr.txt` y `repos/*.repo` desde `/etc/yum.repos.d/`.
5. **Sistema.** Copia las rutas de `system/` que existan. `/etc/default/grub`
   pasa por un filtro que sustituye el UUID de LUKS y el de root por
   `__LUKS_UUID__` / `__ROOT_UUID__`, y se guarda como `grub.template`.
6. **Upstream.** Para cada repo de `sources/upstream.tsv`, registra el commit
   actual (`git rev-parse HEAD`), para que el restore reproduzca la versión
   que funciona hoy y no un `main` roto. Avisa si el clon tiene cambios
   locales sin commitear (hoy no los tiene, pero podría cambiar).
7. **Escaneo de secretos.** Grep sobre lo que se va a versionar buscando
   `gh[pousr]_`, `sk-ant-`, `AKIA`, `-----BEGIN .*PRIVATE KEY-----`,
   `xox[baprs]-`, `eyJ[A-Za-z0-9_-]{20,}`. Si encuentra algo, **aborta** y
   nombra el archivo.
8. **Reporte.** `git status --short` y un resumen: cuántos archivos, cuánto
   pesa el repo, qué listas cambiaron.

`sync.sh` **no** hace commit ni push. Eso lo decide la persona.

### 8.3 `install.sh` — repo → sistema limpio

Fases numeradas, seleccionables (`./install.sh --only=1,2,3`, `--from=4`,
`--dry-run`). Cada fase es idempotente y aborta la fase, no el script, si
algo falla; al final imprime un resumen de qué fases pasaron.

| # | Fase | Qué hace | sudo |
|---|---|---|---|
| 0 | `preflight` | Verifica Fedora 44 (avisa si no), red, espacio en disco, que no corre como root. Ofrece abortar. | no |
| 1 | `repos` | `dnf copr enable` de `copr.txt`, copia `repos/*.repo`, importa claves RPMFusion. | sí |
| 2 | `packages` | Repone las seis fuentes inventariadas: `dnf install` de `rpm-explicit.txt` (continúa ante paquetes desaparecidos y los lista al final), `flatpak install`, `snap install`, más `npm -g`, `pipx`, `cargo install` y las extensiones de VSCode. | mixto |
| 3 | `home` | Despliega `home/` sobre `$HOME`. Todo archivo que sobreescribe se respalda antes en `~/.distro-backup/<fecha>/`. Configura `core.hooksPath`. | no |
| 4 | `assets` | Descarga fuentes de `fonts.tsv` y temas de `themes.tsv`, `fc-cache -f`. | no |
| 5 | `sources` | Clona cada repo de `upstream.tsv` en su destino, `git checkout <commit>`, corre su build. Al terminar deposita `start.sh` dentro del clon de caelestia. La fase más frágil: cada fallo se reporta con el comando para reintentarlo a mano. | mixto |
| 6 | `wallpaper-app` | Copia `apps/wallpaper-app/` a `~/proyectos/wallpaper-app` y corre su `install.sh` propio (que coloca los shims en `.local/bin`). Avisa de que la biblioteca de fondos se restaura aparte. | no |
| 7 | `system` | **Opt-in explícito** (`--with-system`). Muestra un `diff` de cada archivo de `/etc` antes de tocarlo y pide confirmación uno por uno. `grub.template` **nunca** se aplica: se imprime con instrucciones para editar el UUID a mano. | sí |
| 8 | `services` | `systemctl enable` de las unidades registradas (user y system). | mixto |
| 9 | `post` | `fc-cache`, `gtk-update-icon-cache`, `update-desktop-database`, `xdg-user-dirs-update`, recordatorio de relogin. | no |

### 8.4 Secretos

Tres capas, porque el repo es público:

1. `DENY` en `manifest.sh` — `sync.sh` nunca copia esos archivos.
2. `.gitignore` con los mismos patrones — segunda red si algo se copia a mano.
3. `.githooks/pre-commit` — grep de patrones de token sobre el staged diff;
   bloquea el commit. Se activa con `git config core.hooksPath .githooks`,
   que `install.sh` fase 3 configura.

`docs/MANUAL.md` lista qué secretos hay que reponer a mano tras restaurar:
`gh auth login`, login de Claude Code, claves SSH y GPG (desde su propio
backup cifrado, fuera de este repo), logins de Steam/Spotify/Discord.

### 8.5 Mantener el repo al día

Un timer de systemd user, `assets/systemd-user/distro-sync.timer`, semanal: corre `sync.sh` y
deja el resultado en el log. No hace commit — solo deja el árbol sucio para
que al abrir el repo se vea qué cambió. Se instala con
`./install.sh --only=8` y se puede desactivar.

## 9. Decisiones que tomé yo (corregibles)

1. **El repo sigue público.** La protección es el denylist, no la
   visibilidad. Cambiar a privado es un comando si se prefiere.
2. **Alcance a nivel sistema incluido** (repos, `/etc` selecto, unidades,
   NVIDIA), porque sin eso no es un restore completo.
3. **Fuentes como manifiesto, no como blobs.** 446 MB de JetBrainsMono en
   git no se justifican cuando un `curl` los repone.
4. **Clones upstream fijados por commit, no copiados** — incluidos los de
   caelestia, porque se verificó que están limpios. Lo tuyo que vive dentro
   de ellos (`start.sh`) sí se versiona.
5. **La app de fondos se vendoriza, no se referencia.** No es un repo git y
   no existe en ningún otro sitio; copiarla es la única forma de no perderla.
6. **La biblioteca de fondos queda fuera** (1,1 GB). Documentada como
   restauración manual.
7. **`/etc` es opt-in y con diff interactivo.** Un `/etc` restaurado a ciegas
   es la vía más corta a un sistema que no arranca.
8. **GRUB nunca se aplica automáticamente.** Los UUID de LUKS y root son de
   esta instalación; tras reinstalar son otros.
9. **Los `.bak` y backups de migración no entran** — salvo dentro de
   `.config/caelestia`, que entra íntegro por requisito explícito.
10. **Bash, no Python**, para los scripts del repo. Es lo que está
    garantizado en un Fedora mínimo.

## 10. Lo que queda a criterio de quien implemente

- Formato exacto de `upstream.tsv` y `fonts.tsv` (TSV plano basta).
- Cómo derivar `rpm-explicit.txt` dado que `--userinstalled` devuelve vacío:
  parsear el historial de dnf y restar los grupos base. Puede necesitar
  iteración; `rpm-all.txt` queda como respaldo verificable.
- Verbosidad del logging y si se usa color.
- Granularidad de los mensajes de commit de `sync.sh` (si se añade commit
  opcional más adelante).

## 11. Verificación

El restore no se puede probar en la máquina real sin reinstalar. Plan:

1. `sync.sh --dry-run` y revisar que la lista de archivos sea la esperada,
   que `.config/caelestia` y `apps/wallpaper-app` estén completos, y que el
   repo quede bajo 50 MB.
2. `install.sh --dry-run` completo: imprime cada comando sin ejecutarlo.
3. Prueba real de las fases 1, 2 y 4 en un contenedor Fedora 44 con podman
   (ya instalado). Las fases 3, 7 y 8 no se pueden probar ahí; se validan
   por `--dry-run` y lectura.
4. `bash -n` sobre todos los scripts y `shellcheck` si está disponible.
5. Conteo explícito: `.config/caelestia` tiene 10 archivos hoy y
   `apps/wallpaper-app` 18; `sync.sh` debe reportar esos números.
