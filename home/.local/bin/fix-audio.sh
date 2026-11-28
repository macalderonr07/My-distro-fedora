#!/usr/bin/env bash
set -euo pipefail

systemctl --user restart wireplumber.service pipewire.service pipewire-pulse.service

sleep 1

if systemctl --user is-active --quiet pipewire.service pipewire-pulse.service wireplumber.service; then
    notify-send -i multimedia-volume-control "Audio" "Reiniciado: PipeWire, PipeWire-Pulse y WirePlumber."
else
    notify-send -u critical -i multimedia-volume-control "Audio" "Algo fallo al reiniciar el audio. Revisa: journalctl --user -u pipewire -u wireplumber"
fi
