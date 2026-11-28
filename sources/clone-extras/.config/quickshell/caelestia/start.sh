#!/bin/bash
export QML_IMPORT_PATH=/usr/lib64/qt6/qml:/usr/lib/qt6/qml
export QML2_IMPORT_PATH=/usr/lib64/qt6/qml:/usr/lib/qt6/qml

killall quickshell 2>/dev/null
quickshell -p /home/p1chul1n0/.config/quickshell/caelestia
