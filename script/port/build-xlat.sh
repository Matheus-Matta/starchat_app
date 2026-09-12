#!/usr/bin/env bash
# Build one translated commit for an upstream tag on the xlat2 chain.
#
#   git worktree add -b xlat2 ../xlat2 v4.16.2
#   XLAT_WORKTREE=../xlat2 script/port/build-xlat.sh v4.17.0
#
# Each commit holds that tag's tree with the starchats translation applied, so
# cherry-picking one onto the release branch lands only that tag's delta.
set -euo pipefail

WT=$(cd "${XLAT_WORKTREE:?set XLAT_WORKTREE to the xlat2 worktree}" && pwd)
HERE=$(cd "$(dirname "$0")" && pwd)
TAG="$1"

cd "$WT"
git rm -rq --cached .
find . -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +
git archive "$TAG" | tar -x -C "$WT"
python3 "$HERE/xlat.py" "$WT"
git add -A
# upstream ships a .husky/pre-commit that cannot run from an archive
git -c core.hooksPath=/dev/null commit -qm "xlat: upstream $TAG translated"
git log -1 --format='%h %s'
