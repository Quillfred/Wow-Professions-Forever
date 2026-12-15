---
name: dev-build
description: Finish a change to SkillRoute Forever and send the owner a test build. Runs the checks, adds the changelog entry, commits, pushes and sends the dev zip. Use after any change to the addon (SkillRoute/), when the owner says "send me a build", "dev build" or "zip it", or when a change is done and ready for testing in game.
---

# Finish a change and send a dev build

This is CLAUDE.md's "Every change", as one pass. Time it from the first check to the zip
being sent, and report where the time went.

## 1. Checks

Run all three together, in one message:
- `lua5.1 tests/test_planner.lua | tail -3`, which must end `ALL TESTS PASSED`
- `lua5.1 tests/smoke_wow.lua 2>&1 | tail -5`, which must end `SMOKE TEST PASSED` with
  `text fit: 0 texts overflow`
- `tools/check_globals.sh`, which must print `globals OK`

On a failure, fix the cause and run all three again. Don't send a build that fails.

If the text-fit line says `skipped`, the font widths are missing from `.external/fonts`.
Regenerate them with `tools/font_metrics.py` (see its header) instead of shipping
unchecked. Never commit anything from `.external/`.

## 2. Changelog

Open CHANGELOG.md and look at the top heading.
- If it is `## X.Y.Z (not released yet)`, add the entry there.
- If it is a plain version, that version is released. Add a new section above it,
  `## <next patch version> (not released yet)`. The next version is that version with the
  last number plus one.

Never add to a released section, and never reword released entries.

How to write the entry:
- Write it for players: what they will see or what now works, not the code.
- Start with a bold lead when it's notable (`- **No more target box:** ...`).
- Wrap lines at about 90 characters, like the rest of the file.
- Leave out website and addon names, as in the addon's own text.
- If a change revises something already in the same unreleased section, update that
  entry instead of adding a second one.
- Changes that players can't see (tests, tools, skills) get no entry.

## 3. Commit and push

- Stage only the files you meant to change. Check `git status --short` first.
- Never stage SavedVariables, anything from the owner's WoW folder, `.external/`,
  `.db2cache/`, or Blizzard art or fonts.
- The commit message is one plain subject line about the change, then the session's
  attribution lines.
- Commit on a `claude/skillroute-<topic>` branch (never on `main`) and push that branch.
- Open a pull request to `main`, then squash-merge it:
  `gh api -X PUT repos/Quillfred/Wow-Professions-Forever/pulls/N/merge -f merge_method=squash`
  (the reply must say `"merged": true`). Delete the branch, then `git checkout main && git pull`.
- Don't use `git stash`.

## 4. The zip

```bash
tools/devzip.sh <scratchpad dir>
```

It prints the zip path, named `SkillRoute-<next>-dev.N.zip`. Send it with SendUserFile
(`status: normal`, `display: attach`). Write the caption as what to try in game, in one
line.

Skip the zip when nothing in `SkillRoute/` changed since the last build. It would be
identical, so say so instead.

## 5. Report

Keep it short:
- the dev version
- what changed
- what to try in game, especially anything touching buying, gold or saved data, since
  those need the owner's in-game check before a release
- the time

Then check the release rules in CLAUDE.md against the unreleased section:
- A hotfix waiting: suggest releasing today.
- A batch meeting the rules: say so and list what's in it.
- Otherwise say nothing about releasing.
