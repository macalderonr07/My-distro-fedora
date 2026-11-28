function steam --wraps='flatpak run com.valvesoftware.Steamnm-connection-editor' --description 'alias steam=flatpak run com.valvesoftware.Steamnm-connection-editor'
    flatpak run com.valvesoftware.Steamnm-connection-editor $argv
end
