#!/usr/bin/env bash
# Backs up the Readdy-owned frontend repository INTO the backend repository, which Readdy never
# pushes to. Each distinct frontend main commit is kept as an immutable ref
#   refs/frontend-snapshots/<UTC timestamp>-<short sha>
# plus refs/frontend-snapshots/latest. Because the refs live outside the frontend repo, a Readdy
# Push that replaces the frontend's whole main branch cannot delete them.
#
# Usage: scripts/snapshot-frontend.sh <frontend-git-url> [<backup-repo-dir>]
#   backup-repo-dir defaults to the current repository. Pushing the refs to origin is done by the caller.
set -euo pipefail
SRC="${1:?frontend git url}"
DEST="${2:-.}"
cd "$DEST"
git fetch --quiet --no-tags "$SRC" "+refs/heads/main:refs/frontend-incoming/main"
NEW=$(git rev-parse refs/frontend-incoming/main)
LAST=$(git rev-parse -q --verify refs/frontend-snapshots/latest || true)
if [[ "$NEW" == "$LAST" ]]; then echo "unchanged: $NEW"; exit 0; fi
if [[ -n "$LAST" ]] && ! git merge-base --is-ancestor "$LAST" "$NEW"; then
  echo "WARNING: frontend main was REWRITTEN (previous snapshot $LAST is not an ancestor of $NEW). Previous version is preserved."
fi
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
git update-ref "refs/frontend-snapshots/${STAMP}-${NEW:0:12}" "$NEW"
git update-ref refs/frontend-snapshots/latest "$NEW"
git update-ref -d refs/frontend-incoming/main
echo "snapshot: refs/frontend-snapshots/${STAMP}-${NEW:0:12}"
