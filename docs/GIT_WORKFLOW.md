# Git workflow

## Branches
- `master` is always playable. No work directly on it.
- One short-lived branch per topic:
  `feature/…` new things, `fix/…` bugs, `polish/…` tuning, `research/…` experiments
  (may be thrown away), `chore/…` tools, docs, repository.
- Parallel Claude sessions: one branch each.

## Cycle
1. Work and commit on the branch.
2. The owner plays the branch.
3. If good: `git merge --no-ff <branch>` into master, push, delete the branch.

## Commits
One short line saying what changed. A body only if the reason is not obvious.

## Versions
- Annotated tags `v0.MINOR.PATCH`: MINOR = a playable milestone, PATCH = fixes only.
- Each tag: a few lines in `CHANGELOG.md` and a readable note in `docs/devlog/vX.Y.Z.md`,
  which is also the text of the GitHub Release.
- Changes waiting for the next tag go under "Unreleased" in `CHANGELOG.md`.
