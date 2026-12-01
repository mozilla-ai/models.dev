---
name: otari-fill-models
description: Given a provider name, read that provider's hosted model list from the otari.ai admin dashboard, find the models Otari shows as unpriced or with no metadata (e.g., type "unknown"), work out which ones the models.dev catalog is truly missing, write overlay files for those, and open a pull request to the `otari` branch of the mozilla-ai/models.dev fork. Use this whenever the user asks to fill, price, fix or check unpriced, unserved, unknown or metadata-less models for a provider on Otari (for example "fill the unpriced deepinfra models", "why are these togetherai models unserved", "/otari-fill-models fireworks"), even when they do not say "skill" or "overlay".
---

# Fill the models Otari cannot price

Otari reads prices and model facts from this fork's catalog
(<https://mozilla-ai.github.io/models.dev/experimental/v2.0/api.json>). When the
catalog has no entry for a model a provider lists, Otari offers the model with
no type and no price and keeps it switched off. This skill finds those models
for one provider and adds the missing catalog entries by pull request.

The input is one provider name, as Otari names it (for example `deepinfra`).
If the user gave none, ask for it.

Most models Otari shows as unpriced do **not** need a catalog file. On the first
run of this workflow, 18 Deep Infra models looked broken and one needed a file.
The work is mostly the sorting in step 3, so do not skip it and do not write a
file just because a model is on the list.

## What must not change

- **Otari is read-only here.** Send only the one GET in `scripts/roster.js`.
  Do not press Refresh or Reset prices, edit a price, or flip a serving switch:
  otari.ai is the live service, and those are the operator's decisions. If a
  fix belongs in Otari, say so in the report.
- **Do not handle the user's login.** If the dashboard shows the sign-in page,
  ask the user to sign in in the Playwright browser window and to tell you when
  they are in. Never ask for a password in chat.
- **Every fact in a catalog file needs a source.** A price or limit you cannot
  source is left out and named in the PR as not verified. A wrong price bills
  real users.

## Step 1: Get ready

Work in the fork (`mozilla-ai/models.dev`), on a clean `otari` branch:

```bash
git checkout otari && git pull --ff-only origin otari && git fetch origin dev
```

`origin/dev` mirrors upstream. Read the catalog rules before writing any file:
`git show origin/dev:AGENTS.md`. They change often, and `bun validate` enforces
them.

Otari's provider name and the catalog's provider id can differ
(`fireworks` and `fireworks-ai`, `together` and `togetherai`). Find the catalog
id with `git ls-tree --name-only origin/dev providers/` and `ls overlay/providers`.
`scripts/catalog-check.sh` also suggests ids when the one you pass does not exist.

## Step 2: Read the roster from Otari

Use the Playwright MCP tools (load them with ToolSearch if their schemas are
not loaded).

1. `browser_navigate` to `https://otari.ai/dashboard/admin/hosted-providers/<provider>`.
2. `browser_snapshot` (a small `depth` is enough). If the title is "Sign in",
   stop and ask the user to sign in, as above.
3. Read `scripts/roster.js`, replace `PROVIDER`, and pass the function to
   `browser_evaluate`. It finds the regional API host from the page's own
   requests, so nothing is hard-coded.

It returns one line per model that is switched off, has no type, or has no
price:

```
model | vendor | type | enabled | disabled_reason | input | output | unit | price_source | created_at
```

An `HTTP 401` or `403` line means the session is not an admin session: tell the
user. Playwright leaves a `.playwright-mcp/` folder in the repo; never commit it.

## Step 3: Sort every model into one group

Drop the rows with `disabled_reason` = `operator` that have a type and a price:
the operator switched those off by choice.

For the rest, run the catalog check with the **catalog** provider id:

```bash
.claude/skills/otari-fill-models/scripts/catalog-check.sh <catalog-id> <model>...
```

Then sort each model:

| Group | How to tell | What to do |
|---|---|---|
| **Stale in Otari** | Check says `OK` (the catalog has a type and a cost), yet Otari shows it unpriced | No file. Report it: Otari has not picked up the catalog. Compare `created_at` with the date the file entered the catalog (`git log origin/dev --diff-filter=A -1 -- providers/<id>/models/<model>.toml`); a clear cut-off date points at stale price data in Otari. |
| **Retired by the provider** | Check says `MISSING`, and the provider no longer serves it | No file. Report it, and flag loudly any that Otari still serves (`enabled` = true): calls to them will fail. |
| **Live and missing** | Check says `MISSING`, and the provider serves it today | Write overlay files (step 4). |
| **Live, in the catalog, not priced** | Check says `NO-COST` | Override the upstream file (step 4). |

A model whose id differs from the catalog's only by letter case is `MISSING`:
ids are exact keys. The check names the near match; look at whether the
provider renamed the model before treating it as new.

**Deciding "retired" needs the provider's own data.** Otari's roster only grows;
it keeps a model long after the provider drops it, so being on the roster proves
nothing. Do not treat "missing from the OpenAI-compatible list" as retired
either: that list can leave out live models. Look for an explicit statement:

- Deep Infra: `curl -s https://api.deepinfra.com/models/list` has, per model,
  `deprecated` (a Unix time, or null when live), `replaced_by`, and `pricing`.
  A model absent from this list is gone.
- Other providers: their models API, pricing page or deprecation page. If no
  source settles it, put the model in the report as "status unknown" and leave
  it out of the PR.

## Step 4: Write the overlay files

`overlay/` mirrors upstream's tree; the repo README explains the layout and the
drift check. In short:

- **A new provider route:** `overlay/providers/<id>/models/<model>.toml`.
  The provider did not make the model, so it sets `base_model = "<lab>/<model>"`
  and holds only what is specific to this host: capabilities such as reasoning
  controls, structured output and cache, and `[cost]`.
- **The lab file, if `origin/dev` has none:** `overlay/models/<lab>/<model>.toml`,
  complete, not a stub. Check first: `git ls-tree -r --name-only origin/dev models | grep -i <name>`.
- **The lab's name, if the lab is new:** `overlay/labs/<lab>/lab.toml` with
  `schema = 2` and `name`.
- **A file upstream already has:** run `scripts/override.sh <path>` first; it
  records the base copy that the drift check needs. Then edit `overlay/<path>`.

Copy the shape of a sibling file: the same provider's route for a similar model
(`git show origin/dev:providers/<id>/models/...`) and a lab file of the same
type. Sibling files show conventions `AGENTS.md` does not spell out.

What each file needs, and where the first run found it:

- **Price:** the provider's own API or pricing page, as the **list price**.
  A provider-side discount is not applied (the existing Deep Infra routes all
  record the price before `discount`). Say so in the header comment.
- **Limits, modalities, release date, license:** the lab's model card or blog
  (`https://huggingface.co/api/models/<org>/<model>` and the README are quick).
  If the card names no output cap, the output limit is the context;
  `bun validate` rejects an output larger than the context.
- **Capabilities on this host:** the provider's tags and docs. Set only what a
  source supports. If you could not probe something (effort levels, for
  example, without an API key), leave it out and write that in the comment.
- **`family`:** only a value that exists in `packages/core/src/family.ts`.
  A new value needs an upstream code change, so leave `family` out instead.

Start each file with a comment that lists the sources and the date you read
them, as the existing overlay files do.

Media models (image, video, speech, embedding) have a `type` and their own cost
units. Read a sibling of the same type before writing one; do not adapt a chat
file.

## Step 5: Validate

```bash
.claude/skills/otari-fill-models/scripts/validate.sh <catalog-id> <model>...
```

It builds the catalog the way CI does (upstream `dev` + `patches/` + `overlay/`,
then `bun validate` and the web build) in a throwaway worktree, and prints each
model's built entry. It uses `bun` if installed, else `npx bun@<the CI version>`.
Read the printed entry: check the price, the type and the inherited limits are
what you meant. Fix and rerun until it passes. Do not open the PR on a failing
build: a failed build stops the hourly publish for every provider.

## Step 6: Commit and open the pull request

One PR per run. Follow the repo's history (`git log --format='%s%n%b' -5`):

```bash
git checkout -b pricing/<provider>-unserved-<YYYYMMDD>
git add overlay/            # only the files you wrote, never .playwright-mcp/
git commit -s -m "feat(<provider>): price <N> models that otari shows unserved" -m "<why, and what is not verified>"
git push -u origin HEAD
gh pr create --repo mozilla-ai/models.dev --base otari --title "<same title>" --body-file <file>
```

- `--repo mozilla-ai/models.dev` matters: plain `gh` targets the upstream repo.
- Do not name the branch `feat/<name>`; `scripts/contribute.sh` cuts branches of
  that name from `dev` for upstream contributions.
- The commit is signed off (`-s`) and carries the usual attribution lines.

The PR body says: what was missing and how Otari showed it; each fact with its
source; what is **not verified**; and that `bun validate` and the build pass.
Do not merge it.

If nothing needs a file, open no PR and say so. That is a normal result.

## Step 7: Report

Tell the user, in this order:

1. The PR link and the models it adds (or that no PR was needed).
2. **Stale in Otari:** models the catalog already prices. Name the likely cause
   and say that this needs a fix in Otari, not here.
3. **Retired by the provider:** with dates, and which ones Otari still serves.
4. **Status unknown**, if any, and what would settle it.
5. That a merged PR reaches Otari only after the hourly catalog build and a
   model refresh on the Otari side.

Keep the groups apart. The user needs to see which gaps this PR closes and
which ones are still theirs to act on.
