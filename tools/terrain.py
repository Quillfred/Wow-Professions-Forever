"""Walkable ground for gathering loops, from the game's own terrain (per zone, made with the
local helper from the WoW Forever client: walk_guess.png + meta.json in .external/terrain/<map>/,
git-ignored: Blizzard's assets are worked from, never committed).

walk_guess.png: one cell per ~4.17 yards; green walkable, red too steep, blue deep water
(swimmable: it costs half again as much as land), magenta a hole in the terrain (cave,
building opening; open sky round a floating island), black no terrain. Buildings, bridges,
trees and other placed objects aren't in it: those still need reports.

Zone(map).dist(points): walking yards between map points (0-1), inf where there's no way.
Zone(map).bends(a, b): the corners of the walking path a -> b, fewest needed (map 0-1).
"""
import json, math, os

import numpy as np
from PIL import Image
from scipy.sparse import csr_matrix
from scipy.sparse.csgraph import dijkstra

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..", ".external", "terrain")
SNAP_CELLS = 6       # a spot on a steep or wet cell: the nearest walkable cell within this
LIMIT_YARDS = 1500.0  # no leg is longer than this
WALKABLE = (90, 170, 90)
WATER = (40, 90, 200)
SWIM_COST = 1.5     # deep water: you can swim, but slower (and underwater herbs grow there)


def available(map_id):
    d = os.path.join(ROOT, str(map_id))
    return os.path.exists(os.path.join(d, "walk_guess.png")) and os.path.exists(os.path.join(d, "meta.json"))


class Zone:
    def __init__(self, map_id):
        d = os.path.join(ROOT, str(map_id))
        meta = json.load(open(os.path.join(d, "meta.json"), encoding="utf-8"))
        rgb = np.asarray(Image.open(os.path.join(d, "walk_guess.png")).convert("RGB"))
        land = np.all(rgb == WALKABLE, axis=2)  # rows south, columns east
        water = np.all(rgb == WATER, axis=2)
        self.walk = land | water  # where you can be: on foot or swimming
        self.weight = np.where(water, SWIM_COST, 1.0)
        self.rows, self.cols = self.walk.shape
        z, h = meta["zoneRect"], meta["height"]
        self.xTop, self.xBottom, self.yLeft, self.yRight = z["xTop"], z["xBottom"], z["yLeft"], z["yRight"]
        self.oX, self.oY, self.cs = h["origin"]["X"], h["origin"]["Y"], h["yardsPerSample"]
        self._graph()
        self._cache = {}

    # map (0-1) <-> cell
    def cell(self, x, y):
        X = self.xTop - y * (self.xTop - self.xBottom)
        Y = self.yLeft - x * (self.yLeft - self.yRight)
        return int((self.oX - X) / self.cs), int((self.oY - Y) / self.cs)

    def mappos(self, r, c):
        X = self.oX - (r + 0.5) * self.cs
        Y = self.oY - (c + 0.5) * self.cs
        return (self.yLeft - Y) / (self.yLeft - self.yRight), (self.xTop - X) / (self.xTop - self.xBottom)

    def _graph(self):
        R, C, w = self.rows, self.cols, self.walk
        idx = np.arange(R * C).reshape(R, C)
        src, dst, wt = [], [], []
        wgt = self.weight
        for dr, dc, cost in ((0, 1, 1.0), (1, 0, 1.0), (1, 1, math.sqrt(2)), (1, -1, math.sqrt(2))):
            r0, r1 = 0, R - dr
            c0, c1 = max(0, -dc), C - max(0, dc)
            a = idx[r0:r1, c0:c1]
            b = idx[r0 + dr:r1 + dr, c0 + dc:c1 + dc]
            ok = w[r0:r1, c0:c1] & w[r0 + dr:r1 + dr, c0 + dc:c1 + dc]
            if dr and dc:  # a diagonal step mustn't cut a corner of a blocked cell
                ok &= w[r0 + dr:r1 + dr, c0:c1] & w[r0:r1, c0 + dc:c1 + dc]
            step = (wgt[r0:r1, c0:c1] + wgt[r0 + dr:r1 + dr, c0 + dc:c1 + dc]) / 2 * cost * self.cs  # swimming costs more
            src.append(a[ok]); dst.append(b[ok]); wt.append(step[ok])
        s, t, v = np.concatenate(src), np.concatenate(dst), np.concatenate(wt)
        self.g = csr_matrix((np.concatenate([v, v]), (np.concatenate([s, t]), np.concatenate([t, s]))), shape=(R * C, R * C))

    def snap(self, x, y):
        """The walkable cell for a spot (its own, or the nearest within SNAP_CELLS), or None."""
        r, c = self.cell(x, y)
        best = None
        for dr in range(-SNAP_CELLS, SNAP_CELLS + 1):
            for dc in range(-SNAP_CELLS, SNAP_CELLS + 1):
                rr, cc = r + dr, c + dc
                if 0 <= rr < self.rows and 0 <= cc < self.cols and self.walk[rr, cc]:
                    d = dr * dr + dc * dc
                    if best is None or d < best[0]:
                        best = (d, rr * self.cols + cc)
        return best and best[1]

    def dist(self, points):
        """Walking yards between every pair of points (map 0-1): an n x n array, inf = no way."""
        nodes = [self.snap(x, y) for x, y in points]
        n = len(points)
        D = np.full((n, n), np.inf)
        ok = [i for i in range(n) if nodes[i] is not None]
        cols = np.array([nodes[i] for i in ok])
        for k in range(0, len(ok), 32):
            chunk = ok[k:k + 32]
            dd = dijkstra(self.g, indices=[nodes[i] for i in chunk], limit=LIMIT_YARDS)
            for j, i in enumerate(chunk):
                D[i, ok] = dd[j, cols]
        for i in ok:
            D[i, i] = 0.0
        self.nodes = nodes
        return D

    def _sight(self, a, b):
        """Every cell on the straight line a -> b (cells) walkable?"""
        (r0, c0), (r1, c1) = divmod(a, self.cols), divmod(b, self.cols)
        n = max(abs(r1 - r0), abs(c1 - c0), 1)
        for k in range(n + 1):
            r = round(r0 + (r1 - r0) * k / n)
            c = round(c0 + (c1 - c0) * k / n)
            if not self.walk[r, c]:
                return False
        return True

    def bends(self, a, b):
        """Corners of the walking path between snapped cells a and b, fewest needed: [(x, y)]
        map 0-1, not including the ends. None if there's no way."""
        if a == b:
            return []
        _, pred = dijkstra(self.g, indices=a, limit=LIMIT_YARDS, return_predecessors=True)
        if pred[b] < 0:
            return None
        path = [b]
        while path[-1] != a:
            path.append(pred[path[-1]])
        path.reverse()
        # keep a corner only where the straight line from the last kept one is blocked
        out, anchor, i = [], 0, 1
        while i < len(path) - 1:
            if not self._sight(path[anchor], path[i + 1]):
                out.append(path[i])
                anchor = i
            i += 1
        return [self.mappos(*divmod(c, self.cols)) for c in out]
