# My-distro-fedora

Kit de restauración de mi Fedora 44 Workstation + Hyprland.

> **Esto es de una sola máquina.** Asume `/home/p1chul1n0`, NVIDIA híbrido y
> raíz cifrada con LUKS. No es una distro para instalar en otro equipo: si lo
> corres en tu máquina, vas a pasar un mal rato. Mira
> [docs/specs](docs/specs/) si te interesa el diseño y quieres adaptarlo.

## Restaurar

Desde un Fedora 44 Workstation recién instalado:

```bash
git clone https://github.com/macalderonr07/My-distro-fedora.git ~/My-distro-fedora
cd ~/My-distro-fedora
./install.sh
```

Antes de correrlo de verdad, mira qué va a hacer:

```bash
./install.sh --dry-run
```

`install.sh` va por fases y puedes correrlas sueltas:

```bash
./install.sh --only=1,2        # solo repos y paquetes
./install.sh --from=5          # desde las fuentes upstream en adelante
./install.sh --with-system     # incluye /etc, con diff y confirmación por archivo
```

La fase de `/etc` es opt-in a propósito, y `/etc/default/grub` **nunca** se
aplica solo: los UUID de LUKS cambian al reinstalar. El runbook completo está
en [docs/RESTORE.md](docs/RESTORE.md), y lo que toca hacer a mano en
[docs/MANUAL.md](docs/MANUAL.md).

## Capturar cambios

Cuando toques el rice, vuelca el estado actual al repo:

```bash
./sync.sh
```

No hace commit: deja el árbol sucio para que revises el diff antes de
guardar. Un timer de systemd lo corre semanalmente si instalaste la fase 8.

```bash
./sync.sh --dry-run            # qué copiaría, sin escribir nada
```

## Qué hay dentro

| Ruta | Contenido |
|---|---|
| `lib/manifest.sh` | La única lista que decide qué se versiona: `HOME_ALLOW` < `DENY` < `FORCE`. |
| `home/` | Espejo de `$HOME`, solo lo que el manifiesto permite. |
| `apps/wallpaper-app/` | Mi gestor de fondos (proyecto Python propio, vendorizado). |
| `packages/` | Listas de dnf, flatpak, snap, npm, pipx, cargo, extensiones de VSCode, COPRs y `.repo` de terceros. |
| `sources/upstream.tsv` | Los 8 repos que se clonan con commit fijado (caelestia, quickshell, auto-cpufreq, envycontrol…). |
| `system/` | Los pocos archivos de `/etc` que están realmente modificados. |
| `assets/` | Manifiestos de fuentes y temas, y las unidades del timer de sync. |
| `docs/` | Diseño, plan, runbook de restauración y pasos manuales. |

En números, tal como quedó la captura: **697 archivos, 7,3 MB**. Fuera quedan
los 15 GB de `.config/Claude`, el build de 1,5 GB de caelestia, el ELF de
254 MB de `.local/bin/agy` y los 446 MB de fuentes.

## Documentación

| Documento | Para qué |
|---|---|
| [docs/RESTORE.md](docs/RESTORE.md) | El runbook, paso a paso, desde la ISO hasta la sesión de Hyprland |
| [docs/MANUAL.md](docs/MANUAL.md) | Lo que no se automatiza, y por qué en cada caso |
| [docs/specs/](docs/specs/) | El diseño: objetivos, no objetivos y las decisiones con su motivo |
| [docs/plans/](docs/plans/) | El plan de implementación con el que se construyó |

## Pruebas

```bash
./tests/run.sh
```

306 pruebas en 13 archivos, bash puro y sin dependencias: ni `bats` ni
`shellcheck`, porque el restore tiene que correr sobre un Fedora recién
instalado sin instalar nada antes. Para correr un archivo suelto:
`./tests/run.sh manifest`.

## Lo que este repo NO guarda

Datos personales (`Documentos`, `Imágenes`, `Vídeos`), estado de aplicaciones
(perfiles de Firefox, sesiones de Electron), la biblioteca de fondos (1,1 GB),
modelos de Ollama, juegos de Steam, y **ningún secreto**. El repo es público:
los tokens se reponen a mano siguiendo [docs/MANUAL.md](docs/MANUAL.md).
