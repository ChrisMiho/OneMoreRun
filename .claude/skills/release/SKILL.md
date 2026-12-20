---
name: release
description: Cut a OneMoreRun alpha, beta or release. Works out the version number, checks the stage's conditions, writes the changelog, commits, tags v<version> and pushes so the release workflow builds and publishes the zip.
disable-model-invocation: true
---

Argument: the stage, `alpha`, `beta` or `release`. Ask for it if it is missing. You work
out the version number (below); the user does not keep track of it. A full version given
instead (`0.2.0-beta.2`) is used as it is.

| Stage | Tag | Cut it when |
|---|---|---|
| alpha | `v0.2.0-alpha.N` | A zip is wanted that nobody has played yet |
| beta | `v0.2.0-beta.N` | The user has played this code and the feature set is done |
| release | `v0.2.0` | A beta survived real play with nothing new found |

Alphas and betas are GitHub pre-releases; a release is a full GitHub release. Alphas
never go to CurseForge. Everyday testing needs no tag: `scripts/install.ps1` installs
into the game.

**The rule behind the stages: nothing is called a beta or a release that the user has not
played.** Agents cannot run the game, so only the user can say a build was played. Never
infer it.

## The version

Versions follow SemVer. Read the tags (`git tag --sort=-v:refname`): the last plain
`vX.Y.Z` is the last release; any `-alpha.N` / `-beta.N` tags above it belong to the
version in progress. With no tags at all, the version in progress is `0.1.0`.

1. **The base version.** Judge the bump from what changed since the last release (the
   lines under `## [Unreleased]` in `CHANGELOG.md`, and `git log <last release>..HEAD`):
   - **major**: a player loses something on updating: runs an older version saved no
     longer load.
   - **minor**: anything new a player can see or use (a stat, an option, a command).
   - **patch**: fixes only.
   If a version is already in progress, keep its base, unless what was added since now
   calls for a bigger bump: then move to the bigger base and start its numbering at 1.
2. **The suffix.** `alpha` and `beta`: one more than the highest N that stage has for the
   base, or 1. `release`: no suffix.
3. An alpha asked for when the base already has a beta would go backwards: say so and ask
   whether a beta was meant.

Say which version you chose and why, in one line, when you show the changelog for
approval (step 3).

## Conditions, by stage

Stop and ask when one is not met.

- **alpha**: any branch, clean tree. No other condition.
- **beta**: any branch, clean tree. Ask the user to confirm they played this code (a local
  install or an alpha). From beta.1 on, only fixes: if commits since the previous beta add
  a feature, say so and ask.
- **release**: on `main`, clean, up to date with `origin/main`. There must be a beta tag
  for this version, and the shipped files must not have changed since the last one:
  `git diff <last beta tag> -- src OneMoreRun.toc .pkgmeta` prints nothing. If it
  prints something, the code was never in a beta: propose another beta instead.

## Steps

1. Run `luacheck .` and `busted`. Both must pass.
2. `CHANGELOG.md`:
   - alpha and beta: leave the lines under `## [Unreleased]`; check each player-facing
     change has one.
   - release: rename `## [Unreleased]` to `## [<version>] - <today>` and put a fresh
     empty `## [Unreleased]` above it. A few plain lines for players, not every fix. The
     release workflow fails if notes are left under `[Unreleased]`.
3. Show the user the changelog section and the version, and wait for approval.
4. Commit (`chore: release <version>`), tag `v<version>`, push the branch and the tag.
   CI publishes from the tag; never upload a zip by hand.
5. Wait for the run: `gh run list --workflow release.yml --limit 1`, then
   `gh run watch <id> --exit-status`.
6. Check the names: `gh release view v<version> --json name,assets` must show the title
   `OneMoreRun v<version>` and a zip named `OneMoreRun-v<version>.zip`. Once CurseForge
   is set up, check the file there carries the same name. A bare version anywhere is a
   failed release: fix the workflow before the next one.
7. Save the published zip: `gh release download v<version> -p '*.zip' -D releases --clobber`
   (`releases/` is git-ignored). Report the release URL and the local zip path.
