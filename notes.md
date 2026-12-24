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

## Repeat-tick module (2026-12-17, version 0.2.11)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus/repin-7ec3f5b/gate-repeattick.txt`,
written before any edit; upstream re-cloned at v21.1.165 and deleted after the
findings). Class + tier unchanged: `content` / `machines`. Recut verdict: the
manifest already named the campaign pin `7ec3f5b…`; the pre-slice bytes were the
0.2.10 package 57,268 B `c3280efa88a4202ef4669423193454436bcb7a5d8fb52d35a3f4799314764def`.

Upstream: `RepeatTickModuleItem.java:33-45` - the module is a
`record RepeatTickModule(int stackSize)` made from `stack.getCount()` (`ZERO`
is 0) and found with `getModule(modules)`. `QuarryEntity.java:706-709`
`repeatCount()` = that stack size + 1 (no module -> 1), and `:116-139`
`serverTick` loops `for i in 0..repeatCount()` around the whole state machine,
returning early on `!hasEnoughEnergy()`, FINISHED or WAITING: the module is a
whole-tick accelerator (a stack of 1 runs two actions per tick), not a one-off
double break. `AdvQuarryEntity.java:94,262-263` and `AdvPumpEntity.java:74-76`
repeat the same pattern for their machines (out of scope).

### Landed subset and recorded deviations

- `/quarryplus repeat <stack> <pos>` (op 2) sets the BE's `repeat` int (clamped
  to 0..64, a real stack). Upstream keeps a module item in a module inventory;
  this port has none, so the command is the port-native representation (the
  0.2.8-0.2.10 pattern).
- Pure rules: `MAX_REPEAT_STACK` 64, `repeat_count(stack)` = clamp(stack, 0, 64)
  + 1, and `Repeats` - the tick's extra-action budget (`repeatCount - 1`),
  spent one per productive action and refused once `Area::target(cursor)` is
  `None`, so a repeat can never overrun a finished area.
- Tick: the repeat budget is created per tick; `Working`, `Broke`, a successful
  pump and a bedrock removal each offer the next action. Skips (air, fluid,
  unbreakable) do not spend it. The shared 64-target `Examined` budget still
  caps every tick, so a stack of 64 examines at most 64 targets.
- Not ported: the `repeat_tick_module` item and its install recipe.

### Pin surfaces per part (no blocked part)

No new surface: `BlockEntityRef::data` / `::replace_data`, command
registration and the existing tick loop carry it.

### Evidence (0.2.11, 58,507 B, sha256 `9c6635bd5a56f5015f64fadbd64e4a8aaba8ed206fe7b6a739661c53b9442872`, 46 entries)

TDD red first hosted: run **49916700688** ladder `unit.log EXIT:101` - 14 errors,
`E0425` `repeat_count`/`repeat_stack`/`MAX_REPEAT_STACK` and `E0433` `Repeats`
not found - while the e2e job stayed green on unchanged behaviour and
`fmt EXIT:0`.

Green on the final bytes, hosted run **49969580138** (`test/github-actions-quarryplus`
head `dd0be92`, GH backend; `ROUTE_DECISION backend=github kind=full`, queue
order GitHub first, no Circle attempt):
- ladder: `fmt EXIT:0`, `cargo test` -> **57 passed** (46 runtime + 11 glue;
  the slice adds 3 runtime tests and 1 glue test), `clippy EXIT:0`.
- in-game default **PASS + EXIT:0**, Phase L: plain short budget **2 mined**;
  module stack 1 in the same budget **3 mined** and then **`0/10000 FE, mined 4
  of 20`** (all 148 FE spent, stable); container 4.
- inverted `SELFTEST=1` **FAIL + EXIT:1** at L:
  `FAIL: expected /quarryplus info to say 'mined 2 of 20', got 'Quarry: 0/10000 FE, mined 4 of 20, working, inventory minecraft:cobblestone x4'`.
- Named intermediate runs, each a calibration, none a green claim: **49923838050**
  first exposed a real port off-by-one - `Repeats::new` held the full
  `repeatCount`, so the plain run also ran two actions per tick and mined 10;
  fixed to `repeatCount - 1` extra actions (the runtime test expectation was
  corrected with it). **49926674120/49933699777/49944191579** calibrated the
  plain short-budget read against chat-command tick latency (6, 6, 3 observed),
  **49948299338/49954461806** the module read (5, then 3 because the container
  is cumulative across legs - each leg now has its own quarry and column), and
  **49961701374** had the default PASS and a correct SELFTEST failure the
  workflow rejected because the selftest line lacked its `(selftest, must fail)`
  marker.

Package: build x2 byte-identical (`cmp` clean) at the port root; `check`
`CHECK_EXIT:0`, `fits` `FITS_EXIT:0`, `verify-sdk-package.py` 1/1
(`sdk-check-fits-repeattick.log`).

One rebuild is recorded: the first delivered package was 58,506 B
`65579222…`; a README-only edit (the README is packed) required rebuilding it to
58,507 B `9c6635bd…`. `src/` and `tools/` are unchanged from hosted run
49969580138, which neither copies nor compiles README.md.

### Coverage

| Family | Verdict |
|---|---|
| repeat-tick module flag + command | tested (Phase L `/quarryplus repeat 1`) |
| repeat action count (stack + 1) | tested (unit 0/1/5/clamp; Phase L two actions per tick) |
| per-tick action loop | tested (Phase L: plain 2 vs module 4 for the same 148 FE) |
| finished-area stop | tested (unit `Repeats` past the end; Phase L ends 4 of 20 at 0 FE) |
| module item + install recipe | not ported (the command flag is the deviation) |
| other modules (filter, exp) | not ported (gap 3 remainder) |

### Changelog for 0.2.11

> Repeat-tick module: /quarryplus repeat <stack> installs the repeat-tick
> module on a quarry; the tick then runs stack+1 actions per tick (upstream's
> repeatCount), which doubles the mining rate at a stack of 1 and never runs
> past the dig's end.

Visual: headless (the e2e harness launches the game with --headless and takes no frames; the only offscreen leg, the craft probe, asserts slots not pixels), no frames, no visual claim
CI: backend=github (ROUTE_DECISION backend=github kind=full); single backend: no other backend tried

## Next slice

Filter module - gap 3 remainder, the next module after repeat-tick (the 0.2.9
coverage row "other modules (bedrock, filter, repeat-tick, exp) | not ported";
bedrock and repeat-tick are now tested). Upstream's filter module makes the
quarry skip or keep drops by an item filter held in the module inventory
(`QuarryEntity.shouldSkip`/the filter module item). Fits the machines tier: the
command-set module flag and the skip path in the tick loop carry over. Gate
first: what the filter reads at this pin (no module item inventory, so the
filter list would be command-set), whether the skip path can consult it before
`target_cost`, and whether a skipped target still consumes the examined budget.
Assertion: a dig over one filtered block and one unfiltered block with the
filter installed reads `mined 1` (the filtered cell stays, no FE for it) while
the same dig without it reads `mined 2`, with a `SELFTEST=1` flip failing
`EXIT:1`.

## Filter module (2026-12-17, version 0.2.12)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus/repin-7ec3f5b/gate-filtermodule.txt`,
written before any edit; upstream re-cloned at v21.1.165 and deleted after the
findings). Class + tier unchanged: `content` / `machines`. Recut verdict: the
manifest already named the campaign pin `7ec3f5b…`; the pre-slice bytes were the
0.2.11 package 58,507 B `9c6635bd…`. Jar re-derived: sha1 `52ab6b6e…`, sha256
`6d3f8b43…`, `license = "GNU Lesser General Public License v3.0"`. Registry:
`main` head `5eaf6d0b…` carries 0.2.9; **PR #2684 is OPEN (mergedAt null)** with
0.2.10 + 0.2.11; 0.2.12 was unused.

Upstream: `FilterModuleItem` is a `ConverterModule` whose set of
`MachineStorage.ItemKey` (item + component patch) lives on the module item's
`ITEM_KEY_LIST_COMPONENT` (2 GUI rows by default = 18 unique entries); its
conversion is `ItemConverter.ToEmptyConverter`, applied to block drops after a
successful break (`QuarryEntity.java:617`), to swept item entities (:553) and to
minecart contents (:568). **It voids drops; it never skips targets** - the block
is still broken and paid for and `mined` still advances.

**Brief correction.** The previous `## Next slice` (and the brief that followed
it) guessed "mined 1 with filter" from a supposed `shouldSkip`; there is no
such path at v21.1.165. The faithful landed assertion is therefore: both cells
`mined 2 of 2`, the filtered drop absent, the unfiltered one kept, and the
no-filter control keeps both. Inventing a skip would add a mechanic upstream
does not have (refused by the campaign's "do not invent mechanics" rule).

### Landed subset and recorded deviations

- `/quarryplus filter <pos:block_pos> <id:text>` (op 2) toggles one canonical
  item id in the BE's `filter` NBT string list: add when absent (refused at 18
  with a message), remove when present. The id is validated with
  `host.item_key` and stored as `Identifier::to_string()`. Upstream installs a
  module item through a module inventory and fills its GUI; this port has
  neither, so the command is the port-native representation (the 0.2.8-0.2.11
  pattern). A `word` argument cannot carry an id's `:` (measured in game, run
  49979348267); the greedy `text` kind can, and `pos` therefore comes first.
- Pure rules: `MAX_FILTER_ITEMS` 18, `Filter` (`new` dedups and caps, `toggle`,
  `contains`, `keeps`, `ids`, `len`, `is_empty`).
- Tick: after a break, each drop is stored only if `filter.keeps` its item id
  (canonical id read from the item key). The break itself, its FE cost and the
  `mined` counter are untouched.
- `/quarryplus info` appends `, filter N` when the list is non-empty.
- The examined budget: `examined.try_one()` runs before every skip decision
  (`src/lib.rs`), so a target skipped by `target_cost() == None` or
  `Tick::Skipped` still consumes the 64-target per-tick budget. The filter adds
  no skip path, so this is unchanged by the slice.
- Not ported: the `filter_module` item and its install recipe, the GUI
  container, component-patch matching (id-only here), and the item-entity /
  minecart sweep the conversion also covers (those families are not ported).

### Pin surfaces per part (no blocked part)

`text` greedy argument (bwncr `sound:text` precedent), `Identifier::parse`,
`host.item_key` (`host/items.rs:22`), `ItemKey::id(host)`,
`Tag::List`/`Tag::String`/`Compound` insert-get-remove, `BlockEntityRef::data` /
`::replace_data`, `LevelRef::destroy_block` drops.

### Evidence (0.2.12, 60,799 B, sha256 `0af8af9189d777f2d3d39480fb061fae207c805d38d7a9394f5166c66eca8961`, 46 entries)

TDD red first hosted: run **49977265807** ladder `unit.log EXIT:101` - 19
errors (`E0433` `Filter` not found in this scope/`runtime`, `E0425`
`MAX_FILTER_ITEMS`, `read_filter`, `write_filter` not found) while `fmt EXIT:0`
and the e2e job stayed green on unchanged behaviour (PASS + EXIT:0, inverted
SELFTEST EXIT:1). Run 49974608366 was a fmt-only red and is not the recorded
red.

Named intermediates, none a green claim for the final bytes: **49979348267**
ladder failed clippy (`method keeps is never used`) and the e2e failed at Phase
M - `FAIL: unexpected unknown-item reply ''` - because a `word` argument stops
at the `:` of an item id, so the command never ran; fixed with the greedy
`text` kind and a production use of `keeps`. **49985591065** was fully green but
is superseded: its SELFTEST failed at L (the previous slice's flip), so M's own
flip was unreachable; the flip moved L→M in `tools/e2e.sh` and the final run
below is the recorded one.

Green on the final bytes, hosted run **49994766566** (`test/github-actions-quarryplus`
head `6329733`, GH backend; `ROUTE_DECISION backend=github kind=full`, queue
order GitHub first, no Circle attempt):
- ladder: `fmt EXIT:0`, `cargo test` -> **62 passed** (57 baseline + 4 filter
  runtime tests + 1 filter glue test), `clippy EXIT:0`.
- in-game default **PASS + EXIT:0**, Phase M exact: unknown-id refusal
  `Unknown item 'minecraft:not_an_item'.`; `Quarry filter module:
  minecraft:cobblestone added, 1 item(s).`; info `0/10000 FE, mined 0 of 2,
  working, inventory empty, filter 1`; after 1,000 FE
  `951/10000 FE, mined 2 of 2, done, inventory minecraft:dirt x1, filter 1`
  (stone 37 + dirt 12 = 49 FE; the filtered cobblestone was voided, the block
  still mined); control quarry without the filter
  `951/10000 FE, mined 2 of 2, done, inventory minecraft:cobblestone x1,
  minecraft:dirt x1`.
- inverted `SELFTEST=1` **FAIL + EXIT:1** at M:
  `FAIL: expected /quarryplus info to say 'inventory minecraft:cobblestone x1',
  got 'Quarry: 951/10000 FE, mined 2 of 2, done, inventory minecraft:dirt x1,
  filter 1'`.
- no screenshot leg (headless); no visual claim.

Package: build x2 byte-identical (`cmp` clean) at the port root; `check`
`CHECK_EXIT:0`, `fits` `FITS_EXIT:0` (`sdk-check-fits-filtermodule.log`),
`verify-sdk-package.py quarryplus` 1/1.

### Coverage

| Family | Verdict |
|---|---|
| filter list + command (toggle, cap 18, unknown-id refusal) | tested (unit cap/dedup/toggle; Phase M add + refusal) |
| drop voiding after the break | tested (Phase M filtered cobblestone 0, dirt kept, mined 2) |
| no-filter differential | tested (Phase M control keeps both) |
| info readout | tested (Phase M `filter 1`) |
| examined budget on skipped targets | measured, unchanged (code order; no filter skip path) |
| module item + install recipe | not ported (the command is the deviation) |
| filter GUI container | not ported |
| component-patch matching | not ported (id only) |
| item-entity / minecart sweep | not ported (families absent) |

### Changelog for 0.2.12

> Filter module: /quarryplus filter toggles item ids in a quarry's filter list;
> after a break the listed drops are voided while the block is still mined and
> paid for (upstream's drop converter), the unlisted drops are kept, and the
> same dig without the filter keeps everything.

Visual: headless (the e2e harness launches the game with --headless and takes no frames; the only offscreen leg, the craft probe, asserts slots not pixels), no frames, no visual claim
CI: backend=github (ROUTE_DECISION backend=github kind=full); single backend: no other backend tried

## Next slice

Experience module - gap 3 remainder, the last module named in the 0.2.9 coverage
row "other modules (bedrock, filter, repeat-tick, exp)": upstream's ExpModule
collects XP from broken blocks/entities into the quarry's storage
(`getExpModule`/`addExp`, `QuarryEntity.java:560-562`). Fits the machines tier:
the command-set module flag pattern carries over. Assertion: mine one
XP-dropping block (e.g. coal ore) with `/quarryplus exp 1` and read back the
stored XP via `/quarryplus info`, against the same dig with the module off
storing none, with a `SELFTEST=1` flip failing `EXIT:1`. Gate first: whether the
pin's break path returns XP at all (`destroy_block` returns drops only), and
what surface stores/displays XP without an XP capability.

## Experience module (2026-12-17, version 0.2.13)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus/repin-7ec3f5b/gate-expmodule.txt`,
written before any edit; upstream re-cloned at v21.1.165 and deleted after the
findings). Class + tier unchanged: `content` / `machines`. Recut verdict: the
manifest already named the campaign pin `7ec3f5b…`; the pre-slice bytes were the
0.2.12 package 60,799 B `0af8af91…`.

Upstream: `ExpModule.java:10-23` (`addExp`/`getExp`/`getModule`),
`ExpModuleItem.java` (points on the item's `HOLDING_EXP_COMPONENT`; `use()` gives
them to the player), `QuarryEntity.java:549-562` (at `x % 3 == 0 && z % 3 == 0`
the experience orbs in `AABB(target).inflate(5)` are summed and added to the
module, then killed - only when `shouldCollectExp()`), `:604-625` (the break
events' experience is added after a successful break), `:698-703`
(`shouldCollectExp`/`getExpModule`).

### Landed subset and recorded deviations

- `/quarryplus exp <enabled> <pos>` (op 2) sets the BE's `exp` int; the held
  points are the `expPoints` int. Upstream keeps both on a module item in a
  module inventory; this port has none, so the command and the saved compound
  are the port-native representation (the 0.2.8-0.2.12 pattern).
- Tick: at a target where `sweep_position` (`x % 3 == 0 && z % 3 == 0`), with
  the module on, `experience_orbs` reads the orbs in the target's box inflated 5,
  pure `sweep_points` sums `value × count` each, `add_exp` stores the total
  (saturating, never negative), and every orb is made worthless with
  `set_experience_orb` then discarded. The removal is deferred to the level's
  departure sweep, so the zeroing keeps a later sweep in the same tick from
  counting the same orbs twice (measured: 10 instead of 5, run 50013059627).
- `/quarryplus info` appends `, exp N` when the module is on.
- Deviations: the exp module item, its recipe and the module inventory are not
  ported; the claim path (upstream `use()` gives the points to the player) is
  not ported - the points stay stored and shown. Block XP is not added from the
  break event as upstream does: the pin's `destroy_block` spawns it as orbs
  (the one level drop path runs experience once), so it is swept at the next
  sweep target like any other orb.

### Pin surfaces per part (no blocked part)

`LevelRef::destroy_block` experience (host/levels.rs:1173-1189),
`ServerHost::experience_orbs` (host/entities.rs:115-123), `ExperienceOrb
{ value, count }` (game.rs:318-330), `EntityRef::discard`
(mod_api_generated_host.rs:1427), `ServerHost::set_experience_orb`
(host/entities.rs:107-114), `BlockEntityRef::data`/`::replace_data`, command
registration.

### Upstream defect fixed

`QuarryEntity.java:557-558` sums `ExperienceOrb::getValue()` only. At this pin an
orb is worth `value` once per merged orb (`count`): "each pickup gives value once
and takes one off" (entities.rs orb comment; horizon-mod-vocab changes/
experience-orb-merge-counts.toml: "To merge to an exact total, write into's value
and count"). A merged orb is undercounted upstream; the port sums `value × count`
and still discards every orb. A user notices only that no XP is lost when orbs
merge.

### Evidence (0.2.13, 62,951 B, sha256 `48881f5c4438b9c6f39d73138fe7d4cdc0d9c496b5cba6cc404e5857f2581042`, 46 entries)

TDD red first hosted: run **50006395757** ladder `unit.log EXIT:101` - 28 errors
(`E0422` `Orb`, `E0425` `sweep_position`/`orb_points`/`sweep_points`/`add_exp`,
`E0061` `info_line`) while `fmt EXIT:0` and the e2e job stayed green on unchanged
behaviour (PASS + EXIT:0, inverted SELFTEST EXIT:1).

Green on the final bytes, hosted run **50016952012**
(`test/github-actions-quarryplus`, GH backend; `ROUTE_DECISION backend=github
kind=full`, queue order GitHub first, no Circle attempt):
- ladder: `fmt EXIT:0`, `cargo test` -> **68 passed** (62 baseline + 4 runtime
  exp tests + 2 glue tests), `clippy EXIT:0`.
- in-game default **PASS + EXIT:0**, Phase N exact: N1 `888/10000 FE, mined 2
  of 2, done, inventory minecraft:cobblestone x1, exp 5` (sculk_catalyst is the
  pin's constant 5 XP; coal ore is 0..2 and could be vacuous - the gate's
  correction); N2 module off `888/10000 FE, mined 2 of 2, done, inventory
  minecraft:cobblestone x1` (no exp), then switched on
  `1000/10000 FE, mined 0 of 2, done, inventory minecraft:cobblestone x1, exp 5`
  (the orbs the off leg left behind are swept).
- inverted `SELFTEST=1` **FAIL + EXIT:1** at N:
  `FAIL: expected /quarryplus info to say 'exp 6', got 'Quarry: 888/10000 FE, mined 2 of 2, done, inventory minecraft:cobblestone x1, exp 5'`.
- One named intermediate run **50013059627** failed the e2e (ladder green, 68
  passed) at N2's second sweep: `exp 10` instead of 5 - the orb removal is
  deferred, so two sweep positions in one tick re-read the same orbs; fixed by
  zeroing each orb before the discard, assertions unchanged.
- no screenshot leg (headless); no visual claim.

Package: build ×2 byte-identical (`cmp` clean) at the port root; `check`
`CHECK_EXIT:0`, `fits` `FITS_EXIT:0`
(`sdk-check-fits-expmodule.log`), `verify-sdk-package.py quarryplus` 1/1.

### Coverage

| Family | Verdict |
|---|---|
| exp module flag + command | tested (Phase N `/quarryplus exp 1`) |
| orb sweep at x/z % 3 positions | tested (N1 stores the catalyst's 5; N2 sweeps only after enabling) |
| merged-orb accounting (value × count) | tested (unit; the pin's orb total) |
| module-off differential | tested (N2 stores none and the orbs stay) |
| stored-points readout | tested (Phase N `exp 5`) |
| five-block sweep box | tested (N1/N2 orbs inside it are swept) |
| exp_module item + recipe | not ported (the command flag is the deviation) |
| claim path (module item `use()`) | not ported (the points stay stored and shown) |
| block XP added from the break event | not ported as such: it spawns as orbs and is swept (deviation above) |
| item-entity / minecart sweep | not ported (families absent) |

### Changelog for 0.2.13

> Experience module: /quarryplus exp installs the experience module on a
> quarry; at upstream's x/z multiples of 3 the XP orbs a broken block leaves
> within five blocks are stored in the quarry and removed, and info reads the
> stored points. The module off stores nothing and leaves the orbs.

Visual: headless (the e2e harness launches the game with --headless and takes no frames; the only offscreen leg, the craft probe, asserts slots not pixels), no frames, no visual claim
CI: backend=github (ROUTE_DECISION backend=github kind=full); single backend: no other backend tried

## Next slice

Item-entity sweep - the other half of the x/z % 3 branch the exp slice just used
(upstream `QuarryEntity.java:551-554`: `ItemEntity` within `AABB(target).inflate(5)`
is converted by the item converter and killed; the port's drops already go
straight into the nine slots, so this family collects item entities that exist in
the world - player-dropped or spilled stacks). Fits the machines tier: the sweep
position, the box and the discard are all landed. Gate first: the pin's item
entity read surface (`entities_in` with `entity_kind` vs a dedicated item list)
and whether an item entity's stack can be read and stored with `store_drop`
without a stack-write error. Assertion: drop a known stack (e.g. 3 diamonds) as
an item entity inside a sweep target's box, feed FE, and read the container
count 3 (the entity gone), against the module-less control keeping it in the
world, with a `SELFTEST=1` flip failing `EXIT:1`.

## Item-entity sweep (2026-12-17, version 0.2.14)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus/repin-7ec3f5b/gate-itementitysweep.txt`,
written before any edit; upstream re-cloned at v21.1.165 and deleted after the findings).
Class + tier unchanged: `content` / `machines`. Recut verdict: the manifest already named
the campaign pin `7ec3f5b…`; the pre-slice bytes were the 0.2.13 package 62,951 B
`48881f5c…`. Jar re-derived: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, `license = "GNU Lesser
General Public License v3.0"`, version 21.1.165. Registry: GitHub `main` head
`5eaf6d0b…` carries 0.2.9; **PR #2684 "Update quarryplus 0.2.13" is OPEN (mergedAt
null)** with 0.2.10–0.2.13; **0.2.14 was unused**.

Upstream (`QuarryEntity.java:549-555`, `breakBlock`): at `target.getX() % 3 == 0 &&
target.getZ() % 3 == 0`, every `ItemEntity` in `new AABB(target).inflate(5)` with a
non-empty stack is run through `itemConverter` and added to storage, then killed
(`i.kill()`). The converter is the identity unless the filter module is installed
(`ToEmptyConverter`, the 0.2.12 family). The branch is **not module-gated** - the earlier
Next-slice guess of a "module-less control keeps it" was wrong: with no module the stack is
collected. What gates it is upstream's `hasEnoughEnergy()` before the state machine
(`PowerEntity.java:67-69`: `enabled && getEnergy() > 0`), so a 0-FE quarry never reaches it.

### Landed subset and recorded deviations

- Tick: at a target where pure `sweeps(machine.energy, target)` holds (energy > 0 and the
  x/z multiples of 3 - the gate above), `level.entities_in` lists the box's entities,
  `host.item_entity` narrows each to a dropped item, `ItemEntityRef::stack` reads its
  complete stack, the filter's `keeps` decides (void when listed, as the converter does),
  and `store_drop` fills the nine slots when pure `stores_whole` says the whole stack
  fits; the entity is then `discard`ed. The experience sweep of the same branch is
  unchanged and now shares the block.
- Deviation: upstream's `MachineStorage` is unbounded, so it always stores and kills; this
  port's nine slots are not, so a stack that cannot be stored whole stays in the world
  instead of losing its overflow. An entity whose stack is voided by the filter is still
  removed (upstream kills after converting).
- Behaviour change from the measured intermediate run 50033533813: the sweep used to run
  at 0 FE too (the port checked energy only for the break); upstream returns before the
  action, so `sweeps` now enforces `energy > 0` for the whole branch.
- Not ported: the chest-minecart sweep of the same branch (`:565`, needs a minecart
  container read).

### Pin surfaces per part (no blocked part)

`LevelRef::entities_in` (generated :1971, `Level.getEntities` box), `Host::item_entity`
(host/item_entities.rs:11), `ItemEntityRef::stack` (generated :1672), `EntityRef::discard`
(generated :1427), `ItemStack::{item,count,damage,set_count}`; the dedicated whole-level
`LevelRef::item_entities` (:1968) was not used because upstream bounds the box.

### Evidence (0.2.14, 64,456 B, sha256 `982e67d0ec29aa518881a846efb6c3bf97d889b41a937da25f1f497444ceada4`, 46 entries)

TDD red first hosted: run **50029168407** (`test/github-actions-quarryplus` head
`5f5af59`, GH backend) - ladder **FAILURE**, `unit.log` `EXIT:101` with 6 ×
`error[E0425]: cannot find function stores_whole in this scope`, while the e2e job stayed
green on unchanged behaviour (check run `e2e … SUCCESS`). Logs mirrored to
`ports/_shared/evidence/github-actions-probes/quarryplus/run-50029168407/`.

Named intermediate (calibration, not a green claim): run **50033533813** (head `74be088`)
ladder green, e2e failed `FAIL: the summoned diamond entity is not there (0)` - the
0-FE sweep consumed the item before the harness pre-check; fixed with `sweeps` plus
summoning the item before the quarry exists.

Green on the final bytes, hosted run **50040624402** (`test/github-actions-quarryplus`
head `b7f56790`, GH backend; `ROUTE_DECISION backend=github kind=full`, queue order
GitHub first, no Circle attempt):
- ladder: `fmt EXIT:0`, `cargo test` → **72 passed** (68 baseline + 3 `stores_whole` + 1
  `sweeps` runtime tests), `clippy EXIT:0`.
- in-game default **PASS + EXIT:0**, Phase O exact: O1 sweep target 926 FE
  (`Quarry: 926/10000 FE, mined 2 of 2, done, inventory minecraft:leaf_litter x1,
  minecraft:wheat_seeds x1, minecraft:diamond x3, minecraft:cobblestone x2`), container
  diamonds **3**, diamond entities left **0**; O2 non-sweep control container diamonds
  **0**, diamond entities left **1**; O3 filter listing diamonds container diamonds **0**,
  diamond entities left **0**.
- inverted `SELFTEST=1` **FAIL + EXIT:1** at O:
  `FAIL: expected /quarryplus info to say 'minecraft:diamond x4', got 'Quarry: 926/10000 FE, mined 2 of 2, done, inventory minecraft:leaf_litter x1, minecraft:wheat_seeds x1, minecraft:diamond x3, minecraft:cobblestone x2'`.
- no screenshot leg (headless); no visual claim.

Package: build ×2 byte-identical (`cmp` clean) at the port root; `check`
`CHECK_EXIT:0`, `fits` `FITS_EXIT:0` (`sdk-check-fits-sweep.log`),
`verify-sdk-package.py quarryplus` 1/1 (`verify-sdk-package-sweep.log`). One rebuild is
recorded: the first delivered package was 64,261 B `6608744a…`; a README-only edit (the
README is packed) required rebuilding it to 64,456 B `982e67d0…`. `src/` and `tools/` are
unchanged from hosted run 50040624402, which neither copies nor compiles README.md.

### Coverage

| Family | Verdict |
|---|---|
| item-entity sweep at x/z%3 targets | tested (unit `sweeps`; Phase O1) |
| five-block box read (`entities_in` + item narrowing) | tested (O1 stores, O2 keeps, O3 voids) |
| whole-stack storage (`stores_whole`) | tested (unit empty/merge/full/partial/empty-drop; O1 container 3) |
| non-sweep differential | tested (O2 entity kept, container 0) |
| filter converter on swept stacks | tested (O3 voided, entity still removed) |
| 0-FE gate (upstream `hasEnoughEnergy`) | tested (unit; measured difference run 50033533813) |
| full-inventory overflow | not stored: entity stays (unit; upstream unbounded storage) |
| chest-minecart sweep | not ported (family absent; `:565`) |

### Changelog for 0.2.14

> Item-entity sweep: at upstream's x/z multiples of 3 a quarry now collects the dropped
> item entities within five blocks into its inventory and removes them, through the filter
> module's converter when installed; and the sweep (like upstream's state machine) only
> runs while the quarry has FE.

Visual: headless (the e2e harness launches the game with --headless and takes no frames; the only offscreen leg, the craft probe, asserts slots not pixels), no frames, no visual claim
CI: backend=github (ROUTE_DECISION backend=github kind=full); single backend: no other backend tried

## Next slice

Chest-minecart sweep - the last part of the same x/z%3 gather-drops branch
(`QuarryEntity.java:565-573`: `MinecartChest` in the same box, its container contents
through the converter into storage, `clearContent()` then `kill()`), gated by
`shouldRemoveMinecarts()`. Fits the machines tier: the sweep position, box, converter and
storage are landed. Assertion: a chest minecart with a known stack inside a sweep
target's box loses it (container gains it) while a non-sweep control keeps it, with a
`SELFTEST=1` flip failing `EXIT:1`. Gate first: the pin's minecart entity read
(`entities_in` + a minecart handle with container slots, or `item_entity`-like narrowing),
whether a minecart's slots can be read/cleared from the tick, and how the module flag is
represented (command-set, the module pattern).

## Chest-minecart sweep (2026-12-17, version 0.2.15)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus/repin-7ec3f5b/gate-chestminecart.txt`,
written before any edit; upstream re-cloned at v21.1.165 and deleted after the findings).
Class + tier unchanged: `content` / `machines`. Recut verdict: the manifest already named
the campaign pin `7ec3f5b…`; the pre-slice bytes were the 0.2.14 package 64,456 B
`982e67d0ec29aa518881a846efb6c3bf97d889b41a937da25f1f497444ceada4`. Jar re-derived: sha1
`52ab6b6e…`, sha256 `6d3f8b43…`, `license = "GNU Lesser General Public License v3.0"`,
version 21.1.165. Registry: GitHub `main` head `5eaf6d0b…` carries 0.2.9; **PR #2684
"Update quarryplus 0.2.14" is OPEN (mergedAt null)** with 0.2.10–0.2.14; **0.2.15 was unused**.

Upstream (`QuarryEntity.java:564-573`, the tail of the gather-drops branch): at
`x % 3 == 0 && z % 3 == 0`, `if (shouldRemoveMinecarts())` collects every alive
`MinecartChest` in `new AABB(target).inflate(5)`, flat-maps every slot
(`IntStream.range(0, c.getContainerSize()).mapToObj(c::getItem)`) through `itemConverter`
into `storage`, then for each cart `clearContent()` and `kill()`. `shouldRemoveMinecarts()`
(`:711-713`) is `PlatformAccess.config().removeMinecartWithChest()`, a config defined
`true` at `QuarryConfigLoader.java:116`. The converter is the identity without the filter
module and `ToEmptyConverter` with it (the 0.2.12 family).

### Landed subset and recorded deviations

- `/quarryplus minecart <enabled> <pos>` (op 2) sets the BE's `minecart` int; an absent key
  is on, matching the config's default `true`. Upstream has a config file; this port has
  none, so the command is the port-native representation (the 0.2.8–0.2.14 pattern).
- Tick: at a target where `sweeps(energy, target)` holds (0.2.14's gate), a chest minecart
  in the same five-block box is read through the `ENTITY_ITEMS` capability
  (`host.minecart` + `MinecartKind::Chest` narrow it), each non-empty slot goes through the
  filter's converter (void when listed), and the kept stacks are checked with the pure
  `minecart_plan` before anything moves. Only when the whole cart fits are the kept stacks
  stored, then every slot is extracted inside `host.transaction` and the cart discarded.
  The discard comes last because a discarded chest minecart still drops what it holds
  (the SDK says so), which is exactly why upstream clears first.
- Deviations: the nine slots are bounded, so a cart that cannot be stored whole stays
  wholly in the world (upstream's `MachineStorage` is unbounded and always moves it -
  the 0.2.14 item-entity rule); the flag is command-set, not a config file; no partial
  store.
- Not ported: the `minecart` item and its recipe, the config file itself.

### Pin surfaces per part (no blocked part)

`LevelRef::entities_in`, `ServerHost::minecart` (`host/minecarts.rs:6-12`),
`MinecartRef::kind` (`MinecartKind::Chest`, `entity/types.rs:992-1011`),
`ENTITY_ITEMS` (`entity/entity_capability.rs:35-57`) with
`ResourceHandler::{size,resource,amount,extract}` (`content/resource.rs:489-535`),
`ItemResource::{item,as_stack,to_stack}` (`content/resource.rs:139-166`),
`HostTransaction::transaction` (`item/transaction.rs:146-149`), `EntityRef::discard`.

### Evidence (0.2.15, 67,577 B, sha256 `990850198891253d895f834aacb815b5ce2f8cb4116000681070922bc7a453e0`, 46 entries)

TDD red first hosted: run **50057149567** (`test/github-actions-quarryplus` head `9de53c0`,
Sengi-managed GitHub runner) - ladder `unit.log EXIT:101` with 22 errors (`E0422`
`SweepDrop`, `E0425` `minecart_plan`/`removes_minecarts`/`minecart_enabled`) while the e2e
job stayed green on unchanged behaviour (`EXIT:0`, inverted SELFTEST `EXIT:1`). Run
50051775114 before it was a fmt-only red and is not the recorded red.

Green on the final bytes, hosted run **50084882914** (`test/github-actions-quarryplus`
head `3d58913`, `ROUTE_DECISION backend=sengi kind=full runner_label=sengi-basic-4-ubuntu-2404`
- the GitHub Actions workflow on a Sengi-managed runner; the earlier green run
**50080495132** ran GitHub-hosted with identical source bytes and is superseded because the
hosted package does not carry `README.md`, which is not in `prepare`'s copy set - the README
was committed to the test branch and this run rebuilt the package with it):
- ladder: `fmt EXIT:0`, `cargo test` → **75 passed** (72 baseline + 2 `minecart_plan`/
  `removes_minecarts` runtime tests + 1 glue test), `clippy EXIT:0`.
- in-game default **PASS + EXIT:0**, Phase P: P1 sweep target cart `{count: 3, Slot: 0b,
  id: "minecraft:diamond"}` → `container diamonds 3, chest minecart after: No entity was
  found` (info `926/10000 FE, mined 2 of 2, done, inventory minecraft:leaf_litter x5,
  minecraft:diamond x3, minecraft:cobblestone x2`); P2 non-sweep differential
  `container diamonds 0` and the cart still holds its 3 diamonds; P3 `/quarryplus minecart 0`
  `container diamonds 0` cart kept, then `/quarryplus minecart 1` + area reset + 1,000 FE
  `container diamonds 3, chest minecart after: No entity was found`; P4 filter listing
  diamonds `container diamonds 0 cobblestone 4, chest minecart after: No entity was found`
  (the cart's 2 cobblestone plus the 2 mined stone).
- inverted `SELFTEST=1` **FAIL + EXIT:1** at P: `FAIL: expected /quarryplus info to say
  'minecraft:diamond x4', got 'Quarry: 926/10000 FE, mined 2 of 2, done, inventory
  minecraft:leaf_litter x5, minecraft:diamond x3, minecraft:cobblestone x2'`.
- no screenshot leg (headless); no visual claim.

Named intermediates, none a green claim: **50071352629** e2e failed at P1's pre-check
(`the summoned chest minecart is not there (0)`) because `ctl entities` lists only mobs,
dropped items and orbs - never minecarts - so the harness now probes the cart with
`data get entity`; **50074538085** failed at P3-on because x=161 is not a multiple of 3
(`161 % 3 == 2`) so the switch-on leg never reached a sweep position (moved to 162), and
P4's cobblestone expectation had to count the 2 mined stone (4); **50077881543** failed at
P4 - `the filter kept 3 cart diamonds, expected 0` - a real glue bug: the tick stored
every cart slot instead of only the converter-kept ones, fixed by storing from the kept
list (assertions unchanged). **50067259954** was routed to BuildPulse and cancelled before
any job because the requested 4x runner label was not configured; it is infrastructure,
not a product verdict, and the next dispatch ran GitHub-hosted.

Package: `gh-slice.sh mirror` deployed the hosted artifact - `PACKAGE_SIZE=67577`,
`PACKAGE_SHA256=990850198891253d895f834aacb815b5ce2f8cb4116000681070922bc7a453e0`,
`BUILD1_SHA256 == BUILD2_SHA256 == PACKAGE_SHA256`, `BUILD_CMP=identical`, `CHECK_EXIT=0`,
`FITS_EXIT=0` (`7ec3f5b made for`), `verify-sdk-package.py quarryplus` **1/1** (package matches
the tree, every packed file the tree's bytes).

### Coverage

| Family | Verdict |
|---|---|
| chest-minecart sweep at x/z%3 targets | tested (unit `removes_minecarts`; Phase P1) |
| cart container read (`ENTITY_ITEMS`) | tested (P1 contents probe, P1 store) |
| whole-cart storage plan | tested (unit `minecart_plan`; P1/P3 store 3) |
| non-sweep differential | tested (P2 cart and contents kept) |
| command switch | tested (P3 off keeps, on sweeps) |
| filter converter per slot | tested (P4 voids diamonds, keeps cobblestone) |
| cart moved wholly or not at all | unit only (full-inventory cases; in game a cart always fit) |
| minecart item + recipe | not ported (the command flag is the deviation) |
| config file `removeMinecartWithChest` | not carried (the command represents it) |

### Changelog for 0.2.15

> Chest-minecart sweep: at upstream's x/z multiples of 3 a quarry now moves every chest
> minecart's contents through the filter converter into its inventory, empties the cart
> and removes it; a cart that cannot be stored whole stays in the world, and
> /quarryplus minecart switches the sweep (on by default, as upstream's config is).

Visual: headless (the e2e harness launches the game with --headless and takes no frames; the only offscreen leg, the craft probe, asserts slots not pixels), no frames, no visual claim
CI: backend=github (ROUTE_DECISION backend=sengi kind=full runner_label=sengi-basic-4-ubuntu-2404 on run 50084882914 - the GitHub Actions workflow on a Sengi-managed runner); single backend: no other backend ran

## Next slice

The quarry's own block state - gap 6 above ("`facing` stays at its default north" and
"the `working` state is carried but never set, so the idle top texture shows"). Upstream
sets `working` while the state machine runs and `facing` from placement; both properties
are already carried in the content. Fits the machines tier: the tick, the state and the
`LevelRef::set_block` write are landed. Assertion: while a fed quarry mines a stone cube,
`ctl block` on the quarry reads `working=true`, and `working=false` once the area is
finished, with a `SELFTEST=1` flip failing `EXIT:1`. Gate first: whether a block entity
may write its own block state from `block_entity_tick` at this pin (the reverted-write
rule is about BE NBT), the placement-facing read (`host.block_state_string`, proven in
0.2.4), and the exact upstream `working` transitions (`QuarryEntity`/`QuarryState`).

## Working block state (2026-12-18, version 0.2.16)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus/repin-7ec3f5b/gate-workingstate.txt`, written
2026-12-17 before any edit; upstream re-cloned at v21.1.165 and deleted after the findings).
Class + tier unchanged: `content` / `machines`. Recut verdict: the manifest already named the
campaign pin `7ec3f5b…`; the pre-slice bytes were the 0.2.15 package 67,577 B
`990850198891253d895f834aacb815b5ce2f8cb4116000681070922bc7a453e0`. Jar re-derived: sha1
`52ab6b6e…`, sha256 `6d3f8b43…`, `license = "GNU Lesser General Public License v3.0"`, version
21.1.165. Registry: at the gate `main` head `f16d74cc…` carried 0.2.9 and **PR #2684 "Update
quarryplus 0.2.15" was OPEN (mergedAt null)** with 0.2.10-0.2.15; re-checked before finishing,
#2684 **merged 2026-12-17T19:00:45Z**, `main` head `7d90519e…` carries 0.2.15, and **0.2.16 is
unused**.

Upstream (`QuarryState.java`, `QuarryEntity.java:224-261,286-290,130-145`):
`isWorking(state)` is false for `FINISHED` and `WAITING` and true for every other state; every
state *change* writes `working` with `Level.setBlock(..., UPDATE_ALL)`; a placed quarry starts
`WAITING` (`QuarryBlock.setPlacedBy`), `WAITING` ends only at `energy > maxEnergy/200`, an active
state is kept while the quarry waits for FE (`serverTick`'s `hasEnoughEnergy` early return), and
the area's exhaustion sets `FINISHED`.

### Landed subset and recorded deviations

- `Mining.started` (saved as the `started` int in the block entity compound) is the port's
  `WAITING` equivalent: `start_threshold(capacity) = capacity/200`, `mark_started` runs at the
  tick top (strictly greater, like `waiting()`), and `working_state(machine) = started &&
  !finished` mirrors `QuarryState.isWorking`.
- The tick writes the property through `ServerHost::set_block_property` (the pin's documented
  `UPDATE_ALL` property write: "as a furnace's tick sets its `lit` … The block entity stays",
  `horizon-mod-vocab/src/host/block_states.rs:58-83`) on every tail path, including the
  frame-construction early return. It changes only `working` on the live state, so `facing` is
  kept and `false` means "already the value".
- `facing` is not touched: the placed state comes from the game at placement, the e2e places
  with `/setblock`, and the adoption offsets already read facing. It is the remaining half of
  gap 6.

### Pin surfaces per part (no blocked part)

`ServerHost::set_block_property` (`BlockStatesServerHost`, `host/block_states.rs:58-83`), the
saved compound (`BlockEntityRef::data`/`::replace_data`) for `started`.

### Evidence (0.2.16, 68,938 B, sha256 `4020aecd39a5abab8167a296d9ed40a2ee7eec6aae972e65a82d36345fa22e38`, 46 entries)

TDD red first hosted: run **50095956864** - ladder `unit.log EXIT:101` with 13 errors (`E0425`
`start_threshold`/`working_state`/`mark_started`, `E0609` no field `started` on `Mining`,
`E0560` struct `Mining` has no field named `started`) while the e2e job stayed green on
unchanged behaviour (PASS + EXIT:0, inverted SELFTEST EXIT:1).

Named intermediates, none a green claim: **50192583907** (ladder red: `mark_started` missing in
the glue), **50193628599** (ladder green, e2e failed), **50198695281** (fmt-only red),
**50199267009** (ladder green with 79 tests, e2e failed at Phase Q - `FAIL: the quarry at
190,100,0 reads working=false, expected true` - the in-game measurement that the write was
missing on that path), **50200559579** and **50203810539** (both green, superseded: the
property was written as a rebuilt full state text through `LevelRef::set_block`; the final form
is the pin's documented `ServerHost::set_block_property`).

Green on the final bytes, hosted run **50208352057** (`test/github-actions-quarryplus` head
`547855a`, `ROUTE_DECISION backend=groundbox kind=full override=--backend` - the GitHub Actions
workflow on a Groundbox-managed runner; a Sengi dispatch 50205691325 was cancelled while queued
behind Sengi saturation):
- ladder: `fmt EXIT:0`, `cargo test` -> **78 passed** (the slice adds 2 runtime tests for
  `start_threshold`/`mark_started`/`working_state` and 1 glue NBT round-trip test),
  `clippy EXIT:0`.
- in-game default **PASS + EXIT:0**, Phase Q: a placed, unfed quarry reads `working=false`
  (WAITING); after 74 FE (two 37-FE breaks) it reads `working=true` while it waits for FE; after
  the area finishes `working=false`.
- inverted `SELFTEST=1` **FAIL + EXIT:1** at Q: `FAIL: the quarry at 190,100,0 reads
  working=false, expected true`.
- no screenshot leg (headless); no visual claim.

Package: `gh-slice.sh mirror` deployed the hosted artifact - `PACKAGE_SIZE=68938`,
`PACKAGE_SHA256=4020aecd39a5abab8167a296d9ed40a2ee7eec6aae972e65a82d36345fa22e38`,
`HOSTED_MANIFEST_SHA256` equal, the workflow's two builds compared byte-identical,
`CHECK_EXIT=0`, `FITS_EXIT=0` (`7ec3f5b made for`), `verify-sdk-package.py quarryplus` **1/1**
(package matches the tree, every packed file the tree's bytes; the README is packed from the
test branch - prepare's copy set excludes it, so the port README was committed to the branch
before the final dispatch).

### Coverage

| Family | Verdict |
|---|---|
| `working` while an active quarry mines | tested (Phase Q2; SELFTEST flips Q3) |
| `working` kept while an active dig waits for FE | tested (unit `a_started_quarry_keeps_working_without_energy_until_it_finishes`; Phase Q2 at 0 FE after two breaks) |
| `working=false` in WAITING (fresh placement) | tested (unit; Phase Q1) |
| `working=false` in FINISHED | tested (unit; Phase Q3) |
| start threshold 0.5 %, strictly greater | tested (unit 50/51 at 10,000, 300 at 60,000) |
| `started` saved with the machine | tested (glue NBT round trip) |
| `facing` from placement | not ported (gap 6 remainder - the placed state is the game's) |

### Changelog for 0.2.16

> The quarry's own `working` block state now follows the machine: a placed quarry starts not
> working (upstream's WAITING), it turns working once its buffer passes 0.5 % of the capacity,
> stays working while an active dig waits for FE, and turns back off when the area is
> finished - written on every tick through the pin's documented block-property call.

Visual: headless (the e2e harness launches the game with --headless and takes no frames; the only offscreen leg, the craft probe, asserts slots not pixels), no frames, no visual claim
CI: backend=groundbox (ROUTE_DECISION backend=groundbox kind=full override=--backend (route said groundbox) on run 50208352057 - the GitHub Actions workflow on a Groundbox-managed runner); single backend: no other backend produced evidence (a Sengi dispatch 50205691325 was cancelled while queued behind Sengi saturation)

## Next slice

`facing` from placement - the other half of gap 6 ("`facing` stays at its default north. The
arrival hook names the block id, not the placed state"). The `working` property is now written
from the tick; `facing` is still whatever the game set (north in the e2e's `/setblock`), while
the marker-adoption offsets already read it. Fits the machines tier: the block state is
carried with six facing values, the adoption geometry is landed and the property write is
proven. Assertion: place the quarry facing east (a player placement or a `/setblock …
[facing=east]`), link markers so the adopted area's offsets depend on facing, and read back
both the block's `facing` property and the adopted area's exact bounds via `/quarryplus info` -
the same marker rectangle must produce a different area than the north placement - with a
`SELFTEST=1` flip failing `EXIT:1`. Gate first: how a `/setblock`-placed state differs from a
player-placed one at this pin (does `setPlacedBy` run?), whether the arrival hook can read the
placed state instead of the id, and which adoption offsets are facing-relative.

## Facing from placement (2026-12-18, version 0.2.17)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus/repin-7ec3f5b/gate-facingplacement.txt`,
written before any edit; upstream re-cloned at v21.1.165 commit `42d30e43…` and deleted
after the findings). Class + tier unchanged: `content` / `machines`. Recut verdict: the
manifest already named the campaign pin `7ec3f5b…`; the pre-slice bytes were the 0.2.16
package 68,938 B `4020aecd39a5abab8167a296d9ed40a2ee7eec6aae972e65a82d36345fa22e38`. Jar
re-derived: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, `license = "GNU Lesser General Public
License v3.0"`, version 21.1.165. Registry: GitHub `main` head `c42dafc6…` carries 0.2.15;
**PR #2838 "Update quarryplus 0.2.16" is OPEN (mergedAt null)**; **0.2.17 was unused**.

Upstream: `QuarryBlock.java:62-65` `getStateForPlacement` returns the default state with
`FACING` = the placer's direction reversed (`ctx.getPlayer() == null ? NORTH :
ctx.getPlayer().getDirection().getOpposite()`); `:103-150` `setPlacedBy` then reads that
state's facing for marker adoption and the static area.

### Landed subset and recorded deviations

- Pure `runtime::placement_facing(yaw)` = the opposite of `Direction.fromYRot(yaw)`
  (`[south, west, north, east][floor(yaw / 90 + 0.5) & 3]`); `Facing::name` is the
  serialized inverse of `from_name`.
- Glue: `BlockPart::state_for_placement` (the pin's vanilla `Block.getStateForPlacement`
  hook) answers `state_with_property(state, "facing", …)` for `quarryplus:quarry`, so the
  placed state itself carries the facing before `setPlacedBy`/adoption run.
- `/setblock` names the state itself and runs neither placement hook (upstream too): the
  e2e's R2 control depends on it.
- Deviation: a placer with no direction (a dispenser's context, yaw 0) reads north, which
  is upstream's null-player default; no dispenser leg was run (unit only).

### Traps this slice cost (measured, not guessed)

1. **`block_entity_part` does not dispatch block hooks.** A Part registered only through
   it answers block-entity hooks; `StateForPlacement` never reached it (run 50284475782:
   the item-placed quarry read `facing=north`). `Registrar::block_part` feeds the block
   table (`Parts.blocks`, `index_hooks` in `horizon-mod-vocab/src/parts/shared.rs`), and
   the block Part is now its own `QuarryBlockPart` registered there beside the ticking
   `Quarry` block-entity Part.
2. **The server places with its own player's yaw.** `ctl place` aims the view, but the
   click packet uses the server player's rotation, which lags the aim (probe run
   50297838711: a canary answer proved the hook ran while the context yaw was in the
   south bucket). The e2e now sets the view (`ctl look 90 0`), waits, and asserts the
   server-side `Rotation` readback `[90.0f, 0.0f]` before placing.

### Pin surfaces per part (no blocked part)

`BlockPart::state_for_placement` (`mod_api_generated.rs:9702`; hook declaration
`horizon-mod-vocab/src/hooks/state_for_placement.rs`), `StateForPlacementEvent
{ dimension, state, context, fluid }`, `PlacementContext::yaw`
(`horizon-mod-vocab/src/world/snapshots.rs:9-30`), `LevelHost::{state_block,
state_with_property}` (`world/types.rs:1578+`), `Registrar::block_part`
(`parts/blocks.rs:53`), and the engine's answer application
(`horizon-world/src/level/place.rs:307-330`).

### Evidence (0.2.17, 71,015 B, sha256 `d77fe929f4232c45810c2ce4c78a8fe0828feeb0ebbf6ab504ab12bd47cb6bd5`, 46 entries)

TDD red first hosted: run **50277571355** ladder `unit.log EXIT:101` - 12 errors (`E0425`
`placement_facing` ×11, `E0599` `name` on `Facing`) - while `fmt EXIT:0` and the e2e job was
skipped by `needs: ladder`.

Named intermediates, none a green claim: **50278931147** ladder fmt-only red (one long
line); **50279698005** ladder green (79 passed) and package built, e2e failed at R1 with
`facing=north` (the block hook was not dispatched: trap 1); **50283051388** after
`block_part`, e2e launch exited 3 (control socket never opened; the launch output was
discarded by the old harness, so the launch log is now captured on failure); **50284475782**
R1 again `facing=north` (trap 2 still unmeasured); **50297838711** probe run (canary
answered west for the north bucket): the quarry read `facing=west` and adopted 36, proving
the hook runs while the server yaw was in the south bucket; **50286612396** was routed to
Sengi and cancelled after 70 min queued (Sengi 30 active vs max 8), then re-dispatched
GitHub-hosted.

Green on the final bytes, hosted run **50300801197** (`test/github-actions-quarryplus` head
`3ce5b6f`, `ROUTE_DECISION backend=github kind=full run=50300801197
runner_label=ubuntu-24.04` - an explicit `--backend github` override because the route
said groundbox and both third-party backends were at capacity):
- ladder: `fmt EXIT:0`, `cargo test` -> **79 passed** (78 baseline + 1 placement test),
  `clippy EXIT:0`.
- package: built x2 byte-identical, `CHECK_EXIT=0`, `FITS_EXIT=0`; **71,015 B** sha256
  `d77fe929…`, deployed by `gh-slice.sh mirror` (`package-deployed.txt`, hosted manifest
  sha equal).
- in-game default **PASS + EXIT:0**, Phase R exact: `player Rotation before place:
  [90.0f, 0.0f]`; the item-placed quarry at (201,100,24) reads `facing=east`; its four
  north-rectangle markers are consumed (`mined 0 of 36`, `inventory
  quarryplus:marker x4` refund); the north-facing `/setblock` control at (211,100,24)
  keeps the identical 5x5 rectangle (`facing=north`, every marker present, `mined 0 of
  13203`) - the same marker rectangle bounds **36** for east and **13203** for north.
- inverted `SELFTEST=1` **FAIL + EXIT:1**: `FAIL: expected /quarryplus info to say 'mined
  0 of 36', got 'Quarry: 0/10000 FE, mined 0 of 13203, working, inventory empty'`.
- no screenshot leg (headless); no visual claim.

`verify-sdk-package.py quarryplus`: **1/1 verified** - package matches the tree (every
packed file the tree's bytes), 79 tests, clippy 0 warnings, check/fits manifest exits 0.

### Coverage

| Family | Verdict |
|---|---|
| facing from item placement (yaw -> facing) | tested (unit quadrants/edges; Phase R1 east from yaw 90) |
| `facing` property readback | tested (R1/R2 `execute if block`) |
| marker adoption reads the placed facing | tested (R1 adopts from the north cell) |
| north-facing differential (same rectangle) | tested (R2 no adoption, markers kept, 13203) |
| `/setblock` explicit state | tested (R2 names the state; no placement hook runs) |
| dispenser placement (no player) | unit only (yaw 0 -> north; no dispenser leg) |

### Changelog for 0.2.17

> The quarry's facing now comes from placement: a quarry placed from the item faces the
> placer (upstream's `getStateForPlacement`), so marker adoption and the placement-default
> area follow the direction the player placed it in. `/setblock` still names its own
> state.

Visual: headless (the e2e harness launches the game with --headless and takes no frames; the only offscreen leg, the craft probe, asserts slots not pixels), no frames, no visual claim
CI: backend=github (ROUTE_DECISION backend=github kind=full override=--backend (route said groundbox) on run 50300801197); first tried sengi -> queued 70 min behind Sengi saturation (run 50286612396, 30 active vs max 8), cancelled; fallback github

## Save-to-item (2026-12-18, version 0.2.18)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (before any edit): `python3 var/autopilot/licence-gate.py quarryplus` exit 0
(LGPL-3.0-only, status ported -> dispatchable) and `python3 var/autopilot/dispatch-gate.py
quarryplus` exit 0 (registry: OURS on main -> an Update, never an Add). Class + tier
unchanged: `content` / `machines`. Registry at the gate: GitHub `main` carried 0.2.15;
**PR #2838 "Update quarryplus 0.2.17" is OPEN (mergedAt null)** with 0.2.16 + 0.2.17;
**0.2.18 was unused** (re-checked before finishing: #2838 still open). The pre-slice bytes
were the 0.2.17 package 71,015 B
`d77fe929f4232c45810c2ce4c78a8fe0828feeb0ebbf6ab504ab12bd47cb6bd5`. Jar re-derived:
sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B, `license = "GNU Lesser General Public
License v3.0"`, version 21.1.165.

Upstream: QuarryPlus's loot table carries a custom `quarryplus:machine_loot_function`
that saves the machine's block entity onto its item (FINDINGS item 7; the port replaced
it with the vanilla self-drop pool because the function is a Java class). NeoForge's
equivalent carrier is vanilla's `minecraft:block_entity_data` component:
`BlockItem.updateCustomBlockEntityTag` merges a payload whose `id` names the placed
block entity into the new block entity, and `BlockItemExtension.onBlockPlacedBy` then
notices the mod. The campaign proved this route in game on `rftoolsutility` 0.2.1
(ARCHITECTURE.md §3, the "Loot cannot carry a mod block entity" row).

### Landed subset and recorded deviations

- `Hooks::block_drops`: when the broken state is `quarryplus:quarry`, the drop whose
  item is `quarryplus:quarry` gets `minecraft:block_entity_data` = the block entity's
  saved compound (read through `LevelHost::block_entity_data`, held through the event)
  tagged `id = "quarryplus:quarry"`. The quarry item is resolved once in `register`
  (`r.item_key`) because the hook's read-only level host has no item registry.
- `Registrar::block_container_keeps_contents(&block)`: the nine slots stay in the block
  entity on removal instead of scattering (`Containers.dropContents`), so the payload is
  their only route back and no stack is duplicated - upstream moves them onto the item
  the same way. A removal that drops nothing (`/setblock`) loses them, as in vanilla.
- `ItemPart::on_block_placed_by` on the quarry item (`QuarryItemPart`): vanilla has
  already merged the payload before the notice, and the hook writes the restored mining
  state back through this build's clamps - the energy to the capacity the restored
  enchantment levels allow (pure `runtime::restored_energy`), the same clamp a fresh read
  applies. A valid save is unchanged by it; it only bounds a carried value.
- Not ported: the upstream loot function itself (a Java class) - this is its behaviour,
  not its code. The pump tank's contents travel inside the same payload (the saved
  `fluids` list) but are not asserted in game this slice.
- Deviation: the payload is the whole saved compound (no per-component split): the
  block entity's saved data is exactly what the placement merge expects.

### Pin surfaces per part (no blocked part)

`Hooks::block_drops` (`BlockDropsEvent { dimension, pos, state, breaker, breaker_entity,
block_entity, tool, drops, experience, cancelled }`), `LevelHost::state_block` /
`::block_entity_data`, `ItemDrop::stack`, `ItemStack::apply_components`,
`Registrar::item_key` / `::item_part` / `::block_container_keeps_contents`,
`ItemPart::on_block_placed_by` (`OnBlockPlacedByEvent { stack, placer, pos, state, face,
click }`), `Host::block_entity`, `BlockEntityRef::data` / `::replace_data`,
`Compound`/`Tag` insert/get.

### Evidence (0.2.18, 73,994 B, sha256 `413a7da50d5c83107fcc7c1dafc171e7ea6af0609620ff34986a6a498d387232`, 46 entries)

TDD red first hosted: run **50367172661** (GitHub-hosted) - `fmt EXIT:0`, ladder
`unit.log EXIT:101` with 6 x `error[E0425]: cannot find function restored_energy in this
scope`, e2e skipped by `needs: ladder`. (Its first dispatch, Sengi run 50308785795,
queued 36 min at 34/8 capacity and was superseded by the GitHub-hosted run through the
workflow's concurrency group.)

Green on the final bytes, hosted run **50394492512**
(`ROUTE_DECISION backend=github kind=full run=50394492512 runner_label=ubuntu-24.04`; the
earlier green **50390475650** on the first delivered bytes - 73,889 B `0ae5f1c5…` - is
superseded: the placement hook's normalization was made observable afterwards).
- ladder: `fmt EXIT:0`, `cargo test` -> **81 passed** (79 baseline + 1
  `restored_energy` runtime test + 1 carried-payload glue test), `clippy EXIT:0`.
- package: `cargo horizon-mod build` x2 byte-identical (`BUILD_CMP=identical`),
  `CHECK_EXIT=0`, `FITS_EXIT=0` (`7ec3f5b made for`); 73,994 B `413a7da5…`, deployed by
  `gh-slice.sh mirror` (`package-deployed-savetoitem.txt`).
- in-game default **PASS + EXIT:0**, Phase S exact: the plain quarry item reads
  `0/10000 FE, … inventory empty`; the charged quarry reads `926/10000 FE, mined 2 of 2,
  done, inventory minecraft:cobblestone x2`, its block entity id is
  `quarryplus:quarry`; after the survival break and pickup (`picked-up quarry items: 1,
  cobblestone in the player's inventory: 0`) the placed item reads the same
  `926/10000 FE, mined 2 of 2, done, inventory minecraft:cobblestone x2`; the carried
  `progress` (hand-written 99 by `/data merge block`) reads back `3` - the placement
  hook's clamp, the only writer of that value on a finished quarry - so the ItemPart is
  proven, not just registered.
- inverted `SELFTEST=1` **FAIL + EXIT:1** at S: `FAIL: expected /quarryplus info to say
  '0/10000 FE', got 'Quarry: 926/10000 FE, mined 2 of 2, done, inventory
  minecraft:cobblestone x2'`.
- no screenshot leg (headless); no visual claim.

### Found while proving it: the carried block loot never dropped

The first survival break produced no item at all (`drops: {}`, `items_left_on_ground: 0`,
no item entity server-side). The carried loot tables wrote their condition in the
retired 1.21 spelling `{"condition": "minecraft:survives_explosion"}`; the pin's loot
engine reads the condition kind from `type` only (`horizon-items/src/items.rs`,
`LootContext::condition`: an object without `type` has kind `""` and returns false), so
the pool was skipped and the block dropped nothing. Both `quarry.json` and
`marker.json` are rewritten to `{"type": "minecraft:survives_explosion"}`, and the break
then dropped the quarry item (`Teleported Quarry Plus to Player…` on the pickup leg).
The marker table had the same defect (never exercised in game before).

### Coverage

| Family | Verdict |
|---|---|
| block_drops carries the block entity | tested (Phase S: 926 FE + 2 cobblestone restored) |
| payload tagged with the type id | tested (`data get block` id + the restore applying; unit payload test) |
| keeps_contents (no scatter, no duplicate) | tested (player cobblestone 0 after the break and pickup) |
| on_block_placed_by clamp | tested (unit `restored_energy`; Phase S3: carried progress 99 → stored 3) |
| plain-item differential | tested (S1: 0 FE, empty inventory) |
| tank contents in the payload | carried in the saved compound; not asserted in game this slice |
| upstream loot function | not ported (its behaviour is; the function is Java) |

### Changelog for 0.2.18

> Save-to-item: a quarry broken by a player now drops its item carrying the block
> entity as vanilla minecraft:block_entity_data, so placing it back restores the FE,
> the inventory, the area and the mining state (clamped to this build's capacity);
> the nine slots stay with the block entity instead of scattering. The carried loot
> tables' condition spelling was fixed for the 26.3 loot engine (they dropped nothing).

Visual: headless (the e2e harness launches the game with --headless and takes no frames; the only offscreen leg, the craft probe, asserts slots not pixels), no frames, no visual claim
CI: backend=github (ROUTE_DECISION backend=github kind=full override=--backend (route said github) on run 50394492512); single backend: no other backend tried

## Next slice

The quarry's custom GUI - gap 5 above ("The recipe viewer/GUI is the vanilla 3 x 3
menu, not the custom screen"). Upstream opens its own `GeneralScreenHandler` over the
nine slots; the port registers `minecraft:generic_3x3`. Fits the machines tier with the
stated client half (the pin maps screens to `native_menu`/`native_screen`): the block
entity, the nine slots and the menu are landed. Gate first: a mod menu name the pin
resolves (`MOD_MENUS`), the menu-opening hook for a block use, and the client screen
registration at this pin. Assertion: a quarry holding mined cobblestone, right-clicked,
opens the mod screen (`ctl screen` names it, not `minecraft:generic_3x3`), the nine
slots read the cobblestone through `ctl menu`, and `ctl click-slot` moves it to the
player; a position with no quarry opens no mod screen; a `SELFTEST=1` flip of the
screen-name assertion fails `EXIT:1`.

## Custom GUI (2026-12-19, version 0.2.19)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus/repin-7ec3f5b/gate-customgui.txt`, written before
the first edit of the slice; upstream re-cloned at `v21.1.165` commit `42d30e43…` and deleted after
the findings). Class + tier unchanged: `content` / `machines` (the client half is the screen the
same package draws). `licence-gate.py` exit 0, `dispatch-gate.py` exit 0 (OURS on main -> Update).
Jar re-derived from `licence-cache`: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B,
`license = "GNU Lesser General Public License v3.0"`, version 21.1.165. Registry: GitHub `main`
carries 0.2.15; **PR #2838 "Update quarryplus 0.2.18" is OPEN (mergedAt null)** with 0.2.16-0.2.18;
**0.2.19 was unused**. Pre-slice bytes: the 0.2.18 package 73,994 B
`413a7da50d5c83107fcc7c1dafc171e7ea6af0609620ff34986a6a498d387232`.

Upstream: `QuarryBlockNeoForge.java:24` opens `new GeneralScreenHandler<>(quarry, ModuleContainer::new)`
(a `MenuProvider`: title = the block's name); `ModuleContainer.java` lays module slot `i` at
`44 + (i % 5) * 18, 27 + (i / 5) * 18`, the main inventory at `8 + v*18, 84 + h*18` and the hotbar at
y 142 (a 176 x 166 panel); `ModuleScreen.java` draws `quarry_module.png` and its labels.

### Landed subset and recorded deviations

- **Own menu type**: `data/quarryplus/horizon/menu/quarry_menu.json` (`{"slots": 9}`) registered as
  `quarryplus:quarry_menu`; `ModContainer.menu` names it (the vanilla `minecraft:generic_3x3` is
  gone). `Screen` layout in `runtime::screen_slot` + `SCREEN_*`: upstream's module grid for the nine
  storage slots, the inventory at (8, 84), a 176 x 166 panel.
- **`BlockEntityPart::screen`** answers the layout for `quarryplus:quarry`.
- **Right click opens it through `right_click_block`** (`Player::open_menu` against the block
  entity). Measured: the engine's plain-click path never opens a mod block's content menu at this
  pin - only vanilla block classes emit `OpenMenu` (`horizon-world/src/level/interact.rs:441-490`
  lists chests, furnaces, stonecutter... a stone-templated mod block matches none), so the first T
  run stayed `screen=playing`. The proven route is the cookingforblockheads one; both sides consume
  the click on the quarry so a held item is not used behind the menu, and a refused open leaves
  the click to the game.
- **Deviations**: `screen_draw` is not ported (Horizon draws the plain panel, the title and the
  inventory label; `own_labels`/`own_background` stay false, upstream draws its own texture). The
  GUI shows the nine storage slots, not upstream's module inventory (modules are command flags in
  this port). The filter and experience module containers are not shown.

### Pin surfaces per part (no blocked part)

`ModContainer.menu`, content `MenuType` (`horizon-mod-package/src/content.rs:911`),
`BlockEntityPart::screen` with `ScreenEvent { block }`, `Screen { width, height, slots,
inventory_x, inventory_y, .. }`, `Hooks::right_click_block` (`HostSide`, `BlockClick`,
`cancellation_result`), `PlayerRef::open_menu` (`host/players.rs:1184`), `LevelRef::block`,
`BlockRef::id`, `ServerHost::block_entity`/`player`, content menu registration
(`horizon-client-render/src/containers.rs:77`), the client screen resolution
(`open_native_screen` -> `native_screen`).

### Evidence (0.2.19, 77,363 B, sha256 `eb5db9449de5e3a3b94c12c41cfd2f2d93a267e0f2cd8764f5e2b0c69364c9c9`, 47 entries)

TDD red first hosted: run **50405585204** - `fmt EXIT:0`, `unit.log EXIT:101` with 6 errors (5 x
`E0425` `screen_slot`, 1 x `E0425` `screen`), the e2e job skipped by `needs: ladder`.

Named intermediates, none a green claim: **50406873354** fmt-only red (one import wrap);
**50407542927** ladder green (83 passed) and the package built (75,617 B `fcf542d1…`, deployed),
e2e failed at T: `FAIL: the quarry did not open a menu (screen=playing)` - the measurement above.

Green on the final bytes, hosted run **50414714509** (`test/github-actions-quarryplus`,
`ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04`, GH core 99%, no other backend
produced the green result):
- ladder: `fmt EXIT:0`, `cargo test` -> **83 passed** (81 baseline + 1 `screen_slot` runtime test
  + 1 screen glue test), `clippy EXIT:0`, 0 warnings.
- package: `cargo horizon-mod build` x2 byte-identical (`BUILD_CMP=identical`), `CHECK_EXIT=0`,
  `FITS_EXIT=0` (`7ec3f5b made for`); 77,363 B `eb5db944…`, deployed by `gh-slice.sh mirror`
  (`package-deployed.txt`, `HOSTED_MANIFEST_SHA256` equal).
- in-game default **PASS + EXIT:0**, Phase T exact: the quarry mined a 1x2 column
  (`926/10000 FE, mined 2 of 2, done, inventory minecraft:cobblestone x2`), `ctl interact` answered
  `"screen":"container"`, `menu title: Quarry Plus`, `machine slots: [300,301,302,303,304,305,306,307,308]`,
  `slot grid (dx, row dy, row dx): 18,18,0`, `menu slot 300: minecraft:cobblestone x2`,
  `moved 2 cobblestone from slot 300 to the player (slot 300 now empty)`; plain stone interact read
  `"screen":"playing"` and the screen stayed `playing`.
- inverted `SELFTEST=1` **FAIL + EXIT:1** at T: `FAIL: the quarry menu shows 9 machine slots
  (title 'Quarry Plus'), expected 0 (selftest flip)` (the flip moved S -> T; T is the newest phase).

### Coverage

| Family | Verdict |
|---|---|
| own menu type (9 slots) declared and opened | tested (T: `ctl screen` shows 300..308) |
| screen layout on upstream's module grid | tested (unit `screen_slot`; T grid deltas 18,18,0) |
| screen title | tested (T `Quarry Plus`) |
| block right click opens the menu | tested (T interact -> `screen container`) |
| menu slot read | tested (T slot 300 cobblestone x2 through `ctl menu`) |
| click-slot pickup and place | tested (T 2 cobblestone moved to the player, slot empty) |
| no-quarry differential | tested (T2 plain stone stays `playing`) |
| `screen_draw` / upstream panel texture | not ported (Horizon draws the plain panel and labels) |
| module slots in the GUI | not ported (modules are command flags; no module items) |
| filter / experience module containers | not ported (command-set flags) |

### Changelog for 0.2.19

> The quarry's GUI is the mod's own: its nine-slot inventory opens through the
> `quarryplus:quarry_menu` content menu type and a screen laid out on upstream's module-screen
> geometry (176 x 166 panel, machine slots on the 5-column grid, the player inventory at 8/84),
> opened by a right click; the vanilla 3 x 3 menu is gone. The nine slots are readable and
> clickable through the menu.

Visual: screenshots read-open 1 frame(s), sha256 ad02db14efba9e0fd86bdb19efded53e3855507a9003501146e300e8b905b566, verdict recorded (the frame shows the 176x166 panel titled Quarry Plus, the nine machine slots in the 5-column grid with slot 300 holding 2 cobblestone, the inventory at the parsed position - matches every parsed assertion), PNGs deleted
CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04 on run 50414714509, the green run); single backend for the green result: no other backend produced it (an intermediate run 50407542927 ran the same GitHub Actions workflow on a Groundbox-managed runner and failed the e2e on the product defect fixed before green)

## Next slice

Automation faces for the quarry's nine slots - `container()` still declares
`faces: [Vec::new(); 6]`, so a hopper reaches no slot (the 0.2.19 menu proves the
slots are addressable through a player menu, but not through block faces).
Upstream's storage is an item handler exposed to neighbours. Assertion: place a
hopper above the quarry holding a stack, tick, and read the quarry's container
count grow (and a second hopper below pulls it back), while a face the port does
not expose stays untouched, with a `SELFTEST=1` flip of the pulled count failing
`EXIT:1`. Gate first: upstream `QuarryStorageHolder`'s exposed sides and the
pin's `ModContainer.faces`/hopper semantics.

## Automation faces (2026-12-19, version 0.2.20)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus/repin-7ec3f5b/gate-automationfaces.txt`, written before
the first edit of the slice; upstream re-cloned at `v21.1.165` commit `42d30e43…` and deleted after
the findings). Class + tier unchanged: `content` / `machines`. `licence-gate.py` exit 0,
`dispatch-gate.py` exit 0 (OURS on main -> Update). Jar re-derived from `licence-cache`: sha1
`52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B, `license = "GNU Lesser General Public License v3.0"`,
version 21.1.165. Registry: GitHub `main` carries 0.2.15; **PR #2838 "Update quarryplus 0.2.19" is
OPEN** with 0.2.16-0.2.19; **0.2.20 was unused**. Pre-slice bytes: the 0.2.19 package 77,363 B
`eb5db9449de5e3a3b94c12c41cfd2f2d93a267e0f2cd8764f5e2b0c69364c9c9`.

Upstream: `QuarryStorageHolder` is only the ServiceLoader adapter (`getMachineStorage` ->
`instance.storage`, `supportingClass` -> `QuarryEntity`), with no side map;
`MachineStorage.passItems` pushes the storage into every one of the six neighbouring item
handlers each tick; `MachineStorageHandler` (the `IItemHandler` the storage is exposed as)
accepts any stack in any slot (`insertItem` ignores the slot) and extracts any index
(`extractItem`), `isItemValid` is always true, and its capability registration ignores the
side argument. The storage is therefore exposed on all six sides for both directions
(the quarry itself only registers the push tickers; the handler capability is registered for
the debug storage block).

### Landed subset and recorded deviations

- `container()` now declares `faces` = all six directions -> the nine slots, `inputs` = the
  nine slots, `outputs` = the nine slots (was `[Vec::new(); 6]` with empty inputs/outputs).
- The brief's "a face the port does not expose stays untouched" clause has no referent under
  the gate's answer (upstream exposes all sides): the in-game differential is a hopper that
  does not aim at the quarry instead (U4).
- `SELFTEST=1` now flips U's pulled count; the previous T menu flip is kept under
  `SELFTEST_GUI=1` so one env can only exercise one inversion.
- Everything else unchanged: the menu, the screen, the energy domain, the tank.

### Pin surfaces per part (no blocked part)

`ModContainer { slots, faces, inputs, outputs, menu }` (`item/containers.rs:200-215`), the hopper
face lookup (`machines/mod.rs:162-198`), the `inputs` insertion gate (`:456-480`), the `outputs`
extraction gate (`:626-628`), the hopper eject/suck faces (`:1554-1580`, `:1669-1730`);
`can_place_item` is not subscribed here.

### Evidence (0.2.20, 77,903 B, sha256 `495aee9eecbf5e0b245f24aee2d9e802656ed63f6f2ac95ae01d093ca6b992b3`, 47 entries)

TDD red first hosted: run **50420198551** - `fmt EXIT:0`, `unit.log EXIT:101`, 83 passed 1 failed,
exactly `the_container_exposes_every_face_and_slot_to_automation` (`left: [[], [], [], [], [], []]`),
the e2e job skipped by `needs: ladder`.

Named intermediates, none a green claim: **50421299458** ladder green (84 passed) and e2e PASS, but
its U4 hopper was set with an invalid `facing=up` (the game refused it), so that leg was vacuous;
U4 now sets `facing=north` and asserts the hopper keeps its stack. **50424692309** then ran green
(84 passed, e2e PASS, SELFTEST EXIT:1) with package 77,083 B `d7593954…`, but its embedded README was
the stale slice-1 text: `gh-slice.sh prepare` copies the fixed file subset
(`Cargo.toml horizon-mod.toml src assets data tools .cargo`) and not `README.md`, so the README was
committed to the test branch itself (`44860b6`) and the run repeated.

Green on the final bytes, hosted run **50427168022** (`test/github-actions-quarryplus`,
`ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04`, GH core 84 %):
- ladder: `fmt EXIT:0`, `cargo test` -> **84 passed**, `clippy EXIT:0`, 0 warnings.
- package: two builds byte-identical (`BUILD1_SHA256 = BUILD2_SHA256`), `CHECK_EXIT=0`,
  `FITS_EXIT=0` (`7ec3f5b  made for`); 77,903 B `495aee9e…`, deployed by `gh-slice.sh mirror`
  (`package-deployed.txt`, `HOSTED_MANIFEST_SHA256` equal).
- in-game default **PASS + EXIT:0**, Phase U: the hopper above fed 3 diamonds (quarry 3, hopper 0),
  the hopper below pulled them back (hopper 3, quarry 0), the side hopper fed 2 emeralds, and the
  hopper facing away kept its 2 gold.
- inverted `SELFTEST=1` **FAIL + EXIT:1**: `FAIL: the hopper below pulled 3 diamonds, expected 0
  (selftest flip)`.

### Coverage

| Family | Verdict |
|---|---|
| hopper above inserts through the up face | tested (U1: quarry 3, hopper 0) |
| hopper below extracts through the down face | tested (U2: hopper 3, quarry 0) |
| side face reaches the slots | tested (U3: 2 emeralds in) |
| hopper not aimed at the quarry | tested (U4: keeps 2 gold, quarry 0 gold) |
| per-slot insert/extract restrictions | none upstream (one side-agnostic handler) |

### Changelog for 0.2.20

> Hoppers and other automation now reach the quarry's nine slots from every face, as upstream's
> side-agnostic item handler and its push to every neighbour do: a hopper above fills the
> inventory and one below drains it.

Visual: screenshots read-open 1 frame(s), sha256 52dcd95dbe66ba2b5d5c2254efc14b1fc7ca3ee081c11fc2c05adf6d9bcdc248, verdict recorded (the frame shows the 176x166 panel titled Quarry Plus, the nine machine slots in the 5-column grid with slot 300 holding 2 cobblestone, the inventory at the parsed position - matches every parsed assertion), PNGs deleted
CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04 on run 50427168022, the green run); single backend for the green result: no other backend produced it (50420198551 was the red run and 50421299458/50424692309 intermediates, all on the same GitHub Actions workflow)

## Next slice

The quarry does not push its storage out: upstream ticks `MachineStorage.passItems`/`passFluids`
on every quarry, pushing each stored stack into the neighbouring item handlers (max 4 transfers
per tick, directions S, W, N, E, DOWN, UP), while this port only exposes the container for a
neighbour to pull from. In-game assertion: a chest beside a quarry holding 3 diamonds; after
ticks the chest reads 3 and the quarry 0, a full chest keeps the quarry's stack, and a
`SELFTEST=1` flip of the pushed count fails `EXIT:1`. Gate first: the pin's neighbouring
container write path from `block_entity_tick` (the quarry tick can reach a neighbour's
container) and upstream's exact transfer cap.

## Storage push-out (2026-12-19, version 0.2.21)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus/repin-7ec3f5b/gate-pushout.txt`, written before
the first edit of the slice). Class + tier unchanged: `content` / `machines`. `licence-gate.py`
exit 0, `dispatch-gate.py` exit 0 (OURS on main -> Update). Jar re-derived from `licence-cache`:
sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B, `license = "GNU Lesser General Public License
v3.0"`, version 21.1.165. Registry: GitHub `main` carries 0.2.15; **PR #2838 "Update
quarryplus 0.2.20" is OPEN** with 0.2.16-0.2.20; **0.2.21 was unused**. Pre-slice bytes: the
0.2.20 package 77,903 B `495aee9e…`.

Upstream (re-read from the existing clone at `v21.1.165`, commit `42d30e43…`):
`MachineStorage.passItems` (`:195-227`) walks `{SOUTH, WEST, NORTH, EAST, DOWN, UP}`, skips
`cantBeStorage` (air, the frame, the creative generator), and pushes each stored entry into
the neighbour's item handler through `direction.getOpposite()`
(`ItemHandlerHelper.insertItem(handler, stack, false)`), with `MAX_TRANSFER = 4`. Its check is
`if (count++ > MAX_TRANSFER)` at `:219`, so the sixth successful transfer is applied before
the break - the constant's intent is four, the measured effective cap is six. `QuarryBlock`
registers `pushItemTicker` and `pushFluidTicker` after `QuarryEntity::serverTick`, so the push
runs every tick whatever the machine's state. The pin answers the whole path from a
`block_entity_tick` host (`&mut dyn ServerHost`): `HostTransaction::transaction`
(`item/transaction.rs:131-160`), the `horizon:storage` capability's `ItemStorage::insert`
(`item/storage.rs:135-202`), and `ItemsBackendMut::container_insert` (`host/items.rs:406-418`).

### Landed subset and recorded deviations

- `push_items` runs after the machine tick every tick (the `quarry_tick` wrapper around
  `quarry_machine_tick`): the six faces in upstream's order, air/the frame/the generator
  skipped, the neighbour reached through the face toward the quarry, each stored slot offered
  in one transaction, at most four successful transfers.
- The upstream off-by-one (six transfers) is **not** reproduced: the port spends the fourth
  transfer and stops (`Transfers`), as the `MAX_TRANSFER` constant states. Recorded as an
  adopted correction, not a fidelity copy.
- The port's storage is nine slots, so one slot is one entry; upstream keys an unbounded map
  by item + components (the existing storage deviation). Same item in two slots spends two
  transfers here.
- `passFluids` is not in this slice: the tank's push needs a neighbouring fluid-handler leg
  (the pump's tank assertions stay unchanged). Left for the next slice.

### Evidence (0.2.21, 80,776 B, sha256 `67f08e47b8bc2698e31766c5b7ddfb8c4b3e1f0c933e46da54829b5fca13a6e2`, 47 entries)

TDD red first hosted: run **50431409917** - `fmt EXIT:0`, `unit.log EXIT:101`, 14 missing-symbol
errors (`MAX_TRANSFER`, `PUSH_FACES`, `Transfers`, `Facing::offset`, `push_skips`), the e2e job
skipped by `needs: ladder`.

Named intermediate, not a green claim: **50432413617** - `fmt EXIT:0`, **87 passed**, clippy
`EXIT:101` (`dead_code`: `Transfers::done`/`open` unused outside tests); fixed by using `open()`
as the loop guard and `done()` for the moved count, then re-prepared and re-dispatched.

Green on the final bytes, hosted run **50432976320** (`test/github-actions-quarryplus`,
`ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04`, admission
queue-backlog-bypassed after circle answered HTTP 403 and groundbox refused at capacity):
- ladder: `fmt EXIT:0`, `cargo test` -> **87 passed**, `clippy EXIT:0`, 0 warnings.
- package: two builds byte-identical (`BUILD1_SHA256 = BUILD2_SHA256`), `CHECK_EXIT=0`,
  `FITS_EXIT=0`; 80,776 B `67f08e47…`, deployed by `gh-slice.sh mirror`
  (`package-deployed.txt`, `HOSTED_MANIFEST_SHA256` equal).
- in-game default **PASS + EXIT:0**: Phase U seeds the quarry's handler and reads each face
  into a hopper beside it (up 3, down 3, east 2, a hopper facing away keeps 2 gold); Phase V
  puts a chest in each of the six directions in turn (each received the seeded item, quarry 0),
  then a chest beside the quarry took 3 diamonds leaving the quarry empty, and a full chest
  kept the quarry's 3.
- inverted `SELFTEST=1` **FAIL + EXIT:1**: `FAIL: the quarry pushed 3 diamonds, expected 0
  (selftest flip)`.

### Coverage

| Family | Verdict |
|---|---|
| push-out reaches each of the six neighbours | tested (V1: chest at S, W, N, E, DOWN, UP received the seeded item; quarry 0 each time) |
| a whole stored stack moves | tested (V2: chest 3 diamonds, quarry 0) |
| a container that refuses keeps the stack | tested (V3: full chest, quarry keeps 3) |
| the per-tick transfer cap | unit-tested (`Transfers`); not observable in game |
| hopper faces | tested (U1 up, U2 down, U3 east, U4 aiming away) |
| fluid push (`passFluids`) | not ported (the tank needs a neighbouring fluid-handler leg; next slice) |

### Changelog for 0.2.21

> The quarry now pushes its nine-slot storage into neighbouring containers every tick, as
> upstream's push ticker does: up to four successful transfers in the order south, west,
> north, east, down, up, skipping air, the frame and the creative generator. A chest beside it
> fills, and a full chest leaves the stack in the quarry.

Visual: screenshots read-open 1 frame(s), sha256 641dda2abac05d46fd9d0d412fdb23fbd1c8676e8e01d1221ee41a0d444437c1, verdict recorded (the frame shows the 176x166 panel titled Quarry Plus, the nine machine slots in the 5-column grid with slot 300 holding 2 cobblestone, the inventory at the parsed position - matches every parsed assertion), PNGs deleted
CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04 on run 50432976320, the green run); first tried circle -> failed: HTTP 403 pipeline dispatch; groundbox refused: capacity 11/10; github fallback queued (admission queue-backlog bypassed with GHSLICE_ADMISSION_BYPASS=1)

## Next slice

The fluid half of the push (`MachineStorage.passFluids`) is not ported: the quarry's 16-bucket
tank still waits for a neighbour to pull it. In-game assertion: after Phase J's pump fills the
tank with 2000 mB, a cauldron placed beside the quarry receives water and the tank drops by
exactly what the cauldron took, and `SELFTEST=1` flips the pushed amount to `EXIT:1`. Gate
first: whether the pin's `FLUIDS` capability can fill a vanilla cauldron from a
`block_entity_tick` and the cauldron's capacity in mB.

## Fluid push-out (2026-12-19, version 0.2.22)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus/repin-7ec3f5b/gate-pushfluids.txt`, written before
the first edit of the slice; upstream re-cloned at `v21.1.165` commit `42d30e43…` and deleted after
the findings). Class + tier unchanged: `content` / `machines`. `licence-gate.py` exit 0,
`dispatch-gate.py` exit 0 (OURS on main -> Update). Jar re-derived from `licence-cache`: sha1
`52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B, 600 entries. Registry: GitHub `main` carries 0.2.15;
**PR #2838 "Update quarryplus 0.2.21" is OPEN** with 0.2.16-0.2.21; **0.2.22 was unused**.
Pre-slice bytes: the 0.2.21 package 80,776 B `67f08e47…`.

Gate answer (the brief's first question): the pin's `FLUIDS` capability **can** fill a vanilla
cauldron from a `block_entity_tick` host, and a water cauldron holds **1000 mB over 3 levels
(333/666/1000)**. `LevelRef::capability` (`horizon-mod-vocab/src/item/capability.rs:173-229`) is
the same lookup the item push already proves in game, and a cauldron answers by position with no
block entity (`fluid_capability.rs:230-244`); the fill is whole levels through
`native_fluids.rs` `fluid_tank_insert`, journaled under the transaction that covers cauldrons
(`item/transaction.rs:143-145`). Lava is 1000 mB only whole and water into a lava cauldron is
refused. No blocked symbol.

Upstream: `MachineStorage.passFluids` (`:229-260`) walks `{SOUTH, WEST, NORTH, EAST, DOWN, UP}`,
skips `cantBeStorage` (air, the frame, the creative generator), offers each stored fluid entry to
the neighbour's `Capabilities.FluidHandler.BLOCK` through `direction.getOpposite()` with
`handler.fill(...)` (`TransferNeoForge.java:39-46`), and keeps upstream's `if (count++ >
MAX_TRANSFER)` off-by-one (the sixth transfer is applied). `QuarryBlock.getTicker` registers
`serverTick`, then `pushItemTicker`, then `pushFluidTicker` (`:69-80`).

### Landed subset and recorded deviations

- `push_fluids` runs after the machine tick and after the item push every tick: the six faces in
  upstream's order, air/the frame/the generator skipped, the neighbour reached through the face
  toward the quarry, the tank offered as one entry, at most four successful transfers
  (`runtime::Transfers`, shared with the item push).
- The upstream off-by-one is **not** reproduced (the constant's stated 4, as in 0.2.21).
- The port's tank is one bounded 16-bucket tank (existing deviation), not upstream's unbounded
  keyed fluid map, so it is one entry; an unresolved stored fluid id is not pushed.
- Only `passFluids` is in this slice; upstream's `BucketPickup` cauldron handling in the pump
  (`notes.md` 0.2.9 "not ported") is a different path and stays out.
- The pure rule added is `drain_tank`: a tank never gives more than it holds and an emptied tank
  forgets its fluid (so another fluid can fill it).

### Pin surfaces per part (no blocked part)

`FLUIDS` (`block/fluid_capability.rs:236-244`), `GameFluids` handler (`:247-298`), `LevelRef::capability`
(`item/capability.rs:173-229`), `Host::fluid_key` (`host/block_states.rs:14`),
`ResourceHandler::insert_any` (`content/resource.rs:538-553`), cauldron contents and capacity
(`machines/cauldron_contents.rs:12-19`, `:119-131`), cauldron fill/journaling
(`machines/native_fluids.rs:184-212`, `:350-...`), transaction coverage (`item/transaction.rs:143-145`).

### Evidence (0.2.22, 82,173 B, sha256 `19f7f2599dddab51daaa898599d4dd1307723feeeb367ccf1b0a4e8a3627dacf`, 47 entries)

TDD red first hosted: run **50439025659** - `fmt EXIT:0`, `unit.log EXIT:101`, 4 missing-symbol
errors (`cannot find function drain_tank`), the e2e job skipped by `needs: ladder`. (Runs
50437748657 and 50439566807 were fmt-only reds and are not the recorded red.)

Green on the final bytes, hosted run **50441487847** (`test/github-actions-quarryplus` head
`3067ec4`, a push-triggered run on the default `ubuntu-24.04` GitHub-hosted runner):
- ladder: `fmt EXIT:0`, `cargo test` -> **88 passed**, `clippy EXIT:0`, 0 warnings.
- package: two builds byte-identical (`BUILD1_SHA256 = BUILD2_SHA256`), `CHECK_EXIT=0`,
  `FITS_EXIT=0` (`7ec3f5b  made for`); 82,173 B `19f7f259…`, deployed by `gh-slice.sh mirror`
  (`package-deployed.txt`, `HOSTED_MANIFEST_SHA256` equal).
- in-game default **PASS + EXIT:0**, Phase W: the pump filled the tank to 2000 mB; a cauldron
  placed above read `minecraft:water_cauldron` and the tank dropped 2000 -> 1000 mB
  (`pushed 1000`); a full cauldron kept the tank at 1000 mB; a cauldron away from the quarry
  stayed `minecraft:cauldron`.
- inverted `SELFTEST=1` **FAIL + EXIT:1**: `FAIL: the quarry pushed 1000 mB into the cauldron,
  expected 0 (selftest flip)` (V's flip moved to `SELFTEST_V=1`, U's stays `SELFTEST_U=1`, T's
  `SELFTEST_GUI=1`).

### Coverage

| Family | Verdict |
|---|---|
| tank push reaches a neighbouring fluid handler | tested (W1: cauldron above became `water_cauldron`) |
| the tank drops by exactly what the neighbour took | tested (W1: 2000 -> 1000 mB, the cauldron's three thirds) |
| a full neighbour takes nothing | tested (W2: tank kept 1000 mB) |
| a non-neighbour is untouched | tested (W3: cauldron at 303,101,0 stays empty) |
| the per-tick transfer cap | unit-tested (`Transfers`); not observable in game |
| tank ejection to neighbours (0.2.9 row "not ported") | tested now (W1-W3) |
| BucketPickup cauldron handling in the pump | not ported (upstream picks a cauldron up with a bucket; other path) |

### Changelog for 0.2.22

> The quarry now pushes its pump tank into neighbouring fluid handlers every tick, as upstream's
> fluid push ticker does, in the same six-face order and with the same four-transfer cap as the
> item push. A cauldron beside it fills to a water cauldron in its thirds, so the tank drops by
> exactly what it took; a full cauldron takes nothing.

Visual: screenshots read-open 1 frame(s), sha256 209d6b76efc8a6b9493a158fd0a9fbfc1226f0bd9db5fa7a56f6c590280ade77, verdict recorded (the frame shows the 176x166 panel titled Quarry Plus, the nine machine slots in the 5-column grid with slot 300 holding 2 cobblestone, the inventory at the parsed position - matches every parsed assertion), PNGs deleted
CI: backend=github (push-triggered run 50441487847 on the default ubuntu-24.04 GitHub-hosted runner; ROUTE_DECISION backend=github kind=full override=--backend (route said groundbox) from the explicit dispatch); single backend that ran the slice: no other backend produced a run (a groundbox dispatch was refused: gh workflow run failed for AdLf0208/quarryplus runner_label=groundbox-2vcpu-ubuntu-2404)

## BucketPickup cauldron gate (2026-12-19, blocked: no version bump)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices (loaded for the pump-code read; no Rust change)

Gate first (`ports/_shared/evidence/quarryplus/repin-7ec3f5b/gate-bucketpickup.txt`, written
before any edit of the slice). Class + tier unchanged: `content` / `machines`. Licence
LGPL-3.0-only: `licence-gate.py` exit 0, `dispatch-gate.py` exit 0 (OURS on main -> Update).
Jar re-derived from `licence-cache`: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B, 600
entries, `FluidDrain.class` 2,681 B. Registry: GitHub `main` carries 0.2.15; **PR #2838
"Update quarryplus 0.2.22" is OPEN** (submit/quarryplus-0.2.16, mergedAt null). Delivered
package unchanged: 82,173 B sha256 `19f7f259…7dacf`, manifest 0.2.22.

Upstream: `QuarryEntity.removeFluidAt:715-731` (v21.1.165, commit `42d30e43…`) - a LiquidBlock
stores one bucket per source and is replaced; a `BucketPickup` calls `pickupBlock` and
`storage.addBucketFluid(picked)`; anything else is replaced. `removeFluid()` builds the chain
from `!level.getFluidState(p).isEmpty()`, so only blocks with a non-empty fluid state reach it.

### Gate answer (the brief's first question)

**`blocked(bucket_pickup.cauldron)`** - measured, three independent facts:
1. A cauldron has **no fluid state** at the pin: every `minecraft:{,water_,lava_,powder_snow_}cauldron` state is `fluid=false` in the prepared root's `facts.json` (water is `true`), and the port's chain predicate is `level.fluid_state(...)` non-empty (`lib.rs:1218-1222`, edges `:1227-1230`). A cauldron can never be a pump chain cell or edge, so the in-game scene "water_cauldron in the chain" cannot be constructed.
2. A cauldron is **not a `BucketPickup`** at the pin: its class chain is `…CauldronBlock -> AbstractCauldronBlock -> Block` with interfaces `[ItemLike, FeatureElement]` (`block-behaviours.json`); exactly four blocks implement BucketPickup (water, lava, bubble_column, powder_snow). The bucket-on-cauldron interaction is `CauldronInteractions` (a player item use), not `pickupBlock`.
3. The mod API's bucket-pickup surface has **no cauldron branch**: `level_pickup_fluid` (`host/fluids_energy.rs:96`) -> `plan_fluid_pickup` (`level/buckets.rs:427-441`) -> `plan_pickup_block` (`level/fluids.rs:426-464`) handles Liquid, SimpleWaterlogged, bubble_column and powder_snow only.

No workaround was invented. The port's set-to-air for a cauldron is unreachable, so nothing is hidden by the gap. Reachable analogue recorded for a successor slice: a waterlogged block IS a BucketPickup with a fluid state, so upstream keeps it (un-waterlogged) while this port sets it to air - testable through `level_pickup_fluid`.

### Coverage

| Family | Verdict |
|---|---|
| BucketPickup cauldron handling in the pump | blocked(bucket_pickup.cauldron) - the cauldron is not a BucketPickup, has no fluid state, and the pin's pickup surface has no cauldron branch |
| waterlogged blocks in a pump chain (the reachable BucketPickup case) | not ported - recorded; a successor slice can prove it (upstream keeps the block, the port sets it to air) |

### Changelog

No product change: 0.2.22 stays delivered (82,173 B `19f7f259…`). Evidence only.

Visual: headless (no e2e leg ran: evidence-only gate slice with no product change - the cauldron is not a BucketPickup and has no fluid state at the pin, so there is no new in-game behaviour to assert; offscreen is available but no frame would prove anything new and no renderer-dependent claim exists), no frames, no visual claim

CI: backend=none (no CI dispatch: evidence-only gate slice with no product change - the pin surface is absent, so no red/green or package run was dispatched; the unchanged 0.2.22 bytes carry hosted green run 50441487847 on test/github-actions-quarryplus)

## Next slice

The reachable BucketPickup family: a waterlogged block (e.g. `minecraft:oak_slab[waterlogged=true]`) in a pump chain. Upstream's `removeFluidAt` picks it up with a bucket - the block stays, un-waterlogged, and the tank gains 1000 mB - while this port sets it to air. Gate first: `level_pickup_fluid` on a SimpleWaterlogged block from a `block_entity_tick` host (the pin's `plan_pickup_block` :443 branch is the answer already read; the in-game leg is the proof). In-game assertion: a sealed 1x1 dig with the slab in the chain, `/quarryplus pump 1`, 1000 FE, then `ctl block` reads the slab with `waterlogged=false` and `/quarryplus info` reports `tank 1000 mB minecraft:water` with 125 FE per drained cell; `SELFTEST=1` flips the tank amount to `EXIT:1`.

## Waterlogged bucket pickup (2026-12-19, version 0.2.23)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus/repin-7ec3f5b/gate-bucketpickup-waterlogged.txt`,
written before the first edit of the slice). Class + tier unchanged: `content` / `machines`.
`licence-gate.py` exit 0, `dispatch-gate.py` exit 0 (OURS on main -> Update). Jar re-derived from
`licence-cache`: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B, 600 entries, `FluidDrain.class`
2,681 B. Registry: GitHub `main` head `525ea017…` carries 0.2.15; **PR #2838 "Update quarryplus
0.2.22" is OPEN** with 0.2.16-0.2.22; **0.2.23 was unused**. Pre-slice bytes: the 0.2.22 package
82,173 B `19f7f259…`.

Upstream: `QuarryEntity.removeFluidAt:715-731` at v21.1.165 (commit `42d30e43…`): a LiquidBlock
stores one bucket only for a source and takes the replacement state; a `BucketPickup`
(SimpleWaterloggedBlock) is picked up with a bucket - `storage.addBucketFluid(picked)` and **no
setBlock**, so the block stays, un-waterlogged; anything else takes the replacement. Chain cells
and frame edges both go through it (edges with the damming state).

### Gate answer (the brief's first question)

The pickup is on the tick host: `LevelRef::pickup_fluid(host: &mut dyn ServerHost, pos, player,
tx) -> Option<FluidStack>` (`generated/mod_api_generated_host.rs:1744`), with the
`Transaction` from `HostTransaction::transaction` (`item/transaction.rs:146-160`). The pin's
`plan_pickup_block` (`horizon-world/src/level/fluids.rs:426`) SimpleWaterlogged branch (`:443`)
answers `Drain { to: waterlogged=false, flags: UPDATE_ALL, drained: true, breaks:
!can_survive, burst: false }`, and `plan_fluid_pickup` (`level/buckets.rs:427-446`) gives the
bucket as water. An oak slab can survive drained, so the block stays and reads
`waterlogged=false`. **No blocked symbol.**

### Landed subset and recorded deviations

- Pure rules: `state_property(state, name)` (an exact property read of a serialized state, also
  used by `facing_of`) and `fluid_removal(state, source)` -> `Bucket | Liquid | Other`.
- `remove_fluid_at` glue: `Bucket` calls the level's pickup inside a transaction (no player: a
  barrier refuses as for upstream's non-creative fake player), fills the tank from the returned
  bucket, and writes nothing else; `Liquid` stores the source fluid and writes the replacement;
  `Other` writes the replacement. Both the chain (air) and the edges (damming frame) use it.
- Deviations: upstream force-charges, this port's pump waits (0.2.9's recorded deviation); the
  tank is bounded (0.2.9), so a bucket that cannot fit is partly stored (`fill_tank` clamps)
  where upstream's storage is unbounded.
- Not ported or not exercised: a waterlogged frame edge goes through the same rule but has no
  in-game phase; the cauldron BucketPickup stays `blocked(bucket_pickup.cauldron)` (0.2.22
  evidence).

### Evidence (0.2.23, 83,867 B, sha256 `02268b558332893793f8efcf9555c6d9e99222d97a99c393dd054a27a423fbf3`, 47 entries)

TDD red first hosted: run **50449352239** (Groundbox-managed GitHub runner) - `fmt EXIT:0`,
`unit.log EXIT:101`, 19 errors exactly the new tests' missing symbols (7 x `state_property`,
6 x `fluid_removal`, 6 x `FluidRemoval`), e2e skipped by `needs: ladder`. (Run 50448948798 was a
fmt-only red and is not the recorded red.)

Green on the final bytes, hosted run **50449880572** (Groundbox-managed GitHub runner,
`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`):
- ladder: `fmt EXIT:0`, `cargo test` -> **90 passed** (88 baseline + 2 runtime tests), `clippy
  EXIT:0`, 0 warnings.
- package: two builds byte-identical (`BUILD_CMP=identical`), `CHECK_EXIT=0`, `FITS_EXIT=0`
  (`7ec3f5b made for`); 83,867 B `02268b55…`, deployed by `gh-slice.sh mirror`
  (`package-deployed.txt`, `HOSTED_MANIFEST_SHA256` equal).
- in-game default **PASS + EXIT:0**, Phase X exact: before the feed `0/10000 FE, mined 0 of 1,
  working, inventory empty, pump 0 cells, tank empty` with the slab `minecraft:oak_slab
  (waterlogged=true reads true)`; after 1,000 FE `875/10000 FE, mined 0 of 1, done, inventory
  empty, pump 1 cells, tank 1000 mB minecraft:water` (one chain cell x 125 FE) with the slab
  still `minecraft:oak_slab` and `waterlogged=false reads true`.
- inverted `SELFTEST=1` **FAIL + EXIT:1**: `FAIL: the tank holds 1000 mB from the picked-up
  slab, expected 0 (selftest flip)` (W's flip is now `SELFTEST_W=1`).

### Coverage

| Family | Verdict |
|---|---|
| waterlogged chain cell picked up, block kept | tested (Phase X: slab stays, waterlogged=false) |
| tank gains the picked bucket | tested (Phase X: 1000 mB water) |
| 125 FE per drained cell | tested (Phase X: 1000 -> 875) |
| liquid source path unchanged | tested (Phases J/W still exact) |
| frame edge through the same rule | not exercised in game (unit classification only) |
| cauldron BucketPickup | blocked(bucket_pickup.cauldron) (0.2.22 evidence, unchanged) |

### Changelog for 0.2.23

> The pump now picks a waterlogged block up with a bucket as upstream's removeFluidAt does:
> the block stays, un-waterlogged, and its bucket goes into the tank, instead of the block
> being set to air. Liquid sources and other fluid blocks keep their old behaviour.

Visual: screenshots read-open 1 frame(s), sha256 46f6531eecf9c9dd246194dd40e1b1f2342cebfc4fd9cbb9d607a64b8e2cf003, verdict recorded (the frame shows the 176x166 panel titled Quarry Plus, the nine machine slots in the 5-column grid with slot 300 holding 2 cobblestone, the inventory at the parsed position - matches every parsed assertion), PNGs deleted
CI: backend=groundbox (ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404 on runs 50449352239 and 50449880572 - the GitHub Actions workflow on a Groundbox-managed runner); single backend: no other backend produced evidence

## Waterlogged frame edge (2026-12-19, version 0.2.24)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus/repin-7ec3f5b/gate-waterlogged-edge.txt`, written
before the first edit of the slice). Class + tier unchanged: `content` / `machines`.
`licence-gate.py` exit 0, `dispatch-gate.py` exit 0 (OURS on main -> Update). Registry: GitHub
`main` head carries 0.2.15; **PR #2838 "Update quarryplus 0.2.23" is OPEN** with 0.2.16-0.2.23;
**0.2.24 was unused**. Jar census re-derived from `licence-cache`: sha1 `52ab6b6e…`, sha256
`6d3f8b43…`, 739,879 B, 600 entries, `FluidDrain.class` 2,681 B. Pre-slice bytes: the 0.2.23
package 83,867 B `02268b55…`.

Upstream: `QuarryEntity.removeFluid:495-519` and `removeFluidAt:715-731` at v21.1.165 (commit
`42d30e43…`): the chain is drained first; for every chain cell, every frame edge still carrying
fluid is charged 125 FE and takes `removeFluidAt(edge, damming)`. `removeFluidAt` branches on
the block class: a `LiquidBlock` stores one bucket per source and writes the new state, a
`BucketPickup` calls `pickupBlock` and writes **nothing**, anything else writes the new state.
A `SimpleWaterloggedBlock` is a `BucketPickup` whatever its property value, so an edge the
chain already un-waterlogged is left alone.

### Gate answers (the brief's first two questions)

- **Edge membership:** for a 1x1 dig the frame box is the dig grown by one in XZ
  (`frame_bounds_of`), so `Area::is_edge` is true for the east edge and `pump_edges` returns
  it. The waterlogged slab also carries a water fluid state, so it is a chain cell too: the
  action is chain 2 + edge 1 = 375 FE (1000 - 375 = 625), measured exactly in Phase Y.
- **One-fluid rule:** `fill_tank` accepts the same fluid up to the 16,000 mB capacity. The
  chain's water source gives 1000 mB and the slab's bucket 1000 mB = 2000 mB; the dry edge
  adds nothing. The brief's `tank 1000 mB` did not survive the artefact (its "(chain 1 + edge 1
  = 2 x 125)" also contradicts its own 625 FE): the measured values are 625 FE and 2000 mB.

### Landed subset and recorded deviations

- Pure rule: `fluid_removal` now classifies any state carrying a `waterlogged` property as
  upstream's `BucketPickup` branch, not only `waterlogged=true`; a dry waterlogged block's
  pickup answers nothing and writes nothing, so the edge pass no longer replaces it with the
  damming frame.
- Limitation: the mod API publishes only `block_state_string` (no block class/interface
  query), so the property is the observable stand-in for `SimpleWaterloggedBlock`.
- Inversion naming: `SELFTEST=1` still inverts X (unchanged; it exits before Y). Y inverts with
  the family name `SELFTEST=Y` (workflow input `selftest_name=Y`) or `SELFTEST_Y=1`.
- Phase J (water edge) is unchanged and is the in-run differential: a water edge still damms.

### Evidence (0.2.24, 84,184 B, sha256 cd2030827c2508abdf45d717a16bf469f853f5b34dac524946172429ac7001cc)

TDD red first hosted: run **50452553789** (Groundbox) - `fmt EXIT:0`, `unit.log EXIT:101`, exactly
`runtime::tests::a_dry_waterlogged_block_is_still_a_bucket_pickup` failed (90 passed, 1 failed),
e2e skipped by `needs: ladder`.

Green hosted run **50454635221** (Groundbox, `ROUTE_DECISION backend=groundbox kind=full
override=--backend`): `cargo test` **91 passed**, `clippy EXIT:0` 0 warnings, package two builds
byte-identical (`BUILD_CMP=identical`), `CHECK_EXIT=0`, `FITS_EXIT=0`; 83,035 B `53239a2f…`.
e2e default **PASS + EXIT:0**: Phase Y read `625/10000 FE, mined 0 of 1, done, inventory empty,
pump 2 cells, tank 2000 mB minecraft:water`, the east edge stayed `minecraft:oak_slab` reading
`waterlogged=false` with no `quarryplus:frame[damming=true]`. Inverted `SELFTEST=1` leg
**EXIT:1** (the existing X flip).

Inverted Y leg: run **50455840996** (`selftest_name=Y`): default leg PASS + `EXIT:0`, inverted leg
**FAIL + EXIT:1**: `FAIL: the tank holds 2000 mB after the chain and the edge, expected 1000
(selftest flip)`.

Final package run **50457009876** (push-triggered, GitHub-hosted ubuntu-24.04, after the
README was committed to `test/github-actions-quarryplus` because `gh-slice.sh prepare`
does not copy it - `verify-sdk-package.py` had flagged `README.md` drift): ladder success,
91 passed, clippy 0 warnings, two builds byte-identical, `CHECK_EXIT=0`, `FITS_EXIT=0`;
84,184 B `cd203082…` deployed by `gh-slice.sh mirror`; e2e default PASS + `EXIT:0`, inverted
`SELFTEST=1` leg `EXIT:1`.

### Coverage

| Family | Verdict |
|---|---|
| waterlogged frame edge picked up by the chain, block kept | tested (Phase Y: slab stays, waterlogged=false) |
| no damming frame written over a picked-up edge | tested (Phase Y: frame[damming=true] reads false) |
| dry `BucketPickup` edge pass writes nothing | tested (Phase Y; unit `a_dry_waterlogged_block_is_still_a_bucket_pickup`) |
| water edge differential (still dammed) | tested (Phase J, same run) |
| 125 FE per charged cell | tested (Phase Y: 3 cells, 1000 -> 625) |
| tank one-fluid accumulation | tested (Phase Y: 2000 mB water) |
| liquid source path unchanged | tested (Phases J/W/X exact) |
| cauldron BucketPickup | blocked(bucket_pickup.cauldron) (0.2.22 evidence, unchanged) |

### Changelog for 0.2.24

> A waterlogged frame edge is now handled like the chain cell it is: the pump un-waterlogs
> it, keeps its bucket in the tank and no longer replaces it with a damming frame block. A
> water edge still dams exactly as before.

Visual: screenshots read-open 2 frame(s), sha256 66970e22b7cac9c7eeb16410c58bd74bc44e4b989c0a0f8dc48e2525ddb38f78, d90e770a6438fbbf167001a48034b1e93a2b9549fb25790c50b35a2982c35e93, verdict recorded (pump-edge: the Y chat readout 'Quarry: 625/10000 FE, mined 0 of 1, done, inventory empty, pump 2 cells, tank 2000 mB minecraft:water' over the sealed pocket, no damming frame in view, the slab too small to identify; quarry-menu: the Quarry Plus panel with its 9 machine slots holding 2 cobblestone and the inventory below - both match the parsed assertions), PNGs deleted
CI: backend=groundbox (ROUTE_DECISION backend=groundbox kind=full override=--backend on runs 50452553789, 50454635221 and 50455840996; the final package run 50457009876 was push-triggered on GitHub-hosted ubuntu-24.04 - the same GitHub Actions workflow); single backend: no other backend produced evidence

## No-DOWN pump chain in game (2026-12-19, coverage-only - version 0.2.24 unchanged)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus/repin-7ec3f5b/gate-no-down.txt`, written before any
edit of the slice). Class + tier unchanged: `content` / `machines`. `licence-gate.py` exit 0,
`dispatch-gate.py` exit 0 (OURS on main -> Update). Registry: GitHub `main` head `81073b4f…`
carries 0.2.15; **PR #2838 "Update quarryplus 0.2.24" is OPEN** (mergedAt null) with
0.2.16-0.2.24; **0.2.25 unused** (no bump in this slice). Pre-slice bytes: the 0.2.24 package
84,184 B `cd203082…`; manifest 0.2.24 at the campaign pin `7ec3f5b…`. Jar census re-derived from
`licence-cache`: 739,879 B, sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 600 entries.

The rule already existed: `pump_chain`'s direction list is `+Z, -Z, +X, -X, +Y` - no
`[0, -1, 0]` (`src/runtime.rs:583`) - and `pump_chain_floods_connected_fluid_without_going_down`
already asserts a fluid cell directly below the start is never drained
(`src/runtime.rs:1856-1877`). The gap was in-game coverage only, so this slice adds **no product
code and no unit test**: a new test of the same rule would pass immediately, which is not a TDD
red, and the campaign's rule is that an unproven red is never claimed. `tools/e2e.sh` is not
packed (`unzip -l quarryplus.hmod`: 47 entries, no `tools/`), so the package bytes do not change
and the version stays 0.2.24. The fail-capability proof is the named in-game inversion below.

### Upstream

`Area.getChainBlocks` (QuarryPlus v21.1.165, commit `42d30e43…`, read in the pump slices): the
chain is a BFS through fluid cells in the four horizontal directions and UP only - never DOWN.

### What changed

- `tools/e2e.sh`: new **Phase Z** - a sealed 1x1 dig at (360,100,0) holding water in the dig cell
  with a second water layer directly below at (360,98,0), a glass window on the west wall,
  `/quarryplus pump 1` and 1,000 FE. Asserted: `875/10000 FE`, `pump 1 cells`,
  `tank 1000 mB minecraft:water`, `360,99,0 -> minecraft:air` and `360,98,0 -> minecraft:water`
  (if DOWN were a direction the chain would be 2 cells, the tank 2000 mB and the debit 250 FE).
  The named inversion `SELFTEST=Z` / `SELFTEST_Z=1` asserts the below cell is air and must fail.
  A screenshot of the pocket is taken in the same leg; the PASS line names the new proof.
- No `src/`, manifest or README change; the delivered `quarryplus.hmod` stays 84,184 B
  `cd2030827c2508abdf45d717a16bf469f853f5b34dac524946172429ac7001cc` (the hosted mirror deployed
  the same sha).

### Evidence (hosted run 50462953800, `test/github-actions-quarryplus` head 9175111)

- ladder: `fmt EXIT:0`, `cargo test` -> **91 passed** (unchanged baseline - no new test),
  `clippy EXIT:0`, 0 warnings.
- package: two builds byte-identical (`BUILD1_SHA256 = BUILD2_SHA256 = cd203082…`),
  `CHECK_EXIT=0`, `FITS_EXIT=0`; `PACKAGE_SIZE=84184`.
- in-game default **PASS + EXIT:0**, Phase Z exact:
  `info(360,100,0): Quarry: 875/10000 FE, mined 0 of 1, done, inventory empty, pump 1 cells, tank 1000 mB minecraft:water`;
  `dig 360,99,0 -> minecraft:air; below 360,98,0 -> minecraft:water`.
- inverted `SELFTEST=Z` leg **FAIL + EXIT:1**:
  `FAIL: the water below the dig is 'minecraft:water', expected air (selftest flip: the chain never expands DOWN)`.

### Coverage

| Family | Verdict |
|---|---|
| pump chain no-DOWN in game | tested (Phase Z: 1 cell drained, the below layer stayed water) |
| FE/tank per drained cell | tested (Phase Z: 1000 -> 875 FE, tank 1000 mB) |
| fail-capability of the phase | tested (SELFTEST=Z FAIL + EXIT:1) |

### Changelog

No product change: 0.2.24 stays delivered (84,184 B `cd203082…`). Evidence only.

Visual: screenshots read-open 1 frame(s), sha256 7868100d817499fac29723771a768834a1f9d599318414041ffb03edfd8cfd4b, verdict recorded (pump-no-down: the Phase Z chat readout 'Quarry: 875/10000 FE, mined 0 of 1, done, inventory empty, pump 1 cells, tank 1000 mB minecraft:water' over the sealed stone pocket; the 1x1 glass window is visible but small behind the chat overlay - the upper cell reads empty and the lower shows the water tint, matching the parsed assertion, but the water is not identifiable beyond doubt from the frame alone; parsed assertions are the primary evidence), PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full run=50462953800 runner_label=ubuntu-24.04; manual gh workflow run after gh-slice.sh route printed ROUTE_BACKEND=github with a deep GitHub queue and the managed backends unavailable); single backend: no other backend tried

## Next slice

Pump edge double charge - the deviation recorded in the 0.2.24 section: "The pump pre-collects
edges and charges them even when the chain already drained them (upstream re-checks per chain
cell)". Upstream (`QuarryEntity.removeFluid:495-519`) drains the chain first and then charges an
edge only while `getFluidState(edge)` is still non-empty, so a waterlogged edge the chain itself
picked up is charged once; this port plans the edges before the drain and charges it twice
(Phase Y: 3 charged cells, 625 FE). Assertion: Phase Y's scene reads `750/10000 FE` (2 charged
cells), `pump 2 cells`, `tank 2000 mB minecraft:water`, the slab stays waterlogged=false and no
damming frame is written, with a `SELFTEST` flip failing `EXIT:1`. Gate first: the exact upstream
charge order and whether the all-or-nothing plan cost can model chain-drained edges as a pure
rule (`PumpPlan` chain/edge overlap) before any world write.

## Pump edge double charge (2026-12-19, version 0.2.25)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus/repin-7ec3f5b/gate-edge-double-charge.txt`, written
before the first edit of the slice). Class + tier unchanged: `content` / `machines`. Licence
LGPL-3.0-only: `licence-gate.py` exit 0, `dispatch-gate.py` exit 0 (OURS on main -> Update).
Registry: GitHub `main` carries 0.2.15; **PR #2838 "Update quarryplus 0.2.24" is OPEN**
(submit/quarryplus-0.2.16, carrying 0.2.16..0.2.24); **0.2.25 was unused**. Jar census re-derived
from `licence-cache`: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B, 600 entries,
`FluidDrain.class` 2,681 B. Pre-slice bytes: the 0.2.24 package 84,184 B `cd203082…`; manifest
0.2.24 at the campaign pin `7ec3f5b…`.

Upstream: `QuarryEntity.removeFluid:495-519` at v21.1.165 (commit `42d30e43…`) charges the whole
chain upfront, then for every chain cell removes it and checks that cell's edges right after,
charging an edge only while its fluid state is still non-empty; `Area.getChainBlocks:92-115`
returns a `HashSet`, so that order is hash order.

### Gate answers (the brief's questions)

- **Exact charge order:** the chain first (all of it, upfront), then per chain cell in HashSet
  order: remove the cell, then its edges while still fluid. An edge that is itself a chain cell
  is therefore charged twice when iterated before its own removal and once when after - the
  final world state is the same either way (Phase J's cardinal water edge ends as air, Y's slab
  un-waterlogged), only the FE differs (375 vs 250).
- **Pure rule:** yes - `PumpPlan::new(chain, edge_candidates)` keeps only edges outside the
  chain (deduped), so `cost()` is chain + kept edges x 125 and no world write is needed to
  decide it. It assumes a chain cell's removal clears its fluid state: true for all three
  `removeFluidAt` branches at this pin (air replacement, un-waterlogging pickup, or a break
  when the block cannot survive); a failed pickup is not reachable for a SimpleWaterlogged
  block (0.2.23 gate evidence).
- The all-or-nothing charge stays the recorded 0.2.9 deviation: upstream force-charges, this
  port waits until the whole plan's FE is in the buffer.

### Landed subset and recorded deviations

- `PumpPlan::new`: a pure constructor that dedupes the edge candidates and drops any the chain
  drains; `cost()` is unchanged in form, now over the normalised plan.
- `lib.rs` builds the plan through `new` (the pump block comment states the rule).
- Phase J is re-specified: its cardinal water edge was a chain cell, so the old scene only
  observed one of upstream's two hash orders (625 FE and a transient damming frame that the
  chain pass overwrote). The corner edge (81,99,1) is not 4-connected to the dig cell and stays
  a true damming differential (250 FE).
- Phase Y's inverted leg now asserts the pre-fix double charge (625 FE) instead of a tank value
  that failed regardless of the fix.

### Evidence (0.2.25, 85,038 B, sha256 `2097ab1538fe177eebee0907ed1fcc0d372c9a1c7762aeba677e3d9812e3fb00`)

TDD red first hosted: run **50472155528** - `fmt EXIT:0`, `unit.log EXIT:101`: exactly 2 errors,
both `E0599 no associated function ... PumpPlan::new` at the two new tests
(`a_chain_drained_edge_is_charged_once`, `an_edge_outside_the_chain_is_kept_once`), e2e skipped by
`needs: ladder`.

Green hosted run **50473351828** (branch `test/github-actions-quarryplus` head `9f37692`):
- ladder: `fmt EXIT:0`, `cargo test` -> **93 passed** (91 baseline + 2 runtime tests), `clippy
  EXIT:0`, 0 warnings.
- package: two builds byte-identical (`BUILD_CMP=identical`), `CHECK_EXIT=0`, `FITS_EXIT=0`
  (`7ec3f5b  made for`); 85,038 B `2097ab15…`, deployed by `gh-slice.sh mirror`
  (`package-deployed.txt`, `HOSTED_MANIFEST_SHA256` equal).
- in-game default **PASS + EXIT:0**: Phase J `750/10000 FE, mined 0 of 1, done, inventory empty,
  pump 1 cells, tank 2000 mB minecraft:water` with the corner edge dammed; Phase Y `750/10000 FE,
  mined 0 of 1, done, inventory empty, pump 2 cells, tank 2000 mB minecraft:water`, the slab
  `minecraft:oak_slab` reading `waterlogged=false` and no damming frame.
- inverted `SELFTEST=1` leg **FAIL + EXIT:1** (X's existing flip).

Inverted Y leg: run **50476340120** (`selftest_name=Y`, same branch head `9f37692`): default leg
PASS + `EXIT:0`, inverted leg **FAIL + EXIT:1**: `FAIL: the pump charged 750 FE, expected the
pre-fix double charge 625 (selftest flip: a chain-drained edge is charged once)`.

### Coverage

| Family | Verdict |
|---|---|
| a chain-cell edge is charged once (waterlogged slab) | tested (Phase Y: 750 FE, 2 charged cells, 2000 mB) |
| a chain-cell edge is drained, not dammed (water) | tested (Phase J: 81,99,0 reads air) |
| a corner edge outside the chain is dammed | tested (Phase J: 81,99,1 reads quarryplus:frame, 250 FE) |
| edge dedupe across chain cells | unit-tested (`an_edge_outside_the_chain_is_kept_once`) |
| a failed bucket pickup leaving a chain cell wet | not reachable at this pin (documented assumption) |
| chain-cap truncation vs edge overlap | not exercised (pre-existing `MAX_PUMP_CHAIN` bounded-work deviation) |

### Changelog for 0.2.25

> A frame edge that the pump's chain drains is now charged once, not twice: the chain drains
> first, and only an edge still carrying fluid outside it is dammed. A water edge that is part
> of the chain is drained like the chain cell it is; a corner edge outside the chain keeps its
> damming frame.

Visual: screenshots read-open 6 frame(s), sha256 74ffb4336bfa48ae8394b25566ca56e8329f2b9b0abf7cf7d56fdc36adedae03, 1f3d4a52a30d8c2a18b50a373974fc3e90fdce81051f122c38760a6000f136b2, 1d8bb51475b41526179025e8c65ef492610f74f44d8414dd26622ddfb540bfd1, 13f1fd6dd695c58ae5125ec79534b1285e2bcfe4e93d06ffcd54a29f4b077715, e42a2190985adc8b4bf61268c3e5b78b7c336d018c7a20fc949dbb6756c94b56, 970f649483a9a0f0eaa6722c58c64570a4ef2b305542b085f16c7cbbd7e6d9d0, verdict recorded (pump-edge: the Y chat readout 'Quarry: 750/10000 FE, mined 0 of 1, done, inventory empty, pump 2 cells, tank 2000 mB minecraft:water' - matches the parsed assertion; pump-no-down: the Z readout 'Quarry: 875/10000 FE, ... pump 1 cells, tank 1000 mB minecraft:water' - matches; quarry-menu: the Quarry Plus panel with its 9 machine slots holding 2 cobblestone and the inventory below - matches. Both runs' frames were read and both sets matched), PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04; the helper's admission gate refused on circuit-open/queue-backlog - managed backends unavailable: Sengi credits-exhausted, Groundbox held:free_minutes_used - so the runs were created with the documented manual gh workflow run form: red 50472155528, green 50473351828, Y-inverted 50476340120, all the same GitHub Actions workflow); single backend: no other backend tried

## Carried quarry recipe in game (2026-12-19, coverage-only - version 0.2.25 unchanged)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus/repin-7ec3f5b/gate-craft-recipe.txt`, written before the first edit). Class + tier unchanged: `content` / `machines`. `licence-gate.py` exit 0, `dispatch-gate.py` exit 0 (OURS on main -> Update). Registry: GitHub `main` head `d4d59470…` carries 0.2.15; **PR #2838 "Update quarryplus 0.2.25" is OPEN** (mergedAt null) with 0.2.16-0.2.25; **0.2.26 unused**. Delivered package at the gate: 85,038 B `2097ab15…`, manifest 0.2.25 at `7ec3f5b…`. Jar re-derived from `licence-cache`: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B, 600 entries.

Upstream recipe (jar `data/quarryplus/recipe/quarry.json`, 1.21 object shape): `ioi / gDg / iRm` -> 1 quarry with `i #c:ingots/iron`, `o #c:obsidians`, `g minecraft:diamond_pickaxe`, `D minecraft:dropper`, `R #c:storage_blocks/redstone`, `m #quarryplus:markers`. The port's 26.3 string form is the same pattern and key, and the package declares all four tags with their vanilla members.

### Gate answer and what changed

- The recipe crafts: the pin's crafting table accepts the shaped recipe with tag ingredients (the 0.2.3 craft probe already crafted both recipes; this slice folds the quarry one into the harness).
- `tools/e2e.sh` gains **Phase AA** (harness only; `tools/` is not packed, so the package bytes do not change): the six ingredient types are given, the table opened with `ctl interact`, the pattern placed through `ctl click-slot` (only player slots < 100 are sources), then asserted: result slot 200 is `quarryplus:quarry` x1; after the shift-click the player holds exactly 1 quarry and none of the ingredients, the grid is empty; a chest's `ctl container` reads the crafted id back.
- The brief's `ctl container X Y Z` cannot read a crafting table at this pin: a table has no block entity (`blockctl.rs` "container" reads `world.block_entities`, else "no container there"). The table's menu is read with `ctl screen` (grid 100-108, result 200) and the player with `ctl inventory`; the chest round-trip is the literal container read.
- `SELFTEST=AA` (or `SELFTEST_AA=1`) asserts a crafted count of 2 and must fail.

### Evidence

- Red (harness, first hosted attempt) run **50483727773**: ladder green; e2e FAILED inside Phase AA - `ctl look-at-block 400 100 0 up` died under `set -e` with its output redirected, so the log ends `{"ok":true,"ticks":5935}` + `EXIT:1` with no FAIL line (`RED-NOTE.txt` in the run dir). Fix: the look is unnecessary (Phase T proves `ctl interact X Y Z`), so AA interacts directly with a captured reply and `|| fail`, and `clear @s` tolerates an empty inventory.
- Green run **50486225941** (`test/github-actions-quarryplus` head `5b8b393`, `ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04`; admission refused on a circuit-open queue backlog, so the run was created with the documented manual `gh workflow run` form): ladder `fmt EXIT:0`, `cargo test` -> **93 passed**, `clippy EXIT:0`; package x2 byte-identical (`BUILD_CMP=identical`), `CHECK_EXIT=0`, `FITS_EXIT=0`; **85,038 B `2097ab15…`** deployed by `gh-slice.sh mirror`; e2e default **PASS + EXIT:0** with Phase AA exact: `result slot 200: {"count":1,"item":"quarryplus:quarry","slot":200}`, `inventory after the craft: {"quarry":1,"iron":null,"obs":null,"pick":null,"dropper":null,"rsblock":null,"marker":null}`, `grid after the craft: []`, `chest container: {"slots":[{"count":1,"item":"quarryplus:quarry"}, null, …]}`; the inverted `SELFTEST=1` leg (X's flip) ends `EXIT:1` as required.
- AA inversion run **50490654106** (`selftest_name=AA`): default leg PASS + `EXIT:0`; inverted leg `(selftest: must fail): asserting the crafted output count is 2` -> `FAIL: the crafted quarry count is 1, expected 2 (selftest flip)` -> **EXIT:1** (the workflow concludes success because the inverted leg failed as required).

### Coverage

| Family | Verdict |
|---|---|
| carried quarry recipe crafted in a crafting table | tested (Phase AA: result slot 200 quarry x1) |
| every ingredient consumed | tested (AA: 3 iron ingots, 1 obsidian, 2 pickaxes, 1 dropper, 1 redstone block, 1 marker all null; grid empty) |
| tag-keyed ingredients resolve | tested (the craft matched with the members of #c:ingots/iron, #c:obsidians, #c:storage_blocks/redstone, #quarryplus:markers) |
| crafted item id in a container | tested (AA chest `ctl container` reads 1 quarry) |
| fail-capability of the phase | tested (`SELFTEST=AA` FAIL + EXIT:1, run 50490654106) |
| marker recipe re-crafted | not in this slice (the 0.2.3 craft probe covered it; AA crafts the quarry only) |

### Changelog

No product change: 0.2.25 stays delivered (85,038 B `2097ab15…`). Harness only.

Visual: screenshots read-open 3 frame(s), sha256 7c68d9c5bb2e609ea698d6bc746e79e44aaa863b12516c6dbf59764a68dac132, 9c6be4440620f46033ac2afedbc0c38ef79e218c8a03e87a0039a097ed5f7f2a, b3734d8ba8624f78b830a4ef442594788522ebd33e1082634d4b9247f64a8f33, verdict recorded (pump-edge: the Y readout 'Quarry: 750/10000 FE, ... pump 2 cells, tank 2000 mB minecraft:water' matches the parsed values; pump-no-down: the Z readout 'Quarry: 875/10000 FE, ... pump 1 cells, tank 1000 mB' matches, the glass window is visible but the water layer below is not identifiable beyond doubt from the frame alone; quarry-menu: the Quarry Plus panel with 2 cobblestone in its first machine slot and the inventory below matches), PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04; admission refused on a circuit-open queue backlog, so the runs were created with the documented manual gh workflow run form: red 50483727773, green 50486225941, AA-inverted 50490654106); single backend: no other backend tried

## Carried marker recipe in game (2026-12-19, coverage-only - version 0.2.25 unchanged)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus/repin-7ec3f5b/gate-marker-recipe.txt`, written before the first edit). Class + tier unchanged: `content` / `machines`. `licence-gate.py` exit 0, `dispatch-gate.py` exit 0 (OURS on main -> Update). Registry: GitHub `main` head `fa48dbdf…` carries 0.2.15; **PR #2838 "Update quarryplus 0.2.25" is OPEN** (mergedAt null) with 0.2.16-0.2.25; **0.2.26 unused** (no bump in this slice). Delivered package at the gate: 85,038 B `2097ab15…`, manifest 0.2.25 at `7ec3f5b…`. Jar re-derived from `licence-cache`: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B, 600 entries.

Upstream recipe (jar `data/quarryplus/recipe/marker.json`, 1.21 object shape): `glg / lrl / gl ` -> 1 marker with `g #c:dusts/glowstone`, `l #c:gems/lapis`, `r minecraft:redstone_torch`. The port's 26.3 string form is the same pattern and key, and the package declares both tags with their vanilla members.

### Gate answer and what changed

- The recipe crafts: the pin's crafting table accepts the shaped recipe with tag ingredients (Phase AB reuses Phase AA's table and helpers).
- `tools/e2e.sh` gains **Phase AB** (harness only; `tools/` is not packed, so the package bytes do not change): 3 glowstone dust, 4 lapis lazuli and 1 redstone torch are given, the pattern placed through `ctl click-slot`, then asserted: result slot 200 is `quarryplus:marker` x1; after the shift-click the player holds exactly 1 marker and none of the ingredients, the grid is empty.
- No product code, no unit test: a recipe is pure data and `src/` holds no recipe code (`grep recipe src/runtime.rs src/lib.rs`: 0 hits), so a new unit test would pass immediately - not a TDD red. The fail-capability proof is the AB inversion below (the Phase Z precedent).
- `SELFTEST=AB` (or `SELFTEST_AB=1`) asserts a crafted count of 2 and must fail.

### Evidence

- Green run **50497462285** (`test/github-actions-quarryplus` head `926f422`, push-triggered; the dispatch path had already printed `ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04` and refused admission on a queue backlog `37 >= 20`, so the push run was the one used): ladder `fmt EXIT:0`, `cargo test` -> **93 passed**, `clippy EXIT:0`; package x2 byte-identical (`BUILD_CMP=identical`), `CHECK_EXIT=0`, `FITS_EXIT=0`; 85,038 B `2097ab15…` redeployed by `gh-slice.sh mirror`; e2e default **PASS + EXIT:0** with Phase AB exact: `result slot 200: {"count":1,"item":"quarryplus:marker","slot":200}`, `inventory after the craft: {"marker":1,"glow":null,"lapis":null,"torch":null}`, `grid after the craft: []`; the inverted `SELFTEST=1` leg (X's flip) ends `EXIT:1` as required.
- AB inversion run **50500643019** (`selftest_name=AB`): default leg PASS + `EXIT:0`; inverted leg `(selftest: must fail): asserting the crafted marker count is 2` -> `FAIL: the crafted marker count is 1, expected 2 (selftest flip)` -> **EXIT:1** (the workflow concludes success because the inverted leg failed as required). The run sat queued 1,824 s and the watcher's queue-age watchdog wrote `state=stalled` and opened the GitHub circuit; relaunched with `GHSLICE_GH_QUEUE_AGE_MAX=14400`, it then ran (observation delay, not a run failure).

### Coverage

| Family | Verdict |
|---|---|
| carried marker recipe crafted in a crafting table | tested (Phase AB: result slot 200 marker x1) |
| every ingredient consumed | tested (AB: 3 glowstone dust, 4 lapis lazuli, 1 redstone torch all null; grid empty) |
| tag-keyed ingredients resolve | tested (the craft matched with the members of #c:dusts/glowstone and #c:gems/lapis) |
| fail-capability of the phase | tested (`SELFTEST=AB` FAIL + EXIT:1, run 50500643019) |

### Changelog

No product change: 0.2.25 stays delivered (85,038 B `2097ab15…`). Harness only.

Visual: screenshots read-open 6 frame(s), sha256 0437bb70e2afbc535aee75bd3a3801f7057ed7a3b72cf99118128ac3b931f17e, 928f88858a80905e53ddbc87f7358f8001e3bc46eb89a6d0d03871719c2b3291, e942b7bc227298c4289b57e2564a046a5c5c0932bd25905d5a5735e392b13718, b76ca6f71582a6ba70c5afb2ca9240536a7ae75247cd652904d945e0d460fd04, ef2bbe5eaef30b6c730c810025474da7b0ce84bf5225a65aeef50c812afd277a, 02b89c627da203f34b5d423158da8373080416f2251b58f88f795298b86daa4e, verdict recorded (green run 50497462285: pump-edge the Y readout 'Quarry: 750/10000 FE, ... pump 2 cells, tank 2000 mB minecraft:water' matches; pump-no-down the Z readout 'Quarry: 875/10000 FE, ... pump 1 cells, tank 1000 mB' matches; quarry-menu the Quarry Plus panel with 2 cobblestone in its first machine slot matches. AB run 50500643019: the same three frames read identically against the same parsed values), PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04; dispatch admission refused on a queue backlog (running 12/20, queued 37 >= 20), so the push-triggered run 50497462285 was used, and the AB-inverted leg 50500643019 was created with the documented manual gh workflow run form); single backend: no other backend tried

## Flexible marker (2026-12-19, version 0.2.26)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus/repin-7ec3f5b/gate-flexiblemarker.txt`,
written before the first edit; upstream read at v21.1.165 commit `42d30e43…` from
`ports/_shared/upstream/quarryplus`). Class + tier unchanged: `content` / `machines`.
Licence LGPL-3.0-only: `licence-gate.py` exit 0, `dispatch-gate.py` exit 0 (OURS on main ->
Update). Registry at the gate: GitHub `main` head `af3c6ac3…`; **PR #2838 "Update quarryplus
0.2.25" OPEN** (mergedAt null); **0.2.26 was unused**. Pre-slice bytes: the 0.2.25 package
85,038 B `2097ab15…`; manifest 0.2.25 at the campaign pin `7ec3f5b…`. Jar re-derived from
`licence-cache`: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B, 600 entries,
`license = "GNU Lesser General Public License v3.0"`.

Upstream: `FlexibleMarkerBlock.java:15-32` (instabreak, light 7, no collision; placement
stores `Direction.fromYRot(head yaw)` - the placer's own direction, not the quarry's
opposite - then `FlexibleMarkerEntity.init(direction)`); `FlexibleMarkerEntity.java:26-197`
(min/max/direction in NBT; init = the marker cell, 5 left, 5 right, 10 forward; `move()`
clamps each bound to `0..flexibleMarkerRange` (256, `QuarryConfigLoader.java:118`) and to
the build height; `getLink()` is the marker's own box with its direction; drops = one
item); `NormalMarkerEntity.Link.area()` is the min/max over marker positions with
`Direction.UP` fixed (the direction differential); `MarkerContainer.java:14-58` (player
inventory only) and `FlexibleMarkerScreen/Message` (the buttons send the moves to the
server).

### Gate answers (the brief's questions)

- **Can the pin's content declarations express the flexible marker's extra state?** The
  block is single-state (upstream's blockstate is one `""` variant), which the content
  schema expresses exactly (static outline via `StateValues.default`,
  `horizon-mod-package/src/content.rs:257`; empty collision, `:485`). The
  min/max/direction state is **block entity** data, expressed by a declared mod block
  entity (`Registrar::block_entity_type` + `BlockEntityRef::data/replace_data`) - the
  quarry's Area shape - so this is a code slice, not a content-only carry.
- **Does the marker block entity surface exist?** Yes for the BE and its data. The GUI
  half is **blocked at the menu**: upstream's marker menu has zero machine slots and the
  pin's content `MenuType` requires `slots` 1..=256 (`content.rs:915-916,1608-1610`; the
  modding book says "1 to 256"). The screen hooks themselves exist (`screen`,
  `screen_draw`, `screen_click`, `screen_tooltip`, `menu_button` + `MenuButtonContext
  {pos,id}`), so this is a menu-shape limit, not a missing API. A hidden fake machine slot
  would be an invented container; the port opens no marker screen and `/quarryplus
  flexible` is the command representation of the GUI's only action (the move
  `FlexibleMarkerMessage` sends), the port's established module pattern.

### Landed subset and recorded deviations

- `quarryplus:flexible_marker` content: block declaration (stone template, hardness 0,
  light 7, standing outline, empty collision), blockstate/model/item model/26.3 item
  definition, the two carried textures under LGPL, loot table (26.3 singular condition),
  the upstream recipe (ggg/mmm with green dye + marker), lang, creative tab and the
  `markers` tags. The tags list marker + flexible_marker; upstream also lists
  chunk_marker, which is not carried.
- Block entity type `quarryplus:flexible_marker` bound to the block; NBT keys
  `minX..maxZ` and `direction` (upstream's field names).
- Pure rules (`runtime`): `Movable` (up/left/forward/right/down, plate-relative facing),
  `FlexibleBounds { min, max, direction }` (`init`, `move_by` with upstream's range and
  build-height clamps, `area`), `marker_direction(yaw)` = `Direction.fromYRot`, and
  `dig_interior` factored out of `marker_bounds` so a flexible frame and a normal marker
  frame share the exact interior rule.
- Placement: the marker item's `on_block_placed_by` stores the placer's head-yaw
  direction (`EntityRef::head_yaw`) and initialises the box. `/setblock` runs no
  placement hook, so such a marker defaults to a north plate on first use (upstream's
  null-placer default at yaw 0 is south - recorded).
- `/quarryplus flexible <up|left|forward|right|down> <amount> <pos>` (op 2) moves a bound
  along the stored direction and echoes the new box.
- Adoption: the quarry's first tick and `/quarryplus link` both read a flexible
  marker's own box: `dig_interior(min,max)` is the quarry area (10 x 10 x 4 = 400 for the
  harness box), the marker is consumed and one marker item refunded on the tick route;
  the fallback `/link` route still does not consume.
- Not ported: the marker screen/menu (blocked above), the client renderer of the area
  box, the chunk marker (its own block entity, chunk claiming and screen - next slice).

### Pin surfaces per part (no blocked part)

`Registrar::block_entity_type`, `BlockEntityRef::data`/`::replace_data`,
`ItemPart::on_block_placed_by` (`OnBlockPlacedByEvent { placer, pos, state, .. }`),
`EntityRef::head_yaw` (`mod_api_generated_host.rs:816`), `ServerHost::block_entity`;
the existing command and part registration carry the rest.

### Evidence (0.2.26, 92,969 B, sha256 `1acb8f63b0e6d7b83e45d7a231e5bce51f2238992c0179ae9bfaf76cafb5cc49`, 56 entries)

TDD red first hosted: run **50542731960** (`test/github-actions-quarryplus` head
`c148abe`, GH backend) - `fmt EXIT:0`, `unit.log EXIT:101` with the new symbols missing
(`E0432` unresolved `FLEXIBLE_RANGE`/`FlexibleBounds`/`Movable`/`dig_interior`/
`marker_direction`, `E0425`/`E0422`/`E0433` at the new tests and glue) while the e2e job
was skipped by `needs: ladder`. Run 50542263999 before it was a fmt-only red and is not
the recorded red. The red also surfaced two real glue errors that were then fixed
(`entity_head_yaw` is `EntityRef::head_yaw(host)` at this pin, and a nested `r` borrow in
`register`).

Named intermediate, not a green claim: **50543681824** (head `631b04e`) ladder green and
the package built, but the e2e failed at AC's first move - the harness expected
`minX 411` where the correct west-forward move is `409` (the marker was already 10 west
of its cell). The product was right; the assertion was fixed. That run's
flexible-marker frame (sha256 `11d907d7…`) was read and showed the marker post with the
green plate and `direction: "west"` in the chat NBT.

Green on the final bytes, hosted run **50545359939** (`test/github-actions-quarryplus`
head `80fc357`, GH backend; `ROUTE_DECISION backend=github kind=full
runner_label=ubuntu-24.04`, queue order GitHub first, no Circle attempt):
- ladder: `fmt EXIT:0`, `cargo test` -> **100 passed** (93 baseline + 6 runtime flexible
  tests + 1 glue NBT round-trip test), `clippy EXIT:0`, 0 warnings.
- package: two builds byte-identical (`BUILD_CMP=identical`), `CHECK_EXIT=0`,
  `FITS_EXIT=0` (`7ec3f5b made for`); **92,969 B** `1acb8f63…`, deployed by
  `gh-slice.sh mirror` (`package-deployed.txt`).
- in-game default **PASS + EXIT:0**, Phase AC exact: the flexible marker recipe crafted
  `{"count":1,"item":"quarryplus:flexible_marker","slot":200}` and consumed the 3 green
  dye + 3 markers (grid empty); the item placed by the player looking west read
  `{minY: 100, maxZ: 5, minX: 410, maxY: 100, maxX: 420, minZ: -5, direction: "west"}`;
  `move west: Flexible marker: min (409, 100, -5), max (420, 100, 5), direction west.`;
  after the plate turned north `move north: Flexible marker: min (409, 100, -6), max
  (420, 100, 5), direction north.`; the quarry beside it adopted the box: `info(421,100,0):
  Quarry: 0/10000 FE, mined 0 of 400, working, inventory quarryplus:flexible_marker x1`
  (the marker block read air, one item refunded).
- inverted `SELFTEST=1` leg (the generic X flip) **FAIL + EXIT:1**.
- AC's own inversions: **50548644741** (`selftest_name=AC`, same head `80fc357`) inverted
  the craft count - `FAIL: the crafted flexible marker count is 1, expected 2 (selftest
  flip)` -> `EXIT:1` - before the craft flip was renamed `ACRAFT`; the adopted-total flip
  is run **50551099389**.

### Coverage

| Family | Verdict |
|---|---|
| flexible marker block/item/content (place, read, craft) | tested (AC: placed by item, recipe crafted, NBT read) |
| plate direction from placement (placer's own, not opposite) | tested (unit `marker_direction…`; AC1 Rotation 90 -> direction west) |
| init box (5 left, 5 right, 10 forward) | tested (unit; AC1 exact min/max) |
| move follows the plate direction | tested (unit; AC2 west moves minX, north moves minZ) |
| range and build-height clamps | unit-tested (no in-game leg: needs a 256-block move) |
| flexible link adopted by the quarry (own box, assumeY interior) | tested (AC: `mined 0 of 400`) |
| marker consumption + one-item refund | tested (AC: block air, container 1) |
| normal-marker direction differential | unit-tested (`a_flexible_markers_dig_interior_is_its_box_interior`); in game the existing E/F/R phases cover the normal link |
| marker menu/screen with buttons | blocked(menu-with-no-machine-slots) - not ported |
| client area-box renderer | not ported (client visual) |
| chunk marker | not ported (next slice) |

### Changelog for 0.2.26

> Flexible marker: quarryplus:flexible_marker keeps its own oriented box in its
> block entity (placed by a player it takes that player's direction, not the
> quarry's opposite, and starts five left, five right and ten forward);
> /quarryplus flexible moves a bound along the stored direction, and a quarry
> beside it adopts the box at first tick, consuming the marker and refunding
> one. Its menu is not ported: the pin's menu type needs a machine slot and
> upstream's marker menu has none.

Visual: screenshots read-open 4 frame(s), sha256 7413ab6aee1ade4281f418981cf04693870445ab15d576b25c783509fe2d3f94, d236cb3f6e616bc9231a877555cd0f7079fe0b78de9cfd9a40ac8059c35d819b, a169d9be4814f2a27e0f7cccc925bae35010680652e532dedd7e9e3ed624d955, 984d64c79516df9f3d5021c4564a2ece62d1a8f4f4826d2e3b298a2fd46355a4, verdict recorded (run 50545359939: flexible-marker - the green marker post with its plate at 420,100,0 and the chat NBT minX 410, maxX 420, minZ -5, maxZ 5, direction west, matching AC's parsed assertion; pump-edge - the Y readout 'Quarry: 750/10000 FE, ... pump 2 cells, tank 2000 mB minecraft:water' matches; pump-no-down - the Z readout 'Quarry: 875/10000 FE, ... pump 1 cells, tank 1000 mB' matches, the water layer below the glass is not identifiable beyond doubt from the frame alone; quarry-menu - the Quarry Plus panel with 2 cobblestone in its first machine slot and the inventory below matches), PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04; red 50542731960, calibration 50543681824, green 50545359939, ACRAFT-inverted 50548644741, AC-inverted 50551099389); single backend: no other backend tried

## Next slice

Chunk marker - the other variant named in gap 1 ("no flexible/chunk markers"; the
flexible marker is now ported): upstream `ChunkMarkerBlock`/`ChunkMarkerEntity` claims
whole chunks around the marker (its own block entity min/max chunk bounds, a movable
screen and a chunk-claim set) and the quarry's chunk loader consumes the claim. Fits the
machines tier: the flexible marker's block entity, NBT and command pattern carry over
unchanged. Assertion: place a chunk marker, move its bounds with the command, and read
back the claimed chunk rectangle from its block entity NBT via `ctl command "data get
block ..."`, with the adjacent quarry's chunk-loading set (gate first whether the pin has
a chunk-ticket helper at all - `force_chunk` was a post-pin helper in the old pin's
delta) asserted if it exists, else `blocked(chunk-ticket)` recorded with the exact
symbol grep; a `SELFTEST` flip failing `EXIT:1`.

## Chunk marker + the quarry's chunk ticket (2026-12-20, version 0.2.27)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Gate (`ports/_shared/evidence/quarryplus/repin-7ec3f5b/gate-chunkmarker.txt`): the licence, dispatch,
registry, jar-census and pin-surface checks were run before the first edit and are recorded there
with the exact symbol greps (the file itself was written at the end, re-running them verbatim);
upstream read at v21.1.165 commit `42d30e43…` from
`ports/_shared/upstream/quarryplus`. Class + tier unchanged: `content` / `machines`.
`licence-gate.py` exit 0, `dispatch-gate.py` exit 0 (OURS on main -> Update). Registry at the gate:
GitHub `main` head `0da9086c…` carries 0.2.9; **PR #2838 "Update quarryplus 0.2.26" OPEN**
(head `submit/quarryplus-0.2.16`, `4cce272a…`, mergedAt null) with 0.2.10-0.2.26; **0.2.27 was
unused**. Pre-slice bytes: the 0.2.26 package 92,969 B
`1acb8f63b0e6d7b83e45d7a231e5bce51f2238992c0179ae9bfaf76cafb5cc49`; manifest 0.2.26 at the
campaign pin `7ec3f5b…`. Jar re-derived from `licence-cache`: sha1 `52ab6b6e…`, sha256
`6d3f8b43…`, 739,879 B, 600 entries, `license = "GNU Lesser General Public License v3.0"`.

Upstream: `ChunkMarkerBlock.java` (instabreak, light 7, no collision; `setPlacedBy` turns the
head yaw into the box's X/Z axis directions: angle = inRange(headYaw, 0, 360), z positive under 90
or from 270, x positive past 180; then `init` -> `changeSize(size)` sets Y to the marker);
`ChunkMarkerEntity.java` (fields `xDirection`, `zDirection`, `size = 16`, `minY`, `maxY`; NBT of
the same names; `Link.area()` = the box from the marker to `size + 1` along each direction with
Y `minY..maxY` and direction UP; drops one item, removes the block); `MarkerContainer` +
`ChunkMarkerScreen` (six buttons: size ±16 never below 16, top ±n, bottom ±n; the packet writes
the fields back); `QuarryBlock.setPlacedBy` (any `QuarryMarker` link in the facing-opposite/CCW/CW
cells is assumed-Y and becomes the dig area; the marker's drops are refunded and the marker
removed); `QuarryChunkLoader` (`enableChunkLoader` config default true): on entering a working
state the quarry forces **its own** chunk with `ServerLevel.setChunkForced`, releases it when the
state stops working, and on removal.

### Brief correction (the artefact wins)

The brief (and the previous Next-slice text) expected the chunk marker to claim chunks that "the
quarry's chunk loader consumes". At v21.1.165 the chunk marker claims no chunk ticket: it is a
`QuarryMarker` whose link is a big area (its chunk rectangle is only the marker's readout), and
the quarry's chunk loader forces the **quarry's own** chunk while it works. The port implements
both upstream families faithfully instead of inventing a claim-consumption link.

### Landed subset and recorded deviations

- `quarryplus:chunk_marker` content: block declaration (stone template, hardness 0, light 7,
  standing outline, empty collision), blockstate/model/item model/26.3 item definition, the two
  carried textures under LGPL, loot table (26.3 singular condition), the upstream recipe
  (rrr/mmm with redstone dust + markers), lang, creative tab and the `markers` tags (upstream
  lists all three markers). The `c:dusts/redstone` convention tag is declared with its vanilla
  member.
- Block entity type `quarryplus:chunk_marker` bound to the block; NBT keys `xDirection`,
  `zDirection`, `size`, `minY`, `maxY` (upstream's field names, `POSITIVE`/`NEGATIVE` names).
- Pure rules (`runtime`): `AxisDir`, `ChunkBounds` (`init`, `set` with upstream's Y ordering and
  the port's span clamp, `link_box`, `chunks`), `ChunkRect`, `chunk_coord` (floor division) and
  `chunk_directions(yaw)`.
- Placement: the chunk marker item's `on_block_placed_by` stores the placer's head-yaw
  directions and initialises size 16 with Y on the marker. `/setblock` runs no placement hook,
  so such a marker keeps upstream's field defaults (positive directions, size 16, Y 0) -
  recorded.
- `/quarryplus chunk <size> <miny> <maxy> <pos>` (op 2) moves the bounds (the screen's six
  buttons) and echoes the box and its chunk rectangle; `/quarryplus chunks <pos>` (op 2) reads
  the quarry's chunk tickets.
- Adoption: the quarry's first tick and `/quarryplus link` both read a chunk marker's own box;
  `dig_interior` gives the dig (64 blocks for the harness box), the marker is consumed and one
  chunk marker refunded on the tick route; the fallback `/link` route still does not consume.
- The quarry's chunk ticket: a `quarry` ticket controller (validating) is registered; every
  tick keeps one ticket on the quarry's own chunk exactly while `working_state` holds (entering a
  working state holds it, FINISHED releases it), read through `level.mod_forced_chunks`; the
  `validate_tickets` hook drops a saved ticket whose block is no longer a quarry when the level
  loads.
- Deviations: the marker screen/menu is not ported (the pin's content `MenuType` needs 1..=256
  machine slots and upstream's marker menu has none - `blocked(menu-with-no-machine-slots)`, the
  0.2.26 ruling); the command is the screen's representation. The size clamps to `0..=4096`
  (upstream has no limit; a hand-typed value could overflow the dig volume) and the screen's
  floor of 16 is a widget rule, not a data rule. The quarry releases a broken machine's ticket at
  the next world load's validation, not immediately as upstream's `setRemoved` does (the pin's
  removal hook is read-only) - recorded. A chunk already held by `/forceload` still gets the
  port's own ticket (upstream skips forcing then); the tickets are separate and both release
  cleanly.

### Pin surfaces per part (no blocked part)

`Registrar::register_ticket_controller` (`parts/tickets.rs:17`), `ChunkRef::set_mod_forced`
(generated host `:299`), `LevelRef::mod_forced_chunks` (`:1918`) / `::chunk_ref` (`:1909`),
`ValidateTicketsEvent { dimension, controller, validation }`,
`TicketValidation::{block_tickets, remove_block_tickets}`
(`world/mod_chunk_tickets.rs:54-82`), `BlockEntityRef::data`/`::replace_data`,
`ItemPart::on_block_placed_by`, `EntityRef::head_yaw`, `LevelRef::dimension_type`. No blocked
part: the pin has its own ticket-controller surface, so the old pin's later `force_chunk`
helpers are not needed.

### Evidence (0.2.27, 102,323 B, sha256 `d5d925784037329667efd08ade0c71eed44d3eae9f006dae1bce6eda84d4300c`, 66 entries)

TDD red first hosted: run **50565490538** (`test/github-actions-quarryplus`) - `fmt EXIT:0`,
`unit.log EXIT:101` with exactly the new tests' missing symbols (`E0433` `AxisDir`/`ChunkBounds`,
`E0425` `chunk_directions`/`read_chunk_bounds`/`write_chunk_bounds`/`MAX_CHUNK_SIZE`/`CHUNK_SIZE`,
`E0432` `AxisDir`) while the e2e job was skipped by `needs: ladder`. Run 50565061119 (before it) was
a fmt-only red and is not the recorded red; run 50566844402 was the second fmt-only red after the
implementation.

Green on the final bytes, hosted run **50567324238** (`test/github-actions-quarryplus` head
`393d53e`, GH backend; `ROUTE_DECISION backend=github kind=full run=50567324238
runner_label=ubuntu-24.04`, rationale "github primary … GH active 12/20, GH core -1%"):
- ladder: `fmt EXIT:0`, `cargo test` -> **106 passed** (100 baseline + 5 chunk-marker runtime
  tests + 1 glue NBT round-trip test), `clippy EXIT:0`, 0 warnings.
- package: two builds byte-identical (`BUILD_CMP=identical`), `CHECK_EXIT=0`, `FITS_EXIT=0`
  (`7ec3f5b made for`); **102,323 B** `d5d92578…`, deployed by `gh-slice.sh mirror`
  (`package-deployed.txt`).
- in-game default **PASS + EXIT:0**, Phase AD exact: the chunk marker recipe crafted
  `{"count":1,"item":"quarryplus:chunk_marker","slot":200}` and consumed 3 redstone + 3 markers
  (grid empty); the item placed by the player looking west read `{minY: 100, size: 16, maxY: 100,
  zDirection: "NEGATIVE", xDirection: "NEGATIVE", …}`; `move: Chunk marker: size 4, min (435, 98,
  -5), max (440, 102, 0), chunks [27..27] x [-1..0].`; the saved NBT then read `minY: 98, size: 4,
  maxY: 102`; the quarry beside it adopted the box: `info(441,100,0): Quarry: 0/10000 FE, mined 0
  of 64, working, inventory quarryplus:chunk_marker x1` (marker block air, one refunded). Phase AE
  exact: `tickets before working: Quarry chunk tickets: none.`, after 74 FE `Quarry chunk tickets:
  1 at [28, 0].` (with `0/10000 FE, mined 2 of 6`), and after finishing `Quarry chunk tickets:
  none.` (`852/10000 FE, mined 6 of 6`).
- inverted `SELFTEST=1` leg (the generic X flip) **FAIL + EXIT:1**.
- Family inversions on the same bytes: run **50569218434** (`selftest_name=AD`): default PASS +
  `EXIT:0`, inverted **FAIL + EXIT:1**: `FAIL: expected /quarryplus info to say 'mined 0 of 400',
  got 'Quarry: 0/10000 FE, mined 0 of 64, working, inventory quarryplus:chunk_marker x1'`; run
  **50571004875** (`selftest_name=AE`): default PASS + `EXIT:0`, inverted **FAIL + EXIT:1**:
  `FAIL: the finished quarry reads 'Quarry chunk tickets: none.', expected a held ticket
  (selftest flip)`.

### Screens

`SHOT_GATE=PASS frames=5` on each of the three runs; all **15** frames were read-open against the
parsed assertions. Green run 50567324238: chunk-marker (the marker post and the chat NBT `minY
100, size 16, maxY 100, zDirection NEGATIVE, xDirection NEGATIVE`, Rotation 90/0 - matches),
flexible-marker (green post; `minX 410, maxX 420, minZ -5, maxZ 5, direction west` - matches),
pump-edge (`750/10000 FE … pump 2 cells, tank 2000 mB` - matches; the pocket is not identifiable
from that distance), pump-no-down (`875/10000 FE … pump 1 cells, tank 1000 mB` - matches; the
water layer below the glass is not identifiable beyond doubt), quarry-menu (Quarry Plus panel, 9
slots, slot 300 = 2 cobblestone, inventory - matches). The two inversion runs' frames show the
same scenes with the same readouts (different player names); each matches its parsed values.
Hashes: `fa14df8c…655b4`, `dd2bca4f…43acc`, `933f124f…006641`, `88030cbe…8f8a14`,
`8e31bb33…c65443` for the green run, the inversion runs' in their own `shots-manifest.txt` files.
PNGs deleted after the verdicts; `shots-manifest.txt` kept.

### Coverage

| Family | Verdict |
|---|---|
| chunk marker block/item/content (place, read, craft) | tested (AD: placed by item, recipe crafted, NBT read) |
| axis directions from placement (head yaw rule) | tested (unit angle edges; AD1 Rotation 90 -> both NEGATIVE) |
| init span/Y at the marker | tested (unit; AD1 size 16, minY=maxY=100) |
| size/Y move command (the screen's buttons) | tested (unit set/clamp; AD2 reply + NBT) |
| chunk rectangle readout | tested (unit floor division incl. negatives; AD2 `chunks [27..27] x [-1..0]`) |
| marker link adopted by the quarry | tested (AD: `mined 0 of 64`) |
| marker consumption + one-item refund | tested (AD: block air, container 1) |
| quarry chunk ticket held while working | tested (AE: `1 at [28, 0]`) |
| quarry chunk ticket released when finished | tested (AE: none; SELFTEST=AE flip) |
| saved ticket of a removed quarry pruned at load | glue only (not exercised in game; needs a relaunch) |
| `/setblock` marker defaults (POSITIVE, 16, Y 0) | unit only (the placement hook does not run) |
| marker menu/screen with buttons | blocked(menu-with-no-machine-slots) - not ported |
| client area-box renderer | not ported (client visual) |
| chunk marker conversion recipes | not carried (upstream's chunk <-> flexible recipes) |

### Changelog for 0.2.27

> Chunk marker: `quarryplus:chunk_marker` keeps its own chunk-sized box in its block entity
> (directions from the placer's head, one chunk each way, a Y range); `/quarryplus chunk` moves
> it and `/quarryplus chunks` reads the quarry's ticket; a quarry beside it adopts the box at
> first tick, consuming the marker and refunding one. A working quarry now holds its own chunk
> through the mod's ticket controller and releases it when the area finishes, with saved tickets
> of removed quarries validated at load.

Visual: screenshots read-open 15 frame(s), sha256 fa14df8cefa70812deb2d9a54db8bfc2c464673419537bb26705042cef9655b4, dd2bca4ff46e116ac3bb9bf845472e7fb94a9a4010eb81fdd3fbccabdee43acc, 933f124fef0a84a21981a564ef575f9c9e1876b217838b6d18a63d9de8006641, 88030cbeb4e95c8c7ef0a23f2cda083903872b189f0963465e1527e30b8f8a14, 8e31bb331bd6c632ab8942a22f06851054cc9e4bc43bf2d955086b3d43c65443 (the green run's five; the two inversion runs' ten hashes are in their shots-manifest.txt), verdict recorded (each frame matched its parsed values as above), PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full run=50567324238 runner_label=ubuntu-24.04; red 50565490538, fmt-only 50565061119/50566844402, family inversions 50569218434 AD and 50571004875 AE); single backend: no other backend tried

## Next slice

Advanced Quarry - gap 7's last machine family (upstream `AdvQuarryBlock`/`AdvQuarryEntity`,
`AdvQuarryTarget`, `WorkConfig`, its own module inventory and screen). Fits machines: the block
entity, energy, container, screen and module patterns are all landed in this port, and the
advanced quarry reuses the same state-machine shapes (`serverTick` repeat loop, `breakBlocks`,
`cleanUpFluid`, `removeEdgeFluid`). Gate first: the jar's adv-quarry block/item/recipe content
and its exact differences from the quarry (the per-Y layer break, its search energy, its
work-config screen). Assertion: place `quarryplus:adv_quarry`, feed FE with `/quarryplus
energy`, set a one-block area, and read `mined 1 of 1` with the FE debit from `/quarryplus
info` (the info command gains the advanced type), with a `SELFTEST=1` flip failing `EXIT:1`.

## Advanced Quarry (2026-12-20, version 0.2.28)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Gate (`ports/_shared/evidence/quarryplus-advquarry/gate-advquarry.txt`): the licence, dispatch, registry, jar-census and pin-surface checks were run before the first edit and recorded there with the exact symbol greps. Class + tier unchanged: `content` / `machines`. `licence-gate.py` exit 0, `dispatch-gate.py` exit 0 (OURS on main -> Update). Registry at the gate: GitHub `main` head `84e9ed93…` carries 0.2.15 (newest), 0.2.9, 0.2.8…; **PR #2838 "Update quarryplus 0.2.27" OPEN** (head `submit/quarryplus-0.2.16`, mergedAt null) with 0.2.10-0.2.27; **0.2.28 was unused**. Pre-slice bytes: the 0.2.27 package 102,323 B `d5d925784037329667efd08ade0c71eed44d3eae9f006dae1bce6eda84d4300c`; manifest 0.2.27 at the campaign pin `7ec3f5b…`. Jar re-derived from `licence-cache`: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B, 600 entries, `license = "GNU Lesser General Public License v3.0"`.

Upstream (read at v21.1.165 commit `42d30e43…` from `ports/_shared/upstream/quarryplus`, behaviour analysis only, no Java translated): `AdvQuarryEntity.java` (793 lines), `AdvQuarryBlock.java`, `AdvQuarryTarget.java`, `WorkConfig.java`, `AdvQuarryState.java`, `AdvQuarryContainer.java`, `AdvQuarryScreen.java`, `PowerMap.java` (`Default.ADV_QUARRY`), `PickIterator.java`.

### What the advanced quarry is (the exact differences from the quarry)

| | Quarry (upstream) | Advanced quarry (upstream) |
|---|---|---|
| FE buffer | 10,000 | **50,000** (`maxEnergy`), capacity x (1 + efficiency) |
| break base | 25 FE | **30 FE** (stone 45) |
| unit of work | one block | **one whole (x, z) column**, from y-1 down to the DigMinY floor |
| search | none | **1.25 FE per block of the target's Y**, once per target before its column |
| fluid | pump module, 125/cell | 125 FE per fluid cell in the column |
| target order | serpentine per Y layer | `AdvQuarryTarget.North` (+z then -x) or `ChunkByChunk` |
| switches | - | `WorkConfig {startImmediately, placeAreaFrame, chunkByChunk}`, default (true, true, false) |
| states | `FINISHED, WAITING, …FILLER` | `FINISHED, WAITING, MAKE_FRAME, BREAK_BLOCK, CLEAN_UP` |
| modules | nine-slot module screen | its own five-slot module inventory (the pump module is filtered out) |
| screen | `GeneralScreenHandler` | `AdvQuarryScreen` over `AdvQuarryContainer` (no machine slots) |
| default area | 11 x 11 x 5 frame, 9 x 9 interior | the machine's whole chunk (chunk bounds one out), Y pos..pos+4 |

### Landed subset and recorded deviations

- Content: the `adv_quarry` block declaration (stone template, hardness 1.5, resistance 10, `facing` + `working`), its blockstate, block and item models, the four block textures, the item definition, loot table (the quarry's 26.3 self-drop shape), the upstream recipe rewritten in 26.3's ingredient syntax (`#c:storage_blocks/diamond`, `#c:storage_blocks/emerald`, `#c:nether_stars`, the quarry, dragon head, ender eye; the three convention tags are declared with their vanilla member), the block name (`Chunk Destroyer`, upstream's `block.quarryplus.adv_quarry`), the creative-tab entry and the pickaxe tag entry.
- Block entity type `quarryplus:adv_quarry` bound to the block; the 50,000 FE energy domain (`block_energy`, every face inserts, none extracts); a nine-slot side-agnostic storage container (`block_container`, no menu).
- Pure rules (`runtime`): `search_cost`, `adv_break_cost` (the 30 FE base through the shared enchantment formula), `WorkConfig`, `adv_footprint`, `adv_target` (`North` and `ChunkByChunk`), `adv_column_charge`, `adv_advance`, `adv_capacity`/`adv_restored_energy`. Ten new unit tests (116 total).
- The tick: first-tick area init (the chunk box), `WorkConfig` read from `wcStart`/`wcFrame`/`wcChunk`, the 0.5 % start threshold, the DigMinY floor (`floorY`, else the level's bottom + 1), the search charge once per target (`search` flag), the all-or-nothing column plan (30 x hardness per break + 125 per fluid cell), the break pass (tool and drop path shared with the quarry, drops into the nine slots) and the fluid cells set to air.
- The `/quarryplus floor <y> <pos>` command (op 2) is the DigMinY setter; `/quarryplus info`, `energy` and `area` accept the advanced block too (`area` is the screen's Start button: it starts at once and owes no frame). The info line reads `Adv Quarry: <FE>/<cap> FE, mined N of T, waiting|working|done, inventory …` with T the column footprint.
- Deviations: the screen/menu is not ported (`blocked(menu-with-no-machine-slots)`, the 0.2.26 chunk-marker ruling: upstream's container holds no machine slots and the pin's content menu type needs 1..=256); the five-slot module inventory is not ported (the module effects are toggled by the quarry's commands/NBT keys; the repeat flag is read); `MAKE_FRAME` is not ported (the area is the dig footprint, the frame flag is saved but inert); `CLEAN_UP` and `removeEdgeFluid` are not ported (fluid cells of a column are drained in its pass; no edge damming); the fluid cells are set to air instead of upstream's bucket pickup into storage; the item-entity/falling-block/XP/chest-minecart sweeps in the column pass are not ported; save-to-item is not ported (upstream's `saveToItem` deliberately saves no NBT); the advancement is not carried; the GUI texture is not carried (no screen).

### Upstream defects fixed

- **Search energy truncation.** `AdvQuarryEntity.breakBlock` charges `(long) powerMap.searchBase() * ONE_FE * targetPos.getY()`: Java casts the 1.25 FE double to `long` *before* the multiply, so the configured 1.25 FE per Y is charged as 1 FE per Y. The port charges the configured value, `floor(1.25 x y)` (99 -> 123 FE). A user would notice a slightly higher search cost than upstream actually charges.

### Pin surfaces per part (no blocked part)

`Registrar::block_entity_type`/`block_entity_part`/`block_part`/`item_part`/`block_energy`/`block_container` (generated wire `:2060-2062`, `:1222`), `LevelRef::block`/`block_state`/`fluid_state`/`is_loaded`/`set_block`/`destroy_block`/`dimension_type`/`world_border` (`mod_api_generated_host.rs:2156`, `:2523`), `ServerHost::set_block_property` (`:143`), `HostBlockStates::destroy_speed`, `BlockEntityTickEvent`. No blocked part.

### Evidence (0.2.28, 113,582 B, sha256 `a8bb88ed336fd6a23da6963b7832959c219701198f32f13b94ac8c1f283cd2f8`, 81 entries)

TDD red first hosted: run **50574746910** (`test/github-actions-quarryplus`) - `fmt EXIT:0`, `unit.log EXIT:101` with exactly the new tests' missing symbols (`E0422`/`E0433` `WorkConfig`, `E0425` `search_cost`/`adv_break_cost`/`adv_footprint`/`adv_target`/`adv_column_charge`/`adv_advance`), while the e2e job was skipped by `needs: ladder`. Two intermediate reds were the agents' own defects, not product failures: run 50575431778 was fmt-only (`EXIT:1`, rustfmt diff in lib.rs - the diff was applied verbatim), and run 50575926778 compiled but had two wrong test expectations (114 passed, 2 failed: efficiency raises rather than lowers the upstream per-break cost; z=16 belongs to the next chunk in the chunk order). Both tests were corrected to assert the real intended behaviour, not the code.

Green on the final bytes, hosted run **50578715166** (`test/github-actions-quarryplus`, GH backend; `ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04`, rationale github primary with the shared queue below its cap):
- ladder: `fmt EXIT:0`, `cargo test` -> **116 passed** (106 baseline + 10 advanced-quarry runtime tests), `clippy EXIT:0`, 0 warnings.
- package: two builds byte-identical (`BUILD_CMP=identical`, both `a8bb88ed…`), `CHECK_EXIT=0`, `FITS_EXIT=0` (`7ec3f5b made for`); **113,582 B** `a8bb88ed…`, deployed by `gh-slice.sh mirror` (`package-deployed.txt`).
- in-game default **PASS + EXIT:0**, Phase AF exact: after `/floor 98` and `/area … 0 1` the readout was `Adv Quarry: 0/50000 FE, mined 0 of 1, waiting, inventory empty`; after `/energy 500` it read `Adv Quarry: 287/50000 FE, mined 1 of 1, done, inventory minecraft:cobblestone x2` (123 FE search for target Y 99 + 2 stone x 45 FE = 213 spent), blocks 99 and 98 air, the block below the floor at 97 still stone; then the carried `adv_quarry` recipe crafted exactly one `quarryplus:adv_quarry`, consuming 2 diamond blocks, 2 emerald blocks, 1 dragon head, 1 nether star, 1 ender eye and 2 quarries (grid empty).
- inverted `SELFTEST=1` leg (the generic X flip) **FAIL + EXIT:1**: `FAIL: the tank holds 1000 mB from the picked-up slab, expected 0 (selftest flip)`.

### Screens

`SHOT_GATE=PASS frames=6`. All six frames were read-open against the parsed assertions: adv-quarry (the chat readout `0/50000 FE … waiting` twice, `500/50000 FE` set, `287/50000 FE, mined 1 of 1, done, inventory minecraft:cobblestone x2` - matches; the machine block sits at the top edge of the view, its texture not identifiable beyond doubt from that angle), chunk-marker (`minY 100, size 16, maxY 100, zDirection NEGATIVE, xDirection NEGATIVE` - matches), flexible-marker (green post; `minX 410, maxX 420, minZ -5, maxZ 5, direction west` - matches), pump-edge (`750/10000 FE … pump 2 cells, tank 2000 mB` - matches; the pocket is not identifiable from that distance), pump-no-down (`875/10000 FE … pump 1 cells, tank 1000 mB` - matches; the water layer below the glass is not identifiable beyond doubt), quarry-menu (Quarry Plus panel, 9 slots, slot 300 = 2 cobblestone, inventory - matches). Hashes: `bc352d17…9ad50`, `12ebaba6…49023`, `fcfb7ff1…5463c`, `967de170…a9d2`, `a7d81666…9329`, `6448cfb9…043c`. PNGs deleted after the verdicts; `shots-manifest.txt` kept.

### Coverage

| Family | Verdict |
|---|---|
| adv_quarry block, blockstate, block entity (place, read, tick) | tested (AF: setblock, info, column mined) |
| 50,000 FE energy domain | tested (AF: 500 fed, 287 read) |
| search energy per target | tested (AF: 123 FE in the 213 spent) |
| whole-column break + drops | tested (AF: 2 stone air, 2 cobblestone collected) |
| DigMinY floor | tested (AF: block at 97 stayed below floor 98) |
| `/quarryplus floor` setter | tested (AF) |
| `/quarryplus info` adv type | tested (AF) |
| target order `North` | unit only |
| target order `ChunkByChunk` | unit only |
| WorkConfig flags (start/frame/chunk) | unit only; start exercised by `/area`, frame inert |
| carried adv_quarry recipe | tested (AF: crafted, ingredients consumed) |
| fluid cells in a column | not exercised in game (no fluid in AF's column) |
| adv screen / container menu | blocked(menu-with-no-machine-slots) - not ported |
| five-slot module inventory | not ported |
| MAKE_FRAME state | not ported |
| CLEAN_UP / removeEdgeFluid | not ported |
| column item-entity / falling-block / XP / minecart sweeps | not ported |
| bucket pickup of column fluids | not ported (set to air) |
| save-to-item | not ported (upstream saves no NBT) |
| advancement | not carried |
| GUI texture | not carried (no screen) |

### Changelog for 0.2.28

> Advanced quarry (`quarryplus:adv_quarry`, upstream's Chunk Destroyer): a 50,000 FE machine that
> breaks a whole (x, z) column per target from the block's Y-1 down to its DigMinY floor, paying
> 1.25 FE per block of the target's Y to search and 30 FE x hardness per block (125 FE per fluid
> cell); its work config (start, area frame, chunk by chunk) is saved and read, `/quarryplus area`
> starts it, `/quarryplus floor` sets its floor, and `/quarryplus info` reads its type. The block,
> item, models, textures, recipe, loot, lang, creative tab and pickaxe tag are carried; its screen
> is blocked by the pin's menu slot rule and its module inventory, frame, cleanup and sweeps are
> recorded gaps.

Visual: screenshots read-open 6 frame(s), sha256 bc352d17066d50266e1ce4e2181a9f6e08fc26c404c2d806f85b995c14e9ad50, 12ebaba6eb2eca92793e978d8bfb4525b8a4179270aa10d36eacbd4732749023, fcfb7ff1ecd4bd9f88f45de4883582023ef304000f15e65d49c6336c48b5463c, 967de170fdbce6b4c0d5d7fbbda70dffd9a9d03809a6aae3ec87ec1873f6a9d2, a7d8166666efd0dae06546db2a1132c9dabbd9ce26a3f3230981261bed6c9329, 6448cfb941dba9debc20071df7a4157c4363c20b25b64b9965f22481850d043c, verdict recorded (each frame matched its parsed values as above), PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04; red 50574746910, fmt-only 50575431778, test-authoring red 50575926778); single backend: no other backend tried

## Next slice

Advanced Pump - the remaining machine family in the jar (`AdvPumpBlock`/`AdvPumpEntity`/
`AdvPumpTarget`, its own screen and module inventory). Gap source: the family is in no coverage
table yet; the pump module's port covers the plain pump's chain, not this machine. Fits the
machines tier: a block entity with a fluid tank, a BFS target over one Y layer
(`AdvPumpTarget`, flood fill through fluid/replacement blocks, sorted top-outside-in), FE per
drained cell, and the 1024 FE / 512 mB / range 32 PowerMap defaults. Assertion: place
`quarryplus:adv_pump`, fill a 3 x 3 x 1 water pocket beside it, feed FE with
`/quarryplus energy`, and read from `/quarryplus info` the exact `Adv Pump: <FE>/1024 FE,
tank <mB>/512 mB minecraft:water` after the pocket drains to air, with a `SELFTEST=AP` flip
failing `EXIT:1`.

## Advanced Pump (2026-12-20, version 0.2.29)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Gate (`ports/_shared/evidence/quarryplus-advpump/gate-advpump.txt`): the licence, dispatch, registry, jar-census and pin-surface checks were run before the first edit and recorded there. Class + tier unchanged: `content` / `machines`. `licence-gate.py` exit 0, `dispatch-gate.py` exit 0 (OURS on main -> Update). Registry at the gate: GitHub `main` carries 0.2.15 (newest), 0.2.9, 0.2.8…; **PR #2838 "Update quarryplus 0.2.28" OPEN** (head `submit/quarryplus-0.2.16`) with 0.2.16-0.2.28; **0.2.29 was unused**. Pre-slice bytes: the 0.2.28 package 113,582 B `a8bb88ed336fd6a23da6963b7832959c219701198f32f13b94ac8c1f283cd2f8`; manifest 0.2.28 at the campaign pin `7ec3f5b…`. Jar re-derived from `licence-cache`: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B, `license = "GNU Lesser General Public License v3.0"`.

Upstream (read at v21.1.165 commit `42d30e43…` from `ports/_shared/upstream/quarryplus`, behaviour analysis only, no Java translated): `AdvPumpEntity.java`, `AdvPumpTarget.java`, `AdvPumpBlock.java`, `AdvPumpContainer.java`, `AdvPumpScreen.java`, `PowerMap.java` (`Default.ADV_PUMP`), `FluidDrain.java`, `SoftBlock.java`.

### What the advanced pump is

A standalone fluid machine: it walks Y layers **downward** from just below its own block, runs one breadth-first flood per layer from the cell below itself, drains every fluid cell it reaches, and descends when the layer is empty, finishing on a solid floor. The numbers are `PowerMap.Default.ADV_PUMP`: **1024 FE** buffer, fluid capacity **512** (buckets), range **32**, and **100/80/50/20 FE** per drained source at Unbreaking 0..3. The flood steps through fluid cells *and* through the placeholder block the pump leaves behind (`SoftBlock`), so a drained pocket keeps being searched; the result is sorted top-outside-in (Y descending, then Manhattan distance from the start descending).

### Landed subset and recorded deviations

- Content: the `adv_pump` block declaration (stone template, hardness 1.5, resistance 10, `working` boolean), its blockstate, block and item models, the four carried block textures (`adv_pump_{bottom,side,top,top_w}.png`), the item definition, the self-drop loot table (upstream's `machine_loot_function` replaced by the vanilla shape), the upstream recipe rewritten in 26.3's ingredient syntax (`minecraft:bucket`, `#c:gems/diamond`, `#c:ingots/iron`, `#quarryplus:markers`, `#c:dusts/redstone`; the diamond tag is declared with its vanilla member), the block name, the creative-tab entry and the pickaxe tag entry. `quarryplus:soft_block` is carried too (glass template, no item, no loot table, upstream's `dummy_block` model and texture) because the flood and the placeholder cleanup are the pump's own state.
- Block entity type `quarryplus:adv_pump` bound to the block; the 1024 FE energy domain (`block_energy`, every face inserts, none extracts); one 512-bucket tank (`block_fluids`, every face).
- Pure rules (`runtime`): `ADV_PUMP_MAX_ENERGY`, `ADV_PUMP_FLUID_CAPACITY`, `ADV_PUMP_RANGE`, `ADV_PUMP_BASE_ENERGY`, `adv_pump_energy`, `adv_pump_range`, `in_pump_range`, `adv_pump_target` (the layer flood with its sort), `adv_pump_should_finish`, `soft_chain` (26-neighbour placeholder chain) and `adv_pump_drain`. Ten new runtime tests plus one glue test for the info line (127 total).
- The tick: the layer search from `[x, currentY, z]` with the circular range, source drains at 100 FE (the port **waits** without FE; upstream force-charges), one bucket into the tank per source, water replaced by the placeholder and other fluids by air, `deleteFluid` discarding the tank gain, repeat-tick module actions per tick, then the item/fluid push tickers. When the layer is empty it descends one Y, finishes on a solid non-placeholder floor, removes the leftover placeholder in its own column and the 26-connected chain (upstream's delayed `ChainBreakTask`, done synchronously), and keeps the `working` property (with the quarry's chunk ticket) equal to the machine state.
- `/quarryplus info` and `/quarryplus energy` accept the advanced pump (`Adv Pump: <FE>/1024 FE, tank <mB>/512000 mB <fluid>`); `/quarryplus advpump <frame> <delete> <downward> <pos>` (op 2) sets the three screen switches.
- Deviations: the screen/menu is not ported (`blocked(menu-with-no-machine-slots)`, the chunk marker's 0.2.26 ruling: upstream's container holds module slots, not machine slots); the five-slot module inventory is not ported; `placeFrame` is saved and read but the frame damming is not ported; `searchDownward` is implemented in the flood and unit-tested but not exercised in game; the energy capacity does not scale with Efficiency (`1024 * 2^efficiency` upstream) and is fixed at 1024 while the range does read Fortune/Silk Touch; upstream's `fluidCapacity` is 512 buckets (`* MachineStorage.ONE_BUCKET`) and the port reads it in mB as 512,000 - the brief's `tank <mB>/512 mB` template read the configured 512 as mB, and the artefact wins.

### Pin surfaces per part (no blocked part)

`Registrar::block_entity_type`/`block_entity_part`/`block_part`/`block_energy`/`block_fluids` (generated wire), `LevelRef::block`/`block_state`/`fluid_state`/`set_block`, `ServerHost::block_state_id`/`set_block_property`, `BlockEntityTickEvent`. No blocked part.

### Evidence (0.2.29, 124,965 B, sha256 `9b5cf8960bae52a740c159a1d43d4a13586aaed7844bd14e2dc999d4e0969724`, 98 entries)

TDD red first hosted: run **50585101757** (`test/github-actions-quarryplus`) - `fmt EXIT:0`, `unit.log EXIT:101` with exactly the new symbols missing (`E0425` `ADV_PUMP_MAX_ENERGY`/`ADV_PUMP_FLUID_CAPACITY`/`ADV_PUMP_RANGE`, `adv_pump_target`/`adv_pump_drain`/`adv_pump_energy`/`adv_pump_should_finish`, `soft_chain`, the test-side `adv_pump_range`/`in_pump_range`) while the e2e job was skipped by `needs: ladder`. Intermediate reds, all agent-side defects, none a product failure: fmt-only runs **50584741001**, **50586210200**, **50588484313** (rustfmt diffs, each applied verbatim); compile red **50586823656** (`E0317` - an `if` without `else` after folding the search branch into `can_work`; also `E0639` `ModFluidTanks` is non-exhaustive, fixed to `Default` + fields); test-authoring red **50587400875** (127 passed, 1 failed: the circle test expected 2 cells but the init cell itself is fluid and counted - the expectation was corrected, not the code); clippy red **50588792471** (128 passed, then `-D warnings` refused two functions used only by tests - `adv_pump_range` now drives the search radius from the saved enchantments, `adv_pump_remaining` was folded into the per-tick recomputation and removed).

Green on the final bytes, hosted run **50589440144** (`test/github-actions-quarryplus`, GH backend; `ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04`):
- ladder: `fmt EXIT:0`, `cargo test` -> **127 passed**, `clippy EXIT:0`, 0 warnings.
- package: two builds byte-identical (`BUILD_CMP=identical`), `CHECK_EXIT=0`, `FITS_EXIT=0` (`7ec3f5b made for`); **124,965 B** `9b5cf896…`, deployed by `gh-slice.sh mirror` (`package-deployed.txt`).
- in-game default **PASS + EXIT:0**, Phase AP exact: `Adv Pump: 124/1024 FE, tank 9000 mB/512000 mB minecraft:water` after the sealed 3 x 3 water layer drained (9 sources x 100 FE of the 1024 buffer, 9 buckets in the tank), all nine cells read air; the delete-switch machine read `Adv Pump: 924/1024 FE, tank 0 mB/512000 mB empty` after one source, and the switch reply was `Advanced pump: frame on, delete on, search downward off.`
- inverted `SELFTEST=1` leg (the generic X flip) **FAIL + EXIT:1**: `FAIL: the tank holds 1000 mB from the picked-up slab, expected 0 (selftest flip)`.
- AP family inversion on the same bytes: run **50591480929** (`selftest_name=AP`): default PASS + `EXIT:0`, inverted **FAIL + `EXIT:1`**: `FAIL: expected /quarryplus info to say 'tank 8000 mB/512000 mB', got 'Adv Pump: 124/1024 FE, tank 9000 mB/512000 mB minecraft:water'`.

### Screens

`SHOT_GATE=PASS frames=7` on run 50589440144; all seven frames were read-open against the parsed assertions. adv-pump: the pump block at the bottom edge of the view and the chat readout `Adv Pump: 124/1024 FE, tank 9000 mB/512000 mB minecraft:water` - matches (the drained pocket is not visible from that angle). adv-quarry: the readouts `0/50000 FE, mined 0 of 1, waiting`, `500/50000 FE` set, `287/50000 FE, mined 1 of 1, done, inventory minecraft:cobblestone x2` - matches (the machine block at the view's top edge, its texture not identifiable beyond doubt). chunk-marker: `{minY: 100, size: 16, maxY: 100, zDirection: NEGATIVE, xDirection: NEGATIVE, …}` - matches. flexible-marker: the green post and `{minX: 410, maxX: 420, minZ: -5, maxZ: 5, direction: west}` - matches. pump-edge: `750/10000 FE … pump 2 cells, tank 2000 mB minecraft:water` - matches (the pocket is not identifiable from that distance). pump-no-down: `875/10000 FE … pump 1 cells, tank 1000 mB minecraft:water` - matches (the water layer below the glass is not identifiable beyond doubt). quarry-menu: the Quarry Plus panel, 9 slots, slot 300 = 2 cobblestone, the inventory below - matches. Hashes: `62767d15…08e0`, `e44bba9b…5f6e`, `b677a300…ba86`, `7497209f…ecf0`, `ae615b5f…271a`, `368a7ba4…e125`, `847d921f…5410`. PNGs deleted after the verdicts; `shots-manifest.txt` kept. The AP inversion run 50591480929 captured the same seven scenes (a different player name): all seven were read-open and matched too; its hashes are in its own `shots-manifest.txt`.

### Coverage

| Family | Verdict |
|---|---|
| adv_pump block, blockstate, block entity (place, read, tick) | tested (AP: setblock, info, layer drained) |
| 1024 FE energy domain | tested (AP: 1024 fed, 124 read) |
| 100 FE per drained source | tested (AP: 900 spent for 9 sources) |
| one-bucket-per-source tank fill | tested (AP: 9000 mB) |
| layer flood through fluid + placeholders | tested (AP: the sealed pocket drained) |
| top-outside-in sort | unit only |
| placeholder replacement + leftover chain removal | tested (AP: all nine cells air) |
| shouldFinish on a solid floor | tested (AP: the machine finished at stone y=98) |
| range circle (32) | tested by the scene (the 3x3 is inside); unit for the edge |
| searchDownward | unit only (not exercised in game) |
| deleteFluid switch | tested (second machine: 924 FE, empty tank) |
| placeFrame switch | command reply only (damming not ported) |
| carried adv_pump recipe | not exercised in game (the AF craft is the advanced quarry's); the recipe is carried and its tags declared |
| adv screen / container menu | blocked(menu-with-no-machine-slots) - not ported |
| five-slot module inventory | not ported |
| chunk loader | tested indirectly by the quarry's ticket; the pump shares it |
| enchantment scaling (capacity x 2^efficiency) | not ported (capacity fixed at 1024; range reads Fortune/Silk) |
| advancement | not carried |

### Changelog for 0.2.29

> Advanced pump (`quarryplus:adv_pump`, upstream's standalone pump): a 1024 FE machine that drains one Y layer of fluid at a time, flooding through fluid and through the placeholder it leaves, top-outside-in, paying 100 FE per source into a 512-bucket tank; it descends when a layer is empty, finishes on a solid floor, cleans its placeholders up, and keeps its working state. `/quarryplus info` reads `Adv Pump: <FE>/1024 FE, tank <mB>/512000 mB <fluid>`, `/quarryplus energy` sets it, and `/quarryplus advpump` sets its frame/delete/downward switches. The block, item, models, textures, recipe, loot, lang, creative tab and pickaxe tag are carried; its screen is blocked by the pin's menu slot rule.

Visual: screenshots read-open 7 frame(s), sha256 62767d15734173f280eb5c08d852ae58ba411df7cfe10fb3a2f6f869df3608e0, e44bba9bd28da90cefbd3c45882739a4e6a7bc364a5e04553ef3b66825c25f6e, b677a300ee7226c4f61c6cf88ef07c183425d9e8f07020392094b082c528ba86, 7497209f713d4b962f1504f6f955b4787598c2f045c6d825ba1499f47e2aecf0, ae615b5fdf3c55567e6497caecd770b0e2e931c465744efa6c5e610cae2a271a, 368a7ba4b84469abc622463d0ddefef0d812e71ee721fd87bdf8a59d24b7e125, 847d921f57e778d42e3114cd21afc275f11f1baa6bfbe30a89135d2166255410, verdict recorded (each frame matched its parsed values as above), PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04; red 50585101757, fmt-only 50584741001/50586210200/50588484313, compile red 50586823656, test-authoring red 50587400875, clippy red 50588792471, green 50589440144, AP inversion 50591480929); single backend: no other backend tried

## Advanced Pump fluid cells (2026-12-20, version 0.2.30)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Gate (`ports/_shared/evidence/quarryplus-topup/gate-topup.txt`): `licence-gate.py quarryplus` exit 0 (LGPL-3.0-only, ported -> dispatchable), `dispatch-gate.py quarryplus` exit 0 (registry OURS on main -> Update). Registry at the gate: GitHub `main` newest **0.2.15**; **PR #2838 "Update quarryplus 0.2.29" OPEN** (head `submit/quarryplus-0.2.16`) carrying 0.2.16-0.2.29; **0.2.30 was unused**. Pre-slice bytes: the 0.2.29 package 124,965 B `9b5cf8960bae52a740c159a1d43d4a13586aaed7844bd14e2dc999d4e0969724`; manifest 0.2.29 at the campaign pin `7ec3f5b…`. Jar re-derived from `licence-cache`: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B, 605 entries. Class + tier unchanged: `content` / `machines`.

Upstream (read at v21.1.165 commit `42d30e43…` from `ports/_shared/upstream/quarryplus`, behaviour analysis only, no Java translated): `FluidDrain.drainSourceInto` (a `LiquidBlock` source stores one bucket of its own fluid and takes the replacement; a non-`LiquidBlock` `BucketPickup` decides its own post-removal state and its picked fluid goes to the tank; a neither block takes the replacement), `AdvPumpEntity.pumpFluid` (an empty cell is skipped, a non-source fluid is replaced for free with no bucket stored, a source pays `baseEnergyPerSource` and is drained) and `getStateForReplace` (`FluidTags.WATER` -> the soft placeholder, every other fluid air).

### What changed

- `runtime`: new `PumpReplace` enum and `pump_replace(in_water_tag)` rule (upstream `getStateForReplace`), one new test (`a_water_cell_leaves_the_placeholder_even_when_flowing`), **128 total**.
- `src/lib.rs`, the advanced pump's cell loop: the replacement family is read with `host.fluid_in_tag(<fluid id>, "minecraft:water")` (`fluid_is_same` as the fallback when no fluid tag map is installed) instead of comparing the id to exactly `minecraft:water`. A flowing water cell's id is `minecraft:flowing_water`, so the old check wrote **air** where upstream writes the placeholder (`FluidTags.WATER` holds the source and its flowing form). The source-only FE charge and the `FluidDrain` branches (`remove_fluid_at`: BucketPickup pickup, LiquidBlock bucket, replacement) were already shared with the plain pump.
- Proved for this machine (previously only for the plain pump's chain): the waterlogged-slab bucket pickup, and the free removal of a flowing cell.

### Coverage (the 0.2.29 row "placeholder replacement + leftover chain removal" is split: the placeholder half is now AP3's, the chain-removal half stays AP's)

| Family | Verdict |
|---|---|
| placeholder replacement by the water family (flowing included) | tested (AP3: the drained flowing cell and the source cell both read quarryplus:soft_block) |
| bucket-pickup source (waterlogged slab) for the advanced pump | tested (AP2: 924/1024 FE, tank 1000 mB, slab stays reading waterlogged=false) |
| flowing fluid (non-source): free, nothing stored | tested (AP3: one source x 100 FE leaves 0 FE, the tank holds only its 1000 mB) |

### Evidence (0.2.30, 125,626 B, sha256 `8876879e9bb649f69c235ccd4cb1c27d4ad5130bc2b605b18d4338c4093620f1`, 98 entries)

TDD red first hosted: run **50595765200** (`test/github-actions-quarryplus`) - `fmt EXIT:0`, `unit.log EXIT:101` with exactly the new symbols missing (`E0425 pump_replace`, `E0433 PumpReplace`, both at the new test's lines), the e2e job skipped by `needs: ladder`.

Green on the final bytes, hosted run **50596295792** (`test/github-actions-quarryplus`, GH backend):
- ladder: `fmt EXIT:0`, `cargo test` -> **128 passed**, `clippy EXIT:0`, 0 warnings.
- package: two builds byte-identical (`BUILD_CMP=identical`), `CHECK_EXIT=0`, `FITS_EXIT=0` (`7ec3f5b made for`), deployed by `gh-slice.sh mirror` (`package-deployed.txt`).
- in-game default **PASS + EXIT:0**: AP2 `Adv Pump: 924/1024 FE, tank 1000 mB/512000 mB minecraft:water`, slab `minecraft:oak_slab` with `waterlogged=false reads true`; AP3 `Adv Pump: 0/1024 FE, tank 1000 mB/512000 mB minecraft:water`, `drained flowing cell -> true; drained source -> true`.
- inverted `SELFTEST=1` leg (the generic X flip) **FAIL + EXIT:1**.
- AP2 family inversion, run **50598043243** (`selftest_name=AP2`): default PASS + `EXIT:0`, inverted **FAIL + `EXIT:1`**: `FAIL: the tank holds 1000 mB from the picked-up slab, expected 0 (selftest flip)`.

### Screens

`SHOT_GATE=PASS frames=7` on run 50596295792; all seven frames were read-open against the parsed assertions: adv-pump (`Adv Pump: 124/1024 FE, tank 9000 mB/512000 mB minecraft:water`), adv-quarry (`0/50000 FE, mined 0 of 1, waiting` then `287/50000 FE, mined 1 of 1, done, inventory minecraft:cobblestone x2`), chunk-marker (`{minY: 100, size: 16, maxY: 100, zDirection: NEGATIVE, xDirection: NEGATIVE, id: quarryplus:chunk_marker}`), flexible-marker (the green post and `{minX: 410, maxX: 420, minZ: -5, maxZ: 5, direction: west}`), pump-edge (`750/10000 FE … pump 2 cells, tank 2000 mB minecraft:water`), pump-no-down (`875/10000 FE … pump 1 cells, tank 1000 mB minecraft:water`), quarry-menu (the Quarry Plus panel, 9 slots, 2 cobblestone). Hashes: `90b973e6…b40c`, `465fb8a3…1cc9`, `87794222…ec55`, `55b947bc…ef7b`, `23891b6b…43d3`, `dad17fac…95b1`, `b7df5dbc…78e6`; verdict file `ports/_shared/evidence/quarryplus/shots-verdict-50596295792.txt`. PNGs deleted after the verdicts; `shots-manifest.txt` kept. The AP2 inversion run captured the same seven scenes (a different player name), all read-open and matched too; its hashes are in `shots-verdict-50598043243.txt`.

### Changelog for 0.2.30

> Advanced pump fluid cells: a water cell now takes the pump's placeholder by the water family (`FluidTags.WATER`) - a flowing water cell included - instead of only the exact `minecraft:water` id. Proved for the advanced pump: a waterlogged source is picked up by its own block (the slab stays, un-waterlogged) and its bucket fills the tank, and a flowing cell is removed for free with nothing stored.

Visual: screenshots read-open 7 frame(s), sha256 90b973e65cd9b74bd56b7fe23a86d863ac111637670815bea6b74c16c8ecb40c, 465fb8a3e01c19e8c343e7f90c0e9ee40e8ebb75126d08c1f73423ce7ab31cc9, 87794222e598147fcd95d98baa3a9dee5eaa833b55636d4e447e30fa496dec55, 55b947bc5b77b521165b82d54e9c9acf56a383c70d01b6a6c25a55d5f545ef7b, 23891b6b86fc8dfc81396d1cf5f9fe4f402685689576406865caf1d2ee2b43d3, dad17fac4f662e78c1c23414b946d86f04d9375b6387c5c1fdc054c733d295b1, b7df5dbcab59c0aa6d59019026677f1373abfbfafc87ff7d746549d7f21878e6, verdict recorded (each frame matched its parsed values as above), PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04; red 50595765200, green 50596295792, AP2 inversion 50598043243); single backend: no other backend tried

## Advanced pump recipe in game (2026-12-20, coverage-only - version 0.2.30 unchanged)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus-topup/gate-advpump-recipe.txt`, written before the first hosted run). Class + tier unchanged: `content` / `machines`. `licence-gate.py` exit 0, `dispatch-gate.py` exit 0 (OURS on main -> Update). Registry at the gate: GitHub `main` head `d356e99e…` carries 0.2.15; **PR #2838 "Update quarryplus 0.2.30" OPEN** (head `submit/quarryplus-0.2.16`, mergedAt null); **0.2.31 unused** (no bump in this slice). Delivered package at the gate: 125,626 B `8876879ee9bb...` (see package evidence), manifest 0.2.30 at the campaign pin `7ec3f5b…`. Jar re-derived from `ports/_shared/licence-cache`: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B, 600 entries.

Upstream recipe (jar `data/quarryplus/recipe/adv_pump.json`, 1.21 object shape): `ibi / rdr / imi` -> 1 advanced pump with `b minecraft:bucket`, `d #c:gems/diamond`, `i #c:ingots/iron`, `m #quarryplus:markers`, `r #c:dusts/redstone`. The port's 26.3 string form is the same pattern and key, and the package declares all four tags with their vanilla members.

### Gate answer and what changed

- The recipe crafts: the pin's crafting table accepts the shaped recipe with tag ingredients (Phase AA/AB already crafted two tag recipes; AQ does the advanced pump).
- `tools/e2e.sh` gains **Phase AQ** (harness only; `tools/` is not packed, so the package bytes do not change): 4 iron ingots, 1 bucket, 2 redstone, 1 diamond and 1 marker are given, the table opened with `ctl interact`, the pattern placed through `ctl click-slot`, then asserted: result slot 200 is `quarryplus:adv_pump` x1; after the shift-click the player holds exactly 1 advanced pump and none of the ingredients, the grid is empty.
- No product code, no unit test: a recipe is pure data and `src/` holds no recipe code (`grep recipe src/runtime.rs src/lib.rs`: 0 hits), so a new unit test would pass immediately - not a TDD red, and an unproven red is never claimed (the AA/AB precedent). The fail-capability proof is the AQ inversion below.
- `SELFTEST=AQ` (or `SELFTEST_AQ=1`) asserts a crafted count of 2 and must fail.

### Evidence

- Green run **50601865840** (`test/github-actions-quarryplus` head `2522478`, push-triggered after `gh-slice.sh dispatch` admission refused on a circuit-open from a queue-stalled run; `ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04`): ladder `fmt EXIT:0`, `cargo test` -> **128 passed** (unchanged baseline - no new test), `clippy EXIT:0`; package x2 byte-identical (`BUILD_CMP=identical`), `CHECK_EXIT=0`, `FITS_EXIT=0` (`7ec3f5b made for`); deployed by `gh-slice.sh mirror`, sha/size unchanged; e2e default **PASS + EXIT:0** with Phase AQ exact: `result slot 200: {"count":1,"item":"quarryplus:adv_pump","slot":200}`, `inventory after the craft: {"adv":1,"iron":null,"bucket":null,"redstone":null,"diamond":null,"marker":null}`, `grid after the craft: []`; the inverted `SELFTEST=1` leg (X's flip) ends `EXIT:1` as required.
- AQ inversion run **50604303457** (`gh workflow run … -f selftest_name=AQ`): default leg PASS + `EXIT:0`; inverted leg `(selftest: must fail): asserting the crafted advanced pump count is 2` -> `FAIL: the crafted advanced pump count is 1, expected 2 (selftest flip)` -> **`EXIT:1`** (the workflow concludes success because the inverted leg failed as required).

### Coverage

| Family | Verdict |
|---|---|
| carried adv_pump recipe crafted in a crafting table | tested (Phase AQ: result slot 200 advanced pump x1) |
| every ingredient consumed | tested (AQ: 4 iron ingots, 1 bucket, 2 redstone, 1 diamond, 1 marker all null; grid empty) |
| tag-keyed ingredients resolve | tested (the craft matched with the members of #c:ingots/iron, #c:dusts/redstone, #c:gems/diamond, #quarryplus:markers) |
| fail-capability of the phase | tested (`SELFTEST=AQ` FAIL + EXIT:1, run 50604303457) |

The 0.2.29 coverage row `carried adv_pump pump recipe | not exercised in game` is now **tested** (Phase AQ).

### Changelog

No product change: 0.2.30 stays delivered. Harness only.

Visual: screenshots read-open 8 frame(s), sha256 600044d06e6558dff9b76af2f21d00751716c8171687c654bc10ed0c43a8d6a1, e9d942b7613db456bc2d99874fa5154004d3b04db2082cd6b4c6462b5e6ca82a, 87c43e727cef71eb230bd5b37fa3b46075dcf7fda1ba3da777f6a72fc967297e, c66cff049e4bd6100fbe8efe749b264830680c4e951321064eb120f8faa3ac28, 1a9c4878ccb57ec3b1822c4a717fe7e4c58e5840cd57e8e207128396f632c532, eb814d8f0dd7642d2a6b835826141db63bcdb72d90fa72a6ddb78e96afbbe927, 315874d3bac5e710d25953335fe9d3f1d1e7d667dcf859d572a0cfd7efb639ca, 130ee119ef0fd714a8d9a71a633dcd0dc55b3253205812a7ffd2d32e02c038ed, verdict recorded (run 50601865840: adv-pump-recipe - the crafting GUI with ibi/rdr/imi in the grid and the advanced pump in result slot 200, matching the parsed result and the empty post-craft grid; adv-pump - the chat readout 'Adv Pump: 124/1024 FE, tank 9000 mB/512000 mB minecraft:water' matches, the machine not identifiable at that angle; adv-quarry - the readouts '0/50000 FE, mined 0 of 1, waiting' and '287/50000 FE, mined 1 of 1, done, inventory minecraft:cobblestone x2' match; chunk-marker - the chat NBT minY 100, size 16, maxY 100, both directions NEGATIVE matches; flexible-marker - the green post and the chat NBT minX 410, maxX 420, minZ -5, maxZ 5, direction west matches; pump-edge - '750/10000 FE, pump 2 cells, tank 2000 mB' matches, the pocket not identifiable at that distance; pump-no-down - '875/10000 FE, pump 1 cells, tank 1000 mB' matches, the water layer below the glass not identifiable beyond doubt; quarry-menu - the Quarry Plus panel with 2 cobblestone in slot 300 and the inventory below matches), PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04; green run 50601865840 was the push-triggered run after the dispatch admission refused on circuit-open, and the AQ inversion 50604303457 was created with the documented manual gh workflow run form); single backend: no other backend tried

## Advanced quarry fluid cells in game (2026-12-20, coverage-only - version 0.2.30 unchanged)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus-topup/gate-advquarry-fluidcells.txt`, written before the first edit of the slice). Class + tier unchanged: `content` / `machines`. Pin Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19`. `licence-gate.py` exit 0, `dispatch-gate.py` exit 0 (OURS on main -> Update). Registry: GitHub `main` head `653b807b…` carries 0.2.15; **PR #2838 "Update quarryplus 0.2.30" is OPEN** (mergedAt null, head `submit/quarryplus-0.2.16`); **0.2.31 unused** (no bump in this slice). Re-checked before finishing: `main` head `7e03e5de…`, #2838 still OPEN (mergedAt null). Delivered package at the gate: 125,626 B `8876879e…`, manifest 0.2.30 at `7ec3f5b…`. Jar re-derived from `licence-cache`: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B, 600 entries.

Upstream (`AdvQuarryEntity.java` at v21.1.165, commit `42d30e43…`, analysis only): `breakBlocks`' column loop has two exclusive branches - `if (fluidState.isEmpty())` (:549) does hardness and break energy into `toBreak`, `else` (:583-587) adds `breakBlockFluid` into `toDrain`; the sum is charged once (:596). The drain loop (:598-608) stores a bucket only for a `BucketPickup`, calls `breakOneBlock` for a still non-air state (its drops go to storage) and writes the soft-block placeholder. Frame edges are a separate charge (`removeEdgeFluid`, :678-720).

### Gate answers (the brief's questions)

- **Is the fluid cell charged once or as both a fluid and a break?** Once, as a fluid. Upstream's branches are exclusive (:549 vs :583); the port has the same shape - `src/lib.rs:1828-1843`: the fluid test `fluids += 1; y -= 1; continue;` runs before hardness is read, so a fluid cell never enters `breaks`. `adv_column_charge` adds `ADV_FLUID_COST` 125 per fluid cell (`src/runtime.rs:1437-1443`), unit-pinned by `the_adv_column_charge_adds_the_breaks_and_the_fluid_cells` (`:3628-3634`).
- **Does the drained cell's drop path store anything?** Not for plain water. The port sets the cell to air with no `store_drop` (`src/lib.rs:1866-1873`); only the non-fluid branch calls `destroy_block` and stores drops (`:1874-1883`). Upstream stores only a BucketPickup bucket and the `breakOneBlock` drops of a remaining block; a water source answers neither. The port's no-bucket-pickup deviation is already recorded in the 0.2.28 section.

### What changed

- `tools/e2e.sh`: new **Phase AF2** at the AF site (x=500): a sealed stone pocket holding one stone cell at y=99 over one water source at y=98, `/quarryplus floor 98`, `/quarryplus area 500 100 0 0 1`, then 500 FE. Asserted: `207/50000 FE, mined 1 of 1, done` (123 search + 45 stone + 125 fluid = 293), both column cells air, the block below the floor still stone, the container holding the one cobblestone and no water bucket. The named inversion `SELFTEST=AF2` (or `SELFTEST_AF2=1`) asserts the no-fluid debit `332/50000 FE` and must fail. The PASS summary names the new proof.
- No `src/` change and no unit test: the rule is already implemented and unit-tested, so a new test of it would pass immediately - not a TDD red, and an unproven red is never claimed (the Phase Z / AA precedent). The fail-capability proof is the AF2 inversion.

### Evidence

Green on the final bytes, hosted run **50611950998** (`test/github-actions-quarryplus` head `e8cac3e`, `workflow_dispatch` with `selftest_name=AF2`, GH backend, runner `ubuntu-24.04`; the earlier default run **50608051120** on head `e78b2d0` differs only by the PASS-summary echo, which now names AF2):
- ladder: `fmt EXIT:0`, `cargo test` -> **128 passed** (unchanged baseline - no new test), `clippy EXIT:0`, 0 warnings.
- package: two builds byte-identical, `CHECK_EXIT=0`, `FITS_EXIT=0` (`7ec3f5b made for`); `PACKAGE_SIZE=125626 PACKAGE_SHA256=8876879e9bb649f69c235ccd4cb1c27d4ad5130bc2b605b18d4338c4093620f1` deployed by `gh-slice.sh mirror`.
- in-game default **PASS + EXIT:0**, Phase AF2 exact: `Adv Quarry: 0/50000 FE, mined 0 of 1, waiting, inventory empty` before the feed; after 500 FE `Adv Quarry: 207/50000 FE, mined 1 of 1, done, inventory minecraft:cobblestone x1`; `column 99/98 -> air, 97 -> minecraft:stone; inventory cobblestone 1, water buckets 0`.
- inverted AF2 leg **FAIL + EXIT:1**: `(selftest: must fail): asserting the fluid cell was not charged` -> `FAIL: expected /quarryplus info to say '332/50000 FE', got 'Adv Quarry: 207/50000 FE, mined 1 of 1, done, inventory minecraft:cobblestone x1'`.
- the generic `SELFTEST=1` (X's tank flip) inverted leg ends `EXIT:1` in run 50608051120 (same harness except the PASS echo).

### Coverage

| Family | Verdict |
|---|---|
| fluid cell in a column charged once (125 FE) | tested (unit `adv_column_charge`; AF2 207 = 500 - 123 - 45 - 125) |
| fluid cell drained to air | tested (AF2 both column cells air) |
| drained cell stores no drop or bucket | tested (AF2 container cobblestone 1, water buckets 0) |
| below-floor block untouched | tested (AF2 `500,97,0` stone) |
| fail-capability of the fluid debit | tested (`SELFTEST=AF2` FAIL + EXIT:1, run 50611950998) |
| edge fluids (`removeEdgeFluid`) | not ported (0.2.28 recorded deviation) |
| bucket pickup of column fluids | not ported (set to air; 0.2.28 recorded deviation) |

### Changelog

No product change: 0.2.30 stays delivered (125,626 B `8876879e…`). Harness only.

Visual: screenshots read-open 9 frame(s), sha256 8a050ebcad7d339f9161ddb476e127d9ae8ccd604850b6a03e240179afdf9091, 78c65c562a0151824e3d99840b7223e1ddaae6484480bce75b7c69ddd0389f33, fba1b5abdc8d0c760b5f6ebabfd776992851ea019da175a26f0d035aba1a2fe4, 33580c15b7b0282f7d654f4f95967da0b11d8323c7a38c7ac6a12133f7a68a20, 7fa53c10ae2041cb3bb4e3b5fdedfa5ee02eb72228d970c9a1fdf054992ccdfe, 7fb0dca83f39231ed0590d1f196c77979300c333bb2f3c672e62d244cd555837, 53c99ed913186b25c178159c2e07b1fc46db0cf2e048790359f94ad3b4c94373, fbebf9b3bee698091cdac6bbcf61d8b3756a378fc8ccf44673609e85f23a0e95, fbbb587e3e06ccc837f047c52fa4004113b236066d45e1b0b39f8648ba1b5a0d, verdict recorded (adv-quarry-fluid: the chat readout 'Adv Quarry: 207/50000 FE, mined 1 of 1, done, inventory minecraft:cobblestone x1' matches; adv-quarry: '287/50000 FE, mined 1 of 1, done, inventory minecraft:cobblestone x2' matches; adv-pump: 'Adv Pump: 124/1024 FE, tank 9000 mB/512000 mB minecraft:water' matches; adv-pump-recipe: the ibi/rdr/imi grid with the advanced pump in result slot 200 matches; chunk-marker: NBT minY 100, size 16, maxY 100, both directions NEGATIVE matches; flexible-marker: the green post and NBT minX 410, maxX 420, minZ -5, maxZ 5, direction west match; pump-edge: '750/10000 FE, ... pump 2 cells, tank 2000 mB' matches, the pocket not identifiable at that distance; pump-no-down: '875/10000 FE, ... pump 1 cells, tank 1000 mB' matches, the water layer below the glass not identifiable beyond doubt; quarry-menu: the Quarry Plus panel with 9 slots, 2 cobblestone in the first, the inventory below matches), PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04 from the first dispatch; green run 50611950998 was created with the documented manual gh workflow run form `-f selftest_name=AF2` on the same GitHub Actions workflow, and the prior default run 50608051120 ran GitHub-hosted); single backend: no other backend tried

## Advanced Quarry frame-edge fluids (2026-12-20, version 0.2.31)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Gate (`ports/_shared/evidence/quarryplus-topup/gate-advquarry-edge.txt`): `licence-gate.py quarryplus` exit 0 (LGPL-3.0-only, ported -> dispatchable), `dispatch-gate.py quarryplus` exit 0 (OURS on main -> Update). Registry at the gate: GitHub `main` newest **0.2.15**; **PR #2838 "Update quarryplus 0.2.30" OPEN** (head `submit/quarryplus-0.2.16`, mergedAt null) carrying 0.2.16-0.2.30; **0.2.31 was unused**. Pre-slice bytes: the 0.2.30 package 125,626 B `8876879e…`; manifest 0.2.30 at the campaign pin `7ec3f5b…`. Jar re-derived from `licence-cache`: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B, 600 entries, LGPL-3.0. Class + tier unchanged: `content` / `machines`.

Upstream (read at v21.1.165 commit `42d30e43…` from `ports/_shared/upstream/quarryplus`, behaviour analysis only, no Java translated): `AdvQuarryEntity.breakBlocks` (:520-608, the per-column pass), `removeFluidAt` (:674), `removeEdgeFluid` (:678-703), `removeFluidAtXZ` (:710-720), `FluidDrain.drainSourceInto`, `MachineStorage.addFluid`.

### Gate answers (the brief's three questions)

- **The edge set of a 1-column target.** `removeEdgeFluid` sets `flagMinX = x-1 == area.minX()` (and the other three, :680-683) on the machine's **frame** box and scans `(minX,z)`, `(maxX,z)`, `(x,minZ)`, `(x,maxZ)` plus the four corners when both flags meet (:684-703). A 1-column target sits on all four edges, so the scan is the eight XZ cells around it - (499,0) (501,0) (500,-1) (500,1) (499,-1) (499,1) (501,-1) (501,1) at the AF2 site's frame 499..501 x -1..1. No cell can repeat: a corner is added only when `z-1 == minZ`, so its z differs from the side cell's.
- **The y bound.** `removeFluidAtXZ` loops `y = getBlockPos().getY() - 1; y > digMinY.getMinY(world); y--` (:712) - strictly greater, so the **floor layer is excluded**. The column pass (`breakBlocks` :545, :647) uses `y >= digMinY`, so the port keeps both: the column plan `while y >= floor`, the edge sweep `while y > floor`.
- **The damming write.** `host.block_state_id("quarryplus:frame[damming=true]")` is already called from a `ServerHost` block-entity tick by the pump path (`src/lib.rs:1617`), and `data/quarryplus/horizon/block/frame.json` declares the `damming` boolean. The advanced-quarry tick holds the same `&mut dyn ServerHost`, so the call is reused unchanged.

### What changed

- `runtime`: new `adv_edge_cells(frame, target)` (the edge XZ cells of a target, in upstream's order), `adv_column_charge` now takes the edge fluid count as well (every fluid cell costs `ADV_FLUID_COST`, wherever it is), one new unit test and the charge test extended - **129 total**.
- `src/lib.rs`, `adv_machine_tick`: after the search charge, the target's edge columns are swept from the machine's Y-1 down to strictly above the floor; every fluid cell found adds one fluid cell to the all-or-nothing column charge and, on the broke path, is drained with the damming frame state.
- `tools/e2e.sh`: new **Phase AF3** at the AF site (see the assertion below) with the named inversion `SELFTEST=AF3` / `SELFTEST_AF3=1` and a new screenshot; header and PASS summary updated.
- README (packed), `horizon-mod.toml`, `Cargo.toml`: version 0.2.31 and the edge sentence.

### Deviations recorded

- The drained edge fluid is **discarded**: upstream stores it in the machine's fluid storage (`MachineStorage.addFluid`), and this port's advanced quarry has no fluid tank or fluid capability. Same family as the 0.2.28 recorded deviation for the column's fluid cells.
- A target whose only work is edge damming counts as `mined` in the port's own counter (upstream's `breakBlocks` would report `SKIPPED` after the edge charge); the FE debit and the damming are identical.
- The per-broken-block edge check of `breakOneBlock` (`area.getEdgeForPos(target)`, :489-495) is **still not ported**; this slice ports `removeEdgeFluid`/`removeFluidAtXZ` only, and `CLEAN_UP` (`cleanUpFluid`) stays not ported.

### Evidence (0.2.31, 126,935 B, sha256 `b882b267d025eb46b1ca07c82577a442c686d76d3a2d5dae928f8fb1afe9412b`)

TDD red first hosted: run **50616333398** (`test/github-actions-quarryplus`) - `fmt EXIT:0`, `unit.log EXIT:101` with exactly the new shapes missing (`E0061` on `adv_column_charge`'s 3-argument calls, `E0425 adv_edge_cells`), the e2e job skipped by `needs: ladder`. Intermediate agent-side reds, none a product failure: **50617446946** fmt-only (the import list over 100 columns; rustfmt's diff applied verbatim) and **50617947591** compile red (`E0282` - the test's `Vec::new()` could not infer its element type; fixed with `.is_empty()`).

Green on the final bytes, hosted run **50618701697** (`test/github-actions-quarryplus`, GH backend, `ROUTE_DECISION backend=github kind=full run=50618701697 runner_label=ubuntu-24.04`):
- ladder: `fmt EXIT:0`, `cargo test` -> **129 passed**, `clippy EXIT:0`, 0 warnings.
- package: two builds byte-identical (`BUILD_CMP=identical`), `CHECK_EXIT=0`, `FITS_EXIT=0` (`7ec3f5b made for`); **126,935 B** `b882b267…`, deployed by `gh-slice.sh mirror` (`package-deployed.txt`).
- in-game default **PASS + EXIT:0**, Phase AF3 exact: the no-edge scene read `Adv Quarry: 332/50000 FE, mined 1 of 1, done, inventory minecraft:cobblestone x1`; the edge scene read `207/50000 FE, mined 1 of 1, done, inventory minecraft:cobblestone x1`, `499,99,0 -> frame[damming=true]: true`, and the floor-layer source read `499,98,-1 -> minecraft:water`.
- inverted `SELFTEST=1` leg (the generic X flip) **FAIL + EXIT:1**: `FAIL: the tank holds 1000 mB from the picked-up slab, expected 0 (selftest flip)`.
- the AF3 family inversion on the same bytes: run **50620934932** (`selftest_name=AF3`): default leg PASS + `EXIT:0`, inverted leg **FAIL + `EXIT:1`**: `FAIL: expected /quarryplus info to say '332/50000 FE', got 'Adv Quarry: 207/50000 FE, mined 1 of 1, done, inventory minecraft:cobblestone x1'`.

### Screens

`SHOT_GATE=PASS frames=10` on run 50618701697 and again on 50620934932. Both runs' frames were read-open against their parsed assertions (the second run's scenes are identical with a different player name): adv-quarry-edge (the readouts `0/50000 FE, mined 0 of 1, waiting` twice, `500/50000 FE` set, `207/50000 FE, mined 1 of 1, done, inventory minecraft:cobblestone x1` - matches; the damming frame cell is not identifiable at that camera angle, so that assertion is parsed only), adv-quarry-fluid (`207/50000 FE … cobblestone x1` - matches), adv-quarry (`287/50000 FE … cobblestone x2` - matches), adv-pump (`124/1024 FE, tank 9000 mB/512000 mB minecraft:water` - matches), adv-pump-recipe (the ibi/rdr/imi grid, advanced pump in result slot 200 - matches), chunk-marker (NBT minY 100, size 16, maxY 100, both directions NEGATIVE - matches), flexible-marker (green post, NBT minX 410, maxX 420, minZ -5, maxZ 5, direction west - matches), pump-edge (`750/10000 FE … pump 2 cells, tank 2000 mB` - matches; the pocket is not identifiable at that distance), pump-no-down (`875/10000 FE … pump 1 cells, tank 1000 mB` - matches; the water layer below the glass is not identifiable beyond doubt), quarry-menu (the Quarry Plus panel, 9 slots, 2 cobblestone - matches). The green run's ten hashes are in its Visual line; the inversion run's ten are in `shots-verdict-50620934932.txt`. PNGs deleted after the verdicts; `shots-manifest.txt` kept.

### Coverage

| Family | Verdict |
|---|---|
| edge fluids at a target column's frame edge (`removeEdgeFluid`/`removeFluidAtXZ`) | tested (AF3: 207 = 500 - 123 search - 45 stone - 125 edge; 499,99,0 reads frame[damming=true]) |
| the edge sweep's y bound (the floor layer excluded) | tested (AF3: 499,98,-1 stays minecraft:water; it would be 82 FE if swept) |
| the no-edge differential | tested (AF3: 332/50000 FE) |
| fail-capability of the edge debit | tested (`SELFTEST=AF3` FAIL + EXIT:1, run 50620934932) |
| the broken block's own edge check (`breakOneBlock` `getEdgeForPos`) | not ported |
| `CLEAN_UP` (`cleanUpFluid`) | not ported |
| storing the drained edge fluid in machine storage | not ported (no fluid tank; discarded) |

The 0.2.28 coverage row `CLEAN_UP / removeEdgeFluid | not ported` is now split: `removeEdgeFluid` is **tested** (AF3), `CLEAN_UP` stays not ported.

### Changelog for 0.2.31

> Advanced quarry frame-edge fluids: while a target column is planned, the frame-edge columns it touches are swept from the machine's Y-1 down to strictly above the DigMinY floor (the floor layer is excluded, as upstream's `removeFluidAtXZ`), and every fluid cell found costs the advanced quarry's 125 FE fluid charge and is dammed with `quarryplus:frame[damming=true]`. The charge is all-or-nothing with the column's, and the drained fluid is discarded (the machine has no fluid tank).

Visual: screenshots read-open 10 frame(s), sha256 854840a3bfe58b463788471eb3f469323532851133d4fa11b809ddc5c84098a1, fcbbadf0cb6e0f099dc85201340f4fc9cd1d4c59fff1fa50244ab2ca224f0974, d34d94d9d9ea2d0f5ae046aba2e8c4121c0f1bfb837a56957ebdb536bf006b86, 1280b895d6382bed53118a0c6f938d6ae62fdeb77a4de380fd12779d9d7a2431, e981b5ffdafb561f17df94f084ae7a94270574fb7cae78acad875eecca2a6803, a3e743d42dd9cb62c1e4b1954f9c801c12e4518a2496bd70145122a66406aea2, 6682cbad8589d6900c9db0ee86a24bd43fd8b6e3a7841373248de77913dedffc, 1718932a3a80268190aef682cd2fb58870c0d667b501821f7adff1851dd203ae, 6c98d54c1db5dc6c5e66e7660896f8abe515a665f454ae4a34c61ba5233557db, 186424e92f95ca10e9287b7ff3cad2d7866a532d4fcfab3a93c3bcc7b0cc76b5, verdict recorded (each frame matched its parsed values), PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04; red 50616333398, fmt-only 50617446946, compile red 50617947591, green 50618701697, AF3 inversion 50620934932 created with the documented manual gh workflow run form `-f selftest_name=AF3`); single backend: no other backend tried

## Advanced quarry bucket pickup (2026-12-20, version 0.2.32)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

Gate (`ports/_shared/evidence/quarryplus-topup/gate-advquarry-bucketpickup.txt`, written before the first edit): `licence-gate.py quarryplus` exit 0 (LGPL-3.0-only, ported -> dispatchable), `dispatch-gate.py quarryplus` exit 0 (OURS on main -> Update). Registry at the gate: GitHub `main` carries 0.2.30 (newest), **PR #3330 "Update quarryplus 0.2.31" OPEN**; **0.2.32 was unused**. Pre-slice bytes: the 0.2.31 package 126,935 B `b882b267d025eb46b1ca07c82577a442c686d76d3a2d5dae928f8fb1afe9412b`; manifest 0.2.31 at the campaign pin `7ec3f5b…`. Jar re-derived from `licence-cache`: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B, 600 entries, `FluidDrain.class` 2,681 B, `license = "GNU Lesser General Public License v3.0"`. Class + tier unchanged: `content` / `machines`.

Upstream (`AdvQuarryEntity.breakBlocks`' drain loop at v21.1.165, commit `42d30e43…`, behaviour analysis only): the loop goes through `FluidDrain.drainSourceInto` / `removeFluidAt` - a `LiquidBlock` source stores one bucket of its own fluid and takes the replacement state; a `BucketPickup` block (a waterlogged block) decides its own post-removal state, so the block **stays, un-waterlogged**, and its picked fluid goes to storage; anything else takes the replacement. The port's column drain wrote air over every fluid cell.

### Landed subset and recorded deviations

- Pure rule: `bucket_items(fluid, amount)` - the bucket item that stands for a picked fluid and how many (whole 1000 mB buckets; vanilla's water and lava).
- `src/lib.rs`, the advanced quarry's column drain fluid branch: the cell is classified with `fluid_removal(state_text, source)`; a `Bucket` is picked up with `LevelRef::pickup_fluid` inside a transaction (no player, as the pump's `remove_fluid_at` does) and its bucket is stored in the nine slots through `store_drop`; every other fluid cell keeps the air write. AF2 is the in-run differential (a plain water source: still air, no bucket, the same 207 FE).
- Deviations: the machine has no fluid tank, so a picked bucket is kept as its **item** (upstream keeps the fluid in `MachineStorage`); only vanilla's water and lava have a known bucket item, and a part of a bucket stores nothing; a plain-liquid source is still discarded to air (the 0.2.28 recorded deviation).

### Pin surfaces per part (no blocked part)

`LevelRef::pickup_fluid` (generated host :1744), `HostTransaction::transaction` (item/transaction.rs:146), `Host::item_key` (host/items.rs:22), `Host::max_stack_size` (host/items.rs:12), `ItemStack::new` (item/item_stack.rs:189). No blocked part.

### Evidence (0.2.32, 127,806 B, sha256 `f776c7f64d12632ac19340fbb444ccbb7dc65380a8f6ef0bc2cb7c8bebf146b7`, 98 entries)

TDD red first hosted: run **50627350517** (`test/github-actions-quarryplus`) - `fmt EXIT:0`, `unit.log EXIT:101` with exactly 6 × `error[E0425]: cannot find function bucket_items in this scope` at the new test's lines, while the e2e job was skipped by `needs: ladder`. (A first attempt **50626854750** had the rule already implemented and failed only on clippy `dead_code` - the rule had no production use yet; it is not the recorded red, and the red was re-cut with the test only.)

Green on the final bytes, hosted run **50628018612** (`test/github-actions-quarryplus` head `f14afc4`, GH backend; `ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04`):
- ladder: `fmt EXIT:0`, `cargo test` -> **130 passed** (129 baseline + 1 `bucket_items` test), `clippy EXIT:0`, 0 warnings.
- package: two builds byte-identical (`BUILD_CMP=identical`), `CHECK_EXIT:0`, `FITS_EXIT:0` (`7ec3f5b made for`); **127,806 B** `f776c7f6…`, deployed by `gh-slice.sh mirror` (`package-deployed.txt`, `HOSTED_MANIFEST_SHA256` equal).
- in-game default **PASS + EXIT:0**, Phase AF4 exact: before the feed `Adv Quarry: 0/50000 FE, mined 0 of 1, waiting, inventory empty`; after 500 FE `Adv Quarry: 207/50000 FE, mined 1 of 1, done, inventory minecraft:cobblestone x1, minecraft:water_bucket x1`; `slab 500,98,0 -> minecraft:oak_slab (waterlogged=false: true); inventory cobblestone 1, water buckets 1`. AF2 stays exact as the plain-liquid differential (`207/50000 FE`, drained to air storing no bucket).
- inverted `SELFTEST=1` leg (the generic X flip) **FAIL + EXIT:1**.
- AF4 family inversion, run **50630733658** (`selftest_name=AF4`, same branch head): default leg PASS + `EXIT:0`; inverted leg **FAIL + EXIT:1**: `FAIL: the picked-up bucket stored 1 water buckets, expected 0 (selftest flip)`.

### Coverage

| Family | Verdict |
|---|---|
| column waterlogged cell picked up, block kept | tested (Phase AF4: the slab stays, reading waterlogged=false) |
| the picked bucket stored in the nine slots | tested (AF4: `minecraft:water_bucket x1` beside `minecraft:cobblestone x1`) |
| 125 FE per fluid cell | tested (AF4: 207 = 500 - 123 - 45 - 125) |
| plain-liquid differential | tested (AF2: air, no bucket, the same 207) |
| lava bucket item | unit only (`bucket_items`) |
| a partial bucket or an unknown fluid | unit only (stores nothing) |
| a plain-liquid source kept as a bucket | not ported (no tank; air as before - the 0.2.28 deviation) |

The 0.2.28 coverage row `bucket pickup of column fluids | not ported (set to air)` is now **tested** (Phase AF4).

### Changelog for 0.2.32

> Advanced quarry bucket pickup: a waterlogged fluid cell of a target column is now picked up with a bucket as upstream's drain does - the block stays, un-waterlogged - and the bucket is kept in the machine's nine slots as its item (`minecraft:water_bucket` for water) instead of the cell being set to air. Plain liquid sources and frame-edge fluids keep their old behaviour.

Visual: screenshots read-open 22 frame(s), sha256 9cb3b9bb27767a30ac10acfa7461f057e1e8e73d951c0c07e16b581af702ed0e, 49206a07edd520462bf802a513b8d8e1c7e80120dfa541d5376bdf4b2589ba33, ccace59c43eadeb11eb905f06d0884a3d10c90a24721cde86835c1157be5682d, 6c529a5699db9b4d24a7128e7ee7e341e6898aee415b97eeb5b403b28090fa24, d183fd205231aaec0140070809899e6438ca33f9cc41aba8f02a4c0202a58c75, be7a7fcdaed46471b7c562b9a4a0564eb675cccd7e361ea762a6afff66f57c78, 8fc937818ad9fed79804cd9e340c86026b5c02b304f8b9a00c605b1a730e714e, 31647e6c77772df038a171edca4dc8502921ac5981f524e852113562bee0e1a7, 11ad5daacb0e61ae85b2bdf6f03fa9788e41b09622f6d5ab42fe43f691b67d91, 075f4e0a1c2bc2c325be810b9b985d6b7041780b90047329a72fb85e72053f4b, 37faad7250ed45fa35458680cf263b9874eccf457249be1488c2b27af6ff6b5d (the green run's eleven; the AF4 inversion run's eleven are in `shots-verdict-50630733658.txt`), verdict recorded (AF4: the chat readout `207/50000 FE, mined 1 of 1, done, inventory minecraft:cobblestone x1, minecraft:water_bucket x1` - matches; AF2/AF3 both `207/50000 FE … cobblestone x1` - match; AF `287/50000 FE … cobblestone x2` - matches; adv-pump `124/1024 FE, tank 9000 mB` - matches; adv-pump-recipe grid - matches; chunk-marker and flexible-marker NBT - match; pump-edge `750/10000 FE … pump 2 cells, tank 2000 mB` and pump-no-down `875/10000 FE … pump 1 cells, tank 1000 mB` - match, the pockets not identifiable at that distance; quarry-menu - matches), PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04; red 50627350517, superseded first red 50626854750, green 50628018612, AF4 inversion 50630733658 created with the documented manual gh workflow run form `-f selftest_name=AF4`); single backend: no other backend tried

## Next slice

The advanced quarry's column sweeps - the 0.2.28 coverage row "column item-entity / falling-block / XP / minecart sweeps | not ported": upstream's column pass gathers the `ItemEntity`/`ExperienceOrb`/`MinecartChest`/falling blocks in the target's box as the plain quarry does at x/z multiples of 3, and the port already has every piece for the plain quarry (`sweeps`, `stores_whole`, `entities_in`, `item_entity`, `minecart_plan`). Fits the machines tier unchanged. Assertion: summon a 3-diamond item entity inside a sweep target's five-block box at the AF site, feed FE, and read the advanced quarry's nine slots holding `minecraft:diamond x3` with the entity gone (a non-sweep target keeps it), with a `SELFTEST` flip of the stored count failing `EXIT:1`. Gate first: whether `AdvQuarryEntity` sweeps at the same x/z % 3 positions (read the exact branch) and whether a column target's box differs from a single-block target's.

## Advanced quarry column sweeps (2026-12-20, version 0.2.33)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

Gate (`ports/_shared/evidence/quarryplus-topup/gate-advquarry-sweeps.txt`): `licence-gate.py quarryplus`
exit 0 (LGPL-3.0-only, ported -> dispatchable), `dispatch-gate.py quarryplus` exit 0 (OURS on main ->
Update). Registry at the gate: GitHub `main` head `bc6f4948…` carries 0.2.30; **PR #3330 "Update
quarryplus 0.2.32" OPEN** (head `submit/quarryplus-0.2.31`, mergedAt null) with 0.2.31 + 0.2.32;
**0.2.33 was unused**. Pre-slice bytes: the 0.2.32 package 127,806 B
`f776c7f64d12632ac19340fbb444ccbb7dc65380a8f6ef0bc2cb7c8bebf146b7`; manifest 0.2.32 at the campaign
pin `7ec3f5b…`. Jar re-derived from `licence-cache`: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B,
600 entries, `license = "GNU Lesser General Public License v3.0"`. Class + tier unchanged:
`content` / `machines`.

Upstream (`AdvQuarryEntity.java` at v21.1.165, commit `42d30e43…`, read from
`ports/_shared/upstream/quarryplus`, behaviour analysis only): `breakBlocks(int x, int z)`
:498-530 opens with the box `new AABB(x - 5, digMinY.getMinY(level) - 5, z - 5, x + 5,
getBlockPos().getY() - 1, z + 5)` and runs the four sweeps in it: non-empty `ItemEntity`
(converter -> storage, kill), `FallingBlockEntity` (block item -> storage, discard),
`ExperienceOrb` when the exp module is installed (addExp, kill) and `MinecartChest` when
`shouldRemoveMinecarts()` (contents -> storage, clear, kill). `breakBlocks` is called once per
target column (:389) and `serverTick` :93-96 returns on `!hasEnoughEnergy()` first.

### Gate answers (the brief's questions)

- **The positions:** the advanced quarry sweeps at EVERY column target - there is no
  `x % 3 == 0 && z % 3 == 0` rule (that is the plain `QuarryEntity.breakBlock` :546-547). The only
  gate is `hasEnoughEnergy()` = `enabled && energy > 0` (`PowerEntity.java:67-69`).
- **The box:** it differs from a single-block target's. The advanced box is the whole column
  `[x-5, floorY-5, z-5] .. [x+5, machineY-1, z+5]`; the plain quarry's is
  `AABB(target).inflate(5)` = `[x-5, y-5, z-5] .. [x+6, y+6, z+6]`.

### Landed subset and recorded deviations

- Pure rule `adv_sweep_box(target, machine_y, floor)`: upstream's exact AABB numbers; one unit
  test with exact values at the AF site and a negative coordinate.
- `src/lib.rs`, the advanced column pass: after the search charge (upstream charges search in the
  caller before `breakBlocks`) and before the column plan, while `machine.energy > 0`, the box is
  swept for item entities, experience orbs (exp module) and chest minecarts (minecart switch).
  The item and minecart sweeps are the plain quarry's code moved into shared helpers
  (`sweep_item_entities`, `sweep_experience`, `sweep_minecarts`), so both machines run one rule.
- **Falling blocks are not swept** (recorded gap): the pin has no typed read of a falling
  block's carried block state (`spawn_falling_block` is a write; `Host::item_entity`/`minecart`
  have no falling-block sibling), so the faithful `ItemStack(i.getBlockState().getBlock())`
  conversion would need raw entity-NBT parsing with no published helper.
- Deviation: upstream's `WAITING` state returns before `breakBlocks`, so a placed-but-not-started
  quarry never sweeps; this port has no WAITING branch and sweeps whenever the buffer is
  non-empty. The in-game 0-FE leg is the same either way (energy 0).
- The nine slots are this machine's storage, so a stack that cannot be stored whole stays in the
  world (upstream's `MachineStorage` is unbounded - the 0.2.14 rule). The filter module's
  converter, the experience total and the minecart switch are read from the same saved keys as
  the plain quarry's.

### Pin surfaces per part (no blocked part)

`LevelRef::entities_in`, `Host::item_entity`, `ItemEntityRef::stack`, `EntityRef::discard`,
`ServerHost::experience_orbs` / `set_experience_orb`, `ServerHost::minecart`, `MinecartKind::Chest`,
`ENTITY_ITEMS` with `ResourceHandler`, `HostTransaction::transaction`. No blocked symbol for the
three landed families.

### Evidence (0.2.33, 128,757 B, sha256 `cc1b6a62abb979af15efc8e87f606030ec82ad11397ec7bda448c1a9ae7661bd`)

TDD red first hosted: run **50636301706** - `fmt EXIT:0`, `unit.log EXIT:101` with exactly
2 x `error[E0425]: cannot find function adv_sweep_box in this scope` at the new test's lines,
the e2e job skipped by `needs: ladder`.

Green on the final bytes, hosted run **50637581919** (`test/github-actions-quarryplus`, GH backend;
`ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04`):
- ladder: `fmt EXIT:0`, `cargo test` -> **131 passed** (130 baseline + 1 `adv_sweep_box` test),
  `clippy EXIT:0`, 0 warnings.
- package: two builds byte-identical (`BUILD_CMP=identical`), `CHECK_EXIT=0`, `FITS_EXIT=0`
  (`7ec3f5b made for`); **128,757 B** `cc1b6a62…`, deployed by `gh-slice.sh mirror`.
- in-game default **PASS + EXIT:0**, Phase AF5 exact: the 0-FE control kept the summoned
  3-diamond entity (`no-FE control: diamond entities 1, container diamonds 0`); after 500 FE the
  info read `Adv Quarry: 287/50000 FE, mined 1 of 1, done, inventory minecraft:diamond x3,
  minecraft:cobblestone x2` with `sweep target: container diamonds 3, diamond entities left 0` -
  and x=500 is NOT a multiple of 3, so the plain quarry's sweep rule would never have run here;
  the entity six blocks away in x stayed (`outside-box control: container diamonds 3,
  diamond entities left 1`); a chest minecart in the box was emptied and removed
  (`minecart sweep: container diamonds 5, chest minecart after: No entity was found`).
- inverted `SELFTEST=1` leg (the generic X flip) **FAIL + EXIT:1**.
- AF5 family inversion, run **50640366632** (`selftest_name=AF5`, same bytes): default leg
  PASS + `EXIT:0`; inverted leg **FAIL + `EXIT:1`**: `(selftest: must fail): asserting the swept
  diamonds were not stored` -> `FAIL: the advanced quarry stored 5 diamonds, expected 0
  (selftest flip)`.

### Coverage

| Family | Verdict |
|---|---|
| column item-entity sweep at every target (no x/z%3 rule) | tested (AF5: stored 3 at x=500, a non-%3 target; entity removed) |
| column box geometry (floor-5 .. machineY-1, +-5) | tested (unit `adv_sweep_box`; AF5 in-box vs six-blocks-away) |
| energy gate (`hasEnoughEnergy`) | tested (AF5: 0 FE kept the entity and stored none) |
| chest-minecart sweep in the column box | tested (AF5: 2 cart diamonds stored, cart removed) |
| filter converter on swept stacks | carried by the shared helper; the plain quarry's O3 proves the helper, no new AF5 leg |
| experience-orb sweep (exp module) | implemented (shared helper); not exercised in game for this machine |
| falling-block sweep | not ported (no typed falling-block carried-state read at the pin) |

### Changelog for 0.2.33

> Advanced quarry column sweeps: every column target now sweeps the whole column box (the
> item entities, experience orbs with the exp module and chest minecarts with the minecart
> switch) exactly as upstream's `breakBlocks` does, while the machine has FE - and at every
> target, without the plain quarry's x/z multiples-of-3 rule. Falling blocks stay unswept
> (no typed carried-state read at this pin).

Visual: screenshots read-open 12 frame(s), sha256 f90e596988f3f52c96470482002b9d9bcca112fd3d0e29fe99e45a55f0803271, f9b5422ef9f9424b92e4dff5609165ca14959550b5bd719b327080dab6b53aa4, 297efe33197cf07bce91df11d00e66735a8cf047c389723ddf477498f511e372, d86cd2767a72bc2079cd93f0b474207197d2008d9096e2b3c13f642c9d7227ac, 6e729805d7de45241e2dfba2b59d702836a25b79abf67e54e48423624cf6d984, 671c21dbc5a5d41c047470452ce67bed51ad66a1b068cce1419f8ff805cf27e6, e8281e4ef0ce5a84c3c3514003f9bc23c88062bdc747b7482b94ad0be9181cca, 35aea4d9564c6d9a3041439279ba8ee5b5bf9e58616685055f36fa4b18342710, 1baf44f997aa50e32de5887de3037aaf2066d823bdc5e6207bb46ebae03b8386, aed5f7113377a2bfa151c360f96978349f0b29259813e85a51d4626b43fd87a9, d6112154585a21c9cd8fd958d0868bcd8b98c98d6503d5e24bddfb66a49f28a7, fbb57b68077e6db3e70ba744b29869873d531ec480a0d21d919d33af4633e614, verdict recorded (every frame matched its parsed values: the sweep frame shows the cart's 2 diamonds and 'No entity was found' after it; the AF/AF2/AF3/AF4, pump, markers, menu and adv-pump readouts are exact as listed in the verdict file), PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04; red 50636301706, green 50637581919, AF5 inversion 50640366632 created with the documented manual gh workflow run form `-f selftest_name=AF5`); single backend: no other backend tried

## Next slice

The advanced quarry's falling-block sweep is the one family this slice could not land, and the
experience sweep has no in-game leg: next, read a falling block's carried state through
`ServerHost::entity_nbt` (`BlockState` -> `Name`/`Properties`, the shape Horizon's own
`falling_state_from_nbt` parses), resolve it with `Host::block_key` + `Host::block_item`, and
extend AF5 with a summoned `minecraft:falling_block` inside the column box (container gains the
block's item) plus an experience orb with the exp module on, read through `data get block …
expPoints`. Gate first: whether `block_key` accepts a runtime id string on the tick host and
whether a summoned experience orb's `Value` NBT is the pin's field name. Both assertions invert
with named `SELFTEST` flips, as AF5 does.

## Falling-block sweep + advanced-quarry exp leg (2026-12-20, version 0.2.34)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus-topup/gate-topup.txt`, the licence/dispatch
checks and the registry read before any edit): `licence-gate.py quarryplus` exit 0
(LGPL-3.0-only, ported -> dispatchable), `dispatch-gate.py quarryplus` exit 0 (OURS on main ->
Update). Registry at the gate: GitHub `main` head `979adc04…` carries 0.2.30; **PR #3330
"Update quarryplus 0.2.33" OPEN** (head `submit/quarryplus-0.2.31`); **0.2.34 was unused**.
Pre-slice bytes: the 0.2.33 package 128,757 B
`cc1b6a62abb979af15efc8e87f606030ec82ad11397ec7bda448c1a9ae7661bd`; manifest 0.2.33 at the
campaign pin `7ec3f5b…`. Jar re-derived from `licence-cache`: sha1 `52ab6b6e…`, sha256
`6d3f8b43…`, 739,879 B, 600 entries, `license = "GNU Lesser General Public License v3.0"`.
Class + tier unchanged: `content` / `machines`.

Upstream (`AdvQuarryEntity.breakBlocks` at v21.1.165, commit `42d30e43…`, read from
`ports/_shared/upstream/quarryplus`, behaviour analysis only): the column-box sweeps run
`ItemEntity` (converter -> storage, kill), `FallingBlockEntity`
(`itemConverter.convert(new ItemStack(i.getBlockState().getBlock())).forEach(storage::addItem);
i.discard()`), `ExperienceOrb` when the exp module is installed (`e.addExp(orb.getValue());
orb.kill()`), then `MinecartChest` when `shouldRemoveMinecarts()`.

### Landed subset and recorded deviations

- Pure rule (`runtime`): `CarriedState` (a bare block name, or a compound with the modern
  `id` and/or the legacy `Name`) and `carried_block_id` - the legacy `Name` wins when a
  compound carries both, as Horizon's own `state_from_nbt` reads it. One unit test.
- Glue (`sweep_falling_blocks`): at every column target while the machine has FE, each
  entity's saved compound is read (`EntityRef::nbt`, the `entity_nbt` backend), its
  `BlockState` parsed by the pure rule, the block resolved with `Host::block_key` +
  `Host::block_item`, the item passed through the filter module's converter, and a
  single-item stack stored when the nine slots hold it whole - then the entity is
  discarded. A block with no item (or air) stores nothing and is still discarded, as
  upstream's empty `ItemStack` is.
- Deviation: upstream's `MachineStorage` is unbounded, so it always stores and discards;
  the nine slots are bounded, so a stack that cannot be stored whole stays in the world
  (the 0.2.14 item-entity rule).
- The advanced quarry's experience-orb sweep was already implemented in 0.2.33 through the
  shared helper; this slice adds its in-game leg (Phase AF7), no code change.

### Pin surfaces per part (no blocked part)

`EntityRef::nbt` (`mod_api_generated_host.rs:1169`, the `EntitiesBackendMut::entity_nbt`
backend), `Host::block_key` (`host/keys.rs:22`), `Host::block_item`
(`host/block_states.rs:49`), `Host::max_stack_size`, `LevelRef::entities_in`,
`EntityRef::discard`. No blocked symbol.

### Evidence (0.2.34, 130,338 B, sha256 `1e98f68fbc3dfc3f96c52fb901d3a015686f60aa9cddbef31a1f896a7b4375de`, 98 entries)

TDD red first hosted: run **50647466128** - `fmt EXIT:0`, `unit.log EXIT:101` with exactly
the new test's missing symbols (5 x `E0425 carried_block_id`, 5 x `E0433 CarriedState`), the
e2e job skipped by `needs: ladder`. (The first push **50646933904** carried the rule beside
its test, so the test passed and only clippy's dead_code failed; it is not the recorded red.)

Named intermediates, none a green claim: **50649035539** fmt-only red (one long `changed |=`
line, rustfmt's diff applied verbatim); **50649874356** compile red (`E0599 no method named
entity_nbt` - the SDK route is `EntityRef::nbt`, not a `ServerHost` method); **50650465218**
clippy red (`question_mark` on the `let...else` find).

Green on the final bytes, hosted run **50651585979** (push-triggered on
`test/github-actions-quarryplus`; the dispatch route printed `ROUTE_DECISION backend=github
kind=full runner_label=ubuntu-24.04` and its admission refused on a queue-stalled circuit,
so the push run was the run):
- ladder: `fmt EXIT:0`, `cargo test` -> **132 passed** (131 baseline + 1 `carried_block_id`
  test), `clippy EXIT:0`, 0 warnings.
- package: two builds byte-identical (`BUILD_CMP=identical`,
  `BUILD1_SHA256 = BUILD2_SHA256 = 1e98f68f…`), `CHECK_EXIT=0`, `FITS_EXIT=0`
  (`7ec3f5b made for`); **130,338 B** `1e98f68f…`, deployed by `gh-slice.sh mirror`
  (`package-deployed.txt`).
- in-game default **PASS + EXIT:0**, Phase AF6 exact: `falling block before: Falling Stone
  has the following entity data: "minecraft:stone"`; at 0 FE the container held 0 stone; at
  500 FE `sweep target: container stone 1, falling block after: No entity was found`.
  Phase AF7 exact: `exp before: none`, `orb before: Experience Orb has the following entity
  data: 7s`, `exp after: 7` (the `data get block 500 100 0 expPoints` read).
- inverted `SELFTEST=1` leg (the generic X flip) **FAIL + EXIT:1**.
- family inversions on the same bytes: run **50655962191** (`selftest_name=AF6`): default
  PASS + `EXIT:0`, inverted **FAIL + `EXIT:1`**: `FAIL: the advanced quarry stored 1 stone
  from the falling block, expected 0 (selftest flip)`; run **50658800879**
  (`selftest_name=AF7`): default PASS + `EXIT:0`, inverted **FAIL + `EXIT:1`**:
  `FAIL: the advanced quarry stored 7 exp from the orb, expected 0 (selftest flip)`.

### Screens

`SHOT_GATE=PASS frames=12` on run 50651585979; all 12 frames were read-open against the
parsed assertions (adv-pump, adv-pump-recipe, adv-quarry, adv-quarry-sweep,
adv-quarry-fluid, adv-quarry-edge, adv-quarry-bucket, chunk-marker, flexible-marker,
pump-edge, pump-no-down, quarry-menu) and each matched its phase's parsed values, with the
two recorded camera-angle caveats (the pump pockets and the water layer below the glass are
not identifiable from those frames). The verdict and hashes are in
`ports/_shared/evidence/quarryplus/shots-verdict-50651585979.txt`; the hashes stay in
`shots-50651585979/shots-manifest.txt`; the PNGs were deleted after the verdict.

### Coverage

| Family | Verdict |
|---|---|
| falling-block sweep in the column box | tested (Phase AF6: 1 stone stored, the entity removed) |
| carried `BlockState` shapes (bare name / `{id}` / legacy `{Name}`) | unit-tested; AF6 reads the bare-name shape in game |
| block -> item resolution (`block_key` + `block_item`) | tested (AF6 stores `minecraft:stone`) |
| energy gate | tested (AF6: 0 FE stored nothing and kept the entity) |
| filter converter on a falling block's item | carried by the shared filter rule; no in-game leg for this family |
| experience-orb sweep for the advanced quarry | tested (Phase AF7: a 7-value orb -> `expPoints` 7) |
| bounded-storage overflow | not stored: unit-tested rule (upstream unbounded) |
| exp sweep with the module off | tested for the plain quarry (Phase N); the advanced leg runs with the module on only |

### Changelog for 0.2.34

> Falling-block sweep for the advanced quarry: a falling block inside the column box is read
> through its carried `BlockState`, resolved to its block item, passed through the filter
> converter and stored when the slots hold it whole, then removed - the same rule as the
> item-entity sweep. The advanced quarry's experience-orb sweep is now proved in game: an
> orb worth 7 is stored as `expPoints` 7 with the exp module installed.

Visual: screenshots read-open 12 frame(s), sha256 3a5611c350d88a2fcea2349d5f740ef24ba659343db78dd9fb1bfad827dbd258, a17061cf0e4a9cc46cbcf944496f595a647ab04c8a178792bde5e21f7297a64e, 41b829551947a8e212508316b9233de08466ef67e9344afb38b45a227cc10fdc, 0b9302fe8166ab033bfb7b4a4ac1a8a88c4050d7c8fc1d48d65551d3725027e7, e02ecbe1342585e842eb15fe57690add2587cc9fd6ca08873f2729e9471a47a4, a5a40e0d509a006e882fb422b04a438037fcb69a92c04bf8a13d117b8bd7d6a6, 7aeef15b86fa81867811a4eacc56d68332ebea74a671272c0465d3448929f90b, 039aa7559459644ec47a10e3503755af092fece4e4d93b6543d3f251f1eeb103, 5bf43dd287d29e58d5f4d318db24ab017e7a58f0341fdf7a147a92d0902f6350, 424d761da8443c27685ce7df65bf04e16a6475b2c96c8ab920c542955f1ab254, ed1f1af247e99b4b5b36fc538c19ac1514802287b9dfb3a7152cb4b06b4c00d4, ffefb778d921cfac6924c514d7ecb0efcfb3707b4348cf11d2b097772479dd21, verdict recorded (each frame matched its parsed values; the two recorded camera-angle caveats above), PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04 from the dispatch route; red 50647466128 and green 50651585979 were push-triggered runs of the same GitHub Actions workflow, and the AF6/AF7 inversions 50655962191/50658800879 were created with the documented manual gh workflow run form `-f selftest_name=...`); single backend: no other backend tried

## Next slice

The advanced quarry's per-broken-block edge fluid check (upstream `AdvQuarryEntity.breakBlocks`
-> `breakOneBlock` `area.getEdgeForPos(target)` at :489-495), the one `removeEdgeFluid`
companion still not ported (the 0.2.31 row `the broken block's own edge check | not ported`).
Fits the machines tier: the edge sweep, its y bound and the damming write are landed.
Assertion: at the AF site with a sealed water source at an edge of a block being broken
inside the column (not at the target column's XZ border), after the feed `ctl block` reads
`quarryplus:frame[damming=true]` at that edge and `/quarryplus info` reads the exact FE debit
(the column charge plus one edge cell x 125), against the same scene without the source
reading the no-edge debit, with a named `SELFTEST=AF8` flip failing `EXIT:1`.

## Advanced quarry per-block edge check (2026-12-20, version 0.2.35)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Gate (`ports/_shared/evidence/quarryplus-topup/gate-advquarry-blockedge.txt`, written before the first edit): `licence-gate.py quarryplus` exit 0 (LGPL-3.0-only, ported -> dispatchable), `dispatch-gate.py quarryplus` exit 0 (OURS on main -> Update). Registry at the gate: GitHub `main` head `18258c03…` (a first read in the same gate returned `ce7f8e25…` - the shared registry moves under other agents) carries 0.2.30 as its newest quarryplus version; **PR #3330 "Update quarryplus 0.2.34" OPEN** (head `submit/quarryplus-0.2.31`, mergedAt null) carrying 0.2.31-0.2.34; **0.2.35 was unused**. Pre-slice bytes: the 0.2.34 package 130,338 B `1e98f68f…`; manifest 0.2.34 at the campaign pin `7ec3f5b…`. Jar re-derived from `licence-cache`: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B, 600 entries, `license = "GNU Lesser General Public License v3.0"`. Class + tier unchanged: `content` / `machines`.

Upstream (read at v21.1.165, commit `42d30e43…`, from `ports/_shared/upstream/quarryplus`, behaviour analysis only, no Java translated): `AdvQuarryEntity.breakOneBlock` :488-492 - after the block's break, every cell of `area.getEdgeForPos(target)` whose fluid state is not empty pays `breakBlockFluid` (125 FE) and is drained with the damming frame state; `Area.isEdge` :69-77; `Area.getEdgeForPos` :117-133 - only a block at the dig interior's boundary (`min+1`/`max-1` on X or Z) has any, the eight XZ neighbours are filtered to the frame's edge, and there is **no Y bound** (each cell keeps the broken block's Y).

### Landed subset and recorded deviations

- Pure rule (`runtime`): `adv_block_edge_cells(frame, target)` - the dig-boundary condition, `isEdge` (corner, or one axis on the frame boundary and the other strictly inside), the eight neighbours in upstream's stream order, each cell at the block's Y. One unit test with exact values (the one-column dig reads all eight; a 3 x 3 dig's west-boundary block reads three, its centre none, its corner five).
- Glue (`adv_machine_tick`): the column edge sweep now runs before the column plan; while planning, every block that will be broken (`adv_break_cost` = Some) also reads its edge cells, and each non-empty fluid cell is charged one fluid cell and drained on the broke path with the same damming frame write. A cell the column sweep already charged is skipped - upstream drains the column sweep before the blocks break.
- Deviations (all inherited, recorded): the drained edge fluid is **discarded** (the machine has no fluid tank - the 0.2.31 deviation); the total charge is all-or-nothing with the column's (the 0.2.28 deviation); the per-block check follows upstream's broken-block set (an unbreakable block returns `SKIPPED` before the edge check upstream).

### Pin surfaces per part (no blocked part)

`LevelRef::fluid_state`, `Host::block_state_id`, `LevelRef::block`, `LevelRef::block_state`, `Host::block_states().destroy_speed`, and the existing `remove_fluid_at` drain. Every one is already used by the port at this pin; no new symbol.

### Evidence (0.2.35, 131,329 B, sha256 `177709646d35cd391be8d97c32a55927889c91b1faf97a8fb57e7f2037ebc8ad`)

TDD red first hosted: run **50666148658** (`test/github-actions-quarryplus`) - `fmt EXIT:0`, `unit.log EXIT:101` with exactly 4 x `error[E0425]: cannot find function adv_block_edge_cells in this scope` at the new test's lines, the e2e job skipped by `needs: ladder`.

Named intermediate, not a green claim: **50666909791** fmt-only red (the `use runtime::{…}` import packing; the rustfmt diff was applied verbatim).

Green on the final bytes, hosted run **50668713893** (push-triggered on `test/github-actions-quarryplus` head `eef1ee8`; the dispatch route printed `ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04` but its admission refused with `reason=queue-backlog (running 18/20 queued 26 >= 20)`, so the prepare push's run was the run):
- ladder: `fmt EXIT:0`, `cargo test` -> **133 passed** (132 baseline + 1 `adv_block_edge_cells` test), `clippy EXIT:0`, 0 warnings.
- package: two builds byte-identical (`BUILD_CMP=identical`, `BUILD1_SHA256 = BUILD2_SHA256 = 177709646d…`), `CHECK_EXIT=0`, `FITS_EXIT=0` (`7ec3f5b made for`); **131,329 B** `177709646d…`, deployed by `gh-slice.sh mirror` (`package-deployed.txt`).
- in-game default **PASS + EXIT:0**, Phase AF8 exact: without the source `Adv Quarry: 488/50000 FE, mined 9 of 9, done, inventory minecraft:cobblestone x9`; with it `Adv Quarry: 363/50000 FE, mined 9 of 9, done, inventory minecraft:cobblestone x9` and `500,98,-2 -> frame[damming=true]: true` (363 = 1107 search + 405 breaks + 125 edge).
- inverted `SELFTEST=1` leg (the generic X flip) **FAIL + EXIT:1**.
- AF8 family inversion on the same bytes: run **50674582864** (`selftest_name=AF8`): default leg PASS + `EXIT:0`, inverted leg **FAIL + `EXIT:1`**: `FAIL: expected /quarryplus info to say '488/50000 FE', got 'Adv Quarry: 363/50000 FE, mined 9 of 9, done, inventory minecraft:cobblestone x9'`.

### Screens

`SHOT_GATE=PASS frames=13` on run 50668713893 and again on 50674582864 (whose 13 frames are byte-identical to the read-open set - the sha256 list matches; only the manifest header names the run). All 13 frames were read-open against their parsed values (adv-quarry-blockedge: `363/50000 FE, mined 9 of 9, done, … x9` and the QP_BLOCK_IS chat - matches; the frame cell is not identifiable from that camera, so the damming is parsed only; adv-quarry `287 … x2`, adv-quarry-fluid `207 … x1`, adv-quarry-edge `207 … x1`, adv-quarry-bucket `207 … cobblestone x1, water_bucket x1`, adv-quarry-sweep (cart `[{count:2, Slot:0b, id:"minecraft:diamond"}]`, then "No entity was found"), adv-pump `124/1024 FE, tank 9000 mB`, adv-pump-recipe (the ibi/rdr/imi grid), chunk-marker (minY 100, size 16, maxY 100, both directions NEGATIVE), flexible-marker (minX 410, maxX 420, minZ -5, maxZ 5, direction west), pump-edge `750/10000 FE … pump 2 cells, tank 2000 mB`, pump-no-down `875/10000 FE … pump 1 cells, tank 1000 mB`, quarry-menu (the Quarry Plus panel, 9 slots, 2 cobblestone) - each matches; the two camera-angle caveats are the pump pocket/water layer, as before). Verdict file `ports/_shared/evidence/quarryplus/shots-verdict-50668713893.txt`; hashes in `shots-50668713893/shots-manifest.txt`; PNGs deleted.

### Coverage

| Family | Verdict |
|---|---|
| the broken block's own edge check (`breakOneBlock` `getEdgeForPos`) | tested (Phase AF8: 363 = 1512 column + 125 edge; 488 without the source) |
| the edge cell's damming write | tested (AF8: 500,98,-2 reads quarryplus:frame[damming=true]) |
| no Y bound (the floor layer is read) | tested (AF8's source sits at y=98 = the floor) |
| a cell both the column sweep and the block check read is charged once | tested by AF3 (still exactly 207 for a cell both read) |
| storing the drained edge fluid | not ported (no tank; discarded - the 0.2.31 deviation) |
| `CLEAN_UP` (`cleanUpFluid`) | not ported |

The 0.2.31 row `the broken block's own edge check | not ported` is now **tested** (Phase AF8).

### Changelog for 0.2.35

> Advanced quarry per-block edge check: when a block inside a target column is broken, the frame-edge fluid cells beside it at its own Y are now charged 125 FE each and dammed with quarryplus:frame[damming=true], as upstream's breakOneBlock does - including cells the column sweep never reads (diagonal edges, and the floor layer). A cell the column sweep already charged is charged once. The drained fluid is discarded (the machine has no fluid tank).

Visual: screenshots read-open 13 frame(s), sha256 f9f74c8c3f10c8f3c46de7c1080bc620f5d997e1843cff09bee80511b2d47a54, 9f238515240e9448ccc92503cd7778278d520882f0734cf1de03f7694b6b4279, 11fa9e09d958756ffa5e1f2a5dc9473a20242237559c0c7c80e570f6337b7e0b, 7a035ddd73ccd09e08bd874f7a5a0b1d92a9c3bcabbb746b58abf770d217ea34, 60bc4fa45805663333aa6a1c66dd5f91277297c853b1f6ac060edbf3dee0fefb, 7e76ede305d1ff7c3784242863b5eb67384d4a820f8418c71e72b39832341212, e7273dfd619428eceeb2c5345c48e89947f26170608a6e2dc50d46aa0bdf7cd9, f9b2aa5643b809233f9511e94cb5ed631248bfd183b808a2a358753a5e99caf1, 101aff808c8d7dd3dd2393fc41ef34c1a65588e94001ed31b8473719946004db, d52ae7598bbe3a821fba254692b2eb5c452271094861303f1c6bd51b0d330735, e62320e58c2f51b7d2849fec1df97b6eb3065aeaed66a8e962d9c6ced27b6741, f820bceb6995f743008ee68b36416d81a138f8b381fb79b5f24c64798cef49f9, d55d64f7519f0a124e94e1a76471e990d16264ad33e3433d57fa5776c10ad2dd, verdict recorded (each frame matched its parsed values), PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04; red 50666148658, fmt-only 50666909791, green 50668713893 push-triggered after the dispatch admission refused with queue-backlog, AF8 inversion 50674582864 created with the documented manual gh workflow run form `-f selftest_name=AF8`); single backend: no other backend tried

## Next slice

`CLEAN_UP` (`AdvQuarryEntity.cleanUp` :406-440 -> `cleanUpFluid` :642-672, called per target column at :424): once the target iterator is exhausted the machine re-walks the area and removes, from its Y-1 down to the DigMinY floor inclusive, the soft block, stone, cobblestone and any non-source fluid left in a column (32 successful columns per tick), finishing when the walk ends. Fits the machines tier: the state machine, the area iterator and the soft-block id are landed. Assertion: place a flowing (non-source) water cell and a `quarryplus:soft_block` in a column of a finished small area, feed FE, and read both cells air with `ctl block` plus `/quarryplus info` `done` while a source in the same layer is charged its 125 FE as before, with a named `SELFTEST` flip of the removed count failing `EXIT:1`.

## CLEAN_UP pass (2026-12-21, version 0.2.36)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Gate (`ports/_shared/evidence/quarryplus-topup/gate-cleanup.txt`, written before the first edit): `licence-gate.py quarryplus` exit 0 (LGPL-3.0-only, ported -> dispatchable), `dispatch-gate.py quarryplus` exit 0 (OURS on main -> Update). Registry at the gate: GitHub `main` head `8c644595…` carries 0.2.30 as its newest quarryplus version; **PR #3330 "Update quarryplus 0.2.35" OPEN** (head `submit/quarryplus-0.2.31`, mergedAt null) carrying 0.2.31-0.2.35; **0.2.36 was unused**. Pre-slice bytes: the 0.2.35 package 131,329 B `177709646d…`; manifest 0.2.35 at the campaign pin `7ec3f5b…`. Jar re-derived from `ports/_shared/licence-cache`: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B, 600 entries, `license = "GNU Lesser General Public License v3.0"`. Class + tier unchanged: `content` / `machines`.

Upstream (read at v21.1.165, commit `42d30e43…`, from `ports/_shared/upstream/quarryplus`, behaviour analysis only, no Java translated): `AdvQuarryEntity.cleanUp` :406-437 - when the target iterator is exhausted the dig sets `CLEAN_UP` (:392-398) and the walk re-walks the area (`createTargetIterator` :276-296 gives it the same `North`/`ChunkByChunk` order), calling `cleanUpFluid(x, z)` per column while `count < 32` successful columns remain (:419-436); the end of the walk sets `FINISHED`. `cleanUpFluid` :642-664 - for y from the block's Y-1 down to `digMinY.getMinY(level)` inclusive, a cell holding the soft block, `Blocks.STONE`, `Blocks.COBBLESTONE` or a non-empty **non-source** fluid (and not already air, `stateAfterBreak == state`) is set to air with `UPDATE_ALL`; the column answers SUCCESS when anything was removed. Each column is a success or not; the walk pays no FE.

### Landed subset and recorded deviations

- Pure rules (`runtime`): `clean_cell(block, fluid_non_source, soft_block)` (the clean list, air excluded, source fluids kept) and `clean_columns(footprint, cursor, column)` -> `CleanStep { next, removed, done }` (the 32-successful-column budget, the resume cursor, the unreadable-column stop). Two unit tests with exact values (the list; a 100-column walk where only even columns succeed stops at column 62 after 32, a 9-column clean area ends done in one tick, a Stop resumes at the same column, an empty area is done at once).
- `adv_advance` no longer finishes the machine at the last column: upstream enters `CLEAN_UP` first (the two existing tests updated to assert the flag stays unset).
- Glue (`adv_machine_tick`): the saved `cleanCursor` (-1 while digging, 0.. while cleaning; a dig reset by `/quarryplus area` or a link forgets it) drives the walk after the dig loop; each column reads Y-1..floor and writes air for a clean cell; `cleaned` accumulates the removed columns; `FINISHED` only when the walk ends. The walk is its own budget, not the dig's 64-target `Examined`.
- Readout extension: `/quarryplus info` appends `cleaned N` (upstream has no such line; it is the harness-visible removed count, and the AF9 SELFTEST flips it).
- Recorded deviations: the walk re-reads the same `North`/`ChunkByChunk` order as the dig (upstream's iterator does the same); a column whose chunk is not loaded stops the walk for that tick (upstream's iterator would read the world anyway - this port waits, as the dig does); the soft block is the port's `quarryplus:soft_block` id.

### Pin surfaces per part (no blocked part)

`LevelRef::block`, `LevelRef::fluid_state`, `LevelRef::is_loaded`, `Host::block_state_id`, `LevelRef::set_block` with `BlockUpdateFlags::NEIGHBORS | CLIENTS`. Every one is already used by the port at this pin; no new symbol.

### Evidence (0.2.36, 133,981 B, sha256 `f62d40bbc1d329cc66a391ea1998a6fa2bde3049c0580c91d252ba5b620cf130`, two builds byte-identical)

TDD red first hosted: run **50684628492** (`test/github-actions-quarryplus`) - `fmt EXIT:0`, `unit.log EXIT:101` with 33 errors, all on the new tests' symbols (`E0422 CleanStep` x5, `E0425 clean_cell` x8, `E0425 clean_columns` x5, `E0433 CleanAction` x8, `E0433 CleanColumn` x7), the e2e job skipped by `needs: ladder`.

Named intermediate, not a green claim: **50683109417** fmt-only red (the assert formatting; the rustfmt diff was applied verbatim).

Named e2e reds on the way, not green claims: **50686525330** (the hand-set flowing cell decayed before the read), **50698653705** (the read raced the clean-up), **50709668063** (`cleaned 1`: the side-flowing cell was not a stable non-source at the walk). Root cause of the flakiness: a flowing cell's lifetime is a fluid-tick race, so the evidence was moved to the machine's own `cleaned` count, which is 2 only if both cells were there.

Green on the final bytes, hosted run **50712382601** (push-triggered on `test/github-actions-quarryplus`; the dispatch route printed `ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04` but its admission refused with `reason=queue-backlog`, so the prepare push's run was the run):
- ladder: `fmt EXIT:0`, `cargo test` -> **135 passed** (133 baseline + 2 new clean-up tests), `clippy EXIT:0`, 0 warnings.
- package: two builds byte-identical (`BUILD_CMP=identical`, `BUILD1_SHA256 = BUILD2_SHA256 = f62d40bb…`), `CHECK_EXIT=0`, `FITS_EXIT=0` (`7ec3f5b made for`); **133,981 B** `f62d40bb…`, deployed by `gh-slice.sh mirror` (`package-deployed.txt`).
- in-game default **PASS + EXIT:0**, AF9 exact: `Adv Quarry: 0/50000 FE, mined 9 of 9, done, inventory minecraft:cobblestone x8, cleaned 2`, the soft block and the falling fluid cell air, the source at 541,99,-1 still `minecraft:water`, the last column's source drained.
- inverted `SELFTEST=1` leg (the generic X flip) **FAIL + EXIT:1**.
- AF9 family inversion on the same bytes: run **50714845588** (`selftest_name=AF9`): default leg PASS + `EXIT:0`, inverted leg **FAIL + `EXIT:1`**: `FAIL: the clean-up removed 2 cells, expected 0 (selftest flip)`.

### Screens

`SHOT_GATE=PASS frames=14` on run 50712382601 and on the AF9 inversion 50714845588. All 14 frames of each run were read-open against their parsed values (adv-quarry-cleanup `0/50000 FE, mined 9 of 9, done, … x8, cleaned 2` - matches; adv-quarry `287 … x2`, adv-quarry-blockedge `363 … x9` + QP_BLOCK_IS, adv-quarry-bucket `207 … cobblestone x1, water_bucket x1`, adv-quarry-edge `207 … x1`, adv-quarry-fluid `207 … x1`, adv-quarry-sweep (cart `[{count:2, Slot:0b, id:"minecraft:diamond"}]`, then "No entity was found"), adv-pump `124/1024 FE, tank 9000 mB`, adv-pump-recipe (the ibi/rdr/imi grid), chunk-marker (both directions NEGATIVE), flexible-marker (west, 410..420), pump-edge `750 … pump 2 cells, tank 2000 mB`, pump-no-down `875 … pump 1 cells, tank 1000 mB`, quarry-menu (the Quarry Plus panel, 9 slots, 2 cobblestone) - each matches). Verdict file `ports/_shared/evidence/quarryplus/shots-verdict-50712382601.txt`; manifests `shots-50712382601/shots-manifest.txt`, `shots-50714845588/shots-manifest.txt`; PNGs deleted.

### Coverage

| Family | Verdict |
|---|---|
| the clean-up walk (`cleanUp` -> `cleanUpFluid`) | tested (Phase AF9: cleaned 2, both cells air, readout done) |
| the clean list (soft block, stone, cobblestone, non-source fluid) | tested (unit tests; AF9 removes the soft block and a falling fluid cell) |
| a source fluid is kept | tested (AF9: 541,99,-1 stays minecraft:water) |
| the 32-successful-column cap | unit-tested only (the 9-column AF area is under it) |
| the unreadable-column stop | unit-tested only (no unloaded chunk in the AF area) |
| storing what the walk removes | nothing is stored (upstream writes air only) |

The 0.2.35 row `CLEAN_UP (cleanUpFluid) | not ported` is now **tested** (Phase AF9).

### Changelog for 0.2.36

> Advanced quarry clean-up: after its last column the machine re-walks the area and replaces with air the soft block, stone, cobblestone and any non-source fluid left in a column from the block's Y-1 down to the DigMinY floor, 32 successful columns per tick and free of FE, keeping source fluids; it reads done only when the walk ends. /quarryplus info now reports the removed-cell count (cleaned N).

Visual: screenshots read-open 14 frame(s) (+14 on the inversion run), sha256 a6fa0f0845f1ba792846d7abcba66a4c0ce48bd75c1be8b0be72ecdf285082fd, 3c2d235a6194b5561e682dd081c589d69ed0d1514a8191c8e2c1c47aa698cc8b, 8aaee4d0e10c0643e371de5f619204a43dce92dd0b54cc0ad29e1cd019fec9e9, f10c2ff1b08795d633cce607528a5d2bc975127f0f9fb65c58ef0ae673212695, b032fdf6e0c0b976abf91b7bc1808b95d8c85c6531e45687c68b504e18cec29b, b97585c68f0571093e7275fa22b9fe3805581b66e05a4b080f1d7a9fd2b4198e, 6bbb0e84bfb48e7be2519195a919d8325be5387a5bdb5f4f14954b15e6a70945, verdict recorded (each frame matched its parsed values), PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04; fmt-only 50683109417, red 50684628492, e2e reds 50686525330 50698653705 50709668063, green 50712382601 push-triggered after the dispatch admission refused with queue-backlog, AF9 inversion 50714845588 created with the documented manual gh workflow run form `-f selftest_name=AF9`); single backend: no other backend tried

## Next slice

Advanced quarry fluid storage (`AdvQuarryEntity` drains a fluid into `storage` - `removeFluidAt` stores the source's bucket; this port discards the column and edge fluid because the advanced quarry has no tank, the recorded 0.2.31/0.2.36 deviation): give the advanced quarry a bounded fluid tank (the pump's `Tank` and push machinery already exist), store what its column, edge and clean-up drains remove, and show it in `/quarryplus info`. Fits the machines tier unchanged. Exact `ctl` assertion: at the AF3 scene (one sealed water source at a frame edge, 500 FE), the drained source's 1000 mB reads in the info line (`tank 1000 mB minecraft:water`) beside the unchanged 207 FE debit, a waterlogged slab's bucket lands there instead of the nine slots, and a named `SELFTEST` flip of the tank amount fails `EXIT:1`.

## Advanced quarry fluid storage (2026-12-21, version 0.2.37)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

Gate first: `python3 var/autopilot/licence-gate.py quarryplus` exit 0 (LGPL-3.0-only, ported -> dispatchable), `python3 var/autopilot/dispatch-gate.py quarryplus` exit 0 (OURS on main -> Update). Registry at the gate: GitHub `main` head `8c644595…` carries 0.2.30 as its newest quarryplus version; **PR #3330 "Update quarryplus 0.2.35" OPEN** (head `submit/quarryplus-0.2.31`, mergedAt null) carrying 0.2.31-0.2.35; the delivered 0.2.36 package is on neither, so **0.2.37 was unused**. Pre-slice bytes: the 0.2.36 package 133,981 B `f62d40bbc1d329cc66a391ea1998a6fa2bde3049c0580c91d252ba5b620cf130`; manifest 0.2.36 at the campaign pin `7ec3f5b…`. Jar re-derived from `licence-cache`: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B, 600 entries, `license = "GNU Lesser General Public License v3.0"`. Class + tier unchanged: `content` / `machines`.

Upstream (read at v21.1.165, commit `42d30e43…`, from `ports/_shared/upstream/quarryplus`, behaviour analysis only, no Java translated): `AdvQuarryEntity.breakBlocks`' drain loop, `removeEdgeFluid`, `removeFluidAtXZ`, `breakOneBlock`, `cleanUpFluid`, and `FluidDrain.drainSourceInto` - a LiquidBlock source stores one bucket of its own fluid in the machine's `MachineStorage` and takes the replacement; a BucketPickup decides its own post-removal state and its picked fluid goes to storage; anything else takes the replacement; `cleanUpFluid` writes air only.

### Landed subset and recorded deviations

- The advanced quarry now declares one bounded fluid tank (`r.block_fluids`, 16,000 mB - the plain quarry pump's tank) saved as the engine's `fluids` list in its block entity. Every drain of its column, its frame-edge sweep and its per-block edge check goes through the pump's `remove_fluid_at` storing into that tank: a liquid source stores its bucket, a waterlogged block is picked up (the block stays, un-waterlogged) and its bucket fills the tank, anything else takes the replacement. The per-tick push ticker (`MachineStorage.passFluids`, already registered on this machine) offers the tank to neighbouring fluid handlers.
- `/quarryplus info` appends `tank {N} mB {fluid}` (or `tank empty`) for the advanced quarry; the pure `tank_summary` is shared with the plain quarry's pump readout.
- The nine slots no longer receive picked buckets - the tank is the storage (upstream `MachineStorage`), so `bucket_items` and its test were removed; the `FluidDrain` pickup is the only route.
- Deviations: the tank is bounded where upstream's storage is unbounded, and holds one fluid (a second is refused) - the 0.2.9 pump deviations; a bucket that cannot fit is partly stored and the rest lost (0.2.23's rule); the clean-up pass still writes air with no storage, as upstream's `cleanUpFluid` does (it is not a `removeFluidAt` drain, and a non-source fluid carries no bucket).

### Evidence (0.2.37, 133,939 B, sha256 `5fef57305dbe9121757c92004c3879592bc5a2a3899293a39b2977c2d98a4b3f`, hosted package)

TDD red first hosted: run **50724569477** - `fmt EXIT:0`, `unit.log EXIT:101` with exactly the new tests' missing symbols (3 x `E0425 tank_summary`, 2 x `E0061 adv_info_line`), the e2e job skipped by `needs: ladder`. (Run 50721929089 before it was a fmt-only red and is not the recorded red.)

Green on the final bytes, hosted run **50732700908** (`test/github-actions-quarryplus` head `f12830f`, push-triggered; the dispatch route printed `ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04` but its admission refused on a queue-stalled circuit, so the prepare push's run was the run):
- ladder: `fmt EXIT:0`, `cargo test` -> **136 passed** (135 baseline - the removed `bucket_items` test - plus 1 `tank_summary` runtime test and 1 adv-info glue test), `clippy EXIT:0`, 0 warnings.
- package: two builds byte-identical (`BUILD_CMP=identical`, `BUILD1_SHA256 = BUILD2_SHA256 = 5fef5730…`), `CHECK_EXIT=0`, `FITS_EXIT=0` (`7ec3f5b made for`); **133,939 B** `5fef5730…`, deployed by `gh-slice.sh mirror` (`package-deployed.txt`, `HOSTED_MANIFEST_SHA256` equal); `verify-sdk-package.py quarryplus` **1/1**.
- in-game default **PASS + EXIT:0**, the tank assertions exact: AF2 `Adv Quarry: 207/50000 FE, mined 1 of 1, done, inventory minecraft:cobblestone x1, cleaned 0, tank 1000 mB minecraft:water`; AF3 scene 0 `Adv Quarry: 332/50000 FE, mined 1 of 1, done, inventory minecraft:cobblestone x1, cleaned 0, tank empty` and scene 1 `Adv Quarry: 207/50000 FE, mined 1 of 1, done, inventory minecraft:cobblestone x1, cleaned 0, tank 1000 mB minecraft:water`, with `499,99,0 -> frame[damming=true]: true; floor layer 499,98,-1 -> minecraft:water; tank 1000 mB`; AF4 `Adv Quarry: 207/50000 FE, mined 1 of 1, done, inventory minecraft:cobblestone x1, cleaned 0, tank 1000 mB minecraft:water`, `slab 500,98,0 -> minecraft:oak_slab (waterlogged=false: true); inventory cobblestone 1, water buckets 0, tank 1000 mB`.
- inverted `SELFTEST=1` leg (the generic X flip) **FAIL + EXIT:1**.
- the AF3 tank inversion, run **50742864906** (`gh workflow run test-pipeline.yml -f selftest_name=AF3TANK`): default leg PASS + `EXIT:0`; inverted leg `(selftest: must fail): asserting the advanced quarry's tank is empty` -> `FAIL: the advanced quarry tank holds 1000 mB, expected 0 (selftest flip)` -> **`EXIT:1`**.

### Screens

`SHOT_GATE=PASS frames=14` on 50732700908 and again on 50742864906; all 28 frames were read-open against their parsed values (adv-quarry, adv-quarry-fluid, adv-quarry-edge, adv-quarry-bucket, adv-quarry-sweep, adv-quarry-blockedge, adv-quarry-cleanup, adv-pump, adv-pump-recipe, chunk-marker, flexible-marker, pump-edge, pump-no-down, quarry-menu; each matched, with the recorded camera-angle caveats for the two pump pockets and the water layer below the glass). Verdicts `ports/_shared/evidence/quarryplus/shots-verdict-50732700908.txt` and `-50742864906.txt`; manifests `shots-<runid>/shots-manifest.txt`; PNGs deleted.

### Coverage

| Family | Verdict |
|---|---|
| advanced quarry tank declared and saved | tested (AF2/AF3/AF4 read `tank …` back from the block entity) |
| drained liquid source stored | tested (AF2 1000 mB and AF3 edge 1000 mB asserted; AF8/AF9 info lines show the same 1000 mB) |
| waterlogged bucket pickup stored in the tank, not the slots | tested (AF4: tank 1000 mB, water buckets 0) |
| no-fluid differential | tested (AF3 scene 0: `332/50000 FE … tank empty`) |
| per-tick push from this machine to a neighbour | carried by the shared push ticker; not asserted from the advanced quarry in game (next slice) |
| tank bounded / one fluid | unit (`fill_tank`/`drain_tank` tests) |
| second fluid refused | unit only |
| clean-up stores nothing | recorded (AF9: the tank stays 1000 mB from the last column's source; upstream writes air) |

### Changelog for 0.2.37

> Advanced quarry fluid storage: the advanced quarry now keeps what its column, frame-edge and block-edge drains remove in a bounded 16-bucket tank (a liquid source's bucket, a waterlogged block's picked-up bucket), pushes it to neighbours like the plain quarry, and reports it in /quarryplus info (`tank N mB <fluid>`). Picked buckets no longer occupy the nine item slots; the clean-up pass still writes air only, as upstream.

Visual: screenshots read-open 14 frame(s), sha256 d6dcdc6a585149dfd6dd0efab824ecbb4fa5f1cd14ed91ff8c29e919dc8e65e8, 69969deb7c6e5cc321726a8501c0caf411b0c540da3f1fbd5baf92f654f1136e, dd8d941d2de7cca54328e5e4e80c5d9676e56f33830b35d61992091e48a90b97, 2044677fb295b71877dbb34dc98c6a85355a0a073ddf2fd46ce2fc9e41266ee9, 953578aefa8e7fe7b3fbcf2e976e3da4f24e0d9967c22e7e5fad4e7780bad1b8, 733f7796aa924648157cbb719373b2b026ce5c69ef400647c9d4f5d90aa3780f, 203addd9451f57bf8970ad0ea57864091224b32784f89e4a566fd161d4c86abd, 9bb3f2c1a33ac101e15986a80177439f92d01ab54ca4aa92f63d5f91675f0995, 56b8e6d86ac12495100555627f89393c731637cafa06e46ee46680b202728030, fe4474e96d9f17b8194355e26ea3633f8440a491363f5017670078b81a73bbdd, 3436aab882f65e45801178a43a47687ca8214e60b421f7b9bdbbe08772eb2eb8, 55ddec1ab5996eb54141edcab69da671779249b31b0f9265947c3eab7ada89b6, ff238a7212c6d6ef42c9d0a227e83e666f0458a3e75d93ee7425f709e1103d16, 5a977b86ea8c45a8e22962c729090953a879772ce5ffa02fa1ab3fe0675c1acd, verdict recorded (each frame matched its parsed values), PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04; red 50724569477, green 50732700908 and the AF3TANK inversion 50742864906, all the same GitHub Actions workflow on AdLf0208/quarryplus); single backend: no other backend tried

## Next slice

Advanced quarry tank push-out in game - the one half of this slice's machinery proved only by the shared code: `adv_tick` runs `push_fluids` but no phase places a fluid handler beside the advanced quarry. Assertion: at the AF3 scene, a cauldron above the advanced quarry reads `minecraft:water_cauldron` after the edge source is drained and the tank reads `tank empty` (pushed 1000 mB), a full cauldron keeps the tank at `1000 mB`, a cauldron away from the machine stays `minecraft:cauldron`, and a named `SELFTEST` flip of the pushed amount fails `EXIT:1`. Fits the machines tier: the tank, the push ticker and the cauldron leg (Phase W) are landed.

## Advanced quarry tank push-out in game (2026-12-21, coverage-only - version 0.2.37 unchanged)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus-topup/gate-pushout.txt`, written before the first edit of the slice). Class + tier unchanged: `content` / `machines`. Pin Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19`. `licence-gate.py quarryplus` exit 0 (LGPL-3.0-only, ported -> dispatchable), `dispatch-gate.py quarryplus` exit 0 (OURS on main -> Update). Registry at the gate: GitHub `main` head `71d0f82a…` carries 0.2.30 as its newest quarryplus version; **PR #3330 "Update quarryplus 0.2.36" OPEN** (head `submit/quarryplus-0.2.31`, mergedAt null); the delivered 0.2.37 is on neither, and this slice plans no bump. Delivered package at the gate: 133,939 B `5fef5730…`, manifest 0.2.37 at `7ec3f5b…`. Jar re-derived from `licence-cache`: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B, 600 entries, `license = "GNU Lesser General Public License v3.0"`.

Upstream (read at v21.1.165, commit `42d30e43…`, from `ports/_shared/upstream/quarryplus`, behaviour analysis only, no Java translated): `MachineStorage`'s fluid push ticker (`pushFluidTicker`/`passFluids`) offers the machine's stored fluid to each of the six neighbouring fluid handlers in upstream's face order (S, W, N, E, DOWN, UP), capped at four successful transfers. The advanced quarry registers the same push tickers as the quarry after its machine tick; the port's `push_fluids` (`src/lib.rs:1168-1220`) is that ticker, run by `adv_tick` (`src/lib.rs:1588-1595`).

### What changed

- `tools/e2e.sh`: new **Phase AF10** at the AF3 site (x=500), reusing `af3_scene 1` (the sealed frame-edge water source fills the advanced quarry's tank with 1000 mB): a cauldron above the machine reads `minecraft:water_cauldron` while the tank reads `tank empty` (`tank 1000 -> 0 mB`, pushed 1000); a fresh scene with a full cauldron (`water_cauldron[level=3]`) above keeps the tank at `1000 mB` and the cauldron unchanged; a cauldron at 503,101,0 away from the machine stays `minecraft:cauldron` (the differential). One more `ctl screenshot` (`adv-quarry-push.png`) in the same default leg.
- The named inversion `SELFTEST=AF10` (or `SELFTEST_AF10=1`) asserts the pushed amount is 0 and must fail.
- No `src/` change and no unit test: the push rule is already implemented and unit-tested (`the_push_budget_stops_after_four_transfers`, `the_push_faces_follow_upstreams_direction_order`, `the_frame_and_the_generator_are_skipped_as_push_targets`, `a_tank_drains_no_more_than_it_holds`), so a new test of it would pass immediately - not a TDD red, and an unproven red is never claimed (the Phase Z / AA / AF2 precedent). The fail-capability proof is the AF10 inversion.

### Evidence

Green on the final bytes, hosted run **50758691998** (`test/github-actions-quarryplus` head `27d670ee`, `workflow_dispatch` with `selftest_name=AF10`, GitHub-hosted `ubuntu-24.04`; the prepare push's twin run 50758663290 was cancelled by the workflow's concurrency group):

- ladder: `fmt EXIT:0`, `cargo test` -> **136 passed** (unchanged baseline - no new test), `clippy EXIT:0`, 0 warnings.
- package: two builds byte-identical (`BUILD_CMP=identical`, `BUILD1_SHA256 = BUILD2_SHA256 = 5fef5730…`), `CHECK_EXIT=0`, `FITS_EXIT=0`; **133,939 B** `5fef57305dbe9121757c92004c3879592bc5a2a3899293a39b2977c2d98a4b3f` deployed by `gh-slice.sh mirror` - the unchanged 0.2.37 bytes.
- in-game default **PASS + EXIT:0**, Phase AF10 exact: `cauldron above: minecraft:water_cauldron, tank 1000 -> 0 mB (pushed 1000)`, `adv info(500,100,0): Adv Quarry: 207/50000 FE, mined 1 of 1, done, inventory minecraft:cobblestone x1, cleaned 0, tank empty`, `full cauldron: minecraft:water_cauldron, tank kept 1000 mB`, `cauldron away: minecraft:cauldron`.
- inverted AF10 leg **FAIL + EXIT:1**: `(selftest: must fail): asserting the advanced quarry pushed no fluid` -> `FAIL: the advanced quarry pushed 1000 mB into the cauldron, expected 0 (selftest flip)`.

### Screens

`SHOT_GATE=PASS frames=15` on 50758691998. All 15 frames were read-open against their parsed values (adv-quarry, adv-quarry-fluid, adv-quarry-edge, adv-quarry-bucket, adv-quarry-sweep, adv-quarry-blockedge, adv-quarry-cleanup, adv-quarry-push (the new one: the chat shows `tank empty` after the push and `tank 1000 mB` with the full cauldron, plus the placed and away cauldron changes), adv-pump, adv-pump-recipe, chunk-marker, flexible-marker, pump-edge, pump-no-down, quarry-menu; each matched, with the recorded camera-distance caveats for the two pump pockets). Verdict `ports/_shared/evidence/quarryplus/shots-verdict-50758691998.txt`; manifest `shots-50758691998/shots-manifest.txt`; PNGs deleted.

### Coverage

| Family | Verdict |
|---|---|
| advanced quarry tank pushed into a neighbouring fluid handler | tested (AF10: cauldron above reads water_cauldron, tank 1000 -> 0, pushed 1000) |
| a full cauldron takes nothing | tested (AF10: the full cauldron keeps the tank at 1000 mB) |
| no-neighbour differential | tested (AF10: a cauldron away stays minecraft:cauldron) |
| fail-capability of the pushed amount | tested (`SELFTEST=AF10` FAIL + EXIT:1) |
| four-transfer budget of one push tick | unit only (one accepting neighbour in the scene) |
| item push ticker | tested earlier (Phase V, the plain quarry) |

The 0.2.37 row "per-tick push from this machine to a neighbour | carried by the shared push ticker; not asserted from the advanced quarry in game (next slice)" is now **tested** (Phase AF10).

### Changelog

No product change: 0.2.37 stays delivered (133,939 B `5fef5730…`). Harness only.

Visual: screenshots read-open 15 frame(s), sha256 964797e6545990203544b105c121ecbd086885eab77fd3d5d0dd0baa26fc43a4, 07fb742c1db81df242f32900ac58f88e3b5f9e49fe5e791a37d845fad946e2e6, 257dbe1ff19b5c468736dc43e6b435eb8fc816e1e72e22ccb3bbcc13605b9767, a6502e8836736d7d4c15b313adf5a8564f52da6b76147f8547e62894d21aac71, 490ec66aa7f8f91ae0b520e2caf2444277f8b47c81e523b07296222f31bb20de, 86d3e3ef09a92e357b2d89c4a6d74dfc7c1b8fb7875e0c2540a4fe785980123c, 0636367797503a093ef3bb6cb76890175971399f714328bbc190989828bd24bc, a954c8359495559e74c6ba70085a11a969d2e1122418e99b1f8492c316f62630, f25784882286a97cd56c59eb6f0ac28b730bf7d419b2ddfb5b33c918c9954ded, 586767aa30852bbcde8140129b1a8cacdb92180f553c3c3333ccbe562bc01b63, 379b276645cc6ea98ad6bccb88a9ac023ab7cd86a629e6c6b127eecdc0836084, 85b53899841c01bff635fd1a25c9246a721ff890e0ee113b6ea8298bffb4ef6f, b03001e0eccd4250ff99c65b1c138fca0b1baeefed780c1c063a1a82f9664162, 1265a2eabc6c73677eac85c588ee9ca984407ab31d58f6cad38c61c1eb3f34d9, 07421237c08760e9c987dbc648852332f30982900e33e5241a0ddab15b8dcd00, verdict recorded (each frame matched its parsed values), PNGs deleted

CI: backend=github (ROUTE_BACKEND=github kind=full runner_label=ubuntu-24.04 from `gh-slice.sh route`; the run 50758691998 was created with the documented manual `gh workflow run` form `-f selftest_name=AF10` because `gh-slice.sh dispatch` passes no selftest_name input, and the prepare push's twin 50758663290 was cancelled by the workflow concurrency group); single backend: no other backend tried

## Next slice

The advanced pump's tank push-out in game - the same unasserted half on the other machine that runs the ticker (`src/lib.rs:1966` calls `push_fluids` with `ADV_PUMP_FLUID_CAPACITY`, and the AP phases only assert the tank's contents, never a neighbour receiving them). Fits the machines tier unchanged. Exact `ctl` assertion: at the AP scene (the sealed 3 x 3 layer drained for 900 FE into a 9000 mB tank), a cauldron above the advanced pump reads `minecraft:water_cauldron` while `Adv Pump: … tank 8000 mB/512000 mB minecraft:water` drops by exactly 1000 mB, a full cauldron keeps 8000, a cauldron away stays `minecraft:cauldron`, and a named `SELFTEST` flip of the pushed amount fails `EXIT:1`.

## Advanced pump tank push-out in game (2026-12-21, coverage-only - version 0.2.37 unchanged)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus-topup/gate-advpump-pushout.txt`, written before the first edit of the slice). Class + tier unchanged: `content` / `machines`. Pin Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19`. `licence-gate.py quarryplus` exit 0 (LGPL-3.0-only, ported -> dispatchable), `dispatch-gate.py quarryplus` exit 0 (OURS on main -> Update). Registry at the gate: GitHub `main` head `71d0f82a…` carries 0.2.30 as its newest quarryplus version; **PR #3330 "Update quarryplus 0.2.36" OPEN** (head `submit/quarryplus-0.2.31`, mergedAt null); the delivered 0.2.37 is on neither, and this slice plans no bump. Delivered package at the gate: 133,939 B `5fef57305dbe9121757c92004c3879592bc5a2a3899293a39b2977c2d98a4b3f`; manifest 0.2.37 at `7ec3f5b…`. Jar re-derived from `licence-cache`: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B, 600 entries, `license = "GNU Lesser General Public License v3.0"`.

Upstream (read at v21.1.165, commit `42d30e43…`, from `ports/_shared/upstream/quarryplus`, behaviour analysis only, no Java translated): `AdvPumpBlock.java:61` registers `MachineStorage.pushFluidTicker()`; `MachineStorage.passFluids` (:229-258) offers the stored fluid to the six neighbours in direction order {SOUTH, WEST, NORTH, EAST, DOWN, UP}, skipping `cantBeStorage`, transferring with `transferFluid(level, pos, stack, direction.getOpposite(), false)` and breaking at `MAX_TRANSFER` (4); `:339-341` is the ticker entry.

### What changed

- `tools/e2e.sh`: new **Phase AP4** at the AP scene (520,100,0; the tank holds 9000 mB after AP), reusing the drained 3 x 3 layer: a cauldron at 520,101,0 (the pump's UP face) reads `minecraft:water_cauldron` while the tank drops from 9000 to 8000 mB (pushed exactly 1000) and `/quarryplus info` reads `Adv Pump: 124/1024 FE, tank 8000 mB/512000 mB minecraft:water`; a full cauldron keeps the tank at 8000 mB; a cauldron at 517,101,0 away from the machine stays `minecraft:cauldron` (the differential). One more `ctl screenshot` (`adv-pump-push.png`) in the same default leg.
- The named inversion `SELFTEST=AP4` (or `SELFTEST_AP4=1`) asserts the pushed amount is 0 and must fail.
- No `src/` change and no unit test: the push rule is already implemented and unit-tested (`the_push_budget_stops_after_four_transfers`, `the_push_faces_follow_upstreams_direction_order`, `the_frame_and_the_generator_are_skipped_as_push_targets`, `a_tank_drains_no_more_than_it_holds`), so a new test of it would pass immediately - not a TDD red, and an unproven red is never claimed (the Phase Z / AA / AF2 / AF10 precedent). The fail-capability proof is the AP4 inversion.
- Note recorded honestly: the full-cauldron `setblock 520 101 0 minecraft:water_cauldron[level=3]` answered "Could not set the block" because the cauldron already was `water_cauldron[level=3]` after the 1000 mB push (the level refuses an identical state); the read-back and the kept 8000 mB are the full-cauldron assertion.

### Evidence

Green on the final bytes, hosted run **50771627881** (`test/github-actions-quarryplus` head `52f1ccf`, `gh workflow run test-pipeline.yml -f selftest_name=AP4`, GitHub-hosted `ubuntu-24.04`; the prepare push's twin run 50771516512 was cancelled by the workflow's concurrency group):

- ladder: `fmt EXIT:0`, `cargo test` -> **136 passed** (unchanged baseline - no new test), `clippy EXIT:0`, 0 warnings.
- package: two builds byte-identical (`BUILD_CMP=identical`, `BUILD1_SHA256 = BUILD2_SHA256 = 5fef5730…`), `CHECK_EXIT=0`, `FITS_EXIT=0`; **133,939 B** `5fef57305dbe9121757c92004c3879592bc5a2a3899293a39b2977c2d98a4b3f` deployed by `gh-slice.sh mirror` - the unchanged 0.2.37 bytes.
- in-game default **PASS + EXIT:0**, Phase AP4 exact: `cauldron above: minecraft:water_cauldron, tank 9000 -> 8000 mB (pushed 1000)`, `adv pump info(520,100,0): Adv Pump: 124/1024 FE, tank 8000 mB/512000 mB minecraft:water`, `full cauldron: minecraft:water_cauldron, tank kept 8000 mB`, `cauldron away: minecraft:cauldron`.
- inverted AP4 leg **FAIL + EXIT:1**: `(selftest: must fail): asserting the advanced pump pushed no fluid` -> `FAIL: the advanced pump pushed 1000 mB into the cauldron, expected 0 (selftest flip)`.

### Screens

`SHOT_GATE=PASS frames=16` on 50771627881. All 16 frames were read-open against their parsed values (adv-pump, adv-pump-push (the new one: `tank 8000 mB` after the push, the refused identical full-cauldron setblock, `tank 8000 mB` kept, the away cauldron placed), adv-pump-recipe, adv-quarry, adv-quarry-blockedge, adv-quarry-bucket, adv-quarry-cleanup, adv-quarry-edge, adv-quarry-fluid, adv-quarry-push, adv-quarry-sweep, chunk-marker, flexible-marker, pump-edge, pump-no-down, quarry-menu; each matched, with the recorded camera-angle caveats for the pump pockets, the cauldron levels and the water layer below the glass). Verdict `ports/_shared/evidence/quarryplus/shots-verdict-50771627881.txt`; manifest `shots-50771627881/shots-manifest.txt`; PNGs deleted.

### Coverage

| Family | Verdict |
|---|---|
| advanced pump tank pushed into a neighbouring fluid handler | tested (AP4: cauldron above reads water_cauldron, tank 9000 -> 8000, pushed 1000) |
| a full cauldron takes nothing | tested (AP4: the cauldron stays full, tank kept 8000 mB) |
| no-neighbour differential | tested (AP4: a cauldron away stays minecraft:cauldron) |
| fail-capability of the pushed amount | tested (`SELFTEST=AP4` FAIL + EXIT:1, run 50771627881) |
| four-transfer budget of one push tick | unit only (one accepting neighbour in the scene; the ticks repeat so the per-tick budget is not separable in game) |
| the DOWN / side push faces | the rule is unit-tested; only the UP face is exercised in game so far |

The 0.2.37 row "per-tick push from this machine to a neighbour | carried by the shared push ticker; not asserted from the advanced quarry in game (next slice)" was the advanced QUARRY's row; the advanced pump's push-out half is now **tested** (Phase AP4).

### Changelog

No product change: 0.2.37 stays delivered (133,939 B `5fef5730…`). Harness only.

Visual: screenshots read-open 16 frame(s), sha256 3927d626b782b8459ede36c14bd1168c77a193170f768bfed11c4719ea240d59, 99cbc0e4c095474d21464d9bd797eb1082698f6c17648dbaf44460f19faeafb5, a7c84a6d2dc85a77097b3753a36a9e9870e211634eb55d4cd03d52b206af42c1, f38827c5b62abfaa9a9b78e538ff46f3197975d9b65ae5bc12edc297291e5943, 1ea28c36bd94ad15b1f7e321d160a7b67453b16ec650c4fabe29a01c3e7795ac, 081ceb692d3c74d8b97bae2ce7d566ec08274550a7c5bf670a76f5ec2b585b4f, 62e431bfd8befe38568db7095c21a041cc0186a900f32adbfd253482b6d2d105, c07bffcb42bfddc9e9f4bd54ae71da527a1ae4ee89f28dc8fdd266d993d5d162, 61ef71fe47356525855115a20479a4194184fc364e4ac8485076f00031ce9904, 20d71cd4ba2fb37312044a8f1a7b9e1db13527c16153f495cc3e619030d9a60d, 6a5ba3409b4a2b748969bba2dc186da78ae2176a3906604cd1d7cee5323a252f, 3ca6f1d709ea9446b05443b5e46b9a265b479daf5b82b499e8f674436160cfad, d283f50478ad8d63460fccb7422dd81191de8e1fd38f822c474d4ef24d86a09b, edf5b4c71692d846ad104366d99df0224966f3e1957b928e85261bb322b40b0a, 59a64d4dfe558104472141bc4f3ff0f47afd675d8644c746d7d4dfb164a158e5, 42f9a6376b6d0e87e4eb6ce71806359838b5c0a4015190cbe5ffe8ed4cf4969c, verdict recorded (each frame matched its parsed values; the AP4 frame's block reads are parsed only - the cauldron is not identifiable at that camera angle), PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04; the admission refused with queue-backlog (running 10/20 queued 52 >= 20) so run 50771627881 was the manual `gh workflow run test-pipeline.yml -f selftest_name=AP4` form on the prepare push's head, whose push-triggered twin 50771516512 the concurrency group cancelled); single backend: no other backend tried

## Next slice

The advanced pump's remaining push faces in game - the 0.2.37 rule is unit-tested for all six faces in upstream's order (`the_push_faces_follow_upstreams_direction_order`), but only the UP face has an in-game leg on this machine (AP4). Fits the machines tier unchanged. Exact `ctl` assertion: after AP4 (tank 8000 mB), `setblock 520 99 0 minecraft:cauldron` (the DOWN face, last in the order) reads `minecraft:water_cauldron` while the tank reads 7000 mB, a cauldron at 519 99 0 (a diagonal, not a face) stays `minecraft:cauldron`, and a named `SELFTEST` flip of the DOWN pushed amount fails `EXIT:1`. Gate first: whether the per-tick four-transfer budget is separable in game at all (the ticks repeat; it is unit-only today) or must stay a unit proof.

## Advanced pump DOWN-face push in game (2026-12-21, coverage-only - version 0.2.37 unchanged)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus-topup/gate-advpump-pushfaces.txt`, written before the first edit of the slice). Class + tier unchanged: `content` / `machines`. Pin Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19`. `licence-gate.py quarryplus` exit 0 (LGPL-3.0-only, ported -> dispatchable), `dispatch-gate.py quarryplus` exit 0 (OURS on main -> Update). Registry at the gate: GitHub `main` head `71d0f82a…` carries 0.2.30 as its newest quarryplus version; **PR #3330 "Update quarryplus 0.2.37" OPEN** (head `submit/quarryplus-0.2.31`, mergedAt null); this slice plans no bump (harness-only). Delivered package at the gate: 133,939 B `5fef57305dbe9121757c92004c3879592bc5a2a3899293a39b2977c2d98a4b3f`; manifest 0.2.37 at `7ec3f5b…`. Jar re-derived from `licence-cache`: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B, 600 entries, `license = "GNU Lesser General Public License v3.0"`.

Upstream (read at v21.1.165, commit `42d30e43…`, behaviour analysis only, no Java translated): `MachineStorage.passFluids` (:229-258) walks {SOUTH, WEST, NORTH, EAST, DOWN, UP} - DOWN is the fifth face tried, UP the last (the brief's "last" is corrected here by the source). AP4 proved UP; this slice proves DOWN.

### Gate answer (the brief's question)

The four-transfer budget of one push tick is **not separable in game** and stays a unit proof (`the_push_budget_stops_after_four_transfers`): the push runs every tick, no ctl command pauses the tick loop or reads a per-tick transfer count, and with at most six neighbours and a cauldron taking at most 1000 mB a 4-per-tick cap and a 6-per-tick cap reach the same final state within two ticks. What the in-game leg proves is face reachability and the exact per-transfer amount.

### Landed subset and recorded deviations

- `tools/e2e.sh`: new **Phase AP5** at the AP scene (520,100,0) after AP4 (tank 8000 mB): a cauldron on the DOWN face (520,99,0) takes one bucket - it reads `minecraft:water_cauldron` and the tank reads `7000 mB` (pushed exactly 1000) - while a cauldron at the diagonal 519,99,0 (not one of the six faces) stays `minecraft:cauldron`. One more `ctl screenshot` (`adv-pump-push-down.png`) in the same default leg; header and PASS summary updated.
- The named inversion `SELFTEST=AP5` (or `SELFTEST_AP5=1`) asserts the pushed amount is 0 and must fail.
- No `src/` change and no unit test: the rule is already implemented and unit-tested for all six faces (`the_push_faces_follow_upstreams_direction_order`) plus the budget, so a new test would pass immediately - not a TDD red, and an unproven red is never claimed (the Phase Z / AA / AF2 / AP4 precedent). The fail-capability proof is the AP5 inversion.
- No product bytes changed: `tools/` is not packed, so the delivered package is unchanged.

### Evidence

Green on the final bytes, hosted run **50795846805** (push-triggered on `test/github-actions-quarryplus`, GitHub-hosted `ubuntu-24.04`; the route printed `ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04` with a GH queue rationale, and the dispatch admission refused circuit-open/queue-stalled with 54 queued runs, so the prepare push's run was the run):
- ladder: `fmt EXIT:0`, `cargo test` -> **136 passed** (unchanged baseline - no new test), `clippy EXIT:0`, 0 warnings.
- package: two builds byte-identical, `CHECK_EXIT:0`, `FITS_EXIT:0` (`7ec3f5b made for`); **133,939 B** `5fef5730…` deployed by `gh-slice.sh mirror` - the unchanged 0.2.37 bytes.
- in-game default **PASS + EXIT:0**, Phase AP5 exact: `cauldron below: minecraft:water_cauldron, tank 8000 -> 7000 mB (pushed 1000); diagonal cauldron: minecraft:cauldron`.
- inverted `SELFTEST=1` leg (the generic X flip) **FAIL + EXIT:1**.

AP5 inversion run **50805943182** (created with the documented manual form `gh workflow run test-pipeline.yml -f selftest_name=AP5`; its first watcher opened a queue-stall circuit after 1800 s queued and the run was watched to completion with `GHSLICE_GH_QUEUE_AGE_MAX=14400` - an observation delay, not a run failure): default leg **PASS + EXIT:0**; inverted AP5 leg **FAIL + EXIT:1**: `(selftest: must fail): asserting the advanced pump pushed no fluid through its DOWN face` -> `FAIL: the advanced pump pushed 1000 mB into the DOWN cauldron, expected 0 (selftest flip)`.

`verify-sdk-package.py quarryplus` 1/1 (package matches the tree).

### Screens

`SHOT_GATE=PASS frames=17` on each of 50795846805 and 50805943182; all **34** frames were read-open against their parsed values (the second run's scenes are the same with a different player name). Each matched; recorded camera-angle caveats: the AP5 cauldrons, the AP4 cauldron levels, the two pump pockets and the water layer below the glass are not identifiable from those frames, so those block reads are parsed only. Verdicts `ports/_shared/evidence/quarryplus/shots-verdict-50795846805.txt` and `-50805943182.txt`; manifests `shots-<runid>/shots-manifest.txt`; PNGs deleted.

### Coverage

| Family | Verdict |
|---|---|
| advanced pump DOWN-face push into a neighbouring fluid handler | tested (AP5: cauldron below reads water_cauldron, tank 8000 -> 7000, pushed 1000) |
| the diagonal cell is not a face | tested (AP5: 519,99,0 stays minecraft:cauldron) |
| fail-capability of the DOWN pushed amount | tested (`SELFTEST=AP5` FAIL + EXIT:1, run 50805943182) |
| UP face | tested earlier (AP4) |
| four-transfer budget of one push tick | unit only - not separable in game (the ticks repeat; no ctl command pauses them) |
| side push faces (S, W, N, E) on this machine | the rule is unit-tested; not yet exercised in game (next slice) |

The AP4 section's row "the DOWN / side push faces | the rule is unit-tested; only the UP face is exercised in game so far" is now split: DOWN is **tested** (AP5); the four sides remain unit-only.

### Changelog

No product change: 0.2.37 stays delivered (133,939 B `5fef5730…`). Harness only.

Visual: screenshots read-open 34 frame(s), sha256 3585d31b9da6c30d80c0addb9f07799d7f16dfa26b4c05c078d8b6149a7a86d4, 75d07c4e58d25885d4abb6b83e91c789e67497d4a2b2fba39f95c622eff4e0e1, 443926c554fa3e6d5e5546a6b167a0ca3325084f3cc039db150a56ee8dfc9cd5, 8987453c904170ebd0dd4d0982cf66058e6536a96a8c42f6280d601f42d81d44, 8536adbe204d0b804d54f8d13967bb791b7a9a6a401a73544395f06a09ce8d4d, a973456db4a4a92ff35bbb4f893615fb475e47ca34b4f0c7f5c8578d76f40c83, 831193348e18c141d78dded12c24f457c05c5575a55556cfb91b53ea14205873, 96aac8fa72fa81bfb3c892b579da53bf24254a8688f45d017aee351193896c63, 638c33112853176e1d827acc1c78fc935c904c45246ae8f6947f85b50406c61e, 8167d4b03beb62b8d06bd0c9d5fb25153895246bbf46c1cbb60f0ab29fe79f2d, 7cf7f25e5fb925d253877034760a1287b1bd51b0362eb405d5c68989d4a967d4, dc4d6b5ac443f72b1d4b8709bd23554ea8a41365966fffc4984e762050d836e0, 44cd19523defbc6132f8d89f3ed1c55d0315bf68251a954bb768a88af99ee2b9, 0fd46ed03b45ec1395af4db56023a892921332e9b3cc44bcb3575a6ca42aa3c1, 32a0079d683ca2542f711609a1c65b222d4f0ab7cd83e5181286fa85fefb85c2, a899a4296681a33721b742d3daf7287a567e4f9891f585e03639459209edacee, a353c1b9b7e80b5ac8a9ff2705dce7e3623e0dadabf5a619cacf10e7325e2351 (the 17 of run 50795846805; run 50805943182's 17 are in shots-verdict-50805943182.txt), verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04; admission refused circuit-open/queue-stalled so the green run 50795846805 was the prepare push's run, and the AP5 inversion 50805943182 was created with the documented manual gh workflow run form `-f selftest_name=AP5`); single backend: no other backend tried

## Next slice

The advanced pump's four side push faces in game - AP4 proved UP and this slice DOWN, so only S, W, N, E remain unit-only on this machine (the 0.2.37 rule is `the_push_faces_follow_upstreams_direction_order`). Fits the machines tier unchanged. Exact `ctl` assertion: after AP5 (tank 7000 mB), cauldrons on the four side faces `520,100,1` (S), `519,100,0` (W), `520,100,-1` (N), `521,100,0` (E) each read `minecraft:water_cauldron` while the tank reads `3000 mB` (four buckets pushed), the full UP/DOWN cauldrons keep taking nothing, and a named `SELFTEST` flip of the four-face pushed sum fails `EXIT:1`. Gate first: nothing new is needed (the cauldron handler is position-based and side-agnostic, proven at the UP and DOWN faces); note that four accepting neighbours spend exactly the four-transfer budget in one tick, so the cap's exact value still stays a unit proof.

## Advanced pump side push faces in game (2026-12-21, coverage-only - version 0.2.37 unchanged)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus-topup/gate-advpump-sidefaces.txt`, written before the first edit of the slice). Class + tier unchanged: `content` / `machines`. Pin Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19`. `licence-gate.py quarryplus` exit 0 (LGPL-3.0-only, ported -> dispatchable), `dispatch-gate.py quarryplus` exit 0 (OURS on main -> Update). Registry at the gate: GitHub `main` head `f99b414c…` carries 0.2.30 as its newest quarryplus version; **PR #3330 "Update quarryplus 0.2.37" OPEN** (head `submit/quarryplus-0.2.31`, mergedAt null); the delivered 0.2.37 is carried there and this slice plans no bump (harness-only). Delivered package at the gate: 133,939 B `5fef5730…`; manifest 0.2.37 at `7ec3f5b…`. Jar re-derived from `licence-cache`: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B, 600 entries, `license = "GNU Lesser General Public License v3.0"`.

Upstream (read at v21.1.165, commit `42d30e43…`, behaviour analysis only, no Java translated): `MachineStorage.passFluids` (:229-258) walks {SOUTH, WEST, NORTH, EAST, DOWN, UP}. AP4 proved UP and AP5 DOWN, so the four sides were the remaining in-game gap while the rule is unit-tested for all six (`the_push_faces_follow_upstreams_direction_order`).

### What changed

- `tools/e2e.sh`: new **Phase AP6** at the AP scene (520,100,0) after AP5 (tank 7000 mB): cauldrons on the four side faces `520,100,1` (S), `519,100,0` (W), `520,100,-1` (N) and `521,100,0` (E) each take one bucket - all four read `minecraft:water_cauldron`, the tank reads `3000 mB` (exactly 4000 pushed) and `/quarryplus info` reads `Adv Pump: 124/1024 FE, tank 3000 mB/512000 mB minecraft:water`. The full UP/DOWN cauldrons stay `water_cauldron[level=3]`, and the exact 4000 mB drop proves they took nothing. One more `ctl screenshot` (`adv-pump-push-sides.png`) in the same default leg; header and PASS summary updated.
- The named inversion `SELFTEST=AP6` (or `SELFTEST_AP6=1`) asserts the four-face pushed sum is 0 and must fail.
- No `src/` change and no unit test: the push rule is already implemented and unit-tested for all six faces, so a new test would pass immediately - not a TDD red, and an unproven red is never claimed (the Phase Z / AA / AF2 / AP4 / AP5 precedent). The fail-capability proof is the AP6 inversion.
- No product bytes changed: `tools/` is not packed, so the delivered package is unchanged.

### Gate answer (the brief's question)

The four-transfer budget of one push tick stays a unit proof (`the_push_budget_stops_after_four_transfers`): the push runs every tick, no ctl command pauses the tick loop or reads a per-tick transfer count, and the ticks repeat, so a 4-per-tick cap and a 6-per-tick cap reach the same final state. What AP6 proves in game is face reachability on all four sides and the exact per-transfer amount (four buckets).

### Evidence

Green on the final bytes, hosted run **50823213101** (`test/github-actions-quarryplus` head `f34c2136`, `workflow_dispatch` with `selftest_name=AP6`, GitHub-hosted `ubuntu-24.04`; the prepare push's twin run 50823159238 was cancelled by the workflow's concurrency group):

- ladder: `fmt EXIT:0`, `cargo test` -> **136 passed** (unchanged baseline - no new test), `clippy EXIT:0`, 0 warnings.
- package: two builds byte-identical (`BUILD_CMP=identical`, `BUILD1_SHA256 = BUILD2_SHA256 = 5fef5730…`), `CHECK_EXIT=0`, `FITS_EXIT=0` (`7ec3f5b made for`); **133,939 B** `5fef57305dbe9121757c92004c3879592bc5a2a3899293a39b2977c2d98a4b3f` deployed by `gh-slice.sh mirror` (`package-deployed.txt`) - the unchanged 0.2.37 bytes.
- in-game default **PASS + EXIT:0**, Phase AP6 exact: `side cauldrons S/W/N/E: minecraft:water_cauldron / minecraft:water_cauldron / minecraft:water_cauldron / minecraft:water_cauldron, tank 7000 -> 3000 mB (pushed 4000)`; `adv pump info(520,100,0): Adv Pump: 124/1024 FE, tank 3000 mB/512000 mB minecraft:water`; `full UP/DOWN cauldrons still level 3: true / true`.
- inverted AP6 leg **FAIL + EXIT:1**: `(selftest: must fail): asserting the advanced pump pushed no fluid through its side faces` -> `FAIL: the advanced pump pushed 4000 mB into the side cauldrons, expected 0 (selftest flip)`.

### Screens

`SHOT_GATE=PASS frames=18` on 50823213101. All 18 frames were read-open against their parsed values (adv-pump, adv-pump-push-down, adv-pump-push, adv-pump-push-sides (the new one: the four side setblocks, `tank 3000 mB` twice and the two level-3 replies), adv-pump-recipe, adv-quarry, adv-quarry-blockedge, adv-quarry-bucket, adv-quarry-cleanup, adv-quarry-edge, adv-quarry-fluid, adv-quarry-push, adv-quarry-sweep, chunk-marker, flexible-marker, pump-edge, pump-no-down, quarry-menu; each matched). Recorded camera-angle caveats: the side/UP/DOWN cauldrons, the pump pockets and the water layer below the glass are not identifiable from those frames, so those block reads are parsed only. Verdict `ports/_shared/evidence/quarryplus/shots-verdict-50823213101.txt`; manifest `shots-50823213101/shots-manifest.txt`; PNGs deleted.

### Coverage

| Family | Verdict |
|---|---|
| advanced pump side push faces (S, W, N, E) into a neighbouring fluid handler | tested (AP6: four cauldrons read water_cauldron, tank 7000 -> 3000, pushed 4000) |
| full UP/DOWN cauldrons take nothing | tested (AP6: both level 3, exact 4000 mB drop) |
| fail-capability of the four-face pushed sum | tested (`SELFTEST=AP6` FAIL + EXIT:1, run 50823213101) |
| all six push faces on the advanced pump | tested (UP AP4, DOWN AP5, sides AP6) |
| four-transfer budget of one push tick | unit only - not separable in game (the ticks repeat; no ctl command pauses them) |

The AP5 section's row "side push faces (S, W, N, E) on this machine | the rule is unit-tested; not yet exercised in game (next slice)" is now **tested** (Phase AP6).

### Changelog

No product change: 0.2.37 stays delivered (133,939 B `5fef5730…`). Harness only.

Visual: screenshots read-open 18 frame(s), sha256 aedf501e5b0800ff5650ed83e61ce6a63761dedc6003bdb9b12720c6babaaa5b, b4ba35a4a5a0218d0811b4d6e0d8757cd55f8f0069a125121b24937566345b25, ba767f63bd23bd55a5de9fc32a5fa4ef551793e6b90b23d30237d31d7fd9c9ee, d12133366363edd6c8cf6bf020d117736abb377a1941a28f6497a4b478d6159e, c8fc57cb486b95898fa28b10ec96896657f7a85b1a1adce97cedf6d9aa59839f, b6847c1f6d1f3d4f53cc81b0bc1be805cd628fbffaeb2352ba2ee7637cd35916, 54332f1d741162a39adedd04921a85e24e518f03ea0e3694bda1d35f580fbb61, dfcf2ba207710c3164fadf66beab76852c90ba782ebd65a3be38e7ea203b5328, af48a52b4f7962144476882fd17e45091c0d41977060054feb411b272c427dfe, c03fc135a8bffc0a1f9c22966835bb863a445a53bb7737707bf3958a33bedf04, e8cd8b9de9a91595cbe2c449ca3b1a20a30b42f4b6c144ebe228e96efaaf9004, 073f80fb1122f41e0cd0f517db77904947e827e94e6b76251721fd794db420d0, ea57ac0e7fa7f323f7ace655b8e888e39e0d8a15839cbcae06877c3cd92e5b6f, 60b754f63de6d518480fdc0823fc0e4c0744875d119a9c4754c9a34585d08fb1, 66cd940f3e1de34ebe207f6316e26b3c5a2c1d88b52e614ffe8081fe35d7aacb, 786ac018727b898b87246276c7b67b191dcf57430f61fa3fb6836e58d709f8ed, d9df51c99351d9e78d18fdcdf0889e7df075ac290b806421c7fe405fcc05b1b6, ce7ec4484a06f0d7958728ba75e037d1dea680eae7a0206b541727f62003511d, verdict recorded (each frame matched its parsed values as above), PNGs deleted

CI: backend=github (queue rule: `gh-slice.sh active` measured GH_ACTIVE_JOBS=14 < GH_CONCURRENT_LIMIT=20, so GitHub Actions was the backend; run 50823213101 dispatched with the documented manual `gh workflow run` form `-f selftest_name=AP6`, the prepare push's twin 50823159238 cancelled by the concurrency group); single backend: no other backend tried

## Next slice

The tank's one-fluid rule in game - the 0.2.37 coverage row "second fluid refused | unit only" (the tank holds one fluid; `fill_tank` refuses a second, and a refused bucket is lost). Fits the machines tier unchanged. Exact `ctl` assertion: at the AP6 scene (the advanced pump's tank holds 3000 mB of water), drain a lava source in a sealed 1 x 1 pocket under the same pump; `/quarryplus info` still reads `tank 3000 mB minecraft:water`, the lava cell is gone, and a named `SELFTEST` flip of the tank fluid id fails `EXIT:1`. Gate first: whether the drain path reaches the tank for a second fluid at all (fill_tank's refusal vs the bucket being discarded before storage) and whether the pump's per-layer flood can be pointed at a lava pocket without mixing it into the water chain.

## The tank's one-fluid rule in game (2026-12-22, coverage-only - version 0.2.37 unchanged)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus-topup/gate-onefluid.txt`). Class + tier unchanged: `content` / `machines`. Pin Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19`. `licence-gate.py quarryplus` exit 0 (LGPL-3.0-only, ported -> dispatchable), `dispatch-gate.py quarryplus` exit 0 (OURS on main -> Update). Registry at the gate: GitHub `main` head `cdc51814…` carries 0.2.30 as its newest quarryplus version; **PR #3330 "Update quarryplus 0.2.37" OPEN** (head `submit/quarryplus-0.2.31`, mergedAt null) carrying 0.2.31-0.2.37; this slice plans no bump. Delivered package at the gate: 133,939 B `5fef5730…`; manifest 0.2.37 at `7ec3f5b…`. Jar re-derived from `licence-cache`: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B, 600 entries, `license = "GNU Lesser General Public License v3.0"`.

Upstream (read at v21.1.165, commit `42d30e43…`, behaviour analysis only, no Java translated): the advanced pump's `MachineStorage` keeps every drained bucket; `AdvPumpEntity.getStateForReplace` decides the replacement (a water-family cell becomes the placeholder, anything else air), and the port's `remove_fluid_at` stores a source's bucket through `fill_tank`, whose one-fluid rule refuses a different fluid.

### What changed

- `tools/e2e.sh`: new **Phase AP7** at the AP scene (520,100,0): a sealed stone pocket with three water sources at y=98 is drained into exactly 3000 mB of water for the whole 300 FE given (`Adv Pump: 0/1024 FE, tank 3000 mB/512000 mB minecraft:water`); a lava source is then placed in the drained layer and the pump recharged - the lava cell drains to air and the tank refuses it: `Adv Pump: 924/1024 FE, tank 3000 mB/512000 mB minecraft:water` (924 = 1024 recharged after the water's 300, minus 100 for the lava; the refused bucket is lost, the 0.2.9 pump deviation). One more `ctl screenshot` (`adv-pump-one-fluid.png`) in the same default leg; header and PASS summary updated.
- The named inversion `SELFTEST=AP7` (or `SELFTEST_AP7=1`) asserts the tank holds the drained lava and must fail.
- No `src/` change and no unit test: the one-fluid rule is already implemented and unit-tested (`fill_tank`/`drain_tank` tests), so a new test would pass immediately - not a TDD red, and an unproven red is never claimed (the Phase Z / AA / AF2 / AP4 / AP5 / AP6 precedent). The fail-capability proof is the AP7 inversion.
- No product bytes changed: `tools/` is not packed, so the delivered package is unchanged.

### Gate answer (the brief's question)

- Whether the drain path reaches the tank for a second fluid: yes. The lava source goes through the same `remove_fluid_at` drain as water - it is charged its 100 FE and replaced with air - and `fill_tank` refuses it: the tank keeps its water and the refused bucket is lost (the recorded deviation).
- Whether the flood can be pointed at a lava pocket without mixing it into the water chain: yes. The three water sources drain first for exactly 300 FE; at 0 FE the pump cannot descend, so its layer is stable. The lava is placed in that already-drained layer (the water cells are placeholders by then, so no water ever touches it) and the recharge lets the flood pass through the placeholders to the lava.

### Evidence

Hosted run **50927609461** (`test/github-actions-quarryplus` head `df2e70e`, `workflow_dispatch` with `selftest_name=AP7`, GitHub-hosted `ubuntu-24.04`; the prepare push's twin run 50927591444 was cancelled by the workflow's concurrency group):

- ladder: `fmt EXIT:0`, `cargo test` -> **136 passed** (unchanged baseline - no new test), `clippy EXIT:0`, 0 warnings.
- package: two builds byte-identical (`BUILD_CMP=identical`, `BUILD1_SHA256 = BUILD2_SHA256 = 5fef5730…`), `CHECK_EXIT=0`, `FITS_EXIT=0`; **133,939 B** `5fef57305dbe9121757c92004c3879592bc5a2a3899293a39b2977c2d98a4b3f` deployed by `gh-slice.sh mirror` (`package-deployed.txt`) - the unchanged 0.2.37 bytes.
- in-game default **PASS + EXIT:0**, Phase AP7 exact: `lava cell after the drain: minecraft:air`; `adv pump info(520,100,0): Adv Pump: 924/1024 FE, tank 3000 mB/512000 mB minecraft:water` (the pre-lava read was `Adv Pump: 0/1024 FE, tank 3000 mB/512000 mB minecraft:water`).
- inverted AP7 leg **FAIL + EXIT:1**: `(selftest: must fail): asserting the tank holds the drained lava` -> `FAIL: the tank holds minecraft:water, expected lava (selftest flip)`.

### Screens

`SHOT_GATE=PASS frames=19` on 50927609461. All 19 frames were read-open against their parsed values (adv-pump-one-fluid, adv-pump, adv-pump-push, adv-pump-push-down, adv-pump-push-sides, adv-pump-recipe, adv-quarry, adv-quarry-blockedge, adv-quarry-bucket, adv-quarry-cleanup, adv-quarry-edge, adv-quarry-fluid, adv-quarry-push, adv-quarry-sweep, chunk-marker, flexible-marker, pump-edge, pump-no-down, quarry-menu; each matched). The new frame's chat shows `tank 3000 mB` at 0 FE after the water drain and `924/1024 FE, tank 3000 mB` after the lava drain. Recorded camera-angle caveats: the AP7 lava cell, the AP4/AP5/AP6 cauldron levels, the pump pockets and the water layer below the glass are not identifiable from those frames, so those block reads are parsed only. Verdict `ports/_shared/evidence/quarryplus/shots-verdict-50927609461.txt`; manifest `shots-50927609461/shots-manifest.txt`; PNGs deleted.

### Coverage

| Family | Verdict |
|---|---|
| tank keeps its fluid when a second fluid is drained | tested (AP7: lava cell -> air, tank 3000 mB water, 924/1024 FE) |
| the second fluid's bucket is refused and lost | tested (the exact 100 FE debit with an unchanged 3000 mB water tank) |
| fail-capability of the tank fluid read | tested (`SELFTEST=AP7` FAIL + EXIT:1, run 50927609461) |
| tank bounded / one fluid (unit rule) | unit (`fill_tank`/`drain_tank` tests) |

The 0.2.37 row "second fluid refused | unit only" is now **tested** (Phase AP7).

### Changelog

No product change: 0.2.37 stays delivered (133,939 B `5fef5730…`). Harness only.

Visual: screenshots read-open 19 frame(s), sha256 2c7977482fbbc7d672d27f0c669b4b798b2c99c87408ccd8628b9838c3d20771, 79a4926a1b6a1373659d63d33f09aec7c4624cda83c9c3541d1760d8ab45e591, 835ded155f3f15fe89b64e78fd0ffd38f757c293dcd169d4d00f83bbefc56953, f72e2824d48e02cd2946b6c14f437666bf37a2d4d6e81e2682e287a4f439ba66, d083a865faabfd1bb0e50ac8e2e5741a784a225265109c14f61473471645f938, 2cae25d82b8e1c0ad0f9c86cccfd04ef562f54f474c470c52e103f232fe5ab31, f181e6ecc396987ebfcda51572cafa6ecece137b88694742f9aac4158eff21c0, 70173b219eb1a8860dd3ae6a6d8be8bff9fecf5939e0563335b9733e62ae63c5, 755895cafb38f398476010cb57c9b3b196a024f31191a343281cfab999ffeb45, 5546f9bf6d2c9fa21adaf7715bcf5594a195d5bffa61613a4b32ffd335401b5d, 4be233dbfa5e2ed83bc13252b239ef4b14f051ed6a0e5a56565104a9f8719b85, c9062f264bc07fc613b44483c5fbb8940da3ae940bbf04d79a1b792a6ab7cdd3, a04026ac73c61f7b5a5bec37223b6adde9e7e6c88ab7d7b3eede5865a8bae812, cc3a0b6ac2171b01bae31967cc3546e637b9d27c6f9802ceb370211ee73972e6, 2b142a1332446379bb6e4d5afb76048ed032e3ee2010ffaeec6fe6bbb5a11994, 910e41f6383c5c7d834d2dcabb6b653d26546080964bc1eec019497b4b6c93cf, 5ae6dd998e937f79eb1576fd0236f1492f4914f9eb211470f9739c5c149e2eca, 186ab1811583e6c80ff968345f429ba87220552f5ebc690c70a260e132a406c6, 722ca4afef136006efdc01986ba3346153a219cd889cca35145b1e49223ad09f, verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04 from `gh-slice.sh route`; GH queued: active 22 >= limit 20, Cloudflare ineligible for slice kinds, Sengi credits-exhausted, Groundbox quota-exhausted, CircleCI token invalid/suspended; the run 50927609461 was dispatched with the documented manual `gh workflow run` form `-f selftest_name=AP7`, the prepare push's twin 50927591444 cancelled by the concurrency group); single backend: no other backend tried

## Next slice

The tank's capacity bound in game - the 0.2.37 deviation row "the tank is bounded" (16,000 mB on the advanced quarry, 512,000 mB on the advanced pump) is unit-only. Fits the machines tier unchanged. Exact `ctl` assertion: at an advanced-quarry column scene with a sealed 17-source water shaft inside the target column, the column drains all 17 cells (all read air) for 17 x 125 FE, but `/quarryplus info` reads `tank 16000 mB minecraft:water` - the 16 buckets of capacity, the 17th refused and lost - and a named `SELFTEST` flip of the tank amount fails `EXIT:1`. Gate first: whether the column sweep charges and drains all 17 sources in one action, or whether the tank clamp stops the sweep early.

## The tank's capacity bound in game (2026-12-22, coverage-only - version 0.2.37 unchanged)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus-topup/gate-tank-bound.txt`, written before the first edit). Class + tier unchanged: `content` / `machines`. Pin Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19`. `licence-gate.py quarryplus` exit 0 (LGPL-3.0-only, ported -> dispatchable), `dispatch-gate.py quarryplus` exit 0 (OURS on main -> Update). Registry at the gate: GitHub `main` head `947652275c9f6477ac8ca257047690279f5cac13` carries 0.2.37 as its newest quarryplus version; **PR #3330 "Update quarryplus 0.2.37" MERGED 2026-12-22T00:42:39Z**, so main carries the delivered package and this slice plans no bump. Delivered package at the gate: 133,939 B `5fef57305dbe9121757c92004c3879592bc5a2a3899293a39b2977c2d98a4b3f`; manifest 0.2.37 at `7ec3f5b…`. Jar re-derived from `licence-cache`: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B, 600 entries, `license = "GNU Lesser General Public License v3.0"`.

The 0.2.37 deviation row "the tank is bounded" (16,000 mB on the advanced quarry, 512,000 mB on the advanced pump; `TANK_CAPACITY = 16_000`, src/lib.rs:105; `runtime::fill_tank` accepts only what fits, src/runtime.rs:1128-1143) was unit-only. Gate answer from the port code: the column plan counts every non-empty fluid cell of the target column (src/lib.rs:1757-1775) and charges 125 FE each (`runtime::adv_column_charge`), and `remove_fluid_at` writes the replacement (air) unconditionally after `add_fluid` (src/lib.rs:412-417) - so the tank clamp cannot stop the sweep; all cells drain and every bucket past capacity is refused and lost.

### What changed

- `tools/e2e.sh`: new **Phase AF11** at 500,100,0 - a sealed stone cage with a 17-source water shaft in the one target column (y 83..99, floor 83). It is planned as 17 fluid cells (123 search + 17 x 125 = 2248 FE): 5000 FE reads `2752/50000 FE, mined 1 of 1, done`, the tank reads `16000 mB minecraft:water` (16 buckets stored, the 17th refused), all 17 cells read air and the block below the floor stays stone. One more `ctl screenshot` (`adv-quarry-tankbound.png`) in the same default leg; header and PASS summary updated.
- The named inversion `SELFTEST=AF11` (or `SELFTEST_AF11=1`) asserts the unbounded 17,000 mB and must fail.
- No `src/` change and no unit test: the bound is already implemented and unit-tested (`fill_tank` caps at capacity; `fill_tank(&mut tank, "minecraft:water", 20000, 16000)`), so a new test of it would pass immediately - not a TDD red, and an unproven red is never claimed (the Phase Z / AA / AF2 / AP4 precedent). The fail-capability proof is the AF11 inversion.
- No product bytes changed: `tools/` is not packed, so the delivered package is unchanged.

### Evidence

Green on the final bytes, hosted run **50939559699** (`test/github-actions-quarryplus` head `d0689d3`, push-triggered; GitHub-hosted `ubuntu-24.04`):

- ladder: `fmt EXIT:0`, `cargo test` -> **136 passed** (unchanged baseline - no new test), `clippy EXIT:0`, 0 warnings.
- package: two builds byte-identical (`BUILD_CMP=identical`, `BUILD1_SHA256 = BUILD2_SHA256 = 5fef5730…`), `CHECK_EXIT=0`, `FITS_EXIT=0` (`7ec3f5b made for`); **133,939 B** `5fef57305dbe9121757c92004c3879592bc5a2a3899293a39b2977c2d98a4b3f` deployed by `gh-slice.sh mirror` (`package-deployed.txt`) - the unchanged 0.2.37 bytes.
- in-game default **PASS + EXIT:0**, Phase AF11 exact: `Adv Quarry: 2752/50000 FE, mined 1 of 1, done, inventory empty, cleaned 0, tank 16000 mB minecraft:water`; `17 shaft cells -> air; block below the floor -> minecraft:stone; tank 16000 mB`.
- inverted `SELFTEST=1` leg (the generic X flip) **FAIL + EXIT:1**.

AF11 family inversion, run **50951544014** (`gh workflow run test-pipeline.yml -f selftest_name=AF11`, same branch head): default leg **PASS + EXIT:0** (AF11 reads the same exact line); inverted AF11 leg **FAIL + EXIT:1**: `(selftest: must fail): asserting the unbounded tank holds all 17 buckets` -> `FAIL: the advanced quarry tank holds 16000 mB, expected 17000 (selftest flip)`.

### Screens

`SHOT_GATE=PASS frames=20` on each of 50939559699 and 50951544014 (the first mirror of 50951544014 recorded SKIP/FAIL because the shots artifact was not yet visible; the re-mirror read it and recorded PASS). All 40 frames were read-open against their parsed values; the two runs show the same scenes with a different player name, and the AF11 frame reads `2752/50000 FE … tank 16000 mB minecraft:water`. Recorded camera-angle caveats: the lava cell, the cauldron levels, the pump pockets and the water layer below the glass are parsed only. Verdicts `ports/_shared/evidence/quarryplus/shots-verdict-50939559699.txt` and `-50951544014.txt`; manifests `shots-50939559699/shots-manifest.txt`, `shots-50951544014/shots-manifest.txt`; PNGs deleted.

### Coverage

| Family | Verdict |
|---|---|
| the advanced quarry's 16,000 mB tank bound (17 drained, 16 stored) | tested (AF11: tank 16000 mB, 17 cells air) |
| the 17th bucket is refused and lost | tested (AF11: the tank reads exactly 16000, not 17000) |
| all 17 fluid cells charged in one action | tested (AF11: 2752 = 5000 - 123 - 17 x 125) |
| fail-capability of the tank amount | tested (`SELFTEST=AF11` FAIL + EXIT:1, run 50951544014) |
| the floor layer is excluded from the column | tested (AF11: 500,82,0 stays minecraft:stone) |
| the advanced pump's 512,000 mB bound | unit only (`fill_tank`/`drain_tank` tests; not exercised in game) |

The 0.2.37 row "tank bounded / one fluid | unit" is now split: the one-fluid rule is tested (AP7) and the advanced quarry's 16-bucket bound is tested (AF11); the advanced pump's 512-bucket bound stays unit-only.

### Changelog

No product change: 0.2.37 stays delivered (133,939 B `5fef5730…`). Harness only.

Visual: screenshots read-open 20 frame(s) (+20 on the inversion run; its hashes are in shots-verdict-50951544014.txt), sha256 80bee809600a44ebeefedaff9da441f3dd5c59b3bedeed2cc4851284374a121f, 0e14e74bc661f34605917ddfaf338697ed5c46a79885d843bb95ee8b812125f9, 2b84e20719feb1e56da513105cea25348a002f5466aa182d9ff8262d04cabe41, c54d358f733e6e00f7c265ed2f38abeb5166fb84043323d5992bed6f6de425f4, 29e251a13abf5f347f37415f42a64f8bc2e7a311ba5ca68a1e88dbe725320fec, 37aa8339326d779cb3e7b27df030ec3b52ed6b4e70cc2d5364c94a58bd5f0d2d, ff40162e8228dfb5105cd09aeed045dd79316faa0774fff1629785c242c0a0e7, 6f276b1e6ad51260773777a8361d7a493a0a9ac9bae8e68a0d75847e44f74e6b, 791eb9d66871d4a768e52dbcfe5c6096428d91e69f5e23dd15e7b8a3f578593b, acd4dbb3d8bcd715ed55157cf9c7768c6828dce53ed56a127aacbeb23e525cd2, 889620cec4ef5f76bb59420659ea4160de166d7e95497e3365eb91fec676c37a, 2190fea8e3745363219832865c1eef7c13eb10393a112aeb682bb03f4bbf568e, 60d0fa981b2fc023ff0d09747030302a1db56e7ebfb37a14af811bf513fb5437, b9e4cd6f472441294384e3dfe144ad39929189cf2adea197bb0db21bcda6883e, a9178ea15f68c9e1be5da96b0873b3aa6e8726fc872cebd4399f88ddd1d74d1d, c7a1f3961e60d51849aac4dda41d6416c27b1a88e8639bb4ea855903ea845484, b0aa3fc4c11d28f4b7ccd2cce32475aef380c41d9c7572be3d6d0919d88ee93f, a03b11ce05944c340d63b1274eecb7e2f5c2d7d89f81a7ae3dbb86cbb3c69039, 011f60f77b37018b80f5b86ccc1659d6ae2993a2334284306f5cfe4a88146799, 239bf269fca8402174394c3b1b2f41a8b5911428ebd0e9b8368331bd60d75957, verdict recorded (each frame matched its parsed values; AF11 tankbound shows 2752/50000 FE and tank 16000 mB), PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04; GH queued: active 32 >= limit 20, Cloudflare ineligible for slice kinds, Sengi credits-exhausted, Groundbox quota-exhausted, CircleCI token invalid/suspended; the green run 50939559699 was the prepare push's run and 50951544014 was created with the documented manual gh workflow run form `-f selftest_name=AF11`); single backend: no other backend tried

## Next slice

The advanced pump's 512,000 mB tank bound in game - the other half of the bounded-tank deviation, still unit-only after AF11 proved the advanced quarry's 16-bucket bound (the pump's 512-bucket capacity is 32 x the quarry's, so it needs a different scene). Fits the machines tier unchanged. Exact `ctl` assertion: at the AP scene, fill the pump's tank to exactly 512,000 mB with a sealed water pool large enough to exceed it (513 sources drained), and read `Adv Pump: … tank 512000 mB/512000 mB minecraft:water` with the 513th cell gone and its bucket refused - a named `SELFTEST` flip of the tank amount fails `EXIT:1`. Gate first: whether one pump layer can hold 513 sealed sources inside the pump's search box (the pin's 3 x 3 layer holds 9; a taller sealed pocket or several layers may be needed), and whether the pump's 1024 FE buffer can pay 513 x 100 = 51,300 FE in one run (it likely needs repeated recharges, which the harness can do with `/quarryplus energy` between waits).

## Advanced pump tank bound in game (2026-12-22, coverage-only - version 0.2.37 unchanged)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus-topup/gate-advpump-tankbound.txt`, written before the
first edit). Class + tier unchanged: `content` / `machines`. Pin Horizon
`7ec3f5b46c2cd06bff377e8080bffef3e7edff19`. `licence-gate.py quarryplus` exit 0 (LGPL-3.0-only,
ported -> dispatchable), `dispatch-gate.py quarryplus` exit 0 (OURS on main -> Update). Registry:
GitHub `main` entry `mods/quarryplus.toml` (blob `9a6733ff…`) carries 0.2.37 as its newest version
(the delivered bytes); **no open quarryplus PR** (`gh pr list --state open --search quarryplus`
-> []); this slice plans no bump. Delivered package at the gate: 133,939 B
`5fef57305dbe9121757c92004c3879592bc5a2a3899293a39b2977c2d98a4b3f`; manifest 0.2.37 at the
campaign pin. Jar re-derived from `licence-cache`: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B,
600 entries, `license = "GNU Lesser General Public License v3.0"`, version 21.1.165.

### Gate answers (the brief's questions)

- **Can the pump's search box hold 513+ sealed sources?** Yes, in one layer. `adv_pump_target`
  (src/runtime.rs:1791-1845) floods through fluid and placeholder cells with no size cap, bounded
  only by the exclusive radius-32 circle (src/runtime.rs:1759-1764); a flat 23 x 23 pool centred
  under the pump is 529 connected sources whose farthest corner is 11^2 + 11^2 < 32^2 away, and the
  finish-time placeholder chain (26-connected, limit 4096) is 529 cells.
- **Can the 1024 FE buffer pay 513 x 100 = 51,300 FE?** Yes, across recharges: one source costs
  `adv_pump_energy(0)` = 100 FE and the drain loop waits when the buffer is short
  (src/runtime.rs:1910-1919, src/lib.rs:2015-2027); a full buffer pays ten sources and `/quarryplus
  energy` refills to 1024 (src/lib.rs:3088-3094), so 529 sources need 53 refills. The harness gives
  56.
- **The bound itself:** `ADV_PUMP_FLUID_CAPACITY` is 512 x 1000 mB (src/runtime.rs:1730-1734), the
  registered pump tank and the capacity the tick reads/writes (src/lib.rs:483-485, 1984,
  2043-2051). `fill_tank` accepts only what fits (src/runtime.rs:1128-1143) and `remove_fluid_at`
  writes the replacement regardless (src/lib.rs:412-417), so the 17 excess sources drain and their
  buckets are refused and lost.

### What changed

- `tools/e2e.sh`: new **Phase AP8** at a fresh site (560,100,0) - a sealed flat 23 x 23 water pool
  (529 sources) over a stone floor, drained under 56 x 1024 FE recharges. Asserted: the finished
  flag is 1 (the layer search is empty - a remaining source would keep it non-empty), `/quarryplus
  info` reads `tank 512000 mB/512000 mB minecraft:water`, nine sampled pool cells read air, and the
  `adv-pump-tankbound.png` capture in the same default leg. Named inversion `SELFTEST=AP8` (or
  `SELFTEST_AP8=1`) asserts the unbounded 529,000 mB and must fail.
- No `src/` change and no unit test: the bound is already implemented and unit-tested
  (`fill_tank` caps at capacity, src/runtime.rs:3103-3113), so a new test would pass immediately -
  not a TDD red, and an unproven red is never claimed (the Phase Z / AA / AF2 / AP4 precedent).
- No product bytes changed: `tools/` is not packed, so the delivered package is unchanged.

### Evidence (hosted run 50962323090)

Green on the final bytes, hosted run **50962323090** (`test/github-actions-quarryplus` head
`d5ed597`, GitHub-hosted `ubuntu-24.04`; created with the documented manual
`gh workflow run test-pipeline.yml -f selftest_name=AP8` form after `gh-slice.sh route` printed
`ROUTE_BACKEND=github` with `GH queued: no eligible provider` - the GitHub circuit was open from a
queue-stalled run, Sengi was at capacity 8/8, Groundbox quota-exhausted and the Circle token
invalid; the prepare push's twin run 50961446349 was cancelled by the concurrency group):

- ladder: `fmt EXIT:0`, `cargo test` -> **136 passed** (unchanged baseline - no new test),
  `clippy EXIT:0`, 0 warnings.
- package: two builds byte-identical (`BUILD_CMP=identical`, `BUILD1_SHA256 = BUILD2_SHA256 =
  5fef5730…`), `CHECK_EXIT=0`, `FITS_EXIT=0` (`7ec3f5b made for`); **133,939 B** `5fef5730…`
  deployed by `gh-slice.sh mirror` (`package-deployed.txt`) - the unchanged 0.2.37 bytes.
- in-game default **PASS + EXIT:0**, Phase AP8 exact: `tank 512000 mB; finished flag 1 (1 = the
  layer search is empty)`; `adv pump info(560,100,0): Adv Pump: 1024/1024 FE, tank 512000 mB/512000
  mB minecraft:water`; `529 sealed sources drained; sampled pool cells air; 512 buckets stored, 17
  refused`.
- inverted AP8 leg **FAIL + EXIT:1**: `(selftest: must fail): asserting the unbounded tank holds
  all 529 buckets` -> `FAIL: the advanced pump tank holds 512000 mB, expected 529000 (selftest
  flip)`.

### Coverage

| Family | Verdict |
|---|---|
| the advanced pump's 512,000 mB tank bound (529 drained, 512 stored) | tested (AP8: tank 512000 mB) |
| the 17 excess buckets refused and lost | tested (AP8: exactly 512000, not 529000; inversion) |
| every source drains under repeated recharges | tested (AP8: finished flag 1 + sampled cells air) |
| the search box holds 513+ connected sources | tested (AP8: the 23 x 23 pool at range 32) |
| recharging the 1024 FE buffer across a layer | tested (AP8: 56 refills paid 529 sources) |
| fail-capability of the tank amount | tested (`SELFTEST=AP8` FAIL + EXIT:1, run 50962323090) |

The 0.2.37 row "tank bounded / one fluid | unit" is now fully split: one-fluid tested (AP7), the
advanced quarry's 16-bucket bound tested (AF11), the advanced pump's 512-bucket bound tested (AP8).

### Changelog

No product change: 0.2.37 stays delivered (133,939 B `5fef5730…`). Harness only.

Visual: screenshots read-open 21 frame(s), sha256 51824039bb5d2fb07fe3062f90ae6bf534cde1da01f2d83d26d30920d33e0135, 257e0e7b27baf70cc5ceb84bf30a8536400dfe79377028af79d38ddb5dc802b9, d33ac3fcbb38fbf77a3ab7ebcdaf0a2ec292a8f293752c1cea2bf7f5a60b2cb0, d4a5f6d27ab568b27e161677d8a99b1482e34e0acea3ba000dfba7d5f893b1e8, efb93dd59359f05502c6b71f4239c28b6a8437bdc57f967d08a08f0628c3e05f, c1dc8ed17bb980fdd67f0fe30af40a0bfcc478284b499f193bfbce2bd1228f11, e091be2774ff823eef49b4201cc82937d905d0fbd7d3e9577647e1d28484dd71, e43d85d3299296e9ef1096245e54778d0b6c4c012827d63a52e434cc39c1184b, 4ad98c807e23b187df6c9f23c72dc31f2c082b14b6790d9c2e5564b146c92d3c, 969a63bab161194aadb7e92bbb0e6c6625d5c3be96148c5ce0886f82198ab1cb, 6389204750a5c8bb9c7302bfe07662cbdf6a389bc7c1dd660abc258d4d738e5c, d70d631ba4a4324285e53223b0b8ae53127f05459365aab3253c457f4bc93ced, 3f2403ea7d1eec59689fcdd63c0a3438ba88fc441e330f7fdff9f2f642a4adfe, e30cfde4bd54c710ff6f314cf8a93b50e06501163a643eead8d2ccc0bf2def14, e2421406ef793972b21c1e10bf7c366f0eecaa8cd2e7583c601c0b480bdd9fc8, a93c6a566ca047456dac348baf489630b3392cab985f267148645381ca7f3a20, 7388c378af055b5e9d4beaecc1432d9f3b778649cf942bf95fcc58ab40d40672, 3a50b0b85943e995c43a7038edf9a6e2597101a69fcb83d83e83780a89e9515a, b308ae65227581184a4be2d26350208b6d3a02a028cc278106a69249db5f8ba7, c0c8251d10d14465b239cd243a723f9f3659c5de38e9280c9955efdcb21c8062, dfe9df1ee20274c3183f4871384e27231c644579b19f6c1dd4b263b79eb2a2cf, verdict recorded (AP8: the chat shows the repeated energy fills, `Adv Pump: 1024/1024 FE, tank 512000 mB/512000 mB minecraft:water`, `560, 100, 0 has the following block data: 1` and the same info line again - matches; the pump block itself is not identifiable at that camera distance, so that block read is parsed only; the recurring scenes each match their parsed values with the recorded camera-angle caveats for the pump pockets and the water layer), PNGs deleted

CI: backend=github (ROUTE_BACKEND=github kind=full runner_label=ubuntu-24.04 from `gh-slice.sh route`: GH queued - no eligible provider at the route (github circuit-open from a queue-stalled run, sengi at capacity 8/8, groundbox quota-exhausted, circle token invalid/suspended, cloudflare ineligible for slice kinds); no dispatch ROUTE_DECISION line was printed because admission refused on the open circuit, so run 50962323090 was created with the documented manual `gh workflow run test-pipeline.yml -f selftest_name=AP8` form on the prepare push's head d5ed597, whose push-triggered twin 50961446349 the concurrency group cancelled); single backend: no other backend tried

## Next slice

The pump's placeholder chain cap in game - `soft_chain` (src/runtime.rs:1879-1908) stops at its 4096-cell LIMIT and the AP8 pool left 529 placeholders, well under it, but no in-game leg has ever drained a layer whose placeholder chain is at the cap, so a truncated chain would leave placeholders behind unobserved. Fits the machines tier unchanged. Exact `ctl` assertion: a sealed pool sized just over the limit (e.g. 65 x 65 = 4225 sources, still inside the radius-32 circle? gate it first - the circle holds only ~3217 cells, so a multi-layer sealed pocket through the placeholder flood is needed) drains, and after the finish every placeholder cell reads air while the tank reads its 512,000 mB bound - a named `SELFTEST` flip of the leftover placeholder count fails `EXIT:1`. Gate first: whether a connected placeholder sheet larger than 4096 is constructible inside the pump's range (one layer is capped at ~3217 by the circle, so the flood must span layers through UP), and what upstream `SoftBlock.ChainBreakTask` does at its own limit.

## The placeholder chain cap in game (2026-12-22, version 0.2.38)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus-topup/gate-softchain-cap.txt`, written before the
first edit). Class + tier unchanged: `content` / `machines`. Pin Horizon
`7ec3f5b46c2cd06bff377e8080bffef3e7edff19`. `licence-gate.py quarryplus` exit 0
(LGPL-3.0-only, ported -> dispatchable), `dispatch-gate.py quarryplus` exit 0 (OURS on main ->
Update). Registry at the gate: GitHub `main` head `fe7718a8…` carries 0.2.37 as its newest
quarryplus version (the delivered bytes); **no open quarryplus PR**; 0.2.38 was unused.
Delivered package at the gate: 133,939 B `5fef5730…`; manifest 0.2.37 at the campaign pin.
Jar re-derived from `licence-cache`: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B, 600
entries, `license = "GNU Lesser General Public License v3.0"`, version 21.1.165.

### Gate answers (the brief's questions)

- **Is a connected placeholder sheet > 4096 constructible inside the pump's range?** Yes, in
  several layers. `adv_pump_target` bounds only the horizontal plane (a radius-32 circle, Y
  ignored) and refuses cells below the search's init Y; UP is always searched, so a sealed
  multi-layer pocket drains layer by layer and every drained water cell becomes a
  `quarryplus:soft_block` placeholder, 26-connected across layers. Scene: a sealed
  33 x 33 x 4 pocket = 4,356 sources, farthest corner 16^2 + 16^2 = 512 < 32^2. FE:
  4,356 x 100 = 435,600; the harness recharges 480 x 1024 FE (a full buffer pays ten sources).
- **What does upstream `SoftBlock.ChainBreakTask` do at its limit?** `CHAIN_MAX =
  Short.MAX_VALUE / 2` = 16,383 removed cells per run (SoftBlock.java:23, :83); when the chain
  is bigger it reschedules the remaining frontier 8-30 ticks later with its persistent checked
  set (:70-77, :113), so the full chain is removed - there is no total cap.
- **The port's defect:** `soft_chain` stopped at 4,096 and `remove_leftover` ran once (when
  `finished` flipped), so a 4,356-cell sheet lost 260 placeholders permanently. Fixed here:
  `soft_chain_step` removes at most one budget per tick and the unpaid frontier is saved in
  the block entity (`leftoverX/Y/Z` IntArrays, a `leftoverDone` flag), continuing over ticks.

### Landed subset and recorded deviations

- `runtime::soft_chain` -> `runtime::soft_chain_step(frontier, is_soft, budget) ->
  (removed, next)`: one bounded FIFO run of upstream's chain task returning the unpaid
  frontier. Two unit tests (a 6 x 6 x 6 sheet removed whole across budgeted runs with a
  detached cell untouched; the budget edge, a zero budget and a repeated frontier entry).
- `remove_leftover` (src/lib.rs) is resumable: it seeds from the first placeholder in the pump
  column, runs one 4,096-cell step per tick while finished, saves the frontier, keeps a cell
  the level refuses in the frontier, and marks `leftoverDone` when the chain is exhausted.
  Glue test `the_leftover_frontier_round_trips_through_the_saved_compound` pins the IntArray
  round trip and the key removal.
- Deviations: the per-tick budget is 4,096 where upstream removes up to 16,383 per delayed run
  (pacing only - the chain is never truncated); the frontier lives in NBT so it survives a
  restart where upstream's in-memory task would not.
- `tools/e2e.sh` **Phase AP9** at 600,100,0 and the named inversion `SELFTEST=AP9` (or
  `SELFTEST_AP9=1`), plus one more `ctl screenshot` (`adv-pump-chaincap.png`) in the same
  default leg. The AQ phase now teleports the player to its site before its fills (after AP9
  the player stood ~200 blocks away and the AQ chunks were unloaded; measured in run
  50984735724).

### Evidence (0.2.38, 136,088 B, sha256 a8cf738a0817559fc6beed93738f695d8784d378dadca1892a975e7835ab04bc, two builds byte-identical)

TDD red first hosted: run **50979192616** - `fmt EXIT:0`, `unit.log EXIT:101` with exactly the
new tests' missing symbols (5 x `E0425 soft_chain_step`, 3 x `read_leftover`, 2 x
`write_leftover`), the e2e job skipped by `needs: ladder`.

Named intermediates, not green claims: **50976752649** fmt-only red (the `let inside` line);
**50981595701**, **50982300990**, **50982954600** and **50984005665** further fmt-only reds
(the assert layout class, each applied from rustfmt's own diff); **50982954600** also reached
the unit step once, `fmt EXIT:0` then unit FAILED, 136 passed / 2 failed: the new tests'
predicates did not model the world - a removed placeholder reads air - so the tests were
corrected, the rule was not weakened. Those intermediates ran on Sengi-managed GitHub runners
(the availability router's choice at those moments); every recorded leg below is GitHub-hosted
`ubuntu-24.04`. **50984735724** was the first full e2e: ladder 138 passed, package
`a8cf738a…`, AP9 itself PASS, but the run failed at the later AQ phase ("no face of block
[400, 100, 0] is visible") because the AQ chunks were unloaded while the player stood at
AP9's site - the harness now teleports there first, assertions unchanged.

Green on the final bytes, hosted run **50988641112** (push-triggered on
`test/github-actions-quarryplus` head `e9b63806`; the dispatch route printed
`ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04` and `gh-slice.sh dispatch`
resolved this push run of the same sha, so the push run was the run):
- ladder: `fmt EXIT:0`, `cargo test` -> **138 passed** (135 baseline + 3 new), `clippy EXIT:0`,
  0 warnings.
- package: two builds byte-identical (`BUILD_CMP=identical`, `BUILD1_SHA256 =
  BUILD2_SHA256 = a8cf738a…`), `CHECK_EXIT=0`, `FITS_EXIT=0` (`7ec3f5b made for`);
  **136,088 B** `a8cf738a…` deployed by `gh-slice.sh mirror` (`package-deployed.txt`).
- in-game default **PASS + EXIT:0**, Phase AP9 exact: `tank 512000 mB; finished flag 1;
  leftover walk done 1`, `adv pump info(600,100,0): Adv Pump: 1024/1024 FE, tank 512000 mB/512000 mB
  minecraft:water`, `12 sampled cells over the four layers; leftover placeholders: 0`.
- inverted `SELFTEST=1` leg (the generic X flip) **FAIL + EXIT:1**.

AP9 family inversion: run **50994238151** (`gh workflow run test-pipeline.yml -f
selftest_name=AP9`, the documented manual form: `gh-slice.sh dispatch` re-resolves the
completed push run of the same sha): ladder 138 passed; default leg **PASS + EXIT:0**;
inverted AP9 leg **FAIL + EXIT:1**: `(selftest: must fail): asserting every sampled cell is
still a placeholder` -> `FAIL: the sampled leftover count is 0, expected 12 (selftest flip)`.

### Screens

`SHOT_GATE=PASS frames=22` on 50988641112 and again on 50994238151; all 44 frames were
read-open against their parsed values (adv-pump-chaincap - the new one - shows the repeated
energy fills, `Adv Pump: 1024/1024 FE, tank 512000 mB/512000 mB minecraft:water`,
`600, 100, 0 has the following block data: 1` twice and the info line again; each recurring
scene matched with the recorded camera-angle caveats for the pump pockets, the cauldron
levels and the water layer below the glass). Verdicts
`ports/_shared/evidence/quarryplus/shots-verdict-50988641112.txt` and
`-50994238151.txt`; manifests `shots-<runid>/shots-manifest.txt`; PNGs deleted.

### Coverage

| Family | Verdict |
|---|---|
| a placeholder chain past the old 4,096 cap removed whole | tested (AP9: 4,356-cell sheet, 12 samples air, leftoverDone 1) |
| the chain continues across ticks from the saved frontier | tested (AP9: 4,356 cells in two bounded steps; unit test on the step function) |
| a detached placeholder is not reached | unit test |
| the frontier survives save/load (NBT round trip) | glue test |
| a cell the level refuses stays in the frontier | unit-shaped; not exercised in game |
| upstream's 16,383-per-run batch vs the port's 4,096 budget | recorded deviation (pacing) |

### Changelog for 0.2.38

> The advanced pump's leftover placeholder chain is no longer truncated: it is removed in
> bounded steps (4,096 cells per tick) with the unpaid frontier saved in the block entity, as
> upstream reschedules its SoftBlock.ChainBreakTask after CHAIN_MAX cells. A chain of any
> size is removed whole.

Visual: screenshots read-open 22 frame(s), sha256 95d965f457a4acbbbb3f33b5a05a162e69c5ee8fbdad3aed0357f664853880a4, ab1c30b0305469628af7a9885622184430a42cea397e4cd40dc985d778d600c4, a4f274381019ef631b19f5cf4cac690a5c21bf33a7aa1928d88a2693a1393b07, 60aa5fbc4da93f988711fce78a2bcbc8485be825e744522900e27c085940d6d9, de4bbd5b2b2b9d7d4cb09a4a88a7f76484e6ded77aa9f98665f149a62a2884f7, 1edb0c779aa2977c40504748744116e29a89860dd99b14ef7b9f853e913985e7, 5d33f5c7fa9e5b21486989a545b84c210cc4fda627f4f3b1684cbd42855463bd, a796b0e538afaed38fef9adb25b10373b78423cef5f0c5578e7158a432a7716a, 129bc25340d0f17f001ebbec62c5427ba1e3bc89afc395fb21c51f2384ba61be, c438b922ca97b830578a6cc4b97fcd5523d91a3e50c8d58fcacc764173811d1d, 7abbfc3f658693bbd9af31a0decd9f2f28ca32872d1a5e6aa4e7ad69744f2534, cd280918676a825dc37a5fb04034e364fbb3cf408c45222d6f168288853830e3, ff5ad2f60e1266deb780ac21f7ccddc2a705b25daa3e05ce4f5597f55013fbaa, dcaf8ef2b01576c2300f1c8a646f3037fd4695e1d7cfb2b1cf7188e65de12761, 91931c716a645b2825772407dc25b8a0fc817c024de3f7e184739f1099d84f8f, ade5d15fd8a248e5eedd9fb3f259e49a7568efa4fe025ae41f21f6d7f09d4604, ace1e0950b589bb161d67b6e56fbd630082e1e03681673fdd2d3048b073759ae, 06c4e3ec93f3383038695f614c4d2459050c1d7dc438960bc675a6f4ff5dcc07, 9b403c4506007dd68fa540e28d87711a601dea21906b4262eb002f63c86ac826, 3192bcec83989c69ddcc8eb0ad7f8339d565a87ac9e3a427e787e99921f4b117, 3b6d72a23157113b83e641e6929ef856e6f5236034991c31660b99bba06fe37a, 3d9e2c7a9b9c190b5dbbd3c02fbeed07cd93f62db5791b08b1371cbb5bbd4ec0 (the 22 of run 50988641112; run 50994238151's 22 are in shots-verdict-50994238151.txt), verdict recorded (each frame matched its parsed values), PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04; the push-triggered twin 50988641112 was the green run because gh-slice.sh dispatch resolves an existing push run of the same sha, and the AP9 inversion 50994238151 was created with the documented manual gh workflow run form `-f selftest_name=AP9`); single backend: no other backend tried

## Next slice

The chain break on any placeholder removal in game - upstream `SoftBlock.onRemove`
(SoftBlock.java:49-57) schedules `ChainBreakTask` whenever a soft block is removed by anything (a
player breaking one placeholder, an explosion, another machine), while this port removes the
chain only from the pump's own leftover path (`remove_leftover`). Fits the machines tier
unchanged. Exact `ctl` assertion: drain a sealed pocket so a connected placeholder sheet is left
(the AP3/AP8 shape), break one placeholder cell with `ctl break`, and read every sampled sheet
cell air afterwards (the chain broke from the player's removal) with a named `SELFTEST` flip of
the removed count failing `EXIT:1`. Gate first: the pin's block-removal listener surface for a
content block (a `block_broken`-style hook carrying the position) and whether a player break
reaches it before the block is gone; if the surface is absent, record `blocked(<symbol>)` with
the grep evidence.

## Placeholder chain break on a player's removal (2026-12-22, version 0.2.39)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus-topup/gate-chainbreak.txt`, written before the
first edit). Class + tier unchanged: `content` / `machines`. Pin Horizon
`7ec3f5b46c2cd06bff377e8080bffef3e7edff19`. `licence-gate.py quarryplus` exit 0 (LGPL-3.0-only,
ported -> dispatchable), `dispatch-gate.py quarryplus` exit 0 (OURS on main -> Update). Registry:
GitHub `main` newest **0.2.37**; no open PR on `AdLf0208/quarryplus` (`gh pr list --state open` ->
[]); 0.2.38 is queued for publication and this slice never touches it; **0.2.39 was unused**.
Delivered package at the gate: 136,088 B
`a8cf738a0817559fc6beed93738f695d8784d378dadca1892a975e7835ab04bc`; manifest 0.2.38 at the
campaign pin. Jar re-derived from `licence-cache`: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B,
600 entries, `license = "GNU Lesser General Public License v3.0"`, version 21.1.165.

Upstream (`SoftBlock.java` at v21.1.165, commit `42d30e43…`, read from
`ports/_shared/upstream/quarryplus`, behaviour analysis only, no Java translated): `:43-51
onRemove` - when the state's block differs from the new state's block (a removal included), not
already breaking and server side, `ChainBreakTask.schedule(world, [pos], …, Predicate.isEqual(this))`;
`:83 CHAIN_MAX = Short.MAX_VALUE / 2`; `:100-119` the task examines the removed cell's 26
neighbours once (the cell itself is already gone) and then continues through soft cells only,
removing up to CHAIN_MAX per delayed run and rescheduling the rest with its persistent checked set.

### Gate answer (the brief's question - the pin's block-removal listener surface)

- `Hooks::player_destroyed_block` **exists** (`hooks/player_destroyed_block.rs`; side server,
  contract listen). Its event is `PlayerDestroyedBlockEvent { pos, state, block_entity }`
  (`generated/mod_api_generated.rs:19378-19386`); the doc says it fires after the break removed the
  block and that "The level is writable." The pin's own tests assert the acting player is
  available in it (`host.players().acting_player()`) and write blocks from it.
- `BlockPart::remove_block` **exists** (contract replace, scope block): asked while the block is
  removed, but "The level is read-only during this call."
- `BlockPart::affect_neighbors_after_removal` **exists**: answered after the removal, but it
  "cannot write blocks or spawn entities."
- No hook is literally named `block_broken`.

Verdict: **not blocked**. The player-removal leg is expressible through
`player_destroyed_block`. Level-side removals (an explosion, another machine's `setBlock`) have
no writable post-removal surface at this pin - a recorded deviation, with the hooks above as the
evidence.

### Landed subset and recorded deviations

- Pure rules (`runtime`): `state_block_name` (the block id of a serialized state before its
  properties) and `soft_chain_all(seed, is_soft, budget)` - upstream's `ChainBreakTask` run to its
  end: the removed seed's 26 neighbours are the first candidates, then `soft_chain_step` repeated
  until no frontier remains. `soft_neighbours` is the shared 26-offset set, also used by
  `soft_chain_step`. Two unit tests (the whole sheet after a removal is removed across budgeted
  runs while a detached cell stays; a state name is read before its properties).
- Glue (`Hooks::player_destroyed_block` in `src/lib.rs`): when the removed state is
  `quarryplus:soft_block`, the acting player's level is read and every cell of the chain is removed
  with `LevelRef::remove_block(…, false)` (vanilla's `Level.removeBlock`, as upstream's
  `level.removeBlock(p, false)`).
- **A measured rule defect, fixed while proving it:** the first hosted e2e (run 51019285112)
  broke one cell and left 26, because `soft_chain_step` expands only from soft cells and the seed
  is already gone. `soft_chain_all` now seeds from the removed cell's neighbours, exactly as
  upstream's task examines them; the pump's leftover path is unchanged (its frontier cells are
  soft).
- Deviations: upstream removes at most 16,383 cells per delayed run and reschedules; the port
  runs every batch in the one hook call (4,096 per step) because a broken cell has no block entity
  to persist a frontier in - pacing only, no truncation. Level-side removals are not heard (the
  surface above).

### Evidence (0.2.39, 137,912 B, sha256 `2debbf73627c52a5f68d8d9aa1ae4114d64b56f5a9fd88404c7d916d61895536`, two builds byte-identical)

TDD red first hosted: run **51006284592** - `fmt EXIT:0`, `unit.log EXIT:101` with exactly
4 x `E0425` (`soft_chain_all` x2, `state_block_name` x2), the e2e job skipped by `needs: ladder`.
(Run 51005500130 before it was a fmt-only red and is not the recorded red.)

In-game reds on the way, each a measured harness or rule defect, none a green claim:
**51008462705** - the break was out of reach (the command tp alone left the player 20 blocks
away; fixed with Phase S's double teleport); **51014847658** - the raycast was blocked by the
sheet itself (the centre cell is enclosed; the break now targets the near-face cell 641,100,1);
**51019285112** - the break succeeded but 26 placeholders stayed: the rule defect above. The
correction was test-first: red **51023373379** (`E0308` on the new seed signature), then the
implementation.

Green on the final bytes, hosted run **51024443655** (push-triggered on
`test/github-actions-quarryplus` head `b8e19cd4`, GitHub-hosted `ubuntu-24.04`; the dispatch
admission was refused on a GitHub queue backlog, so the prepare push's run was the run):
- ladder: `fmt EXIT:0`, `cargo test` -> **140 passed** (138 baseline + the two new/rewritten
  runtime tests), `clippy EXIT:0`, 0 warnings.
- package: two builds byte-identical (`BUILD1_SHA256 = BUILD2_SHA256 = 2debbf73…`),
  `CHECK_EXIT=0`, `FITS_EXIT=0` (`7ec3f5b made for`); **137,912 B** `2debbf73…` deployed by
  `gh-slice.sh mirror` (`package-deployed.txt`, `HOSTED_MANIFEST_SHA256` equal).
- in-game default **PASS + EXIT:0**, Phase AP10 exact: `broke one of 27 sheet cells; placeholders
  left: 0; detached cell: quarryplus:soft_block`.
- inverted `SELFTEST=1` leg (the generic X flip) **FAIL + EXIT:1**.

AP10 family inversion: run **51033989713** (`gh workflow run test-pipeline.yml -f
selftest_name=AP10`, branch head `5a72da49`; the summary-echo push between it and the green run
changed only `tools/e2e.sh`, so the package is the same 137,912 B `2debbf73…`, rebuilt and
redeployed by this run): default leg **PASS + EXIT:0** (carrying the updated PASS summary);
inverted AP10 leg **FAIL + EXIT:1**: `(selftest: must fail): asserting the whole sheet is still
there` -> `FAIL: the sampled leftover count is 0, expected 27 (selftest flip)`.

### Coverage

| Family | Verdict |
|---|---|
| a player's removal of one placeholder removes its 26-connected chain | tested (Phase AP10: all 27 cells air) |
| a detached placeholder is not reached | tested (AP10: 646,100,0 stays quarryplus:soft_block) |
| the walk seeds from the removed cell's neighbours | unit-tested; measured in game (run 51019285112 before the fix) |
| the chain continues across budgeted steps | unit-tested (6 x 6 x 6 sheet at budget 37) |
| a level-side removal (explosion, another machine) | not ported - no writable post-removal surface at this pin (recorded) |
| the pump's own leftover walk | unchanged (AP9 exact in this run) |

### Changelog for 0.2.39

> Placeholder chain break on a player's removal: breaking one `quarryplus:soft_block` now removes
> its whole 26-connected chain in bounded steps, as upstream's `SoftBlock.onRemove` schedules
> `ChainBreakTask` - the walk starts from the removed cell's neighbours, exactly as upstream's
> task. A level-side removal (an explosion, another machine's write) is not heard: the pin has no
> writable post-removal surface for it.

Visual: screenshots read-open 23 frame(s) (+23 on the inversion run), sha256 77e9941ba2d1ebf5115187c607341a14d67b846cc0821cf052f885909aa91c29, 57a8ff26523d7dbcda1fdac7ddf9cd71ccd86e3f5a5e295ad8c1ad68e04d3df1, … (all 23 in shots-51024443655/shots-manifest.txt; the inversion run's in shots-51033989713/shots-manifest.txt), verdict recorded (every frame read-open against its parsed values - the AP10 frame shows the phase's chat sequence and the sheet is not identifiable at that camera distance, so the chain verdict is the parsed log line; the pump, marker, menu and advanced-machine readouts matched exactly, with the recorded camera-angle caveats for the pump pockets, the cauldron levels, the lava cell and the water layer below the glass), PNGs deleted

CI: backend=github (the GitHub Actions workflow on AdLf0208/quarryplus: the recorded green run 51024443655 and the AP10 inversion 51033989713 ran GitHub-hosted ubuntu-24.04 - ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04 - while the two intermediate Sengi-managed runs 51014847658/51019285112 were the same workflow on Sengi runners; admission was refused on a GitHub queue backlog so the prepare push's run was the green, and the inversion was created with the documented manual gh workflow run form `-f selftest_name=AP10`); single backend: no other backend tried

## Next slice

The advanced pump's `searchDownward` in game - the 0.2.29 coverage row `searchDownward | unit only
(not exercised in game)`: the flood's downward branch (src/runtime.rs:1794-1800, read from the
`searchDownward` switch at src/lib.rs:1996) has no in-game leg. Fits the machines tier unchanged.
Exact `ctl` assertion: at a fresh pump site, a sealed pocket with a water layer at the pump's
search layer and one more water layer directly below it; with `/quarryplus advpump 0 0 0 <pos>`
the below layer stays `minecraft:water` and the tank reads one bucket, with `/quarryplus advpump
0 0 1 <pos>` the below layer drains too and the tank reads two buckets for two sources' 200 FE,
and a named `SELFTEST` flip of the second bucket fails `EXIT:1`. Gate first: upstream
`AdvPumpTarget`'s exact downward rule (when the flag allows the flood to step DOWN and how it
interacts with the layer descent) so the scene's two layers are not drained by the normal
descent instead.

## Advanced pump searchDownward in game + the c666da0 re-cut (2026-12-23, version 0.2.40)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus-topup/gate-searchdownward.txt`, written before the
first edit; the c666da0 re-gate appended there). Class + tier unchanged: `content` / `machines`. Pin
Horizon `c666da0ce8ba97d5542e9d321d40f9df10455e29` + mixins
`4b21053b491513f3991272cca1898e39889de06c`, launcher 0.2.114, game 26.3. `licence-gate.py
quarryplus` exit 0 (LGPL-3.0-only, ported -> dispatchable), `dispatch-gate.py quarryplus` exit 0
(OURS on main -> Update). Registry main: 0.2.39 newest (owners ["AdLf0208"]); no open quarryplus PR.
Pre-slice delivered package: 137,912 B `2debbf73627c52a5f68d8d9aa1ae4114d64b56f5a9fd88404c7d916d61895536`
(0.2.39); manifest 0.2.39 at the retired pin. Jar re-derived from `licence-cache`: sha1
`52ab6b6ea613a3aee334215391fee53aab359a04`, LGPL-3.0-only, unchanged.

### The gate question: upstream AdvPumpTarget's exact downward rule

Read from `AdvPumpTarget.java` at v21.1.165 (behaviour analysis only, no Java translated):
`DIRECTIONS_UP_ONLY = EnumSet.of(NORTH, SOUTH, WEST, EAST, UP)`; `DIRECTIONS_UP_AND_DOWN =
EnumSet.allOf(Direction.class)` (DOWN only when `searchDownward`); every neighbour is filtered by
`p.getY() >= floorY` with `floorY = initPos.getY()` - the search layer's own Y - and `drainOnce`
descends with `currentY -= 1` independently of the switch. **Answer:** DOWN is legal only from cells
at Y > floorY, which the flood reaches by stepping UP first, so the flood never leaves the search
layer downward. The brief template's literal scene (a water layer at the search layer plus one
directly below) cannot distinguish the switch - the normal descent drains the below layer either
way. The distinguishing scene is a same-layer pocket behind a stone wall, bridged through
placeholders in the layer above: with the switch off the far water stays, with it on the DOWN step
from the layer above reaches it. The unit test `the_adv_pump_target_steps_down_only_when_asked`
models exactly this stair.

### What changed

- `tools/e2e.sh`: **Phase AP11** at (680,100,0) switch off and (700,100,0) switch on - a sealed
  stone box with one water source in the search layer (y=99), a stone wall beside it, a soft-block
  bridge at y=100 over the wall, and a second water source behind the wall (x+2, y=99). Asserted:
  `wall minecraft:stone; far water: switch off 'minecraft:water', on 'minecraft:air'; tank off
  1000 mB (energy 924 FE), on 2000 mB (energy 824 FE)` - i.e. the DOWN step from the layer above is
  the only route to the far source, and it drains (with its 100 FE) only when `searchDownward` is
  on. One `ctl screenshot` (`adv-pump-searchdown.png`) in the same default leg. Named inversion
  `SELFTEST=AP11` (or `SELFTEST_AP11=1`) asserts the switch-on pump stored one bucket and must fail.
- `src/lib.rs`, the c666da0 migration (the compile red below): `ModEnergyBuffer` and `ModContainer`
  gained `facing: Option<String>` - declared `None` (world-fixed) because both are side-agnostic
  handlers (every face carries the same entries), so turning them with the block state could not
  change behaviour; `Screen.slots` now carries `ScreenSlot { position, no_item_icon }` - mapped with
  `no_item_icon: None` (upstream's `Slot.getNoItemIcon` is not set for the module grid); and
  `PlacementContext.yaw` moved into `PlacementSource` - a `placement_yaw` helper returns the
  player's yaw and 0.0 for a directional placer (upstream `BlockPlaceContext.getHorizontalDirection`
  reads north when there is no player, the old yaw-0 behaviour).
- `horizon-mod.toml`/`Cargo.toml`/README: **0.2.40**; `[native] horizon = c666da0…`, `mixins =
  4b21053b…` (via `ports/tools/repin-port.sh quarryplus --apply`, which also staged
  `.horizon/sdk/` from `ports/_shared/sdk/c666da0/`); `tools/e2e.sh` `PIN_BIN` re-pointed to
  `ports/_shared/bin/horizon-c666da0`. The re-cut is a required product change (the pin is part of
  the package bytes), hence the version bump.
- No unit test added: the searchDownward rule is already unit-tested (the stair test above), so a
  new test would pass immediately - not a TDD red, and an unproven red is never claimed (the
  0.2.37/0.2.38 coverage-only precedent).

### Evidence (0.2.40, 138,795 B, sha256 `6b80d778c1ce94dd86a1fc506d3439f5b8d4c0923d86e1c03a9fa2db0c1e0bf0`, two builds byte-identical)

TDD red (the c666da0 migration), hosted run **51341901874** (`test/github-actions-quarryplus`
push): `fmt EXIT:0`, `unit.log EXIT:101` with exactly 7 errors - `E0063` missing field `facing` in
`ModEnergyBuffer` x3 and `ModContainer` x1, `E0277` `Vec<Option<ScreenSlot>>` from
`Option<[f32; 2]>` at the screen layout, `E0609` no field `yaw` on `&PlacementContext` x2 - and the
e2e job skipped by `needs: ladder`.

Green on the final bytes, hosted run **51343677551** (push, head `b9ae0566`, GitHub-hosted
`ubuntu-24.04`):
- ladder: `fmt EXIT:0`, `cargo test` -> **140 passed** (unchanged baseline), `clippy EXIT:0`,
  0 warnings.
- package: two builds byte-identical (`BUILD_CMP=identical`, `BUILD1_SHA256 = BUILD2_SHA256 =
  6b80d778…`), `CHECK_EXIT=0`, `FITS_EXIT=0` (`c666da0 made for`); **138,795 B** `6b80d778…`
  deployed by `gh-slice.sh mirror` (`package-deployed.txt`).
- in-game default **PASS + EXIT:0**, Phase AP11 exact: `wall minecraft:stone; far water: switch off
  'minecraft:water', on 'minecraft:air'; tank off 1000 mB (energy 924 FE), on 2000 mB (energy 824
  FE)`; the PASS summary carries "the advanced pump's searchDownward switch gated the DOWN step of
  its layer flood (off: the far same-layer water stayed and the tank read one bucket; on: the DOWN
  step from the layer above drained it and the tank read two)".
- inverted `SELFTEST=1` leg (the generic X flip) **FAIL + EXIT:1**: `FAIL: the tank holds 1000 mB
  from the picked-up slab, expected 0 (selftest flip)`.
- `SHOT_GATE=PASS frames=24`.

AP11 family inversion: run **51349514906** (`gh workflow run test-pipeline.yml -f
selftest_name=AP11`, same head `b9ae0566`): default leg **PASS + EXIT:0**; inverted AP11 leg
**FAIL + EXIT:1**: `(selftest: must fail): asserting the switch-on pump stored one bucket` ->
`FAIL: the switch-on pump tank holds 2000 mB, expected 1000 (selftest flip)`.

Earlier at the retired pin (7ec3f5b), the first AP11 capture was green in run 51232045262, and the
AP11 inversion dispatch 51312270218 failed at install (`error: nightly-2026-12-13-7ec3f5b has no
build for this platform`) - an infrastructure failure, not a slice result.

### Coverage

| Family | Verdict |
|---|---|
| searchDownward gates the DOWN step of the layer flood | tested (AP11: off keeps the far water and one bucket; on drains it and two buckets) |
| DOWN never leaves the search layer below its init Y | tested by the scene's shape (the far water is re-entered from the layer above) + unit |
| fail-capability of the switch-on bucket | tested (`SELFTEST=AP11` FAIL + EXIT:1, run 51349514906) |
| the c666da0 migration (`facing` fields, `ScreenSlot`, placement yaw) | tested (ladder 140 passed + full e2e PASS) |

The 0.2.29 row `searchDownward | unit only (not exercised in game)` is now **tested (AP11)**, and
that section's deviation ("`searchDownward` is implemented ... but not exercised in game") is
closed.

### Changelog for 0.2.40

> Re-cut to Horizon `c666da0` + horizon-mixins `4b21053b` (launcher 0.2.114): the SDK's
> `ModEnergyBuffer`/`ModContainer` gained a `facing` property (declared world-fixed), the screen
> slots carry `ScreenSlot { position, no_item_icon }`, and the placement yaw moved into
> `PlacementSource` - no behaviour change. The advanced pump's `searchDownward` switch is now
> exercised in game: a same-layer pocket bridged above a stone wall drains only with the switch on.

Visual: screenshots read-open 24 frame(s) (+24 on the inversion run), sha256 1c5076cddfb422401afb932bc2e5c1fb120d369033954700d14e978e01460686, 0f19d2be8bcfb74fe413ac7635d9598ce0b0254a19fdaf2d2c4d0ff1f422b5fc, … (all 24 in shots-51343677551/shots-manifest.txt, the inversion run's in shots-51349514906/shots-manifest.txt; per-frame verdicts in shots-verdict-51343677551.txt and shots-verdict-51349514906.txt), verdict recorded (every frame read-open against its parsed values - the AP11 frames show the switch-off/on chat values 1000 vs 2000 mB and 924 vs 824 FE; the far water cell is not identifiable at that camera distance, so its water-vs-air verdict is the parsed block read; the pump, marker, menu and advanced-machine readouts matched exactly, with the recorded camera-angle caveats for the pump pockets, the cauldron levels and the water layer below the glass), PNGs deleted

CI: backend=github (the GitHub Actions workflow on AdLf0208/quarryplus: the red 51341901874, the green 51343677551 and the AP11 inversion 51349514906 all ran GitHub-hosted ubuntu-24.04 - ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04 for the slice; the inversion was created with the documented manual gh workflow run form `-f selftest_name=AP11`); single backend: no other backend tried

## Next slice

The advanced pump's top-outside-in drain order in game - the 0.2.29 coverage row
`top-outside-in sort | unit only`: the sort (`pump_order`, src/runtime.rs) has no in-game leg. Fits
the machines tier unchanged. Exact `ctl` assertion: at a fresh pump site, two connected water
sources at different Y (one in the search layer, one above it), fed exactly 100 FE - the higher
source drains first (its cell reads air, the lower stays `minecraft:water`, the tank 1000 mB), and a
named `SELFTEST` flip asserting the lower source drained first fails `EXIT:1`. Gate first: that the
UP step reaches the higher source before the one-FE budget runs out and that a second source is
reachable from the first without extra FE.

## Advanced pump top-outside-in drain order in game (2026-12-23, coverage-only - version 0.2.40 unchanged)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus-topup/gate-topoutin.txt`, written before the first edit). Class + tier unchanged: `content` / `machines`. Pin Horizon `c666da0ce8ba97d5542e9d321d40f9df10455e29` + mixins `4b21053b491513f3991272cca1898e39889de06c`, launcher 0.2.114, game 26.3. `licence-gate.py quarryplus` exit 0 (LGPL-3.0-only, ported -> dispatchable), `dispatch-gate.py quarryplus` exit 0 (OURS on main -> Update). Registry: GitHub `main` newest **0.2.40** (PR #3750 merged), owners ["AdLf0208"]; **no open PR** on the registry or on `AdLf0208/quarryplus`; **0.2.41 unused**, no bump planned (coverage-only). Delivered package at the gate: 138,795 B `6b80d778c1ce94dd86a1fc506d3439f5b8d4c0923d86e1c03a9fa2db0c1e0bf0`; manifest 0.2.40 at the campaign pin. Jar re-derived from `licence-cache`: sha1 `52ab6b6e…`, sha256 `6d3f8b43…`, 739,879 B, 600 entries, `license = "GNU Lesser General Public License v3.0"`.

### Gate answer (the brief's question)

`AdvPumpTarget.getTarget` (v21.1.165, commit `42d30e43…`) builds the WHOLE layer flood and sorts it (`:76-77`: Y descending, then Manhattan from the init descending) before returning; `AdvPumpEntity.drainOnce:89` obtains that list and only then walks it (`:93-96`), and a source the buffer cannot pay returns `NOT_ENOUGH_ENERGY` (`:138`) and breaks the walk. The UP step (`:85` always includes `Direction.UP`) therefore reaches the higher source before any FE is spent - the one-source budget can only limit how many of the sorted list drain. The port has the same shape (`src/runtime.rs:1849` sorts at the end of `adv_pump_target`; `src/lib.rs:2033-2046` walks and breaks), and `pump_order` (`:1784-1789`) is the same comparator plus a deterministic x/z tie-break.

### What changed

- `tools/e2e.sh`: new **Phase AP12** at (720,100,0) - a sealed stone box with the init cell `quarryplus:soft_block` at 720,99,0, one water source in the search layer at 721,99,0 and one above it at 721,100,0, two glass windows, fed **exactly 100 FE**. Asserted: `/quarryplus info` reads `Adv Pump: 0/1024 FE, tank 1000 mB/512000 mB minecraft:water`; the higher cell reads `quarryplus:soft_block` (drained); the lower cell stays `minecraft:water`. The named inversion `SELFTEST=AP12` (or `SELFTEST_AP12=1`) asserts the lower source drained first and must fail. One more `ctl screenshot` (`adv-pump-topoutin.png`) in the same default leg; header and PASS summary updated.
- No `src/` change and no unit test: the rule is already implemented and unit-tested (`the_adv_pump_target_sorts_top_outside_in` asserts "the upper cell comes first"), so a new test of it would pass immediately - not a TDD red, and an unproven red is never claimed (the Phase Z / AA / AF2 / AP4 precedent). The fail-capability proof is the AP12 inversion.
- No product bytes changed: `tools/` is not packed, so the delivered package is unchanged.

### Brief correction (the artefact wins)

The brief's in-game contract said the higher source's cell reads **air**. With a one-source budget the pump never finishes: the lower source keeps the layer non-empty and `can_work` is false at 0 FE, so the descent and the leftover-placeholder cleanup (`src/lib.rs:2072-2105`) never run. The drained water cell therefore reads the water family's placeholder **`quarryplus:soft_block`** - which is the measured proof of the drain - and the phase asserts exactly that.

### Evidence (0.2.40 unchanged, 138,795 B sha256 `6b80d778…`)

Green on the final bytes, hosted run **51391521915** (`test/github-actions-quarryplus` head `498baf5`, GitHub-hosted `ubuntu-24.04`; `ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04`, admission `github-ok (running 14/20 queued 0/20)`):
- ladder: `fmt EXIT:0`, `cargo test` -> **140 passed** (unchanged baseline - no new test), `clippy EXIT:0`, 0 warnings.
- package: two builds byte-identical (`BUILD_CMP=identical`, `BUILD1_SHA256 = BUILD2_SHA256 = 6b80d778…`), `CHECK_EXIT=0`, `FITS_EXIT=0` (`c666da0 made for`); **138,795 B** `6b80d778…` deployed by `gh-slice.sh mirror` (`package-deployed.txt`).
- in-game default **PASS + EXIT:0**, Phase AP12 exact: `adv pump info(720,100,0): Adv Pump: 0/1024 FE, tank 1000 mB/512000 mB minecraft:water`; `higher source cell: 'quarryplus:soft_block'; lower source cell: 'minecraft:water'`.
- inverted `SELFTEST=1` leg (the generic X flip) **FAIL + EXIT:1**.

AP12 family inversion, run **51400782468** (`gh workflow run test-pipeline.yml -f selftest_name=AP12`, same branch head `498baf5`): default leg **PASS + EXIT:0**; inverted leg **FAIL + EXIT:1**: `(selftest: must fail): asserting the lower source drained first` -> `FAIL: the lower source is still minecraft:water, expected it drained first (selftest flip)`.

### Screens

`SHOT_GATE=PASS frames=25` on each of 51391521915 and 51400782468; all **50** frames were read-open against their parsed values (the two runs show the same scenes with a different player name). The new `adv-pump-topoutin.png` shows the chat `Adv Pump energy set to 100/1024 FE.` and `Adv Pump: 0/1024 FE, tank 1000 mB/512000 mB minecraft:water` - matching AP12's parsed assertion; the sealed pocket is not identifiable from outside, so the two cell reads are parsed only. Recorded camera-angle caveats as before (the pump pockets, the water layer below the glass, the adv-quarry machine textures, the cauldron levels, the lava cell, the damming frame cells). Verdicts `ports/_shared/evidence/quarryplus/shots-verdict-51391521915.txt` and `-51400782468.txt`; manifests `shots-<runid>/shots-manifest.txt`; PNGs deleted.

### Coverage

| Family | Verdict |
|---|---|
| top-outside-in drain order in game (higher source first under a one-source budget) | tested (AP12: higher cell placeholder, lower water, tank 1000 mB, 0 FE) |
| one-source budget does not cut the search short | tested by the scene's shape (the UP-reached cell is in the sorted list) + the 4-hash-order-independent unit test |
| fail-capability of the order | tested (`SELFTEST=AP12` FAIL + EXIT:1, run 51400782468) |
| exact comparator parity with upstream | unit (`the_adv_pump_target_sorts_top_outside_in`); upstream read `AdvPumpTarget.java:76-77` |

The 0.2.29 row `top-outside-in sort | unit only` is now **tested** (AP12).

### Changelog

No product change: 0.2.40 stays delivered (138,795 B `6b80d778…`). Harness only.

Visual: screenshots read-open 50 frame(s) (25 green + 25 inversion), sha256 7f42807c1f91838233a89318134bc1fcf780161972071c7e58e237c6fce9db42, 66f4d7ebbd7b9e6dc2d588555747e6d9cecba952a81fba444c9477bed117e17a, 74304450407216d79022038ee50e17983ae17108589b942f2349d35ad07dd4a1, a7a33322d16dbe40515895158f999f60baf7a2b6047e507b74b47d631f41ccbe, 43719c4d178358b94737aec2f8087980c30a573cd333cdb741b52012ee42f58d, c05ebcc4772863bbce0c8c0e6c56948c5b21b1534f427c502807e2febbce8f67, c98c98da8eb5228e5bba4b1f4f16fbda08f19b774c06fe4c459837de4f785f93, afa4b039ee7040db800c965412f7195c1e465405ff22280be7459121d0a183e1, 7695bd31e72e2eb6d9ca3075687a1d06d99adfc31be1886fbc68285c4f327cac, 99c2a21e20b5bd20f8279632a53e08f98ecbf979fa3264a289463c0a8ca391a9, 897a8f4b00d5c2a91fc9cd52f73adf996ad440c4312b4a6d4d30ad2f0fc08805, a9aea2c2de08d69426ec29747a4d7fec6b436c8e7ee5e2123f954872038152c5, 1f68f014e5e438b03b5e5b5c7780d982c74f1a7bd2642c632a94f431d427d7ef, a112b0baa480b1073efd72531c18dea5791aaf465c2035a1bdbd9580443b8c0c, ab9b32d85e68cbdfed5d7ee4dc60e63a32b53fd5acf3669f4cbee9a795f0d73c, 446a515b2bee40192975cb9a36aa94dd316bf56ce9989c82ca50b7ad821eddc6, 3bbdfc76606b92b3d45ed7f16bbf00869b5e3b991feeef77d2b9d6f82e5f282f, 1e8ed2d18971210456768b0e079435c3ff8fe6a3fad044c0b9caa9d9cdae9df0, b5a9b4fe1a486252d820b6671cb624d9b98694c0054b661b204d2026d8785700, 685e6c894979c128a32272588278e3fc28821504fc4dda521ee2da26e0e5c91e, ba11adc8cc66f6988f99e9f8dc593e19a88f93140adde7c9bd0e2fdcc4ec7b2d, d5099bde820461385ece61ee198aaeaf46b6ff392a5222d921ca9f5a948b3305, e83e5c071c2a404697c60de6ce035c05991e78d9cc33bfd8516ea7a8cc3c2b46, 6f62417d11dffb9d9e8e63b418bb7ece2a7b4d7b7a5ab08cf798ad073c17be73, 37b990bd492c1ef8801297c4fd4b75453275550d642d3a56eccf1896f9558c3c (the green run's 25; the inversion run's 25 hashes are in shots-51400782468/shots-manifest.txt and shots-verdict-51400782468.txt), verdict recorded (each frame matched its parsed values; the recorded camera-angle caveats mean those block reads are parsed only), PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04; green 51391521915 resolved from the prepare push, AP12 inversion 51400782468 created with the documented manual gh workflow run form `-f selftest_name=AP12`); single backend: no other backend tried

## Next slice

The advanced pump's reflood on refill (`AdvPumpTarget.updateToRemainingIterator`, `AdvPumpTarget.java:47-64`): when the sorted list is exhausted but fluid has flowed back near an already-processed cell, upstream re-seeds the iterator from the processed cells and their above neighbours, re-sorted with the same comparator, instead of descending a layer. The port recomputes the whole layer flood every tick (`adv_pump_drain_once`), so its observable outcome is the same, but no in-game leg has ever refilled a drained cell during a run to prove it. Fits the machines tier unchanged. Exact `ctl` assertion: at a pump site with one sealed source, drain it at 100 FE, then place a second source into the drained placeholder's cell (a setblock the pump's chain already covers) and recharge - the refilled cell drains again (tank 2000 mB, 0 FE) with the layer never descending (the pump's `currentY` in `data get block` stays), and a named `SELFTEST` flip of the second bucket fails `EXIT:1`. Gate first: whether a refilled cell inside the placeholder sheet is re-found by the port's per-tick re-flood (it should be - the placeholder is a replace cell) and what upstream's `distinct()`/`above()` re-seed adds or misses.

## Advanced pump reflood on refill (2026-12-23, coverage-only - version 0.2.40 unchanged)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

Gate first (`ports/_shared/evidence/quarryplus-topup/gate-reflood.txt`, written before the first edit).
Class + tier unchanged: `content` / `machines`. Pin Horizon `c666da0ce8ba97d5542e9d321d40f9df10455e29` +
mixins `4b21053b491513f3991272cca1898e39889de06c`, launcher 0.2.114, game 26.3. `licence-gate.py
quarryplus` exit 0 (LGPL-3.0-only, ported -> dispatchable), `dispatch-gate.py quarryplus` exit 0 (OURS on
main -> Update). Registry: GitHub `main` newest **0.2.40** (PR #3750 merged), owners ["AdLf0208"]; no
open quarryplus PR; **no bump planned** (coverage-only). Delivered package at the gate: 138,795 B
`6b80d778c1ce94dd86a1fc506d3439f5b8d4c0923d86e1c03a9fa2db0c1e0bf0`; manifest 0.2.40 at the campaign
pin. Jar re-derived from `licence-cache`: sha1 `52ab6b6ea613a3aee334215391fee53aab359a04`, sha256
`6d3f8b43…`, 739,879 B,
600 entries, `license = "GNU Lesser General Public License v3.0"`, version 21.1.165.

Upstream (`AdvPumpTarget.java:47-64`, `AdvPumpEntity.java:93-121` at v21.1.165, commit `42d30e43…`,
read from `ports/_shared/upstream/quarryplus`, behaviour analysis only, no Java translated): when the
sorted iterator is exhausted, `updateToRemainingIterator` maps every processed cell and its `above()`
neighbour, keeps the in-range cells whose fluid state is non-empty again, `distinct()`, re-sorts with
the same comparator (Y descending, then Manhattan from the centre descending) and re-seeds the
iterator; only when that list is empty does `currentY` descend a layer.

### Gate answer (the brief's question)

The port recomputes the whole layer flood every tick (`src/lib.rs:1994-2032` ->
`runtime::adv_pump_target`), and that flood passes through placeholder cells
(`src/runtime.rs:1826-1829`), so a refilled cell inside the placeholder sheet is re-found by
construction - a superset of upstream's re-seed, which only looks at the original list's cells and
their above neighbours. The descent guard is `can_work && target.is_empty()`
(`src/lib.rs:2072-2086`), so `currentY` cannot move while any reachable fluid remains. The existing
unit tests already pin both halves (`the_adv_pump_target_floods_through_fluid_and_replacements`,
`the_adv_pump_target_sorts_top_outside_in`), so a new unit test would pass immediately - not a TDD
red, and an unproven red is never claimed. No product defect was found; the slice is coverage-only.

### What changed

- `tools/e2e.sh`: new **Phase AP13** at (800,100,0) - a sealed 1x1 pocket with one water source, fed
  exactly 100 FE: the source drains (placeholder left, `0/1024 FE, tank 1000 mB`, `currentY 99`);
  the same cell is set back to `minecraft:water` and recharged with 100 FE: it drains again
  (`0/1024 FE, tank 2000 mB`) and `currentY` still reads 99, so the pump never descended. One more
  `ctl screenshot` (`adv-pump-reflood.png`) in the same default leg. The named inversion
  `SELFTEST=AP13` (or `SELFTEST_AP13=1`) asserts the second bucket was not stored and must fail.
- No `src/`, manifest or README change; `tools/` is not packed, so the delivered `quarryplus.hmod`
  stays 138,795 B `6b80d778…`.

### Evidence (hosted)

- Green on the final bytes, hosted run **51410177763** (`test/github-actions-quarryplus` head
  `be8d97b`, `ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04`): ladder
  `fmt EXIT:0`, `cargo test` -> **140 passed**, `clippy EXIT:0`, 0 warnings; package x2
  byte-identical (`BUILD_CMP=identical`), `CHECK_EXIT=0`, `FITS_EXIT=0` (`c666da0 made for`),
  deployed by `gh-slice.sh mirror`; e2e default **PASS + EXIT:0**, Phase AP13 exact:
  `adv pump info(800,100,0): Adv Pump: 0/1024 FE, tank 1000 mB/512000 mB minecraft:water`;
  `after the first drain: quarryplus:soft_block; currentY 99`;
  `adv pump info(800,100,0): Adv Pump: 0/1024 FE, tank 2000 mB/512000 mB minecraft:water`;
  `after the refill: currentY 99 (never descends)`; inverted `SELFTEST=1` leg **EXIT:1** (the
  generic X flip).
- AP13 family inversion, run **51421131068** (`gh workflow run test-pipeline.yml -f
  selftest_name=AP13`, same head): default leg **PASS + EXIT:0**; inverted leg
  `(selftest: must fail): asserting the refilled cell gave no second bucket` ->
  `FAIL: the tank holds 2000 mB after the refill, expected 1000 (selftest flip)` -> **EXIT:1**.

### Coverage

| Family | Verdict |
|---|---|
| a refilled cell inside the placeholder sheet is drained again | tested (AP13: tank 2000 mB at 0 FE) |
| no descent while fluid remains (currentY keeps its value) | tested (AP13: `currentY 99` before and after) |
| the first drain leaves the placeholder | tested (AP13: `quarryplus:soft_block`) |
| fail-capability of the second bucket | tested (`SELFTEST=AP13` FAIL + EXIT:1, run 51421131068) |
| upstream `distinct()`/`above()` re-seed specifics | n/a: the port's per-tick full re-flood is a superset (gate answer) |

The brief's reflood family had no prior coverage row; this adds it as tested.

### Changelog

No product change: 0.2.40 stays delivered (138,795 B `6b80d778…`). Harness only.

Visual: screenshots read-open 26 frame(s) (+26 on the inversion run), sha256 c1e1da168162870481f86256b7773daaeaf496025fbae73bdcfa9bf5dcbdb84c, 83254df46c60e09eb1c417614bd5b49658800a04eb249487c16ca9d0a24de2d8, … (all 26 in shots-51410177763/shots-manifest.txt; the inversion run's 26 in shots-51421131068/shots-manifest.txt), verdict recorded (the new adv-pump-reflood frame shows the chat `Adv Pump: 0/1024 FE, tank 1000 mB`, then `Adv Pump: 0/1024 FE, tank 2000 mB`, with `800, 100, 0 … block data: 99` twice - matching AP13 exactly; the water cell is not identifiable at that camera angle, so its block reads are parsed only; the recurring scenes each matched their parsed values with the recorded camera-angle caveats), PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04; green run 51410177763 was push-resolved, AP13 inversion 51421131068 created with the documented manual gh workflow run form `-f selftest_name=AP13`); single backend: no other backend tried

## Next slice

The advanced pump's Efficiency capacity scaling - the 0.2.29 deviation row "the energy capacity
does not scale with Efficiency (`1024 * 2^efficiency` upstream) and is fixed at 1024 while the range
does read Fortune/Silk Touch". Upstream `AdvPumpEntity.maxEnergy` multiplies the 1024 default by
`2^efficiency` (the same `updateMaxEnergyWithEnchantment` shape the quarry has: `(1 + efficiency)` there,
`2^efficiency` for the pump - gate the exact formula). Fits the machines tier: the enchantment NBT
read, `/quarryplus enchant`, the capacity clamp and the info denominator all exist on the quarry and
carry over. Exact `ctl` assertion: `/quarryplus enchant 5 0 0 0 <pump pos>` then `/quarryplus energy
32768 <pos>` reads `Adv Pump: 32768/32768 FE` (1024 x 2^5) and one drained source leaves 32668 FE,
while the same command on an efficiency-0 pump clamps at `1024/1024 FE, tank …`; a named `SELFTEST`
flip of the denominator fails `EXIT:1`. Gate first: whether `/quarryplus enchant` accepts the advanced
pump's block (the command's target check), the exact upstream multiplier, and whether the registered
`block_energy` domain can stay 1024 (engine cap) with the internal clamp/denominator dynamic, as the
plain quarry records.

## Advanced pump Efficiency capacity scaling (2026-12-24, version 0.2.41)

Skills: superpowers/using-superpowers,writing-plans,verification-before-completion; BeautifulRust/none (no Rust change)

Gate first (read-only record completion): class/tier unchanged `content` / `machines`; pin Horizon `c666da0ce8ba97d5542e9d321d40f9df10455e29` + mixins `4b21053b491513f3991272cca1898e39889de06c`, launcher 0.2.114, game 26.3. `horizon-mod.toml` version `0.2.41`; delivered `quarryplus.hmod` **139,372 B** sha256 `dd89a2c37ab4a26bc865c527ed439cc9bf9c659c614f5979c556ed4f4e3d8781` (matches `package-manifest.txt` and `package-deployed.txt`). One writer only: the live-session list showed only this `quarryplus-0.2.41-finish-docs` session on the port; the previous owner died after the green run (`var/autopilot/NEXT.md` HOLD). `26.3.zip` read-only `unzip -l`/`unzip -p manifest.json` reports minecraft version `26.3`; no 1.21.1/ATM10 assets used. No code, manifest, harness, pin or package change in this record-only completion; no new hosted run triggered.

Gap closed: 0.2.29 coverage row `enchantment scaling (capacity x 2^efficiency) | not ported (capacity fixed at 1024; range reads Fortune/Silk)` and deviation `the energy capacity does not scale with Efficiency (1024 * 2^efficiency upstream) and is fixed at 1024 ...`. Upstream source: QuarryPlus v21.1.165 commit `42d30e43...` (behaviour analysis only), `AdvPumpEntity.updateMaxEnergyWithEnchantment(Level)` at `AdvPumpEntity.java:186-188` sets `powerMap().maxEnergy() * Math.pow(2, efficiency) * ONE_FE`; `PlaceAdvPumpTest.java:50-53` asserts base * 2^efficiency (eff 2 -> x4), unlike AdvQuarry's linear (1 + efficiency). Jar: QuarryPlus 21.1.165 LGPL-3.0-only, sha1 `52ab6b6ea613a3aee334215391fee53aab359a04`, sha256 `6d3f8b43044ed66beeba44c3bc4e10089f35ac2ef9843e5a33c88391cd5fca9d`, 739,879 B.

### What changed

- `src/runtime.rs`: new `adv_pump_capacity(efficiency)` = 1024 x 2^efficiency (negative clamps to 1024 base; saturation above level 20: 20 -> 1024<<20, 21/i32::MAX -> i32::MAX). New unit test `the_adv_pump_capacity_doubles_with_efficiency` pins 0/1/5/-3/20/21/i32::MAX.
- `src/lib.rs`: advanced-pump tick computes scaled capacity from `enchEff` and clamps stored FE; `/quarryplus info` uses it as denominator; `/quarryplus energy` clamps to it; `/quarryplus enchant` accepts `quarryplus:adv_pump`, stores levels and clamps stored FE to scaled capacity. Registered `block_energy` domain stays static 1024 (engine cap) while internal clamp/denominator are dynamic, as the plain quarry records; `the_adv_pump_info_line_reports_energy_and_tank` covers `32668/32768`.
- `tools/e2e.sh`: Phase AP14 at (840,100,0): efficiency-0 fed 32768 clamps `Adv Pump: 1024/1024 FE, tank 0 mB/512000 mB empty`; efficiency-5 (via `/quarryplus enchant 5 0 0 0 840 100 0`) with water at 840,99,0 fed 32768 reads `Adv Pump: 32668/32768 FE, tank 1000 mB/512000 mB minecraft:water`; new `adv-pump-efficiency.png`; named `SELFTEST=AP14` exists asserting the efficiency-0 denominator is 32768 (recorded inverted leg below is the generic `SELFTEST=1` X flip).
- `README.md`: left unchanged (already names 0.2.41 and is packed in the frozen package; no edit so tree and packed bytes match); the verified Efficiency-scaling details are recorded in this section and `src/`. Package/manifest unchanged from the already-built 0.2.41 bytes; carried advanced pump recipe phase AQ still PASS.

### Evidence (hosted run 51446599853, head dcafef67c3abb1ae1b03285ffdf9ee283ba9a65b)

Green on final bytes: ladder `fmt EXIT:0`, unit **141 passed; 0 failed**, `clippy EXIT:0` (0 warnings), `native-build.log EXIT:0`; package two builds byte-identical (`BUILD1_SHA256=BUILD2_SHA256=dd89a2c37ab4a26bc865c527ed439cc9bf9c659c614f5979c556ed4f4e3d8781`, `BUILD_CMP=identical`, `SDK_PIN=c666da0...`, `CHECK_EXIT=0`, `FITS_EXIT=0`), deployed **139,372 B**. E2E default **59 phases, PASS + EXIT:0**; Phase AP14 exact: `efficiency 0: Adv Pump: 1024/1024 FE, tank 0 mB/512000 mB empty`; `Adv Pump enchanted: efficiency 5, unbreaking 0, fortune 0, silk touch 0.`; `adv pump info(840,100,0): Adv Pump: 32668/32768 FE, tank 1000 mB/512000 mB minecraft:water`. Phase AQ exact: `result slot 200: {"count":1,"item":"quarryplus:adv_pump","slot":200}`, `inventory after the craft: {"adv":1,"iron":null,"bucket":null,"redstone":null,"diamond":null,"marker":null}`, `grid after the craft: []`. PASS line includes `the advanced pump's capacity followed Efficiency (a 32768 FE feed clamped to 1024/1024 on an efficiency-0 pump, while the efficiency-5 pump held 32768/32768 and spent exactly 100 FE on one drained source)`. Inverted `SELFTEST=1` leg: `(selftest, must fail): asserting the picked-up slab gave no tank fluid`; `FAIL: the tank holds 1000 mB from the picked-up slab, expected 0 (selftest flip)`; `EXIT:1`.

| Run | What it was | Ladder / package | E2E / shots |
|---|---|---|---|
| 51433630847 (head 7ce5f6f, 20:42:42Z) | red compile | `fmt EXIT:0`; unit `EXIT:101`: 7x E0425 missing `adv_pump_capacity`, 3x E0061 `adv_pump_info_line` arity | e2e skipped; `SHOT_GATE=SKIP frames=0` |
| 51436200298 | earlier red | no logs/run.json mirrored; `watch-status` conclusion=failure, backend=github | no mirrored e2e/shots |
| 51439866583 (head d8837fb, 21:15:37Z) | red at AP14 | ladder success (141 passed); package 139,372 B dd89..., check/fits 0 | e2e failure: `FAIL: expected /quarryplus info to say 'Adv Pump: 32668/32768 FE, tank 1000 mB/512000 mB minecraft:water', got 'Adv Pump: 32768/32768 FE, tank 0 mB/512000 mB empty'` + `EXIT:1`; `SHOT_GATE=SKIP frames=0 reason=e2e-failure` |
| 51446599853 (head dcafef67, 21:51:34Z) | green final bytes | ladder success, 141 passed, fmt/clippy `EXIT:0`; package 139,372 B dd89..., check/fits 0 | e2e success, PASS + `EXIT:0`, 59 phases; selftest FAIL + `EXIT:1`; `SHOT_GATE=PASS frames=27` |

### Coverage

| Family | Verdict |
|---|---|
| advanced pump Efficiency capacity scaling (1024 x 2^eff) | tested (AP14: eff-0 32768 feed clamps 1024/1024; eff-5 holds 32768/32768 and drains one source to 32668/32768 + tank 1000 mB) |
| `/quarryplus info` denominator with scaled capacity | tested (AP14 exact 32668/32768 line) |
| `/quarryplus energy` clamp at scaled capacity | tested (AP14: 1024/1024 at eff-0; 32768/32768 at eff-5) |
| `/quarryplus enchant` accepts advanced pump and clamps energy | tested (AP14: `Adv Pump enchanted: efficiency 5, ...` and scaled denominator) |
| one drained source costs 100 FE at efficiency 5 | tested (AP14: 32768 -> 32668 with tank 1000 mB) |
| saturation / negative / high-level capacity | unit (`the_adv_pump_capacity_doubles_with_efficiency`) |
| carried advanced pump recipe in crafting table | tested earlier (Phase AQ re-ran PASS in 51446599853: result slot 200 `quarryplus:adv_pump` x1, grid empty) |
| fail-capability of inverted leg | tested (generic `SELFTEST=1`: FAIL picked-up slab expected 0 + `EXIT:1`; name AP14 inversion defined but no separate mirrored run in evidence) |

Gaps: AP14-specific inversion run was not separately mirrored (only generic `SELFTEST=1`); `placeFrame` damming remains unported; existing `adv` screen/menu `blocked(menu-with-no-machine-slots)`, five-slot module inventory not ported, advancement not carried unchanged.

Visual: screenshots read-open 27 frame(s), sha256 980ab335e434b7605035d528270538c8bcfd63f6eb7ffce66eab33c062a0c088, 05a4ed32d1c917424591878819ceb4df5dd5f278842dc041ffa297d7562b95ed, 8cad72c6d3b9ad09c810a1a940c8e39f2fd140ddd10c42ca3d9a48cfa0678f1c, 84f4675d38bec039eebb0794ca7f35a738b2dee2d706c1e9e3e5446d25846d39, 0c371c0fe39ff10efa3102b29109350311f27fcd456b10e7f68c51e0cd41c6cb, 8509dc5e4312b22564047a6523aa17282445acd57d4266d6af2c12567018f9cc, 54ca936fc5d394466326015e972ae6ef6f78943ff73adab0844c09ecdd1e2b02, 46f5df892b705edbcb4c2c3b6d1f70b13da2424607f42a84e55f8ef9b1dfe9b6, 929882f8934135a54ca401e2e7f59e1101e966bd3d8e2db0edf513d323aa693e, 4e850eaac8e30679f6856c14ace3e87059ad59e35503552f1dac1b6791d8195e, 7dff891fcbb8f0ca24c18d1ae31e1a3f1ccc91ee058ff0791e8000015f443dda, d8ed5202324911732b63d80f20d0baa83c75360525a2b3e616ac2ae753f66e61, be240b6d22773fe4972bee9a93fe14ddc9803f38c798988b5c2fc4591679cd79, e3c97b88b9b6b2303458093333b195dada5d07d79409716af843af4e2cb75bc6, 38898fb33f361e6c45805d4fd463c5be1a3d05d0141cf9b67e9be62598f69410, e9a59bf7a1a347c3ad736ea19ac290380f43882e2c777708aad8e91c41534cbc, 144be9507ba04b93ebdb9608c891e785e9fa3c34f73375301d4cb83f75c07687, 9734854226cc41fb8f6903e3c7c709f2f32ea7482dbce54177bd7b6fc347e5fd, c07783dac1ec9192b036e9490badeca54f52141f18a790451cf4ceb45e8cd164, afbf7a2187d5bc78a17bd93ae038d30c689e4b2ff684038773740fcf60db2cc6, 6478cb2b38fc6ed35a8129b6266fec674e4ee2b1e2e93df70f80e43cf99b80be, f36e3c116c0cf108e89faeec300f819b3af82f06804f72760dbfeb4a5f2feb8b, 90e97b131f77d1c1779f0b3cd53b8d085fade1adcd6eeac2130a72174d9820f4, 2a80569d32d41ec555abd0e7b5f679e1c16eaab90284090604ee6a1a17784bab, abf8d3dd905f128ad156e877a51e05d3fb058a7f5705728fe628a4fd6cfa4875, 524b26560d940ebf125d11ca55aca9f17297288ea295e3eb0b349f28ea44dcc3, 296851ab73826f6ce1e758cecc5ccabd12bfcb430207cce000425e02927d1fb7, verdict recorded (existing read-open verdict shots-verdict-51446599853.txt covers all 27 frames; manifest hash check 27/27 present, 0 missing, no discrepancy; see shots-51446599853/VISUAL-VERDICT.txt), PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full run=51439866583 runner_label=ubuntu-24.04; green run 51446599853 watch-status.txt records backend=github runner=ubuntu-24.04, no route-decision.txt mirrored in its dir); single backend: no other backend tried

### Changelog for 0.2.41

> Advanced pump: Efficiency now scales its FE capacity as 1024 x 2^efficiency (upstream `AdvPumpEntity.updateMaxEnergyWithEnchantment`), saturating in i32; `/quarryplus info` and `/quarryplus energy` use the scaled denominator, and `/quarryplus enchant` accepts the advanced pump and clamps stored FE. Phase AP14 proves efficiency 0 clamps 32768 FE to 1024/1024 while efficiency 5 holds 32768/32768 and drains one source for 100 FE to 32668/32768 with 1000 mB in the tank; the carried advanced pump recipe (AQ) still crafts in a table. Package 0.2.41 is 139,372 B sha256 `dd89a2c37ab4a26bc865c527ed439cc9bf9c659c614f5979c556ed4f4e3d8781`; README left unchanged to keep tree and packed bytes identical.

## Next slice

The advanced pump's `placeFrame` frame damming in game - the 0.2.29 deviation `placeFrame is saved and read but the frame damming is not ported` and coverage row `placeFrame switch | command reply only (damming not ported)`. Upstream `AdvPumpEntity.serverTick` (`AdvPumpEntity.java:100-104`) damms fluid at horizontal neighbours outside the layer's range predicate when `placeFrame` is on (`getDammingState()`). Fits the machines tier unchanged. Exact `ctl` assertion: at a fresh pump site with a sealed water source in range and another just outside the range on a horizontal neighbour, `/quarryplus advpump 1 0 0 <pos>` then feed FE: the in-range source drains and the outside source reads `quarryplus:frame[damming=true]` via `ctl block`, while `/quarryplus advpump 0 0 0 <pos>` leaves the same outside source `minecraft:water` (differential); a named `SELFTEST` flip of the damming state fails `EXIT:1`. Gate first: confirm upstream `placeFrame` default `true` (`AdvPumpEntity.java:51`) versus the port's NBT default and the exact `target.getPredicate().negate()` boundary rule.
