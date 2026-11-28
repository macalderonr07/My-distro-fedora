# wallpaper-app

Gestor de fondos animados (Wallpaper Engine vía `linux-wallpaperengine`)
integrado con la shell **Caelestia** en **Hyprland**.

## Entorno

- Fedora 44, Hyprland (formato de config nuevo: `windowrule = ..., match:class ...`).
- Shell Caelestia = Quickshell compilado a mano en `~/quickshell`, instalado en `/usr/local/bin`.
- `caelestia-cli` clonada en `~/caelestia-cli` (leer ahí antes de asumir cómo funciona un subcomando).
- Shell de terminal: **fish**. En fish, `ls` está aliaseado a `eza --icons`, que falla al
  pasarle una ruta: usar `command ls` o `eza --icons=auto` en los ejemplos.
- GPU NVIDIA (variables `env = LIBVA_DRIVER_NAME,nvidia` etc. en `hyprland.conf`).

## Estructura

```
wallpaper_app/
  __main__.py   subcomandos: gui | restore | daemon | colors | monitors
  state.py      rutas, last_state.json, config.json (+ valores por defecto)
  hypr.py       IPC directa con Hyprland por socket (con fallback a hyprctl)
  engine.py     procesos linux-wallpaperengine: lanzar/parar/SIGSTOP/SIGCONT
  colors.py     sincroniza la paleta de Caelestia + pywal, con verificación
  daemon.py     ahorro de recursos + arreglo de ventanas en hotplug
  geometry.py   área de la unión de rectángulos (¿está tapado el monitor?)
  monitors.py   recoloca ventanas flotantes descolocadas
  restore.py    restaura fondo + paleta al arrancar la sesión
  power.py      ¿estamos con batería? (sysfs, sin dbus)
  gui.py        interfaz PyQt6
  log.py        log a stdout + ~/.cache/wallpaper-app/<modulo>.log
```

`install.sh` escribe lanzadores de 6 líneas en `~/.local/bin` que apuntan aquí,
y además un `.desktop` en `~/.local/share/applications/` para que la GUI
aparezca en el buscador/launcher del sistema (wofi/rofi/overview...).
**No mover el proyecto sin volver a ejecutarlo** (la ruta va incrustada en
ambos).

`gui.py` vigila `WORKSHOP_DIR` con `QFileSystemWatcher` (debounce de 1.5 s,
porque Steam escribe la carpeta nueva en varios pasos) para recargar la
lista sola cuando se descarga un wallpaper nuevo, sin reiniciar la app.
Filtros de clasificación por defecto: **Everyone** y **Questionable** (+12)
activados, **Mature (+18)** desactivado.

## Ganchos fuera del repo

`~/.config/hypr/hyprland.conf`:

```
exec-once = ~/.local/bin/wallpaper-restore.py
exec-once = ~/.local/bin/wallpaper-daemon.py
bind = $mainMod SHIFT, W, exec, python3 ~/.local/bin/wallpaper-app.py
bind = $mainMod SHIFT, R, exec, ~/.local/bin/hypr-monitor-fix.py
bind = $mainMod SHIFT, C, exec, ~/.local/bin/wallpaper_colors.py --force-restart
monitor = eDP-1, preferred, 0x0, 1
monitor = , preferred, auto-right, 1
workspace = 1..5, monitor:eDP-1     # el externo coge el 6, vacío
```

Estado: `~/.config/wallpaper-app/last_state.json` (lo escribe la GUI, lo lee `restore`).
Config opcional: `~/.config/wallpaper-app/config.json` (ver `config.example.json`).

## Convenciones

- **Solo stdlib**, salvo PyQt6 en `gui.py`. Nada de `requests`, `psutil`, `dbus`.
- Hablar con Hyprland por **socket** (`hypr.query` / `hypr.dispatch`), no invocando
  `hyprctl`: el daemon consulta estado en cada evento de ventana y cada `hyprctl`
  es un fork+exec.
- Las previews van a `~/.local/share/wallpaper-app/previews/`, **nunca a `/tmp`**
  (ver bugs abajo).
- Todo lo que corre desatendido escribe log con `log.make_logger(...)`.
- Comentar el *porqué* de los workarounds, no el *qué* del código.

## Bugs de terceros que este código esquiva (NO quitar los workarounds)

### 1. `caelestia-cli` — el lock de `apply_colours()` está roto

En `caelestia/utils/theme.py`:

```python
with open(lock_file, "w") as lock_fd:
    try:
        fcntl.flock(..., LOCK_EX | LOCK_NB)
    except BlockingIOError:
        return                 # se sale sin aplicar y sin avisar
    ...
finally:
    lock_file.unlink()         # borra el lock AJENO también en ese return
```

Si dos `caelestia wallpaper -f` se solapan (los lanza esta app **y** la propia
shell desde `Wallpapers.qml`), uno no aplica nada. Síntoma: cambias de fondo
varias veces seguidas y la paleta deja de seguirlo.

Workaround en `colors.apply_and_verify()`: se calcula la paleta esperada con
`caelestia wallpaper -p`, se aplica, se **verifica** contra
`~/.local/state/caelestia/scheme.json`, y se reintenta 3 veces; como último
recurso se reinicia la shell. También borra `theme.lock` si quedó huérfano.

### 2. Previews en `/tmp`

Caelestia guarda la ruta del fondo en `~/.local/state/caelestia/wallpaper/path.txt`
y la relee al arrancar. Con previews en `/tmp` el esquema dinámico se rompía en
cada reinicio, y además la versión antigua de la app borraba con `glob` todas las
`/tmp/caelestia_preview_*.png` incluida la que acababa de registrar.

### 3. `forcerendererreload`

`hyprctl dispatch forcerendererreload` reinicia el renderer y con él las capas
layer-shell de Quickshell → la barra de Caelestia deja de seguir los colores.
**No usarlo.** Las ventanas tiladas ya las recoloca Hyprland al cambiar de monitor.

### 4. Sin reglas `monitor =` / `workspace =`

Al conectar un monitor en caliente, Hyprland le da el primer workspace libre —
normalmente uno que ya tenía ventanas — y esas ventanas saltan a otra resolución
conservando geometría. Por eso los workspaces 1-5 están clavados a `eDP-1`.

### 5. Sospecha abierta (sin confirmar)

`Colours.qml` de la shell lee `scheme.json` con un `FileView { watchChanges: true }`.
Si algún día `scheme.json` **sí** se actualiza (mirar `stat -c %y`) pero la barra
no cambia, y en `~/.cache/wallpaper-app/colors.log` **no** hay líneas de
"no aplico la paleta", entonces el problema es ese watcher perdiendo el inotify
tras los reemplazos atómicos, no el lock. Solución distinta.

## Ahorro de recursos (lo que hace `daemon.py`)

`linux-wallpaperengine` renderiza a 60 FPS aunque no se vea nada. El daemon:

1. Escucha el `.socket2.sock` de Hyprland bloqueado en `select()` (0 % en reposo).
2. Calcula, por monitor, qué fracción está tapada por ventanas visibles
   (`geometry.union_area`, exacto). Si supera `coverageThreshold` o hay algo a
   pantalla completa → `SIGSTOP` al proceso **de ese monitor**; al destaparse,
   `SIGCONT`.
3. Al pasar a batería relanza con `batteryFps` (0 = pausar del todo).
4. En hotplug de monitor, llama a `monitors.fix_once()`.

Siempre reanuda todo al salir (`atexit` + handlers de señal): dejar procesos en
`SIGSTOP` congelaría el fondo hasta reiniciar sesión.

## Probar

```fish
cd ~/proyectos/wallpaper-app
python3 -m wallpaper_app colors          # reaplica la paleta del fondo actual
python3 -m wallpaper_app monitors        # recoloca ventanas, una vez
python3 -m wallpaper_app daemon          # en primer plano, para ver el log
python3 -m wallpaper_app gui

tail -f ~/.cache/wallpaper-app/daemon.log
```

Comprobar que el ahorro funciona: abrir una ventana a pantalla completa y mirar
`ps -o stat= -C linux-wallpaperengine` → debe aparecer `T` (parado).
