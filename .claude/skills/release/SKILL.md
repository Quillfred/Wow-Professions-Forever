---
name: release
description: Release SkillRoute Forever to CurseForge. Use when the owner says "push to CurseForge", "release", "ship it" or similar, or to check whether the unreleased batch is ready to go out.
---

# Release SkillRoute Forever

The release rules are in CLAUDE.md ("When to release to CurseForge"). This skill applies
them and then runs the release. Time each step from the moment the owner asks.

## 1. Is the batch worth releasing?

Read the top section of CHANGELOG.md. It should be `## X.Y.Z (not released yet)`. If
the top heading is a plain version, nothing is waiting: say so and stop.

Sort each entry into one of these:
- **Hotfix:** it fixes gold loss, data or settings loss, a Lua error, or a wrong route.
- **Buying, gold or saved data:** any change to buying, prices, gold or SavedVariables.
  Ask the owner whether they have tried it in game, unless this conversation already
  shows they have.
- **Other:** user-visible wording, layout, options or features.
- **Still in feedback:** the owner is still giving feedback on it in this conversation.

Then recommend one of these:
- **Release now:** there is a hotfix, or the batch has about 3 or more user-visible
  changes (or one notable feature), every buying, gold or saved-data change has been
  tried in game, and nothing is still in feedback.
- **Wait:** say why in one line (too small, untested buying code, or still in feedback).
  If the owner still wants to release, release.

Also check `gh release list --repo Quillfred/Wow-Professions-Forever --limit 3`. If a
batch (not a hotfix) went out less than about a week ago, mention it.

## 2. Prepare

Use the version from the changelog heading as `X.Y.Z`.

1. Set `## Version: X.Y.Z` in SkillRoute/SkillRoute.toc.
2. Rename the heading `## X.Y.Z (not released yet)` to `## X.Y.Z`.
3. Run all three checks together and stop on any failure:
   - `lua5.1 tests/test_planner.lua | tail -1` must show `ALL TESTS PASSED`
   - `lua5.1 tests/smoke_wow.lua | tail -1` must show `SMOKE TEST PASSED`
   - `tools/check_globals.sh` must show `globals OK`
4. Make sure the tag doesn't already exist:
   `git ls-remote --tags origin vX.Y.Z` must print nothing.
5. Commit only the TOC and CHANGELOG.md on a `claude/skillroute-release-X.Y.Z` branch, with
   the message `Release X.Y.Z` and the session's attribution lines. Push the branch, open a
   pull request to `main` and squash-merge it (the reply must say `"merged": true`), then
   delete the branch.
6. Confirm it landed: after `git fetch origin main`,
   `git show origin/main:SkillRoute/SkillRoute.toc` must show `## Version: X.Y.Z`. The remote
   URL sometimes reverts to the old lowercase name, but the redirect still works.

## 3. Dispatch and monitor

```bash
gh api -X POST repos/Quillfred/Wow-Professions-Forever/actions/workflows/release.yml/dispatches -f ref=main -f 'inputs[tag]=vX.Y.Z'
```

Find the run: list `actions/workflows/release.yml/runs?event=workflow_dispatch&per_page=1`
and take the run created after the dispatch time. Then watch it with the Monitor tool,
or a single `gh run watch <id> --repo Quillfred/Wow-Professions-Forever --exit-status`
in the background. Don't poll it in a loop. A release takes about a minute.

When it finishes, read the step times from
`gh api repos/Quillfred/Wow-Professions-Forever/actions/runs/<id>/jobs`, using each
step's `started_at` and `completed_at`.

## 4. Report

- The result, with links to the GitHub release
  (`https://github.com/Quillfred/Wow-Professions-Forever/releases/tag/vX.Y.Z`) and the run.
- The total time from the owner's request to the finished run, and where it went: the
  local checks, the push, waiting for the run, and each workflow step.
- If it failed, give the failing step and its last log lines
  (`gh run view <id> --log-failed`). Don't retry until the cause is fixed. A failure
  after "Create the tag on main" leaves the tag behind: tell the owner, and delete it
  only with their go-ahead.
- Remind the owner which changes went out untested, if any. If one breaks, the fix is a
  same-day hotfix.

## Never

- Put the CurseForge token anywhere except the CF_API_KEY repository secret.
- Release from a branch other than main, or with uncommitted changes in the TOC or
  changelog.
- Use `git stash`.
