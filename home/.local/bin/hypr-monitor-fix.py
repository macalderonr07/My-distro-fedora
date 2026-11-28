#!/usr/bin/env python3
# Lanzador generado por install.sh -> /home/p1chul1n0/proyectos/wallpaper-app
import os, sys
sys.path.insert(0, "/home/p1chul1n0/proyectos/wallpaper-app")
os.environ["PATH"] = os.path.expanduser("~/.local/bin") + os.pathsep + os.environ.get("PATH", "")
from wallpaper_app.__main__ import main
sys.exit(main(["monitors"] + sys.argv[1:]))
