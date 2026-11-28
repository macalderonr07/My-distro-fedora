-- Configuración propia del usuario, cargada al final de
-- ~/.config/hypr/hyprland.lua (después de los módulos de Caelestia).
--
-- Migrado desde el antiguo ~/.config/hypr/hyprland.conf (ya no soportado
-- por Hyprland >= 0.57). Los atajos que chocaban con funciones nativas de
-- Caelestia se reubicaron en teclas libres; ver comentarios.

local home = os.getenv("HOME")


--------------------
---- MONITORES -----
--------------------

-- Si existe ~/.config/caelestia/monitors.lua (lo genera
-- ~/.local/bin/monitor-menu.sh), se usa esa configuración.
local monitors_ok, monitors = pcall(require, "monitors")
if monitors_ok and type(monitors) == "table" and #monitors > 0 then
    for _, mon in ipairs(monitors) do
        hl.monitor(mon)
    end
else
    -- Fallback: portátil anclado en 0x0 y externos a la derecha.
    hl.monitor({
        output   = "eDP-1",
        mode     = "preferred",
        position = "0x0",
        scale    = 1,
    })

    hl.monitor({
        output   = "",
        mode     = "preferred",
        position = "auto-right",
        scale    = 1,
    })
end


----------------------
---- WORKSPACES ------
----------------------

-- Los workspaces 1-5 viven siempre en el portátil. Al conectar el externo,
-- Hyprland usa el 6 (vacío) en vez de robarle uno al eDP-1.
hl.workspace_rule({ workspace = "1", monitor = "eDP-1", default = true })
for i = 2, 5 do
    hl.workspace_rule({ workspace = tostring(i), monitor = "eDP-1" })
end


-------------------
---- XWAYLAND -----
-------------------

hl.config({
    xwayland = {
        force_zero_scaling = true,
    },
})


------------------
---- ENTORNO -----
------------------

-- NVIDIA
hl.env("LIBVA_DRIVER_NAME", "nvidia")
hl.env("GBM_BACKEND", "nvidia-drm")
hl.env("__GLX_VENDOR_LIBRARY_NAME", "nvidia")
hl.env("NVD_BACKEND", "direct")

-- Hyprland arranca con un PATH sin ~/.local/bin, y ahí vive el CLI
-- `caelestia` que execs.lua usa para lanzar la shell ("caelestia shell -d").
-- Sin esto la barra no arranca al iniciar sesión.
local path = os.getenv("PATH") or "/usr/local/bin:/usr/bin"
if not string.find(":" .. path .. ":", ":" .. home .. "/.local/bin:", 1, true) then
    hl.env("PATH", home .. "/.local/bin:" .. path)
end

-- Quickshell (compilado en /usr/local) necesita las rutas QML de Qt6.
hl.env("QML_IMPORT_PATH", "/usr/lib64/qt6/qml:/usr/lib/qt6/qml")


----------------------
---- AUTOARRANQUE ----
----------------------

-- Caelestia ya arranca en su execs.lua: keyring, polkit, portapapeles,
-- gammastep, mpris-proxy y la propia shell. Aquí solo lo adicional.
hl.on("hyprland.start", function()
    hl.exec_cmd("dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP")
    hl.exec_cmd("nm-applet --indicator")

    -- Fondo de pantalla y recolocación al cambiar de monitor
    hl.exec_cmd(home .. "/.local/bin/wallpaper-restore.py")
    hl.exec_cmd(home .. "/.local/bin/wallpaper-daemon.py")

    -- Actualización del sistema y salud de audio
    hl.exec_cmd("kitty --title system-update -e " .. home .. "/.local/bin/system-update.sh")
    hl.exec_cmd(home .. "/.local/bin/audio-healthcheck.sh boot")
    hl.exec_cmd(home .. "/.local/bin/audio-lockwatch.sh")

    -- Inhibir suspensión mientras haya audio
    hl.exec_cmd("wayland-pipewire-idle-inhibit")

    -- Portales (si ya están activos vía D-Bus, el intento es inocuo)
    hl.exec_cmd("/usr/libexec/xdg-desktop-portal-hyprland")
    hl.exec_cmd("/usr/libexec/xdg-desktop-portal")
end)


---------------
---- BINDS ----
---------------

-- Alias de terminal (Caelestia usa SUPER + T)
hl.bind("SUPER + RETURN", hl.dsp.exec_cmd("foot"), { description = "Terminal (alias)" })

-- Aether
hl.bind("SUPER + A", hl.dsp.exec_cmd(home .. "/proyectos/aether/scripts/aether-chat"), { description = "Aether chat" })

-- Lanzador fuzzel. Caelestia reserva SUPER + R para el workspace "todo";
-- el lanzador nativo sigue en doble SUPER.
hl.bind("SUPER + Space", hl.dsp.exec_cmd("fuzzel"), { description = "Fuzzel" })

-- Steam (flatpak). Caelestia usa SUPER + S para el workspace especial.
hl.bind("SUPER + G", hl.dsp.exec_cmd("flatpak run com.valvesoftware.Steam"), { description = "Steam" })

-- Salir de Hyprland. Caelestia tiene su menú de sesión en CTRL + ALT + Delete.
hl.bind("SUPER + SHIFT + E", hl.dsp.exec_cmd("hyprctl dispatch exit"), { description = "Salir de Hyprland" })

-- Regenerar la paleta desde el wallpaper. SUPER + SHIFT + C es el
-- selector de color de Caelestia.
hl.bind("SUPER + ALT + C", hl.dsp.exec_cmd(home .. "/.local/bin/wallpaper_colors.py --force-restart"), { description = "Regenerar paleta" })

-- Recolocar ventanas que quedaron mal tras cambiar de monitor
hl.bind("SUPER + SHIFT + R", hl.dsp.exec_cmd(home .. "/.local/bin/hypr-monitor-fix.py"), { description = "Reparar monitores" })

-- Configurar pantallas (resolución, escala, posición, rotación, espejo)
hl.bind("SUPER + ALT + D", hl.dsp.exec_cmd(home .. "/.local/bin/monitor-menu.sh"), { description = "Configurar monitores" })

-- Foco / mover ventana entre monitores.
-- SUPER + CTRL + flechas y SUPER + SHIFT + flechas ya los usa Caelestia
-- (workspaces y mover ventanas), por eso se usan CTRL + ALT.
hl.bind("CTRL + ALT + left", hl.dsp.focus({ monitor = "l" }), { description = "Foco monitor izquierdo" })
hl.bind("CTRL + ALT + right", hl.dsp.focus({ monitor = "r" }), { description = "Foco monitor derecho" })
hl.bind("CTRL + ALT + SHIFT + left", hl.dsp.window.move({ monitor = "l" }), { description = "Mover ventana a monitor izquierdo" })
hl.bind("CTRL + ALT + SHIFT + right", hl.dsp.window.move({ monitor = "r" }), { description = "Mover ventana a monitor derecho" })

-- Mover ventanas a workspaces: lo cubren las variables de Caelestia.
--   SUPER + ALT   + 1..0  -> mover y seguir
--   SUPER + SHIFT + 1..0  -> mover en silencio (kbMoveWinToWsSilent)
-- No se duplican binds aquí.

-- IA / transparencia
hl.bind("CTRL + mouse:273", hl.dsp.exec_cmd(home .. "/.local/bin/claude-selection.sh"), { description = "Enviar selección a Claude" })
hl.bind("SUPER + SHIFT + A", hl.dsp.exec_cmd(home .. "/.local/bin/claude-selection.sh"), { description = "Enviar selección a Claude (teclado)" })
hl.bind("SUPER + CTRL + O", hl.dsp.exec_cmd(home .. "/.local/bin/opacity-cycle.sh"), { description = "Ciclar transparencia" })

-- Menú contextual universal.
-- Se intercepta el clic derecho para abrir SIEMPRE el mismo menú en
-- cualquier app (muchas no traen menú nativo: foot, Electron, etc.).
-- Si se prefiere el menú nativo de una app concreta, basta comentar este
-- bind; a cambio, las apps sin menú propio no mostrarán nada.
hl.bind("mouse:273", hl.dsp.exec_cmd(home .. "/.local/bin/rightclick.sh"), { description = "Menú contextual (clic derecho)" })
hl.bind("MENU", hl.dsp.exec_cmd(home .. "/.local/bin/context-menu.py"), { description = "Menú contextual" })
hl.bind("SUPER + SHIFT + O", hl.dsp.exec_cmd(home .. "/.local/bin/context-menu.py"), { description = "Menú contextual (teclado)" })

-- Wallpaper
hl.bind("SUPER + SHIFT + W", hl.dsp.exec_cmd("python3 " .. home .. "/.local/bin/wallpaper-app.py"), { description = "Selector de wallpaper" })

-- Capturas
-- Print y SUPER + SHIFT + S los gestiona Caelestia (screenshot / freeze).
hl.bind("SHIFT + Print", hl.dsp.exec_cmd("grim - | wl-copy"), { locked = true, description = "Captura completa al portapapeles" })
hl.bind(
    "SUPER + SHIFT + P",
    hl.dsp.exec_cmd(
        [[sh -c 'mkdir -p "$HOME/Imágenes" && f="$HOME/Imágenes/captura_$(date +%Y%m%d_%H%M%S).png" && grim -g "$(slurp)" "$f" && wl-copy < "$f"']]
    ),
    { locked = true, description = "Captura de área a ~/Imágenes" }
)

-- Multimedia: Caelestia ya cubre XF86AudioPlay/Pause/Next/Prev/Stop y volumen.


-----------------------
---- WINDOW RULES ----
-----------------------

-- Agente Aether HUD
hl.window_rule({
    name             = "aether-hud",
    match            = { class = "^(aether-hud)$" },
    float            = true,
    no_initial_focus = true,
    move             = "100%-250 50",
    pin              = true,
})

-- Process Dashboard (barra pequeña, no debe tilearse a pantalla completa)
hl.window_rule({
    name  = "processdash",
    match = { class = "^(net-sourceforge-processdash-Main)$" },
    float = true,
    center = true,
})

-- Spotify de Flatpak al workspace de música (Caelestia ya etiqueta el nativo)
hl.window_rule({
    name      = "spotify-flatpak-music",
    match     = { class = "^(com\\.spotify\\.Client|spotify)$" },
    workspace = "special:music",
})
