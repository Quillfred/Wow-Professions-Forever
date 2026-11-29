#!/usr/bin/env python3
"""What each Waylaid Crate accepts, from WoW Forever's own client tables (wago.tools copies),
no website needed: the crate item's spell (ItemXItemEffect -> ItemEffect.SpellID) has a
description listing the bundles ("- $M3 Peacebloom"), where $M<n> is the base points of that
spell's effect n-1 (SpellEffect.EffectBasePointsF). The level is ItemSparse.RequiredLevel;
bundle names become item ids through ItemSparse.

AllTheThings (MIT) lists the crates and the Sealed Crate each becomes.

Usage: python3 -I tools/fetch_crates.py ATT_FOREVER_DIR WAGO_CACHE_DIR BUILD
Writes tools/crates.json: {"crates": {"<crate item>": {"name", "sealed", "level",
"bundles": [[itemID, count, name], ...]}}}
"""
import csv, json, os, re, sys, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
PATH = os.path.join("expansion features", "waylaid crates.lua")
UA = {"User-Agent": "SkillRoute-datagen/1.0"}
SAME_NAME = {"Dark Iron Ore": 11370}  # two items share the name; 11370 is the ore (11099: quest item)
TABLES = ("ItemSparse", "ItemEffect", "ItemXItemEffect", "Spell", "SpellEffect")


def main():
    att, cache, build = sys.argv[1], sys.argv[2], sys.argv[3]
    text = open(os.path.join(att, PATH), encoding="utf-8").read()
    crates = [(int(m.group(1)), m.group(2), int(m.group(3))) for m in re.finditer(
        r"i\((\d+), \{\t-- (Waylaid Crate: [^\n]+)\n\s*i\((\d+)\)", text)]

    def rows(t):
        f = os.path.join(cache, f"{t}-{build}.csv")
        if not os.path.exists(f):
            with urllib.request.urlopen(urllib.request.Request(f"https://wago.tools/db2/{t}/csv?build={build}", headers=UA), timeout=300) as r:
                open(f, "wb").write(r.read())
        return csv.DictReader(open(f, encoding="utf-8"))

    sparse, byname = {}, {}
    for r in rows("ItemSparse"):
        sparse[int(r["ID"])] = r
        byname.setdefault(r["Display_lang"], []).append(int(r["ID"]))
    effect_spell = {int(r["ID"]): int(r["SpellID"]) for r in rows("ItemEffect")}
    crate_ids = {iid for iid, _, _ in crates}
    item_spells = {}
    for r in rows("ItemXItemEffect"):
        it, e = int(r["ItemID"]), int(r["ItemEffectID"])
        if it in crate_ids and e in effect_spell:
            item_spells.setdefault(it, []).append(effect_spell[e])
    wanted = {s for v in item_spells.values() for s in v}
    desc = {int(r["ID"]): r["Description_lang"] for r in rows("Spell") if int(r["ID"]) in wanted}
    points = {}  # spell -> {effect index: base points}
    for r in rows("SpellEffect"):
        s = int(r["SpellID"])
        if s in wanted:
            points.setdefault(s, {})[int(r["EffectIndex"])] = round(float(r["EffectBasePointsF"] or 0))

    out = {}
    for iid, name, sealed in crates:
        bundles = []
        for s in item_spells.get(iid, []):
            for n, bname in re.findall(r"-\s*\$M(\d+)\s+([^\n|]+)", desc.get(s, "")):
                bname = bname.strip()
                count = points.get(s, {}).get(int(n) - 1)
                ids = [SAME_NAME[bname]] if bname in SAME_NAME else byname.get(bname, [])
                if len(ids) != 1:
                    sys.exit(f"{name}: '{bname}' matches {len(ids)} items {ids[:5]}; add it to SAME_NAME")
                if not count:
                    sys.exit(f"{name}: no amount for '{bname}' ($M{n} of spell {s})")
                bundles.append([ids[0], count, bname])
        if not bundles:
            sys.exit(f"{name}: no bundles in its spell's description (nothing written)")
        lvl = int(sparse[iid]["RequiredLevel"] or 0) if iid in sparse else 0
        out[str(iid)] = {"name": name, "sealed": sealed, "level": lvl or None, "bundles": bundles}
    dst = os.path.join(HERE, "crates.json")
    json.dump({"source": "WoW Forever client tables (spell descriptions, ItemSparse); ATT (MIT) for the crate list",
               "crates": out}, open(dst, "w"), indent=0, sort_keys=True)
    print(f"{len(out)} crates -> {os.path.relpath(dst)}")


if __name__ == "__main__":
    main()
