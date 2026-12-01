#!/usr/bin/env bash
# Builds the catalog the way CI does, with the working tree's overlay, and
# prints the built entry of each named model.
#
# usage: validate.sh <models.dev provider id> <model id>...
# Run it from anywhere inside the fork. It checks out origin/dev in a throwaway
# worktree, applies patches/ and overlay/, then runs `bun validate` and the build.
set -euo pipefail

usage="usage: validate.sh <models.dev provider id> <model id>..."
provider="${1:?$usage}"
shift

root="$(git rev-parse --show-toplevel)"
bun_version="$(sed -n 's/.*bun-version: *//p' "$root/.github/workflows/catalog.yml" | head -1)"
if command -v bun > /dev/null; then bun=(bun); else bun=(npx -y "bun@${bun_version:-latest}"); fi

git -C "$root" fetch --quiet origin dev
tmp="$(mktemp -d)"
wt="$tmp/upstream"
git -C "$root" worktree add --quiet --detach "$wt" origin/dev
trap 'git -C "$root" worktree remove --force "$wt"; rm -rf "$tmp"' EXIT

"$root/scripts/apply-patches.sh" "$root/patches" "$wt"
"$root/scripts/apply-overlay.sh" "$root/overlay" "$wt"

cd "$wt"
"${bun[@]}" install --frozen-lockfile > "$tmp/install.log" 2>&1 || { tail -20 "$tmp/install.log"; exit 1; }
# validate prints the whole catalog on stdout; only its errors matter here.
"${bun[@]}" validate > /dev/null 2> "$tmp/validate.log" || { echo "bun validate FAILED:"; tail -40 "$tmp/validate.log"; exit 1; }
echo "bun validate: passed"
(cd packages/web && "${bun[@]}" ./script/build.ts > "$tmp/build.log" 2>&1) || { echo "build FAILED:"; tail -40 "$tmp/build.log"; exit 1; }
echo "build: passed"

v2="packages/web/dist/_experimental_v2.0_api.json"
for model in "$@"; do
  jq --arg p "$provider" --arg m "$model" '
    .[$p].models[$m]
    | if . == null then "NOT IN THE BUILT CATALOG: \($m)"
      else {id, canonical_id, type, name, release_date, limit, cost, reasoning: .capabilities.reasoning, modalities} end' "$v2"
done
