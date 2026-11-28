#!/usr/bin/fish

set WORKSHOP_DIR "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/workshop/content/431960"
set ASSETS_DIR "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/common/wallpaper_engine/assets"

set SELECTED (ls $WORKSHOP_DIR | wofi --dmenu -p "Selecciona Wallpaper")

if test -n "$SELECTED"
    pkill -f linux-wallpaperengine
    linux-wallpaperengine --screen-root eDP-1 --layer background --fps 60 --silent --assets-dir $ASSETS_DIR "$WORKSHOP_DIR/$SELECTED" &; disown
end
