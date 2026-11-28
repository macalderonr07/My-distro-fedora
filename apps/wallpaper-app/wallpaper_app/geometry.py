"""Area de la union de rectangulos, por compresion de coordenadas.

Sirve para saber cuanto de un monitor esta tapado por ventanas. Es exacto y
para el punado de ventanas que hay en un workspace es practicamente gratis.
"""


def clip(rect, bounds):
    x, y, w, h = rect
    bx, by, bw, bh = bounds
    x0 = max(x, bx)
    y0 = max(y, by)
    x1 = min(x + w, bx + bw)
    y1 = min(y + h, by + bh)
    if x1 <= x0 or y1 <= y0:
        return None
    return (x0, y0, x1 - x0, y1 - y0)


def union_area(rects):
    rects = [r for r in rects if r and r[2] > 0 and r[3] > 0]
    if not rects:
        return 0

    xs = sorted({r[0] for r in rects} | {r[0] + r[2] for r in rects})
    total = 0
    for i in range(len(xs) - 1):
        x0, x1 = xs[i], xs[i + 1]
        width = x1 - x0
        if width <= 0:
            continue
        # Intervalos verticales de las bandas que cruzan esta franja
        spans = sorted(
            (r[1], r[1] + r[3]) for r in rects if r[0] <= x0 and r[0] + r[2] >= x1
        )
        covered = 0
        cur_start = cur_end = None
        for start, end in spans:
            if cur_end is None or start > cur_end:
                if cur_end is not None:
                    covered += cur_end - cur_start
                cur_start, cur_end = start, end
            else:
                cur_end = max(cur_end, end)
        if cur_end is not None:
            covered += cur_end - cur_start
        total += width * covered
    return total
