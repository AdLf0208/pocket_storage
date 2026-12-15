# Pocket Storage — port notes (slice 1: the tier-1 storage unit)

Ported from **Pocket Storage 1.2.5** (`pocketstorage-1.2.5+1.21.1-b3.jar`,
SHA-256 `4c6e052210d74cf6a7b50ad556233d86e4af5e52f0c5f50b19d96d82c70c8303`,
77 entries, kept at `ports/_shared/licence-cache/`) for Minecraft Java 1.21.1 /
NeoForge 21.1.89. **MIT → licence rank 0**; local-only until the maintainer
approves publishing (ARCHITECTURE.md §8). Pin **`1d63e0a5`** (`game.rs`
`64813cf4…`), mixins **`5a64af93…`** (schema 6).

Status: **ported-partial** — slice 1 (the tier-1 unit's own inventory, the two
container gestures and the `/psu` command fallback) and slice 2 (tiers 2–4 and the
jar's three upgrade recipes) are implemented and verified in-game. The gap list at
the end is the rest of the mod.
**Format:** migrated to the flat SDK package (`.hmod`, `api = "0.2"`) on
2026-11-18 — see *Migration to the SDK format* at the end; the behaviour is
unchanged and `runtime.rs` is byte-identical.

**Why this mod now:** it is the rank-0 `content`/`machines` core mod
`precheck-mod.py pocketstorage` offers (jar licence MIT, rank 0, no unported
dependency, no worldgen). `ports/_shared/queue/brief-pocketstorage.md` is the
brief.

## Class + tier and the approach

- **Class:** `content`; **tier:** `machines` (`ports/ledger.csv`,
  `ports/_shared/source-map/atm10-sources.csv`, `horizon/docs/modpacks.md`).
- **Approach from the tier:** a **machines** shape — an item-carried inventory
  (the stack itself is the container) with the tiers' capacities and the
  container interop a machine needs. The pin has no item-container path that can
  hold 255–1,048,575 of one item in a slot (`minecraft:container` caps a slot at
  the item's own stack size, 64/99), so the contents ride a registered item
  component (`pocketstorage:contents`) and the port's own slot arithmetic — the
  same shape upstream uses (`Slots` NBT in the unit's item data).
- **Carry-over vs agent port:** the item model, the shared item texture, the
  lang entries and the tier-1 recipe are carried from the jar
  ([`CONTENT.md`](CONTENT.md), `tools/assemble_content.py`); the item
  declaration, the creative tab, the three `c:` tags, the component, the two
  click gestures and `/psu` are the agent port.

## What the slice does

- **`pocketstorage:psu_1`** (`data/pocketstorage/horizon/item/psu_1.json`, the
  `minecraft:iron_ingot` template with `max_stack_size: 1`), one of the four the
  jar ships. Its model and texture are the jar's own.
- **8 slots of 255** — upstream's `PSUTier.TIER1` (`slots = 8`,
  `capacity = 0xFF = 255`), repeated in its `README.MD` and in the jar's lang
  (`Holds %s different items, up to %s of each.`). Insert tops up the slot
  holding the same item, else takes the first empty slot, else refuses the
  stack; a deposit sends **all but one** of each kind (upstream's `giveItems`
  keeps the kind as the slot's filter); a withdraw only takes a container stack
  whose item the unit **already holds** (upstream's `takeItems`).
- **The gestures**, upstream's own: **sneak + right-click** a container
  deposits, **sneak + left-click** a container withdraws. Plain right-click is
  upstream's screen, which this slice does not carry (gap). The left click is
  cancelled so a withdraw never starts a dig or breaks the container.
- **The contents are the stack's** — the `pocketstorage:contents` component
  (one compound per filled slot, `{slot, id, count}`), so a saved, thrown or
  picked-up unit keeps everything, and an empty unit carries no component at all
  (it stacks like a new one).
- **Only simple items** go in: not another unit, no custom component, no damage
  (upstream's `isItemValid`/`isStandardItem`; the lang says "Only simple
  items(no data) are allowed").
- **`/psu list|put <item> [n]|help`** — a documented extension standing in for
  upstream's screen (`PSUGui`), the only way upstream inserts a *new* kind.
  `put` takes only what the unit can still hold, so nothing is ever dropped.
  Precedent: `akashictome`'s command fallback for its missing picker.

## Hook and helper map

| Hook (API) | Helper | What it does |
|---|---|---|
| `content_root` (raw target) | `embedded_content.rs` | writes the bundle's content half out and adds it to the dev-mod list (AE2 pattern) |
| `component_types` (65) | `component_types.rs` | registers `pocketstorage:contents` before content loads |
| `right_click_block` (21) | `right_click_block.rs` | sneak right click on a container → deposit |
| `left_click_block` (30) | `left_click_block.rs` | sneak left click on a container → withdraw, cancelling the dig |
| `register_commands` (8) | `register_commands.rs` | `/psu list`, `/psu put`, `/psu help` (level 0) |
| `perform_command` (8) | `perform_command.rs` | runs them with the player's state swapped in |
| `server_tick` (44) | `server_tick.rs` | resends the inventory after a held-stack write |

Helpers used: `native_component` / `native_set_component` /
`native_remove_component` (API 65), `native_container_slots` /
`native_extract_item` (API 48), `native_insert_item` (API 20),
`native_max_stack_size` (API 97), `native_acting_player` / `native_acting_id`
(API 21), `native_dimension` (API 48), `native_take_items` / `native_give_items`
(API 9), `native_action_bar` (API 21), `native_feedback` (API 8), `held` /
`held_mut` / `held_slot` / `hand_stack_replaced`, `hub.send_inventory`.
No unstamped hook or draft fragment is named.

## Verification (evidence in `ports/_shared/evidence/pocketstorage/`)

| Step | Log | Result |
|---|---|---|
| TDD red | `tdd-red.log` | `cargo test` **exit 101**, 55 errors: `Contents`, `Tier`, `tier_of`… do not exist yet |
| runtime tests | `evidence/pocketstorage/ladder/horizon-test.log` (`horizon.py test`) | **18 passed**, 0 failed, 1240 filtered out (embedded, `game::pocketstorage::tests`) |
| fmt + clippy | local run | `cargo fmt --check` clean; `cargo clippy --all-targets --locked --offline -- -D warnings` clean; 0 warnings in the staged `check` |
| staged check | `evidence/pocketstorage/ladder/horizon-check.log` | `cargo_exit: 0`, **0 warnings** |
| e2e, content as a dev mod | `e2e.log` | **PASS**, `EXIT:0` — all phases A–H |
| e2e, one file only (`EMBEDDED=1`, no `--dev-mod`) | `e2e-embedded.log` | **PASS**, `EXIT:0`; the bundle wrote its content (3,207 B, byte-identical to `content/pocketstorage.hmod`), and the control leg (same binary, `.horizon-cache` unusable) knows neither id |
| embed fail-capability | `e2e-selftest.log` | `SELFTEST=1` → **FAIL**, `EXIT:1` (the chest was empty as the withdraw promises, the flipped assertion demanded 254) |
| checker | `check-e2e-logs.py pocketstorage --strict` | exit 0, 3 logs |

The e2e's phases (quoted from `e2e.log`):

```
A  the unit item registers and is held
B  a new unit is empty: "pocketstorage:psu_1: 0 of 8 kinds, 0 items, 255 each at most"
C  "/psu put minecraft:diamond 300" → the unit holds 255, 45 stay in the inventory
D  a second kind takes the next slot: 2 kinds, 265 items
E  sneak right-click a chest → the chest holds 254 diamonds + 9 cobblestone,
   the unit keeps one of each
F  sneak left-click the chest → the unit holds 255 + 10 again, the chest is empty,
   the chest still exists (the dig was cancelled)
F2 a chest stack the unit does not hold (16 dirt) stays; a plain diamond deposits nothing
G  the dropped stack still holds {"pocketstorage:contents":[{count:255,…},{count:10,…}]},
   and after the pickup the unit holds 265 items again
H  after a relaunch ("/psu list") the unit still holds 2 kinds of 265 items
```

## Deliverables

| File | Size | SHA-256 | Entries |
|---|---:|---|---:|
| `content/pocketstorage.hmod` | 3,207 B | `36467b325cb4cee40f12a83943231bb3750ecc57087ff9b842e5615debd6b47a` | 11 |
| `pocketstorage.hnmod` (in the port root) | 16,885 B | `78f4226ae1078376d01e7d7d5366df449fd58d1c4bb447b82f43ce21b9ddb38e` | 12 |

The `.hnmod` carries the content half at
`mixins/pocketstorage/data/pocketstorage-content.hmod` (byte-identical to
`content/pocketstorage.hmod`), and `tools/package.py` refuses a stale copy.
Both are reproducible: `tools/package.py` run twice gave the same bytes
(fixed timestamps, sorted entries).

## Gaps (the rest of the mod)

> **Slice 2 closed two of these (2026-11-21):** tiers 2–4 and the upgrade recipes
> are now carried and proven in game — see *Slice 2* below. The list keeps the
> original wording for the record, with the closed items marked.

- ~~**Tiers 2–4** (`psu_2` 16 × 4,095, `psu_3` 32 × 65,535, `psu_4` 64 ×
  1,048,575): only the tier-1 item is carried; the runtime already holds all
  four tiers' numbers, but the items, models/tabs and the upgrade path are not
  shipped.~~ **Shipped in slice 2** (items, rarities, models, tab, upgrade path).
- ~~**The upgrade recipe type** (`pocketstorage:upgrade`, a shaped recipe whose
  `D` is the previous unit, with its `ShapedRecipe.pattern` access transformer):
  the pin has no custom recipe type a port can register, so a tier-2..4 recipe
  cannot be authored yet.~~ **Stale:** at `0a875da` a mod *can* register a crafting
  kind (`CraftingRecipeKind`), so the three upgrade recipes are authored and
  proven in game. See *Slice 2*.
- **The screen** (`PSUGui`/`PSUContainer`): no menu, no 8-slot container view;
  `/psu put|list` is the substitute. The jar's three GUI textures are not
  carried. The pin now has a no-block mod-menu path (`PlayerRef::open_mod_menu`,
  `MenuPart`, `MenuSlotPlace`), so this is the next slice's shape.
- **The tooltip** (`appendHoverText`: the capacity line, the deposit/withdraw
  hints, the advanced-tooltip UUID): not carried, so the item shows only its
  name. (`ItemStack::set_display` is new at `0a875da`; a stored lore line is not
  upstream's computed tooltip and would change the stack's data, so it waits for
  a tooltip hook.)
- **Pickup absorption** (`ItemEntityPickupEvent.Pre` → into a matching slot,
  excess **voided**): the pin's `item_picked_up` is a cancellable hook that
  could do it; not in this slice, so a unit fills only by `/psu put` and the
  withdraw gesture.
- **The unit's UUID, `StorageManager` cache and `/psu open|list|recover`**: not
  carried. They are upstream's bookkeeping for the screen.
- **The recipe book**: the three upgrades are not *displayed* in it. A mod
  crafting kind has no `recipe_book_display` entry in this package, and the
  engine's mod-book path wants `PlacementInfo` per recipe; the recipes craft
  from a grid regardless (`notes.md` § Slice 2, in-game phase J).
- **Sounds** (`SoundEvents.ITEM_PICKUP` on deposit/withdraw), the screen's
  scrolling/buttons, the block-placement feature the README lists as planned.
- **Config**: upstream ships none.
- ~~**The tier-1 recipe and the creative tab are carried but not exercised in
  game**~~: **the tier-1 recipe is crafted in game since slice 2** (phase J); the
  creative tab still needs a screen and remains unverified.

## Deviations (deliberate, all recorded above)

1. The contents live in `pocketstorage:contents` rather than in
   `minecraft:custom_data.Slots`; same durability, but the pin's supported
   component path (and it keeps the stack comparable for stacking).
2. `/psu put|list|help` is a documented extension for the missing screen; it
   only ever moves what fits, so nothing is dropped.
3. A withdraw cancels the dig (`left_click_block`'s cancel), so sneak-clicking a
   chest never breaks it. Upstream's left-click listener does not cancel the
   event (it acts on `LeftClickBlock`), so in creative upstream would break the
   container on a withdraw — the port does not.
4. The deposit targets a container through the **clicked face**, as upstream
   does (`CapHelper.getItemHandler(world, pos, face)`); a withdraw puts the part
   that does not fit back through the same face rather than into the exact slot
   upstream reinserts into.
5. `command` ties the readout to the port's own formatting, so the e2e also
   asserts on the stack's component (`tools/unit_state.py`) — the artefact, not
   just the message.

## Upstream source analysis

- Repo `https://github.com/Flanks255/PocketStorage`, `master` =
  `7257f80fea887b83b74b1730996d170a546fb126` (`gradle.properties`
  `mod_version=1.2.5`, `minecraft_version=1.21.1`, `neo_version=21.1.89` — the
  pack's exact version). The clone was deleted after the notes; the jar stays as
  the licence evidence.
- **The source-map row is wrong**: it names `Gerolmed/PocketStorage`, an
  unrelated Bukkit plugin by `endrealm`. The jar's packages
  (`com/flanks255/pocketstorage`) and its `issueTrackerURL` identify the real
  repository. Recorded in [`FINDINGS.md`](FINDINGS.md).
- Files read for behaviour only (no copy, no translation): `items/PSUTier.java`,
  `items/PocketStorageUnit.java`, `inventory/PSUItemHandler.java`,
  `inventory/PSUData.java`, `inventory/PSUSlot.java`,
  `inventory/StorageManager.java`, `README.MD`. The behaviour extracted is in
  `FINDINGS.md`.

## Commands run (the ladder)

```sh
# runtime (TDD red, then green), fmt and clippy — local slots
ports/tools/build-slot.sh run --job ps-test --port ports/pocketstorage --step test -- cargo test --locked --offline
ports/tools/build-slot.sh run --job ps-fmt  --port ports/pocketstorage --step fmt  -- bash -c 'cargo fmt --all -- --check && cargo clippy --all-targets --locked --offline -- -D warnings'
# staged game (forwards to the second machine)
ports/tools/build-slot.sh run --job ps-stage --port ports/pocketstorage --step stage -- python3 tools/horizon.py stage
ports/tools/build-slot.sh run --job ps-check --port ports/pocketstorage --step check -- python3 tools/horizon.py check
ports/tools/build-slot.sh run --job ps-test  --port ports/pocketstorage --step test  -- python3 tools/horizon.py test
# packaging (content .hmod + one .hnmod)
ports/tools/build-slot.sh run --job ps-pack --port ports/pocketstorage --step package -- env CARGO_INCREMENTAL=0 tools/package.sh
# e2e in one lease (rebuild + scenario)
ports/tools/build-slot.sh e2e --job ps-e2e --port ports/pocketstorage -- tools/e2e.sh
ports/tools/build-slot.sh e2e --job ps-embedded --port ports/pocketstorage -- env EMBEDDED=1 tools/e2e.sh
ports/tools/build-slot.sh e2e --job ps-selftest --port ports/pocketstorage -- env SELFTEST=1 tools/e2e.sh
```

## Review repairs (PR #663, 2026-11-11)

Review: `ports/_shared/horizon-mods/reviews/pr-663-pocketstorage.md` (CHANGES_REQUESTED, 5 items).

| # | Reviewer's item | This job |
|---|---|---|
| 1 | original link is relative `(Flanks255/PocketStorage)` | already absolute in `registry.toml` (orchestrator's earlier pass); re-checked |
| 2 | description truncated ("slots of 255", "upstream's giveItems", ",048,575"), repeated bullets, unmatched bold | **rewritten** from this file: complete tier/slot/capacity text, the deposit/withdraw rules, and the tier 2-4 + upgrade-recipe gaps |
| 3 | artifact not in the registry release/staging path | **orchestrator** — no write access (horizon-mods#686) |
| 4 | **[P1] a withdraw destroys item components** | **fixed** (see below) |
| 5 | **[P2] the distributed archives omit the MIT notice** | **fixed**: `tools/package.py` now writes `mixins/pocketstorage/LICENSE` into the `.hnmod`, and `tools/notice.py` writes `LICENSE` into the embedded `.hmod` |

### [P1] withdraw preserved the stack, not just its id

`support.rs::on_left_click_block` computed the withdraw amount from the item id and
count alone and rebuilt the stored stack from `{id, count}`, so withdrawing an
enchanted, renamed or damaged stack from a chest handed back a **plain** one and the
custom state was gone for good.

`runtime.rs` now has `Contents::withdrawable(item, count, damage, has_extra)`: a stack
that is more than its item id is refused whole and stays in the container, because a
saved slot is one `{id, count}` entry. The glue calls it, counts the refusals and says
so in the action bar. Tests: `a_withdraw_refuses_a_stack_that_is_more_than_its_item_id`
(red before the change: the guard did not exist) plus the existing withdraw tests.

### Packaging

`tools/package.py` adds `LICENSE` (and `LICENSE-NOTICE.md`/`COPYING` when present) at
`mixins/<id>/`, which the bundle reader accepts as a crate text file
(`horizon_mods::index::native::text`) and never compiles; `tools/notice.py` does the
same for the embedded content `.hmod`, whose reader ignores a root `LICENSE*`. Both
runs are byte-identical (two runs, same SHA-256) and `cargo horizon-mod check` passes
on the new bundle.

Artifact: `pocketstorage.hnmod` **19,357 B** `5d9b3502eb8da1b5b2e54274411b296b9831e4ecc4a83458a58d28e90d659373`
(content `pocketstorage.hmod` **4,088 B** `eb24ffe60e2c29534510746b02442afdd9cc65db6507b38e7befddda6b45cb49`).

## Migration to the SDK format (2026-11-18)

Horizon's mod-API merge (#16941, launcher ≥ 0.2.70) retired the `.hnmod` container and the
registry closed this port's submission (#663) with *"republish this as a native `.hmod` with
the SDK from the next Nightly"*. This job migrated the port to the flat SDK package at
nightly **`0b14f8acfd97fa2c750e42795249dcc981178ca4`**, mixins
**`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`** (launcher 0.2.78), and did **not** change the
mod's behaviour.

**The rule of the migration held: `src/runtime.rs` is the old `runtime.rs`, unchanged.**
`cmp` against the retired copy is byte-identical (SHA-256
`5c62f8183819f1ae2550d670b98defb88a6573d2a5addac63dd349769424071b`), and its **19 tests**
passed before any glue was written (`evidence/pocketstorage/sdk-test.log`; the crate now runs
**20**: those 19 plus one for the inventory-slot mapping the new glue needs).

### Files created, carried and deleted

| Action | Path | Note |
|---|---|---|
| created | `horizon-mod.toml` | the one manifest: id/name/version/licence/api/side/capabilities + `[native]` |
| rewritten | `Cargo.toml` | depends on `horizon-mod-api` from `.horizon/sdk/`; `publish = false` |
| created | `src/runtime.rs` | the old `mixins/pocketstorage/runtime.rs`, byte-identical |
| created | `src/lib.rs` | the one `#[mod_api::horizon_mod] impl Hooks` (was `support.rs` + 7 hook helpers) |
| carried | `assets/pocketstorage/**`, `data/**` | the old `content/assets` + `content/data`, byte-identical (`evidence/pocketstorage/content-carried.log`) |
| created | `LICENSE-NOTICE.md` | licence provenance, inside the package |
| rewritten | `README.md` | it ships inside the `.hmod`; the old one described the retired layout |
| created | `.gitignore` | `/target`, `/.horizon`, `/Cargo.lock` (the SDK is fetched, never packed) |
| deleted | `mixins/pocketstorage/` | `horizon-mixin.toml` + `support.rs` + 7 helpers + the embedded content `.hmod` |
| deleted | `content/` | the content half is now `assets/` + `data/` at the package root |
| deleted | `compatibility.json` | the pin is in `horizon-mod.toml`'s `[native]` |
| deleted | `rust-toolchain.toml` | **refused by the build** (`unexpected package path`) |
| deleted | `pocketstorage.hnmod` | superseded |
| retired | `_shared/evidence/pocketstorage/retired-hnmod-0.1.0/` | `mixins/`, `content/`, `compatibility.json`, the `.hnmod` and `rust-toolchain.toml` kept for the record, not for the package |

`tools/` is kept as the previous slice's harness record; `horizon.py`, `package.py/.sh`,
`assemble_content.py`, `notice.py` and `e2e.sh` drive the **retired** staged pipeline and are
not run by this slice (see the gap list: there is no launcher build path on this box).

### Manifest mapping

| Old (`mixins/pocketstorage/horizon-mixin.toml`) | New (`horizon-mod.toml`) |
|---|---|
| `[mod] id = "pocketstorage"` | `id = "pocketstorage"` (also the resource namespace) |
| `[mod] version = "0.1.0"` | `version = "0.2.0"` (a resubmission is a new version) |
| `[mod] priority = 100` | gone (listener order is `#[listener(priority = …)]`, unused here) |
| `[compatibility] horizon_revision = "1d63e0a5…"` | `[native] horizon = "0b14f8ac…"` (exact 40-hex) |
| — | `[native] mixins = "e59da909…"` (was implicit in the mixins checkout) |
| — | `[native] game = "26.3"` |
| `[[module]] runtime` (injected as `crate::game::pocketstorage`) | `src/runtime.rs` + `pub mod runtime` |
| `[[module]] state` (`support.rs`) | the same code as methods/handlers in `src/lib.rs` |
| `[[injection]]` × 6 + `content_root` target | `impl Hooks` methods (one per moment), no plan file |
| content inside the bundle at `data/pocketstorage-content.hmod` | `assets/` + `data/` in the package (nothing embedded) |
| `api = "0.2"` in the content manifest | the one `api = "0.2"` |

### Hook mapping (every old injection, and what it became)

| Old hook (API) | Old helper | SDK equivalent |
|---|---|---|
| `content_root` (raw target) | `embedded_content.rs` | **removed, not mapped**: one flat `.hmod` carries `assets/` and `data/`, so there is no second half to write out, no `native_data!` and no `content_root` cancellation |
| `component_types` (65) | `component_types.rs` | `Hooks::component_types(&RegistrationContext, &mut ComponentTypesEvent)` → `event.types.push(COMPONENT)` |
| `right_click_block` (21) | `right_click_block.rs` | `Hooks::right_click_block(HostSide, &mut RightClickBlockEvent) -> Flow`; the click's player, hand, stack, pos and face come from `event.click` (`BlockClick`), so no `native_acting_player`/`held`/`native_dimension`; the cancel is `Flow::Cancel` + `cancellation_result = Fail` instead of `*canceled = true` |
| `left_click_block` (30) | `left_click_block.rs` | `Hooks::left_click_block(&mut dyn ServerHost, &mut LeftClickBlockEvent) -> Flow`; the acting player is `host.players().acting_player()` |
| `register_commands` (8) | `register_commands.rs` | `Hooks::register_commands(&mut dyn ServerHost, &mut RegisterCommandsEvent)` → `Command::new(usage)` |
| `perform_command` (8) | `perform_command.rs` | `Hooks::run_mod_command(&mut dyn ServerHost, &mut RunModCommandEvent) -> Flow`; the line arrives **parsed** (`CommandInvocation`: literals + typed arguments) instead of raw text |
| `server_tick` (44) + `hub.send_inventory` | `server_tick.rs` | **removed, not mapped**: the hand is written through `LivingRef::set_hand_item`, the game's own equip write, which syncs the inventory itself |

Helper mapping inside the glue:

| Old (`support.rs`) | SDK call |
|---|---|
| `native_component` / `native_set_component` / `native_remove_component` | `ItemStack::get` / `set` / `remove` with a `Component` descriptor (`ContentsComponent`) |
| `native_container_slots` / `native_extract_item` / `native_insert_item` | `LevelRef::capability(host, &ITEMS, pos, Some(side))` → `Capability<dyn ResourceHandler<ItemResource>>`: `size`, `resource`, `amount`, `insert_any`, `insert`, `extract` |
| `native_max_stack_size` | not needed: the handler's `insert` enforces the slot's own limit |
| `native_acting_player` / `native_acting_id` | `host.player(uuid)` (right click), `host.players().acting_player()` (left click), `CommandSource::Player` (command) |
| `native_dimension` | `PlayerRef::level(host)` → `LevelRef` |
| `held` / `held_mut` / `held_slot` / `hand_stack_replaced` | `LivingRef::hand_item` / `set_hand_item` |
| `native_take_items` | `ItemPlace::PlayerSlot { player, slot }` `.extract(host, tx, …)` inside `host.transaction` |
| `native_give_items`, `native_action_bar`, `native_feedback` | `PlayerRef::tell` / `PlayerRef::action_bar` |
| `game.lan` / `hub.send_inventory` | gone (the game syncs a hand write) |

### Gaps after the migration

- **No in-game run of the SDK package.** There is no `horizon-launcher` on this box, so the
  flat package cannot be compiled into a game binary (`horizon-launcher native-build …`) or
  driven by the retired `tools/e2e.sh`; the previous slice's fail-capable e2e
  (`e2e.log`/`e2e-embedded.log`/`e2e-selftest.log`) is what proves the *behaviour*, and this
  job's evidence is the byte-identical runtime with its tests, the byte-identical content,
  `cargo horizon-mod check` and `fits`. The first item of the next slice is a
  launcher-built e2e of this package (and of the hand-write sync, which is now the game's).
- The rest of the behaviour gaps are unchanged from slice 1: tiers 2–4 items and the upgrade
  recipe type, the screen/menu, the tooltip, pickup absorption, the unit's UUID and
  `StorageManager`, sounds. See "Gaps (the rest of the mod)" above.
- A deposit into a container whose handler refuses a kind leaves that kind in the unit (the
  old `native_insert_item` remainder behaved the same); it is not reported per kind, only in
  the moved total.

### Traps this migration hit (keep for the next one)

1. **The build refuses anything outside the package schema**, naming the path:
   `error: unexpected package path: rust-toolchain.toml`, then
   `…: mixins/pocketstorage/runtime.rs`. The retired layout must be *deleted*, not kept
   beside the new one.
2. **`cargo test` needs `.horizon/sdk/`**: the `horizon-mod-api` path dependency does not
   exist until a `cargo horizon-mod` command fetches it; `.horizon/` is gitignored and never
   packed.
3. **`host.items()` does not exist.** Item and living reads are on `Host` itself
   (`host.item_key`, `host.living`, `host.player`, `host.max_stack_size`), while
   `players()`, `commands()` and `levels()` are services. The container helpers
   (`container_size`, `game_extract`, …) are **backend-only**: the public route is the
   capability (`ITEMS` for blocks, `ItemPlace` for places, `ENTITY_ITEMS` for an entity's
   inventory).
4. **`RightClickBlockEvent.click.stack` is the held stack** (a borrow), so a deposit does not
   need a `held()` read; `click.hand` is what the modified stack goes back to.
5. **`RunModCommandEvent.source` is `&CommandSource`** and `PlayerRef` is `Copy`:
   `let CommandSource::Player { player, .. } = *event.source`.
6. **The build packs root files by whitelist**: `horizon-mod.toml`, `Cargo.toml`,
   `Cargo.lock`, `LICENSE`, `LICENSE-NOTICE.md`, `README.md`, `icon.png`, `src/`,
   `assets/`, `data/`, `uses.json`. `notes.md`, `FINDINGS.md`, `CONTENT.md`, `PLAN.md`,
   `VALIDATION.md` and `tools/` are **not** packed — which is why `README.md` had to be
   rewritten (it ships) and `notes.md` did not.
7. **The slot runner runs from the campaign root**: wrap the port in
   `bash -c 'cd ports/pocketstorage && …'`, or it answers
   `could not find Cargo.toml in …/all_the_mods_10_rust_rewrite`.
8. **`build-slot.sh run` forwards to the second box** and fails with
   `cd: /home/deepseek/atm10/pocketstorage: No such file or directory` until the port is
   synced there (`remote-slot.sh`) — `BUILD_LOCAL=1` keeps a first migration local.
9. **A native mod crate has no `log`**: `log::warn!` does not compile. A refused write is
   reported in the player's own line (`… (the unit could not save that)`) instead of a log.
10. **`cargo fmt --all` runs before the check** that matters: an SDK crate formats `src/`
    only, so `cargo fmt --all -- --check` + `cargo clippy --all-targets -- -D warnings` are
    the two gates (both green: `sdk-fmt.log`, `sdk-clippy.log`).
11. **Two different inventory numberings.** `PlayerRef::inventory_slots` counts the armour as
    36..=39 and the off hand as 40 (`Inventory.EQUIPMENT_SLOT_MAPPING`), while
    `ItemPlace::PlayerSlot` wants 100..=103 for the armour and **`-106` for the off hand**.
    Only the main inventory (0..=35) has the same number in both. `/psu put` therefore maps
    0..=35 through and 40 to `-106`, and takes from nothing else (`take_place_of`, with a test
    of its own) — which is exactly the retired `native_take_items`' reach (the 36 main slots
    and the off hand, never the armour). Passing the numbers through unmapped would have
    addressed the armour slots as main-inventory slots 36..=39, which do not exist.

### Verification of this migration

| Step | Command | Log | Result |
|---|---|---|---|
| runtime, byte-identical | `cmp src/runtime.rs retired/mixins/pocketstorage/runtime.rs` | — | identical, SHA-256 `5c62f818…424071b` |
| runtime tests | `cargo test --locked --offline` | `sdk-test.log` | **20 passed**, 0 failed, `EXIT:0` (the 19 runtime tests + 1 for the glue's inventory-slot mapping) |
| the glue test fails when the mapping is wrong | `take_place_of(40)` flipped to `Some(40)`, re-run | `sdk-glue-test-red.log` | **FAILED**, `EXIT:101` (`left: Some(40)`, `right: Some(-106)`); restored, green again |
| formatting | `cargo fmt --all -- --check` | `sdk-fmt.log` | `EXIT:0` |
| lints | `cargo clippy --all-targets -- -D warnings` | `sdk-clippy.log` | `EXIT:0`, 0 warnings |
| build | `cargo horizon-mod build` | `sdk-build.log` | `Built ./target/horizon-mod/pocketstorage.hmod`, `EXIT:0` |
| registry check | `cargo horizon-mod check pocketstorage.hmod` | `sdk-check.log`, `sdk-check-json.log`, `sdk-check-uses.log` | `ok:true`, 28,494 B, `EXIT:0` |
| fits | `cargo horizon-mod fits pocketstorage.hmod` | `sdk-fits.log` | `0b14f8a  made for`, `EXIT:0` |
| content carried | byte-compare against the retired content `.hmod` | `content-carried.log` | every entry `same`, `ALL SAME` |
| package hash | `sha256sum pocketstorage.hmod` | `sdk-sha256.txt` | `5416872e41c7f62d9d4a8fa3fd6da5b482e6c9dc82821c4f03bfda85d034995a` |

**Deliverable:** `pocketstorage.hmod` **28,494 B**
`5416872e41c7f62d9d4a8fa3fd6da5b482e6c9dc82821c4f03bfda85d034995a`, 19 entries
(`horizon-mod.toml`, `Cargo.toml`, `Cargo.lock`, `LICENSE`, `LICENSE-NOTICE.md`,
`README.md`, `src/lib.rs`, `src/runtime.rs`, `uses.json`, 4 `assets/`, 6 `data/`), with the
MIT notice and the provenance note inside.

**Changelog for the resubmission** (verbatim): *"Supersedes #663, closed because Horizon
retired `.hnmod` (#17992). Changes: flat SDK package with `api = "0.2"` and `[native]` pinned
to `0b14f8a`; hooks rewritten as `impl mod_api::Hooks` methods against typed hosts/events
(`right_click_block`, `left_click_block`, `register_commands`, `run_mod_command`,
`component_types`) with the host's `ITEMS` capability and `ItemPlace` for the container and
inventory moves; the embedded-content `content_root` injection and the `server_tick`
inventory resync are gone (one package carries its own assets/data; a hand write is the
game's own equip write); `runtime.rs` and its 19 tests unchanged."*

## Skills

Skills: superpowers/using-superpowers,brainstorming,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices


## Review fixes (2026-11-18) — registry source review #1177

Skills: superpowers/using-superpowers,systematic-debugging,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

File: `var/review-all/1177-pocketstorage.md`. Package **0.2.1**, `pocketstorage.hmod` 26,878 B,
sha256 `d79212c6e573aa6b69a784d77dc1ca0e68bdf30454ec16e32f4514a9bfea62c0`.

1. **`src/lib.rs:230` (sneak-left-click withdraw) and `:169` (deposit) used the sided automation
   capability and bypassed the player-facing lock.** Both paths now ask
   `runtime::container_allows_transfer(container_locked(…))` first: the container's vanilla lock
   (`BlockEntity.lock`, read through the `BlockEntityRef::lock` handle) refuses the transfer with
   *"That container is locked"*, so the unit cannot take from or put into a container its owner
   locked. Pinned by `a_locked_container_refuses_the_transfer_a_player_could_not_make` (unit) and
   by the in-game phase **E2**: a chest given `{lock:{}}` by `data merge block` takes nothing and
   gives nothing, and the unit keeps its contents. `cargo test`: **21 passed**.

**In-game leg.** `ports/tools/launcher-game.sh run pocketstorage` → `PASS` + `E2E EXIT:0`
(`ports/_shared/evidence/pocketstorage-e2e/e2e-launcher.log`); the package-less Nightly fails at the
first id (`…-control.log`, `EXIT:1`). Phase **I** gives a chest `{lock:{…}}` with `data merge
block`: the unit deposits nothing into it and withdraws nothing from it.

## Slice 2 (2026-11-21) — tiers 2–4 and the three upgrade recipes

Skills: superpowers/using-superpowers,brainstorming,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Pin **`0a875da91dbb0fdcb7ba8c42c11341aa229af51a`** (Nightly 2026-11-20) + mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`. Package **0.2.5**, `pocketstorage.hmod`
**40,212 B** `4c9e6b3330d130fc0d859bf796e6689be1857300143c0d9e4586a98a3a3a0971`, 33 entries.

### The slice, and where it came from

Two gap lines of this file, one family:

> **Tiers 2–4** (`psu_2` 16 × 4,095, `psu_3` 32 × 65,535, `psu_4` 64 × 1,048,575): only the
> tier-1 item is carried; the runtime already holds all four tiers' numbers, but the items,
> models/tabs and the upgrade path are not shipped.

> **The upgrade recipe type** … the pin has no custom recipe type a port can register, so a
> tier-2..4 recipe cannot be authored yet.

The second line was **stale, and that is the finding of this slice**: at `0a875da`
`mod_api::CraftingRecipeKind` + `Registrar::register_crafting_recipe_serializer` register a
crafting kind with `decode`/`write`/`matches`/`assemble`/`remaining_items`
(`ports/_shared/sdk/0a875da/crates/horizon-mod-vocab/src/parts/crafting_recipes.rs`), and the
engine loads a recipe whose `type` names it into the crafting table
(`crates/horizon-client/src/crafting/mod_kinds.rs`, `find_with_dimensions` → `Recipe::Mod`).
So upstream's `pocketstorage:upgrade` is expressible **without** a custom recipe type, and the
three upgrades are authored as data.

It fits the `machines` tier: items and recipes are content, and the upgrade rule (which grid,
which tier, what rides onto the result) is the port's own logic, in the pure runtime.

### What it adds

- **`pocketstorage:psu_2` … `psu_4`** — the jar's own model (one shared texture), the tier's
  rarity (`uncommon`, `rare`, `epic`), `max_stack_size: 1`, in the creative tab beside tier 1,
  with the jar's `item.pocketstorage.psu_<n>` names.
- **The upgrade crafting kind** (`pocketstorage:upgrade`): upstream's shaped 3×3 whose centre
  is the previous tier's unit; matching checks every cell (item or tag), and `assemble` builds
  the next tier's unit and copies the old unit's `pocketstorage:contents` onto it with
  `ItemStack::copy_component_from` — the upgraded unit keeps everything it held.
- **The three recipe files** (`tier2..4.json`) in 26.3's ingredient form, plus the two
  convention tags they need (`c:ingots/gold`, `c:gems/diamond`, `c:nether_stars`; `c:chests`
  already existed). Tier 4 is the jar's turned-around shape (pistons in the corners, chests
  above and below, nether stars on the sides).

### Hook and helper map (added to the table above)

| Hook (API) | Glue | What it does |
|---|---|---|
| `register` (`Hooks::register`) | `Mod::register` | resolves the five item ids an upgrade may name (`Registrar::item_key`) and registers the `upgrade` crafting kind |
| `tags_updated` | `Mod::tags_updated` → `refresh_upgrade_tags` | caches the four tags' members, because a craft-time match takes no host and a tag cell must be answered from memory |

Helpers used: `CraftingRecipeKind` / `CraftingRecipeCodec::wire()` / `CraftingGrid` (API of
`0a875da`), `ItemStack::copy_component_from`, `Host::tags()` (`Tags::key` + `Tags::items`),
`ItemStack::new`/`item`.

### TDD (red first, quoted)

`sdk-upgrade-test-red.log` — the six new tests were written before any of the new types existed:

```
error[E0433]: cannot find type `Upgrade` in this scope        (9×)
error[E0433]: cannot find type `PatternCell` in this scope   (15×)
error[E0425]: cannot find function `decode_upgrade` …        (4×)
error: could not compile `pocketstorage` (lib test) due to 35 previous errors
build-slot: released slot 3 (exit 101)
```

Green: `cargo test --offline` → **29 passed, 0 failed** (`sdk-test.log`), the 20 of slice 1
plus 9 for this family: the tier step and its refusals, the pattern match (wrong item, wrong
cell, missing cell, nothing resolved), the tag-cell ask, the three shipped recipes decode, the
three files name the jar's ingredients, the tier-1 file is 26.3's ingredient form, and the kind
value round-trips through `write` → `decode` (`lib.rs`).

### In game (verbatim, `pocketstorage-e2e/e2e-launcher.log`, phase J)

```
== the carried tier-1 recipe crafts in a crafting table ==
  iron + piston + redstone + chest -> {"count": 1, "item": "pocketstorage:psu_1", "slot": 200}
  the unit holds 30 diamonds before the upgrade
== the jar's upgrade pattern makes tier 2 and keeps the contents ==
  gold + piston + chest around psu_1 -> {"components": "{\"pocketstorage:contents\":[{count:30,id:\"minecraft:diamond\",slot:0}]}", "count": 1, "item": "pocketstorage:psu_2", "slot": 200}
== diamonds upgrade tier 2 to 3 ==
  diamond + piston + chest around psu_2 -> {"components": "{\"pocketstorage:contents\":[{count:30,id:\"minecraft:diamond\",slot:0}]}", "count": 1, "item": "pocketstorage:psu_3", "slot": 200}
== nether stars upgrade tier 3 to 4 ==
  piston + chest + nether star around psu_3 -> {"components": "{\"pocketstorage:contents\":[{count:30,id:\"minecraft:diamond\",slot:0}]}", "count": 1, "item": "pocketstorage:psu_4", "slot": 200}
  pocketstorage:psu_4: 1 of 64 kinds, 30 items, 1048575 each at most
== the control: a tier-4 unit is not the tier-1 ingredient ==
  gold + piston + chest around psu_4 -> null
  the tier-4 unit stayed in the grid: the recipe is the tier it declares
craft PASS: … a tier-4 unit in the tier-2 pattern makes nothing
```

Every craft also asserts that the ingredients were **consumed** (inventory counts at 0 and an
empty grid after the take). The control is the same tier-2 pattern with a tier-4 unit in its
centre: no result, the unit stays in the grid and comes back holding its 30 diamonds.
`NEGATIVE=1` flips the "the upgraded unit kept its 30 diamonds" assertion and the run exits 1
(`e2e-launcher-negative.log`), so the family has its own counterfactual beside `SELFTEST=1`.

### Coverage (the jar's families)

| Family (jar) | Status | Proof |
|---|---|---|
| tier 1 item + model + texture | tested | phases A–B (held, readout, component) |
| tiers 2–4 items, models, rarities, tab | tested | phase J (`psu_2`/`psu_3`/`psu_4` crafted, held, readout of tier 4: 64 kinds, 1,048,575) |
| tier-1 recipe (`minecraft:crafting_shaped`) | tested | phase J: crafted in a table, ingredients consumed |
| three upgrade recipes (`pocketstorage:upgrade`) | tested | phase J: each crafted, contents carried, old unit + materials consumed; control refuses the wrong tier |
| the two container gestures | tested | phases E–F, F2, I |
| the unit's contents component (save/drop/relaunch) | tested | phases G, H |
| the screen / menu (`PSUGui`) | not ported | gap (next slice; the pin has `open_mod_menu`/`MenuPart`) |
| the tooltip lines | not ported | gap (`ItemStack::set_display` exists, no tooltip hook) |
| pickup absorption + voiding | not ported | gap (`item_picked_up` is available) |
| recipe-book display of the upgrades | blocked(`PlacementInfo`) | the mod-book path wants placement info per recipe; crafting works without it |
| sounds, UUID/`StorageManager`, block placement | not ported | gap |

### Traps this slice hit (for the next one)

1. **A crafting-table menu needs `--offscreen`, not `--headless`.** The first e2e run died at
   `ctl screen` with `timed out waiting for the game's reply`: a headless client never opens a
   screen. The launch is now `--offscreen` (chisel's and additional_lights' craft phases do the
   same), which also means this leg stays local (the far box has no renderer).
2. **`consumed` must run *after* the take, not before.** The take is what consumes the grid; an
   assert before it reads the full grid and a correct craft looks broken.
3. **`clear @s` between steps deletes the unit an upgrade is about to move.** The upgrade steps
   use `setup(..., clear=False)` and rely on the previous step's consumption assert.
4. **A test can codify a wrong assumption as easily as the code.** The first version of
   `the_upgrade_files_name_the_jars_ingredients` asserted all three upgrades had the same
   corner material — and the generated tier-4 file matched that wrong test, so both agreed and
   the game refused the recipe. The jar's tier 4 is the turned-around shape; the test now
   names each file's three materials from the jar, not from a common assumption.
5. **`fits --build 0b14f8a` is red on a tool false positive** (`type:Item`, from the
   `CommandArgumentValue::Item(stack)` match arm). Proven in
   `ports/_shared/evidence/pocketstorage/fits-other-FALSE-POSITIVE.md`; the same false positive
   is recorded for `extradisks`.

### Verification of this slice

| Step | Command | Log | Result |
|---|---|---|---|
| TDD red | `cargo test` before the types existed | `ports/_shared/evidence/pocketstorage/sdk-upgrade-test-red.log` | **EXIT:101**, 35 errors |
| runtime tests | `cargo test --offline` | `sdk-test.log` | **29 passed**, 0 failed |
| fmt + clippy | `cargo fmt --all -- --check && cargo clippy --all-targets -- -D warnings` | `sdk-clippy.log` | `EXIT:0`, 0 warnings |
| build ×2 | `rm -f Cargo.lock && cargo horizon-mod build` twice | — | **`cmp` identical**, `4c9e6b33…a0971` both |
| registry check | `cargo horizon-mod check pocketstorage.hmod` | `sdk-check.log` | `native-mod, format native-1/0a875da…/e59da90…`, `EXIT:0` |
| fits, own pin | `cargo horizon-mod fits … --build 0a875da` | `sdk-fits.log` | **`0a875da  made for`**, `EXIT:0` |
| fits, older build | `cargo horizon-mod fits … --build 0b14f8a` | `sdk-fits-other.log` | `does not fit` (`EXIT:1`) — the documented **false positive**, proof beside it |
| fits, another build | `cargo horizon-mod fits … --build 6d765e0` | `sdk-fits-other2.log` | the same one-item message, which is how the false positive was confirmed to be build-independent |
| data dialect | `python3 ports/tools/check_261_dialect.py pocketstorage.hmod` | (run output) | 4 recipe files, **every one in the 26.3 dialect** |
| package gate | `python3 ports/tools/verify-sdk-package.py pocketstorage` | — | **1/1**, runtime byte-identical, no `Cargo.lock`, 33 entries |
| in game, package | `launcher-game.sh build pocketstorage` (`Compiling pocketstorage (1 of 1)`) then the leg | `pocketstorage-e2e/e2e-launcher.log` | **PASS + `EXIT:0`**, phases A–J |
| in game, control | the same leg with `GAME=<the unmodded Nightly>` | `pocketstorage-e2e/e2e-launcher-control.log` | **`EXIT:1`** (phase A: the id is unknown) |
| in game, selftest | `SELFTEST=1` | `pocketstorage-e2e/e2e-launcher-selftest.log` | **`EXIT:1`** (phase F's flip) |
| in game, negative | `NEGATIVE=1` | `pocketstorage-e2e/e2e-launcher-negative.log` | **`EXIT:1`** (phase J's contents flip) |
| log checker | `check-e2e-logs.py pocketstorage-e2e --strict` | — | `logs=4 ok=4` |

The delivered `src/lib.rs`, `src/runtime.rs`, `horizon-mod.toml` and `Cargo.toml` are
byte-identical to the tree the launcher built (checked with `unzip -p … | sha256sum`).

**Changelog for the resubmission** (verbatim): *"0.2.5 adds the other three tiers and the jar's
three upgrade recipes, and moves the package to Horizon `0a875da` (Nightly 2026-11-20; mixins
unchanged). New: `pocketstorage:psu_2..4` with the jar's rarities and models; a registered
`pocketstorage:upgrade` crafting kind (the mod-API path that now exists) whose recipes are the
jar's shaped 3×3 patterns, each producing the next tier while carrying the previous unit's
`pocketstorage:contents` onto it; `c:ingots/gold`, `c:gems/diamond` and `c:nether_stars` tags.
The tier-1 recipe is now exercised in game, and the three upgrades are crafted in a table with
their ingredients consumed and the unit's 30 diamonds preserved across 1→2→3→4; a unit of the
wrong tier in a pattern makes nothing."*

## Recut to pin 11cd443 + the PSUGui menu (2026-12-13)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** + mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`. Package **0.2.6**,
`pocketstorage.hmod` **47,689 B** `ae5ccf783038a9363f03d3b71ea0450423e357dd6bb9cb7adeae61aae249df34`,
33 entries (was 0.2.5, 40,212 B, `4c9e6b33…a0971` at retired `0a875da`).

### Repin gate (first, logged in `evidence/pocketstorage/repin-gate-census.txt`)

- Slot status first: 5/5 running, no pocketstorage lease or waiter — nothing to adopt, nothing duplicated.
- `dispatch-gate.py`: MIT ok, OURS on main → Update only. `licence-gate.py`: MIT dispatchable.
  `precheck-mod.py` exit 3 = continuation slice (expected). Jar re-cited: `META-INF/neoforge.mods.toml`
  `license="MIT"`, jar SHA-256 `4c6e0522…c8303` — rank 0.
- Census `0a875da` → `11cd443`: strictly additive (hooks 749→819, handles 1795→1930, types
  1656→1834, traits 219→231, functions 63→68); `package_format` 6, `content_api` "0.2", mixins
  rev+patch and toolchain 1.99.1 unchanged. Every symbol `src/lib.rs` used is present at both pins.
  `repin-port.sh --bump none --apply` restaged `.horizon/sdk` (log `repin-11cd443/repin-apply.log`).

### Menu gate, per part

| Part | Verdict |
|---|---|
| `PlayerRef::open_mod_menu` | present, signature unchanged — but see HeldItem below |
| `MenuSlotPlace::HeldItem` backing | **blocked(MenuSlotPlace::HeldItem capacity 99)**: its handler is the game's `ITEM_ITEMS` over `minecraft:container` slots, "no slot past its limit (99, or the item's own when less)". A unit slot holds 255..1,048,575 in `pocketstorage:contents`; that cannot ride a container stack |
| `MenuPart::menu_screen` (client) | present; the blockless route needs a content menu type + client screen (rftoolsstorage measured a server-only window at `0a875da`). Not shipped |
| `ServerHost::open_menu` + `menu_clicked` + `menu_set_items` | **shipped**: chest-rows view, clicks executed by the mod (the enderstorage-pouch shape, proven at this pin) |
| `ItemPart::use_item` | shipped as the plain-use opener (upstream's `use` → `PSUGui`) |
| tier-4 slots 54..63 in the view | **blocked(menu paging beyond 6 chest rows)**: rows cap at 6 (54 slots); slots 54–63 are reachable by `/psu` only |
| pickup absorption (`item_picked_up*`) | gated **open** at both pins, **not implemented this slice** (brief: no scope creep past the screen minimum) — next slice |
| GUI textures | **0 jar-derived bytes**: the jar's `textures/gui/{psugui,oldpsugui,buttons}.png` are not carried; the shipped screen is the engine chest screen, so no regeneration ruling is needed |

### What it adds

- **Plain right-click opens the menu** (`UnitItem` ItemPart on `psu_1..4`; sneaking in air does
  nothing — sneaking on a block stays the deposit gesture), and **`/psu open`** (upstream's own
  command) opens the held unit. `/psu list|put|help` stay.
- **The view**: `rows = ceil(slots/9)` capped at 6; the title is the exact readout
  (`pocketstorage:psu_1: 2 of 8 kinds, 265 items`); slots show the unit's kinds in order. A shown
  count is capped at the item's stack size — the engine conversion refuses a larger count
  (`StackWriteError::CountExceeded`, measured in the pin's `api_values` tests) — while the title
  and the component carry the exact numbers. Recorded deviation.
- **Clicks** (pickup mode only): on a unit slot, the pure `menu_click_plan` decides — empty cursor
  withdraws one stack at most (upstream's extract cap; right-click one), a plain cursor stack
  deposits what the slot has room for (matching slot, or an empty slot's capacity), anything else
  moves nothing; the unit's component is written and the view refreshed with `menu_set_items`
  (the title refreshes on the next open — recorded). On a player slot, vanilla pickup against the
  cursor is executed. Quick-move/drag/swap/clone/throw clicks move nothing (gap).
- The window registry (`OPEN_MENUS`) binds `(player, window) → inventory slot of the unit`;
  `menu_closed` forgets it. A refused unit write puts the cursor stack back.

### TDD (red first)

`repin-11cd443/sdk-menu-test-red.log`: with the slice's tests written and no menu types yet,
`cargo test` failed to compile (47 errors: `menu_click_plan`, `MenuMove`, `menu_title`…),
`EXIT:101`. The `/psu open` parse test was likewise red first (no `Action::Open`, `EXIT:101`).
Green after: **34 passed** (29 carried + 5 menu: rows, view projection, withdraw cap, deposit
rules, title), plus the parse assertion inside the command test.

### Ladder (`repin-11cd443/` logs; forwarded first, BUILD_LOCAL unset)

| Step | Result |
|---|---|
| unit | `sdk-test.log` — 34 passed, `EXIT:0` |
| fmt + clippy | `cargo fmt -p pocketstorage -- --check` clean; clippy `-D warnings` `EXIT:0`, 0 warnings |
| build ×2 | byte-identical, `ae5ccf78…df34` both (`cmp` clean) |
| check | `native-mod, format native-1/11cd443…/e59da90…`, 47,689 B, `EXIT:0` |
| fits | `11cd443  made for`, `EXIT:0` — **scoped-local**: forwarded fits failed twice on the remote runner (`FITS_EXIT:2`, SDK signature fetch, in `sdk-check-fits.log`) |
| package gate | `verify-sdk-package.py` 1/1; 26.3 dialect check clean (4 recipes) |
| launcher build | `launcher-build.log` — `native-11cd443-0d5149b0e37b built`, `Compiling pocketstorage (1 of 1)` |

The forwarded `cargo horizon-mod build` also failed once before the restage (SDK signature
fetch against the stale `.horizon/sdk`); after `repin-port.sh --apply` restaged it, forwarded
builds are green. Launcher build and the e2e legs are scoped-local (`BUILD_LOCAL=1`): the leg
launches `--offscreen` (a crafting-table/menu leg; the far box has no renderer), so its game
must be built where it runs.

### In game (fresh logs at 11cd443; canonical logs untouched)

`pocketstorage/repin-11cd443/e2e-default.log` (also
`pocketstorage-e2e/e2e-launcher-11cd443.log`): **PASS + EXIT:0**, phases A–H, K, I, J in one run.
Phase K verbatim:

```
menu screen: {"screen":"container","title":["pocketstorage:psu_1: 2 of 8 kinds, 265 items"],"rows":[{"slot":300,"item":"minecraft:diamond","count":64},{"slot":301,"item":"minecraft:cobblestone","count":10}]}
after the withdraw click: {... "carried":{"count":64,"item":"minecraft:diamond"}}
the unit holds 191 diamonds and the inventory gained the withdrawn 64
after the deposit click: {...}
unit: 2 kinds, 265 items (diamonds 255, cobblestone 10)
use-item menu: {"screen":"container","title":["pocketstorage:psu_1: 2 of 8 kinds, 265 items"]}
menu PASS: title and slots exact, one stack withdrawn (255 -> 191) and deposited back (191 -> 255) through menu clicks, inventory exact at both ends
```

Vision: `repin-11cd443/menu-screen.png` (read back after the run) shows the chest screen titled
`pocketstorage:psu_1: 2 of 8 kinds, 265 items`, a diamond stack showing 64 in slot 300 and
cobblestone showing 10 in slot 301, the player inventory below — agreeing with the parsed
screen JSON above.

| Leg | Log | Verdict |
|---|---|---|
| default | `e2e-default.log` | PASS + `EXIT:0` (A–H, K, I, J) |
| menu counterfactual | `e2e-menu-selftest.log` (`MENU_SELFTEST=1`) | FAIL + `EXIT:1` at K (asserts 255, unit holds 191) |
| selftest | `e2e-selftest.log` (`SELFTEST=1`) | FAIL + `EXIT:1` at F |
| negative | `e2e-negative.log` (`NEGATIVE=1`) | FAIL + `EXIT:1` at J |
| control | `e2e-control-11cd443.log` (unmodded game) | FAIL + `EXIT:1` at A (id unknown) |

### Coverage (updated rows)

| Family | Status |
|---|---|
| the screen / menu (`PSUGui`) | **tested** — phase K: opens by `/psu open` and by plain use, title/kinds exact, withdraw 255→191 and deposit 191→255 through clicks, inventory exact both ends; screenshot read back |
| menu-slot backing at full tier counts | blocked(MenuSlotPlace::HeldItem capacity 99); shown counts capped at the item stack size (CountExceeded), exact counts in title + component |
| tier-4 menu slots 54..63 | blocked(menu paging beyond 6 chest rows) |
| non-pickup menu clicks (quick-move/drag/swap/clone/throw) | quick-move OUT tested (phase R, 0.2.13 slice below); quick-move in / drag / clone / throw not ported — gap with reasons; swap upstream-faithful no-op |
| pickup absorption + voiding | not ported — gated open (`item_picked_up*` present), next slice |
| everything else (tiers, recipes, gestures, lock, drop/relaunch) | tested — phases A–J in the same run, unchanged from slice 2 |

**Changelog for the resubmission** (verbatim): *"0.2.6 re-cuts the package to Horizon `11cd443`
(mixins unchanged) and carries the unit's screen: plain right-click or `/psu open` opens the
unit's menu — its kinds shown in slot order under a title with the exact totals, a click takes
one stack out or puts the cursor stack in (one stack per click, as upstream's extract cap), with
`/psu list|put` beside it. Shown counts cap at the item's stack size (the title and the unit
keep the exact numbers); tier-4 slots past the sixth row and non-pickup clicks are not yet
carried. All slice-2 behaviour (tiers, upgrades, gestures, locked containers) is re-proven in
game at the new pin."*

## Pickup absorption (2026-12-13)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** + mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`. Package **0.2.7**,
`pocketstorage.hmod` **50,982 B**
`0853c7c75961701c1be8b6e51229487507b2b172d638f350d3c2c4b532dd432a`, 33 entries
(was 0.2.6, 47,689 B, `ae5ccf78…df34`). Held, not published by this slice
(0.2.6 was just published; the orchestrator appends via the publisher).

### Gate first, per part (`evidence/pocketstorage/pickup-11cd443/gate-pickup.txt`)

Slot status first: 5/5 running, no pocketstorage lease or waiter — nothing to adopt.

Upstream (Flanks255/PocketStorage `@7257f80`, clone re-read for this gate):
`PocketStorage.java:93-105` — the Pre listener stands down while sneaking, while
its own menu is open, and under a pickup delay, then scans inventory slots
0..=35 in order. `PocketStorageUnit.java:89-109` — the first slot holding the
same item and components absorbs (capped at capacity), the ground stack is
zeroed, pickup refused: the excess is **voided**. No matching slot means vanilla
proceeds, so a new kind never fills on pickup.

| Part | Verdict |
|---|---|
| `item_picked_up` (Pre) | present, but blocked(ItemEntityRef::stack in item_picked_up for host player): the pin's own pickup pass lifts dropped items out of the level before asking, so the handle reads no stack (nor delay) for the integrated player. Usable for LAN guests only; not shipped |
| `item_picked_up_post` | **shipped**: whole-stack pickups (creative always takes whole); `original` is handed over explicitly and the entity is lent back while mods hear it |
| `item_picked_up_partial` | **shipped** (same handler): survival partial pickups; the ground remainder starts in `remaining` and is voided with the excess |
| `EntityRef::discard` | present, not needed: `*remaining = None` empties the entity and the engine removes it |
| unit write + loose extraction | **shipped**: `write_unit_slot` (menu-proven) and `ItemPlace::PlayerSlot` extraction in a transaction (`/psu put`-proven), with rollback |
| `ItemPart::tooltip` | present at 11cd443; deferred (below) |

Recorded deviation: upstream absorbs in Pre, this port in post/partial — vanilla
has already added the taken part to the inventory when the notice fires, so the
handler writes the unit first, takes exactly the taken loose plain items back
out, and empties the ground remainder. End states match upstream (unit topped
up, loose inventory unchanged, ground entity gone, excess nowhere); the vanilla
picked-up stat and take sound have already run, where upstream's Pre-cancel
plays its own sound and no stat. Sneaking and an open unit menu leave the
vanilla pickup exactly as landed, upstream's stand-down end state.

### What it adds

- **`Contents::absorb_pickup`** (`src/runtime.rs`): a plain ground stack matching
  a held slot absorbs `min(room, count)` and voids the rest, full slot included
  (voids all, unit unchanged); a non-plain stack, a unit, an empty stack and a
  kind not held all return `None` — left alone. No empty slot ever fills on pickup.
- **`item_picked_up_post` / `item_picked_up_partial`** (`src/lib.rs`): sneak and
  open-menu gates, first unit in inventory 0..=35 (off hand and armour excluded,
  upstream's scan) holding the kind wins, unit written before any extraction,
  a shortfall extracting the loose items rolls the unit back and reinserts.

### TDD (red first)

`pickup-11cd443/sdk-pickup-test-red.log`: the four pickup tests written before
the rule existed — `cargo test` failed to compile (9 errors: `PickupAbsorb` and
`absorb_pickup` not found), `EXIT:101`. Green after: **38 passed** (34 carried +
4 pickup), `sdk-test-final.log`.

### Ladder (`pickup-11cd443/` logs; forwarded first, BUILD_LOCAL unset)

| Step | Result |
|---|---|
| unit | `sdk-test-final.log` — 38 passed, `EXIT:0` |
| fmt | forwarded `--check` diffs (3 spots) applied locally, then forwarded `--check` clean (`sdk-fmt.log`, `EXIT:0`) |
| clippy | `-D warnings` `EXIT:0`, 0 warnings (`sdk-clippy.log`); the stale generated `Cargo.lock` (0.2.6) was removed after the bump, so test/clippy ran offline without `--locked` |
| build ×2 | byte-identical, `0853c7c7…432a` both (`cmp` clean, `sdk-build1.log`/`sdk-build2.log`) |
| check | `native-mod, format native-1/11cd443…/e59da90…`, 50,982 B, `EXIT:0` (`sdk-check.log`) |
| fits | `11cd443  made for`, `FITS_EXIT:0` — **forwarded** this time (`sdk-check-fits.log`); no scoped-local fits was needed |
| package gate | `verify-sdk-package.py` 1/1; 26.3 dialect check clean (4 recipes) |
| launcher build | `launcher-build.log` — `native-11cd443-c0d1df198c82 built`, `Compiling pocketstorage (1 of 1)`, 0.2.7. Scoped-local (`BUILD_LOCAL=1`): the legs launch `--offscreen` |

### In game (fresh logs; canonical logs untouched, copies in `pocketstorage-e2e/`)

`pickup-11cd443/e2e-default.log`: **PASS + EXIT:0**, phases A–H, K, L, I, J in one
run. Phase L verbatim:

```
arranged: unit 250/255 diamonds, loose diamonds in inventory: 47
ground after the pickup: entities=0 count=0 loose diamonds=47 (before 47)
voided arithmetic: 64 dropped - 5 absorbed - 0 loose delta - 0 on the ground = 59 voided
ground emeralds under the delay: entities=1 count=64 first={"id":102,"item":{"count":64,"item":"minecraft:emerald"},...}
under its pickup delay the kind-not-held stack stays on the ground, exact: 1 entity of 64 emeralds, unit unchanged
ground emeralds after the touch: entities=0 loose emeralds=64 (before 0)
without the delay vanilla took the kind-not-held stack into the inventory (64 exact) and the unit absorbed and voided none of it
pickup PASS: unit 250/255 + dropped 64 diamonds -> unit 255 parsed exact, ground entity gone parsed (0 entities, 0 count), loose inventory unchanged so 59 voided
```

Vision: `pickup-11cd443/menu-screen.png` (read back after the default run) shows
the chest screen titled `pocketstorage:psu_1: 2 of 8 kinds, 265 items`, a diamond
stack showing 64 in slot 300 and cobblestone showing 10 in slot 301, the player
inventory below — agreeing with the parsed screen JSON of phase K in the same run.

| Leg | Log | Verdict |
|---|---|---|
| default | `e2e-default.log` | PASS + `EXIT:0` (A–H, K, L, I, J) |
| pickup selftest | `e2e-pickup-selftest.log` (`PICKUP_SELFTEST=1`) | FAIL + `EXIT:1` at L (asserts 250, unit holds 255) |
| selftest | `e2e-selftest.log` (`SELFTEST=1`) | FAIL + `EXIT:1` at F |
| menu selftest | `e2e-menu-selftest.log` (`MENU_SELFTEST=1`) | FAIL + `EXIT:1` at K |
| negative | `e2e-negative.log` (`NEGATIVE=1`) | FAIL + `EXIT:1` at J |
| control | `e2e-control-11cd443.log` (unmodded game) | FAIL + `EXIT:1` at A (id unknown) |

Copies in `evidence/pocketstorage-e2e/` as `e2e-launcher-11cd443-pickup*.log`;
the canonical logs are untouched. `fail()`'s verdict-in-tail restatement is
preserved and visible in every FAIL leg.

### Coverage (updated rows)

| Family | Status |
|---|---|
| pickup absorption + voiding | **tested** — phase L: 250/255 + dropped 64 -> 255 parsed, ground entity gone parsed (0 entities, 0 count), loose inventory unchanged so 59 voided (arithmetic asserted); kind-not-held under pickup delay stays on the ground exact (1 entity, 64), without delay goes to the inventory only (64), unit unchanged both times. The partial-pickup hook shares the handler and the pure rule is unit-tested; the in-game leg is creative (whole pickups), so a survival partial pickup is code-covered, not separately proven in game |
| menu-slot backing at full tier counts | blocked(MenuSlotPlace::HeldItem capacity 99) — **unchanged, not retried** |
| tier-4 menu slots 54..63 | blocked(menu paging beyond 6 chest rows) — **unchanged, not retried** |
| the tooltip lines | not ported — `ItemPart::tooltip` present at 11cd443, deferred to the next slice (pickup minimum first) |
| everything else (tiers, recipes, gestures, lock, menu, drop/relaunch) | tested — phases A–K, I, J in the same run, unchanged from the recut slice |

**Changelog for the resubmission** (verbatim): *"0.2.7 adds pickup absorption:
picking up an item the carried unit already holds puts what fits straight into
that slot and voids the excess (250 of 255 diamonds plus a dropped 64 reads 255,
the ground stack gone, 59 voided), while a kind the unit does not hold is left
to vanilla pickup exactly as before. Sneaking and an open unit menu stand the
absorption down, as upstream's listener does. All earlier behaviour (tiers,
upgrades, gestures, locked containers, menu) is re-proven in game at pin
11cd443."*

## Tooltip lines (2026-12-13)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** + mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`. Package **0.2.8**,
`pocketstorage.hmod` **52,652 B**
`962223f3c7046c55798eb4775034e96bb0226252b64fdd8b03ebc854146a9b19`, 33 entries
(was 0.2.7, 50,982 B, `0853c7c7…432a`). Held, not published by this slice
(0.2.7 was just published as PR #2074; the orchestrator appends via the publisher).

### Gate first, per part (`evidence/pocketstorage/tooltip-11cd443/gate-tooltip.txt`)

Slot status first: 4/5 running, no pocketstorage lease or waiter — nothing to adopt.

Upstream (`PocketStorageUnit.java:63-87` @7257f80, clone re-read for this gate):
`appendHoverText` is **shift-gated** — with Shift down it adds the capacity line
(`Holds %s different items, up to %s of each.`), `info2`/`info3` (the pickup line
split in two), and the deposit/withdraw hints; without Shift only
`Press <Shift> for info.`; with advanced tooltips (F3+H) and a UUID on the stack,
`ID: <first 8 chars>`. Jar lang exact text is cited in the gate log.

| Part | Verdict |
|---|---|
| capacity + hints + pickup lines, shift-gated | **shipped** — `ItemPart::tooltip` present; `TooltipEvent { stack, lines }` carries no flag, but the same `ClientHost` exposes `modifiers()` (SHIFT bit, the betteradvancedtooltips pattern at this pin), so the gating is faithful |
| advanced `ID:` UUID line | **not carried**: the port stores no unit UUID (only `pocketstorage:contents`), and `TooltipEvent` has no `advanced` flag (the global `item_tooltip` does, but has no state to show). Recorded as not-carried state, not retried |
| ctl hover | no tooltip-text command exists; hover is `scroll-at X Y 0` (pure cursor move) to the centre of the slot's parsed `ctl ui` bounds, `key shift down/up` held around it, `screenshot` under `--offscreen` |

### What it adds

- **`runtime::tooltip_lines(item, shift_down)`**: no lines for a non-unit; the
  `Press <Shift> for info.` prompt without Shift; with Shift, the tier's exact
  capacity line (`Holds 8 different items, up to 255 of each.` at tier 1), the
  two pickup lines, and both sneak-click hints, for all four tiers.
- **`UnitItem::tooltip`** (`src/lib.rs`): Shift read from `host.modifiers()`
  each frame the tooltip shows; lines pushed in upstream's gray.

### TDD (red first)

`tooltip-11cd443/sdk-tooltip-test-red.log`: the three tooltip tests written
before the rule existed — `cargo test` failed to compile (8 errors:
`tooltip_lines` not found), `EXIT:101`. Green after: **41 passed** (38 carried
+ 3 tooltip), `sdk-test-final.log`.

### Ladder (`tooltip-11cd443/` logs; forwarded first, BUILD_LOCAL unset)

| Step | Result |
|---|---|
| unit | `sdk-test-final.log` — 41 passed, `EXIT:0` |
| fmt | forwarded `cargo fmt -p pocketstorage -- --check` clean, `EXIT:0` (`sdk-fmt.log`; a forwarded `--all` check only diffed the SDK's own generated `build.rs` under the remote toolchain) |
| clippy | `-D warnings` `EXIT:0`, 0 warnings (`sdk-clippy.log`) |
| build ×2 | byte-identical, `962223f3…a9b19` both (`sdk-build1.log`/`sdk-build2.log`, `cmp` clean) |
| check | `native-mod, format native-1/11cd443…/e59da90…`, 52,652 B, `EXIT:0` (`sdk-check-fits.log`) |
| fits | `11cd443  made for`, `FITS_EXIT:0` — **forwarded** |
| package gate | `verify-sdk-package.py` 1/1; 26.3 dialect check clean (4 recipes) |
| launcher build | `launcher-build.log` — `native-11cd443-8d25cb555ed8 built`, `Compiling pocketstorage (1 of 1)`, 0.2.8. Scoped-local (`BUILD_LOCAL=1`): the legs launch `--offscreen`. One retry was needed after torchmaster's native-build held the launcher lock |

### In game (fresh logs; canonical logs untouched, copies in `pocketstorage-e2e/`)

`tooltip-11cd443/e2e-default.log`: **PASS + EXIT:0**, phases A–H, K, L, M, I, J
in one run. Phase M verbatim (abridged):

```
arranged: unit in hotbar slot 0, plain diamonds in hotbar: 52
inventory screen: {"screen":"inventory","hotbar":[{"slot":0,"item":"pocketstorage:psu_1","count":1},{"slot":1,"item":"minecraft:diamond","count":5}]}
hover points (parsed ui bounds): unit slot-0 at 141 187, diamond slot-1 at 159 187
tooltip-box dark pixels: unit(shift)=599007 noshift=588294 diamond(shift)=567665
tooltip PASS: shift-held unit hover draws a strictly larger tooltip box than the plain diamond hover (parsed geometry, screenshots taken), and the no-shift unit hover draws the smaller prompt box; exact wording read from the PNGs after the run
```

Vision (all three PNGs read back after the run, in `tooltip-11cd443/shots/`):
`tooltip-unit.png` shows the inventory with the unit slot hovered and the
tooltip — `Pocket Storage Unit Tier: 1`, `Holds 8 different items, up to 255 of
each.`, `Automatically absorbs like items`, `on pickup, voids excess.`,
`Sneak right-click a chest to deposit contents.`, `Sneak left-click a chest to
withdraw matching contents.` — exactly the jar's lines. `tooltip-diamond.png`
(Shift still held, plain diamond slot) shows only `Diamond`: neither the
capacity line nor either hint. `tooltip-noshift.png` shows the name and only
`Press <Shift> for info.`. The three observations agree with the parsed
geometry and the pixel differential in the same run; no disagreement.

| Leg | Log | Verdict |
|---|---|---|
| default | `e2e-default.log` | PASS + `EXIT:0` (A–H, K, L, M, I, J) |
| tooltip selftest | `e2e-tooltip-selftest.log` (`TOOLTIP_SELFTEST=1`) | FAIL + `EXIT:1` at M (diamond box 568435 px vs unit 600909 px) |
| selftest | `e2e-selftest.log` (`SELFTEST=1`) | FAIL + `EXIT:1` at F |
| menu selftest | `e2e-menu-selftest.log` (`MENU_SELFTEST=1`) | FAIL + `EXIT:1` at K |
| pickup selftest | `e2e-pickup-selftest.log` (`PICKUP_SELFTEST=1`) | FAIL + `EXIT:1` at L |
| negative | `e2e-negative.log` (`NEGATIVE=1`) | FAIL + `EXIT:1` at J |
| control | `e2e-control-11cd443.log` (`CONTROL=1`) | control leg: unmodded game knows no unit id, then the full run PASS + `EXIT:0` |

Copies in `evidence/pocketstorage-e2e/` as `e2e-launcher-11cd443-tooltip*.log`;
the canonical logs are untouched. `fail()`'s verdict-in-tail restatement is
preserved and visible in every FAIL leg.

### Coverage (updated rows)

| Family | Status |
|---|---|
| tooltip lines (capacity, pickup, deposit/withdraw hints, shift prompt) | **tested** — phase M: shift-held unit hover screenshot read-opened shows tier 1's exact capacity line `Holds 8 different items, up to 255 of each.` and both hints (plus the two pickup lines); plain diamond hover under the same Shift shows only `Diamond`; no-shift unit hover shows only `Press <Shift> for info.`; parsed ui bounds + tooltip-box pixel differential asserted in-script |
| advanced-tooltip `ID:` UUID line | not carried — no unit UUID state exists on the stack (recorded in the gate log); `TooltipEvent` also carries no `advanced` flag |
| pickup-handler Pre route | blocked(ItemEntityRef::stack in item_picked_up for host player) — **unchanged, not retried** |
| menu-slot backing at full tier counts | blocked(MenuSlotPlace::HeldItem capacity 99) — **unchanged, not retried** |
| tier-4 menu slots 54..63 | blocked(menu paging beyond 6 chest rows) — **unchanged, not retried** |
| everything else (tiers, recipes, gestures, lock, menu, pickup, drop/relaunch) | tested — phases A–L, I, J in the same run, unchanged from the pickup slice |

**Changelog for the resubmission** (verbatim): *"0.2.8 adds the unit's tooltip
lines: hovering a unit with Shift held shows its exact capacity line (tier 1:
Holds 8 different items, up to 255 of each.), the pickup-absorption line, and
the sneak-click deposit/withdraw hints, while without Shift it shows only
Press Shift for info, as upstream does. All earlier behaviour (tiers, upgrades,
gestures, locked containers, menu, pickup absorption) is re-proven in game at
pin 11cd443."*

## Unit UUID + advanced-tooltip ID line (2026-12-13)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-review,rust-port

Pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** + mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`. Package **0.2.9**,
`pocketstorage.hmod` **56,466 B**
`76ea82b5cda761a499a10b9919a432494dd7c406ed534aadafad99dd6db84a15`, 33 entries
(was 0.2.8, 52,652 B, `962223f3…a9b19`). Held, not published by this slice
(0.2.8 was just published as PR #2094; the orchestrator appends via the publisher).

### Gate first, per part (`evidence/pocketstorage/uuid-11cd443/gate-uuid.txt`)

Slot status first: 5/5 running, no pocketstorage lease or waiter — nothing to adopt.

Upstream (Flanks255/PocketStorage `@7257f80`, shallow clone re-read for this
gate, deleted after): `PocketStorage.java:52` registers the persistent,
network-synchronized `pocketstorage:psu_uuid` UUID component;
`PocketStorageUnit.getData :204-226` is the lazy mint — keep an existing
UUID, else mint `UUID.randomUUID()` onto the stack — and every use path goes
through it, so a crafted/given/looted unit carries none until first use.
`UpgradeRecipe.assemble :42-49` copies the source unit's UUID onto the
upgrade result when present. `appendHoverText :80-87` adds
`ID: <first 8 chars>` (gray italic) after the shift/prompt lines when
advanced tooltips are on and a UUID is present. Drop/pickup/save keep the
component, hence the identity.

| Part | Verdict |
|---|---|
| `pocketstorage:uuid` component register | **shipped** — `Hooks::component_types` push, the `pocketstorage:contents` pattern; value is the canonical UUID string tag (upstream's persistent codec is the 4-int form — recorded deviation, same shape choice as `contents` vs upstream's `Slots` NBT) |
| mint on craft (tier-1 vanilla recipe) | `prepare_item_craft` **blocked(prepare_item_craft result not exposed)** (its event carries no result and the dispatch returns early when one exists); `item_crafted` is listen-only with a borrowed stack. Shipped instead through `ItemPart::inventory_tick` — the lazy-`getData` equivalent: a crafted/given/looted unit mints on its first inventory tick |
| mint/preserve on upgrade | **shipped** — `UpgradeKind::assemble` copies the uuid component from the centre unit (`copy_component_from`), minting when the source never minted |
| mint on give / first use | **shipped** — `inventory_tick`, plus ensure-on-write in `write_contents`/`write_unit_slot` (`/psu put`, gestures, menu, pickup writes) |
| advanced `ID:` line via global `Hooks::item_tooltip` | **shipped** — `ItemTooltipEvent.advanced` is the F3+H flag; the line inserts at `1 + part-lines` (name + this mod's `ItemPart` lines), upstream's exact position before component/advanced lines, clamped to the list. Gray; upstream's italic cannot be carried (the style type is not exported at the `mod_api` root) — recorded deviation |
| preservation (drop/pickup/relaunch, ticks) | **shipped** — the component rides the stack like `contents`; the mint never overwrites a valid existing UUID |
| `StorageManager` by-UUID commands (`/psu open|list|recover <uuid>`) | not ported — contents ride the stack here, there is no world registry of units; `/psu open` opens the held unit. Next slice (below) |
| legacy `custom_data` UUID migration | not carried — this port never shipped a unit with a `custom_data` UUID, so no such stack exists to migrate |

Recorded deviations: the component id is `pocketstorage:uuid` (the port's
own name, as `contents` already deviates from upstream's `Slots` NBT, not
upstream's `psu_uuid`); the stored form is the canonical string, not
UUIDUtil's int-array codec; the ID line is gray without upstream's italic.

### What it adds

- **`pocketstorage:uuid`** (`src/lib.rs` `UuidComponent`): registered beside
  `contents`, networked with the stack.
- **Mint**: `UnitItem::inventory_tick` writes a fresh UUID into a carried
  unit's slot (transaction edit, the porter pattern) when it has none;
  `ensure_uuid` in both stack-write helpers covers every mod write path;
  upgrade `assemble` copies-or-mints. Entropy is wall-clock nanos folded
  with a process counter and pid (`runtime::uuid_from_entropy` forces the
  version-4/variant nibbles).
- **The line**: `runtime::advanced_id_line` + `id_line_insert_index`;
  `Hooks::item_tooltip` inserts `ID: <first 8>` for a unit under advanced
  tooltips, and nothing for any other item or without advanced.

### TDD (red first)

`uuid-11cd443/sdk-uuid-test-red.log`: the four UUID tests written before the
rules existed — `cargo test` failed to compile (17 errors:
`uuid_from_entropy`, `advanced_id_line`, `uuid_or_mint`… not found),
`EXIT:101`. Green after: **45 passed** (41 carried + 4 UUID),
`sdk-test-final.log`. The mint test also asserts the version/variant
nibbles after the first game run caught a wrong variant mask
(`0xc << 62` sets bits 65–64, measured in game as a `…-f028-…` fourth
group) — fixed to `0x3`/`0x2` at bits 63–62.

### Ladder (`uuid-11cd443/` logs; forwarded first, BUILD_LOCAL unset)

| Step | Result |
|---|---|
| unit | `sdk-test-final.log` — 45 passed, `EXIT:0` |
| fmt + clippy | forwarded `cargo fmt -p pocketstorage -- --check` clean; clippy `-D warnings` `EXIT:0`, 0 warnings (`sdk-fmt.log`, `sdk-fmtclippy2.log`) |
| build ×2 | byte-identical, `76ea82b5…4a15` both (`sdk-build1.log`/`sdk-build2.log`, 56,466 B) |
| check | `native-mod, format native-1/11cd443…/e59da90…`, 56,466 B, `EXIT:0` (`sdk-check-fits.log`) |
| fits | `11cd443  made for`, `FITS_EXIT:0` — **forwarded** |
| package gate | `verify-sdk-package.py` 1/1; 26.3 dialect check clean (4 recipes) |
| launcher build | `launcher-build.log` — `native-11cd443-a7f0c30f82f3 built`, `Compiling pocketstorage (1 of 1)`, 0.2.9. Scoped-local (`BUILD_LOCAL=1`): the legs launch `--offscreen`; no launcher-lock retry was needed |

### In game (fresh logs; canonical logs untouched, copies in `pocketstorage-e2e/`)

`uuid-11cd443/e2e-default.log`: **PASS + EXIT:0**, phases A–H, K, L, M, N, I,
J in one run. Phase N verbatim (abridged):

```
unit uuid (parsed from ctl inventory): 0022f30c-2ac1-4ef8-b028-39dfb19a7f04
its first 8 chars: 0022f30c
second unit uuid (parsed): 0022f248-99b4-41f7-a520-17e155cd06e1
distinct per unit, stable across ticks: 0022f30c-… vs 0022f248-…
dropped unit uuid (parsed from the entity): 0022f30c-2ac1-4ef8-b028-39dfb19a7f04
drop/pickup preserved the uuid exactly: 0022f30c-2ac1-4ef8-b028-39dfb19a7f04
advanced_tooltips before (parsed status): false
advanced_tooltips after F3+H (parsed status): true
tooltip-box dark pixels: unit(advanced)=651994 diamond(advanced)=600392 noshift-off=585676
advanced_tooltips restored (parsed status): false
uuid PASS: …
```

Phase J gained the preservation legs, verbatim:

```
the crafted unit minted its uuid (parsed): 0022f23d-e68f-4af3-a449-91e63084f28c
gold + piston + chest around psu_1 -> {"components": "{...\"pocketstorage:uuid\":\"0022f23d-e68f-4af3-a449-91e63084f28c\"}", "count": 1, "item": "pocketstorage:psu_2", "slot": 200}
the tier-2 result slot already carries the source uuid 0022f23d-e68f-4af3-a449-91e63084f28c
diamond + piston + chest around psu_2 -> {… "item": "pocketstorage:psu_3" … same uuid …}
piston + chest + nether star around psu_3 -> {… "item": "pocketstorage:psu_4" … same uuid …}
```

Vision (all read back after the run, in `uuid-11cd443/shots/`):
`tooltip-uuid.png` shows the tier-1 unit hovered (Shift held, advanced on)
with `Holds 8 different items, up to 255 of each.`, both pickup lines, both
sneak hints, then `ID: 0022f30c` verbatim — the exact parsed prefix of the
unit's inventory UUID above — then vanilla's `pocketstorage:psu_1` and
`15 component(s)`. `tooltip-uuid-diamond.png` (advanced still on) shows
only `Diamond`, `minecraft:diamond`, `14 component(s)`: no ID line.
`tooltip-unit.png` (phase M, advanced off) shows the five detail lines and
no ID line. The menu shot agrees with phase K's parsed screen. No
disagreement between vision and the parsed/pixel verdicts.

| Leg | Log | Verdict |
|---|---|---|
| default | `e2e-default.log` | PASS + `EXIT:0` (A–H, K, L, M, N, I, J) |
| uuid selftest | `e2e-uuid-selftest.log` (`UUID_SELFTEST=1`) | FAIL + `EXIT:1` at N (flipped prefix expectation) |
| tooltip selftest | `e2e-tooltip-selftest.log` (`TOOLTIP_SELFTEST=1`) | FAIL + `EXIT:1` at M |
| selftest | `e2e-selftest.log` (`SELFTEST=1`) | FAIL + `EXIT:1` at F |
| menu selftest | `e2e-menu-selftest.log` (`MENU_SELFTEST=1`) | FAIL + `EXIT:1` at K |
| pickup selftest | `e2e-pickup-selftest.log` (`PICKUP_SELFTEST=1`) | FAIL + `EXIT:1` at L |
| negative | `e2e-negative.log` (`NEGATIVE=1`) | FAIL + `EXIT:1` at J |
| control | `e2e-control-11cd443.log` (`CONTROL=1`) | control leg: unmodded game knows no unit id, then the full run PASS + `EXIT:0` |

Copies in `evidence/pocketstorage-e2e/` as `e2e-launcher-11cd443-uuid*.log`;
the canonical logs are untouched. `fail()`'s verdict-in-tail restatement is
preserved and visible in every FAIL leg.

Harness trap kept for the next slice: the legs run as
`eval "$(launcher-game.sh env pocketstorage)"` then
`build-slot.sh run --step e2e -- bash ports/pocketstorage/tools/e2e.sh`;
`build-slot.sh e2e -- … launcher-game.sh run …` instead routes through the
retired `tools/horizon.py` rebuild and dies on the deleted
`compatibility.json` (measured this slice, `EXIT:1`).

### Coverage (updated rows)

| Family | Status |
|---|---|
| unit UUID mint (craft tier-1, give/replace, first use) | **tested** — phase J: the crafted tier-1 unit's uuid parsed from `ctl inventory` is canonical; phase N: an `item replace`d unit mints on tick, a second unit mints a different one (both parsed exact) |
| UUID preservation (upgrade, drop/pickup, ticks, `/psu put`) | **tested** — phase J: the tier-2 result slot carries the source uuid before the take, tiers 3–4 keep it parsed exact, `/psu put` keeps it; phase N: drop entity and re-pickup keep it parsed exact, later ticks never re-mint |
| advanced-tooltip `ID:` line | **tested** — phase N: F3+H parsed flip (`ctl status` false→true→false), advanced unit hover screenshot read-opened shows `ID: 0022f30c` verbatim over the unit after the hint lines, plain diamond hover shows no ID line; advanced-off unit hover (phase M) shows no ID line |
| tooltip lines (capacity, pickup, hints, shift prompt) | **tested** — phase M, unchanged, in the same run |
| by-UUID commands (`/psu open|list|recover <uuid>`, `StorageManager`) | not ported — no world unit registry (contents ride the stack); next slice |
| pickup-handler Pre route | blocked(ItemEntityRef::stack in item_picked_up for host player) — **unchanged, not retried** |
| menu-slot backing at full tier counts | blocked(MenuSlotPlace::HeldItem capacity 99) — **unchanged, not retried** |
| tier-4 menu slots 54..63 | blocked(menu paging beyond 6 chest rows) — **unchanged, not retried** |
| `prepare_item_craft` mint | blocked(prepare_item_craft result not exposed) — recorded in the gate; the tick mint covers craft observably |
| everything else (tiers, recipes, gestures, lock, menu, pickup, drop/relaunch) | tested — phases A–M, I, J in the same run, unchanged from the tooltip slice |

**Changelog for the resubmission** (verbatim): *"0.2.9 adds the unit UUID:
each unit carries a pocketstorage:uuid component minted on craft, give or
first use and kept across upgrades, drop and pickup, and advanced tooltips
show ID: plus its first 8 characters over the unit — never over a plain
item. The crafting legs now assert the crafted tier-1 unit mints a UUID
and every upgrade result carries the source unit's UUID unchanged. All
earlier behaviour (tiers, upgrades, gestures, locked containers, menu,
pickup absorption, tooltip lines) is re-proven in game at pin 11cd443."*

## By-UUID `/psu open <uuid>` (2026-12-14)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** + mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`. Package **0.2.10**,
`pocketstorage.hmod` **57,841 B**
`e45254c24fc7a027ef21ff6e9ba04c9a149d0f6839acb4cea8893e6e8137f6a2`, 33 entries
(was 0.2.9, 56,466 B, `76ea82b5…4a15`). Held, not published by this slice
(0.2.9 was just published as PR #2094; the orchestrator appends via the publisher).

### Gate first, per part (`evidence/pocketstorage/byuuid-11cd443/gate-byuuid.txt`)

Slot status first: 5/5 running, 17 waiting, no pocketstorage lease or waiter —
nothing to adopt. BUILD_LOCAL unset forwarded FIRST per step for
unit/fmt/clippy/build/check/fits; launcher + e2e scoped-local
`BUILD_LOCAL=1` (`--offscreen` legs; launcher-lock retry precedent from the
tooltip slice — no retry was needed this slice, the launcher build was green
first try).

Upstream (`commands/Open.java` @7257f80, clone re-read for this gate):
permission 1 (`.requires(cs -> cs.hasPermission(1))`), `UUID` string argument,
`UUID.fromString` failure returns 0 silently, world `StorageManager` lookup,
menu title = tier-name literal (`Component.literal(psu.getTier().name)`, e.g.
"Tier 1") over the registry unit's handler, unknown uuid refused with
`pocketstorage.util.invalid_uuid` = "Unknown UUID". The use-item opener
(`PocketStorageUnit.openGUI`) titles its menu with the stack's hover name
instead — upstream's two openers differ; this port's single readout title
(`pocketstorage:psu_1: 1 of 8 kinds, 7 items`) is kept for every opener as
recorded at phase K.

| Part | Verdict |
|---|---|
| command UUID arg parse | **shipped** — pin usage `psu open [uuid:word]`: `word` (letters/digits/`_-.+`) carries a canonical UUID as `CommandArgumentValue::String`; the runtime's `slot_for_carried_uuid` is the pure match (canonical via `is_uuid`, exact against carried uuids) |
| permission | `Command::op(usage, 1)` exists at the pin; upstream's level 1 gates opening *any* world-registered unit. The carried minimum only opens the caller's own inventory — same reach as use-item and the existing level-0 held `/psu open` — so the usage stays level 0 (deviation recorded) |
| carried-stack scan | **shipped** — `PlayerRef::inventory_slots` (already used by `/psu put` and pickup), each unit stack's `pocketstorage:uuid` read; a not-yet-minted unit answers nothing |
| `open_menu` | **shipped, reused verbatim** — `open_unit_menu` with the matched carried slot; the window binding makes menu clicks act on that unit, not the held one |
| unknown/malformed refusal | **shipped** — `tell` "Unknown UUID" (upstream's lang text) and no menu. Deviation: upstream returns silently on an unparseable string; any non-matching string (malformed or unknown) answers "Unknown UUID" here |
| `/psu recover <uuid>`, by-UUID `list` | blocked(no world unit registry) — **unchanged, not attempted** (contents ride the stack; there is no cross-player registry to recover from) |
| upstream root/alias (`pocketstorage`/`ps`) and suggestions | port root stays `/psu` (slice-1 deviation); no suggestion surface at the pin for a word argument |

### What it adds

- **`Action::OpenByUuid { uuid }`** (`src/runtime.rs`): `parse` reads
  `psu open <uuid>` (two arguments is `Unknown`), and
  `slot_for_carried_uuid(requested, carried)` returns the inventory slot of
  the carried unit whose UUID matches exactly — `None` for an unknown,
  malformed or uncarried UUID.
- **Glue** (`src/lib.rs`): the usage becomes `psu open [uuid:word]` (the
  no-arg held open keeps working), `action_of` reads the typed string, and
  `open_carried_menu` scans the player's inventory, applies the pure match
  and opens that unit through the phase-K `open_unit_menu` path. No match
  answers `Unknown UUID` and opens nothing. `/psu help` gained the new line.

### TDD (red first)

`byuuid-11cd443/sdk-byuuid-test-red.log`: the by-UUID tests written before
the rule existed — `cargo test` failed to compile (7 errors:
`OpenByUuid`, `slot_for_carried_uuid`, `UNKNOWN_UUID` not found),
`EXIT:101`. Green after: **46 passed** (45 carried + 1 by-UUID, covering the
parse, second-unit match, first-unit match, unknown, malformed, empty
inventory and the refusal text), `sdk-test-final.log`.

### Ladder (`byuuid-11cd443/` logs; forwarded first, BUILD_LOCAL unset)

| Step | Result |
|---|---|
| unit | `sdk-test-final.log` — 46 passed, `EXIT:0` |
| fmt | forwarded `--check` diffs (3 spots) applied, then forwarded `--check` clean (`sdk-fmt2.log`, `EXIT:0`) |
| clippy | one needless-borrow in the new lookup fixed; `-D warnings` `EXIT:0`, 0 warnings (`sdk-clippy2.log`) |
| build ×2 | byte-identical, `e45254c2…6a2` both, 57,841 B (`sdk-build1.log`/`sdk-build2.log`) |
| check | `native-mod, format native-1/11cd443…/e59da90…`, 57,841 B, `CHECK_EXIT:0` (`sdk-check-fits2.log`) |
| fits | `11cd443  made for`, `FITS_EXIT:0` — **forwarded** |
| package gate | `verify-sdk-package.py` 1/1; 26.3 dialect check clean (4 recipes) |
| launcher build | `launcher-build.log` — `native-11cd443-38a3d402222c built`, `Compiling pocketstorage (1 of 1)`, 0.2.10. Scoped-local (`BUILD_LOCAL=1`): the legs launch `--offscreen`; no launcher-lock retry was needed |

### In game (fresh logs; canonical logs untouched, copies in `pocketstorage-e2e/`)

`byuuid-11cd443/e2e-default.log`: **PASS + EXIT:0**, phases A–H, K, L, M, N,
O, I, J in one run. Phase O verbatim:

```
first unit uuid (parsed): 000ebb3e-08a8-44f6-8a39-d79c2b358b2f
second unit uuid (parsed): 000eba7a-779b-47f4-bf31-a19c2e0e999e
two carried units: 000ebb3e-… (10 diamonds) and 000eba7a-… (7 cobblestone), distinct parsed
by-uuid menu screen: {"screen":"container","title":["pocketstorage:psu_1: 1 of 8 kinds, 7 items"],"rows":[{"slot":300,"item":"minecraft:cobblestone","count":7}]}
the by-uuid menu is the second unit's (title and 7-cobblestone slot exact); the held first unit still holds its 10 diamonds parsed exact
refusal (parsed): Unknown UUID
screen after the refusal: {"screen":"playing"}
byuuid PASS: /psu open <second uuid> opened the second unit's menu (parsed title '1 of 8 kinds, 7 items' and its 7-cobblestone slot exact while the held first unit's 10 diamonds stayed parsed untouched), and the unknown uuid was refused with the parsed 'Unknown UUID' line and no menu
```

Vision: `byuuid-11cd443/byuuid-menu-screen.png` (read back after the run)
shows the chest screen titled `pocketstorage:psu_1: 1 of 8 kinds, 7 items`
with a cobblestone stack showing 7 in the first slot and the two units in
the player hotbar below — agreeing with the parsed title/slots above.
`menu-screen.png` (phase K) shows the `2 of 8 kinds, 265 items` title with
the 64-capped diamond and 10-cobblestone slots, also agreeing. No
disagreement between vision and the parsed verdicts.

| Leg | Log | Verdict |
|---|---|---|
| default | `e2e-default.log` | PASS + `EXIT:0` (A–H, K, L, M, N, O, I, J) |
| byuuid selftest | `e2e-byuuid-selftest.log` (`BYUUID_SELFTEST=1`) | FAIL + `EXIT:1` at O (flipped 999-items total) |
| selftest | `e2e-selftest.log` (`SELFTEST=1`) | FAIL + `EXIT:1` at F |
| menu selftest | `e2e-menu-selftest.log` (`MENU_SELFTEST=1`) | FAIL + `EXIT:1` at K |
| pickup selftest | `e2e-pickup-selftest.log` (`PICKUP_SELFTEST=1`) | FAIL + `EXIT:1` at L |
| tooltip selftest | `e2e-tooltip-selftest.log` (`TOOLTIP_SELFTEST=1`) | FAIL + `EXIT:1` at M |
| uuid selftest | `e2e-uuid-selftest.log` (`UUID_SELFTEST=1`) | FAIL + `EXIT:1` at N |
| negative | `e2e-negative.log` (`NEGATIVE=1`) | FAIL + `EXIT:1` at J |
| control | `e2e-control-11cd443.log` (`CONTROL=1`) | control leg: unmodded game knows no unit id, then the full run PASS + `EXIT:0` |

Copies in `evidence/pocketstorage-e2e/` as `e2e-launcher-11cd443-byuuid*.log`;
the canonical logs are untouched. The first `UUID_SELFTEST` attempt timed out
waiting for a slot (`EXIT:75`, deep queue) and was re-run with
`BUILD_WAIT_MAX=21600` to the FAIL + `EXIT:1` above; no code changed between them. `fail()`'s verdict-in-tail restatement is
preserved and visible in every FAIL leg.

### Coverage (updated rows)

| Family | Status |
|---|---|
| by-UUID open of a carried unit | **tested** — phase O: two carried units with distinct parsed UUIDs (from `ctl inventory` components) and distinct exact contents (10 diamonds / 7 cobblestone); holding the first, `ctl chat "/psu open <second uuid>"` opens a container menu whose parsed title (`1 of 8 kinds, 7 items`) and slot (300: cobblestone ×7, no diamond) are the second unit's, the first unit's 10 diamonds parsed untouched after close, by-UUID menu screenshot read-opened agreeing |
| unknown-UUID refusal | **tested** — phase O: a well-formed UUID no carried unit holds is refused with the parsed `Unknown UUID` chat line and `ctl screen` stays `playing` (no menu) |
| `/psu recover <uuid>` (uncarried unit) | blocked(no world unit registry) — **unchanged, not attempted** |
| by-UUID `list`, upstream root/alias/suggestions | not ported — same registry gap / slice-1 root deviation |
| pickup-handler Pre route | blocked(ItemEntityRef::stack in item_picked_up for host player) — **unchanged, not retried** |
| menu-slot backing at full tier counts | blocked(MenuSlotPlace::HeldItem capacity 99) — **unchanged, not retried** |
| tier-4 menu slots 54..63 | blocked(menu paging beyond 6 chest rows) — **unchanged, not retried** |
| `prepare_item_craft` mint | blocked(prepare_item_craft result not exposed) — **unchanged, not retried** |
| everything else (tiers, recipes, gestures, lock, menu, pickup, tooltip, UUID, drop/relaunch) | tested — phases A–N, I, J in the same run, unchanged from the UUID slice |

**Changelog for the resubmission** (verbatim): *"0.2.10 adds the by-UUID
open: `/psu open <uuid>` opens a carried unit by its UUID — the menu over
that unit's exact contents, not the held unit's — and an unknown UUID is
refused with Unknown UUID and no menu. All earlier behaviour (tiers,
upgrades, gestures, locked containers, menu, pickup absorption, tooltip
lines, unit UUIDs) is re-proven in game at pin 11cd443."*

## By-UUID menu clicks + `/psu list <uuid>` (2026-12-14)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-review,rust-port

Pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** + mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`. Package **0.2.11**,
`pocketstorage.hmod` **58,490 B**
`35d1f8f1acd84e62f1ae91a8e14e86db16496ec55605c3a9cb9563efcbee8722`, 33 entries
(was 0.2.10, 57,841 B, `e45254c2…6a2`). Held, not published by this slice
(0.2.10 was just published as PR #2122; the orchestrator appends via the
publisher).

### Gate first, per part (`evidence/pocketstorage/byuuidclicks-11cd443/gate-byuuidclicks.txt`)

Slot status first: 5/5 running, 20 waiting, no pocketstorage lease or waiter —
nothing to adopt. BUILD_LOCAL unset forwarded FIRST per step for
unit/fmt/clippy/build/check/fits; launcher + e2e scoped-local
`BUILD_LOCAL=1` (`--offscreen` legs). `BUILD_WAIT_MAX=21600` was set for slot
waits from the start, per the by-UUID slice's exit-75 rerun precedent — no
exit-75 occurred this slice and no rerun was needed.

Upstream (`commands/List.java` @7257f80, clone re-read for this gate):
upstream `/psu list` is NOT a by-UUID readout. It requires permission 1,
lists the world `StorageManager` registry (`HashMap<UUID,PSUData>`, a
SavedData): `[ ]` when empty, else per unit a separator, the UUID's first 8
chars with first/last accessed player and timestamps (`PSUData.Metadata`),
and clickable `[Open]` / `[Recover]` links (`/ps open <uuid>`,
`/ps recover <uuid>`). Its only subcommands are `firstOpenedBy <player>` and
`lastOpenedBy <player>`. No contents totals anywhere. This port's held
`/psu list` is already a recorded slice-1 deviation; a by-UUID list over the
carried scan is the carried-minimum extension of that readout (the same
shape by-UUID open took last slice), not upstream syntax. The registry-list
format itself stays blocked(no world unit registry).

| Part | Verdict |
|---|---|
| by-UUID click routing | **shipped already, proven this slice** — `OPEN_MENUS` records `(player, window) -> carried slot` at open (`record_open`, `open_unit_menu`); `on_menu_clicked` resolves the slot by that record (`open_slot`) and `unit_menu_click` reads/writes `unit_at_slot`/`write_unit_slot` at the recorded slot. The held stack is never read on this path, so a by-UUID window binds unit B, not held unit A — slot-record identity is the discrimination |
| carried scan for list | **shipped** — `carried_unit_for_uuid` (extracted from `open_carried_menu`, one scan for both by-UUID commands): `inventory_slots` + `pocketstorage:uuid` reads, pure `slot_for_carried_uuid` match |
| `/psu list <uuid>` readout | **shipped** — usage `psu list [uuid:word]` (word carries a canonical UUID as `CommandArgumentValue::String`); `list_lines_of` formats any named stack with the held list's exact lines; unknown/malformed answers `Unknown UUID`, opens nothing, writes nothing. Deviation: upstream list requires permission 1; the carried minimum only ever reads the caller's own inventory, so the usage stays level 0, as held list and by-UUID open already are |
| upstream registry list (`firstOpenedBy`/`lastOpenedBy`, access metadata, Open/Recover links) | blocked(no world unit registry) — audit-only, not shipped |
| `/psu recover <uuid>` | blocked(no world unit registry) — **unchanged, not attempted** |

### What it adds

- **`Action::ListByUuid { uuid }`** (`src/runtime.rs`): `parse` reads
  `psu list <uuid>` (a second argument is `Unknown`), reusing
  `slot_for_carried_uuid` for the discrimination. No new click code: the
  phase-K click path now has its by-UUID in-game proof.
- **Glue** (`src/lib.rs`): usage `psu list [uuid:word]` beside the held
  form, `action_of` reads the typed string, `list_carried_lines` formats
  the matched carried stack, and the carried scan is one helper
  (`carried_unit_for_uuid`) shared with `open_carried_menu`. `/psu help`
  gained the list-by-UUID line.

### TDD (red first)

`byuuidclicks-11cd443/sdk-byuuidclicks-test-red.log`: the list-by-UUID test
written before the variant existed — `cargo test` failed to compile
(1 error: `no variant named ListByUuid`), `EXIT:101`. Green after:
**47 passed** (46 carried + 1 list-by-UUID: parse with/without uuid, extra
argument refused, second-unit match, unknown matches nothing),
`sdk-test.log`.

### Ladder (`byuuidclicks-11cd443/` logs; forwarded first, BUILD_LOCAL unset)

| Step | Result |
|---|---|
| unit | `sdk-test.log` — 47 passed, `EXIT:0` |
| fmt | forwarded `--check` clean, `EXIT:0` (`sdk-fmt.log`) |
| clippy | `-D warnings` `EXIT:0`, 0 warnings (`sdk-clippy.log`) |
| build ×2 | byte-identical, `35d1f8f1…722` both, 58,490 B (`sdk-build1.log`/`sdk-build2.log`, `cmp` clean) |
| check | `native-mod, format native-1/11cd443…/e59da90…`, 58,490 B, `CHECK_EXIT:0` (`sdk-check-fits.log`) |
| fits | `11cd443  made for`, `FITS_EXIT:0` — **forwarded** with `--build <pin>` (`sdk-fits-forwarded.log`); the first unpinned attempt resolved the default nightly and failed `FITS_EXIT:2` (remote SDK asset error in `sdk-check-fits.log`); scoped-local pinned fits also green (`sdk-fits-local2.log`) |
| package gate | `verify-sdk-package.py` 1/1; 26.3 dialect check clean (4 recipes) |
| launcher build | `launcher-build.log` — `native-11cd443-2a339b5ba73b built`, `Compiling pocketstorage (1 of 1)`, 0.2.11. Scoped-local (`BUILD_LOCAL=1`): the legs launch `--offscreen`; no launcher-lock retry was needed |

### In game (fresh logs; canonical logs untouched, copies in `pocketstorage-e2e/`)

`byuuidclicks-11cd443/e2e-default.log`: **PASS + EXIT:0**, phases A–H, K, L, M,
N, O, P, I, J in one run. Phase P verbatim:

```
second unit before the click (parsed): {"pocketstorage:contents":[{count:7,id:"minecraft:cobblestone",slot:0},{count:5,id:"minecraft:dirt",slot:1}],"pocketstorage:uuid":"003fd5d7-…"}
first unit before the click, held (parsed): {"pocketstorage:contents":[{count:10,id:"minecraft:diamond",slot:0}],"pocketstorage:uuid":"003fd493-…"}
by-uuid clicks menu screen: {"screen":"container","title":["pocketstorage:psu_1: 2 of 8 kinds, 12 items"],"rows":[{"slot":300,"item":"minecraft:cobblestone","count":7},{"slot":301,"item":"minecraft:dirt","count":5}]}
the second unit's parsed component dropped by exactly the withdrawn 7-cobblestone stack: {…cobblestone 7, dirt 5…} -> {"pocketstorage:contents":[{count:5,id:"minecraft:dirt",slot:1}],…}
the held first unit's parsed component is byte-identical untouched: {"pocketstorage:contents":[{count:10,id:"minecraft:diamond",slot:0}],…}
list line (parsed): pocketstorage:psu_1: 1 of 8 kinds, 5 items, 255 each at most
list slot line (parsed): - slot 1: minecraft:dirt x5
list refusal (parsed): Unknown UUID
screen after the list refusal: {"screen":"playing"}
byuuidclicks PASS: …
```

Vision: `byuuidclicks-11cd443/byuuidclicks-menu-screen.png` (read back after
the run) shows the chest screen titled `pocketstorage:psu_1: 2 of 8 kinds, 12
items` with cobblestone showing 7 and dirt showing 5 in the first two slots
and the two units in the player hotbar below — agreeing with the parsed
title/slots above. `byuuid-menu-screen.png` (phase O) and `menu-screen.png`
(phase K, `2 of 8 kinds, 265 items`) likewise agree. No vision/parsed
disagreement.

| Leg | Log | Verdict |
|---|---|---|
| default | `e2e-default.log` | PASS + `EXIT:0` (A–H, K, L, M, N, O, P, I, J) |
| byuuidclicks selftest | `e2e-byuuidclicks-selftest.log` (`BYUUIDCLICKS_SELFTEST=1`) | FAIL + `EXIT:1` at P (flipped 999 total; unit totals 5) |
| selftest | `e2e-selftest.log` (`SELFTEST=1`) | FAIL + `EXIT:1` at F |
| menu selftest | `e2e-menu-selftest.log` (`MENU_SELFTEST=1`) | FAIL + `EXIT:1` at K |
| pickup selftest | `e2e-pickup-selftest.log` (`PICKUP_SELFTEST=1`) | FAIL + `EXIT:1` at L |
| tooltip selftest | `e2e-tooltip-selftest.log` (`TOOLTIP_SELFTEST=1`) | FAIL + `EXIT:1` at M |
| uuid selftest | `e2e-uuid-selftest.log` (`UUID_SELFTEST=1`) | FAIL + `EXIT:1` at N |
| byuuid selftest | `e2e-byuuid-selftest.log` (`BYUUID_SELFTEST=1`) | FAIL + `EXIT:1` at O |
| negative | `e2e-negative.log` (`NEGATIVE=1`) | FAIL + `EXIT:1` at J |
| control | `e2e-control.log` (`CONTROL=1`) | control leg: unmodded game knows no unit id, then the full run PASS + `EXIT:0` |

Copies in `evidence/pocketstorage-e2e/` as `e2e-launcher-11cd443-byuuidclicks*.log`;
the canonical logs are untouched. `fail()`'s verdict-in-tail restatement is
preserved and visible in every FAIL leg.

### Coverage (updated rows)

| Family | Status |
|---|---|
| by-UUID menu clicks (carried units) | **tested** — phase P: holding unit A (10 diamonds, parsed), `ctl chat "/psu open <B uuid>"`, clicking B's cobblestone slot withdraws exactly that stack (B parsed 12 -> 5 dirt-only, loose cobblestone +7) while A's parsed component is byte-identical untouched; by-UUID clicks menu screenshot read-opened agreeing |
| `/psu list <uuid>` (carried units) | **tested** — phase P: post-click `ctl chat "/psu list <B uuid>"` answers B's exact parsed totals (`1 of 8 kinds, 5 items, 255 each at most`, `- slot 1: minecraft:dirt x5`); unknown UUID refused parsed (`Unknown UUID`, screen `playing`, both units' components unchanged) |
| upstream registry list format (`firstOpenedBy`/`lastOpenedBy`, access metadata, Open/Recover links) | blocked(no world unit registry) — audit-only in the gate log; contents ride the stack and no access metadata is tracked |
| `/psu recover <uuid>` (uncarried unit) | blocked(no world unit registry) — **unchanged, not attempted** |
| pickup-handler Pre route | blocked(ItemEntityRef::stack in item_picked_up for host player) — **unchanged, not retried** |
| menu-slot backing at full tier counts | blocked(MenuSlotPlace::HeldItem capacity 99) — **unchanged, not retried** |
| tier-4 menu slots 54..63 | blocked(menu paging beyond 6 chest rows) — **unchanged, not retried** |
| `prepare_item_craft` mint | blocked(prepare_item_craft result not exposed) — **unchanged, not retried** |
| everything else (tiers, recipes, gestures, lock, menu, pickup, tooltip, UUID, by-UUID open, drop/relaunch) | tested — phases A–O, I, J in the same run, unchanged from the by-UUID slice |

**Changelog for the resubmission** (verbatim): *"0.2.11 proves the by-UUID
menu clicks and adds `/psu list <uuid>`: a click in a menu opened by UUID
moves that unit's contents (its cobblestone stack out, the held unit
byte-identical), `/psu list <uuid>` reads a carried unit's exact totals by
its UUID, and an unknown UUID is refused for both open and list with no
menu and no state change. All earlier behaviour (tiers, upgrades, gestures,
locked containers, menu, pickup absorption, tooltip lines, unit UUIDs,
by-UUID open) is re-proven in game at pin 11cd443."*

## Menu title refresh after click moves (2026-12-14)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-review,rust-port

Pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** + mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`. Package **0.2.12**,
`pocketstorage.hmod` **60,648 B**
`3f3017e2cc6f48d38f3de03859bcd5b4bd3d27cef8871bfbea6ea9b95df79bbc`, 33 entries
(was 0.2.11, 58,490 B, `35d1f8f1…722`). Held, not published by this slice
(0.2.11 was just published as PR #2126; the orchestrator appends via the
publisher). Version 0.2.12 verified unused before the bump.

### Gate first, per part (`evidence/pocketstorage/titlerefresh-11cd443/gate-titlerefresh.txt`)

Slot status first: 5/5 running, 5 waiting, no pocketstorage lease or waiter
and no orphan pocketstorage process — nothing to adopt, no leg duplicated.
BUILD_LOCAL unset forwarded FIRST per step for unit/fmt/clippy/build/check/
fits (queue saturated locally, so compiles forward, per the queue-placement
ruling); launcher + e2e scoped-local `BUILD_LOCAL=1` (`--offscreen` legs).
`BUILD_WAIT_MAX=21600` was set for slot waits from the start, per the
by-UUID slices' exit-75 rerun precedent — no exit-75 occurred this slice.

Upstream title semantics (recorded at the by-UUID gate): upstream's menus
title with a tier-name literal (by-UUID open) or the stack's hover name
(use-open), never totals, and nothing re-titles on a click. This port's
title is the exact readout, so refreshing it after a move is the port's own
recorded deviation to fix ("the title refreshes on the next open", recut
slice; phase P's post-click screen still titled pre-click totals).

| Part | Verdict |
|---|---|
| `ServerHost::open_menu` + `MenuReplace::InPlace` | **present and sufficient**: SDK `host/menus.rs:8-27` and `item/menu.rs:46-60` — InPlace changes title and rows without the client centring the mouse; `hooks/notes.rs:1320` "A title changes only this way" |
| `menu_set_items` title behaviour | keeps the title by design (`host/menus.rs:43-52`: "the title, the cursor and the screen stay") — the deviation's mechanism, now only the fallback |
| cursor on re-open | **the load-bearing constraint**: pin `native_menus.rs:85-112` + `lan_actions/menus.rs:424-475` — any re-open server-closes the old window and `guest_carried_back` puts the cursor stack into the inventory. A naive re-open would dump the just-withdrawn stack off the cursor (phase K asserts it there), so the refresh lifts the carried stack off the old cursor first and restores it onto the new menu's cursor |
| window bookkeeping | new window id per re-open; the old window's `menu_closed` (queued by `container_closed`, dispatched after the click) forgets only the old `(uuid, window)` row, so recording the new window synchronously is safe |
| title readback | `ctl screen` `.title[]?.text` (harness phases K/P/O; pin `docs/horizon-ctl-commands.md:40`) — parsed exact, still-open |
| `/psu recover <uuid>` | blocked(no world unit registry) — **unchanged, not attempted** |

### What it adds

- **`runtime::title_refresh`** (`src/runtime.rs`): the pure decision —
  `ReopenInPlace { title }` with the post-move readout when there is no
  carried stack or it fits its item's max stack size, else `KeepTitle`
  (the slot-only refresh stands, the carried items never at risk).
- **`refresh_menu` rewrite** (`src/lib.rs`): reads the carried stack, asks
  the plan, lifts the carried stack off the old cursor, re-opens in place
  (`MenuReplace::InPlace`, post-move title + menu items), records the new
  window, restores the carried stack onto the new cursor, then re-sends the
  whole contents once (`menu_set_items`) because the open packet carried
  the pre-restore empty cursor and a native menu's tick sync does not
  re-send the cursor alone. Refused steps fall back without losing the
  carried stack: a short lift goes straight back, a short restore or a
  refused re-open stashes the remainder into the player's inventory
  (`stash_into_inventory`).
- **Harness**: phase K gained still-open title + carried asserts on both
  clicks; new **phase Q** proves the by-UUID withdraw/deposit titles.

First-attempt trap, recorded: without the final whole-contents re-send,
the first default leg re-titled correctly (201 items) but read the cursor
empty — the restore had landed server-side while the client's carried
came from the open packet. The re-send (the pin's
`sendAllDataToRemote` form, whose packet includes the carried stack) is
what carries the restored stack to the screen.

### TDD (red first)

`titlerefresh-11cd443/sdk-titlerefresh-test-red.log`: the three title-refresh
tests written before the rule existed — `cargo test` failed to compile
(8 errors: `title_refresh`/`TitleRefresh` not found), `EXIT:101`, forwarded.
Green after: **50 passed** (47 carried + 3 title-refresh: withdraw-shaped
carried rides to `1 of 8 kinds, 5 items`, deposit-shaped empty cursor to
`2 of 8 kinds, 12 items`, over-max/empty carried keeps the title).

### Ladder (`titlerefresh-11cd443/` logs; forwarded first, BUILD_LOCAL unset)

| Step | Result |
|---|---|
| unit | `sdk-test.log` — 50 passed, `EXIT:0` (re-confirmed in `sdk-build2-testcontaminated.log`: 50 passed) |
| fmt | forwarded `--check` diffs (5 spots) applied, then forwarded `--check` clean (`sdk-fmt2.log`, `EXIT:0`) |
| clippy | `-D warnings` `EXIT:0`, 0 warnings (`sdk-clippy.log`; re-run clean after the trap fix in `sdk-ladder2.log`) |
| build ×2 | byte-identical pure builds, `3f3017e2…9bbc` both, 60,648 B (`sdk-build1.log`/`sdk-build2.log`). Recorded anomaly: one build run in the same remote session right after `cargo test` produced different bytes (62,957 B, `217bc586…`); superseded by the two consecutive pure builds above, identical |
| check | `native-mod, format native-1/11cd443…/e59da90…`, 60,648 B, `CHECK_EXIT:0` (`sdk-check-fits.log`) |
| fits | `11cd443  made for`, `FITS_EXIT:0` — **forwarded** with `--build <pin>` |
| package gate | `verify-sdk-package.py` 1/1; 26.3 dialect check clean (4 recipes) |
| launcher build | shared script first refused exit 5 (the 2026-12-14 launcher pin flip to 7ec3f5b/0.2.109; logged at the head of `launcher-build.log`). Retry via the frozen pre-flip copy `ports/_shared/evidence/securitycraft/launcher-game-11cd443.sh` (the in-flight-11cd443 ruling's sanctioned path, SecurityCraft slice 77 precedent), scoped-local: `native-11cd443-7541494a1872 built`, `Compiling pocketstorage (1 of 1)`, 0.2.12 (`launcher-build2.log`) |

### In game (fresh logs; canonical logs untouched, copies in `pocketstorage-e2e/`)

`titlerefresh-11cd443/e2e-default.log`: **PASS + EXIT:0**, phases A–H, K, L,
M, N, O, P, Q, I, J in one run. Phase Q verbatim:

```
second unit restored before the click (parsed): {"pocketstorage:contents":[{count:7,id:"minecraft:cobblestone",slot:0},{count:5,id:"minecraft:dirt",slot:1}],"pocketstorage:uuid":"003836eb-…"}
title-refresh menu screen: {"screen":"container","title":["pocketstorage:psu_1: 2 of 8 kinds, 12 items"],"rows":[{"slot":300,"item":"minecraft:cobblestone","count":7},{"slot":301,"item":"minecraft:dirt","count":5}]}
still-open menu after the withdraw click: {"screen":"container","title":["pocketstorage:psu_1: 1 of 8 kinds, 5 items"],"rows":[{"slot":301,"item":"minecraft:dirt","count":5}],"carried":{"count":7,"item":"minecraft:cobblestone"}}
still-open menu after the deposit click: {"screen":"container","title":["pocketstorage:psu_1: 2 of 8 kinds, 12 items"],"rows":[{"slot":300,"item":"minecraft:cobblestone","count":7},{"slot":301,"item":"minecraft:dirt","count":5}],"carried":null}
the second unit's parsed component is restored byte-identical: …
the held first unit's parsed component is byte-identical untouched through phase Q: …
titlerefresh PASS: …
```

Phase K gained, verbatim: the still-open title after the withdraw click
reads `2 of 8 kinds, 201 items` with `minecraft:diamond x64` on the cursor,
and after the deposit click `2 of 8 kinds, 265 items` — both without
closing.

Vision (read back after the default run, in `titlerefresh-11cd443/shots/`):
`titlerefresh-menu-screen.png` shows the still-open chest screen titled
`pocketstorage:psu_1: 1 of 8 kinds, 5 items` with only the dirt x5 stack in
the menu slots and the withdrawn cobblestone x7 at the cursor;
`titlerefresh-deposit-menu.png` shows it titled `2 of 8 kinds, 12 items`
with cobblestone x7 and dirt x5 back in their slots and the cursor empty.
`menu-screen.png` (phase K, `2 of 8 kinds, 265 items`, diamond 64-capped +
cobblestone 10) and `byuuidclicks-menu-screen.png` (phase P, `2 of 8 kinds,
12 items`) likewise agree with their parsed titles. No vision/parsed
disagreement.

| Leg | Log | Verdict |
|---|---|---|
| default | `e2e-default.log` | PASS + `EXIT:0` (A–H, K, L, M, N, O, P, Q, I, J) |
| titlerefresh selftest | `e2e-titlerefresh-selftest.log` (`TITLEREFRESH_SELFTEST=1`) | FAIL + `EXIT:1` at Q (flipped 999-items title; actual 5) |
| selftest | `e2e-selftest.log` (`SELFTEST=1`) | FAIL + `EXIT:1` at F |
| menu selftest | `e2e-menu-selftest.log` (`MENU_SELFTEST=1`) | FAIL + `EXIT:1` at K (191 vs flipped 255) |
| pickup selftest | `e2e-pickup-selftest.log` (`PICKUP_SELFTEST=1`) | FAIL + `EXIT:1` at L |
| tooltip selftest | `e2e-tooltip-selftest.log` (`TOOLTIP_SELFTEST=1`) | FAIL + `EXIT:1` at M |
| uuid selftest | `e2e-uuid-selftest.log` (`UUID_SELFTEST=1`) | FAIL + `EXIT:1` at N |
| byuuid selftest | `e2e-byuuid-selftest.log` (`BYUUID_SELFTEST=1`) | FAIL + `EXIT:1` at O |
| byuuidclicks selftest | `e2e-byuuidclicks-selftest.log` (`BYUUIDCLICKS_SELFTEST=1`) | FAIL + `EXIT:1` at P |
| negative | `e2e-negative.log` (`NEGATIVE=1`) | FAIL + `EXIT:1` at J |
| control | `e2e-control.log` (`CONTROL=1`) | control leg: unmodded game knows no unit id, then the full run PASS + `EXIT:0` |

Copies in `evidence/pocketstorage-e2e/` as `e2e-launcher-11cd443-titlerefresh*.log`;
the canonical logs are untouched. `fail()`'s verdict-in-tail restatement is
preserved and visible in every FAIL leg. One recorded tooling note: the
shared launcher script now refuses this briefed 11cd443 package (exit 5,
pin flip); the legs ran through the frozen pre-flip copy above under the
in-flight ruling, so this package names the retired pin until the
orchestrator re-cuts it at 7ec3f5b or rules the frozen append publishable
(SecurityCraft's frozen 0.2.77 was held, not appended, on exactly this
ground).

### Coverage (updated rows)

| Family | Status |
|---|---|
| menu title refresh after a click move | **tested** — phase Q: holding A (10 diamonds parsed), B (7 cobblestone + 5 dirt) opened by UUID, `ctl click-slot` withdraws the cobblestone stack and the still-open parsed title reads `1 of 8 kinds, 5 items` with the stack on the cursor and A's parsed component byte-identical; clicking it back re-titles still-open to `2 of 8 kinds, 12 items`, B's component restored byte-identical, loose cobblestone exact at both ends; phase K's held-unit clicks likewise re-title still-open (201 after withdraw with 64 diamonds carried, 265 after deposit); Q/K/P menu screenshots read-opened agreeing |
| `/psu recover <uuid>` (uncarried unit) | blocked(no world unit registry) — **unchanged, not attempted** |
| upstream registry list format | blocked(no world unit registry) — **unchanged** |
| pickup-handler Pre route | blocked(ItemEntityRef::stack in item_picked_up for host player) — **unchanged, not retried** |
| menu-slot backing at full tier counts | blocked(MenuSlotPlace::HeldItem capacity 99) — **unchanged, not retried** |
| tier-4 menu slots 54..63 | blocked(menu paging beyond 6 chest rows) — **unchanged, not retried** |
| `prepare_item_craft` mint | blocked(prepare_item_craft result not exposed) — **unchanged, not retried** |
| everything else (tiers, recipes, gestures, lock, menu, pickup, tooltip, UUID, by-UUID open/clicks/list, drop/relaunch) | tested — phases A–P, I, J in the same run, unchanged from the byuuidclicks slice |

**Changelog for the resubmission** (verbatim): *"0.2.12 refreshes the menu
title after a click moves items: withdrawing or depositing through the
unit's menu re-titles the still-open window to the new exact totals (the
withdrawn stack stays on the cursor), so the title no longer shows the
pre-click counts until the next open. All earlier behaviour (tiers,
upgrades, gestures, locked containers, menu clicks including by-UUID,
pickup absorption, tooltip lines, unit UUIDs) is re-proven in game at pin
11cd443."*

## Recut to pin 7ec3f5b (2026-12-14)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-review,rust-port

Pin **`7ec3f5b46c2cd06bff377e8080bffef3e7edff19`** + mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (mixins rev and patch unchanged).
Package **0.2.12** (version unchanged, still unpublished), `pocketstorage.hmod`
**60,675 B** `383b4dea9e6817b071b2c09f900dde5c8b1a271e1499a4feb233e175b3c94394`,
33 entries. Before (frozen): **0.2.12, 60,648 B, `3f3017e2…9bbc` @11cd443**
(the previous slice's bytes, finished via the frozen pre-flip launcher copy).
Recut-only: no behaviour change, `src/` untouched (runtime carry-over — the
new-pin compile and 50 tests pass with zero adaptations).

### Gate first, per part (`evidence/pocketstorage/recut-7ec3f5b/gate-recut.txt`)

Queue check first: local slots 5/5 with 15 waiting, so compiles forward
(BUILD_LOCAL unset, bare PATH tool); no pocketstorage lease/waiter or orphan
process to adopt. `BUILD_WAIT_MAX=21600` kept throughout (no exit-75 this
slice; two local steps waited in-turn behind the deep queue).

| Part | Verdict at 7ec3f5b |
|---|---|
| uses census | all **495** frozen uses.json entries present with identical hashes; 0 missing, 0 hash-changed; no hits in the enumerated breaking subset (entity_inside, living_breathe, server_list_ping, scaffolding_collision, GeneralEntityCategory, SceneBlock.light, item_transform) |
| `open_menu` + `MenuReplace::InPlace` | present, signature and docs verbatim (`sdk/7ec3f5b host/menus.rs:8-27`, `item/menu.rs:53-60`) |
| `menu_set_items` title semantics | unchanged (title/cursor/screen stay on the whole-contents form) — fallback intact |
| cursor restore (`guest_carried_back`) | unchanged (pin `lan_actions/menus.rs:442,489`) — lift/restore + whole-contents re-send still necessary and sufficient, re-proven in game below |
| `/psu recover <uuid>` | blocked(no world unit registry) — unchanged, not attempted |

Recut mechanics (manual: `repin-port.sh` is stale at 11cd443): the
`horizon =` line in `horizon-mod.toml` 11cd443→7ec3f5b (Cargo.toml carries
no pin line and is unchanged), stale `.horizon/sdk` deleted so the fetch
stages 7ec3f5b, `tools/e2e.sh` PIN_BIN folder → `horizon-7ec3f5b`.

### Ladder (`recut-7ec3f5b/` logs)

| Step | Result |
|---|---|
| unit | **50 passed** at the new pin — scoped-local AFTER two logged forwarded failures of this exact step (`sdk-test.log`: forwarded SDK absent remotely — the runner's sync excludes `.horizon/`; `sdk-test-local.log` scoped-local green, elevatorid-recut precedent) |
| fmt + clippy | scoped-local with the test step: fmt `--check` clean (`FMT_EXIT:0`), clippy `-D warnings` clean, 0 warnings (`sdk-ladder-local.log`) |
| build ×2 | byte-identical `383b4dea…94394` (60,675 B): two consecutive forwarded pure builds (`sdk-build3.log`/`sdk-build4.log`, cmp clean; forwarded build 1 and the local SDK-staging build already matched). Recorded anomaly, root-caused: a stray `Cargo.lock` in the synced tree gets packed (34 entries, 63,334 B, extra `Cargo.lock` — `sdk-build2.log`); builds here delete it first |
| check | `native-mod, format native-1/7ec3f5b…/e59da90…`, 60,675 B, `CHECK_EXIT:0` — **forwarded** (`sdk-check-fits.log`) |
| fits | full-hash `7ec3f5b  made for`, `FITS_EXIT:0` — **forwarded** |
| package gate | `verify-sdk-package.py` 1/1; 26.3 dialect clean (4 recipes) |
| launcher build | forwarded attempt logged exit 127 (remote relative-path class, `launcher-forwarded.log`); then pin-built override scoped-local (`HORIZON_LAUNCHER_OVERRIDE=…/launcher-pinbuilt-7ec3f5b/horizon-launcher`, override log line present): first attempt exit 10 on a concurrent-build tag race (silentgear's tag won `built_tag`; our `native-7ec3f5b-8a9de816eec5` had built and selected), retry exit 0 via the manifest-match path (`launcher-build.log`). Export verified: `native-mods.json` mods=[pocketstorage 0.2.12 @7ec3f5b…], left_out=[] |

### In game (fresh logs on recut bytes; copies in `pocketstorage-e2e/` as `e2e-launcher-7ec3f5b-recut*.log`)

`recut-7ec3f5b/e2e-default.log`: **PASS + EXIT:0**, phases A–H, K, L, M, N,
O, P, Q, I, J in one run on the override-built game. Phase Q verbatim:

```
still-open menu after the withdraw click: {"screen":"container","title":["pocketstorage:psu_1: 1 of 8 kinds, 5 items"],"rows":[{"slot":301,"item":"minecraft:dirt","count":5}],"carried":{"count":7,"item":"minecraft:cobblestone"}}
still-open menu after the deposit click: {"screen":"container","title":["pocketstorage:psu_1: 2 of 8 kinds, 12 items"],"rows":[{"slot":300,"item":"minecraft:cobblestone","count":7},{"slot":301,"item":"minecraft:dirt","count":5}],"carried":null}
the second unit's parsed component is restored byte-identical: {…cobblestone 7 slot 0, dirt 5 slot 1…}
the held first unit's parsed component is byte-identical untouched through phase Q: {…diamond 10 slot 0…}
titlerefresh PASS: …
```

Phase K still-open titles: `201 items` after the withdraw (carried diamond
x64), `265 items` after the deposit — exact, as at 11cd443.

Vision (read back after the default run, in `recut-7ec3f5b/shots/`):
`titlerefresh-menu-screen.png` titled `pocketstorage:psu_1: 1 of 8 kinds,
5 items` with dirt x5 only and the cobblestone x7 at the cursor;
`titlerefresh-deposit-menu.png` titled `2 of 8 kinds, 12 items` with both
stacks back and the cursor empty; `menu-screen.png` (K, `265 items`) and
`byuuidclicks-menu-screen.png` (P, `12 items`) likewise agree with their
parsed titles. No vision/parsed disagreement.

| Leg | Log | Verdict |
|---|---|---|
| default | `e2e-default.log` | PASS + `EXIT:0` (A–H, K, L, M, N, O, P, Q, I, J) |
| titlerefresh selftest | `e2e-titlerefresh-selftest.log` | FAIL + `EXIT:1` at Q (flipped 999; actual 5) |
| selftest | `e2e-selftest.log` | FAIL + `EXIT:1` at F |
| menu selftest | `e2e-menu-selftest.log` | FAIL + `EXIT:1` at K |
| pickup selftest | `e2e-pickup-selftest.log` | FAIL + `EXIT:1` at L |
| tooltip selftest | `e2e-tooltip-selftest.log` | FAIL + `EXIT:1` at M |
| uuid selftest | `e2e-uuid-selftest.log` | FAIL + `EXIT:1` at N |
| byuuid selftest | `e2e-byuuid-selftest.log` | FAIL + `EXIT:1` at O |
| byuuidclicks selftest | `e2e-byuuidclicks-selftest.log` | FAIL + `EXIT:1` at P |
| negative | `e2e-negative.log` | FAIL + `EXIT:1` at J |
| control | `e2e-control.log` (`CONTROL=1`) | control leg: unmodded game knows no unit id, then the full run PASS + `EXIT:0` |

### Coverage (unchanged behaviour, re-proven)

Every row from the titlerefresh coverage table stands, re-proven on the
recut bytes in the same run: menu title refresh (Q both directions + K),
by-UUID open/clicks/list (O/P), tiers/upgrades (J), gestures + lock (E–F,I),
pickup absorption (L), tooltip + UUID ID (M/N), drop/relaunch (G/H).
Blocked rows unchanged: `/psu recover` and the upstream registry list
blocked(no world unit registry); pickup Pre route
blocked(ItemEntityRef::stack in item_picked_up); menu backing
blocked(MenuSlotPlace::HeldItem capacity 99); tier-4 paging
blocked(menu paging beyond 6 chest rows); `prepare_item_craft` mint
blocked(result not exposed).

**Changelog for the resubmission** (verbatim): *"0.2.12 re-cuts the package
to Horizon 7ec3f5b (mixins unchanged) with no behaviour change: the menu
title refresh after click moves, by-UUID open/clicks/list, tiers and
upgrades, gestures, locked containers, pickup absorption, tooltip lines
and unit UUIDs are all re-proven in game at the new pin."*


## Quick-move out of the unit menu (0.2.13, pin 7ec3f5b, resumed and closed 2026-12-15)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Adoption: the 2026-12-14 session implemented this slice (TDD red `sdk-quickmove-test-red.log` EXIT:101 in `quickmove-7ec3f5b/`), built 0.2.13 twice byte-identical, then stopped mid-e2e with the notes unwritten (`STOPPED.md` there). This session adopted those exact bytes, re-gated at the same pin, and re-proved everything below; no production code changed in the resume.

### Gate (log: `quickmove-resume-7ec3f5b/gate.log`, quoted Next slice verbatim before any edit)

- Licence/dispatch fresh: `licence-gate.py` exit 0 (MIT dispatchable); `dispatch-gate.py` exit 0 (OURS on main — Update route); `precheck-mod.py` exit 3 (continuation slice on an already-ported port, expected).
- Upstream re-verified at Flanks255/PocketStorage 7257f80 (shallow clone read, then deleted): custom-GUI shift-give in `PSUContainer.networkSlotClick` empty-cursor branch (`PSUContainer.java` ~97-111; extract 64, or 1 with ctrl, half-stack right-click, then `giveItemToPlayer`); cap in `PSUItemHandler.extractItem` (`PSUItemHandler.java:161-186`, min of amount, slot count, item max stack); vanilla-menu quick-move-in voids overflow (`PSUContainer.quickMoveStack` :123-134 → `insertItemSlotless` `PSUItemHandler.java:90-123`, allowVoid at :102); SWAP refused (`PSUContainer.java:49-55`); DROP is the SlotKeyPacket path (:57-66), not ClickType.THROW.
- Pin surface: `MenuClickedEvent.mode` is the ClickType id (0 pickup, 1 quick move, 2 swap, 3 clone, 4 throw, 6 pickup-all) per the 7ec3f5b SDK `container_click` doc; `ctl click-slot SLOT shift` emits mode 1. Quick-move OUT is expressible; quick-move IN as upstream writes it is not carried (see defect note); drag/clone/throw have no same-shape surface; mode 2 no-op is upstream-faithful. `/psu recover` stays blocked(no world unit registry).

### Upstream defect not reproduced

Upstream's player-slot quick-move voids whatever does not fit (`allowVoid=true`, `PSUItemHandler.java:102`): shift-clicking a 64-stack into a unit whose matching slot has 5 room left destroys 59. The port does not carry quick-move-in at all this slice rather than reproduce the void; the corrected non-voiding variant (remainder stays in the player slot) is the recorded next slice. Quick-move-out has no such defect (upstream gives the extracted stack to the player whole).

### Landed scope (0.2.13, unchanged bytes from the adopted implementation)

- `src/runtime.rs`: pure `quick_move_out_plan` + `QuickMove` (empty cursor and a filled in-tier slot only; amount = entry count capped at the item max stack and at 64). Unit tests `quick_move_out_takes_one_stack_from_a_filled_slot_with_an_empty_cursor` and `quick_move_out_moves_nothing_for_an_empty_slot_past_the_tier_or_a_loaded_cursor`.
- `src/lib.rs`: mode 1 on a Native unit slot runs `unit_quick_move_out` — merge one stack into the player's inventory, extract only what landed from the component, roll the loose stack back out on a refused unit write, then `refresh_menu` re-titles the still-open menu. Mode 1 on a player slot, and every other non-pickup mode, moves nothing (documented in `on_menu_clicked`).
- `horizon-mod.toml` + `Cargo.toml` at 0.2.13 (verified unused: registry main via GitLab API lists only 0.2.1/0.2.5; no open MR). Package: `pocketstorage.hmod` 61,911 B, sha256 `b393ef1b0baa46cd3cf9b9f10529a59f6b011dbd078e1eb4dfb7d5718f974d65`, pin 7ec3f5b46c.../e59da909....

### Evidence (all in `quickmove-resume-7ec3f5b/` unless named)

| Leg | Form | Verdict |
|---|---|---|
| ladder | `local-pipeline.sh pocketstorage`, queue 3/5 running 0 waiting, all steps **forwarded** (BUILD_LOCAL unset): unit 52 tests, clippy, fmt, build x2, check, fits, verify-sdk-package | PASS, `pocketstorage-pipeline/20261215-111735/` OVERALL PASS |
| GH acceptance | author repo AdLf0208/pocket_storage branch `test/github-actions-pocketstorage` @49d27c9 (exact slice bytes + template workflow adapted: QUICKMOVE_SELFTEST leg), run **49510262357**; logs mirrored at `github-actions-probes/pocketstorage/run-49510262357/` | ladder EXIT:0 x3; e2e `quickmove PASS` + `PASS:` + `EXIT:0`; inverted leg FAIL at R (expected 999, actual 5) `EXIT:1`. Released launcher refused hosted (`calls.json: unknown asset kind "calls"`, native-build EXIT:1) — the workflow's cached runner-built pin launcher retry built `native-7ec3f5b-4d3268ea781a` EXIT:0 |
| local default (vision leg) | released launcher 0.2.110 scoped-local build (forwarded attempt logged exit 127 remote relative-path class; released built direct, no override) + e2e leased; screenshots inside the same run | PASS + `EXIT:0` (`e2e-default.log`, copied to `pocketstorage-e2e/e2e-launcher-7ec3f5b-quickmove-default.log`). Phase R parsed: still-open title `pocketstorage:psu_1: 1 of 8 kinds, 5 items`, rows dirt x5 only, carried null; B component 12 -> 5 dirt-only, loose cobblestone +7; held A byte-identical |
| local quickmove selftest | same leased form, **forwarded** remote direct run | FAIL at R as required (expected `999 items`, actual `1 of 8 kinds, 5 items`) + `EXIT:1` (`e2e-quickmove-selftest-forwarded.log`) |
| local forwarded attempts kept | build-slot `e2e` wrapper forwarded and scoped-local both failed before the scenario: legacy `tools/horizon.py` reads a retired `compatibility.json` this SDK-format port does not carry (`e2e-default-forwarded-failed.log`, `e2e-default-localwrapper-failed.log`) | harness plumbing only; the launcher-game leased form above is the port's sanctioned recipe and its game is the exact 0.2.13 export |

Vision (read back after the local default run, `quickmove-resume-7ec3f5b/shots/`): `quickmove-menu-screen.png` shows the still-open menu titled `pocketstorage:psu_1: 1 of 8 kinds, 5 items` with dirt x5 alone in the unit row, the cobblestone x7 now in the inventory hotbar next to the held unit, and an empty cursor — agreeing with the parsed R assertions. `titlerefresh-menu-screen.png` (phase Q, same run) shows the same title with the withdrawn cobblestone x7 in the inventory. No vision/parsed disagreement.

### Coverage (this slice)

| Family | Status |
|---|---|
| quick-move OUT (mode 1, unit slot, empty cursor) | **tested** — unit tests (cap/empty/loaded-cursor) + phase R in game at both the GH and local legs: cobble stack out exact (B -7 into inventory, title follows, A identical), empty-slot shift-click moves nothing, second kind (dirt) out the same way to an empty unit; QUICKMOVE_SELFTEST inverted EXIT:1 both legs |
| quick-move IN (mode 1, player slot) | not ported — upstream voids overflow (defect above); corrected non-voiding variant is the next slice |
| swap (mode 2) | upstream-faithful no-op (refused upstream at PSUContainer.java:49-55) |
| drag (5) / clone (3) / throw (4) | not ported — upstream gestures are custom-packet paths (networkSlotClick ctrl-extract, SlotKeyPacket DROP), no same-shape menu surface in the chest view |
| `/psu recover` of a unit nobody carries | blocked(no world unit registry) unchanged |
| all earlier families (tiers/recipes/gestures/lock/pickup/tooltip/UUID/by-UUID/title-refresh) | re-proven in the same default run (phases A-Q) both legs |

**Changelog for the resubmission** (verbatim): *"0.2.13 adds quick-move out of the unit menu: shift-clicking a filled unit slot with an empty cursor gives that stack (one at a time) to your inventory, the still-open menu re-titles to the new totals, and the held unit is untouched. Quick-move into the unit, drag, clone and throw clicks remain not carried."*

## Next slice

Quick-move IN (player-slot shift-click), corrected non-voiding: the gap is
the gate verdict above — upstream deposits the clicked player stack into
the unit through `insertItemSlotless(stack, true, true)`
(`PSUContainer.quickMoveStack`, `PSUContainer.java:123-134`) and voids any
overflow past the matching slot (allowVoid, `PSUItemHandler.java:102`),
which the port must not reproduce. It fits the machines tier beside the
quick-move-out path just shipped: same mode-1 click, same component, the
pure plan gains the deposit branch (top up the matching slot or first
empty slot, remainder stays in the player slot). In-game assertion: open
unit B by UUID while holding A, give B a cobblestone slot with exactly 5
room (250/255), shift-click a 64 cobblestone stack from a player slot,
and assert B's parsed component topped up by exactly 5 with the remaining
59 still parsed in that player slot (upstream would have voided the 59),
the still-open title following to the post-move totals and A's parsed
component byte-identical; a `*_SELFTEST=1` flip of the post-move total
fails the leg. Drag/clone/throw stay not carried (custom-packet gestures,
no same-shape surface); `/psu recover` stays blocked(no world unit
registry) unless a registry slice is wanted first.
