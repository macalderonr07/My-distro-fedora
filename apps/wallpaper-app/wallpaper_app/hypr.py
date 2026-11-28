"""IPC directa con Hyprland.

Hablamos por el socket en vez de invocar `hyprctl`: cada llamada a hyprctl es
un fork+exec (~5-10 ms y unos MB de RSS efimeros). El daemon consulta el
estado en cada evento de ventana, asi que a lo largo de una sesion son miles
de procesos que nos ahorramos. Si el socket no esta, caemos a hyprctl.
"""

import json
import os
import socket

_SIG = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE")


def _dir():
    if not _SIG:
        return None
    runtime = os.environ.get("XDG_RUNTIME_DIR", "/run/user/{}".format(os.getuid()))
    for base in (os.path.join(runtime, "hypr"), "/tmp/hypr"):
        d = os.path.join(base, _SIG)
        if os.path.isdir(d):
            return d
    return None


def socket_path(name=".socket.sock"):
    d = _dir()
    return os.path.join(d, name) if d else None


def _raw(payload, timeout=2.0):
    path = socket_path()
    if not path or not os.path.exists(path):
        return None
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
            s.settimeout(timeout)
            s.connect(path)
            s.sendall(payload.encode())
            chunks = []
            while True:
                data = s.recv(8192)
                if not data:
                    break
                chunks.append(data)
        return b"".join(chunks).decode(errors="ignore")
    except (OSError, socket.timeout):
        return None


def _hyprctl(args):
    import subprocess

    try:
        res = subprocess.run(
            ["hyprctl", *args], capture_output=True, text=True, check=False
        )
        return res.stdout
    except (OSError, FileNotFoundError):
        return None


def query(what):
    """`monitors`, `clients`, `activewindow`... -> objeto python."""
    out = _raw("j/" + what)
    if out is None:
        out = _hyprctl(["-j", what])
    try:
        return json.loads(out)
    except (ValueError, TypeError):
        return None


def dispatch(*cmds):
    """Uno o varios `dispatch ...` en una sola conexion."""
    cmds = [c for c in cmds if c]
    if not cmds:
        return
    if len(cmds) == 1:
        payload = "dispatch " + cmds[0]
    else:
        payload = "[[BATCH]]" + " ; ".join("dispatch " + c for c in cmds)
    if _raw(payload) is None:
        if len(cmds) == 1:
            _hyprctl(["dispatch", *cmds[0].split(" ", 1)])
        else:
            _hyprctl(["--batch", " ; ".join("dispatch " + c for c in cmds)])


def monitors():
    return query("monitors") or []


def clients():
    return query("clients") or []


def monitor_names(fallback=("eDP-1",)):
    names = [m["name"] for m in monitors()]
    return names or list(fallback)


def events():
    """Generador de eventos del socket2 (`nombre`, `datos`)."""
    path = socket_path(".socket2.sock")
    if not path or not os.path.exists(path):
        return
    sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    sock.connect(path)
    buf = b""
    try:
        while True:
            data = sock.recv(4096)
            if not data:
                return
            buf += data
            while b"\n" in buf:
                line, buf = buf.split(b"\n", 1)
                text = line.decode(errors="ignore")
                name, _, payload = text.partition(">>")
                yield name, payload
    finally:
        sock.close()
