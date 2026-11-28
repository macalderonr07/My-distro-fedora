-- Overrides de variables de Caelestia.
-- Se cargan antes de los módulos de ~/.config/hypr/hyprland.lua.
return {
    -- El tema "sweet-cursors" que asume Caelestia no está instalado.
    cursorTheme = "default",
    cursorSize  = 24,

    -- Codium no está instalado; VS Code (code) sí.
    editor = "code",

    -- El nuevo valor por defecto es pwvucontrol, que no está instalado.
    audioSettings = "pavucontrol",

    -- Se conserva el límite de volumen original (150 %).
    volumeMax  = 150,
    volumeStep = 10,
}
