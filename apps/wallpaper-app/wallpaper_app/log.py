"""Log minimo a stdout + fichero, sin dependencias."""

import os
import time

from .state import CACHE_DIR


def make_logger(name):
    path = os.path.join(CACHE_DIR, name + ".log")

    def log(*parts):
        msg = "[{}] {}".format(
            time.strftime("%Y-%m-%d %H:%M:%S"), " ".join(str(p) for p in parts)
        )
        print(msg, flush=True)
        try:
            os.makedirs(CACHE_DIR, exist_ok=True)
            # Rotacion tonta: si pasa de 512 KB, empezamos de cero.
            if os.path.exists(path) and os.path.getsize(path) > 512 * 1024:
                os.replace(path, path + ".old")
            with open(path, "a") as f:
                f.write(msg + "\n")
        except OSError:
            pass

    return log
