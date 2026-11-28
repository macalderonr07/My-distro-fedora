# Lo que NO se automatiza

Inventario honesto. Cada entrada dice **por qué** no está en el repo, porque
"se me olvidó" y "no puede estar" se arreglan de formas muy distintas.

Este repo es **público**. Nada de lo que hay en esta lista debería terminar
dentro de él.

---

## Secretos y sesiones

Ninguno está en el repo: lo impiden tres capas (el `DENY` de
`lib/manifest.sh`, el `.gitignore` y el hook de pre-commit).

| Qué | Cómo se repone |
|---|---|
| Token de GitHub | `gh auth login` |
| Login de Claude Code | `claude` y seguir el flujo del navegador |
| Claves SSH | Desde tu backup cifrado a `~/.ssh/`, con `chmod 700 ~/.ssh` y `600` en las claves |
| Claves GPG | `gpg --import` desde tu backup cifrado |
| Steam, Spotify, Discord | Login normal en cada app |
| DBeaver / pgAdmin | Las conexiones guardadas llevan contraseñas; desde tu backup |
| `~/.npmrc` | Está en el repo, pero no lleva token (solo el `prefix`). Si añades un `_authToken`, el hook lo va a bloquear — y hace bien |

**Las claves SSH y GPG necesitan su propio backup cifrado, fuera de este
repo.** Si no lo tienes, créalo antes de reinstalar: no se regeneran.

## Arranque y hardware

| Qué | Por qué no está | Cómo se repone |
|---|---|---|
| UUID de LUKS y de root en GRUB | Son de esta instalación; tras reinstalar son otros y copiarlos deja un sistema que no arranca | `system/etc/default/grub.template` + el paso 6 de [RESTORE.md](RESTORE.md) |
| Contraseña de LUKS | Es un secreto, y se fija en el instalador | La eliges al instalar Fedora |
| Ajustes de BIOS/UEFI | No son archivos | Secure Boot desactivado (los módulos NVIDIA y `ms912x` no están firmados) |
| Modo híbrido de NVIDIA | Es estado del driver, no un archivo de config | `sudo envycontrol -s hybrid` y reiniciar |

## Datos personales

Nada de esto es configuración, así que es trabajo de un backup, no de este
repo.

| Qué | Tamaño aproximado |
|---|---|
| `~/Imágenes/wallpapers` | 1,1 GB / 161 imágenes |
| `~/Documentos`, `~/Vídeos`, `~/Música` | — |
| `~/proyectos` (salvo `wallpaper-app`, que sí está) | — |
| Juegos de Steam y prefijos de Proton/Bottles | decenas de GB |
| Modelos de Ollama (`~/.ollama`) | varios GB |
| Perfiles de Firefox (marcadores, historial, sesiones) | 1,4 GB |
| Notas de Obsidian | — |

**La biblioteca de fondos importa más de lo que parece:** mi gestor de fondos
se restaura funcional pero arranca vacío sin ella.

Los fondos animados de **Wallpaper Engine** no son archivos tuyos: viven en el
Steam Workshop. Vuelven al suscribirte de nuevo desde Steam. El estado "qué
fondo estaba puesto" (`~/.config/wallpaper-app/last_state.json`) queda fuera a
propósito: apunta a un id del Workshop que no existe hasta que te suscribas.

## Binarios instalados

| Qué | Por qué no está | Cómo se repone |
|---|---|---|
| `~/.local/bin/agy` (CLI de Antigravity) | Es un ELF de **254 MB**. No es configuración, y metería el repo en 461 MB contra un objetivo de 50 | Reinstalar Antigravity CLI. Su instalador añade la línea del `PATH` que ya está en el `.bashrc` del repo |
| `~/.local/bin/claude` | Es un enlace a `~/.local/share/claude/...`. El enlace sí está en el repo, pero su destino no | Reinstalar Claude Code; el enlace deja de estar colgado |
| `~/.local/bin/jetbrains-toolbox` | Binario instalado | Descargar JetBrains Toolbox |

Tras el restore, `~/.local/bin/agy` y el destino de `claude` no existen. Son
enlaces y rutas colgadas, inofensivas hasta que reinstales esas herramientas.

## Fuentes y temas

Van como manifiesto de descarga (`assets/fonts.tsv`, `assets/themes.tsv`) en
vez de como archivos: solo JetBrainsMono son 446 MB, y en git no se justifican.

**Verifica las URLs la primera vez que restaures.** Se escribieron sin poder
comprobarlas con red: usan el redirector `releases/latest/download` de GitHub
y el nombre del zip de nerd-fonts puede haber cambiado.

Dos entradas están marcadas `manual` porque no tienen descarga directa estable:

- **MaterialSymbols** — desde [fonts.google.com/icons](https://fonts.google.com/icons),
  bajar `MaterialSymbolsOutlined.ttf` y `MaterialSymbolsRounded.ttf` a
  `~/.local/share/fonts/MaterialSymbols/`.
- **Bibata-Modern-Ice** (cursor) — desde las
  [releases de Bibata_Cursor](https://github.com/ful1e5/Bibata_Cursor/releases),
  descomprimir en `~/.icons/`.

Nota sobre lo que había en el sistema: `~/.local/share/fonts/JetBrainsMono` y
`JetBrainsMonoNerd` contenían **los mismos archivos** (223 MB duplicados cada
uno) y `FantasqueSansMonoNerd` estaba vacío. El manifiesto tiene una entrada
por fuente real, no por directorio.

## Configuración que decidí dejar fuera

Estas existen en `~/.config` y **no** están en `HOME_ALLOW`. Si tras el restore
alguna app arranca con su aspecto por defecto, es por esto. Añadir la línea a
`lib/manifest.sh` y correr `./sync.sh` las incorpora.

- `code-flags.conf` y `codium-flags.conf` — banderas de Wayland para los
  Electron. **Esta es la que más probablemente quieras:** sin ella VSCode
  arranca en XWayland.
- `pipewire`, `wireplumber` — configuración de audio. Hay scripts propios de
  diagnóstico de audio en `.local/bin` que sí están.
- `Thunar`, `mpv`, `spicetify`, `htop`, `nvtop`, `dconf`, `xsettingsd`,
  `pavucontrol.ini`.

## Estado de aplicaciones

Fuera a propósito: no es configuración, es historial.

Perfiles de navegador, cookies y sesiones de Electron, cachés de build
(`.config/quickshell/caelestia/build` son 1,5 GB), miniaturas generadas
(`.local/share/wallpaper-app/previews`, 13 MB), y los backups de migración de
Hyprland (`hypr_bak`, `hypr.migration-backup-*`, `*.bak`).

La excepción es `~/.config/caelestia/monitors.lua.bak`, que **sí** está: la
conf de caelestia entra íntegra por requisito explícito.

## Referencia histórica

El punto de partida del rice fue
[JaKooLit/Fedora-Hyprland](https://github.com/JaKooLit/Fedora-Hyprland), que
sigue clonado en `~/Fedora-Hyprland`. No está en el repo ni en
`sources/upstream.tsv`: ya no hace falta para restaurar, porque lo que su
instalador dejó está capturado en `home/`. Queda anotado por si hay que
consultar cómo hacía algo.
