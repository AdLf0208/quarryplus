# QuarryPlus — port notes, slice 1 (the Quarry)

Ported from **QuarryPlus 21.1.165** (`Kotori316/QuarryPlus`, **LGPL-3.0-only**),
the exact ATM10 jar `AdditionalEnchantedMiner-1.21.1-neoforge-21.1.165.jar`
(SHA-1 `52ab6b6ea613a3aee334215391fee53aab359a04`); provenance and hashes in
`ports/_shared/carry-work/quarryplus/SOURCE.md`. Upstream behaviour was read
from tag `v21.1.165` (commit `42d30e43c4c941c78666b3a9ff11da596f6cd945`) —
analysis only, no Java code was translated. `FINDINGS.md` lists the files read
and the numbers.

**LOCAL-ONLY** until the maintainer approves publishing (ARCHITECTURE.md §8).
LGPL-3.0-only is **licence rank 1 (copyleft)**: publishable under the same
licence with the complete corresponding source, but the approval is still
required.

**Class + tier:** `content` / **`machines`** (`ports/ledger.csv`; provenance
`ports/_shared/source-map/atm10-sources.csv` row `quarryplus`). Approach per
Horizon's `docs/modpacks.md`: a block entity, an FE capability, an item
container, a server tick and the carried block/item/recipe/lang — **not** a
data-only carry. The queue role is **mechanics, core**.

**Status:** slice 1 implemented and verified in-game on the **retired `.hnmod`**
(2026-11-09). The bundle was then migrated to the **flat SDK package, version
0.2.0** (2026-11-18): same runtime, same behaviour, same carried content, one
`.hmod` — see `## Migration to the SDK format` at the end, which is the current
state (the in-game leg has **not** been re-run at the new pin, so the port stays
`ported-partial`). The Quarry block, a 10,000 FE buffer, a bounded 3 × 3 shaft,
top-down mining at `25 × hardness` FE per block, drops collected into a
nine-slot internal inventory, and the carried content. Frames/markers, the advanced quarry, pump/fluid handling,
enchantments/upgrades, chunk loading and the custom GUI are later slices.

## Behaviour (slice 1)

The pure arithmetic is `runtime.rs`; the world work is the Part and the `impl Hooks` in `src/lib.rs` (the retired bundle kept it in `mixins/quarryplus/support.rs`).

| | Upstream | This port |
|---|---|---|
| energy | `PowerMap.Default.QUARRY.maxEnergy` **10,000 FE**, insert-only | same, `native_block_entity_energy` (API 142), `energy` in the saved compound |
| area | marker/frame `Area`; a plain placement is an 11 × 11 × 5 box whose **9 × 9 interior** is dug | a bounded **3 × 3 × depth** box centred on the quarry; default depth **8** |
| order | one Y layer at a time from the top, serpentine per layer | top layer first, then z, then x (`Area::target`) |
| speed | one state-machine action per tick: head travel (1 FE/block) then break | one block per **4 ticks** (`MINE_TICKS`), the head-travel budget folded into the tick |
| break cost | `hardness × 25 FE` with no enchantments, truncated | `break_cost(hardness)`: **37 FE** for stone (1.5), 0 for hardness 0/NaN, skipped for negative/infinite |
| unbreakable/air/fluid | skipped (fluids only with the pump module) | `cost = None` skips air, water/lava/waterlogged blocks (the `Fluid` fact) and unbreakable blocks |
| drops | fake player + netherite pickaxe through `Block.getDrops`, converted into an unbounded `MachineStorage`; x/z % 3 positions also sweep item entities, XP and chest minecarts | `native_machine_destroy_block(pos, netherite pickaxe, collect = true)` (API @API:machine_breaking@); the rolled drops go into **9 slots** (`drop_plan` merges same item+damage, then empty slots) |
| floor | `DigMinY`: `minBuildHeight + 1` unless set | the configured depth ends the shaft (bounded slice 1) |
| state | `FINISHED, WAITING, … REMOVE_FLUID, FILLER`, `working` block state | `working`/`done` in the readout; the blockstate's `working` property is carried but stays false |
| GUI | custom `GeneralScreenHandler` | a vanilla `minecraft:generic_3x3` menu over the nine slots |

### Hooks (the retired `.hnmod`'s seven injections; the SDK 0.2 mapping is in `## Migration to the SDK format` → *Helper → hook table*)

| Hook (API) | Helper | What it does |
|---|---|---|
| `block_entity` (15/129) | `block_entity.rs` | Gives `quarryplus:quarry` a block entity. |
| `block_entity_ticks` (15) | `ticks.rs` | The quarry ticks on the server. |
| `block_entity_energy` (142) | `energy.rs` | 10,000 FE, all faces insert, none extract. |
| `block_entity_container` (16/17) | `container.rs` | Nine slots, vanilla 3 × 3 menu. |
| `block_entity_tick` (17) | `tick.rs` | One mining tick: skip, advance, break, collect. |
| `register_commands` (8) | `register.rs` | `/quarryplus info\|energy\|area`. |
| `perform_command` (8) | `perform.rs` | The command bodies. |

### Commands (harness controls)

- `/quarryplus info <x> <y> <z>` — FE, `mined N of T`, `working|done`, and the
  inventory summary.
- `/quarryplus energy <amount> <x> <y> <z>` (op 2) — sets the FE buffer.
- `/quarryplus area <x> <y> <z> <radius> <depth>` (op 2) — sets the bounded
  shaft and restarts the scan.

These are the in-game controls the e2e uses; the quarry works without them
(the default area is 3 × 3 × 8). Native commands are typed through
`ctl chat "/…"` because `ctl command` bypasses `perform_command`.

## Slice boundary and gaps

Implemented: the Quarry block, its FE buffer, the bounded top-down shaft, the
per-block FE cost, the nine-slot collected-drop inventory, the commands, and
the carried block/item/recipe/loot/lang/models/textures/pickaxe tag.

1. **Markers landed in 0.2.3–0.2.4 in a bounded subset; frames have not.**
   The normal marker block/item/recipe, `/quarryplus link` bounds adoption
   and first-tick authentic adoption with consumption+refund exist (see the
   frames/markers and authentic-linkage sections), but there is no marker
   block entity or connected status, no flexible/chunk markers, and frame
   construction covers marker-adopted and placement-default areas (0.2.5–
   0.2.7). The placement default is upstream's 11 × 11 × 5 frame / 9 × 9
   interior dug down to the `DigMinY` floor (0.2.7); marker and command
   digs remain bounded by their frames, and the centred 3 × 3 × 8 shaft
   survives only as the `/area` command's shape.
2. **No mining animation.** Upstream moves an animated head at 1 FE/block and
   breaks on arrival; this port charges the whole break at the end of a fixed
   four-tick budget.
3. **Enchantment coefficients landed in 0.2.8; modules have not.** Break
   cost follows upstream's efficiency/unbreaking/fortune/silk formula and
   capacity multiplies by `1 + efficiency` (levels set by
   `/quarryplus enchant`, stored on the block entity — upstream carries them
   as an item component, see the enchantments section). Modules (pump,
   bedrock, filter, repeat-tick, exp), the animated head's efficiency
   travel factor, and the creative variants are not implemented.
4. **No fluids, bedrock, XP, item-entity sweep or chest minecarts.** Fluids are
   skipped (the pump module is absent); the x/z % 3 drop sweep, experience and
   minecart modules are gaps.
5. **The internal inventory is nine slots**, not upstream's unbounded
   `MachineStorage`; a full inventory leaves the overflow out (no overflow
   buffer). The recipe viewer/GUI is the vanilla 3 × 3 menu, not the custom
   screen.
6. **`facing` stays at its default north.** The arrival hook names the block
   id, not the placed state; the carried `orientable_with_bottom` model is
   still loaded. The `working` state is carried but never set, so the idle top
   texture shows.
7. **No chunk loading**, no advanced quarry, no pump, no save-to-item and no
   energy item.
8. **Both recipes are craftable since 0.2.3** (see the frames/markers
   section): the marker recipe landed with the marker, the `c:` convention
   tags are declared with their vanilla members, and both recipes were
   rewritten in 26.3's string-ingredient shape (the carried 1.21 object shape
   was malformed at this pin — every ingredient logged invalid at load).
9. **The carried loot table's `quarryplus:machine_loot_function` is replaced**
   by the vanilla self-drop pool; the quarry item drop is unchanged.
10. `tools/test_template.py`/`test_stage.py` are the inherited template
    fixtures (one injection, one module), not tests of this seven-injection,
    two-module bundle; the real ladder is the evidence.

## Upstream source analysis

- Repository: <https://github.com/Kotori316/QuarryPlus> (LGPL-3.0-only), tag
  `v21.1.165`, commit `42d30e43c4c941c78666b3a9ff11da596f6cd945`; shallow clone
  in `ports/_shared/upstream/quarryplus` (gitignored).
- Files read: `machine/quarry/QuarryEntity.java`, `QuarryBlock.java`,
  `QuarryState.java`, `QuarryStorageHolder.java`, `machine/Area.java`,
  `PowerEntity.java`, `PowerMap.java`, `misc/DigMinY.java`, `WorkResult.java`,
  `neoforge/.../QuarryBlockNeoForge.java`, and the jar's
  `assets/quarryplus/**` + `data/quarryplus/**` +
  `data/minecraft/tags/block/mineable/pickaxe.json`.
- Behaviours extracted: the placement box and the 9 × 9 interior, the
  serpentine top-down dig iterator, the 10,000 FE buffer, the
  `hardness × 25 FE` break cost, the fake-player netherite-pickaxe drops, the
  x/z % 3 sweep, the fluid/bedrock/XP modules, the `working`/`facing` states,
  and the jar's content.
- Where the rewrite differs: the slice boundary and gaps above. No Java code
  was copied or translated; the numbers come from `PowerMap`/`QuarryBlock` and
  the behaviour from reading the state machine.

Skills: superpowers/using-superpowers, brainstorming, writing-plans, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices

## Verification (the retired `.hnmod` bundle)

Pin **`1d63e0a5a37a7a708eb0b32b49bf0dfeb28ed8a9`**, mixins
**`5a64af938ec86b00d53d16a408aabc0038fb3e57`** (schema 6). Every build, test
and e2e ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`,
`--horizon ports/_shared/pins/horizon-1d63e0a`; the e2e used the pin-matched
shared `horizon-ctl` (`ports/_shared/bin/horizon-1d63e0a5/`). Evidence logs:
`ports/_shared/evidence/quarryplus/`.

### Ladder

| Step | Command (through the slot runner) | Result |
|---|---|---|
| runtime tests (RED) | `cargo test --offline` before the API existed | **66 errors**, the new tests' API missing (`runtime-red.log`) |
| runtime tests (GREEN) | `cargo test --locked --offline` | **13 passed**, 0 failed |
| runtime lints | `cargo fmt --check`; `cargo clippy --all-targets --locked --offline -- -D warnings` | pass, **0 warnings** |
| fetch | `cargo fetch --locked` on the staged lock | exit 0 (once, online) |
| stage | `tools/horizon.py stage` | exit 0, revision `1d63e0a…`, 7 injections / 2 modules |
| check | `tools/horizon.py check` | `cargo_exit: 0`, **0 warnings** (`horizon-check.log`) |
| test | `tools/horizon.py test` | **13 passed**, 1240 filtered (`horizon-test.log`) |
| build | `tools/horizon.py build` | `cargo_exit: 0` (fast) |
| e2e | `build-slot.sh e2e -- … -- tools/e2e.sh` | exit 0, `PASS`, `EXIT:0` (`e2e-default.log`) |
| selftest | `SELFTEST=1 … tools/e2e.sh` | **exit 1** with the flipped assertion (`e2e-selftest.log`) |
| embed ladder (this slice) | `cargo fmt --check`; `rustfmt --check mixins/quarryplus/embedded_content.rs`; `cargo clippy … -D warnings`; `cargo test` | 0 warnings, **13 passed** |
| package | `tools/package.sh` (content `.hmod` → `data/` → `.hnmod` → native check) | `.hmod` 6,110 B; `.hnmod` 17,884 B; native check exit 0 |
| e2e, one file only | `EMBEDDED=1 CONTROL=1 … tools/e2e.sh` | **PASS**, `EXIT:0`; the control shows the ids unknown (`e2e-embedded.log`) |
| embed fail-capability | `EMBEDDED=1 SELFTEST=1 … tools/e2e.sh` | **exit 1** (`e2e-embedded-selftest.log`) |
| `.hmod` | `cargo-horizon-mod build/check --json` | **6,110 B**, SHA-256 `43544aff…be19`, 16 entries, content only |
| `.hnmod` (content embedded) | `tools/package.py` | **17,884 B**, SHA-256 `e45b45f9…198e`, 13 entries incl. `mixins/quarryplus/data/quarryplus-content.hmod` |
| load check | `tools/hmod-load.sh` | `PASS` + `EXIT:0`; negative: `Unknown block type 'quarryplus:quarry'` |

### In-game scenario (quoted from `e2e-default.log`)

```
== A: 1,000 FE mines the stone cube and collects the drops ==
  cube 0,99,0 -> minecraft:air; 0,97,0 -> minecraft:air
  info(0,100,0): Quarry: 1/10000 FE, mined 27 of 27, done, inventory minecraft:cobblestone x27
  inventory: minecraft:cobblestone x27
== B: no FE leaves the cube untouched (control) ==
  info(8,100,0): Quarry: 0/10000 FE, mined 0 of 27, working, inventory empty
  cube 8,99,0 still minecraft:stone; inventory 0
== C: no target blocks mines nothing and keeps the FE (control) ==
  info(16,100,0): Quarry: 1000/10000 FE, mined 0 of 27, done, inventory empty
== D: a block outside the area stays (control) ==
  info(24,100,0): Quarry: 963/10000 FE, mined 1 of 27, done, inventory minecraft:cobblestone x1
  inside 25,97,0 -> minecraft:air; outside 27,97,0 -> minecraft:stone; inventory 1
PASS: 1,000 FE mined the 3x3x3 stone cube into 27 cobblestone in the quarry's inventory, no FE mined nothing, an empty area mined nothing and kept its FE, and a block outside the area stayed
EXIT:0
```

What the numbers prove: 27 stone cost **999 FE** and left **1 FE**, the exact
no-enchantment cost; the **same** cube with 0 FE stayed stone (so the break is
energy-gated); the empty shaft kept all **1,000 FE** and finished; the
out-of-area block stayed while the inside one was mined for exactly **37 FE**
(1,000 → 963), pinning the per-block cost and the bound. `SELFTEST=1` flips
A's inventory assertion and fails:

```
(selftest: asserting A's inventory is empty)
FAIL: expected /quarryplus info to say 'inventory empty', got 'Quarry: 1/10000 FE, mined 27 of 27, done, inventory minecraft:cobblestone x27'
```

### Content package and load check

`content/quarryplus.hmod` **6,110 B**, SHA-256
`43544aff65af9af96e462525d12414f522b3b057e527a7b707546fe7dc91be19`,
**16 entries** (manifest, block declaration, blockstate, two block models, item
model + 26.3 item definition, four textures, lang, recipe, loot, creative tab,
pickaxe tag). `cargo-horizon-mod check --json` reports content only, API 0.2,
`"capabilities":["registries"]`, `side: both`, no code.

`tools/hmod-load.sh` (evidence `hmod-load.log`) placed and gave
`quarryplus:quarry` on the shared unmodded `1d63e0a5` game with
`--dev-mod content/quarryplus.hmod`; the **same world without `--dev-mod`**
answers `Unknown block type 'quarryplus:quarry'` and gives no item, so the
check cannot pass vacuously.

### Embedded content (AE2 pattern) — one listable file

The registry keeps **one file per project** (playbook §1.0): an `.hnmod` is code
and an `.hmod` is content, so a split port could not be listed faithfully. This
bundle now carries its content, exactly as the merged AE2 entry does:

- **`mixins/quarryplus/data/quarryplus-content.hmod`** is the built
  `content/quarryplus.hmod`, byte for byte (6,110 B,
  `43544aff65af9af96e462525d12414f522b3b057e527a7b707546fe7dc91be19`).
  `tools/package.sh` rebuilds the content mod, copies it in, and
  `tools/package.py` packs `data/**` as `mixins/<id>/data/…` (top-level
  `.rs`/`.toml` plus everything under `data/`) with fixed zip timestamps, so a
  rebuild reproduces the SHA-256. It refuses a `data/<id>-content.hmod` that is
  not byte-identical to `content/<id>.hmod`, so a rebuilt content mod can never
  ship stale inside the bundle.
- **`mixins/quarryplus/embedded_content.rs`** with the `embedded-content`
  `[[injection]]` (`target = "horizon_client::game::mods::content_root"`,
  `kind = "HEAD"`, `cancellable = true`, bindings `root`/`enabled`/`dev`)
  compiles the file in with `native_data!` (API 41), writes it to
  `.horizon-cache/quarryplus-embedded-content.hmod` when the copy on disk
  differs, appends it to the dev-mod list and returns its `content_root`. The
  helper calls `content_root` once more and stops at its own
  `dev.contains(&file)` guard, so the second call runs the vanilla body — the
  same one-level recursion AE2 uses. An unwritable cache logs a warning and
  `Continue`s (no content) instead of failing the game.

Verified in game with **only the bundle** (`EMBEDDED=1`, no `--dev-mod`): the
whole scenario A–D passes, and the file the helper wrote is byte-identical to
`content/quarryplus.hmod`. The control (`CONTROL=1`) launches the same binary
with `.horizon-cache` replaced by a plain file, so the helper refuses its
content: the quarry item never arrives and
`setblock … quarryplus:quarry` leaves `minecraft:air` — the ids are unknown
without the embedded file, so the PASS is not vacuous.

This makes the `.hnmod` the **single deliverable** of this port: one file
installs the quarry block, its item, models, textures, recipe, loot and lang
**and** the block entity, FE buffer, inventory and tick. It does not by itself
publish it (licence approval and the copyleft reviewer note are the publisher's
step, ARCHITECTURE.md §8).

#### In-game transcript (quoted from `e2e-embedded.log`)

```
== launch (Overworld arena, content + native bundle) ==
== control: the same game with no embedded content file ==
  launch: no --dev-mod; the bundle carries its own content
  without the embedded file: no quarry item, the block stayed minecraft:air
  launch: no --dev-mod; the bundle carries its own content
  embedded content: 6110 B at /tmp/opencode/quarryplus-home.IuFxo5/.horizon-cache/quarryplus-embedded-content.hmod, identical to content/quarryplus.hmod
== A: 1,000 FE mines the stone cube and collects the drops ==
  cube 0,99,0 -> minecraft:air; 0,97,0 -> minecraft:air
  info(0,100,0): Quarry: 1/10000 FE, mined 27 of 27, done, inventory minecraft:cobblestone x27
  inventory: minecraft:cobblestone x27
== D: a block outside the area stays (control) ==
  inside 25,97,0 -> minecraft:air; outside 27,97,0 -> minecraft:stone; inventory 1
PASS: 1,000 FE mined the 3x3x3 stone cube into 27 cobblestone … a block outside the area stayed
EXIT:0
```

The same scenario with `SELFTEST=1` (still one file, no `--dev-mod`) ends
`EXIT:1` at the flipped A assertion (`e2e-embedded-selftest.log`), so the
one-file run is fail-capable.

Evidence for this slice:
[`ports/_shared/evidence/quarryplus/`](../_shared/evidence/quarryplus/)
(`embed-ladder.log` — fmt/clippy/test/package/check/test/build,
`package.log` — both artifacts and the native check, `e2e-lease.log` — the two
legs, `e2e-embedded.log`, `e2e-embedded-selftest.log`).

### Native package

`quarryplus.hnmod` **17,884 B**, SHA-256
`e45b45f933752a24657487ce7840833dc8e19eb5ef9c8aa74ea1bb211b0a198e`, **13
entries**: `horizon-native.json` (schema 1, game 26.3, `horizon` = the campaign
pin, `mixins` = `5a64af93…`), the eleven bundle files and
`mixins/quarryplus/data/quarryplus-content.hmod`.
`cargo horizon-mod check --kind native-mod` reports
`native-mod, format native-1/1d63e0a5…/5a64af93…, for 26.3`, 17,884 B, the same
SHA-256 (`../_shared/evidence/quarryplus/package.log`). It sits in the port root beside
`content/`, as the campaign requires; the old duplicate `quarryplus-0.1.0.hnmod`
(same bytes, stale) was removed so one artifact is the deliverable.

## Campaign gates at this touch

- `check-e2e-logs.py quarryplus --strict` → **5/5** logs with a matching
  `EXIT:` verdict (`e2e-default`, `e2e-selftest`, `e2e`, `e2e-embedded`,
  `e2e-embedded-selftest`).
- `upstream_ready.py --copyleft quarryplus` → **READY** (the port is now one
  `.hnmod` that carries its content, so the split-port blocker is gone and the
  artifact is newer than its sources).
- The licence was read from the jar itself:
  `META-INF/neoforge.mods.toml` `license = "GNU Lesser General Public License
  v3.0"`, matching the brief's LGPL-3.0-only / rank 1. `precheck-mod.py`
  returns exit 2 only because the shared `licence-audit.csv` has not recorded
  this jar (that file is outside this job's write ownership; the jar read is
  in `SOURCE.md`).
- `check-pin-updates.py` reports the pin 2,645 commits behind latest
  (`7fd1b913…`), with **+2 hooks (`world_hold`, `world_warp`) / +3 helpers
  (`force_chunk`, `force_chunk_in`, `forced_chunks`)**. None is used by this
  slice; the job stays on the briefed `1d63e0a` pin as instructed.
- No `ARCHITECTURE.md`, ledger, pin checkout, `horizon/` or `horizon-mixins/`
  file was edited.

## Reviewer repairs (2026-11-11) — PR review items and what changed


Each item below is quoted from `ports/_shared/horizon-mods/reviews/pr-*-quarryplus.md` (the review is the specification), with what this repair did about it.

- **Reviewer:** LGPL-3.0 source review is the reviewer's limitation
  **Repair:** Not a code item: the registry accepts copyleft and the complete corresponding source travels with the repository.
- **Reviewer:** PR body names the older artifact hash
  **Repair:** The repackage produced a new hash; the PR body must be refreshed on re-push (orchestrator).
- **Reviewer:** licence notice
  **Repair:** `LICENSE` + `LICENSE-NOTICE.md` in the `.hnmod`, `data/quarryplus/license/` in the carried `.hmod`.
- **Reviewer:** registry artifact delivery
  **Repair:** **Staging (orchestrator, not ours)**: the artifact is not in registry release/staging as `<sha256>.<ext>`; the orchestrator answers it with `horizon-mods#686` (no write access to the registry's releases). Every repackaged artifact below has a fresh sha256 for that re-push, and the author release must be re-uploaded from the port repository.

Skills: superpowers/using-superpowers,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Migration to the SDK format (2026-11-18, SDK `0b14f8a`)

Horizon's mod-API merge (#16941, launcher ≥ 0.2.70) retired the `.hnmod` container (#17992),
and the registry closed this port's submission (PR **#827**) with *"republish this as a native
`.hmod` with the SDK from the next Nightly"*. The port is now **one flat package** that carries
both halves:

- **Pin:** Horizon **`0b14f8acfd97fa2c750e42795249dcc981178ca4`** (nightly 2026-11-18), horizon-mixins
  **`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`**, mod API **`0.2`**, game 26.3. The SDK is fetched
  into `.horizon/sdk/` by any `cargo horizon-mod` command and is never packed.
- **Version:** the port's own **0.2.0** (the retired bundle was 0.1.0; the content half called
  itself 21.1.165, the upstream mod's version, which is not the port's identity).
- **Class + tier unchanged:** class **content**, tier **machines** — a block entity with an FE
  buffer, an item container and a server tick over the same pure runtime. No feature is added or
  removed by the migration.

### File map — created

| Path | What it holds |
|---|---|
| `horizon-mod.toml` | the only manifest and the only identity: `id`, `version = "0.2.0"`, `api = "0.2"`, `side = "both"`, `capabilities = ["registries"]`, `[native]` pinned to `0b14f8a` / `e59da90`. `cargo horizon-mod build` rewrites it to its canonical form and drops `license`/`homepage`/`issues` (trap 16); the licence travels as `LICENSE` + `LICENSE-NOTICE.md` inside the package |
| `Cargo.toml` | one crate; the only dependency is `horizon-mod-api` from `.horizon/sdk/` (no `rust-version`: the scaffold declares none, and a floor above the box's 1.97.0 refuses to build) |
| `src/lib.rs` | the one `#[mod_api::horizon_mod] impl Hooks` (`register`, `register_commands`, `run_mod_command`), the `Quarry` Part (`BlockPart` + `BlockEntityPart`), the NBT/command glue and 7 glue tests |
| `src/runtime.rs` | the retired `mixins/quarryplus/runtime.rs`, **byte-identical** (`cmp` clean, SHA-256 `7a8ff3b154b2b332d117b8276cfe37977b21bc8cd94044162eb19757b0118281`); its 13 tests ran green before any glue existed |
| `assets/quarryplus/**`, `data/quarryplus/**`, `data/minecraft/tags/block/mineable/pickaxe.json` | the carried content, `cmp`-clean from the retired `content/` |
| `quarryplus.hmod` | the delivered package, port root |
| `.gitignore` | `/target`, `/.horizon`, `/Cargo.lock` |

### File map — deleted (and where it went)

| Deleted | Why | Where it went |
|---|---|---|
| `mixins/quarryplus/` (`horizon-mixin.toml`, `runtime.rs`, `support.rs`, `embedded_content.rs`, seven per-hook helpers, `data/quarryplus-content.hmod`) | the container, the plan/injection schema and the per-hook helper files are not part of any SDK package; `runtime.rs` moved to `src/`; the hook bodies became two `BlockEntityPart` methods, two registrar calls and two `Hooks` methods | `ports/_shared/evidence/quarryplus/retired-hnmod-0.1.0/mixins/` |
| `quarryplus.hnmod` (17,884 B) | unloadable on launcher ≥ 0.2.70 | same folder |
| `content/` (its `horizon-mod.toml`, `quarryplus.hmod` 6,110 B, `target/`) | a second package; the flat package carries `assets/` and `data/` itself | `assets/` + `data/` at the package root; the rest to the evidence folder |
| `compatibility.json` | `[native]` in `horizon-mod.toml` is the pin | evidence folder |
| `rust-toolchain.toml` (1.95.0) | not part of any new package; the pin decides the toolchain | evidence folder |
| `tools/horizon.py`, `package.py`, `package.sh`, `test_stage.py`, `test_template.py`, `stamp_license.py`, `audit/`, `__pycache__`, `hmod-load.sh` | the staged/mixin build machinery, the `.hnmod` packer, the content stamper and the content-only load check; none applies to a package that is code *and* content at once | evidence folder |
| `.github/` (`workflows/ci.yml`) | the template's fixture workflow clones horizon-mixins and reads `compatibility.json` | evidence folder |
| `Cargo.lock` | not needed without registry dependencies, and a packed lock changes the artifact (see trap 5) | not kept |

**Kept on purpose:** `tools/e2e.sh` (the scenario is still the behaviour's only oracle; its header
now says it needs a launcher-built game and the two `.horizon-cache` legs are gone), `FINDINGS.md`,
`README.md`/`AGENTS.md`/`VALIDATION.md` (rewritten for the flat layout), `LICENSE`,
`LICENSE-NOTICE.md` (both travel inside the `.hmod`), this file.

**The embedded content is gone.** The retired bundle wrote its content half to `.horizon-cache/`
from a `content_root` injection (the AE2 pattern) because the registry keeps one file per project.
The flat SDK package carries `assets/` and `data/` **inside its own `.hmod`**, so the injection, the
static `native_data!` blob, the cache write, its control leg and `stamp_license.py` are all deleted
— that workaround is the migration's biggest simplification.

### Helper → hook table (the retired seven, and where each one lives now)

| Retired (`.hnmod`) | SDK 0.2 | Where |
|---|---|---|
| `[[injection]] hook = "block_entity"` + `block_entity.rs` (`native_block_entity`, API 15/129) | **no hook**: `r.block_entity_type("quarry").blocks(&["quarryplus:quarry"]).build()` declares the entity, and a declared type starts with an empty compound (the `block_entity` Part method is only needed to seed data) | `impl Hooks::register` |
| `hook = "block_entity_ticks"` + `ticks.rs` | **`BlockEntityPart::block_entity_ticks`**, `event.ticks = true` | `impl BlockEntityPart for Quarry` |
| `hook = "block_entity_energy"` + `energy.rs` (`native_block_entity_energy`, API 142) | **`r.block_energy(&block, ModEnergyBuffer { … })`** — the default energy domain; the amount stays the `energy` int in the saved compound | `impl Hooks::register` |
| `hook = "block_entity_container"` + `container.rs` (API 16/17) | **`r.block_container(&block, ModContainer { … })`** — nine slots and the vanilla `minecraft:generic_3x3` menu | `impl Hooks::register` |
| `hook = "block_entity_tick"` + `tick.rs` (API 17) | **`BlockEntityPart::block_entity_tick`**; `event.entity` is the saved `nbt`/`items`/`data`, `event.pos` the position | `impl BlockEntityPart for Quarry` |
| `hook = "register_commands"` + `register.rs` (API 8) | **`Hooks::register_commands`** with `Command::new` / `Command::op` | `impl Hooks for Mod` |
| `hook = "perform_command"` + `perform.rs` (raw string split) | **`Hooks::run_mod_command`** returning `Flow`: typed `CommandArgumentValue::BlockPos` / `Integer`, no string parsing or `parse_pos` | `impl Hooks for Mod` |
| `[[module]] runtime` / `[[module]] state` | `pub mod runtime;` (pure) + the glue in `src/lib.rs`; there is no plan section and no separate support module | `src/` |
| `[[injection]] embedded-content` (`content_root`) | — (content ships in the package) | — |

What the glue converts, and why each conversion is not a behaviour change:

- **Hardness.** `game.res.facts().hardness` is pin-internal and gone; the SDK publishes
  `host.block_states().destroy_speed(state)` (`BlockState.getDestroySpeed`), which is the same
  number upstream's `PowerMap` multiplies by 25.
- **Fluid / air.** `facts.fluid` became `level.fluid_state(host, pos).is_some_and(|f| !f.is_empty())`
  (a waterlogged block reads as fluid, as before) and `facts.is_air` became an explicit id test over
  the three vanilla air blocks (the SDK has no `isAir`).
- **Drops.** `game.native_machine_destroy_block(pos, tool, collect)` became
  `level.destroy_block(host, pos, drop, tool, collect)` — the same one level drop path, rolled with
  a netherite pickaxe and returned as stacks instead of item entities.
- **Modification marks.** `game.world.modified` is gone; the tick answers `Changed` only when it did
  something (`BlockEntityTickReply::Unchanged` otherwise), which is the engine's own dirtying rule.
- **Inventory read.** The command reads the nine slots through `BlockEntityRef::item_slot`, because
  the SDK publishes no whole-inventory read for a saved handle.

### Build and check (verbatim)

`build-slot.sh` speaks the retired tool, so `cargo horizon-mod` runs **directly in the port** with
`CARGO_INCREMENTAL=0`; only the compile/lint/test steps went through a slot.

```sh
# 1. the SDK must be fetched before anything compiles: `cargo test` alone fails on
#    `.horizon/sdk/api/crates/horizon-mod-api/Cargo.toml: No such file or directory`
cd ports/quarryplus && cargo horizon-mod build          # SDK 0b14f8a fetched, then packs
# 2. the pure runtime, before any glue existed
CARGO_INCREMENTAL=0 cargo test                          # → test result: ok. 13 passed
# 3. glue tests, formatting, lints
CARGO_INCREMENTAL=0 cargo test                          # → test result: ok. 20 passed (13 + 7)
CARGO_INCREMENTAL=0 cargo clippy --all-targets -- -D warnings   # → Finished, 0 warnings
cargo fmt --check                                       # → clean (never --all: it reads the SDK)
# 4. package, then the registry's own checks on the delivered file
rm -f Cargo.lock
CARGO_INCREMENTAL=0 cargo horizon-mod build             # → Built ./target/horizon-mod/quarryplus.hmod
cp target/horizon-mod/quarryplus.hmod ./quarryplus.hmod
cargo horizon-mod check quarryplus.hmod                 # → CHECK_EXIT:0
cargo horizon-mod fits quarryplus.hmod --build nightly  # → "0b14f8a  made for", FITS_EXIT:0
sha256sum quarryplus.hmod
```

Measured (evidence `ports/_shared/evidence/quarryplus/sdk-0b14f8a/`): **20 passed**; clippy 0
warnings; `fmt --check` clean; package **30,511 B**, SHA-256
`eb337c69080a6fb7ec1c1dbf82cc59ca094dccb6d203f6272f97b811bf346bda`, **23 entries**; a fresh-clone
repeat (`.horizon/`, `target/` and `Cargo.lock` removed) produced the **same bytes**; `check` and
`fits` both exit 0:

```
quarryplus 0.2.0 (native-mod, format native-1/0b14f8acfd97fa2c750e42795249dcc981178ca4/e59da9094f0c2fdda6c627fe9eff22dec6a906f0, for 26.3)
  30511 bytes, SHA-256 eb337c69080a6fb7ec1c1dbf82cc59ca094dccb6d203f6272f97b811bf346bda, unsigned
QuarryPlus:
0b14f8a  made for
```

The package's own `uses.json` (293 entries) names the surface the glue actually uses:
`hook:block_entity_ticks`, `hook:block_entity_tick`, `hook:register_commands`,
`hook:run_mod_command`, `method:BlockEntityPart::block_entity_tick`,
`method:DefaultCapabilitiesRegistrar::block_energy` / `::block_container`,
`handle:LevelRef::destroy_block`, `handle:BlockStates::destroy_speed`,
`handle:BlockEntityRef::item_slot` / `::data` / `::replace_data`, and the content half's
`hook:blocks` / `hook:items` / `hook:block_entity` (the carried `data/quarryplus/horizon/block/quarry.json`).

### Traps this migration cost

1. **Delete the old layout before the first build.** `error: unexpected package path:
   mixins/quarryplus/runtime.rs` — the project root may hold only package paths, so `mixins/`,
   the `.hnmod` and `content/` moved to evidence first.
2. **`cargo test` cannot fetch the SDK.** The path dependency is
   `.horizon/sdk/api/crates/horizon-mod-api`; without a fetch first it fails with
   `failed to load source for dependency horizon-mod-api … No such file or directory`. Run one
   `cargo horizon-mod build` (or `new`/`hooks`) in the port first.
3. **`build-slot.sh run` forwards to the second machine, which has no such path.** The forwarded
   `bash -c 'cd ports/quarryplus && …'` failed with `cd: ports/quarryplus: No such file or
   directory`; `BUILD_LOCAL=1` keeps the compile step local (as `repeatable_trial_vaults` recorded).
   The runner also does **not** `cd` into the port: wrap every command.
4. **`mod_api::JavaString` is not exported.** `rangedpumps`'s `fn key(name: &str) ->
   mod_api::JavaString` does not compile at this SDK. Read a compound key by comparing
   `name.0 == key.encode_utf16().collect::<Vec<_>>()` (as `justdirethings` does) and write it with
   `nbt.insert(name.into(), …)`.
5. **`Cargo.lock` is packed and changes the artifact.** Any `cargo test`/`clippy` writes one;
   `rm -f Cargo.lock` right before the build, and `/Cargo.lock` in `.gitignore`.
6. **`cargo fmt --all --check` reads the SDK** (a path dependency) and reports its `build.rs` diffs.
   Use plain `cargo fmt` / `cargo fmt --check`; `cargo fmt` leaves `runtime.rs` alone (confirmed
   with `cmp` after every glue edit).
7. **A 38-char hash reads as missing pins.** `error: horizon-mod.toml: native requires game and
   exact revisions`; both commits are 40 hex, and the mixins commit is `e59da9094f0c…`, **not** the
   retired campaign pin `5a64af93…`.
8. **`cargo horizon-mod check` with no file checks wasm**, not the package
   (`can't find crate for 'core'`); always `check <file.hmod>`.
9. **`capabilities = ["registries"]` is required** even where it reads as a claim the mod does not
   make: the manifest schema has exactly that value (here the quarry does declare a block entity
   type, so it is also true).
10. **`BlockEntityPart: BlockPart`** — the same type answers both, so an empty
    `impl BlockPart for Quarry {}` is needed beside the `BlockEntityPart` impl, and both need
    `#[mod_api::horizon_part]`.
11. **`ServerHost` writes are handle methods, not area methods**: `level.destroy_block(&mut *host, …)`
    and `entity.replace_data(host, …)`, while the reads take `&dyn Host` (`entity.data(&*host)`).
12. **The saved compound is `BTreeMap<JavaString, Tag>`** — `Tag::get(&str)` exists but only on a
    `Tag`, not on a `Compound` (see trap 4).
13. **A `block_entity_tick` that writes nothing must answer `Unchanged`** or the chunk is dirtied
    every tick; the old `mark_modified` had no equivalent and the reply is the replacement.
14. **`side` is the installation side**: `"both"`, so single player and a LAN host get the mod.
15. **`cargo horizon-mod build` rewrites `horizon-mod.toml`.** It strips `license`,
    `homepage` and `issues` (they are not part of the 0.2 schema), but it strips them *after*
    packing: a manifest the build has not canonicalised yet produces a package **with** them
    (30,559 B, `ebbb1813…`) and every later build one **without** (which is the recorded artifact, 30,511 B, `eb337c69…`). Write
    the canonical manifest, build twice, and record the second hash; do not add those fields back.
16. **The e2e could not be re-run here.** It needs a launcher-built game
    (`horizon-launcher native-build . --instance <i> --trust-native-code`) and `horizon-launcher` is
    not installed; `tools/e2e.sh` is kept with its assertions unchanged and its retired
    `.horizon-cache` legs deleted.

### Gaps after the migration

1. **No in-game run at `0b14f8a`** (no launcher, and the shared binaries are at `1d63e0a5`/
   `41f822b6`). Everything above is carried logic, type-checked glue against the pinned API crate,
   and `check`/`fits`; the first slice on a launcher-capable box runs `tools/e2e.sh` and records the
   transcript. **This is why the port stays `ported-partial`.**
2. **The menu is unverified.** `ModContainer::menu` takes a vanilla menu name (`MOD_MENUS`), and the
   port keeps `minecraft:generic_3x3`; whether the game resolves that name for a mod block at this
   pin is a gameplay fact the e2e must show (the old `.hnmod` did open it).
3. **`BlockEntityRef::item_slot` per slot** is how `/quarryplus info` reads the inventory; a
   whole-inventory read for a saved handle is still an issue-shaped gap ("read a mod container's
   slots in one call").
4. **No hardness getter on `LevelRef`**, so the glue takes `level.block_state` and
   `host.block_states().destroy_speed` in two reads; `BlockProperties::hardness` exists in
   `uses.json` from the **content** declaration, not from a runtime read.
5. **Everything the slice did not implement stays a gap** (frames/markers, the dig animation,
   enchantments/upgrades, fluids/pump, XP/item-entity sweep, chunk loading, advanced quarry,
   save-to-item, the custom GUI), exactly as the slice-1 list above says.

### Changelog for the resubmission

> Supersedes **#827**, closed because Horizon retired `.hnmod` (#17992). Changes: one flat SDK
> package with `api = "0.2"` and `[native]` pinned to `0b14f8a`/`e59da90`; the seven retired
> injections became one `impl mod_api::Hooks` (`register` declaring the block entity type, its
> 10,000 FE domain and its nine slots; `register_commands`/`run_mod_command` for
> `/quarryplus info|energy|area`) plus one `BlockEntityPart` (ticks and the mining tick); the
> carried block, item, recipe, loot, models, textures and lang now ship **inside the same
> `.hmod`** (`assets/`, `data/`), so the AE2 embedded-content workaround and its control leg are
> gone; hardness is read with `BlockStates::destroy_speed` and drops with `LevelRef::destroy_block`;
> `runtime.rs` and its 13 tests are unchanged. Version 0.2.0.

Skills: superpowers/using-superpowers,brainstorming,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-port

## Review fixes (2026-11-18)

`var/review-all/1178-quarryplus.md`, all three findings fixed; version **0.2.1** (34,457 B,
sha256 `d94a780871a921bceed2c8116456bbd5e7d414a17bf564523b68a6b8ad64e7ff`).

- **Protected targets (src/lib.rs:259).** `Level.destroyBlock` is actor-free, so the quarry now
  applies the gate a player's own break would pass before each `destroy_block`: the level's
  world border, and on a dedicated server a non-operator's `spawn-protection` radius (read from
  the server's own `server.properties`, vanilla's 16 when the file lacks it). A quarry has no
  owner, so it never claims an operator exemption; a protected target stops the quarry there
  instead of mining around it. Pure rule: `runtime::may_mine`/`spawn_protected`/
  `spawn_protection_from` with `a_dedicated_servers_spawn_protection_refuses_a_target`,
  `an_unprotected_target_may_be_mined`, `the_spawn_protection_radius_is_the_servers_own`.
- **Info disclosure (src/lib.rs:412).** `/quarryplus info` now needs an operator (permission
  ≥ 2) or a player in the same level within 8 blocks of the block; anyone else gets a generic
  refusal and no inventory. Pure rule: `runtime::may_inspect`, pinned by
  `an_inspection_needs_an_operator_reach_or_the_same_block`.
- **Unbounded per-tick work (src/lib.rs:255).** The skip loop examines at most 64 targets per
  tick (`runtime::MAX_EXAMINED_PER_TICK`, `Examined`), then resumes next tick at the same cursor;
  pinned by `one_tick_examines_at_most_the_budget`.
- `runtime.rs` is no longer byte-identical to the retired bundle (it gained the protection,
  reach and budget rules and their tests, 25 tests in the crate); the glue still only converts
  SDK types.

Ladder: `cargo test` 25 passed; `cargo clippy --all-targets -- -D warnings` exit 0;
`cargo fmt --check` clean; `cargo horizon-mod build` twice byte-identical; `check` and `fits`
exit 0. In-game: `launcher-game.sh run quarryplus` → `PASS` + `EXIT:0`
(`ports/_shared/evidence/quarryplus-e2e/e2e-launcher.log`); the same script with
`GAME=$CONTROL_GAME` → `FAIL` + `EXIT:1` (`…-control.log`).

## Recut to 7ec3f5b (2026-12-15, version 0.2.2)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-review,rust-port

Recut-only slice: frozen package **0.2.1, 34,457 B, sha256
`d94a780871a921bceed2c8116456bbd5e7d414a17bf564523b68a6b8ad64e7ff`** at pin
`0b14f8acfd97fa2c750e42795249dcc981178ca4` re-cut to campaign pin Horizon
**`7ec3f5b46c2cd06bff377e8080bffef3e7edff19`** + mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0` + launcher 0.2.109, bumped to
**0.2.2**. Evidence: `ports/_shared/evidence/quarryplus/repin-7ec3f5b/`
(gate log written before any edit/build/e2e).

### Repin audit (first, logged)

- **Uses census** (`uses-census.txt`): the frozen `uses.json` (319 entries:
  type 149, handle 81, method 34, trait 25, hook 21, part 6, macro 2,
  capability 1) against recursive id/hash flattening of each pin's
  `surface.json`: vs `0b14f8a` 319 present-identical / 0 missing / 0 changed;
  vs `11cd443` (the hop this port never built) the same; vs `7ec3f5b`
  (854 hooks / 244 traits / 2,031 handles / 1,934 types / 70 functions) the
  same **319 present-identical, 0 missing, 0 hash-changed**. The move crosses
  two retired pins with no used-surface loss at either hop.
- **Enumerated breaking subset** (repin-7ec3f5b.md section 3), touched or not:
  `entity_inside` both-sides — not used; `living_breathe [air, max]` — not
  used; `server_list_ping address` v2 — not used; `Block.scaffolding_collision`
  (new) and `Block.attachment_direction` — `type:Block` is used only through
  `Block.id`/`.item`/`.properties` (the content declaration), neither field
  used, and the glue constructs no `Block` literal (`Registrar::block_key`);
  `GeneralEntityCategory` variants — not used; `SceneBlock.light` — not used;
  `SpecialModelPart.item_transform` — not used; `PoseOp.Rotate` — not used;
  `DatapackValue`/`DatapackFieldKind` List/Object — not used. Per-surface
  verdict: hooks, traits, handles, types, functions, macros, parts and
  capabilities all **present**; no irreconcilable surface, no
  `blocked(symbol)` close.
- **Registry main** (GitLab API, project 89912220): `quarryplus` is ours
  (`owners = ["AdLf0208"]`, kind `native-mod`, Update route) with only
  version 0.2.1 published, its sha256 matching the frozen disk bytes.
  **0.2.2 was unused**; the bump proceeded.
- **Flip recorded**: `horizon-mod.toml` version 0.2.1 → 0.2.2 and
  `[native] horizon` `0b14f8a…` → `7ec3f5b46c2cd06bff377e8080bffef3e7edff19`
  (mixins unchanged); stale fetched `.horizon/sdk` deleted so the tool
  refetched `7ec3f5b`; `tools/e2e.sh` default `PIN_BIN` `horizon-11cd443` →
  `horizon-7ec3f5b`. **No `src/` change at all** — runtime carry-over, zero
  adaptations, no deviation needed (compile, tests and the in-game legs below
  are the proof). The new package's `uses.json` has 320 entries: the same
  319 plus tooling-derived `handle:BlockStates::block_entity_type`, nothing
  removed or hash-changed.

### Package (before/after)

- Before: 0.2.1, **34,457 B**, sha256
  `d94a780871a921bceed2c8116456bbd5e7d414a17bf564523b68a6b8ad64e7ff` @0b14f8a.
- After: **0.2.2, 34,479 B, sha256
  `fd2933a71289ee077459d32675493f6e0d9a779d475728ef34726d4a0369c859`**, 23
  entries @7ec3f5b (`ports/quarryplus/quarryplus.hmod` in the port root).
  Forwarded `cargo horizon-mod build` twice, byte-identical (`cmp` clean;
  `sdk-build1-forwarded.log`, `sdk-build2-forwarded.log`). `Cargo.lock`
  deleted before each pack (the packed-lock trap above).

### Ladder (forwarded first, Tier R; queue was local 5/5 running, 7–11 waiting)

- Forwarded build ×2 as above (`EXIT:0` both).
- `cargo test`: first forwarded attempt alone failed fresh `EXIT:101`
  (SDK absent on the remote sync — `.horizon/` is not synced; logged in
  `sdk-test-forwarded.log`); retry forwarded in one lease after the
  materialising `cargo horizon-mod build` passed: **25 passed, 0 failed**,
  `EXIT:0` (`sdk-test-forwarded2.log`). No scoped-local test was needed.
- `cargo fmt --check` clean (`FMT_EXIT:0`) and `cargo clippy --all-targets
  -- -D warnings` clean (`CLIPPY_EXIT:0`, 0 warnings), forwarded
  (`sdk-clippy-fmt-forwarded.log`).
- `cargo horizon-mod check quarryplus.hmod`: `native-1/7ec3f5b…/e59da90…`,
  34,479 B, same sha256, `CHECK_EXIT:0`; `fits --build
  7ec3f5b46c2cd06bff377e8080bffef3e7edff19`: `7ec3f5b made for`,
  `FITS_EXIT:0` — forwarded (`sdk-check-fits-forwarded.log`).
- `verify-sdk-package.py quarryplus`: **1/1 verified**, `EXIT:0`
  (`verify-sdk-package.log`).

### In-game re-proof on the new bytes (full existing scenario)

Launcher: forwarded attempts logged first — relative-path form `EXIT:127`
(`launcher-forwarded.log`) and absolute-path form `EXIT:7` far-side
(`launcher-build-forwarded2.log`: the installed far-side Nightly is not
`7ec3f5b`, the known `sync_pins` gap). Scoped-local then succeeded with
`HORIZON_LAUNCHER_OVERRIDE=ports/_shared/bin/launcher-pinbuilt-7ec3f5b/horizon-launcher`:
`native build nightly-2026-12-13-7ec3f5b on 7ec3f5b: quarryplus 0.2.2`,
export verified (`launcher-build.log`). One local waiter attempt was killed
holding no lease (empty log, `PIPE_DONE:143`); the identical-bytes rerun
above is the recorded attempt. Forwarded e2e also failed fresh
(`EXPORT_BUILD_EXIT:7`, `e2e-forwarded-attempt.log`), licensing the local
legs. No screenshot/vision leg exists in this harness (`--headless`); no
visual claim is made.

Default leg **PASS + EXIT:0** (`e2e-default.log`), every parsed value exact:
A `Quarry: 1/10000 FE, mined 27 of 27, done, inventory minecraft:cobblestone x27`
(cube `0,99,0` and `0,97,0` → `minecraft:air`, container cobblestone **27**);
B `0/10000 FE, mined 0 of 27`, cube still `minecraft:stone`, inventory 0;
C `1000/10000 FE, mined 0 of 27, done` (FE intact, inventory 0);
D `963/10000 FE, mined 1 of 27`, inside `25,97,0` → `minecraft:air`, outside
`27,97,0` → `minecraft:stone`, inventory 1. Setup legs: all four quarries
`mined 0 of 27` after `area 1 3`.

Counterfactuals **FAIL + EXIT:1**: `SELFTEST=1` flips A's assertion —
`FAIL: expected /quarryplus info to say 'inventory empty', got 'Quarry:
1/10000 FE, mined 27 of 27, done, inventory minecraft:cobblestone x27'`
(`e2e-selftest.log`); control game (`GAME=$CONTROL_GAME`) refuses the id —
`Unknown block type 'quarryplus:quarry'` ×4, `info` empty,
`FAIL: expected /quarryplus info to say 'mined 0 of 27', got ''`
(`e2e-control.log`). B/C/D are in-run controls inside the default PASS.
(The harness `fail()` now repeats its `FAIL:` line after the 80-line log
dump so the verdict sits in the log tail the campaign gates read; assertions
unchanged, and both fail legs were rerun after that one-line harness change
on the identical package bytes.)
Coverage rows are unchanged (same slice-1 behaviour and gaps list above);
this slice re-proved them on the new bytes and added no family. The carried
recipe still logs its known unresolved-tag ingredient errors at load (gap 8
above, unchanged).

### Changelog for 0.2.2

> Re-cut from retired pin 0b14f8a to Horizon 7ec3f5b (mixins e59da909
> unchanged) and bumped 0.2.1 to 0.2.2. No behaviour change and no source
> change: all 319 used surface entries are present-identical at the new pin
> and none of the enumerated breaking subset (entity_inside, living_breathe,
> server_list_ping, Block.scaffolding_collision, GeneralEntityCategory,
> SceneBlock.light, SpecialModelPart.item_transform) is used. The full
> existing in-game scenario was re-proven on the new bytes (1,000 FE mines
> the 3x3x3 cube to 27 cobblestone leaving 1 FE; no-energy, empty-area and
> out-of-area controls; SELFTEST and unmodded-control legs fail as required).

## Next slice

Frames/markers area — gap 1 above ("No frames or markers. The default area
is a centred 3 × 3 × 8 box… upstream's marker/frame area … is a later
slice"). Fits the machines tier: the block-entity tick, area iterator and
commands already exist; the slice adds marker-defined bounds (upstream
11 × 11 box whose 9 × 9 interior is dug) behind the existing area state.
Assertion: define a marker rectangle with a flag-corner column set inside it
and one stone column outside it, feed 10,000 FE, and read back via
`/quarryplus info` the exact `mined N of T` plus `ctl block`/`ctl container`
counts — inside blocks air, the outside column still stone, container count
equals mined — with a `SELFTEST=1` flip of the mined count failing `EXIT:1`.
Crafting the quarry (gap 8, the `#quarryplus:markers` recipe) stays out of
scope until the marker items land with this slice.

## Frames/markers (2026-12-15, version 0.2.3)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-review,rust-port

Gate first, logged before any edit (`ports/_shared/evidence/quarryplus/repin-7ec3f5b/gate-framesmarkers.txt`).
Upstream re-read at tag `v21.1.165` (commit `42d30e43…`, clone deleted after
these findings): `NormalMarkerBlock.java:37-42` (marker, instabreak, light 7,
no-collision, `facing` = clicked face), `NormalMarkerEntity.java:51-115`
(`tryConnect`: nearest X marker, Z marker, XZ/ZX corner, optional Y marker;
range = config `markerPlusRange`, default 256 at `QuarryConfigLoader.java:117`),
`:218-225` (`Link.area()` = min/max over marker positions),
`QuarryBlock.java:110-145` (placement adopts a linked marker's area from the
facing-relative neighbours, `Area.assumeY`, rejects empty dig area, removes
the markers and refunds them), `Area.java:45-63,140-145` (`assumeY` extends
frame height to distance 4; dig interior is strict `min+1..max-1`; span < 2
has no dig positions). Marker recipe (generated `recipe/marker.json`):
`glg/lrl/gl␣` with `#c:dusts/glowstone`, `#c:gems/lapis`,
`minecraft:redstone_torch`; block+item `markers` tags list marker, flexible
and chunk markers upstream. Landed port composition at the gate: `Area` is
the exact dig volume in BE NBT, `/quarryplus area` writes it, info reads it;
no marker rule existed. Pin surfaces: content block/item declarations,
26.3 recipe JSON, tag files and BE NBT bounds all present — expressible, no
`blocked(symbol)`.

### Landed subset (scope) and recorded deviations

- **Normal marker only**: `quarryplus:marker` content block (stone template,
  hardness 0, light 7, `facing` state, upstream per-facing shapes) with block
  item, blockstate/model/textures/lang/loot/creative-tab entry, upstream
  marker model and textures carried under the same LGPL-3.0-only licence.
  Flexible and chunk markers are **not** ported; this slice's
  `quarryplus:markers` block/item tags list the normal marker only.
- **Bounds rule** (`runtime::marker_bounds`): ≥3 distinct corners, frame =
  min/max, interior shrunk by one on X/Z (span < 2 → `None`), `assumeY`
  frame top (`minY+4` when shorter), dig box
  `[minX+1, minY, minZ+1]..[maxX-1, frameTop-1, maxZ-1]`.
  Deviation: the dig bottom is the frame's lowest marker layer (upstream
  digs to the `DigMinY` floor; slice 1 already bounds depth instead).
- **Linkage glue**: new operator command `/quarryplus link <markerPos>`
  (master marker) finds the nearest markers on ±X/±Z within
  `MARKER_RANGE` (256) plus the XZ/ZX corner, derives the dig area, adopts
  it into the horizontally adjacent quarry (area write + mining reset, FE
  kept, mirroring `area`), feedback `Quarry linked to N markers: T blocks.`
  Deviations: linkage is computed on demand — markers carry no block entity,
  status or consumption and stay in the world (upstream consumes them at
  quarry placement and refunds them; this port never reads placed facing,
  gap 6, and the slot-write surface needs a transaction); the quarry is
  found by neighbour scan, not placement adjacency; glue links single-layer
  sets (the pure rule handles multi-Y frames, the Y-marker second layer is
  not linked by glue this slice); frame-block construction (`MAKE_FRAME`,
  15 FE/block) is not ported — the quarry digs the interior directly.
- **Recipes (gap 8 closed)**: marker recipe landed upstream-shaped; both it
  and the quarry recipe were rewritten in 26.3's string-ingredient form
  (`"minecraft:dropper"`, `"#c:ingots/iron"` — the carried 1.21 object form
  logged every ingredient invalid at load here), and the `c:` convention
  tags are declared with their vanilla members
  (`data/c/tags/item/{dusts/glowstone,gems/lapis,ingots/iron,obsidians,storage_blocks/redstone}.json`,
  the actuallyadditions pattern).

### Evidence (0.2.3, 40,988 B, sha256 `821c56f023430f8211419e83c3217f85d7855431a83cdaf14165d84bbff36af5`, 39 entries)

Ladder forwarded first (queue local 5/5, 13 waiting): TDD red for
`marker_bounds` forwarded `EXIT:101` (`sdk-test-red-forwarded.log`), then
**28 passed** (25 baseline + 3 marker tests, incl. interior/exterior and
partial-marker edges); fmt clean, clippy `-D warnings` clean; build ×2
byte-identical forwarded; `check`/`fits` full `7ec3f5b…` pin forwarded
`EXIT:0`; `verify-sdk-package.py` 1/1. Two earlier 0.2.3 builds
(`f7e43d44…`, `061fad4d…`) were superseded before proof when the recipe
format/tag fix landed; every proof leg below ran on the final bytes.

Launcher: released 0.2.110 primary — forwarded attempt logged first
(`launcher-build-forwarded.log`, `EXIT:7` far-side Nightly gap) and
forwarded e2e likewise (`EXPORT_BUILD_EXIT:7`); local released build then
succeeded with **no override** (`launcher-build-released.log`:
`native build nightly-2026-12-13-7ec3f5b on 7ec3f5b: quarryplus 0.2.3`).
No screenshot leg in this harness; the craft probe is `--offscreen` but
asserts slot contents, not pixels — no visual claim.

In-game, same run (`e2e-default.log`, PASS + EXIT:0): A–D exact as in the
0.2.2 section, plus Phase E — markers at `(30,100,-2) (34,100,-2)
(30,100,2) (34,100,2)` each read back `quarryplus:marker`; link reply
`Quarry linked to 4 markers: 36 blocks.`; `info(29,100,-2)` reads
`Quarry: 668/10000 FE, mined 36 of 36, done, inventory minecraft:cobblestone x36`
(2,000 − 36×37 = 668); inside `32,103,0`/`32,100,0` → `minecraft:air`;
outside column `35,103,0`/`35,100,0` → `minecraft:stone`; master marker
still `quarryplus:marker`; container cobblestone **36**. Craft probe
(`craft-probe.log`, PASS + EXIT:0, same bytes): `recipe give` unlocks both
recipes (`Unlocked 1 recipe(s)`); marker crafts `quarryplus:marker` ×1
consuming 3 glowstone dust, 4 lapis lazuli, 1 redstone torch (all counts
null after, grid empty); quarry crafts `quarryplus:quarry` ×1 consuming
3 iron ingots, 1 obsidian, 2 diamond pickaxes, 1 dropper, 1 redstone block,
1 marker. Counterfactuals: `SELFTEST=1` FAIL + EXIT:1 at A's flipped
assertion (and the load log now carries **zero** invalid-ingredient lines);
control game FAIL + EXIT:1 with `Unknown block type 'quarryplus:quarry'`.

Coverage per part: normal marker item/block — tested (place/read/craft);
marker recipe — tested (craft + consumption); bounds derivation — tested
(unit edges + Phase E interior/exterior); link command — tested; quarry
recipe — tested (craft + consumption); flexible/chunk markers — not ported
(scope above); marker consumption/refund and placement adoption — not
ported (deviations above); frame-block construction — not ported.

### Changelog for 0.2.3

> Adds the normal Marker block/item and its recipe, link-command marker
> bounds adoption (interior of the marker frame, assumeY height), and makes
> both the marker and quarry recipes craftable in 26.3 form with declared
> c: convention tags. Markers are not consumed and frame blocks are not
> built in this slice; see the deviations in the port notes.

## Next slice

Authentic marker linkage — replace the on-demand `/quarryplus link` scan
with upstream's consumption semantics: when a quarry first ticks (or is
placed) next to a linked marker set, adopt the bounds without a command,
remove the linked marker blocks, and refund one marker item per linked
marker into the quarry inventory. Assertion: place the same four-corner
marker set and an adjacent quarry, feed FE with **no** link command, and
read back `mined 36 of 36`, `ctl block` on each former marker position →
`minecraft:air`, and `ctl container` cobblestone 36 plus marker 4, with a
`SELFTEST=1` flip of the marker count failing EXIT:1. Gate first: the
slot-write surface (`block_entity_set_item_slot`, needs a transaction) and
whether adoption on first tick matches upstream placement adjacency for a
north-facing quarry (gap 6); if placement facing stays unreadable, the tick
scan is the recorded deviation and the refund is the part that lands.

## Authentic linkage (2026-12-15, version 0.2.4)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-review,rust-port

Gate first (`gate-authenticlinkage.txt`, before any edit; upstream re-cloned
at v21.1.165 and deleted again after findings). Upstream adoption is
placement-time only (`QuarryBlock.java:103-150`: facing from placed state
:108, opposite/CCW/CW neighbour cells :110-116, `assumeY` :125, consume +
refund :143-145; linkage exists only after a marker right-click connects
it, `NormalMarker block/entity` tryConnect). Transaction verdict:
`block_entity_set_item_slot` exists and needs a `Transaction`
(`host/block_entities.rs:176-182`; obtainable via
`host.transaction_current()`, `host/mod_state.rs:52`, as actuallyadditions
uses it), but it is **not needed**: first-tick adoption refunds through the
tick event's mutable `items` vec via the existing `store_drop`. Facing is
readable via `host.block_state_string(state)` (`[facing=north,…]`, parsed by
the pure `Facing::from_name`). `on_block_placed_by` exists (ItemPart-scoped)
but fires only for item placement — `/setblock` bypasses it — so adoption
sits at **first tick**: fresh BE only, one-shot `adopted` NBT flag written
either way (markers placed later never adopt, upstream placement-only
semantics; one-tick delay is the recorded deviation). Consume route is
`LevelRef::destroy_block(drop=false, collect=false)` per linked marker;
refund counts only successful destroys.

Pure rules (`Facing::adoption_offsets`, `adoptable_link`): upstream cell
order opposite/CCW/CW per facing (north = S/W/E), vertical facings adopt
nothing, the quarry's own facing cell never adopts. Glue interplay:
`/quarryplus link` stays the fallback — it ignores the flag, overwrites the
area and still does not consume markers (after tick adoption consumed
them, `/link` on a former master answers `No Marker there.`); `/area` and
`/link` also write `adopted=1`. Phase E is now the wrong-facing
differential: its quarry (30,100,-1) touches the master only in its north
cell, so tick adoption stays out (`mined 0 of 72`, markers present) and the
fallback link adopts 36. The SELFTEST flip moved A→F (F asserts marker
count 0 under SELFTEST, failing with the observed count named).

Evidence (0.2.4, 43,112 B, sha256
`3bfa5fb15a26c1e20eca7f748fdeecc03dccbcda7ad830bb25f840c29f7619ba`):
TDD red forwarded `EXIT:101` → **32 passed** (28 baseline + 4 new);
fmt/clippy clean (one collapsible-if fixed); build ×2 byte-identical;
check/fits full pin; verify-sdk-package 1/1 — forwarded. Launcher:
released 0.2.110 primary, forwarded attempts logged fresh-failed
(`EXIT:7`, `EXPORT_BUILD_EXIT:7`), local released build succeeded with no
override. Default A–F PASS + EXIT:0: E differential exact (`mined 0 of 72`
→ link → `mined 36 of 36`, markers present); F with **no link command**:
former markers `(38,100,-2)(42,100,-2)(38,100,2)(42,100,2)` → `minecraft:air`
each, `info(37,100,-2): Quarry: 668/10000 FE, mined 36 of 36, done,
inventory quarryplus:marker x4, minecraft:cobblestone x36`, inside air,
outside `43,103,0` stone — container cobblestone 36 + marker 4 exact. One
named identical-bytes rerun: the first F run placed the quarry before the
interior fill and tick-skipped 36 air targets to done (adoption itself had
worked: cells air, refund x4); harness order fixed (stone before quarry),
assertions unchanged. SELFTEST=1 FAIL + EXIT:1 at F: `F's inventory holds
4 markers, expected 0 (selftest flip; observed container marker count 4)`.
CONTROL_GAME FAIL + EXIT:1 unknown-id. Craft probe PASS + EXIT:0 on the
same bytes (both recipes craft exact, as in 0.2.3).

Coverage updates: marker consumption/refund — tested (Phase F);
placement-equivalent adoption — tested at first tick (deviation above);
wrong-facing gate — tested (Phase E differential + unit edges);
flexible/chunk markers — still not ported; frame-block construction —
still not ported.

### Changelog for 0.2.4

> Authentic marker linkage: a quarry placed next to a linked marker set
> adopts its bounds at first tick with no command, consumes the linked
> markers and refunds one marker item per marker into its inventory. The
> /quarryplus link command stays as the fallback route and does not
> consume markers.

## Next slice

Frame construction (`MAKE_FRAME`) — gap 1's remaining half above. Upstream
builds the frame perimeter blocks itself at 15 FE/block before digging
(`QuarryEntity` MAKE_FRAME state, `Area.quarryFramePosIterator`). Assertion:
adopt a marker frame (Phase F geometry) and read back, before any digging,
that the frame perimeter cells hold `quarryplus:frame` blocks, FE dropped by
exactly 15 per frame block placed, info total unchanged at the interior
count, and a second quarry with no FE builds no frame (energy gate) — with a
`SELFTEST=1` flip of the frame-block count failing EXIT:1. Gate first: a
frame block content declaration (upstream `frame` block, damming state for
fluids is pump-scope and stays out), the frame iterator's exact cell set
(`Area.java:147-245`, corners/edges per Y layer), and whether frame cells
inside the dig interior's shell may be destroyed by setblock routes the SDK
publishes for tick-time block writes.

## Frame construction (2026-12-15, version 0.2.5)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-review,rust-port

Gate first (`gate-frameconstruction.txt`, before any edit; upstream re-cloned
at v21.1.165, deleted after findings). Upstream: cost 15 FE/block
(`PowerMap.java:121-124` Default.QUARRY makeFrame=15.0); timing WAITING →
BREAK_INSIDE_FRAME → MAKE_FRAME → MOVE_HEAD, frame complete before digging
(`QuarryEntity.java` makeFrame: existing frame cells advance free, non-air
non-quarry cells are broken first at break cost, 15 FE debited per placed
cell, quarry cell debited but never replaced); cell set
`Area.quarryFramePosIterator` (`Area.java:147-245`: bottom/top layers full
perimeters, middle layers corners only); frame block (`FrameBlock.java`:
strength 0.5, no loot, NORTH/EAST/SOUTH/WEST/UP/DOWN pipe states + DAMMING,
0.125–0.875 box, chain-break on remove). Landed composition at the gate:
tick adoption writes dig area + `adopted=1`; FE debit route is
`Mining.energy`; no frame state existed. Pin surfaces: frame declaration
(content pattern), tick-time write `LevelRef::set_block` +
`host.block_state_id` (actuallyadditions breakerplacer precedent in tick),
FE route — all present, no `blocked(symbol)`.

Landed subset and deviations: `quarryplus:frame` content block (pipe/damming
states carried at default false, upstream multipart blockstate/models/
texture carried under LGPL, no loot table, no recipe — matches upstream).
Construction is owed **only for marker-adopted areas** (`frame_pending=1`
set by tick adoption; `/area` and `/link` write `frame_pending=0,
framed=1`), so A–E numbers are intact and F now pays frame+dig
(2000 − 660 − 1332 = 8 FE left, asserted). All-or-nothing behind the FE
gate: insufficient FE builds **none** and digs nothing; sufficient FE
places every pending cell in one tick (skipping the quarry cell and
already-frame cells, overwriting other blocks — upstream breaks non-air
cells first at break cost: recorded deviation), debits exactly
`15 × placed` (pure `frame_charge`/`frame_place_list`), and digging starts
the next tick (upstream places one cell per tick: recorded pacing
deviation, total FE and frame-before-dig order preserved). Pipe-connection
updates, damming behaviour and chain-break-on-remove are not ported.

Evidence (0.2.5, 47,575 B, sha256
`709974c2d1c1af9e80e3b3bd298181013305711878f2664d0b34a2132b89746d`, 46 entries):
TDD red forwarded `EXIT:101` → **35 passed** (32 baseline + 3 frame:
cell-set census/order, place-list skips, all-or-nothing charge incl. FE 0);
fmt/clippy clean; build ×2 byte-identical; check/fits full pin;
verify-sdk-package 1/1 — forwarded. Launcher released 0.2.110 primary:
forwarded attempts logged fresh-failed far-side (`EXIT:7`,
`EXPORT_BUILD_EXIT:7` — before the far-side Nightly/SDK-channel fixes
landed mid-slice), local released build succeeded with no override. An
orchestrator placement correction then re-issued the remaining legs
forwarded: craft probe and control passed **forwarded** far-side
(`EXPORT_BUILD_EXIT:0`, `NIGHTLY_REMOTE_OK`, `SDK_CHANNEL_OK` in logs);
default/selftest had already run locally on the same final bytes under the
then-logged forwarded failures. Two named identical-bytes reruns: F's FE
expectation 668→8 (frame debit is the new behaviour, asserted not weakened);
G's census feed became exactly 660 FE so digging stalls at mined 0 during
the census (a 2000 FE feed raced past 32 mined blocks — root cause named,
fix deterministic).

In-game default A–G PASS + EXIT:0: F exact as 0.2.4 except final FE
`8/10000` (660 frame + 1332 dig); G: census **0** frame cells at FE 0 with
`mined 0 of 36`; feed exactly 660 → census **44** cells
(`quarryplus:frame` per cell over the frame box), info `0/10000 FE,
mined 0 of 36` (660 = 44×15 debited, nothing dug); feed 2000 → `mined 36
of 36`, `668/10000 FE`, cobblestone 36 + marker 4, inside air, outside
stone. SELFTEST=1 FAIL + EXIT:1 at G: `frame census is 44, expected 0
(selftest flip; observed census 44)`. CONTROL_GAME FAIL + EXIT:1
(forwarded far-side run). Craft probe PASS + EXIT:0 forwarded (both
recipes craft exact, same bytes).

Coverage: frame block declaration/item — tested (placed/read/census);
frame cell set + 15 FE/cell — tested (unit + G census/FE delta);
no-FE builds none — tested (G pre-feed census 0); frame-before-dig —
tested (G mined-0 census); pipe connections/damming/chain-break —
not ported (states carried); frame for command-set areas — not ported
(scope above); flexible/chunk markers — still not ported.

### Changelog for 0.2.5

> Frame construction: a marker-adopted quarry now builds the quarryplus:frame
> perimeter (44 cells for the harness frame) at 15 FE per cell before
> digging, building nothing without the FE. Command-set areas build no
> frame in this slice.

## Next slice

Upstream default placement area — replace slice 1's centred 3 × 3 × 8
default shaft with the placement-derived frame area (11 × 11 × 5 box, 9 × 9
interior dug down from the layer below the quarry to a bounded floor),
behind the existing facing read (now proven). Assertion: place a quarry by
`/setblock` at a known cell with a stone volume in the 9 × 9 × depth
interior and one stone column outside it, feed FE, and read `mined N of T`
with T = the interior total, inside cells air, outside column stone,
container = mined — with F/G marker legs unchanged as the differential for
marker-derived bounds. Gate first: `DigMinY` depth policy for the port
(bounded depth now, `minBuildHeight + 1` when a level-height read exists),
frame construction for static default areas (frame_pending for non-marker
areas — the interaction this slice deferred), and the serpentine dig order
vs the port's top-down order for the large interior.

## Default placement area (2026-12-15, version 0.2.6)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-review,rust-port

Gate first (`gate-defaultarea.txt`, before any edit; upstream re-cloned at
v21.1.165, deleted after findings). Upstream default: `QuarryBlock.java:117-124`
(base behind quarry, corners ±5 across/+10 behind/up 4) → 11×5×11 frame for
north facing, `assumeY` no-op at distance 4; dig interior strict 9×9
(`Area.java:57-63,140-145`), dig layers from `minY-1` (digFromMaxY default
false, `QuarryConfigLoader.java:119`) down to `DigMinY` =
`level.getMinBuildHeight() + 1` (`DigMinY.java`), serpentine per layer
(`Area.java:247-289`). Frame cells for the static area: same MAKE_FRAME
route as marker areas (92 cells at 15 FE = 1380 FE for this frame).
Verdicts: level-height read **present** (`level.dimension_type().min_y`,
`host/levels.rs:631`) but the bounded-floor deviation is retained (dig =
frame's lower 4 layers, T = 324; upstream at harness height would dig
163 layers to the floor — both deviations recorded, read available for a
future slice); dig order stays port top-down (totals/FE invariant,
partial-stop order differs — recorded); static-area framing reuses the
0.2.5 `frame_pending` tick step. Landed at gate: centred `default_at`
3×3×8 on non-adopted fresh tick, frame owed only on adoption.

Landed: pure `placement_bounds(quarry, facing) -> Option<(dig, frame)>`
(corners from the existing adoption offsets; vertical facings → `None` →
legacy centred default, no frame owed). Fresh tick: adoption first
(unchanged), else placement bounds with `frame_pending=1`. `/area` and
`/link` still clear pending+framed, so A–E numbers are intact (fresh tick
at 0 FE builds no frame; commands overwrite before any FE is fed in A–D/E).
F/G unchanged as differential (F final 8 FE, G 660/44 census exact).

Evidence (0.2.6, 48,466 B, sha256
`9475e2c5c086b066f64a8f91e6a7bbe781bf6a9ddb1f3626386aad3ceda26274`):
TDD red forwarded `EXIT:101` → **37 passed** (35 baseline + 2 placement:
north exact boxes + rotations/vertical; one East/West test expectation
hand-corrected to the upstream formula before green). Fmt/clippy clean;
build ×2 byte-identical; check/fits full pin; verify-sdk-package 1/1.
Launcher released 0.2.110 primary: forwarded build succeeded far-side
(`launcher-build-forwarded.log`, `native build … quarryplus 0.2.6`, no
override); all e2e legs then ran **forwarded** via `build-slot.sh e2e`
(`EXPORT_BUILD_EXIT:0` on default/selftest; craft/control used the
far-side cached export after ensure-export contention exits 7/8 — same
final bytes, named here). Screens: none taken (headless run; no visual
claim made).

In-game default A–H PASS + EXIT:0: E differential now reads placement
default `mined 0 of 324` before the link fallback (36, FE 668 as before);
H (no markers, no `/area`): census **0** at FE 0 with `mined 0 of 324`;
feed 10000 → census **92** `quarryplus:frame` cells, FE identity from one
info line `FE + 37×mined == 8620` (1380 frame debit exact whatever the
census duration); stall exact `mined 232 of 324`, `36/10000 FE`; refeed
10000 → `mined 324 of 324`, `6596/10000 FE`, container cobblestone **324**,
inside air, outside column `(66,100,8)` stone. SELFTEST=1 FAIL + EXIT:1 at
H: `placement frame census is 92, expected 0 (selftest flip; observed
census 92)` (flip moved G→H; G asserts 44 under both). CONTROL_GAME FAIL +
EXIT:1 (forwarded). Craft probe PASS + EXIT:0 forwarded (both recipes
exact; local wrapper returned 2 on a `remote-slot.sh:540` syntax error
after slot release — leg itself PASS on the far-side cached export).

Coverage: placement default bounds — tested (unit rotations + H totals);
static-area frame — tested (H census 92 + FE identity); bounded floor —
tested as deviation (T = 324 quoted); DigMinY read — present, unused this
slice (recorded); serpentine order — not ported (deviation above);
command areas frame-free — unchanged (A–E exact).

### Changelog for 0.2.6

> Upstream placement default area: a quarry with no markers and no area
> command now derives the 11x11x5 frame / 9x9 interior from its facing,
> builds the 92-cell frame at 15 FE per cell, and digs the bounded
> four-layer interior. Command-set areas are unchanged.

## Next slice

DigMinY floor — use the proven level-height read (`dimension_type().min_y`)
so placement and marker digs continue below the frame to `min_y + 1`
instead of stopping at the frame bottom, with the serpentine order as the
companion change. Assertion: at harness height the readout total T grows
from 324 to 9×9×(layers to the floor) quoted exact from the level read,
mining stops at the floor layer cells (air above `min_y`, stone below the
first floor layer untouched), FE debits stay 37/block after the frame;
`SELFTEST=1` flip of T FAILs EXIT:1. Gate first: how `Area.target` cursor
state survives the deeper box within the per-tick examined budget, whether
the End/Nether min_y values (0/0) change the shaft shape, and frame
construction interaction when the dig extends far below the frame.

## DigMinY floor + serpentine (2026-12-15, version 0.2.7)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-review,rust-port

Gate first (`gate-digminy.txt`, before any edit; upstream re-cloned at
v21.1.165, deleted after findings). Upstream floor/stop: `DigMinY.java`
getMinY = minBuildHeight+1; stop in `QuarryEntity` moveHead tail (layer
exhausted → next layer while `minY < targetY`, else FINISHED — lowest dig
layer is exactly minY); start `digFromY = minY-1` at default
digFromMaxY=false (`QuarryConfigLoader.java:119`, `QuarryEntity.java:533`).
Serpentine (`Area.java:247-289`): start column by layer parity, per-column
Z direction by (x even)^(y even), initZ by the same parity — ported as a
closed form in `Area::target` for every dig (totals invariant; unit order
tests updated and stated). Landed at gate: `Area::target` top-down z-x,
cursor persisted in NBT with a 64-examination per-tick budget (deep box is
cursor-safe by index arithmetic); bounded digs in `marker_bounds` and
`placement_bounds`; `frame_cells(dig)` expanded the dig box (wrong once
digs extend below the frame). Level read: `level.dimension_type(host)`
→ `LevelDimensionType.min_y` (Overworld live value −64 in the harness;
Nether/End shapes flow through the same live read, no per-dimension code).

Landed subset: placement digs now run from `frame.min.y − 1` down to
`floor = min_y + 1` read live at the fresh tick (`placement_bounds(pos,
facing, floor)`; floor above the first dig layer → `None` → legacy
default). Frame bounds are carried explicitly (`frame_cells(frame)`;
adoption stores the expanded frame, placement stores its frame, in NBT
`frameMinX..frameMaxZ`; pre-0.2.7 engines fall back to expanding the dig).
Marker and command digs remain frame-bounded (recorded deviation: upstream
applies DigMinY to every area; F/G/A–E numbers intact by design).

Evidence (0.2.7, 49,451 B, sha256
`3a76717e75ecb4f41227fe4a28c396e957705dfab4a9617b9131cb46e6e24dba`):
**GH-primary hosted pipeline** (manual template flow — `gh-slice.sh` absent
at gate; author repo `AdLf0208/quarryplus` branch
`test/github-actions-quarryplus`, template adapted with craft/control/
package steps): run **49531257788** e2e job green (default/SELFTEST/craft/
control/package steps all ✓) but ladder job failed `fmt --check` only;
fmt fixes pushed, run **49546084057 fully green** (ladder fmt/test/clippy +
e2e, 9m33s). Logs mirrored to
`ports/_shared/evidence/github-actions-probes/quarryplus/run-49531257788/`
and `…/run-49546084057/` and into this port's repin evidence dir. TDD
red/green iteration ran forwarded before the slot removal landed mid-slice
(red `EXIT:101`, green **38 passed** incl. hosted ladder unit.log);
delivered `.hmod` materialised by a local rebuild after the fmt fix —
sha256 identical to the hosted package build (`3a76717e…`, cmp-clean ×2
both places); check/fits hosted + verify-sdk-package 1/1 local.
`ports/quarryplus/AGENTS.md` GH-primary pointer line verified present and
preserved (this slice did not edit that file).

In-game hosted default A–H PASS + EXIT:0: E pre-link total now
`mined 0 of 13203` (placement dig to floor at y=100); F/G exact as 0.2.6
(F final 8 FE, G census 44/660). H redesigned low: quarry `(60,-60,0)`,
placement total **T=243** quoted from the level read (`min_y+1=-63`,
layers −61..−63 × 81) in the info line itself; census 0 at FE 0, feed
10000 → census **92**, FE identity `FE + 37×mined == 8620`; stall exact
`232 of 243` at 36 FE with serpentine evidence (`57,-63,4` air dug,
`57,-63,2` stone not yet — column x=57 walks z=10→4 done of 9); refeed →
`243 of 243`, `9593/10000 FE`, container cobblestone **243**, below-floor
probe `(60,-64,6)` still stone, outside column stone. SELFTEST=1 FAIL +
EXIT:1 at H: `placement total is 243, expected 324 (selftest flip;
observed T 243)`. CONTROL FAIL + EXIT:1 hosted. Craft probe PASS hosted
(both recipes exact). No screenshots (headless; no visual claim).

Coverage: DigMinY floor stop — tested (H floor layer dug, below-floor
stone intact, T from live read); serpentine order — tested (unit sequences
incl. odd negative layer + H stall cells); deep-box cursor/budget —
tested (H completion through stall+refeed); frame below-floor interaction
— tested (H frame census at top, dig below); marker/command bounded digs
— unchanged deviation (F/G/A–E exact); End/Nether min_y shapes — read
mechanism only (no per-dimension leg; recorded).

### Changelog for 0.2.7

> DigMinY floor and serpentine dig order: placement-default digs now
> continue below the frame to the level floor (min_y+1, read live), and
> every dig follows upstream's serpentine order. Marker and command digs
> remain frame-bounded.

## Next slice

Enchantments/upgrades — gap 3 above (efficiency/unbreaking/fortune/
silk-touch coefficients on the 25×hardness break cost and the 1+efficiency
energy-capacity multiplier, `PowerMap` coefficients re-derived). Assertion:
with an efficiency-enchanted source in the harness (gate first how a
quarry picks up enchantments at this pin — item component vs command-set
energy capacity), a stone break debits exactly `trunc(1.5 × 25 ×
efficiencyCoeff^level)` FE and the info buffer reads the multiplied
capacity; `SELFTEST=1` flip of the debit FAILs EXIT:1. Gate first:
enchanted-stack reads on the quarry item at this pin, whether the capacity
multiplier applies at placement only (upstream `updateMaxEnergyWith-
Enchantment` at setPlacedBy), and silk-touch drop behaviour through
`destroy_block` with a tool stack.

## Enchantments (2026-12-15, version 0.2.8)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-review,rust-port

Gate first (`gate-enchantments.txt`, before any edit; upstream re-cloned at
v21.1.165, deleted after findings). Formula re-derived: `PowerMap.java`
getBreakEnergy — `base = 25 × fortuneCoeff^fortune × silkCoeff^silk`,
`coefficient = hardness × effCoeff^efficiency / (1 + max(0, unbreaking))`,
cost = trunc(coefficient × base) FE (upstream internal ×ONE_FE cancels);
constants from `Default.QUARRY` (:121-133): eff 1.379729661461215,
fortune 1.5874010519681996, silk 4.0. Stone (1.5): plain 37, eff5 **187**,
unb3 **9**, fort3 **150**, silk **150**. Capacity:
`updateMaxEnergyWithEnchantment` (`QuarryEntity.java:224-227`) =
`maxEnergy × (1 + efficiency)`, applied at placement; levels read at every
break from the BE's `enchantments` component (`getEnchantments` :802-806,
break debit :606-611, fake pickaxe enchanted :586). Landed at gate: plain
`break_cost`, const capacity everywhere, plain tool.

Landed subset and deviations: pure `break_cost_enchanted` +
`capacity_for` (levels clamp ≥0 in the formula; command clamps 0..255 =
`ItemEnchantments.MAX_LEVEL`). Levels live in BE NBT ints set by the new
operator command `/quarryplus enchant <eff> <unb> <fort> <silk> <pos>`
(upstream carries them as a block-item component transferred at placement —
save-to-item class, not ported; debit-time read dynamics identical).
Capacity applies to the internal buffer clamp, the `/energy` command and
the info denominator; the registered energy domain stays 10,000 (cable
insert cap not per-block-entity dynamic — recorded). The destroy tool
carries the levels as its `minecraft:enchantments` component
(`set_components`, actuallyadditions precedent); upstream's extra custom
pickaxe-enchantment marker is not added (recorded). Move-head efficiency
travel factor not ported (slice-1 timing deviation stands).

Evidence (0.2.8, 51,182 B, sha256
`9a14391c5f95af31f022bd03f77eaa5cba8caac52c0a722f666e993183560a91`):
**GH-primary hosted** via `gh-slice.sh` (landed this slice; manual
workflow amendments on the test branch for package/craft/control steps).
Run 49531257788: e2e job green, ladder fmt-only fail. Run **49546084057
fully green** (ladder fmt/test/clippy + e2e incl. package ×2/check/fits,
default, SELFTEST, craft, control). TDD red hosted in run 49531257788's
ladder lineage (compile fail on missing APIs at push 9f5587d, mirrored in
`github-actions-probes/quarryplus/run-49531257788` fmt.log lineage) and
green **41 passed** in run 49546084057's ladder. Delivered `.hmod`
materialised by local rebuild on the fmt-fixed tree — sha256 identical to
hosted (`9a14391c…`, cmp-clean ×2 both places); verify-sdk-package 1/1.
`ports/quarryplus/AGENTS.md` GH-primary pointer verified present, untouched.

In-game hosted default A–I PASS + EXIT:0: plain debit 37 (`963/10000`);
efficiency 5 — feedback `Quarry enchanted: efficiency 5, unbreaking 0,
fortune 0, silk touch 0.`, denominator `/60000 FE`, debit **187**
(`9813/60000`); unbreaking 3 debit **9** (`991/10000`); fortune 3 debit
**150** (`850/10000`, cobble still +1 as vanilla stone fortune); silk
debit **150** with container `minecraft:stone x1` (silk drop through the
enchanted tool proven) and cobblestone still 4. One named identical-bytes
rerun: first I run mined during the reset window at stale FE (eff5 step
failed `10000/60000`); harness now drains FE to 0 before each reset —
assertions unchanged. SELFTEST=1 FAIL + EXIT:1 at the eff5 debit:
`expected … '9963/60000 FE', got 'Quarry: 9813/60000 FE, …'` (observed
debit named). F/G/H exact as 0.2.7 (F 8 FE, G 44/660, H T=243 census 92).
CONTROL FAIL + EXIT:1 hosted. Craft PASS hosted. No screenshots
(headless; no visual claim).

Coverage: efficiency coefficient + capacity — tested (debit 187, 60000
readback); unbreaking divisor — tested (9); fortune coefficient — tested
cost-side (150; stone drop count is fortune-invariant by vanilla rules —
recorded, no ore-drop leg); silk coefficient + drop — tested (150,
stone x1); level-0/plain — tested (37, all prior legs); modules/head
travel — not ported (gap 3 remainder).

### Changelog for 0.2.8

> Enchantment coefficients: /quarryplus enchant sets efficiency,
> unbreaking, fortune and silk-touch levels on a quarry; break costs and
> the energy capacity follow upstream's PowerMap formula exactly, and the
> destroy tool carries the enchantments so silk touch drops the block
> itself.

## Next slice

Modules — gap 3/4 remainder (pump fluid handling first): a pump module
lets the quarry drain fluids (`breakBlockFluid` 125 FE, dammed edges with
frame blocks) instead of skipping them. Assertion: with the module
installed (gate first how modules are carried at this pin — BE component
vs command-set, `QuarryModule` inventory upstream), a waterlogged/stone
cell in the dig area is drained at exactly 125 FE with the fluid edge
dammed by a frame cell, info fluid readout exact, container unchanged;
`SELFTEST=1` flip of the fluid debit FAILs EXIT:1. Gate first:
`block_entity_fluid` capability surface for tank storage, fluid read/write
routes in tick, and how the module presence is represented without the
upstream module inventory.

## Pump module (2026-12-16, version 0.2.9)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus/repin-7ec3f5b/gate-pumpmodule.txt`,
written before any edit; upstream re-cloned at v21.1.165 and deleted after the
findings). Class + tier unchanged: `content` / `machines`. Recut verdict: the
manifest already named the campaign pin `7ec3f5b…`, so no recut happened and the
pre-slice bytes were the 0.2.8 package `51182 B`
`9a14391c5f95af31f022bd03f77eaa5cba8caac52c0a722f666e993183560a91`, whose hosted
proof (run 49555001412: ladder + e2e + SELFTEST + control + craft + package all
green) was adopted as the resume baseline.

Upstream: `shouldRemoveFluid()` = the PUMP module in the module inventory
(`QuarryEntity.java:686-688`); `breakBlock()` enters REMOVE_FLUID on a fluid
target (`:404-411`); `removeFluid()` (`:495-518`) drains the connected chain
(`Area.getChainBlocks`, N/S/W/E/UP, XZ-bounded, `Area.java:92-115`), charges
`breakBlockFluid` (125, `PowerMap.java:121-133`) per chain cell, then for every
frame edge of every drained cell holding fluid charges one more 125 and damms
it with the frame's damming state; `removeFluidAt` (`:715-731`) stores one
bucket per source fluid. `useEnergy(..., force=true)` may drive energy negative
(`PowerEntity.java:109-121`).

### Landed subset and recorded deviations

- `/quarryplus pump <enabled> <pos>` (op 2) sets the BE's `pump` int. Upstream
  keeps a module item in a module inventory; this port has neither an item
  module inventory nor component transfer, so the command is the port-native
  representation (the 0.2.8 enchantment pattern).
- Pump action: pure `pump_chain` (flood fill, no DOWN, XZ bounded, y <= level
  top, capped at `MAX_PUMP_CHAIN` 1024), pure `pump_edges` (upstream
  `getEdgeForPos`/`isEdge`), `PumpPlan::cost` = 125 per drained or dammed cell,
  and `pump()` charging all-or-nothing. Deviations: upstream force-charges into
  negative FE, this port waits; upstream drains the whole chain in one action,
  this port caps one action at 1024 cells.
- World writes: chain cells to air, fluid edges to
  `quarryplus:frame[damming=true]`, both `BlockUpdateFlags::CLIENTS`
  (upstream `UPDATE_CLIENTS`).
- Tank: one 16-bucket tank registered with `r.block_fluids`, contents in the
  engine's `fluids` list, source fluids stored one bucket each. Deviations:
  upstream storage is unbounded and pushes to neighbours; this tank is
  bounded, has no ejection, and holds one fluid (a second fluid is refused);
  a `BucketPickup` block (cauldron) is set to air instead of being picked up.
- `/area` and `/link` now store `frame_bounds_of(area)` beside the dig, so the
  pump's chain bounds are the current area's frame, not a stale adoption frame
  (found in the first hosted pump run, fixed, re-proved).

### Pin surfaces per part (no blocked part)

`LevelRef::fluid_state` (generated host :2245), `LevelRef::set_block` (:2484),
`BlockUpdateFlags::CLIENTS` (`block/types.rs:197`),
`BlockStates::block_state_id` (`host/block_states.rs:25`, resolves
`quarryplus:frame[damming=true]`), `LevelRef::dimension_type` (:2156,
`LevelDimensionType { min_y, height }`), `Registrar::block_fluids`
(`parts/default_capabilities.rs:43`), `ModFluidTanks`
(`item/containers.rs:223-232`), `FluidKey::id` (:1667), `FluidState`
(`world/types.rs:145-180`).

### Evidence (0.2.9, 55,876 B, sha256 `6e4958cdb11359e18e7ef5781fcfbb9eeef518ebfe31fac5407a60e5fa85ebe3`, 46 entries)

TDD red first hosted: run 49792039500 ladder failed on the missing pump API
(`error[E0425]: cannot find function pump_chain`, `E0422 PumpPlan`,
`E0609 no field pumped on type runtime::Mining`, `E0433 Tank`) while the e2e
job stayed green on unchanged behaviour. (Run 49790096484 was a fmt-only red
and is not the recorded red.)

Green on the final bytes, hosted run **49804527786** (`test/github-actions-quarryplus`
head `c5ddc80`, GH backend; the route printed `ROUTE_DECISION backend=github`
after the Circle dispatch attempt answered HTTP 401 with the suspended token):
- ladder: `fmt EXIT:0`, `cargo test` -> **49 passed** (41 baseline + 6 pump
  runtime tests + 2 tank/info glue tests), `clippy EXIT:0`.
- package: `cargo horizon-mod build` x2 byte-identical, `CHECK_EXIT:0`,
  `FITS_EXIT:0`; `quarryplus 0.2.9 (native-mod, format
  native-1/7ec3f5b…/e59da90…, for 26.3)`, `55876 bytes, SHA-256 6e4958cd…`.
- in-game default **PASS + EXIT:0**, Phase J exact:
  `info(80,100,0): Quarry: 625/10000 FE, mined 0 of 1, done, inventory empty,
  pump 2 cells, tank 2000 mB minecraft:water` (1000 - 3 charged cells x 125 =
  625; the edge cell is both a chain cell and an edge, so it is charged twice
  and removed once, as upstream does), and
  `dig 80,99,0 -> minecraft:air; edge 81,99,0 -> quarryplus:frame; outside
  82,99,0 -> minecraft:stone; items 0`.
- inverted `SELFTEST=1` **FAIL + EXIT:1**: `FAIL: expected /quarryplus info
  to say 'pump 1 cells', got 'Quarry: 625/10000 FE, mined 0 of 1, done,
  inventory empty, pump 2 cells, tank 2000 mB minecraft:water'`.
- control game **FAIL + EXIT:1** (`Unknown block type 'quarryplus:quarry'`).
- craft probe **PASS + EXIT:0**: both recipes craft exact on the same bytes.
- no screenshot leg (headless); no visual claim.

### Coverage

| Family | Verdict |
|---|---|
| pump module flag + command | tested (Phase J: `/quarryplus pump 1` gates the action) |
| fluid chain drain | tested (unit BFS bounds/no-DOWN/cap + Phase J 2-cell chain) |
| frame-edge damming | tested (Phase J `81,99,0` -> `quarryplus:frame`) |
| 125 FE per drained/dammed cell | tested (Phase J 1000 -> 625 for 3 cells) |
| tank storage | tested (unit tank clamp/one-fluid + Phase J 2000 mB) |
| tank ejection to neighbours | not ported (bounded tank, no push; no ctl route to drive it) |
| BucketPickup (cauldron) handling | not ported (set to air; upstream picks up with a bucket) |
| module item inventory | not ported (command-set flag is the deviation) |
| other modules (bedrock, filter, repeat-tick, exp) | not ported (gap 3 remainder) |

### Changelog for 0.2.9

Pump module: /quarryplus pump installs the pump module on a quarry; a fluid
target is then drained with its connected chain at 125 FE per cell, fluid frame
edges are dammed with quarryplus:frame, and source fluids are kept in a
16-bucket tank the block now exposes. Without enough FE the quarry waits
instead of force-charging negative. Command-set areas now refresh their frame
bounds so the pump uses the current area's frame.

## Next slice

Bedrock module - gap 3 remainder (the next module after pump): upstream's
bedrock module lets the quarry break unbreakable blocks; `getBreakEnergy`'s
unbreakable branch costs `200 * breakBlockBase * (efficiency + 1)` FE
(`PowerMap.java:108-119`), and `shouldRemoveBedrock()` gates it
(`QuarryEntity.java`). Fits the machines tier: the pump's command-set module
flag and all-or-nothing FE pattern carry over unchanged. Assertion: a bedrock
cell in a one-block dig with `/quarryplus module bedrock` on is mined for
exactly the formula's FE (read back via `/quarryplus info`), while the same
cell without the module stays bedrock and keeps the FE, with a `SELFTEST=1`
flip of the debit failing `EXIT:1`. Gate first: whether the pin's
`destroy_block`/`machine_breaking` route accepts an unbreakable state, or
whether the module must write air itself after charging.

## Bedrock module (2026-12-16, version 0.2.10)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus/repin-7ec3f5b/gate-bedrockmodule.txt`,
verdict recorded in the brief before the first edit; upstream re-cloned at v21.1.165 and
deleted after the findings). Class + tier unchanged: `content` / `machines`. Recut verdict:
the manifest already named the campaign pin `7ec3f5b…`; the pre-slice bytes were the 0.2.9
package 55,876 B `6e4958cd…`.

Upstream: `shouldRemoveBedrock()` = the BEDROCK module in the module inventory
(`QuarryEntity.java:694-696`); `breakBlockModuleOverride` (`:655-680`) fires only for
`state.is(Blocks.BEDROCK)` with `hardness < 0`, skips bedrock outside the five layers above
`getMinBuildHeight()` (and in the Nether outside `122 < y < 127` with the default
`removeBedrockOnNetherTop=false`), charges the `getBreakEnergy` unbreakable branch
`200 × breakBlockBase × (efficiency + 1)` (`PowerMap.java:107-119`, `breakBlockBase` 25),
then `useEnergy(..., force=true)` and `level.setBlock(target, air, UPDATE_ALL)` itself:
never the destroy path, so no drops and no tool.

### Landed subset and recorded deviations

- `/quarryplus bedrock <enabled> <pos>` (op 2) sets the BE's `bedrock` int, the pump
  command's pattern. Upstream keeps a module item in a module inventory; the port has no
  module inventory or component transfer, so the command is the port-native
  representation (recorded deviation, same as 0.2.9's pump).
- Pure rules: `bedrock_cost(efficiency)` = `200 × 25 × (max(0, eff) + 1)` saturating;
  `bedrock_removable(y, min_y, dimension_id)` (the bottom five layers; the Nether default
  top window); `remove_bedrock(machine, area, cost)` charges all-or-nothing, advances the
  cursor and counts the cell as mined.
- Tick: a bedrock target with the module on and inside the window is charged and set to
  `minecraft:air` with `BlockUpdateFlags::NEIGHBORS | CLIENTS`. Without the module, or
  outside the window, the generic unbreakable skip runs and the FE is kept. Insufficient FE
  waits instead of force-charging negative (upstream `useEnergy(force=true)`; the pump's
  recorded deviation).
- Not ported: the `remove_bedrock_module` item and its install recipe, the
  `removeBedrockOnNetherTop` config option (the default false rule is ported), and the
  `AdvQuarryEntity` override.

### Pin surfaces per part (no blocked part)

`LevelRef::dimension_type` → `LevelDimensionType { id, min_y, height }`,
`LevelRef::set_block`, `BlockUpdateFlags::{NEIGHBORS, CLIENTS}`,
`BlockStates::block_state_id`, `BlockStates::destroy_speed` (the plain path's read),
`BlockEntityRef::data` / `::replace_data` (the command).

### Evidence (0.2.10, 57,268 B, sha256 `c3280efa88a4202ef4669423193454436bcb7a5d8fb52d35a3f4799314764def`, 46 entries)

TDD red first hosted: run **49888906072** ladder `unit.log EXIT:101` with 15 `E0425`
errors (`bedrock_cost`, `bedrock_removable`, `remove_bedrock`, `bedrock_enabled` not
found) while the e2e job stayed green on unchanged behaviour. (Run 49886357567 was a
fmt-only red and is not the recorded red.)

Green on the final bytes, hosted run **49904089480** (`test/github-actions-quarryplus`,
GH backend; `ROUTE_DECISION backend=github kind=full`, queue order GitHub first, no
Circle attempt):
- ladder: `fmt EXIT:0`, `cargo test` → **53 passed** (49 baseline + 3 bedrock runtime
  tests + 1 glue test), `clippy EXIT:0`.
- in-game default **PASS + EXIT:0**, Phase K exact: no module `40,-61,20 -> minecraft:bedrock`
  (info `6000/10000 FE`, `mined 0 of 1`, FE kept); module on `-> minecraft:air`
  (`1000/10000 FE`, `mined 1 of 1`, 5000 FE spent); outside the window
  `44,-55,20 -> minecraft:bedrock` (FE kept).
- inverted `SELFTEST=1` **FAIL + EXIT:1** at K:
  `FAIL: expected /quarryplus info to say '5000/10000 FE', got 'Quarry: 1000/10000 FE, mined 1 of 1, done, inventory empty'`.
- One named intermediate run **49892280914** failed the e2e (ladder green) at K2:
  `expected '1000/10000 FE', got '6000/10000 FE, mined 1 of 1'` - K1's buffered 6000 FE
  and K2's redundant re-feed overwrote the debit during the reset window; the harness now
  drains to 0 before the reset (Phase I's pattern), assertions unchanged.

Package: build ×2 byte-identical (`cmp` clean) at the port root; `check`
`CHECK_EXIT:0`, `fits` `FITS_EXIT:0`, `verify-sdk-package.py` 1/1.

### Coverage

| Family | Verdict |
|---|---|
| bedrock module flag + command | tested (Phase K `/quarryplus bedrock 1`) |
| unbreakable cost formula | tested (unit levels 0/1/5/clamped; Phase K 6000 → 1000) |
| bottom-window rule | tested (unit edges; Phase K inside vs outside) |
| Nether top window | unit only (no Nether leg; recorded) |
| no-module skip | tested (Phase K differential, FE kept) |
| module item + install recipe | not ported (the command flag is the deviation) |
| config `removeBedrockOnNetherTop` | not carried (the default false rule is ported) |
| drops from bedrock | none upstream (air write); Phase K inventory empty |

### Changelog for 0.2.10

> Bedrock module: /quarryplus bedrock installs the bedrock module on a quarry;
> bedrock within the five layers above the world bottom is charged upstream's
> unbreakable formula (200 × 25 × (efficiency + 1) FE) and set to air, while the
> module off or the bedrock outside the window leaves it and keeps the FE.

Visual: headless (the e2e harness launches the game with --headless and takes no frames; the only offscreen leg, the craft probe, asserts slots not pixels), no frames, no visual claim
CI: backend=github (ROUTE_DECISION backend=github kind=full); single backend: no other backend tried

## Next slice

Repeat-tick module - gap 3 remainder, the next module after bedrock (the 0.2.9
coverage row "other modules (bedrock, filter, repeat-tick, exp) | not ported (gap 3
remainder)"; bedrock is now tested). Upstream `repeatCount()` =
`RepeatTickModuleItem.stackSize() + 1` (`QuarryEntity.java:706-709`) and the break action
loops that many times per action (`:118`). Fits the machines tier: the pump/bedrock
command-set module flag carries over unchanged. Assertion: a quarry with
`/quarryplus repeat 1 <pos>` over two stone cells reads `mined 2` after the wait budget
that mines only 1 without the module, with the FE debited 2×37 and a `SELFTEST=1` flip of
the mined count failing `EXIT:1`. Gate first: exactly what the module's stack size means
at this pin (the port has no module item inventory), whether the repeated action re-reads
the cursor safely inside the per-tick examined budget, and whether a repeat can overrun a
finished area.
