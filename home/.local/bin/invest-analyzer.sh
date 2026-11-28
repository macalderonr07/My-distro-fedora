#!/bin/bash
# Lanza Invest Analyzer: levanta el servidor si no está corriendo y abre el navegador.

APP_DIR="/home/p1chul1n0/proyectos/invest-analyzer"
URL="http://127.0.0.1:8000"
LOG="/tmp/invest-analyzer.log"

if ! curl -s -o /dev/null --max-time 1 "$URL"; then
  cd "$APP_DIR" || exit 1
  source venv/bin/activate
  setsid uvicorn app.main:app --reload --host 127.0.0.1 --port 8000 > "$LOG" 2>&1 < /dev/null &
  disown

  for i in $(seq 1 20); do
    curl -s -o /dev/null --max-time 1 "$URL" && break
    sleep 0.5
  done
fi

xdg-open "$URL"
