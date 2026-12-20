# Lint and Forever API check

`luacheck .` (from the repo root, with `.luacheckrc`) does two jobs in one run:

- lint: Lua 5.1, no stray globals, no unused or overwritten locals;
- API check: every game global the addon reads must exist on WoW Forever build
  1.60.1.71542. `wowapi.lua` turns the lists in `forever-71542/` into luacheck's
  read_globals, so "accessing undefined variable X" means X is not a Forever global,
  and "undefined field Y of global C_X" means C_X.Y is not on Forever.

The lists hold functions and C_ namespaces only. Frames, tables and constants the addon
uses (UIParent, GameTooltip, ...) are listed by hand in `.luacheckrc`, as are the old
names that are not on Forever but are read behind a nil check (a fallback that never
runs there). Nothing in this folder ships in the addon.

## Source
`forever-71542/globals.txt` and `functions.txt` are copied unchanged from
Spotnick2/WowTestKit, `data/forever-71542/`, commit
d6b3190a6015b30bb140ab5692778726598fa993 (MIT, see `forever-71542/LICENSE`).
For a new Forever build: copy that build's two files from a newer WowTestKit commit into a
new `forever-<build>/` folder, point `.luacheckrc` at it, and update the commit above.
