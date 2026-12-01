#!/usr/bin/env bash
# Says what the published catalog (the JSON Otari reads) knows about each model.
#
# usage: catalog-check.sh <models.dev provider id> <model id>...
# Prints one line per model: MISSING, or its type, canonical id and cost.
# "NO-COST" marks a model the catalog has but does not price.
set -euo pipefail

usage="usage: catalog-check.sh <models.dev provider id> <model id>..."
provider="${1:?$usage}"
shift
[ $# -gt 0 ] || { echo "$usage" >&2; exit 2; }

url="https://mozilla-ai.github.io/models.dev"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
curl -fsS -o "$tmp/api.json" "$url/experimental/v2.0/api.json"
echo "catalog: $(curl -fsS "$url/version.json" | jq -c '{built_at, upstream: .upstream[0:9], overlay: .overlay[0:9]}')"

jq -e --arg p "$provider" 'has($p)' "$tmp/api.json" > /dev/null || {
  echo "the catalog has no provider \"$provider\". Provider ids near it:" >&2
  jq -r 'keys[]' "$tmp/api.json" | grep -i -- "${provider:0:4}" >&2 || true
  exit 1
}

for model in "$@"; do
  jq -r --arg p "$provider" --arg m "$model" '
    .[$p].models as $all
    | ($all[$m]) as $hit
    | if $hit == null then
        # A model id that differs only by letter case is a different key.
        ([$all | keys[] | select(ascii_downcase == ($m | ascii_downcase))] | first) as $near
        | "MISSING\t\($m)" + (if $near then "\t(the catalog has \($near))" else "" end)
      elif ([$hit.cost | .. | numbers] | length) == 0 then
        "NO-COST\t\($m)\t\($hit.type)\t\($hit.canonical_id)"
      else
        "OK\t\($m)\t\($hit.type)\t\($hit.canonical_id)\t\($hit.cost | tostring)"
      end' "$tmp/api.json"
done
