"""Rewrite the FILES table in SkillRoute/Look.lua for a client build.

    python3 -I tools/gen_look.py BUILD CACHE_DIR

Reads UiTextureAtlas-BUILD.csv and UiTextureAtlasMember-BUILD.csv from CACHE_DIR and
refreshes every atlas already listed in FILES (file ID, file size, pixel box), plus the
build named in the comment above it. Fails, changing nothing, if a listed atlas is gone.
"""
import csv
import os
import re
import sys

build, cache = sys.argv[1], sys.argv[2]
look = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "SkillRoute", "Look.lua")
src = open(look, encoding="utf-8").read()

m = re.search(r"(local FILES = \{\n)(.*?)(\n\})", src, re.S)
if not m:
    sys.exit("gen_look: no FILES table in Look.lua")
names = re.findall(r'\["([^"]+)"\]', m.group(2))

with open(os.path.join(cache, f"UiTextureAtlas-{build}.csv"), newline="", encoding="utf-8") as f:
    atlas = {r["ID"]: r for r in csv.DictReader(f)}
members = {}
with open(os.path.join(cache, f"UiTextureAtlasMember-{build}.csv"), newline="", encoding="utf-8") as f:
    for r in csv.DictReader(f):
        members[r["CommittedName"].lower()] = r

rows, missing = [], []
for name in names:
    r = members.get(name.lower())
    a = r and atlas.get(r["UiTextureAtlasID"])
    if not a:
        missing.append(name)
        continue
    rows.append('  ["%s"] = { %s, %s, %s, %s, %s, %s, %s },' % (
        name, a["FileDataID"], a["AtlasWidth"], a["AtlasHeight"], r["CommittedLeft"],
        r["CommittedRight"], r["CommittedTop"], r["CommittedBottom"]))
if missing:
    sys.exit("gen_look: not in build %s: %s" % (build, ", ".join(missing)))

out = src[:m.start(2)] + "\n".join(rows) + src[m.end(2):]
out = re.sub(r"(UiTextureAtlasMember, client\n-- build )[0-9.]+(\))", r"\g<1>%s\2" % build, out)
if out != src:
    open(look, "w", encoding="utf-8").write(out)
print("gen_look: %d atlases, %s" % (len(rows), "changed" if out != src else "unchanged"))
