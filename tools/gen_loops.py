#!/usr/bin/env python3
"""Gathering loops: for each set of nodes a route step gathers (a node and the ones that
count the same: Copper Vein + Poor Copper Vein), and each zone, a loop through its densest
spots that takes 8-10 minutes on foot. Node respawns take about that long, so the start
has refilled by the time you're back. -> SkillRoute/NodeLoops.lua

A loop has no fixed start: the addon starts it at the spot nearest you.

How: spots of the set merged within 15 yards (as the map pins), then for the densest
places in the zone (most spots within 250 yards), the most nearby spots whose shortest
loop fits 10 minutes (nearest neighbour + 2-opt). The best of those, by spots per minute,
is the zone's loop; if every spot fits, the zone's whole set is. Then stops that cost more
than twice an average leg to reach are dropped (a lone spot far off the loop). Rare nodes
("when you see them") are never loop stops.

Zone sizes in yards from the game's UiMapAssignment table (wago.tools cache).
Usage: python3 -I tools/gen_loops.py WAGO_CACHE_DIR BUILD [--empty]
"""
import csv, json, math, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from import_nodes import SAME_NODE  # noqa: E402
from gen_data import RARE_NODES  # noqa: E402
try:  # walking routes where a zone's terrain is in .external/terrain (needs numpy, scipy, Pillow)
    import numpy as np
    import terrain
except ImportError:
    terrain = None

RUN = 7.0                 # yards per second on foot
MAX_MINUTES = 10.0        # the loop fits in this
MIN_MINUTES = 8.0         # and takes at least this long when the zone allows (respawns)
MERGE_YARDS = 15          # spots this close are one (as the map pins)
MIN_SPOTS = 6             # fewer: no loop for this zone
DENSITY_YARDS = 250       # "densest places": most spots within this
CENTRES = 16              # how many dense places to try per zone
DETOUR = 2.0              # a stop costing more than this many average legs to reach is dropped

# Walls: terrain a straight leg can't cross (a ridge, a cliff), per zone map, as lines in map
# coordinates (0-100). Loops never use a leg that crosses one. Found in play: add one per report.
def _polyline(*pts):
    return [(pts[i], pts[i + 1]) for i in range(len(pts) - 1)]


WALLS = {
    1411: [((42.0, 51.6), (45.0, 51.6))]  # Durotar: the ridge just north of the Valley of Trials
    # the Valley of Trials' north and east rims (rocks), traced on the in-game map; its south
    # side is open to the road
    + _polyline((39.1, 57.53), (40.16, 56.64), (41.58, 55.83), (42.64, 55.65), (43.82, 55.92),
                (45.24, 56.19), (46.65, 56.28), (47.89, 55.92))
    + _polyline((47.89, 55.92), (47.95, 58.43), (47.77, 61.3), (47.77, 63.81), (47.95, 66.5)),
}
WALL_COST = 1e6  # yards: a leg through a wall is never worth it


def crosses(a, b, walls):
    """Does the leg a-b (yards) cross any wall (yards)?"""
    def side(p, q, r):
        return (q[0] - p[0]) * (r[1] - p[1]) - (q[1] - p[1]) * (r[0] - p[0])
    for c, d in walls:
        if side(a, b, c) * side(a, b, d) < 0 and side(c, d, a) * side(c, d, b) < 0:
            return True
    return False


_walls = []  # the zone being built, in yards (set per zone in main)


# the zone's walking distances when its terrain is known (tools/terrain.py): [point] = row/col
_walk = None  # {"index": {point: i}, "D": matrix}


def cost(a, b):
    if _walk is not None:
        d = _walk["D"][_walk["index"][a], _walk["index"][b]]
        return d if d < float("inf") else WALL_COST + math.dist(a, b)
    d = math.dist(a, b)
    return d + WALL_COST if _walls and crosses(a, b, _walls) else d


def blocked(a, b):
    """No way from a to b: a wall between them, or no walking path."""
    if _walk is not None:
        return not _walk["D"][_walk["index"][a], _walk["index"][b]] < float("inf")
    return bool(_walls) and crosses(a, b, _walls)


def lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def zone_yards(cache, build):
    out = {}
    for r in csv.DictReader(open(os.path.join(cache, f"UiMapAssignment-{build}.csv"), encoding="utf-8")):
        if r["OrderIndex"] == "0" and r["UiMin_0"] == "0" and r["UiMax_0"] == "1" and r["UiMin_1"] == "0" and r["UiMax_1"] == "1":
            w = float(r["Region_4"]) - float(r["Region_1"])  # east-west
            h = float(r["Region_3"]) - float(r["Region_0"])  # north-south
            if w > 0 and h > 0:
                out.setdefault(int(r["UiMapID"]), (w, h))
    return out


def tour(P):
    """Shortest loop through P (indices), nearest neighbour then 2-opt. Returns order, length."""
    n = len(P)
    if n < 3:
        return list(range(n)), sum(cost(P[i], P[(i + 1) % n]) for i in range(n))
    left, t = set(range(1, n)), [0]
    while left:
        last = P[t[-1]]
        j = min(left, key=lambda k: cost(last, P[k]))
        t.append(j)
        left.remove(j)
    improved = True
    while improved:
        improved = False
        for i in range(n - 1):
            a, b = P[t[i]], P[t[i + 1]]
            dab = cost(a, b)
            for k in range(i + 2, n if i > 0 else n - 1):
                c, d = P[t[k]], P[t[(k + 1) % n]]
                if cost(a, c) + cost(b, d) < dab + cost(c, d) - 1e-6:
                    t[i + 1:k + 1] = reversed(t[i + 1:k + 1])
                    improved = True
                    a, b = P[t[i]], P[t[i + 1]]
                    dab = cost(a, b)
    return t, sum(cost(P[t[i]], P[t[(i + 1) % n]]) for i in range(n))


def prune(loop):
    """Drop stops that cost more than DETOUR average legs to reach (prev -> stop -> next,
    against prev -> next), worst first, keeping at least MIN_SPOTS. Returns loop, length."""
    loop = list(loop)
    length = lambda L: sum(cost(L[i], L[(i + 1) % len(L)]) for i in range(len(L)))
    while len(loop) > MIN_SPOTS:
        avg = length(loop) / len(loop)
        det = [cost(loop[i - 1], loop[i]) + cost(loop[i], loop[(i + 1) % len(loop)])
               - cost(loop[i - 1], loop[(i + 1) % len(loop)]) for i in range(len(loop))]
        i = max(range(len(loop)), key=lambda k: det[k])
        if det[i] <= DETOUR * avg:
            break
        loop.pop(i)
    return loop, length(loop)


def best_loop(P):
    budget = MAX_MINUTES * 60 * RUN
    t, L = tour(P)
    if L <= budget:
        return [P[i] for i in t], L
    dens = sorted(range(len(P)), key=lambda c: -sum(1 for q in P if cost(P[c], q) <= DENSITY_YARDS))
    centres, best = [], None
    for c in dens:  # the densest places, not two next to each other
        if all(math.dist(P[c], P[o]) > DENSITY_YARDS for o in centres):
            centres.append(c)
        if len(centres) >= CENTRES:
            break
    for c in centres:
        # nearest first, and only spots you can see from here (no wall between): a wall would
        # make any loop through them "too long" and stop the loop growing on this side
        order = sorted((k for k in range(len(P)) if not blocked(P[c], P[k])), key=lambda k: cost(P[c], P[k]))
        lo, hi, sel = 3, len(order), None
        while lo <= hi:
            mid = (lo + hi) // 2
            sub = [P[k] for k in order[:mid]]
            t, L = tour(sub)
            if L <= budget:
                sel, lo = ([sub[i] for i in t], L), mid + 1
            else:
                hi = mid - 1
        if sel and better(sel, best):
            best = sel
    return best


def better(a, b):
    """Loop a beats loop b: one of MIN_MINUTES or more beats a shorter one (nodes need time to
    come back); then the most spots a minute."""
    if not b:
        return True
    minimum = MIN_MINUTES * 60 * RUN
    if (a[1] >= minimum) != (b[1] >= minimum):
        return a[1] >= minimum
    return len(a[0]) / a[1] > len(b[0]) / b[1]


def main():
    cache, build = sys.argv[1], sys.argv[2]
    dst = os.path.join(HERE, "..", "SkillRoute", "NodeLoops.lua")
    head = ["-- GENERATED by tools/gen_loops.py from tools/node_points.json. Do not edit.",
            "-- Gathering loops: [nodes|that|count|the|same] = { [zone map] = { \"xxxyyy...\" in loop order (map units x 10), spots per minute on foot",
            "--   [, \"bends of leg 1,bends of leg 2,...\" (corners of each leg's walking path, where the zone's terrain is known)] } }",
            "local _, ns = ...", "ns.NodeLoops = {"]
    if "--empty" in sys.argv:
        open(dst, "w", encoding="utf-8").write("\n".join(head + ["}", ""]))
        print("no loops (--empty) -> SkillRoute/NodeLoops.lua")
        return
    pts = json.load(open(os.path.join(HERE, "node_points.json"), encoding="utf-8"))
    reqs = json.load(open(os.path.join(HERE, "node_reqs.json"), encoding="utf-8"))
    yards = zone_yards(cache, build)
    out, nloops, nspots, nbend = head[:], 0, 0, 0
    terrain_cache = {}

    def zone_terrain(m):
        if m not in terrain_cache:
            terrain_cache[m] = terrain.Zone(m) if terrain and terrain.available(m) else None
        return terrain_cache[m]
    for line, names in sorted(pts["lines"].items()):
        # nodes, with alternate models merged (Amber is Copper Vein)
        spots = {}
        for raw in names:
            name = SAME_NODE.get(raw, raw)
            if name in RARE_NODES or reqs.get(raw) is None:
                continue
            for m, packed in pts["points"][raw].items():
                lst = spots.setdefault(name, {}).setdefault(int(m), [])
                for i in range(0, len(packed), 6):
                    lst.append((int(packed[i:i + 3]) / 1000, int(packed[i + 3:i + 6]) / 1000))
        req = {n: reqs.get(n) for n in spots}
        groups = sorted({tuple(sorted(m for m in spots if req[m] == req[n])) for n in spots})
        for g in groups:
            zones = sorted({m for n in g for m in spots[n]})
            entries = []
            for m in zones:
                if m not in yards:
                    continue
                w, h = yards[m]
                global _walls, _walk
                Z = zone_terrain(m)
                _walls = [] if Z else [((x1 / 100 * w, y1 / 100 * h), (x2 / 100 * w, y2 / 100 * h))
                                        for (x1, y1), (x2, y2) in WALLS.get(m, [])]
                _walk = None
                P = []
                for n in g:
                    for x, y in spots[n].get(m, []):
                        p = (x * w, y * h)
                        if all(math.dist(p, q) > MERGE_YARDS for q in P):
                            P.append(p)
                if Z:  # walking distances; spots you can't stand at are left out
                    D = Z.dist([(px / w, py / h) for px, py in P])
                    keep = [i for i in range(len(P)) if Z.nodes[i] is not None]
                    P = [P[i] for i in keep]
                    _walk = {"index": {p: i for i, p in enumerate(P)}, "D": D[np.ix_(keep, keep)], "nodes": [Z.nodes[i] for i in keep]}
                if len(P) < MIN_SPOTS:
                    continue
                found = best_loop(P)
                if not found:  # no loop of these spots fits on foot (spread out, or cut off by terrain)
                    print(f"no loop: {'|'.join(g)} in {m} ({len(P)} spots)")
                    continue
                loop, L = prune(found[0])  # the zone's loop, then its costly detours dropped
                L = sum(cost(loop[i], loop[(i + 1) % len(loop)]) for i in range(len(loop)))  # walking yards
                if any(blocked(loop[i], loop[(i + 1) % len(loop)]) for i in range(len(loop))):
                    print(f"warning: {'|'.join(g)} in {m} still has a leg with no way through")
                pack = lambda pts: "".join(f"{min(999, round(x * 1000)):03d}{min(999, round(y * 1000)):03d}" for x, y in pts)
                packed = pack((px / w, py / h) for px, py in loop)
                spm = len(loop) / (L / RUN / 60)
                if Z:  # the corners of each leg's walking path, for the arrow and the map
                    legs = []
                    for i in range(len(loop)):
                        a, b = _walk["index"][loop[i]], _walk["index"][loop[(i + 1) % len(loop)]]
                        legs.append(pack(Z.bends(_walk["nodes"][a], _walk["nodes"][b]) or []))
                    entries.append(f"[{m}]={{{lua_str(packed)},{spm:.1f},{lua_str(','.join(legs))}}}")
                    nbend += sum(len(x) // 6 for x in legs)
                else:
                    entries.append(f"[{m}]={{{lua_str(packed)},{spm:.1f}}}")
                nloops += 1
                nspots += len(loop)
            if entries:
                out.append(f"  [{lua_str('|'.join(g))}]={{" + ",".join(entries) + "},")
    out += ["}", ""]
    open(dst, "w", encoding="utf-8").write("\n".join(out))
    with_t = [m for m, z in terrain_cache.items() if z]
    print(f"{nloops} loops ({nspots} stops, {nbend} bends) -> SkillRoute/NodeLoops.lua ({os.path.getsize(dst) // 1024} KB);"
          f" walking routes from terrain in {len(with_t)} zone(s): {sorted(with_t)}")


if __name__ == "__main__":
    main()
