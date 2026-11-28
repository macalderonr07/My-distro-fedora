

#!/bin/bash
sleep 2
export WAYLAND_DISPLAY=$(ls -1 /tmp/ | grep wayland | head -n 1)
export QML_IMPORT_PATH=/usr/lib64/qt6/qml:$QML_IMPORT_PATH
quickshell -p ~/.config/quickshell/caelestia
