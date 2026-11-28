#!/usr/bin/fish

set WORKSHOP_DIR "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/workshop/content/431960"
set ASSETS_DIR "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/common/wallpaper_engine/assets"
set CACHE_DIR "$HOME/.cache/wallpaper-previews"

mkdir -p $CACHE_DIR

set ROFI_INPUT ""
for dir in $WORKSHOP_DIR/*
    if test -d $dir
        set id (basename $dir)
        set json "$dir/project.json"
        
        set title "$id"
        if test -f $json
            set title_from_json (grep -o '"title"[[:space:]]*:[[:space:]]*"[^"]*' $json | cut -d'"' -f4)
            if test -n "$title_from_json"
                set title "$title_from_json"
            end
        end
        
        set preview ""
        if test -f "$dir/preview.png"
            set preview "$dir/preview.png"
        else if test -f "$dir/preview.jpg"
            set preview "$dir/preview.jpg"
        else if test -f "$dir/preview.gif"
            set preview "$dir/preview.gif"
        end
        
        set ROFI_INPUT "$ROFI_INPUT$title\0icon\x1f$preview\n"
    end
end

set SELECTED_TITLE (echo -e $ROFI_INPUT | rofi -dmenu -i -p "Wallpapers" -show-icons -theme-str 'element-icon { size: 4.5ch; } listview { lines: 6; }')

if test -n "$SELECTED_TITLE"
    for dir in $WORKSHOP_DIR/*
        if test -d $dir
            set json "$dir/project.json"
            set id (basename $dir)
            set title "$id"
            if test -f $json
                set title_from_json (grep -o '"title"[[:space:]]*:[[:space:]]*"[^"]*' $json | cut -d'"' -f4)
                if test -n "$title_from_json"
                    set title "$title_from_json"
                end
            end
            
            if test "$title" = "$SELECTED_TITLE"
                pkill -f linux-wallpaperengine
                linux-wallpaperengine --screen-root eDP-1 --layer background --fps 60 --volume 100 --assets-dir $ASSETS_DIR "$dir" &; disown
                break
            end
        end
    end
end
