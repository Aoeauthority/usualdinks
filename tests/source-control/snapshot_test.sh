#!/usr/bin/env bash
# Proves the frontend backup survives a Readdy-style overwrite (whole main replaced by
# unrelated history), and that the old version can be restored byte-for-byte.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
g() { git -c user.name=t -c user.email=t@example.test -c init.defaultBranch=main "$@"; }
pass=0; fail=0; ok() { if eval "$2"; then echo "PASS $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi; }
# "Readdy" frontend repo with version 1 (two commits)
g init -q --bare "$W/frontend.git"; g init -q "$W/readdy"; cd "$W/readdy"
mkdir -p src/data .github/workflows; echo 'export const v = 1;' > src/data/repository.ts; echo 'snapshot' > .github/workflows/snapshot.yml
g add -A; g commit -qm v1a; echo '// adapter' > src/data/adapters.ts; g add -A; g commit -qm v1b
g push -q "$W/frontend.git" main; V1=$(git rev-parse HEAD); V1_TREE=$(git rev-parse HEAD^{tree})
# Backup repo (stands in for usualdinks)
g init -q "$W/backend"; cd "$W/backend"; g commit -q --allow-empty -m backend
"$ROOT/scripts/snapshot-frontend.sh" "$W/frontend.git" . >/dev/null
ok "SC1 first snapshot taken" '[[ $(git rev-parse refs/frontend-snapshots/latest) == $V1 ]]'
# Readdy Push: replaces ALL of main with unrelated history that lacks our files and the workflow
cd "$W"; rm -rf readdy2; g init -q readdy2; cd readdy2; echo 'export const v = 2;' > index.ts; g add -A; g commit -qm "readdy push"
g push -q -f "$W/frontend.git" main
cd "$W/backend"; out=$("$ROOT/scripts/snapshot-frontend.sh" "$W/frontend.git" .)
ok "SC2 overwrite detected and reported" 'grep -q REWRITTEN <<<"$out"'
ok "SC3 previous version still present after overwrite" '[[ $(git for-each-ref refs/frontend-snapshots --format="%(objectname)" | grep -c $V1) -ge 1 ]]'
ok "SC4 frontend repo itself no longer has v1 (shows the overwrite was real)" '! git --git-dir="$W/frontend.git" merge-base --is-ancestor $V1 main 2>/dev/null'
ok "SC5 in-repo snapshot workflow did NOT survive the overwrite (why backups live in the backend repo)" '! git --git-dir="$W/frontend.git" cat-file -e main:.github/workflows/snapshot.yml 2>/dev/null'
# Restore: push the snapshot back as a recovery branch of the frontend repo
SNAP=$(git for-each-ref refs/frontend-snapshots --format='%(objectname) %(refname)' | grep -v latest | awk -v v="$V1" '$1==v {print $2; exit}')
git push -q "$W/frontend.git" "$SNAP:refs/heads/recovery/v1"
ok "SC6 restored branch is byte-identical to v1 (same tree hash)" '[[ $(git --git-dir="$W/frontend.git" rev-parse recovery/v1^{tree}) == $V1_TREE ]]'
ok "SC7 full v1 history restored (both commits)" '[[ $(git --git-dir="$W/frontend.git" rev-list --count recovery/v1) == 2 ]]'
out=$("$ROOT/scripts/snapshot-frontend.sh" "$W/frontend.git" .)
ok "SC8 unchanged frontend creates no duplicate snapshot" 'grep -q unchanged <<<"$out"'
echo "SOURCE CONTROL: $pass passed, $fail failed"; [[ $fail == 0 ]]
