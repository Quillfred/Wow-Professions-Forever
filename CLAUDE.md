# SkillRoute Forever: working notes

## Skills (in .claude/skills, load them by name)
- Before any change to what's on screen (layout, art, wording, tooltips), load `ui-change`.
- For a reported bug (a Lua error, a screenshot, wrong data), use `bug-report`.
- After any change to SkillRoute/, finish with `dev-build`.
- For a release, use `release`; for a new Forever client build, use `data-refresh`.

## Waiting on the owner
Remove an item once the owner reports back.
- 0.38.11's "well above usual" fix (a search no longer becomes the usual price) is covered
  by the smoke test but not seen in game: nothing was well above usual when the owner
  checked. Buying itself (amounts, gold) was checked in game before the release.
- 0.38.13, released without an in-game check (none touches buying): the "make 5 from your
  Runecloth" row, 1 Nexus Crystal on epic gear, no gathering spots in capital cities, the
  Umbral credit in options (owner-only data addon ForeverMarketData), and the waypoint API.
- The waypoint API (SkillRoute/API.lua) is for Forever Sniper's new vendor-name tool; the
  spec was sent to the Forever Sniper session. SkillRouteAPI.version must stay 1: Forever
  Sniper accepts only version 1, so it finds new functions by checking they exist.

## In progress
- **Missing recipes at 300:** once a profession is at 300, list its unlearned recipes in the
  route window: vendor recipes (clicking the vendor sets the arrow, like a trainer), BoE
  drops (AH, last-seen price or "not seen on the AH"), BoP drops (no enemy names, the owner
  said leave those out). Still to ask: also quest, container and holiday recipes (~100)?
  Step 1, not started: add BoP/BoE to the data (ItemSparse `Bonding` = 1 is BoP; collect
  pattern items in tools/gen_data.py's `pats` block, emit `bopPatterns`, regenerate with
  `python3 -I tools/gen_data.py 1.60.1.71139 .db2cache`, diff so only that table changes).
  Step 2: an HTML mock of the grouped list (Vendors / AH / Drops) for approval before
  building. Also fix: the mini panel at 300 still shows Craft 1 / Craft all and an empty
  "Left to buy".

## Every change
- Run `lua5.1 tests/test_planner.lua`, `lua5.1 tests/smoke_wow.lua` and `luacheck .` (lint plus
  the Forever API check, see `tests/lint/README.md`; `apt-get install -y lua-check` if missing).
  The CI workflow `checks.yml` runs all three on every pull request; merge only when it passes.
  A game global luacheck calls undefined is not on Forever 71542: don't whitelist it in
  `.luacheckrc` until it's confirmed in the client (frames, tables and constants aren't in the
  list, so those are listed there by hand). `tools/check_globals.sh` stays for the release workflow.
- Commit on a `claude/skillroute-<topic>` branch, open a pull request to `main`,
  squash-merge it yourself once the checks pass and delete the branch (never push straight to `main`); then send a test build with `tools/devzip.sh <scratchpad>`. It is named
  `<next version>-dev.N`.
- Add each change to the top `## <next> (not released yet)` section of CHANGELOG.md. Never
  add it to a section that has already been released. This section is the list of what is
  waiting to go out.

## When to release to CurseForge
The owner tests dev builds in game, while friends get CurseForge releases. A release is
worth it when one of these holds:

1. **Hotfix: release the same day.** A bug that:
   - costs gold, e.g. buying twice or paying the wrong price
   - loses data or settings
   - throws Lua errors
   - makes the route wrong in a way players will follow, e.g. a missing step, a wrong
     trainer, or a recipe that can't be learned
2. **Batch: release when the batch is ready.** This covers everything else: wording,
   layout, new options and features. Release once both are true:
   - a meaningful set has built up: about 3 or more user-visible changes, or one notable
     feature
   - every change touching buying, gold or saved data has been checked in game by the
     owner
   Aim for at most about one batch release a week.
3. **Never release:** buying or gold code that hasn't been tried in game, or the middle of
   a change the owner is still giving feedback on.

When the owner says "push to CurseForge", look at the unreleased changelog section first.
If it is a small, untested or still-in-progress batch, say so in one line and recommend
waiting. If they still want it released, release it. When a batch meets the rules above,
suggest releasing it unprompted, and list what's in it.

## Releasing
- Bump `## Version` in SkillRoute/SkillRoute.toc and rename the changelog heading to the
  version.
- Run all checks, then land the release commit through a pull request to `main` like any change.
- Dispatch the release:
  `gh api -X POST repos/Quillfred/Wow-Professions-Forever/actions/workflows/release.yml/dispatches -f ref=main -f 'inputs[tag]=vX.Y.Z'`
- Monitor the run through the API, then report the result and the time per step.

## Don't
- Copy Disenchantry's or Mastercraft's code or data. Their licences forbid it; use facts
  only, with credit.
- Commit SavedVariables or other files from the owner's WoW folder.
- Use `git stash`. The auto-mode classifier denies it.
- Put the CurseForge token anywhere except the CF_API_KEY GitHub secret.
