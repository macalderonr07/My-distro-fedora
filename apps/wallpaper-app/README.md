# wallpaper-app

Fondos animados de Wallpaper Engine en Hyprland, con la paleta del sistema
(shell Caelestia + pywal) siguiendo al fondo, y sin quemar GPU cuando no se ve.

## Instalar

```fish
git clone <esto> ~/proyectos/wallpaper-app
cd ~/proyectos/wallpaper-app
./install.sh          # deja lanzadores en ~/.local/bin
hyprctl reload
```

## Uso

| Comando | Qué hace |
|---|---|
| `wallpaper-app.py` (`SUPER+SHIFT+W`) | elegir y aplicar fondo |
| `wallpaper_colors.py` (`SUPER+SHIFT+C`) | reaplicar la paleta si se desincroniza |
| `hypr-monitor-fix.py` (`SUPER+SHIFT+R`) | recolocar ventanas descolocadas |
| `wallpaper-restore.py` | restaura fondo + paleta (va en `exec-once`) |
| `wallpaper-daemon.py` | ahorro de recursos + hotplug (va en `exec-once`) |

`install.sh` tambien registra `~/.local/share/applications/wallpaper-app.desktop`,
asi que la GUI aparece como app normal en cualquier buscador/launcher del
sistema (wofi --drun, rofi -show drun, overview, etc.), sin depender del bind
de Hyprland. La lista de fondos se actualiza sola al descargar algo nuevo de
la Workshop (vigila `WORKSHOP_DIR` con `QFileSystemWatcher`); no hace falta
reiniciar la GUI.

Config opcional en `~/.config/wallpaper-app/config.json`, ver `config.example.json`.
Logs en `~/.cache/wallpaper-app/`.

Detalles de arquitectura y de los bugs de terceros que esquiva: `CLAUDE.md`.
