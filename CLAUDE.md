# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What This Is

A collection of bash scripts that automate gameplay tasks for the mobile card game **Animation Throwdown** via the
Kongregate/Synapse Games API (`https://cb-live.synapsegames.com/api.php`). No compiled code — everything is shell
scripts, `jq`, and `xmlstarlet`.

## Prerequisites

Dependencies: `curl`, `XMLStarlet`, `jq` — install via `brew install curl XMLStarlet jq`.

Credentials: create `~/.at_creds` with your account's player ID and password hash:
```
user_id=8679305
password_hash=6BhhkA23C47ED572
```
All scripts read credentials from this file at runtime.

## Common Commands

```bash
make            # full refresh: fetch card data + user units + generate all output files
make cards      # fetch global card definitions -> o/cards-w-id-and-rarity
make deck       # fetch user's owned units -> o/units-w-levels + o/ids-with-cm
make gen_cards  # generate Decks/CARDS from local data files
make gen_cm     # generate Combos/ComboMastery* from local data files
make cm         # cards + deck + gen_cm (skips gen_cards)
make clean      # remove the o/ dir of intermediate files (card data, API responses, vars)
make d          # ./diff-report.sh: notable changes in Decks/CARDS + Combos/ComboMastery since HEAD
make diff       # raw added lines of `git diff Decks/CARDS`
```

`make gen_cards` truncates `Decks/CARDS` first and only fills it when `gen-cards` finishes (it takes a while), so an
empty `Decks/CARDS` usually just means a `make` is still running: check `ps` before treating it as broken.

For searching your deck and combo mastery together:
```bash
./cardAndCmGrep.sh <pattern>   # greps only Decks/CARDS and Combos/ComboMastery
```

## Data Flow Architecture

### Fetch phase (network calls)

- `get-cards` — calls `getStaticFiles` to get the CDN URL for global card data, then fetches it. Writes `o/cards-w-id-and-rarity` (format: `<id> <rarity> <name>`, one card per line, rarity 1–5 = C/R/E/L/M). Also writes `o/cards-w-skills` for PCs (`card_type == "final_form"`): `<id> <max_level> <comma-separated-skill-ids>`, where `max_level` is the highest level in the card's `.upgrade[]` array (i.e. the raw level corresponding to a fully-fused "6**"-style display) and the skill ids are the union of `.skill[].id` across the base card and all upgrade levels.
- `get-deck` — calls `init` API with user credentials. Writes:
  - `o/units-w-levels` — user's owned cards: `<unit_id>-<level>-<mastery_level>`
  - `o/ids-with-cm` — combos with CM level: `<combo_id>-<cm_level>`
  - `o/user.json` — raw API response (used by `gen-cm-tokens`)

### Generate phase (pure local computation)

- `gen-cards` — joins `o/cards-w-id-and-rarity` + `o/units-w-levels` via shell variable cache in `o/vars`. Outputs card lines like `E Cute Witch of the North: 5**`; Makefile pipes through `sort | uniq -c` to produce `Decks/CARDS`. Also joins `o/cards-w-skills` (cached in `o/skill_vars`): when a PC's owned level equals its `max_level`, its skill ids are appended after a ` - ` separator (e.g. `... 84 - pierce, poison, weaken`); non-maxed PCs and non-PC cards get no skill suffix.
- `gen-cm` — joins `o/ids-with-cm` + `o/cards-w-id-and-rarity`. Writes `o/ComboMasteryLevels`.
- `gen-cm-tokens` — parses `o/user.json` for mastery token items (item IDs starting with `2` + 6-digit combo ID) and mastery stones (item ID `200008`). Writes `o/ComboMasteryTokens`.
- `gen-cm-combined` — joins `o/ComboMasteryLevels` + `o/ComboMasteryTokens` using shell `join`. Writes `Combos/ComboMastery` (the human-readable output).

### The `o/vars` file

`gen-cards` generates `o/vars` as a sourceable shell file mapping unit IDs to their full card string: `unit_10003="10003 2 Toad Licking"`. Purchase scripts (`buy-1k-epic-stones.sh`, `buy-50kcoin-pack.sh`, `buy-golden-turd.sh`, `buy-watts-converter.sh`) source `o/vars` to resolve unit IDs in API responses back to card names. **These scripts will exit with an error if `o/vars` doesn't exist** — run `make` first.

### Output files (`o/`)

Each API-calling script tees its response to a file in `o/` (e.g., `o/adventure_battle`, `o/auto_battle`, `o/epicstone`, `o/watts`). These serve as a cache of the last API response and are read by some scripts for follow-up `jq` queries.

All temp/intermediate output lives in `o/` (gitignored; `make clean` is `rm -rf o`). A new script that writes temp
output should write it under `o/` and run `mkdir -p o` first, since `o/` doesn't exist in a fresh checkout. Scripts
assume they run from the repo root (relative paths).

## Script Categories

**Adventure automation**
- `adventure-iterate.sh <n>` — main loop: each iteration buys 3×30 energy refills then runs ~33-34 fights
- `adventure-buy-refills.sh [qty]` — uses item 1003 (+10 energy), default 30
- `adventure-fight5.sh [count] [auto_battle]` — runs `startMission`; `mission_id` hardcoded near top of script

**Arena automation**
- `arena-iterate.sh <n>` — each iteration buys 15 arena refills then runs 150 fights
- `arena-buy-refills.sh [qty]` — uses item 1024 (+10 arena), default 15
- `arena-fight5.sh <count> [auto_battle]` — runs `startHuntingBattle`
- `arena-sfc-to-rank.sh <min-SFC> [energy] [fights]` — fights until SFC rating exceeds target

**Purchasing**
- `buy-golden-turd.sh [n]` — buys item 63 (golden turd pack), resolves card name from `o/vars`
- `buy-50kcoin-pack.sh [n]` — buys item 66 (50k coin pack), resolves card name from `o/vars`
- `buy-1k-epic-stones.sh [n]` — uses item 200009 (epic stone), resolves card name from `o/vars`
- `buy-watts-converter.sh [n]` — buys item 82 (watts) one at a time with delay
- `convert-coins-to-watts.sh` / `buy-watts.sh` — buys item 83 (giggity watts at 3000 coins each), auto-calculates how many to buy from current coin balance
- `count-stones-and-gems.sh [n]` — calculates cumulative gem/stone cost for n purchases (escalating price formula)

**Analysis (local only, no network calls; run `make` first for fresh data)**
- `diff-report.sh [-n min-group-size] [-m min-copy-gain] [base-ref]` — compares the working copy of `Decks/CARDS` and `Combos/ComboMastery` against a git ref (default `HEAD`): totals, PCs and items/chars with new or more maxed copies (`x0 -> x1` = newly maxed), PCs that just became maxable, CM level changes, and BGE groups with several changed cards
- `find-fusable.sh [-a]` — PCs (with `-a` also items/chars) holding enough singles/duals to fuse a quad now
- `find-recyclable.sh [--item-cap N]` — surplus char/item copies beyond the quads we'll ever need (PCs are never recycled)
- `cm-upgrade-candidates.sh [-c]` — `6**` PCs with enough mastery tokens to go up a CM level
- `cardAndCmGrep.sh <pattern>` — grep `Decks/CARDS` and `Combos/ComboMastery` together

Report scripts print card rows in `Decks/CARDS` column order: name, show, type, BGE, power, then any extra columns.
Power is what matters when scanning: top PCs are 128 (or near it), top items 112/116.

## Key API Patterns

All calls POST to `https://cb-live.synapsegames.com/api.php?message=<action>&user_id=<id>` with `password=<hash>` in the POST body.

Common `message` values: `init`, `getStaticFiles`, `startMission`, `startHuntingBattle`, `useItem`, `buyStoreItem`.

The `result` field in responses is `true`/`false`; on failure, `result_message[0]` has the error. New cards appear in `new_units[].unit_id`.

## Output File Formats

**`Decks/CARDS`** — `<count> <rarity-letter> <name>: <level><stars> <show> <card-type> [<bge>] [<power>] [- <skills>]` where:
- Stars (`*`, `**`) indicate fuse cycles beyond max level (e.g., `6**` = max-fused legendary); see Fusing below
- Show: `FG` `AD` `BB` `KotH` `FT` `Archer` `gen` (generic cross-show)
- Card type: `PC` (power card / combo, has Combo Mastery), `item` (base single-show card), `char` (character card)
- BGE: the card's battleground-effect trait(s), e.g. `musical`, `toy`, `artistic`, `disguised`; several are joined
  with `/` (`disguised/musical`). Optional: some chars have none, so the field after the card type may be the power.
  A batch of new/maxed cards in the same BGE is notable (that's what `diff-report.sh`'s BGE groups look for).
- Power: the card's power at its current level. The power at max (`6**` etc.) is what counts.
- A name can appear in more than one rarity (e.g. `E` and `L` Cute Witch of the North); those don't fuse together,
  so key cards by name + rarity when counting copies.
- Skills (only shown for fully-fused/max-level PCs, e.g. `6**`): comma-separated skill ids like `pierce, poison, weaken`, separated from power by ` - `

**`Combos/ComboMastery`** — `<cm-level> | <combo-name> | <token-count>` (token count omitted when 0; CM level 0–5).
- The combo name is the PC's name. A combo can share its name with an item (e.g. Artsy Tina), so when looking a
  combo up in the card data prefer the `final_form`/PC entry.
- Upgrade cost in that combo's tokens: 0→1: 5, 1→2: 25, 2→3: 25, 3→4: 35, 4→5: 40; 5 is max.
- One non-combo row, `<n> | Mastery Stone`, is the generic Mastery Stone currency; skip it when parsing levels.

## Fusing

- Levels 1–6 are a tier; within a tier, levelling up costs resources, not card copies.
- Fusing 2 copies of a tier makes 1 copy of the next: 2 plain (`1`–`6`) → `1*`, 2 starred → `1**`.
- Terminology (as in `find-recyclable.sh`): a plain copy is a single, a `*` copy a dual, a `**` copy a quad. A quad
  takes 4 base copies: 4 singles, 2 singles + 1 dual, or 2 duals.
- Max rank per rarity: Epic `5**`, Legendary `6**`, Mythic `7**`. "Maxed" means that top rank, not `6**` for all.

**`Decks/Clash/`**, **`Decks/Melee/`**, **`Decks/Siege/`** — static text files storing named deck configurations for specific game modes (Clash events, Melee, Siege). Manually maintained.
