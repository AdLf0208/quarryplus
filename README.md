# QuarryPlus — Horizon port (the Quarry, its areas and modules)

A native Horizon port of **QuarryPlus 21.1.165** (`Kotori316/QuarryPlus`,
**LGPL-3.0-only**): an FE-powered Quarry block that mines a bounded area
downward and collects the drops into its internal inventory. Package
version **0.2.25** (markers/frames, the placement default area, the DigMinY
floor, enchantments, the pump, bedrock, repeat-tick, filter and experience
modules, the item-entity and chest-minecart sweeps, the quarry's own
`working` block state, its placement facing, save-to-item, its own menu and
screen, hopper automation on every face, the per-tick push of its storage
and its tank into neighbouring containers, and the pump's bucket pickup of
waterlogged blocks in the chain and its one charge per drained cell: a frame
edge the chain drains is never charged or dammed again; see `notes.md` for
the gaps).

**LOCAL-ONLY** until the maintainer approves publishing (ARCHITECTURE.md §8).
LGPL is licence rank 1: a port may be published under the same licence with
its complete corresponding source, but approval is still required.

Provenance, hashes and the upstream commit are in
`ports/_shared/carry-work/quarryplus/SOURCE.md`; the behaviour reading is in
`FINDINGS.md`; the ladder and gaps are in `notes.md`.

## Layout (flat SDK package, mod API 0.2)

```
horizon-mod.toml                   the only manifest and the only identity
Cargo.toml                         one crate; horizon-mod-api from .horizon/sdk/
src/lib.rs                         the one impl mod_api::Hooks + the Quarry Part
src/runtime.rs                     pure area/order/cost/tick/drop/filter logic + tests
assets/quarryplus/                 carried models, blockstates, textures, item, lang
data/quarryplus/                   carried block, recipe, loot, creative tab
data/minecraft/tags/block/mineable/pickaxe.json
quarryplus.hmod                    the delivered package (code + content, one file)
tools/e2e.sh                       the in-game scenario (needs a launcher-built game)
```

## Build and verify

Builds and tests run **hosted only**: the workflow on the author repo's
`test/github-actions-quarryplus` branch runs fmt/clippy/tests, builds the package
twice (byte-identical), runs `cargo horizon-mod check` and `fits` against the
manifest pin, runs the full e2e with the inverted SELFTEST leg, and uploads the
delivered `.hmod` as `hmod-package-<runid>`; `ports/tools/gh-slice.sh mirror`
verifies and deploys it here. No local cargo/build/test/e2e on the dev host.

`SELFTEST=1 tools/e2e.sh` flips the newest phase's assertion and must fail.

## In game

Place `quarryplus:quarry`, feed FE (or `/quarryplus energy <amount> <pos>` op 2),
and it mines the default 3 × 3 × 8 shaft below it. A quarry placed from the
item faces the player (upstream's `getStateForPlacement`), and that facing is
what marker adoption and the placement-default area read; `/setblock` names
the state itself. `/quarryplus info <pos>`
prints the FE, the mined count and the inventory; /quarryplus area <pos>
<radius> <depth>` (op 2) sets the bounded shaft. The pump, bedrock and
repeat-tick modules are installed with `/quarryplus pump|bedrock|repeat`
(op 2), `/quarryplus filter <item-id> <pos>` toggles one item in the filter
module's list (listed drops are voided after a break, as upstream's drop
converter does), and `/quarryplus exp <enabled> <pos>` installs the experience
module, which sweeps the XP orbs a broken block leaves at x/z multiples of 3
into the quarry's stored points (`info` prints `exp N`). At those same x/z
multiples of 3 (and while the quarry has FE) dropped item entities within five
blocks are collected into the inventory and removed, through the filter
module's converter when it is installed, and chest minecarts are emptied into
the inventory and removed (upstream's `removeMinecartWithChest`, on by
default and switched with `/quarryplus minecart <enabled> <pos>`, op 2).
Right-clicking the quarry opens its own menu and screen (the nine slots on
upstream's module-screen geometry, with the player inventory where
`ModuleContainer` puts it). Every face of the block reaches all nine slots
for automation, as upstream's side-agnostic item handler does: a hopper above
fills the slots and one below drains them. Each tick the quarry also pushes
its stored stacks into every neighbouring container in upstream's order
(south, west, north, east, down, up), at most four successful transfers a
tick, so a chest beside it receives what the quarry holds. The pump's tank is
pushed the same way: a neighbouring fluid handler (a cauldron, or another
mod's tank) takes the stored fluid, a water cauldron filling in its thirds up
to a bucket, so the tank drops by exactly what it took. A waterlogged block in
a pumped chain is picked up with a bucket as upstream's `removeFluidAt` does:
the block stays, un-waterlogged, and the tank gains the bucket. A frame edge
that is itself a chain cell is charged once, not twice: the chain drains
first, and only an edge still carrying fluid outside it is dammed. Chunk
loading and the advanced quarry are later slices.

A quarry broken by a player drops its item carrying the block entity as
vanilla `minecraft:block_entity_data`: placing that item back restores the FE,
the inventory, the area and the mining state, clamped to this build's capacity.
