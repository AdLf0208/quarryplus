#!/usr/bin/env bash
# In-game check for QuarryPlus slice 1: the Quarry mines a bounded 3 x 3
# shaft with FE and collects the drops into its nine-slot inventory.
#
# STATUS after the SDK migration (mod API 0.2, 2026-11-18): this scenario needs a
# game built with the mod, i.e. `horizon-launcher native-build . --instance <i>
# --trust-native-code`, pointed at with GAME=. The content now ships inside the
# package, so there is no --dev-mod leg and no `.horizon-cache` copy to check:
# those legs were retired with the `.hnmod` container. The assertions below are
# unchanged and still the behaviour's only oracle.
#
# The Overworld arena is built at y=96 (floor) with the test cubes at y=97..99
# and the quarries at y=100, away from the terrain. Every mod command is typed
# with `ctl chat "/cmd"` because `ctl command` runs the console path, not the
# player-chat path a mod command is dispatched from.
#
# Default run:
#  A  (0,100,0),  1,000 FE, 3 x 3 x 3 stone cube -> the 27 blocks become air
#     and the inventory holds 27 cobblestone;
#  B  (8,100,0),  0 FE, same cube                  -> the cube stays, inventory
#     empty (no-energy control);
#  C  (16,100,0), 1,000 FE, no blocks              -> mined 0 of 27, FE intact
#     (no-target control);
#  D  (24,100,0), 1,000 FE, one stone inside and one outside the area -> the
#     inside one is mined and the outside one stays (out-of-area control);
#  E  (30,100,-1), markers at (30,100,-2) (34,100,-2) (30,100,2) (34,100,2):
#     the master touches only the quarry's north cell, which upstream
#     adoption never reads, so first-tick adoption stays out (placement
#     default area, mined 0 of 324, markers present) and the
#     `/quarryplus link` fallback adopts the 3x3x4 interior (36 stone)
#     instead; outside column x=35 stays, markers stay (the fallback route
#     does not consume them);
#  F  (37,100,-2), its own marker set at (38,100,-2) (42,100,-2) (38,100,2)
#     (42,100,2) placed before the quarry, NO link command -> first-tick
#     authentic adoption: mined 36 of 36, former marker cells air, container
#     cobblestone 36 + marker 4 refund, outside column x=43 stays;
#  G  (45,100,-2), its own marker set at (46,100,-2) (50,100,-2) (46,100,2)
#     (50,100,2), authentic adoption again: at 0 FE no frame cells exist;
#     feeding 2,000 FE builds exactly the 44 perimeter cells for 660 FE
#     (info reads 1340/10000, mined 0) before digging the 36 interior;
#  H  (60,-60,0), NO markers and NO area command: the placement-derived
#     default area (11x11x5 frame) digs its 9x9 interior from y-61 down to
#     the DigMinY floor min_y+1=-63 (T=243, frame 92 cells / 1380 FE);
#     below-floor stone at y=-64 and outside column x=66 stay;
#  J  (80,100,0), sealed 1x1 dig with water in the cell and water at a corner
#     frame edge that the 4-direction chain cannot reach: the pump drains the
#     1-cell chain, dams the corner edge with a frame block and stores 2000 mB
#     in its tank for 250 FE (750 left);
#  I  (70,100,0), one-block dig cell reset per sub-step: plain debit 37,
#     efficiency 5 debit 187 with capacity 60000, unbreaking 3 debit 9,
#     fortune 3 debit 150, silk touch debit 150 dropping the stone itself.
#  K  (40,-60,20) and (44,-54,20), one-block digs at the world bottom window:
#     without the bedrock module the bedrock stays and the FE is kept; with
#     it the cell costs 200 x 25 x (0 + 1) = 5000 FE and becomes air; outside
#     the bottom five layers the module does nothing.
#  L  (86,100,0) and (88,100,0), a 1x20 stone column each and 148 FE (four
#     breaks): the short budget mines 2 blocks plain and more with
#     `/quarryplus repeat 1` (2 actions per tick), which then spends all 148 FE.
#  M  (92,100,0), a 1x2 dig over stone then dirt, filter {minecraft:cobblestone}:
#     both cells are mined and paid for (mined 2 of 2) but the cobblestone drop
#     is voided while the dirt drop is kept; (94,100,0) is the no-filter control
#     that keeps both. The filter list is toggled by
#     `/quarryplus filter <pos> <item-id>`.
#  N  (102,100,0), sculk_catalyst over stone, `/quarryplus exp 1`: every target
#     is an x/z%3 sweep position and the catalyst awards exactly 5 XP, which
#     the next target sweeps into the quarry (info exp 5); (105,100,0) is the
#     module-off differential (no exp stored, the orbs stay) and then the same
#     orbs are swept once the module is switched on.
#  O  (108,100,0), a dropped 3-diamond item entity inside a sweep target's box:
#     the sweep is not module-gated, so the stack is stored (container 3) and
#     the entity removed; (121,100,0) is the non-sweep differential
#     (121 % 3 == 1) which keeps the same entity, and (114,100,0) with the
#     filter listing diamonds voids the swept stack but still removes it.
#  P  (129,100,0), a chest minecart holding 3 diamonds inside a sweep target's
#     box: upstream's shouldRemoveMinecarts (config default on) empties the
#     cart into the quarry (container 3) and removes it; (130,100,0) is the
#     non-sweep differential which keeps the cart; (132,100,0) has the sweep
#     switched off by `/quarryplus minecart 0` (cart kept) and then on again
#     (cart swept); (135,100,0) with the filter listing diamonds voids them
#     but keeps the cobblestone and still removes the cart.
#  Q  (190,100,0), a 1x6 stone column and `/quarryplus area 190 100 0 0 6`:
#     the carried `working` property follows upstream's QuarryState.isWorking -
#     false in WAITING (a fresh quarry with no FE), true from the started
#     machine (74 FE pays two breaks, then it waits for FE with the state
#     active) until the area finishes, then false again.
#  R  (201,100,24) placed by the player as an ITEM while looking west: the
#     quarry reads facing=east (upstream getStateForPlacement: it faces the
#     placer) and the master marker in its north cell adopts at first tick
#     (36-block interior). (211,100,24) is the /setblock control (the state
#     is named, default north): the identical 5x5 marker rectangle is never
#     adopted there and the placement default reads T=13203 - the same
#     rectangle bounds a different area by facing.
#  S  (220,100,0) charged and mining a 1x2 dig, then broken in SURVIVAL and
#     its dropped item placed back: the item carried the block entity as
#     vanilla minecraft:block_entity_data, so the new quarry reads the same
#     926 FE, mined 2 of 2 and 2 cobblestone. (230,100,0) is the plain item
#     differential: a fresh quarry reads 0 FE and an empty inventory.
#  T  (240,100,0) a mined 1x2 column (2 cobblestone), right-clicked: the
#     quarry's own content menu opens (title "Quarry Plus"), the nine machine
#     slots 300..308 are shown on upstream's module grid (18 apart, five
#     columns), the menu reads the cobblestone, and click-slot moves the
#     stack to the player. (250,100,0) plain stone opens no screen.
#  U  (260,100,0) the automation faces: seeded through the quarry's own
#     handler, the up face sends 3 diamonds to a hopper above, the down face 3
#     to a hopper below, the side face 2 emeralds (the handler is
#     side-agnostic), and a hopper facing away keeps its stack.
#  V  (280,100,0) the push-out: a chest in each of the six directions receives
#     the seeded stack, a chest beside the quarry receives a 3-diamond stack
#     and the quarry reads empty, and a full chest keeps the quarry's stack.
#  W  (300,100,0) the fluid push-out: after the pump fills the tank with
#     2000 mB, a cauldron above the quarry reads water_cauldron and the tank
#     dropped by exactly its 1000 mB, a full cauldron takes nothing more, and
#     a cauldron away from the quarry stays empty.
#  X  (320,100,0) a waterlogged oak slab in a sealed 1x1 pump chain: upstream's
#     removeFluidAt picks a BucketPickup up with a bucket, so the slab STAYS
#     with waterlogged=false (this port used to set it to air) and the tank
#     gains 1000 mB for the one chain cell's 125 FE.
#
#  Y  (340,100,0) a waterlogged oak slab at the frame edge of a sealed 1x1
#     pump: the chain picks the slab up (2-cell chain) and the slab, being a
#     chain cell, is not charged again nor written as a damming frame - the
#     slab stays waterlogged=false, for 2 charged cells = 750 FE and the
#     chain's 2000 mB. (J's corner edge is the damming differential.)
#
#  Z  (360,100,0) a sealed 1x1 dig holding water with a second water layer
#     directly below the dig cell: upstream's chain walks N/S/W/E/UP only,
#     so exactly the dig cell is drained (125 FE, 1000 mB) and the layer
#     below stays water - with DOWN it would be 2 cells, 2000 mB, 250 FE.
#
#  AA (400,100,0) the carried quarry recipe, crafted for real in a vanilla
#     crafting table: ioi / gDg / iRm with 3 iron ingots (#c:ingots/iron),
#     1 obsidian (#c:obsidians), 2 diamond pickaxes, 1 dropper,
#     1 redstone block (#c:storage_blocks/redstone) and 1 marker
#     (#quarryplus:markers). The result slot reads quarryplus:quarry x1, and
#     after a shift-click the player holds exactly one quarry and none of the
#     ingredients (the grid is empty). The table has no block entity, so the
#     menu is read with `ctl screen` and the player with `ctl inventory`; the
#     crafted id is round-tripped through a chest with `ctl container`.
#
#  AB (400,100,0) the carried marker recipe, crafted for real in the same
#     crafting table: glg / lrl / gl with 3 glowstone dust
#     (#c:dusts/glowstone), 4 lapis lazuli (#c:gems/lapis) and
#     1 redstone torch. The result slot reads quarryplus:marker x1, and after
#     a shift-click the player holds exactly one marker and none of the
#     ingredients (the grid is empty).
#
#  AC (420,100,0) the flexible marker: its recipe (ggg / mmm with green dye
#     and markers) is crafted in the same table; the item is then PLACED by
#     the player looking west, so the marker stores the placer's own
#     direction (west - not the quarry's opposite) and initialises its box
#     five left, five right, ten forward; /quarryplus flexible forward moves
#     a bound along that stored direction (west moves minX, a direction
#     merged to north moves minZ instead); a quarry beside the marker adopts
#     its box at first tick (mined 0 of 400), consumes the marker and
#     refunds one. The flexible link is the marker's own box with its
#     direction, where the normal marker's is the min/max over positions
#     with a fixed UP direction.
#
#  AD (440,100,0) the chunk marker: its recipe (rrr / mmm with redstone dust
#     and markers) is crafted in the same table; the item is then PLACED by
#     the player looking west, so the marker stores the placer's head
#     direction on X/Z (both negative at 90 degrees) and Y on the marker's
#     own cell. /quarryplus chunk moves size/minY/maxY (the six buttons of
#     its screen) and echoes the box with its chunk rectangle; a quarry
#     beside it adopts the box at first tick (mined 0 of 64), consumes the
#     marker and refunds one.
#
#  AE (460,100,0) the quarry's own chunk ticket: an idle quarry holds none,
#     a working one holds one at its own chunk (upstream QuarryChunkLoader
#     forces the chunk with setChunkForced while working), and the finished
#     one releases it. /quarryplus chunks reads the mod ticket set.
#
#  AF (500,100,0) the advanced quarry: a one-column area with the DigMinY
#     floor set to 98 breaks the whole column (2 stone) for a 123 FE search
#     (1.25 x 99) + 90 FE of breaks, reading 287/50000 FE and mined 1 of 1,
#     collecting 2 cobblestone and leaving the block below the floor.
#
#  AF2 (500,100,0) the advanced quarry over a fluid cell: a sealed pocket holds
#     one stone cell at y=99 over one water source at y=98 in the same
#     one-column area (floor 98). The fluid cell is charged once as a fluid,
#     never also as a break, and its drained cell stores no drop:
#     123 search + 45 stone + 125 fluid = 293, so 500 FE reads 207/50000 FE,
#     mined 1 of 1, done, both column cells air, the block below the floor
#     untouched, the container holds the one cobblestone and no bucket, and
#     the drained source's bucket sits in the machine's tank (1000 mB water).
#
#  AF3 (500,100,0) the advanced quarry's frame-edge sweep (upstream
#     removeEdgeFluid/removeFluidAtXZ): the same one-column area and floor,
#     one stone at y=99 in the column, and a sealed water source at the frame
#     edge 499,99,0 - 123 search + 45 stone + 125 edge = 293, so 500 FE reads
#     207/50000 FE, mined 1 of 1, done, 499,99,0 reads
#     quarryplus:frame[damming=true], and the edge source's bucket reads
#     tank 1000 mB minecraft:water. A water source in the floor layer
#     (499,98,-1) is NOT swept (upstream's y > digMinY), so it stays water and
#     is never charged. The same scene without the edge water reads
#     332/50000 FE (123 + 45) and an empty tank, the differential that proves
#     the 125 FE and the 1000 mB are the edge's.
#
#  AF4 (500,100,0) the advanced quarry's bucket pickup of a column fluid:
#     the AF2 pocket with a waterlogged oak slab at y=98 under one stone at
#     y=99. The slab is a BucketPickup, so the drain keeps the block
#     (un-waterlogged) and its water bucket fills the machine's tank instead
#     of the nine slots: 123 search + 45 stone + 125 fluid = 293, so 500 FE
#     reads 207/50000 FE, mined 1 of 1, done, 500,98,0 still
#     minecraft:oak_slab reading waterlogged=false, the tank reads
#     1000 mB minecraft:water, and the container holds the one cobblestone and
#     no water bucket.
#
#  AF5 (500,100,0) the advanced quarry's column sweeps: upstream
#     AdvQuarryEntity.breakBlocks sweeps the COLUMN box (target +-5 in x/z,
#     floor-5 .. machine Y-1) at EVERY column target - no x/z%3 rule (that
#     is the plain quarry's) - while hasEnoughEnergy holds. x=500 is not a
#     multiple of 3, so a plain-quarry rule would never sweep here. A
#     3-diamond item entity at (502,98,1) is kept at 0 FE (the energy gate)
#     and stored at 500 FE; one outside the box (506,98,1) stays; a chest
#     minecart in the box is emptied and removed.
#
#  AF6 (500,100,0) the advanced quarry sweeps falling blocks: upstream's
#     breakBlocks discards a FallingBlockEntity after converting its carried
#     BlockState's block item into storage. A summoned falling block carrying
#     minecraft:stone inside the column box is kept at 0 FE (the energy gate)
#     and stored as one minecraft:stone at 500 FE, with the entity removed.
#
#  AF7 (500,100,0) the advanced quarry's experience-orb sweep: with the exp
#     module on (`data merge block … {exp:1}`) an orb worth 7 inside the
#     column box is swept and the block entity's expPoints reads exactly 7
#     (the fresh quarry stored none before it).
#
#  AF8 (500,100,0) the advanced quarry's per-broken-block edge check (upstream
#     AdvQuarryEntity.breakOneBlock :488-492 `area.getEdgeForPos(target)`):
#     a 5 x 5 frame (dig 3 x 3) with floor 98 and a sealed water source at the
#     frame cell 500,98,-2. The first target (501,-1) breaks the dig-boundary
#     block 501,98,-1, whose diagonal neighbour 500,98,-2 is a frame cell the
#     column sweep never reads for that target. Nine targets x (123 search +
#     45 stone) = 1512, plus one 125 FE edge cell: 2000 FE reads 363 with the
#     source and 488 without it, and 500,98,-2 reads
#     quarryplus:frame[damming=true].
#
#  AF9 (540,100,0) the advanced quarry's clean-up pass (upstream
#     AdvQuarryEntity.cleanUp :406-437 -> cleanUpFluid :642-664): once the
#     target iterator is exhausted the machine re-walks the area and replaces
#     with air the soft block, stone, cobblestone and any non-source fluid from
#     its Y-1 down to the DigMinY floor, 32 successful columns per tick, then
#     FINISHED. The dig is under-fed (eight columns x 168 = 1344 FE) so the
#     harness places its leftovers in already-dug columns before topping up:
#     a source with a falling (non-source) water cell under it, and a soft
#     block in the next column; the clean-up removes the falling cell and the
#     soft block and keeps the source. The last column still pays the dig's
#     125 FE for a water source (248 = 123 search + 125 fluid), and the
#     clean-up itself is free. The machine's own `cleaned` readout must be 2
#     (soft block + falling cell), so a vanished cell cannot pass vacuously.
#
#  AF10 (500,100,0) the advanced quarry's tank push-out (upstream
#     MachineStorage.pushFluidTicker, run by adv_tick after the machine tick):
#     at the AF3 scene the edge source fills the tank with 1000 mB, then a
#     cauldron above the machine takes it over its three thirds - the cauldron
#     reads minecraft:water_cauldron and the tank reads tank empty (pushed
#     1000 mB). A full cauldron (water_cauldron[level=3]) takes nothing: a
#     fresh scene keeps its 1000 mB. A cauldron away from the machine stays
#     minecraft:cauldron (the differential).
#
#  AF11 (500,100,0) the advanced quarry's tank bound: the 0.2.37 deviation row
#     "the tank is bounded" (TANK_CAPACITY = 16,000 mB). A sealed shaft of 17
#     water sources in the one target column (y 83..99, floor 83) is planned
#     as 17 fluid cells - 123 search + 17 x 125 = 2248 FE, so 5000 reads 2752 -
#     and the drain pass replaces all 17 with air, but the tank stores only
#     the first 16 buckets: /quarryplus info reads tank 16000 mB
#     minecraft:water and the 17th bucket is refused and lost. The block
#     below the floor stays stone.
#
#  AP (520,100,0) the advanced pump: a sealed 3 x 3 x 1 water pocket under it
#     is flood-filled through its own drained placeholders, nine sources
#     drained for 900 FE (124 of 1024 left) into a 512-bucket tank (9000 mB),
#     and the placeholder chain is cleaned up, leaving the pocket air;
#     (524,100,0) with the delete switch on discards one source (924 FE,
#     empty tank).
#
#  AP2 (528,100,0) a waterlogged oak slab in a sealed 1 x 1 pump layer: the
#     BucketPickup decides its own state, so the slab STAYS reading
#     waterlogged=false and the one source's bucket (1000 mB) fills the tank
#     for 100 FE: 924/1024 FE.
#
#  AP3 (532,100,0) flowing water beside one source, fed exactly 100 FE: the
#     source costs its bucket, the flowing cell is removed for free with
#     nothing stored, and both cells read the quarryplus:soft_block
#     placeholder (the water family, not the exact minecraft:water id).
#
#  AP4 (520,100,0) the advanced pump's tank push-out (upstream
#     MachineStorage.pushFluidTicker, registered by AdvPumpBlock and run by
#     adv_pump_tick after its drain): at the AP scene the tank holds 9000 mB,
#     then a cauldron above the pump takes one bucket - the cauldron reads
#     minecraft:water_cauldron and the tank reads 8000 mB (pushed exactly
#     1000). A full cauldron (water_cauldron[level=3]) takes nothing: the tank
#     keeps its 8000 mB. A cauldron away from the pump stays
#     minecraft:cauldron (the differential).
#
#  AP5 (520,100,0) the advanced pump's remaining push faces: upstream's
#     passFluids walks {SOUTH, WEST, NORTH, EAST, DOWN, UP} and AP4 proved the
#     UP face. After AP4 (tank 8000 mB) a cauldron on the DOWN face (520,99,0)
#     takes one bucket - it reads minecraft:water_cauldron and the tank reads
#     7000 mB - while a cauldron at the diagonal 519,99,0 (not one of the six
#     faces) stays minecraft:cauldron. The four-transfer budget of one push
#     tick is not separable in game (the ticks repeat; no ctl command pauses
#     them), so it stays a unit proof.
#
#  AP6 (520,100,0) the advanced pump's four side push faces: after AP5 the tank
#     is 7000 mB and the UP/DOWN cauldrons are full. Cauldrons on the remaining
#     faces - 520,100,1 (S), 519,100,0 (W), 520,100,-1 (N), 521,100,0 (E) - each
#     take one bucket: all four read minecraft:water_cauldron and the tank reads
#     3000 mB (four buckets pushed, the exact budget of one tick; the ticks
#     repeat so the cap's value still stays a unit proof). The full UP/DOWN
#     cauldrons stay level 3 and the tank's exact 4000 mB drop proves they took
#     nothing.
#
#  AP7 (520,100,0) the tank's one-fluid rule: the tank holds one fluid
#     (runtime::fill_tank refuses another; the 0.2.9 pump deviation - a refused
#     bucket is lost). The AP pump finished its layer during AP (the finish
#     branch removed its placeholder chain) and a finished pump never drains
#     again, so this phase re-places the pump and re-establishes exactly
#     3000 mB of water first: three sealed water sources cost the whole 300 FE
#     given, leaving the pump idle on 0 FE (it cannot descend without FE).
#     A lava source is placed only then, in the same layer as the drained water
#     placeholders (the water is gone by then, so no water ever touches the
#     lava), the pump is recharged, and the flood through the placeholders
#     reaches the lava. The lava cell is drained (air) and refused: the tank
#     still reads 3000 mB minecraft:water and 924 of 1024 FE remain (recharged
#     to 1024 after the water's 300, then 100 for the lava).
#
#  AP8 (560,100,0) the advanced pump's 512,000 mB tank bound: a sealed flat
#     23 x 23 pool (529 water sources, every cell inside the pump's radius-32
#     circle) is drained under repeated 1024 FE recharges (one full buffer pays
#     ten sources; 529 sources cost 52,900 FE). The tank stores its 512
#     buckets and refuses the 17 excess ones, and every source still drains:
#     /quarryplus info reads tank 512000 mB/512000 mB minecraft:water, the
#     block entity's finished flag is set (a remaining source would keep the
#     layer search non-empty) and the sampled pool cells read air. The
#     0.2.37 deviation row "the tank is bounded" is unit-only for the pump's
#     512-bucket capacity; the advanced quarry's 16-bucket bound was AF11.
#
#  AP9 (600,100,0) the placeholder chain past the old 4096 cap: upstream
#     SoftBlock.ChainBreakTask has no total cap (CHAIN_MAX = 16,383 is one
#     run's batch; the rest is rescheduled) but the port stopped at 4096 once
#     and never resumed. A sealed 33 x 33 x 4 pocket (4,356 sources, every cell
#     inside the radius-32 circle) is drained under 480 x 1024 FE recharges;
#     its placeholders span four 26-connected layers. After the finish the
#     tank reads its 512,000 mB bound, the block entity's finished flag is 1
#     and sampled cells from all four layers read air - the saved frontier
#     removed the whole sheet over two bounded steps, not just the first 4096.
#
#  AP10 (640,99,0) a player's break of one placeholder removes its chain:
#     upstream SoftBlock.onRemove schedules ChainBreakTask whenever a soft
#     block is removed by anything, while the port removed the chain only from
#     the pump's leftover path. A 3 x 3 x 3 setblock-built sheet (27 cells,
#     26-connected) plus one detached cell: ctl break of one cell takes the
#     whole connected sheet (every cell air) and leaves the detached one.
#
#  AP11 (680,100,0) and (700,100,0) the advanced pump's searchDownward
#     switch: upstream AdvPumpTarget.search adds DOWN to the direction set only
#     when the switch is on, but every neighbour is filtered by
#     p.getY() >= floorY (floorY = the search layer's own Y). DOWN therefore
#     only re-enters the search layer from cells above it, never below it. The
#     scene is a same-layer pocket behind a stone wall at y=99, bridged by
#     placeholders through y=100: at 680 the switch is off and the far water
#     stays, at 700 it is on and the DOWN step from the layer above drains it.
#
#  AP12 (720,100,0) the layer drains top-outside-in: upstream sorts the whole
#     flood (Y descending, then Manhattan from the init descending) before
#     draining it, paying 100 FE per source, so the one-source budget cannot
#     cut the UP step short. Two connected sources at different Y, fed exactly
#     100 FE: the higher one drains (leaving the water family's placeholder)
#     and the lower one waits for FE, still water, with exactly one bucket in
#     the tank.
#
#  AP13 (800,100,0) a refilled cell inside the placeholder sheet drains again
#     without a descent: upstream AdvPumpTarget.updateToRemainingIterator
#     (AdvPumpTarget.java:47-64) re-seeds the exhausted iterator from the
#     processed cells and their above neighbours that hold fluid again
#     (distinct, same comparator) and only descends a layer when none is left
#     (AdvPumpEntity.java:108-109). One sealed source drains at exactly 100 FE
#     (placeholder left, 0 FE, tank 1000 mB); the same cell is set back to water
#     and recharged - the port recomputes the whole flood every tick, finds it
#     inside the placeholder sheet, drains it (tank 2000 mB, 0 FE) and the saved
#     currentY stays 99.
#
#  AP14 (840,100,0) Efficiency scales the advanced pump's capacity:
#     upstream AdvPumpEntity.updateMaxEnergyWithEnchantment sets
#     maxEnergy * 2^efficiency. At efficiency 0 `/quarryplus energy 32768`
#     clamps at 1024/1024 FE; `/quarryplus enchant 5 0 0 0` then the same
#     energy reads 32768/32768 FE and one drained source leaves 32668 FE with
#     one bucket in the tank.
#
#  AQ (400,100,0) the carried advanced pump recipe, crafted for real in the
#     same crafting table: ibi / rdr / imi with 4 iron ingots
#     (#c:ingots/iron), 1 bucket, 2 redstone dust (#c:dusts/redstone),
#     1 diamond (#c:gems/diamond) and 1 marker (#quarryplus:markers). The
#     result slot reads quarryplus:adv_pump x1, and after a shift-click the
#     player holds exactly one advanced pump and none of the ingredients
#     (the grid is empty).
#
# SELFTEST=1 flips X's tank amount (it must FAIL), proving the scenario can
# fail; SELFTEST=Z (or SELFTEST_Z=1) flips Z's below-cell assertion, SELFTEST=Y (or SELFTEST_Y=1) flips Y's charge to the old double charge, SELFTEST_W=1 flips W's pushed amount, SELFTEST_V=1 flips V's pushed
# count, SELFTEST_U=1 flips U's counted transfer; SELFTEST_GUI=1 keeps T's
# machine-slot flip; SELFTEST=AA (or SELFTEST_AA=1) flips AA's crafted output
# count; SELFTEST=AB (or SELFTEST_AB=1) flips AB's crafted marker count;
# SELFTEST=AC (or SELFTEST_AC=1) flips AC's adopted total to the placement
# default; SELFTEST=ACRAFT (or SELFTEST_ACRAFT=1) flips AC's crafted count;
# SELFTEST=AD (or SELFTEST_AD=1) flips AD's adopted total to the flexible
# marker's 400; SELFTEST=ADRAFT (or SELFTEST_ADRAFT=1) flips AD's crafted
# count; SELFTEST=AE (or SELFTEST_AE=1) flips AE's released ticket;
# SELFTEST=AF2 (or SELFTEST_AF2=1) flips AF2's fluid debit (asserting the
# no-fluid 332 FE, which must fail against the observed 207);
# SELFTEST=AF3 (or SELFTEST_AF3=1) flips AF3's edge debit (asserting the
# no-edge 332 FE, which must fail against the observed 207);
# SELFTEST=AF3TANK (or SELFTEST_AF3TANK=1) flips AF3's tank amount (asserting
# an empty tank, which must fail against the observed 1000 mB);
# SELFTEST=AF4 (or SELFTEST_AF4=1) flips AF4's stored tank amount (asserting
# none, which must fail against the observed picked-up bucket);
# SELFTEST=AF5 (or SELFTEST_AF5=1) flips AF5's stored diamond count (asserting
# none, which must fail against the observed five);
# SELFTEST=AF6 (or SELFTEST_AF6=1) flips AF6's stored falling-block stone count;
# SELFTEST=AF7 (or SELFTEST_AF7=1) flips AF7's stored experience points;
# SELFTEST=AF8 (or SELFTEST_AF8=1) flips AF8's block-edge debit (asserting the
# 488 of a run without the edge source); SELFTEST=AF9 (or SELFTEST_AF9=1) flips
# AF9's clean-up removed count (asserting the clean-up removed nothing);
# SELFTEST=AF10 (or SELFTEST_AF10=1) flips AF10's pushed amount (asserting
# nothing was pushed into the cauldron, which must fail against the observed
# 1000 mB);
# SELFTEST=AF11 (or SELFTEST_AF11=1) flips AF11's tank amount (asserting the
# unbounded 17,000 mB, which must fail against the observed 16,000);
# SELFTEST=AP (or SELFTEST_AP=1) flips AP's stored tank amount;
# SELFTEST=AP2 (or SELFTEST_AP2=1) flips AP2's stored tank amount;
# SELFTEST=AP4 (or SELFTEST_AP4=1) flips AP4's pushed amount (asserting
# nothing was pushed into the cauldron, which must fail against the observed
# 1000 mB);
# SELFTEST=AP5 (or SELFTEST_AP5=1) flips AP5's DOWN-face pushed amount
# (asserting nothing was pushed through the DOWN face, which must fail against
# the observed 1000 mB);
# SELFTEST=AP6 (or SELFTEST_AP6=1) flips AP6's four-side pushed sum (asserting
# nothing was pushed through the side faces, which must fail against the
# observed 4000 mB);
# SELFTEST=AP7 (or SELFTEST_AP7=1) flips AP7's tank fluid id (asserting the
# tank holds the drained lava, which must fail against the observed water);
# SELFTEST=AP8 (or SELFTEST_AP8=1) flips AP8's tank amount (asserting the
# unbounded 529,000 mB, which must fail against the observed 512,000);
# SELFTEST=AP9 (or SELFTEST_AP9=1) flips AP9's sampled leftover count
# (asserting every sampled cell is still a placeholder, which must fail with
# none left);
# SELFTEST=AP10 (or SELFTEST_AP10=1) flips AP10's sampled leftover count of a
# sheet a player broke one cell of (asserting the whole sheet is still there,
# which must fail once the connected chain went);
# SELFTEST=AP11 (or SELFTEST_AP11=1) flips AP11's switch-on tank amount
# (asserting one bucket, which must fail against the two the DOWN step drains);
# SELFTEST=AP12 (or SELFTEST_AP12=1) flips AP12's drain order (asserting the
# lower source drained first, which must fail while it still reads water);
# SELFTEST=AP13 (or SELFTEST_AP13=1) flips AP13's second bucket (asserting the
# refilled cell gave no tank fluid, which must fail against the observed
# 2000 mB);
# SELFTEST=AP14 (or SELFTEST_AP14=1) flips AP14's efficiency-0 denominator
# (asserting the scaled 32768 FE, which must fail against the observed 1024);
# SELFTEST=AP15 (or SELFTEST_AP15=1) flips AP15's damming frame (asserting the
# outside-range source stayed water, which must fail against the damming frame);
# SELFTEST=AQ (or SELFTEST_AQ=1) flips AQ's crafted advanced pump count.
set -euo pipefail
export LC_ALL=C

CLONE=${CLONE:-$PWD}
PORT=${PORT:-$CLONE}
PIN_BIN=$CLONE/ports/_shared/bin/horizon-ee172b7
CTL=${CTL:-$PIN_BIN/horizon-ctl}
GAME=${GAME:-$PORT/target/horizon-cargo/fast/horizon-client}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.4.1}}
SOCK=${SOCK:-/tmp/opencode/quarryplus-e2e.sock}
SELFTEST=${SELFTEST:-0}
SELFTEST_Z=${SELFTEST_Z:-0}
SELFTEST_Y=${SELFTEST_Y:-0}
SELFTEST_W=${SELFTEST_W:-0}
SELFTEST_V=${SELFTEST_V:-0}
SELFTEST_U=${SELFTEST_U:-0}
SELFTEST_GUI=${SELFTEST_GUI:-0}
SELFTEST_AA=${SELFTEST_AA:-0}
SELFTEST_AB=${SELFTEST_AB:-0}
SELFTEST_AC=${SELFTEST_AC:-0}
SELFTEST_ACRAFT=${SELFTEST_ACRAFT:-0}
SELFTEST_AD=${SELFTEST_AD:-0}
SELFTEST_ADRAFT=${SELFTEST_ADRAFT:-0}
SELFTEST_AE=${SELFTEST_AE:-0}
SELFTEST_AF=${SELFTEST_AF:-0}
SELFTEST_AF2=${SELFTEST_AF2:-0}
SELFTEST_AF3=${SELFTEST_AF3:-0}
SELFTEST_AF3TANK=${SELFTEST_AF3TANK:-0}
SELFTEST_AF4=${SELFTEST_AF4:-0}
SELFTEST_AF5=${SELFTEST_AF5:-0}
SELFTEST_AF6=${SELFTEST_AF6:-0}
SELFTEST_AF7=${SELFTEST_AF7:-0}
SELFTEST_AF8=${SELFTEST_AF8:-0}
SELFTEST_AF9=${SELFTEST_AF9:-0}
SELFTEST_AF10=${SELFTEST_AF10:-0}
SELFTEST_AF11=${SELFTEST_AF11:-0}
SELFTEST_AP=${SELFTEST_AP:-0}
SELFTEST_AP2=${SELFTEST_AP2:-0}
SELFTEST_AP4=${SELFTEST_AP4:-0}
SELFTEST_AP5=${SELFTEST_AP5:-0}
SELFTEST_AP6=${SELFTEST_AP6:-0}
SELFTEST_AP7=${SELFTEST_AP7:-0}
SELFTEST_AP8=${SELFTEST_AP8:-0}
SELFTEST_AP9=${SELFTEST_AP9:-0}
SELFTEST_AP10=${SELFTEST_AP10:-0}
SELFTEST_AP11=${SELFTEST_AP11:-0}
SELFTEST_AP12=${SELFTEST_AP12:-0}
SELFTEST_AP13=${SELFTEST_AP13:-0}
SELFTEST_AP14=${SELFTEST_AP14:-0}
SELFTEST_AP15=${SELFTEST_AP15:-0}
SELFTEST_AQ=${SELFTEST_AQ:-0}
KEEP=${KEEP:-0}
WORLD=QuarryPlusE2E
CONTROL_WORLD=QuarryPlusControl

[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing horizon-client: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }

SCRATCH=$(mktemp -d /tmp/opencode/quarryplus-home.XXXXXX)
SHOTS=${SHOT_DIR:-$SCRATCH/shots}
mkdir -p "$SHOTS"
export HORIZON_HOME=$SCRATCH/game
export HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data
export XDG_CONFIG_HOME=$SCRATCH/config
export HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME"
rm -f "$SOCK"

ctl() { "$CTL" --socket "$SOCK" "$@"; }
say() { ctl chat "/$1" >/dev/null; }
fail() { local msg="$*"; echo "FAIL: $msg" >&2; ctl logs --lines 80 >&2 || true; echo "FAIL: $msg" >&2; exit 1; }

# The `/quarryplus info` line for a quarry.
info() { # info X Y Z
    say "quarryplus info $1 $2 $3"
    ctl wait 3 >/dev/null
    ctl messages 10 | jq -r '.chat[]' | grep -m1 'Quarry:' || true
}
expect_info() { # expect_info X Y Z TEXT
    local line
    line=$(info "$1" "$2" "$3")
    echo "  info($1,$2,$3): $line"
    case "$line" in
        *"$4"*) ;;
        *) fail "expected /quarryplus info to say '$4', got '$line'" ;;
    esac
}

# The block name at a position.
block_name() { ctl block "$1" "$2" "$3" | jq -r '.name // .block // empty'; }

# The total count of one item in the quarry's nine slots.
container_count() { # container_count X Y Z ITEM
    ctl container "$1" "$2" "$3" \
        | jq -r --arg item "$4" '[.slots[] | select(. != null and .item == $item) | .count] | add // 0'
}

cleanup() {
    rc=$?
    ctl quit >/dev/null 2>&1 || true
    sleep 1
    if [ "$KEEP" = 1 ]; then
        echo "kept scratch: $SCRATCH" >&2
    else
        rm -rf "$SCRATCH" 2>/dev/null || true
    fi
    echo "EXIT:$rc"
}
trap cleanup EXIT

launch() { # launch [WORLD]
    local world=${1:-$WORLD} rc=0
    rm -f "$SOCK"
    cd "$SCRATCH"
    "$CTL" --socket "$SOCK" launch \
        --game "$GAME" --world "$world" --seed 20261105 --creative --offscreen --wait \
        --resources "$RES" > "$SCRATCH/launch.log" 2>&1 || rc=$?
    if [ "$rc" -ne 0 ]; then
        echo "LAUNCH FAILED (exit $rc):" >&2
        cat "$SCRATCH/launch.log" >&2
        for log in "${SOCK%.sock}.log" "$SCRATCH"/*/logs/latest.log "$SCRATCH"/logs/latest.log; do
            [ -f "$log" ] || continue
            echo "GAME LOG $log (tail):" >&2
            tail -n 60 "$log" >&2
        done
        exit 1
    fi
    ctl wait-ready 120
    ctl wait 40
}

overworld() { ctl command "execute in minecraft:overworld run $*"; }

arena() {
    ctl command "execute in minecraft:overworld run tp @s 0.5 101 3.5"
    local loaded=false
    for _ in $(seq 1 120); do
        ctl wait 5
        if [ "$(ctl block 0 96 0 | jq -r '.loaded // false')" = true ]; then
            loaded=true
            break
        fi
    done
    [ "$loaded" = true ] || fail "the Overworld arena chunk never loaded"
    overworld "fill -8 96 -8 32 96 8 minecraft:stone"
    overworld "fill -8 97 -8 32 110 8 minecraft:air"
    overworld "fill -1 97 -1 1 99 1 minecraft:stone"     # A's cube
    overworld "fill 7 97 -1 9 99 1 minecraft:stone"      # B's cube
    overworld "setblock 25 97 0 minecraft:stone"         # D inside the area
    overworld "setblock 27 97 0 minecraft:stone"         # D outside the area
    overworld "kill @e[type=!player]"
    overworld "tp @s 0.5 97 3.5"
    ctl wait 20
}

echo "== launch (Overworld arena, the mod built into the game) =="
launch
arena

echo "== place the quarries and set each area to 3 x 3 x 3 =="
for x in 0 8 16 24; do
    overworld "setblock $x 100 0 quarryplus:quarry"
done
ctl wait 4
for x in 0 8 16 24; do
    say "quarryplus area $x 100 0 1 3"
done
ctl wait 4
expect_info 0 100 0 "mined 0 of 27"
expect_info 8 100 0 "mined 0 of 27"
expect_info 16 100 0 "mined 0 of 27"
expect_info 24 100 0 "mined 0 of 27"

echo "== A: 1,000 FE mines the stone cube and collects the drops =="
say "quarryplus energy 1000 0 100 0"
ctl wait 4
# 27 stone x 37 FE = 999 FE; 27 blocks x 4 ticks = 108 ticks.
ctl wait 160
a_air=$(block_name 0 99 0)
a_low=$(block_name 0 97 0)
[ "$a_air" = "minecraft:air" ] || fail "the top of A's cube is not air (got '$a_air')"
[ "$a_low" = "minecraft:air" ] || fail "the bottom of A's cube is not air (got '$a_low')"
echo "  cube 0,99,0 -> $a_air; 0,97,0 -> $a_low"
expect_info 0 100 0 "mined 27 of 27"
a_count=$(container_count 0 100 0 minecraft:cobblestone)
[ "$a_count" = 27 ] || fail "A's inventory holds $a_count cobblestone, expected 27"
echo "  inventory: minecraft:cobblestone x$a_count"

echo "== B: no FE leaves the cube untouched (control) =="
expect_info 8 100 0 "mined 0 of 27"
expect_info 8 100 0 "0/10000 FE"
b_block=$(block_name 8 99 0)
[ "$b_block" = "minecraft:stone" ] || fail "the no-energy cube changed (got '$b_block')"
b_count=$(container_count 8 100 0 minecraft:cobblestone)
[ "$b_count" = 0 ] || fail "the no-energy quarry collected $b_count items"
echo "  cube 8,99,0 still $b_block; inventory 0"

echo "== C: no target blocks mines nothing and keeps the FE (control) =="
say "quarryplus energy 1000 16 100 0"
ctl wait 4
ctl wait 40
expect_info 16 100 0 "mined 0 of 27"
expect_info 16 100 0 "1000/10000 FE"
c_count=$(container_count 16 100 0 minecraft:cobblestone)
[ "$c_count" = 0 ] || fail "the empty quarry collected $c_count items"
c_block=$(block_name 16 97 0)
[ "$c_block" = "minecraft:air" ] || fail "the empty area is not air (got '$c_block')"

echo "== D: a block outside the area stays (control) =="
say "quarryplus energy 1000 24 100 0"
ctl wait 4
ctl wait 40
d_in=$(block_name 25 97 0)
d_out=$(block_name 27 97 0)
[ "$d_in" = "minecraft:air" ] || fail "the inside block was not mined (got '$d_in')"
[ "$d_out" = "minecraft:stone" ] || fail "the outside block was mined (got '$d_out')"
expect_info 24 100 0 "mined 1 of 27"
d_count=$(container_count 24 100 0 minecraft:cobblestone)
[ "$d_count" = 1 ] || fail "D collected $d_count items, expected 1"
echo "  inside 25,97,0 -> $d_in; outside 27,97,0 -> $d_out; inventory 1"

echo "== E: north-cell markers do not adopt; the link fallback bounds the area =="
overworld "fill 29 97 -3 36 104 3 minecraft:air"
for m in "30 100 -2" "34 100 -2" "30 100 2" "34 100 2"; do
    overworld "setblock $m quarryplus:marker"
done
# The quarry at (30,100,-1) sees the master only in its north cell, which
# upstream adoption never reads: first tick keeps the default 3x3x8 area.
overworld "setblock 30 100 -1 quarryplus:quarry"
overworld "fill 31 100 -1 33 103 1 minecraft:stone"
overworld "fill 35 100 0 35 103 0 minecraft:stone"
ctl wait 6
for m in "30 100 -2" "34 100 -2" "30 100 2" "34 100 2"; do
    m_name=$(block_name $m)
    [ "$m_name" = "quarryplus:marker" ] || fail "marker at $m is '$m_name', expected quarryplus:marker (tick adoption must not consume it)"
    echo "  marker $m -> $m_name"
done
expect_info 30 100 -1 "mined 0 of 13203"
say "quarryplus link 30 100 -2"
ctl wait 4
link_line=$(ctl messages 10 | jq -r '.chat[]' | grep -m1 'linked to' || true)
echo "  link: $link_line"
[ "$link_line" = "Quarry linked to 4 markers: 36 blocks." ] || fail "unexpected link reply '$link_line'"
expect_info 30 100 -1 "mined 0 of 36"
say "quarryplus energy 2000 30 100 -1"
ctl wait 4
# 36 stone x 37 FE = 1332 FE of 2000; 36 blocks x 4 ticks = 144 ticks.
ctl wait 220
expect_info 30 100 -1 "mined 36 of 36"
expect_info 30 100 -1 "668/10000 FE"
e_count=$(container_count 30 100 -1 minecraft:cobblestone)
[ "$e_count" = 36 ] || fail "E's inventory holds $e_count cobblestone, expected 36"
e_in_top=$(block_name 32 103 0)
e_in_low=$(block_name 32 100 0)
e_out_top=$(block_name 35 103 0)
e_out_low=$(block_name 35 100 0)
e_marker=$(block_name 30 100 -2)
[ "$e_in_top" = "minecraft:air" ] || fail "E's interior top is not air (got '$e_in_top')"
[ "$e_in_low" = "minecraft:air" ] || fail "E's interior bottom is not air (got '$e_in_low')"
[ "$e_out_top" = "minecraft:stone" ] || fail "E's outside column top changed (got '$e_out_top')"
[ "$e_out_low" = "minecraft:stone" ] || fail "E's outside column bottom changed (got '$e_out_low')"
[ "$e_marker" = "quarryplus:marker" ] || fail "E's master marker changed (got '$e_marker')"
echo "  inside 32,103,0 -> $e_in_top; 32,100,0 -> $e_in_low; outside 35,103,0 -> $e_out_top; 35,100,0 -> $e_out_low; marker 30,100,-2 -> $e_marker; inventory $e_count"

echo "== F: authentic adoption at first tick, no link command =="
overworld "fill 36 97 -3 44 104 3 minecraft:air"
for m in "38 100 -2" "42 100 -2" "38 100 2" "42 100 2"; do
    overworld "setblock $m quarryplus:marker"
done
# Interior stone first, quarry last: adoption fires on the first tick, and
# a quarry ticking over still-air targets would skip them all to done
# before the fill landed (measured on the first F run).
overworld "fill 39 100 -1 41 103 1 minecraft:stone"
overworld "fill 43 100 0 43 103 0 minecraft:stone"
# West of the master: the master's cell is this quarry's east neighbour,
# the clockwise cell for a north-facing quarry, so adoption must fire.
overworld "setblock 37 100 -2 quarryplus:quarry"
ctl wait 8
for m in "38 100 -2" "42 100 -2" "38 100 2" "42 100 2"; do
    m_name=$(block_name $m)
    [ "$m_name" = "minecraft:air" ] || fail "former marker at $m is '$m_name', expected minecraft:air (consumed by adoption)"
    echo "  former marker $m -> $m_name"
done
expect_info 37 100 -2 "mined 0 of 36"
say "quarryplus energy 2000 37 100 -2"
ctl wait 4
ctl wait 220
expect_info 37 100 -2 "mined 36 of 36"
# 2000 - 660 frame (44 cells x 15, Phase G's census) - 1332 dig = 8.
expect_info 37 100 -2 "8/10000 FE"
f_cobble=$(container_count 37 100 -2 minecraft:cobblestone)
[ "$f_cobble" = 36 ] || fail "F's inventory holds $f_cobble cobblestone, expected 36"
f_marker=$(container_count 37 100 -2 quarryplus:marker)
[ "$f_marker" = 4 ] || fail "F's inventory holds $f_marker markers, expected the 4-marker refund"
f_in=$(block_name 40 103 0)
f_out=$(block_name 43 103 0)
[ "$f_in" = "minecraft:air" ] || fail "F's interior top is not air (got '$f_in')"
[ "$f_out" = "minecraft:stone" ] || fail "F's outside column changed (got '$f_out')"
echo "  inside 40,103,0 -> $f_in; outside 43,103,0 -> $f_out; inventory cobblestone $f_cobble + marker $f_marker"

echo "== G: frame construction on authentic adoption =="
overworld "fill 44 97 -3 52 104 3 minecraft:air"
for m in "46 100 -2" "50 100 -2" "46 100 2" "50 100 2"; do
    overworld "setblock $m quarryplus:marker"
done
overworld "fill 47 100 -1 49 103 1 minecraft:stone"
overworld "fill 51 100 0 51 103 0 minecraft:stone"
overworld "setblock 45 100 -2 quarryplus:quarry"
ctl wait 8
frame_census() {
    local n=0 x y z
    for y in $(seq 100 104); do
        for x in $(seq 46 50); do
            for z in $(seq -2 2); do
                [ "$(block_name $x $y $z)" = "quarryplus:frame" ] && n=$((n + 1))
            done
        done
    done
    echo "$n"
}
g_census=$(frame_census)
echo "  frame census before FE: $g_census"
[ "$g_census" = 0 ] || fail "frame census before FE is $g_census, expected 0 (no FE builds none)"
expect_info 45 100 -2 "0/10000 FE"
expect_info 45 100 -2 "mined 0 of 36"
# Feed exactly the frame cost: the build tick debits 660 and returns before
# digging, leaving 0 FE, so digging stalls at mined 0 however long the
# census takes (a 2000 FE feed raced the census past 32 mined blocks).
say "quarryplus energy 660 45 100 -2"
ctl wait 4
g_census=$(frame_census)
echo "  frame census after FE: $g_census"
expect_info 45 100 -2 "0/10000 FE"
expect_info 45 100 -2 "mined 0 of 36"
[ "$g_census" = 44 ] || fail "frame census is $g_census, expected 44 (660 FE at 15 per cell)"
say "quarryplus energy 2000 45 100 -2"
ctl wait 4
ctl wait 220
expect_info 45 100 -2 "mined 36 of 36"
expect_info 45 100 -2 "668/10000 FE"
g_cobble=$(container_count 45 100 -2 minecraft:cobblestone)
g_marker=$(container_count 45 100 -2 quarryplus:marker)
[ "$g_cobble" = 36 ] || fail "G's inventory holds $g_cobble cobblestone, expected 36"
[ "$g_marker" = 4 ] || fail "G's inventory holds $g_marker markers, expected the 4-marker refund"
g_in=$(block_name 48 103 0)
g_out=$(block_name 51 100 0)
[ "$g_in" = "minecraft:air" ] || fail "G's interior top is not air (got '$g_in')"
[ "$g_out" = "minecraft:stone" ] || fail "G's outside column changed (got '$g_out')"
echo "  frame census $g_census cells for 660 FE; inside 48,103,0 -> $g_in; outside 51,100,0 -> $g_out; inventory cobblestone $g_cobble + marker $g_marker"

echo "== H: placement default digs to the DigMinY floor, no area command =="
# Placed low (y=-60) so the floor dig is provable complete: dig layers
# -61..-63 (81 each, T=243 quoted from the level read min_y+1=-63), frame
# at y-60..-56. Stone below the floor (y=-64) must survive.
overworld "fill 54 -64 -4 72 -55 14 minecraft:air"
overworld "fill 56 -63 2 64 -61 10 minecraft:stone"
overworld "fill 66 -62 8 66 -62 8 minecraft:stone"
overworld "setblock 60 -64 6 minecraft:stone"
overworld "setblock 60 -60 0 quarryplus:quarry"
ctl wait 8
h_census() {
    local n=0 x y z
    for x in $(seq 55 65); do
        for z in 1 11; do
            for y in -60 -56; do
                [ "$(block_name $x $y $z)" = "quarryplus:frame" ] && n=$((n + 1))
            done
        done
    done
    for z in $(seq 2 10); do
        for y in -60 -56; do
            for x in 55 65; do
                [ "$(block_name $x $y $z)" = "quarryplus:frame" ] && n=$((n + 1))
            done
        done
    done
    for y in -59 -58 -57; do
        for x in 55 65; do
            for z in 1 11; do
                [ "$(block_name $x $y $z)" = "quarryplus:frame" ] && n=$((n + 1))
            done
        done
    done
    echo "$n"
}
h_census=$(h_census)
echo "  frame census before FE: $h_census"
[ "$h_census" = 0 ] || fail "placement frame census before FE is $h_census, expected 0 (no FE builds none)"
expect_info 60 -60 0 "0/10000 FE"
h_line=$(info 60 -60 0)
echo "  info(60,-60,0): $h_line"
h_t=$(echo "$h_line" | sed -E 's/.*of ([0-9]+),.*/\1/')
[ -n "$h_t" ] || fail "could not parse H total from: $h_line"
echo "  placement total T=$h_t (level min_y+1=-63; 3 layers x 81)"
[ "$h_t" = 243 ] || fail "placement total is $h_t, expected 243 (9x9 from y-61 down to floor -63)"
say "quarryplus energy 10000 60 -60 0"
ctl wait 4
h_census=$(h_census)
echo "  frame census after FE: $h_census"
[ "$h_census" = 92 ] || fail "placement frame census is $h_census, expected 92 (1380 FE at 15 per cell)"
# FE identity from one info line: balance + 37*mined == 8620 proves the
# 1380 FE frame debit whatever the census duration cost in dig ticks.
h_line=$(info 60 -60 0)
echo "  info(60,-60,0): $h_line"
h_mined=$(echo "$h_line" | sed -E 's/.*mined ([0-9]+) of.*/\1/')
h_fe=$(echo "$h_line" | sed -E 's/.*: ([0-9]+)\/10000.*/\1/')
[ -n "$h_mined" ] && [ -n "$h_fe" ] || fail "could not parse H info line: $h_line"
[ $((h_fe + 37 * h_mined)) = 8620 ] || fail "H FE identity broken: FE $h_fe + 37*$h_mined != 8620 (10000 - 1380 frame)"
ctl wait 1100
expect_info 60 -60 0 "mined 232 of 243"
expect_info 60 -60 0 "36/10000 FE"
# Serpentine stall state: layers -61/-62 done, layer -63 dug 70 cells in
# column order x=64..57; column x=57 walks z=10..4 done, z=3..2 stone.
h_serp_dug=$(block_name 57 -63 4)
h_serp_next=$(block_name 57 -63 2)
[ "$h_serp_dug" = "minecraft:air" ] || fail "serpentine cell 57,-63,4 is '$h_serp_dug', expected air (dug)"
[ "$h_serp_next" = "minecraft:stone" ] || fail "serpentine cell 57,-63,2 is '$h_serp_next', expected stone (not yet dug)"
echo "  serpentine stall: 57,-63,4 -> $h_serp_dug; 57,-63,2 -> $h_serp_next"
say "quarryplus energy 10000 60 -60 0"
ctl wait 4
ctl wait 300
expect_info 60 -60 0 "mined 243 of 243"
expect_info 60 -60 0 "9593/10000 FE"
h_count=$(container_count 60 -60 0 minecraft:cobblestone)
[ "$h_count" = 243 ] || fail "H's inventory holds $h_count cobblestone, expected 243"
h_in=$(block_name 60 -61 6)
h_floor=$(block_name 60 -64 6)
h_out=$(block_name 66 -62 8)
[ "$h_in" = "minecraft:air" ] || fail "H's interior is not air (got '$h_in')"
[ "$h_floor" = "minecraft:stone" ] || fail "below-floor probe changed (got '$h_floor')"
[ "$h_out" = "minecraft:stone" ] || fail "H's outside column changed (got '$h_out')"
echo "  inside 60,-61,6 -> $h_in; below-floor 60,-64,6 -> $h_floor; outside 66,-62,8 -> $h_out; inventory $h_count"

echo "== J: the pump module drains a fluid chain, dams a frame edge and fills its tank =="
# Sealed stone pocket around a 1x1 dig: the dig cell is water and the only
# other fluid is a corner frame edge, which the 4-direction chain cannot
# reach, so the chain is exactly 1 cell and one edge is dammed.
overworld "fill 78 98 -2 82 100 2 minecraft:stone"
overworld "setblock 80 100 0 quarryplus:quarry"
say "quarryplus pump 1 80 100 0"
say "quarryplus area 80 100 0 0 1"
overworld "setblock 80 99 0 minecraft:water"
overworld "setblock 81 99 1 minecraft:water"
ctl wait 4
expect_info 80 100 0 "mined 0 of 1"
say "quarryplus energy 1000 80 100 0"
ctl wait 20
# 1 chain cell + 1 corner edge = 2 charged cells x 125 = 250 FE; 1000 - 250 = 750.
# The chain's water source and the edge's are both minecraft:water: 2000 mB.
expect_info 80 100 0 "750/10000 FE"
expect_info 80 100 0 "mined 0 of 1"
expect_info 80 100 0 "pump 1 cells"
expect_info 80 100 0 "tank 2000 mB minecraft:water"
j_dig=$(block_name 80 99 0)
j_dam=$(block_name 81 99 1)
j_out=$(block_name 82 99 0)
[ "$j_dig" = "minecraft:air" ] || fail "the pumped dig cell is '$j_dig', expected air"
[ "$j_dam" = "quarryplus:frame" ] || fail "the fluid corner edge is '$j_dam', expected quarryplus:frame (damming)"
[ "$j_out" = "minecraft:stone" ] || fail "the stone beside the edge changed (got '$j_out')"
j_items=$(container_count 80 100 0 minecraft:cobblestone)
[ "$j_items" = 0 ] || fail "the pump produced $j_items items, expected 0"
echo "  dig 80,99,0 -> $j_dig; corner edge 81,99,1 -> $j_dam; outside 82,99,0 -> $j_out; items $j_items"

echo "== I: enchantment coefficients =="
overworld "fill 68 97 -2 72 101 2 minecraft:air"
overworld "setblock 70 99 0 minecraft:stone"
overworld "setblock 70 100 0 quarryplus:quarry"
say "quarryplus area 70 100 0 0 1"
ctl wait 4
expect_info 70 100 0 "mined 0 of 1"
i_reset() {
    overworld "setblock 70 99 0 minecraft:stone"
    say "quarryplus area 70 100 0 0 1"
    ctl wait 2
}
# Plain baseline: trunc(1.5*25) = 37 FE.
say "quarryplus energy 1000 70 100 0"
ctl wait 20
expect_info 70 100 0 "963/10000 FE"
i_cobble=$(container_count 70 100 0 minecraft:cobblestone)
[ "$i_cobble" = 1 ] || fail "I plain: cobblestone $i_cobble, expected 1"
# Efficiency 5: debit trunc(1.5*25*1.379729661461215^5) = 187, capacity 60000.
say "quarryplus enchant 5 0 0 0 70 100 0"
ctl wait 3
i_line=$(ctl messages 10 | jq -r '.chat[]' | grep -m1 'Quarry enchanted:' || true)
echo "  enchant: $i_line"
[ "$i_line" = "Quarry enchanted: efficiency 5, unbreaking 0, fortune 0, silk touch 0." ] || fail "unexpected enchant reply '$i_line'"
expect_info 70 100 0 "/60000 FE"
# Drain before the reset: with the plain step's FE still buffered the
# quarry would mine the reset stone at the new rate during the reset wait.
say "quarryplus energy 0 70 100 0"
ctl wait 2
i_reset
say "quarryplus energy 10000 70 100 0"
ctl wait 20
expect_info 70 100 0 "9813/60000 FE"
i_cobble=$(container_count 70 100 0 minecraft:cobblestone)
[ "$i_cobble" = 2 ] || fail "I eff5: cobblestone $i_cobble, expected 2"
# Unbreaking 3: trunc(37/4) via trunc(1.5*25/4) = 9 FE; capacity back to 10000.
say "quarryplus enchant 0 3 0 0 70 100 0"
ctl wait 3
say "quarryplus energy 0 70 100 0"
ctl wait 2
i_reset
say "quarryplus energy 1000 70 100 0"
ctl wait 20
expect_info 70 100 0 "991/10000 FE"
i_cobble=$(container_count 70 100 0 minecraft:cobblestone)
[ "$i_cobble" = 3 ] || fail "I unb3: cobblestone $i_cobble, expected 3"
# Fortune 3: trunc(1.5*25*1.5874010519681996^3) = 150 FE (stone drops 1 cobble regardless).
say "quarryplus enchant 0 0 3 0 70 100 0"
ctl wait 3
say "quarryplus energy 0 70 100 0"
ctl wait 2
i_reset
say "quarryplus energy 1000 70 100 0"
ctl wait 20
expect_info 70 100 0 "850/10000 FE"
i_cobble=$(container_count 70 100 0 minecraft:cobblestone)
[ "$i_cobble" = 4 ] || fail "I fort3: cobblestone $i_cobble, expected 4"
# Silk touch: debit 150 FE and the stone itself drops.
say "quarryplus enchant 0 0 0 1 70 100 0"
ctl wait 3
say "quarryplus energy 0 70 100 0"
ctl wait 2
i_reset
say "quarryplus energy 1000 70 100 0"
ctl wait 20
expect_info 70 100 0 "850/10000 FE"
i_stone=$(container_count 70 100 0 minecraft:stone)
[ "$i_stone" = 1 ] || fail "I silk: stone $i_stone, expected 1 (silk-touch drop via the enchanted tool)"
i_cobble=$(container_count 70 100 0 minecraft:cobblestone)
[ "$i_cobble" = 4 ] || fail "I silk: cobblestone $i_cobble, expected still 4"
echo "  debits plain37 eff5-187(cap60000) unb3-9 fort3-150 silk-150; silk stone x$i_stone, cobble x$i_cobble"

echo "== K: the bedrock module removes bottom-window bedrock for the unbreakable formula =="
# The bottom window is (min_y, min_y+5) = -63..-60 in the Overworld: a
# one-block dig at y=-61 is inside it, one at y=-55 is outside.
overworld "fill 38 -64 18 50 -52 22 minecraft:air"
overworld "setblock 40 -61 20 minecraft:bedrock"
overworld "setblock 44 -55 20 minecraft:bedrock"
overworld "setblock 40 -60 20 quarryplus:quarry"
overworld "setblock 44 -54 20 quarryplus:quarry"
say "quarryplus area 40 -60 20 0 1"
say "quarryplus area 44 -54 20 0 1"
ctl wait 4
# Without the module bedrock is unbreakable: skipped, the FE kept.
say "quarryplus energy 6000 40 -60 20"
ctl wait 20
expect_info 40 -60 20 "6000/10000 FE"
expect_info 40 -60 20 "mined 0 of 1"
k_off=$(block_name 40 -61 20)
[ "$k_off" = "minecraft:bedrock" ] || fail "the no-module bedrock became '$k_off', expected minecraft:bedrock"
echo "  no module: 40,-61,20 -> $k_off (FE kept)"
# With the module the cell costs 200 x 25 x (0 + 1) = 5000 FE and becomes air.
# Drain before the reset: with K1's 6000 FE still buffered the quarry would
# mine during the reset window and the re-feed would overwrite the debit.
say "quarryplus bedrock 1 40 -60 20"
say "quarryplus energy 0 40 -60 20"
ctl wait 2
say "quarryplus area 40 -60 20 0 1"
ctl wait 2
say "quarryplus energy 6000 40 -60 20"
ctl wait 20
expect_info 40 -60 20 "1000/10000 FE"
expect_info 40 -60 20 "mined 1 of 1"
k_on=$(block_name 40 -61 20)
[ "$k_on" = "minecraft:air" ] || fail "the module bedrock became '$k_on', expected minecraft:air"
echo "  module on: 40,-61,20 -> $k_on (5000 FE spent)"
# Outside the bottom window the installed module does nothing.
say "quarryplus bedrock 1 44 -54 20"
say "quarryplus area 44 -54 20 0 1"
ctl wait 4
say "quarryplus energy 6000 44 -54 20"
ctl wait 20
expect_info 44 -54 20 "6000/10000 FE"
expect_info 44 -54 20 "mined 0 of 1"
k_out=$(block_name 44 -55 20)
[ "$k_out" = "minecraft:bedrock" ] || fail "the outside-window bedrock became '$k_out', expected minecraft:bedrock"
echo "  outside window: 44,-55,20 -> $k_out (FE kept)"

echo "== L: the repeat-tick module runs extra actions per tick =="
# 148 FE pays exactly four breaks. The plain leg is read in a short budget
# (2 breaks); the module leg is read there too and then FE-capped at 4,
# which is stable however long it runs. Each leg has its own quarry and
# column so the drop counts are not cumulative.
overworld "fill 84 78 -2 90 101 2 minecraft:air"
overworld "fill 86 80 0 86 99 0 minecraft:stone"
overworld "setblock 86 100 0 quarryplus:quarry"
say "quarryplus area 86 100 0 0 20"
ctl wait 4
expect_info 86 100 0 "mined 0 of 20"
say "quarryplus energy 148 86 100 0"
ctl wait 4
l_plain=$(container_count 86 100 0 minecraft:cobblestone)
echo "  plain short budget: $l_plain mined"
[ "$l_plain" = 2 ] || fail "L's plain short-budget inventory is $l_plain, expected 2 (two breaks for 148 FE)"
# The module leg: a fresh quarry and column (empty inventory), stack 1.
overworld "fill 88 80 0 88 99 0 minecraft:stone"
overworld "setblock 88 100 0 quarryplus:quarry"
say "quarryplus area 88 100 0 0 20"
ctl wait 4
say "quarryplus repeat 1 88 100 0"
ctl wait 3
l_line=$(ctl messages 10 | jq -r '.chat[]' | grep -m1 'Quarry repeat module:' || true)
echo "  repeat: $l_line"
[ "$l_line" = "Quarry repeat module: stack 1, 2 actions per tick." ] || fail "unexpected repeat reply '$l_line'"
say "quarryplus energy 148 88 100 0"
ctl wait 4
l_mod=$(container_count 88 100 0 minecraft:cobblestone)
echo "  module short budget: $l_mod mined (plain had $l_plain)"
ctl wait 20
expect_info 88 100 0 "0/10000 FE, mined 4 of 20"
l_end=$(container_count 88 100 0 minecraft:cobblestone)
[ "$l_end" = 4 ] || fail "L's module inventory holds $l_end cobblestone, expected 4"
echo "  plain 2 in the short budget; module $l_mod there and all 4 for 148 FE"

echo "== M: the filter module voids matching drops after the break =="
# Upstream's filter is a drop converter (ItemConverter.ToEmptyConverter), not a
# skip: both cells are mined and paid for, only the listed drop is discarded.
# One stone cell (drop cobblestone, filtered) and one dirt cell (kept).
overworld "fill 92 78 -2 96 101 2 minecraft:air"
overworld "setblock 92 99 0 minecraft:stone"
overworld "setblock 92 98 0 minecraft:dirt"
overworld "setblock 92 100 0 quarryplus:quarry"
say "quarryplus area 92 100 0 0 2"
ctl wait 4
expect_info 92 100 0 "mined 0 of 2"
say "quarryplus filter 92 100 0 minecraft:not_an_item"
ctl wait 3
m_bad=$(ctl messages 10 | jq -r '.chat[]' | grep -m1 'Unknown item' || true)
echo "  unknown: $m_bad"
[ "$m_bad" = "Unknown item 'minecraft:not_an_item'." ] || fail "unexpected unknown-item reply '$m_bad'"
say "quarryplus filter 92 100 0 minecraft:cobblestone"
ctl wait 3
m_line=$(ctl messages 10 | jq -r '.chat[]' | grep -m1 'Quarry filter module:' || true)
echo "  filter: $m_line"
[ "$m_line" = "Quarry filter module: minecraft:cobblestone added, 1 item(s)." ] || fail "unexpected filter reply '$m_line'"
expect_info 92 100 0 "filter 1"
say "quarryplus energy 1000 92 100 0"
ctl wait 4
ctl wait 30
expect_info 92 100 0 "mined 2 of 2"
m_cell=$(block_name 92 99 0)
[ "$m_cell" = "minecraft:air" ] || fail "the filtered block was not mined: '$m_cell'"
m_cobble=$(container_count 92 100 0 minecraft:cobblestone)
m_dirt=$(container_count 92 100 0 minecraft:dirt)
[ "$m_dirt" = 1 ] || fail "the unfiltered dirt drop is $m_dirt, expected 1"
# Control: the same two cells with no filter keep both drops.
overworld "fill 94 98 0 94 99 0 minecraft:air"
overworld "setblock 94 99 0 minecraft:stone"
overworld "setblock 94 98 0 minecraft:dirt"
overworld "setblock 94 100 0 quarryplus:quarry"
say "quarryplus area 94 100 0 0 2"
ctl wait 4
say "quarryplus energy 1000 94 100 0"
ctl wait 4
ctl wait 30
expect_info 94 100 0 "mined 2 of 2"
m_plain=$(container_count 94 100 0 minecraft:cobblestone)
[ "$m_plain" = 1 ] || fail "the unfiltered control kept $m_plain cobblestone, expected 1"
[ "$m_cobble" = 0 ] || fail "the filter kept $m_cobble cobblestone, expected 0"
echo "  mined 2 of 2 in both legs; filtered cobblestone $m_cobble (control $m_plain), dirt $m_dirt"

echo "== N: the experience module stores swept XP =="
# x=102 (102 % 3 == 0) and z=0: every target is one of upstream's sweep
# positions. sculk_catalyst awards exactly 5 XP (the pin's break_experience),
# so the stored total is exact, not a range.
overworld "fill 100 96 -2 106 104 2 minecraft:air"
overworld "fill 100 96 -2 106 96 2 minecraft:stone"
overworld "setblock 102 99 0 minecraft:sculk_catalyst"
overworld "setblock 102 98 0 minecraft:stone"
overworld "setblock 102 100 0 quarryplus:quarry"
say "quarryplus area 102 100 0 0 2"
ctl wait 4
expect_info 102 100 0 "mined 0 of 2"
say "quarryplus exp 1 102 100 0"
ctl wait 3
n_line=$(ctl messages 10 | jq -r '.chat[]' | grep -m1 'Quarry experience module:' || true)
echo "  exp: $n_line"
[ "$n_line" = "Quarry experience module: on." ] || fail "unexpected exp reply '$n_line'"
say "quarryplus energy 1000 102 100 0"
ctl wait 4
ctl wait 30
expect_info 102 100 0 "mined 2 of 2"
expect_info 102 100 0 "exp 5"
# Module off: the same dig stores nothing and the orbs stay in the world.
overworld "setblock 105 99 0 minecraft:sculk_catalyst"
overworld "setblock 105 98 0 minecraft:stone"
overworld "setblock 105 100 0 quarryplus:quarry"
say "quarryplus area 105 100 0 0 2"
ctl wait 4
say "quarryplus energy 1000 105 100 0"
ctl wait 4
ctl wait 30
expect_info 105 100 0 "mined 2 of 2"
n_off=$(info 105 100 0)
case "$n_off" in
    *exp*) fail "the exp module is off but info says '$n_off'" ;;
esac
# Switching it on sweeps the leftover orbs at the next target (the column is
# air now, and the sweep runs before the target is judged).
say "quarryplus exp 1 105 100 0"
say "quarryplus area 105 100 0 0 2"
ctl wait 2
say "quarryplus energy 1000 105 100 0"
ctl wait 4
ctl wait 20
expect_info 105 100 0 "exp 5"
echo "  module on: exp 5 exact from the catalyst; module off stored none; switched on it swept the leftover orbs"

echo "== O: the item-entity sweep collects dropped stacks at x/z%3 targets =="
# Upstream's gather-drops branch is not module-gated: at a target whose x and z
# are multiples of 3 - reached only while the quarry has FE, as upstream's
# hasEnoughEnergy gate returns first otherwise - dropped item entities within
# five blocks are converted and stored, then killed. x=108/114 and z=0 are
# sweep coordinates; x=121 is not. The stacks sit at z=-3: inside every sweep
# box, far from the player (no pickup) and off the broken cells.
overworld "fill 107 96 -3 124 104 4 minecraft:air"
overworld "fill 107 96 -3 124 96 4 minecraft:stone"
item_count() { ctl entities 8 minecraft:item | jq '[.entities[] | select(.kind == "item" and (.item.item // "") == "minecraft:diamond")] | length'; }
item_dump() { ctl entities 8 minecraft:item | jq -c '[.entities[] | {type, item, pos, distance}]'; }
# O1: a sweep target stores the whole stack and removes the entity. The item is
# summoned before the quarry exists so its presence is read while nothing can
# sweep it (the quarry sweeps on its first tick with FE).
overworld "tp @s 108.5 97 3.5"
ctl wait 4
overworld "summon minecraft:item 108 99 -3 {Item:{id:\"minecraft:diamond\",count:3},NoGravity:1b,PickupDelay:32767s}"
ctl wait 2
o_before=$(item_count)
echo "  diamond entities before: $o_before ($(item_dump))"
[ "$o_before" = 1 ] || fail "the summoned diamond entity is not there ($o_before)"
overworld "setblock 108 99 0 minecraft:stone"
overworld "setblock 108 98 0 minecraft:stone"
overworld "setblock 108 100 0 quarryplus:quarry"
say "quarryplus area 108 100 0 0 2"
ctl wait 4
expect_info 108 100 0 "mined 0 of 2"
say "quarryplus energy 1000 108 100 0"
ctl wait 4
ctl wait 30
expect_info 108 100 0 "mined 2 of 2"
# No frame for a command area: 1000 - 2 x 37 = 926.
expect_info 108 100 0 "926/10000 FE"
o_stored=$(container_count 108 100 0 minecraft:diamond)
o_after=$(item_count)
echo "  sweep target: container diamonds $o_stored, diamond entities left $o_after ($(item_dump))"
[ "$o_stored" = 3 ] || fail "O stored $o_stored diamonds, expected 3"
[ "$o_after" = 0 ] || fail "the swept diamond entity is still in the world ($o_after)"
# O2: a non-sweep target (121 % 3 == 1) keeps the same entity and stores nothing.
overworld "tp @s 121.5 97 3.5"
ctl wait 4
overworld "summon minecraft:item 121 99 -3 {Item:{id:\"minecraft:diamond\",count:3},NoGravity:1b,PickupDelay:32767s}"
ctl wait 2
o2_before=$(item_count)
echo "  non-sweep diamond entities before: $o2_before ($(item_dump))"
[ "$o2_before" = 1 ] || fail "the summoned non-sweep diamond entity is not there ($o2_before)"
overworld "setblock 121 99 0 minecraft:stone"
overworld "setblock 121 98 0 minecraft:stone"
overworld "setblock 121 100 0 quarryplus:quarry"
say "quarryplus area 121 100 0 0 2"
ctl wait 4
say "quarryplus energy 1000 121 100 0"
ctl wait 4
ctl wait 30
expect_info 121 100 0 "mined 2 of 2"
o2_stored=$(container_count 121 100 0 minecraft:diamond)
o2_left=$(item_count)
echo "  non-sweep control: container diamonds $o2_stored, diamond entities left $o2_left ($(item_dump))"
echo "  player inventory: $(ctl inventory | jq -c '[.slots[] | select(. != null) | {slot, item, count}]')"
[ "$o2_stored" = 0 ] || fail "the non-sweep control stored $o2_stored diamonds, expected 0"
[ "$o2_left" = 1 ] || fail "the non-sweep control lost its diamond entity ($o2_left left)"
# O3: with the filter module listing diamonds the converter voids the swept
# stack, but the entity is still removed (upstream kills after converting).
overworld "setblock 114 99 0 minecraft:stone"
overworld "setblock 114 98 0 minecraft:stone"
overworld "setblock 114 100 0 quarryplus:quarry"
say "quarryplus area 114 100 0 0 2"
say "quarryplus filter 114 100 0 minecraft:diamond"
ctl wait 4
overworld "tp @s 114.5 97 3.5"
ctl wait 4
overworld "summon minecraft:item 114 99 -3 {Item:{id:\"minecraft:diamond\",count:3},NoGravity:1b,PickupDelay:32767s}"
ctl wait 2
say "quarryplus energy 1000 114 100 0"
ctl wait 4
ctl wait 30
expect_info 114 100 0 "mined 2 of 2"
o3_stored=$(container_count 114 100 0 minecraft:diamond)
o3_left=$(item_count)
echo "  filtered sweep: container diamonds $o3_stored, diamond entities left $o3_left ($(item_dump))"
[ "$o3_stored" = 0 ] || fail "the filter kept $o3_stored swept diamonds, expected 0"
[ "$o3_left" = 0 ] || fail "the filtered entity is still in the world ($o3_left)"

echo "== P: the chest-minecart sweep empties and removes chest minecarts at sweep targets =="
# Upstream `shouldRemoveMinecarts` (config removeMinecartWithChest, default
# true): at a sweep target every chest minecart's whole container is converted
# into the storage, then emptied and killed. Each cart sits at z=-3, inside the
# five-block box of a target at z=0 and far from the player (no pickup); the
# legs are 16 apart so one leg's cart is never within the entity radius of the
# next.
cart_probe() { # cart_probe X Y Z: the chat text of a data get on the nearest chest minecart's Items
    ctl command "execute positioned $1 $2 $3 run data get entity @e[type=minecraft:chest_minecart,distance=..8,limit=1] Items" \
        | jq -r '.chat // [] | join(" ") | gsub("\\s+"; " ")'
}
cart_exists() { # cart_exists X Y Z: the chat text of a data get on the nearest chest minecart (whole NBT)
    ctl command "execute positioned $1 $2 $3 run data get entity @e[type=minecraft:chest_minecart,distance=..8,limit=1]" \
        | jq -r '.chat // [] | join(" ") | gsub("\\s+"; " ")'
}
p_clear() { # p_clear X: stand there and clear a local arena
    overworld "tp @s $1.5 97 3.5"
    ctl wait 4
    overworld "fill $(($1 - 3)) 96 -4 $(($1 + 3)) 104 4 minecraft:air"
    overworld "fill $(($1 - 3)) 96 -4 $(($1 + 3)) 96 4 minecraft:stone"
}
# P1: a sweep target empties the cart into the quarry and removes it.
p_clear 129
overworld "summon minecraft:chest_minecart 129 98 -3 {Items:[{Slot:0b,id:\"minecraft:diamond\",count:3}]}"
ctl wait 2
p_before=$(cart_probe 129 98 -3)
echo "  chest minecart contents before: $p_before"
case "$p_before" in
    *minecraft:diamond*) ;;
    *) fail "the summoned chest minecart holds no diamond ($p_before)" ;;
esac
overworld "setblock 129 99 0 minecraft:stone"
overworld "setblock 129 98 0 minecraft:stone"
overworld "setblock 129 100 0 quarryplus:quarry"
say "quarryplus area 129 100 0 0 2"
ctl wait 4
expect_info 129 100 0 "mined 0 of 2"
say "quarryplus energy 1000 129 100 0"
ctl wait 4
ctl wait 30
expect_info 129 100 0 "mined 2 of 2"
# No frame for a command area: 1000 - 2 x 37 = 926.
expect_info 129 100 0 "926/10000 FE"
p_stored=$(container_count 129 100 0 minecraft:diamond)
p_after=$(cart_exists 129 98 -3)
echo "  sweep target: container diamonds $p_stored, chest minecart after: $p_after"
[ "$p_stored" = 3 ] || fail "P stored $p_stored diamonds, expected 3"
case "$p_after" in
    *"No entity was found"*) ;;
    *) fail "the swept chest minecart is still in the world ($p_after)" ;;
esac
# P2: the non-sweep differential (145 % 3 == 1) keeps the same cart.
p_clear 145
overworld "summon minecraft:chest_minecart 145 98 -3 {Items:[{Slot:0b,id:\"minecraft:diamond\",count:3}]}"
ctl wait 2
p2_before=$(cart_probe 145 98 -3)
echo "  non-sweep chest minecart contents before: $p2_before"
case "$p2_before" in
    *minecraft:diamond*) ;;
    *) fail "the summoned non-sweep chest minecart holds no diamond ($p2_before)" ;;
esac
overworld "setblock 145 99 0 minecraft:stone"
overworld "setblock 145 98 0 minecraft:stone"
overworld "setblock 145 100 0 quarryplus:quarry"
say "quarryplus area 145 100 0 0 2"
ctl wait 4
say "quarryplus energy 1000 145 100 0"
ctl wait 4
ctl wait 30
expect_info 145 100 0 "mined 2 of 2"
p2_stored=$(container_count 145 100 0 minecraft:diamond)
p2_left=$(cart_probe 145 98 -3)
echo "  non-sweep control: container diamonds $p2_stored, chest minecart: $p2_left"
[ "$p2_stored" = 0 ] || fail "the non-sweep control stored $p2_stored diamonds, expected 0"
case "$p2_left" in
    *minecraft:diamond*) ;;
    *) fail "the non-sweep control lost its chest minecart contents ($p2_left)" ;;
esac
# P3: the switch gates the sweep - off keeps the cart, on sweeps it.
p_clear 162
overworld "setblock 162 99 0 minecraft:stone"
overworld "setblock 162 98 0 minecraft:stone"
overworld "setblock 162 100 0 quarryplus:quarry"
say "quarryplus area 162 100 0 0 2"
say "quarryplus minecart 0 162 100 0"
ctl wait 4
overworld "summon minecraft:chest_minecart 162 98 -3 {Items:[{Slot:0b,id:\"minecraft:diamond\",count:3}]}"
ctl wait 2
say "quarryplus energy 1000 162 100 0"
ctl wait 4
ctl wait 30
expect_info 162 100 0 "mined 2 of 2"
p3_stored=$(container_count 162 100 0 minecraft:diamond)
p3_left=$(cart_probe 162 98 -3)
echo "  switch off: container diamonds $p3_stored, chest minecart: $p3_left"
[ "$p3_stored" = 0 ] || fail "the switch-off quarry stored $p3_stored diamonds, expected 0"
case "$p3_left" in
    *minecraft:diamond*) ;;
    *) fail "the switch-off quarry lost its chest minecart contents ($p3_left)" ;;
esac
say "quarryplus minecart 1 162 100 0"
say "quarryplus area 162 100 0 0 2"
say "quarryplus energy 1000 162 100 0"
ctl wait 4
ctl wait 30
p3_on_stored=$(container_count 162 100 0 minecraft:diamond)
p3_on_left=$(cart_exists 162 98 -3)
echo "  switch on: container diamonds $p3_on_stored, chest minecart after: $p3_on_left"
[ "$p3_on_stored" = 3 ] || fail "the switch-on quarry stored $p3_on_stored diamonds, expected 3"
case "$p3_on_left" in
    *"No entity was found"*) ;;
    *) fail "the switch-on quarry kept its chest minecart ($p3_on_left)" ;;
esac
# P4: the filter's converter voids the listed item per slot, keeps the rest,
# and the cart is still removed (upstream kills after converting).
p_clear 177
overworld "setblock 177 99 0 minecraft:stone"
overworld "setblock 177 98 0 minecraft:stone"
overworld "setblock 177 100 0 quarryplus:quarry"
say "quarryplus area 177 100 0 0 2"
say "quarryplus filter 177 100 0 minecraft:diamond"
ctl wait 4
overworld "summon minecraft:chest_minecart 177 98 -3 {Items:[{Slot:0b,id:\"minecraft:diamond\",count:3},{Slot:1b,id:\"minecraft:cobblestone\",count:2}]}"
ctl wait 2
say "quarryplus energy 1000 177 100 0"
ctl wait 4
ctl wait 30
expect_info 177 100 0 "mined 2 of 2"
p4_diamonds=$(container_count 177 100 0 minecraft:diamond)
p4_cobble=$(container_count 177 100 0 minecraft:cobblestone)
p4_left=$(cart_exists 177 98 -3)
echo "  filtered cart: container diamonds $p4_diamonds cobblestone $p4_cobble, chest minecart after: $p4_left"
[ "$p4_diamonds" = 0 ] || fail "the filter kept $p4_diamonds cart diamonds, expected 0"
[ "$p4_cobble" = 4 ] || fail "the cart's 2 cobblestone plus the 2 mined stone should read 4 ($p4_cobble)"
case "$p4_left" in
    *"No entity was found"*) ;;
    *) fail "the filtered chest minecart is still in the world ($p4_left)" ;;
esac

echo "== Q: the quarry's own working block state follows the machine =="
# Upstream keeps working = QuarryState.isWorking(state): false in WAITING (the
# state a placed quarry starts in) and true from the first active state until
# FINISHED. The property is carried in the block declaration; an omitted
# property reads its declared default (working=false).
q_clear() { # q_clear X: stand there and clear a local arena
    overworld "tp @s $1.5 97 3.5"
    ctl wait 4
    overworld "fill $(($1 - 3)) 96 -4 $(($1 + 3)) 104 4 minecraft:air"
    overworld "fill $(($1 - 3)) 96 -4 $(($1 + 3)) 96 4 minecraft:stone"
}
block_state() { ctl block "$1" "$2" "$3" | jq -r '.block // empty'; }
working_of() { # working_of X Y Z -> true|false. `ctl block` prints no mod block properties at this pin (even a vanilla `setblock … [working=true]` reads back bare), so the state is tested with vanilla `execute if block … run say`.
    local reply
    reply=$(ctl command "execute if block $1 $2 $3 quarryplus:quarry[working=true] run say QP_WORKING")
    case "$(echo "$reply" | jq -r '.chat // [] | join(" ")')" in
        *QP_WORKING*) echo true ;;
        *) echo false ;;
    esac
}
expect_working() { # expect_working X Y Z true|false
    local got
    got=$(working_of "$1" "$2" "$3")
    echo "  state($1,$2,$3): working=$got"
    [ "$got" = "$4" ] || fail "the quarry at $1,$2,$3 reads working=$got, expected $4"
}
# Q1: a placed quarry that has not started is upstream's WAITING: not working.
q_clear 190
overworld "fill 190 94 0 190 99 0 minecraft:stone"
overworld "setblock 190 100 0 quarryplus:quarry"
say "quarryplus area 190 100 0 0 6"
ctl wait 6
expect_info 190 100 0 "mined 0 of 6"
expect_working 190 100 0 false
# Q2: 74 FE pays exactly two 37-FE breaks (0 left). The machine is active, so
# working stays true while it waits for FE - upstream keeps its active state.
say "quarryplus energy 74 190 100 0"
ctl wait 40
expect_info 190 100 0 "0/10000 FE, mined 2 of 6"
overworld "setblock 191 100 0 quarryplus:quarry[working=true]"
ctl wait 2
echo "  ctl block printer limitation: $(block_state 191 100 0) for a vanilla-set working=true state (asserted with execute if block instead)"
expect_working 190 100 0 true
# Q3: feed the rest: the area finishes and the property flips back to false.
say "quarryplus energy 1000 190 100 0"
ctl wait 100
expect_info 190 100 0 "852/10000 FE, mined 6 of 6"
expect_working 190 100 0 false

echo "== R: the quarry's facing comes from the player's placement =="
# Upstream QuarryBlock.getStateForPlacement: the placed quarry faces the
# placer, the opposite of the player's horizontal view direction. The
# first-tick marker adoption reads that facing, so the same 5x5 marker
# rectangle adopts beside an east-facing quarry (its north cell is one of the
# cells checked) and never beside a north-facing one (the north cell is the
# side it faces). `ctl block` prints no mod block properties at this pin, so
# the facing is asserted with vanilla `execute if block`, as Q does working.
r_clear() { # r_clear X: stand there and clear a local arena
    overworld "tp @s $1.5 97 24.5"
    ctl wait 4
    overworld "fill $(($1 - 6)) 96 18 $(($1 + 10)) 104 32 minecraft:air"
    overworld "fill $(($1 - 6)) 96 18 $(($1 + 10)) 96 32 minecraft:stone"
}
r_markers() { # r_markers X: the four corners of a 5x5 marker square on z 23..27
    overworld "setblock $1 100 23 quarryplus:marker"
    overworld "setblock $(($1 + 4)) 100 23 quarryplus:marker"
    overworld "setblock $1 100 27 quarryplus:marker"
    overworld "setblock $(($1 + 4)) 100 27 quarryplus:marker"
}
facing_of() { # facing_of X Y Z NAME -> true|false
    local reply
    reply=$(ctl command "execute if block $1 $2 $3 quarryplus:quarry[facing=$4] run say QP_FACING")
    case "$(echo "$reply" | jq -r '.chat // [] | join(" ")')" in
        *QP_FACING*) echo true ;;
        *) echo false ;;
    esac
}
expect_facing() { # expect_facing X Y Z NAME
    local got state
    got=$(facing_of "$1" "$2" "$3" "$4")
    state=$(ctl block "$1" "$2" "$3" | jq -r '.block // empty')
    echo "  state($1,$2,$3): $state (facing=$4 reads $got)"
    [ "$got" = true ] || fail "the quarry at $1,$2,$3 reads '$state', expected facing=$4"
}
# R1: the player places the quarry item while looking west (yaw 90): the
# quarry faces east, and the master marker in its north cell links at first
# tick. The support is the block ABOVE the target, clicked on its down face,
# so the aim ray stays clear of the marker one cell north. The view is set
# and synced before the click: the server places with its own player's yaw.
r_clear 200
overworld "setblock 201 101 24 minecraft:stone"
r_markers 201
overworld "tp @s 204.5 97 24.5"
ctl wait 4
ctl look 90 0
ctl wait 6
r_rot=$(ctl command "data get entity @s Rotation" | jq -r '.chat // [] | join(" ")')
echo "  player Rotation before place: $r_rot"
r_yaw=$(printf '%s' "$r_rot" | sed -E 's/.*\[(-?[0-9.]+)f.*/\1/')
awk -v y="$r_yaw" 'BEGIN { y = (y % 360 + 360) % 360; exit !(y >= 45 && y < 135) }' \
    || fail "the player does not face west before placing (Rotation: $r_rot)"
ctl command "clear @s" >/dev/null
ctl give quarryplus:quarry
ctl wait 2
ctl place 201 100 24 --item quarryplus:quarry
ctl wait 6
expect_facing 201 100 24 east
for m in "201 100 23" "205 100 23" "201 100 27" "205 100 27"; do
    m_name=$(block_name $m)
    case "$m_name" in
        minecraft:air*) ;;
        *) fail "east-facing quarry: marker at $m is '$m_name', expected air (adopted)" ;;
    esac
    echo "  east-facing adopted: former marker $m -> $m_name"
done
expect_info 201 100 24 "mined 0 of 36"
# R2: the identical rectangle beside a north-facing /setblock quarry never
# adopts: /setblock names the state itself (the default north) and runs
# neither placement hook. Same rectangle, other facing, other area.
r_clear 210
r_markers 211
overworld "setblock 211 100 24 quarryplus:quarry"
ctl wait 6
expect_facing 211 100 24 north
for m in "211 100 23" "215 100 23" "211 100 27" "215 100 27"; do
    m_name=$(block_name $m)
    case "$m_name" in
        quarryplus:marker*) ;;
        *) fail "north-facing quarry: marker at $m is '$m_name', expected quarryplus:marker (no adoption)" ;;
    esac
done
expect_info 211 100 24 "mined 0 of 13203"
echo "  north-facing control kept its markers: the same 5x5 rectangle bounds 36 for east and 13203 for north"
echo "== S: a broken quarry's item carries its contents back =="
# Save-to-item (upstream's collectImplicitComponents / BlockEntity.saveToItem):
# the block_drops hook puts the block entity's saved compound on the dropped
# quarry item as vanilla minecraft:block_entity_data tagged with the block
# entity type id; vanilla's placement merges it into the new block entity and
# the ItemPart clamps it. The plain quarry is the differential: a fresh item
# reads an empty buffer and an empty inventory.
s_clear() { # s_clear X: stand there and clear a local arena
    # Floor first, then the player: teleported into air the player falls
    # through the not-yet-existing floor (measured: it reached y=70).
    overworld "fill $(($1 - 4)) 96 -4 $(($1 + 6)) 104 6 minecraft:air"
    overworld "fill $(($1 - 4)) 96 -4 $(($1 + 6)) 96 6 minecraft:stone"
    ctl tp "$1.5" 97 2.5 >/dev/null
    ctl wait 4
}
# Placement needs a floor under the target and the player standing on it at the
# target's own y (the proven machine-restore stance): the clicked face is the
# support's top face, not the underside of a block above.
s_stage() { # s_stage X
    overworld "fill $(($1 - 2)) 99 -1 $(($1 + 2)) 99 3 minecraft:stone"
}
# Both players at X Y Z: the chat tp moves the server player (which accepts or
# refuses an action), the ctl tp the client (which aims its ray), immediately -
# the server keeps correcting the client back and the client's physics can fall
# through an unloaded floor, so nothing may wait between this and the action.
s_at() { # s_at X Y Z
    overworld "tp @s $1.5 $2 $3.5"
    ctl tp "$1.5" "$2" "$3.5" >/dev/null
}
# S1: the plain differential - a fresh quarry item reads 0 FE, no contents.
s_clear 230
s_stage 230
ctl command "clear @s" >/dev/null
ctl give quarryplus:quarry
ctl wait 2
s_at 230 100 2
ctl place 230 100 0 --item quarryplus:quarry
ctl wait 6
expect_info 230 100 0 "0/10000 FE"
expect_info 230 100 0 "inventory empty"
# S2: charge and run a quarry, then break it in SURVIVAL (a creative break
# drops nothing at this pin) and place the dropped item back.
s_clear 220
overworld "setblock 220 99 0 minecraft:stone"
overworld "setblock 220 98 0 minecraft:stone"
overworld "setblock 220 100 0 quarryplus:quarry"
say "quarryplus area 220 100 0 0 2"
ctl wait 4
expect_info 220 100 0 "mined 0 of 2"
say "quarryplus energy 1000 220 100 0"
ctl wait 4
ctl wait 30
# 2 stone x 37 FE = 74; 1000 - 74 = 926.
expect_info 220 100 0 "926/10000 FE, mined 2 of 2, done, inventory minecraft:cobblestone x2"
# S3's input: a hand-written out-of-range progress the merge keeps raw; the
# placement hook must write it back clamped (read clamps it to 3).
ctl command "data merge block 220 100 0 {progress:99}" >/dev/null
ctl wait 4
# The block entity id the carried payload must be tagged with (vanilla's
# TypedEntityData.loadInto applies only data naming the placed entity's type).
s_id=$(ctl command "data get block 220 100 0 id" | jq -r '.chat // [] | join(" ")')
echo "  block entity id: $s_id"
case "$s_id" in
    *quarryplus:quarry*) ;;
    *) fail "the quarry block entity id is '$s_id', expected quarryplus:quarry" ;;
esac
ctl command "gamemode survival @s" >/dev/null
ctl command "clear @s" >/dev/null
ctl give minecraft:netherite_pickaxe
ctl wait 4
s_at 220 97 2
ctl break 220 100 0
ctl wait 10
s_after=$(block_name 220 100 0)
[ "$s_after" = "minecraft:air" ] || fail "the quarry was not broken (got '$s_after')"
# Back in creative, rebuild the placement floor (the dig removed it), move the
# drop onto the player and let the pickup happen.
ctl command "gamemode creative @s" >/dev/null
s_stage 220
s_at 220 100 2
overworld "tp @e[type=minecraft:item,distance=..6] @s" || true
ctl wait 20
# The inventory reply carries item counts by id (there is no slots list).
s_inv=$(ctl inventory | jq -r '.counts["quarryplus:quarry"] // 0')
s_cobble=$(ctl inventory | jq -r '.counts["minecraft:cobblestone"] // 0')
echo "  picked-up quarry items: $s_inv, cobblestone in the player's inventory: $s_cobble"
[ "$s_inv" = 1 ] || fail "the player holds $s_inv quarry items, expected the one dropped"
# The nine slots stay in the block entity (keeps_contents), so the carried
# payload is their only route back; a scattered spill would land on the player.
[ "$s_cobble" = 0 ] || fail "the player holds $s_cobble spilled cobblestone, expected 0"
s_at 220 100 2
ctl place 220 100 0 --item quarryplus:quarry
ctl wait 6
expect_info 220 100 0 "926/10000 FE"
expect_info 220 100 0 "mined 2 of 2, done"
expect_info 220 100 0 "inventory minecraft:cobblestone x2"
# S3: the placement hook wrote the carried progress back clamped (the payload
# held 99; a machine never keeps more than MINE_TICKS - 1).
s_progress=$(ctl command "data get block 220 100 0 progress" | jq -r '.chat // [] | join(" ")')
echo "  stored progress after the restore: $s_progress"
case "$s_progress" in
    *": 3"*) ;;
    *) fail "the restored progress is '$s_progress', expected the clamped 3 written by the placement hook" ;;
esac
echo "  restored: 926 FE, 2 cobblestone and clamped progress from the carried item (plain reads 0/empty)"
echo "== T: the quarry opens its own menu; the nine slots read and move through it =="
# The quarry's GUI (upstream's GeneralScreenHandler over its own menu): the
# port declares its own content menu type instead of the vanilla 3x3, the
# screen hook lays the nine machine slots out on upstream's ModuleContainer
# grid (44 + 18*(i%5), 27 + 18*(i/5)) with the player inventory at (8, 84),
# and the menu slots are clickable. T1 mines a 1x2 column so the quarry holds
# two cobblestone, opens the menu, reads the title, the slot set, the layout
# deltas and the stacks, then moves the stack to the player with click-slot.
t_clear() { # t_clear X: stand there and clear a local arena
    overworld "fill $(($1 - 4)) 96 -4 $(($1 + 6)) 104 6 minecraft:air"
    overworld "fill $(($1 - 4)) 96 -4 $(($1 + 6)) 96 6 minecraft:stone"
    ctl tp "$1.5" 97 2.5 >/dev/null
    ctl wait 4
}
t_at() { # t_at X Y Z: both players there, no wait (the S stance rule)
    overworld "tp @s $1.5 $2 $3.5"
    ctl tp "$1.5" "$2" "$3.5" >/dev/null
}
t_clear 240
overworld "setblock 240 99 0 minecraft:stone"
overworld "setblock 240 98 0 minecraft:stone"
overworld "setblock 240 100 0 quarryplus:quarry"
say "quarryplus area 240 100 0 0 2"
ctl wait 4
say "quarryplus energy 1000 240 100 0"
ctl wait 4
ctl wait 30
# 2 stone x 37 FE = 74; 1000 - 74 = 926, both drops merged into one slot.
expect_info 240 100 0 "926/10000 FE, mined 2 of 2, done, inventory minecraft:cobblestone x2"
t_at 240 97 2
ctl command "clear @s" >/dev/null
ctl wait 4
t_open=$(ctl interact 240 100 0) || fail "the interact command failed: $t_open"
echo "  interact: $t_open"
ctl wait-for screen container --timeout 10 >/dev/null \
    || fail "the quarry did not open a menu (screen=$(ctl state | jq -r '.screen // ""'))"
# The screen's title: the block's own name. The menu is the port's own content
# menu, not the vanilla generic 3x3.
t_title=$(ctl screen | jq -r '[.title[]?.text] | join("")')
echo "  menu title: $t_title"
[ "$t_title" = "Quarry Plus" ] || fail "the quarry menu title is '$t_title', expected 'Quarry Plus'"
# The nine machine slots are shown (300..308) - the screen hook's layout.
t_slots=$(ctl screen | jq -c '[.slots[] | select(.slot >= 300) | .slot] | sort')
echo "  machine slots: $t_slots"
[ "$t_slots" = "[300,301,302,303,304,305,306,307,308]" ] \
    || fail "the quarry menu shows machine slots $t_slots, expected 300..308"
# The layout is upstream's module grid: 18 apart in a row, the sixth slot one
# row down at the first column.
t_layout=$(ctl ui | jq -r '
  ([.widgets[] | select(.id == "slot-300")][0].bounds) as $a |
  ([.widgets[] | select(.id == "slot-301")][0].bounds) as $b |
  ([.widgets[] | select(.id == "slot-305")][0].bounds) as $c |
  "\($b[0]-$a[0]),\($c[1]-$a[1]),\($c[0]-$a[0])"')
echo "  slot grid (dx, row dy, row dx): $t_layout"
[ "$t_layout" = "18,18,0" ] || fail "the machine slot grid is $t_layout, expected 18,18,0"
# The nine slots read the mined cobblestone through the menu.
t_item=$(ctl menu | jq -r '[.slots[] | select(.slot == 300) | .stack.item][0] // ""')
t_count=$(ctl menu | jq -r '[.slots[] | select(.slot == 300) | .stack.count][0] // 0')
echo "  menu slot 300: $t_item x$t_count"
[ "$t_item" = "minecraft:cobblestone" ] || fail "the quarry menu slot 300 reads '$t_item', expected minecraft:cobblestone"
[ "$t_count" = 2 ] || fail "the quarry menu slot 300 holds $t_count, expected 2"
# The visual record: the open screen, read-open locally after the hosted run.
ctl screenshot "$SHOTS/quarry-menu.png" >/dev/null || fail "the screenshot of the open menu failed"
# click-slot moves the stack out: pickup from the machine slot, place in the
# player's first main inventory slot (menu index 9).
ctl click-slot 300 >/dev/null || fail "cannot pick the stack up from menu slot 300"
t_carried=$(ctl menu | jq -r '.carried.item // ""')
[ "$t_carried" = "minecraft:cobblestone" ] \
    || fail "the pickup left '$t_carried' on the cursor, expected minecraft:cobblestone"
ctl click-slot 9 >/dev/null || fail "cannot put the stack into the player slot"
ctl wait 2
t_moved=$(ctl inventory | jq -r '.counts["minecraft:cobblestone"] // 0')
[ "$t_moved" = 2 ] || fail "the player holds $t_moved cobblestone after the click, expected 2"
t_left=$(ctl menu | jq -r '[.slots[] | select(.slot == 300) | .stack.item][0] // ""')
[ -z "$t_left" ] || fail "the quarry slot 300 still holds '$t_left' after the click"
echo "  moved 2 cobblestone from slot 300 to the player (slot 300 now empty)"
ctl close >/dev/null
ctl wait 4
# T2: a position with no quarry opens no mod screen.
overworld "setblock 250 100 0 minecraft:stone"
t_at 250 97 2
ctl command "clear @s" >/dev/null
ctl wait 2
t_plain_click=$(ctl interact 250 100 0) || fail "the plain interact command failed: $t_plain_click"
echo "  plain interact: $t_plain_click"
ctl wait 6
t_plain=$(ctl state | jq -r '.screen')
echo "  plain stone interact screen: $t_plain"
[ "$t_plain" = "playing" ] || fail "interacting with a plain stone block opened '$t_plain'"
if [ "$SELFTEST_GUI" = 1 ]; then
    echo "(selftest: must fail): asserting the quarry menu shows no machine slots"
    t_at 240 97 2
    ctl wait 2
    ctl interact 240 100 0 >/dev/null
    ctl wait-for screen container --timeout 10 >/dev/null || fail "selftest: the quarry menu did not open again"
    t_title=$(ctl screen | jq -r '[.title[]?.text] | join("")')
    t_shown=$(ctl screen | jq '[.slots[] | select(.slot >= 300)] | length')
    [ "$t_shown" = 0 ] \
        || fail "the quarry menu shows $t_shown machine slots (title '$t_title'), expected 0 (selftest flip)"
fi

echo "== U: automation faces - hoppers reach the quarry's nine slots =="
# Upstream's storage is one IItemHandler with no per-slot or per-side
# restriction and the quarry pushes it to all six neighbours
# (gate-automationfaces.txt), so every face reaches every slot. Since the
# push-out slice an adjacent hopper that feeds the quarry is also a push
# target (the quarry sends the items straight back), so the legs seed the
# quarry through its own handler (`ctl container`, the same ITEMS capability)
# and read where each face sends them.
u_clear() { # u_clear X: stand there and clear a local arena
    overworld "fill $(($1 - 4)) 96 -4 $(($1 + 6)) 104 6 minecraft:air"
    overworld "fill $(($1 - 4)) 96 -4 $(($1 + 6)) 96 6 minecraft:stone"
    ctl tp "$1.5" 97 2.5 >/dev/null
    ctl wait 4
}
hopper_set() { # hopper_set X Y Z FACING ITEM COUNT
    overworld "setblock $1 $2 $3 minecraft:hopper[facing=$4]{Items:[{Slot:0b,id:\"$5\",count:$6}]}"
}
u_clear 260
overworld "setblock 260 100 0 quarryplus:quarry"
ctl wait 4
# U1: the UP face reaches a hopper above.
overworld "setblock 260 101 0 minecraft:hopper[facing=north]"
ctl wait 2
ctl container 260 100 0 minecraft:diamond 3 >/dev/null
ctl wait 30
u_in=$(container_count 260 101 0 minecraft:diamond)
u_left=$(container_count 260 100 0 minecraft:diamond)
echo "  hopper above: hopper diamonds $u_in, quarry left $u_left"
[ "$u_in" = 3 ] || fail "the up face sent $u_in diamonds to the hopper above, expected 3"
[ "$u_left" = 0 ] || fail "the quarry kept $u_left diamonds, expected 0"
overworld "setblock 260 101 0 minecraft:air"
ctl wait 2
# U2: the DOWN face reaches a hopper below.
overworld "setblock 260 99 0 minecraft:hopper[facing=down]"
ctl wait 2
ctl container 260 100 0 minecraft:diamond 3 >/dev/null
ctl wait 30
u_pulled=$(container_count 260 99 0 minecraft:diamond)
u_left=$(container_count 260 100 0 minecraft:diamond)
echo "  hopper below: received $u_pulled diamonds, quarry left $u_left"
[ "$u_pulled" = 3 ] || fail "the down face sent $u_pulled diamonds to the hopper below, expected 3"
[ "$u_left" = 0 ] || fail "the quarry kept $u_left diamonds, expected 0"
overworld "setblock 260 99 0 minecraft:air"
ctl wait 2
# U3: a side face reaches too (the handler ignores the side).
overworld "setblock 261 100 0 minecraft:hopper[facing=east]"
ctl wait 2
ctl container 260 100 0 minecraft:emerald 2 >/dev/null
ctl wait 30
u_side=$(container_count 261 100 0 minecraft:emerald)
echo "  hopper east: hopper emeralds $u_side"
[ "$u_side" = 2 ] || fail "the east face sent $u_side emeralds, expected 2 (every face reaches the slots)"
overworld "setblock 261 100 0 minecraft:air"
ctl wait 2
# U4: a hopper aiming away touches nothing (the differential): a hopper's
# facing has no 'up', so it faces north, away from the quarry, and keeps its stack.
hopper_set 260 101 0 north minecraft:gold_ingot 2
ctl wait 30
u_away=$(container_count 260 101 0 minecraft:gold_ingot)
u_gold=$(container_count 260 100 0 minecraft:gold_ingot)
echo "  hopper above facing north: hopper gold $u_away, quarry gold $u_gold"
[ "$u_away" = 2 ] || fail "the aiming-away hopper holds $u_away gold, expected 2 (it was not placed)"
[ "$u_gold" = 0 ] || fail "an aiming-away hopper put $u_gold gold into the quarry, expected 0"
overworld "setblock 260 101 0 minecraft:air"
if [ "$SELFTEST_U" = 1 ]; then
    echo "(selftest, must fail): asserting the hopper below received nothing"
    [ "$u_pulled" = 0 ] || fail "the hopper below received $u_pulled diamonds, expected 0 (selftest flip)"
fi

echo "== V: the quarry pushes its storage into neighbouring item handlers =="
# Upstream MachineStorage.passItems: the quarry's push ticker runs every
# tick after the machine tick, pushing each stored stack into the
# neighbouring item handlers in the order S, W, N, E, DOWN, UP, at most
# MAX_TRANSFER successful transfers a tick. Each leg seeds the quarry
# through its own handler and reads the neighbour.
v_clear() { # v_clear X: stand there and clear a local arena
    overworld "fill $(($1 - 6)) 96 -6 $(($1 + 6)) 104 6 minecraft:air"
    overworld "fill $(($1 - 6)) 96 -6 $(($1 + 6)) 96 6 minecraft:stone"
    ctl tp "$1.5" 97 2.5 >/dev/null
    ctl wait 4
}
v_clear 280
overworld "setblock 280 100 0 quarryplus:quarry"
ctl wait 4
# V1: every direction reaches: one chest per direction in turn.
v_leg() { # v_leg DX DY DZ ITEM
    local x=$((280 + $1)) y=$((100 + $2)) z=$((0 + $3)) got left
    overworld "setblock $x $y $z minecraft:chest"
    ctl wait 2
    ctl container 280 100 0 "$4" 1 >/dev/null
    ctl wait 20
    got=$(container_count $x $y $z "$4")
    left=$(container_count 280 100 0 "$4")
    echo "  chest at $x,$y,$z: $4 $got, quarry left $left"
    [ "$got" = 1 ] || fail "the chest at $x,$y,$z holds $got of $4, expected 1"
    [ "$left" = 0 ] || fail "the quarry kept $left of $4, expected 0"
    overworld "setblock $x $y $z minecraft:air"
    ctl wait 2
}
v_leg 0 0 1 minecraft:diamond
v_leg -1 0 0 minecraft:emerald
v_leg 0 0 -1 minecraft:gold_ingot
v_leg 1 0 0 minecraft:iron_ingot
v_leg 0 -1 0 minecraft:coal
v_leg 0 1 0 minecraft:redstone
# V2: a chest beside the quarry takes the whole stored stack; the quarry empties.
overworld "setblock 280 100 1 minecraft:chest"
ctl wait 2
ctl container 280 100 0 minecraft:diamond 3 >/dev/null
ctl wait 20
v_pushed=$(container_count 280 100 1 minecraft:diamond)
v_left=$(container_count 280 100 0 minecraft:diamond)
echo "  chest beside: diamonds $v_pushed, quarry left $v_left"
[ "$v_pushed" = 3 ] || fail "the chest received $v_pushed diamonds, expected 3"
[ "$v_left" = 0 ] || fail "the quarry kept $v_left diamonds, expected 0"
# V3: a full chest refuses; the quarry keeps its stack.
v_full=""
for v_slot in $(seq 0 26); do
    v_full+=",{Slot:${v_slot}b,id:\"minecraft:dirt\",count:64}"
done
overworld "setblock 280 100 1 minecraft:chest{Items:[${v_full#,}]}"
ctl wait 2
ctl container 280 100 0 minecraft:diamond 3 >/dev/null
ctl wait 20
v_kept=$(container_count 280 100 0 minecraft:diamond)
echo "  full chest: quarry kept $v_kept diamonds"
[ "$v_kept" = 3 ] || fail "the full chest did not keep the quarry's stack ($v_kept kept, expected 3)"
overworld "setblock 280 100 1 minecraft:air"
if [ "$SELFTEST_V" = 1 ]; then
    echo "(selftest, must fail): asserting the quarry pushed nothing"
    [ "$v_pushed" = 0 ] || fail "the quarry pushed $v_pushed diamonds, expected 0 (selftest flip)"
fi

echo "== W: the quarry pushes its tank into a neighbouring fluid handler (a cauldron) =="
# Upstream MachineStorage.passFluids walks the same six directions as
# passItems and offers the stored fluid to each neighbour's fluid handler.
# A water cauldron holds 1000 mB over three thirds (333/666/1000), so the
# pump's 2000 mB tank gives it exactly 1000 mB; a full cauldron takes
# nothing more.
w_clear() { # w_clear X: stand there and clear a local arena
    overworld "fill $(($1 - 6)) 96 -6 $(($1 + 6)) 104 6 minecraft:air"
    overworld "fill $(($1 - 6)) 96 -6 $(($1 + 6)) 96 6 minecraft:stone"
    ctl tp "$1.5" 97 2.5 >/dev/null
    ctl wait 4
}
tank_amount() { info "$1" "$2" "$3" | sed -n 's/.*tank \([0-9]*\) mB.*/\1/p'; }
energy_amount() { info "$1" "$2" "$3" | sed -n 's/.*Quarry: \([0-9]*\)\/[0-9]* FE.*/\1/p'; }
w_clear 300
# The sealed 1x1 dig with water in the cell and at its east frame edge fills
# the tank with 2000 mB exactly as Phase J does.
overworld "fill 298 98 -2 302 100 2 minecraft:stone"
overworld "setblock 300 100 0 quarryplus:quarry"
say "quarryplus pump 1 300 100 0"
say "quarryplus area 300 100 0 0 1"
overworld "setblock 300 99 0 minecraft:water"
overworld "setblock 301 99 0 minecraft:water"
ctl wait 4
say "quarryplus energy 1000 300 100 0"
ctl wait 20
expect_info 300 100 0 "tank 2000 mB minecraft:water"
w_before=$(tank_amount 300 100 0)
# W1: a cauldron above the quarry takes water until it is full.
overworld "setblock 300 101 0 minecraft:cauldron"
ctl wait 10
w_after=$(tank_amount 300 100 0)
w_pushed=$((w_before - w_after))
w_cauldron=$(block_name 300 101 0)
echo "  cauldron above: $w_cauldron, tank $w_before -> $w_after mB (pushed $w_pushed)"
[ "$w_cauldron" = "minecraft:water_cauldron" ] || fail "the cauldron above is '$w_cauldron', expected minecraft:water_cauldron"
[ "$w_pushed" = 1000 ] || fail "the quarry pushed $w_pushed mB, expected the cauldron's 1000 mB"
# W2: the full cauldron takes nothing more; the tank keeps its remainder.
ctl wait 20
w_kept=$(tank_amount 300 100 0)
echo "  full cauldron: tank kept $w_kept mB"
[ "$w_kept" = "$w_after" ] || fail "a full cauldron changed the tank ($w_kept mB vs $w_after mB)"
# W3 (differential): a cauldron away from the quarry receives nothing.
overworld "setblock 303 101 0 minecraft:cauldron"
ctl wait 10
w_away=$(block_name 303 101 0)
echo "  cauldron away: $w_away"
[ "$w_away" = "minecraft:cauldron" ] || fail "the cauldron away from the quarry is '$w_away', expected an untouched minecraft:cauldron"
if [ "$SELFTEST_W" = 1 ]; then
    echo "(selftest, must fail): asserting the quarry pushed no fluid"
    [ "$w_pushed" = 0 ] || fail "the quarry pushed $w_pushed mB into the cauldron, expected 0 (selftest flip)"
fi

echo "== X: a waterlogged block in the pump chain is picked up, not destroyed =="
# Upstream removeFluidAt: a BucketPickup (SimpleWaterloggedBlock) is picked up
# with a bucket - the water goes to the tank and the block STAYS, un-waterlogged
# - while a liquid source stores its fluid and takes the replacement state.
# The sealed 1x1 dig holds a waterlogged oak slab: the chain is that one cell
# and no frame edge carries fluid, so the action costs 125 FE and yields 1000 mB.
block_is() { # block_is X Y Z 'block[props]' -> true|false (vanilla execute if block)
    local reply
    reply=$(ctl command "execute if block $1 $2 $3 $4 run say QP_BLOCK_IS")
    case "$(echo "$reply" | jq -r '.chat // [] | join(" ")')" in
        *QP_BLOCK_IS*) echo true ;;
        *) echo false ;;
    esac
}
overworld "fill 318 98 -2 322 100 2 minecraft:stone"
overworld "setblock 320 100 0 quarryplus:quarry"
say "quarryplus pump 1 320 100 0"
say "quarryplus area 320 100 0 0 1"
overworld "setblock 320 99 0 minecraft:oak_slab[waterlogged=true]"
ctl wait 4
expect_info 320 100 0 "mined 0 of 1"
x_name=$(block_name 320 99 0)
x_before=$(block_is 320 99 0 'minecraft:oak_slab[waterlogged=true]')
echo "  slab before: $x_name (waterlogged=true reads $x_before)"
[ "$x_name" = "minecraft:oak_slab" ] || fail "the slab is '$x_name', expected minecraft:oak_slab"
[ "$x_before" = true ] || fail "the slab does not read waterlogged=true before the pump"
say "quarryplus energy 1000 320 100 0"
ctl wait 20
# one chain cell x 125 FE: 1000 - 125 = 875; the bucket gives 1000 mB.
expect_info 320 100 0 "875/10000 FE"
expect_info 320 100 0 "pump 1 cells"
expect_info 320 100 0 "tank 1000 mB minecraft:water"
x_name=$(block_name 320 99 0)
x_after=$(block_is 320 99 0 'minecraft:oak_slab[waterlogged=false]')
echo "  slab after: $x_name (waterlogged=false reads $x_after)"
[ "$x_name" = "minecraft:oak_slab" ] || fail "the picked-up slab became '$x_name', expected the block to stay minecraft:oak_slab"
[ "$x_after" = true ] || fail "the slab does not read waterlogged=false after the pump (pickup must keep the block)"
x_tank=$(tank_amount 320 100 0)
if [ "$SELFTEST" = 1 ]; then
    echo "(selftest, must fail): asserting the picked-up slab gave no tank fluid"
    [ "$x_tank" = 0 ] || fail "the tank holds $x_tank mB from the picked-up slab, expected 0 (selftest flip)"
fi

echo "== Y: a chain-cell edge is charged once, not twice =="
# Upstream drains the chain and only charges an edge that still carries
# fluid; its HashSet order can charge an edge that is itself a chain cell
# twice. The deterministic rule: the chain drains first, so the slab edge it
# picked up is neither charged again nor written as a damming frame. A plain
# corner edge outside the chain (Phase J) instead takes the damming state.
overworld "fill 338 98 -2 342 100 2 minecraft:stone"
overworld "setblock 340 100 0 quarryplus:quarry"
say "quarryplus pump 1 340 100 0"
say "quarryplus area 340 100 0 0 1"
overworld "setblock 340 99 0 minecraft:water"
overworld "setblock 341 99 0 minecraft:oak_slab[waterlogged=true]"
ctl wait 4
expect_info 340 100 0 "mined 0 of 1"
y_before=$(block_is 341 99 0 'minecraft:oak_slab[waterlogged=true]')
echo "  edge before: $(block_name 341 99 0) (waterlogged=true reads $y_before)"
[ "$y_before" = true ] || fail "the edge slab does not read waterlogged=true before the pump"
say "quarryplus energy 1000 340 100 0"
ctl wait 20
# chain 2 cells, and the slab edge is one of them -> 2 charged cells x 125 =
# 250 FE; 1000 - 250 = 750. The chain's water source and the slab's bucket are
# both minecraft:water: 1000 + 1000 = 2000 mB.
expect_info 340 100 0 "750/10000 FE"
expect_info 340 100 0 "pump 2 cells"
expect_info 340 100 0 "tank 2000 mB minecraft:water"
y_name=$(block_name 341 99 0)
y_after=$(block_is 341 99 0 'minecraft:oak_slab[waterlogged=false]')
y_dam=$(block_is 341 99 0 'quarryplus:frame[damming=true]')
echo "  edge after: $y_name (waterlogged=false reads $y_after, damming frame reads $y_dam)"
[ "$y_name" = "minecraft:oak_slab" ] || fail "the picked-up edge is '$y_name', expected minecraft:oak_slab (upstream never replaces a BucketPickup)"
[ "$y_after" = true ] || fail "the edge does not read waterlogged=false after the pump"
[ "$y_dam" = false ] || fail "the picked-up edge was replaced by the damming frame"
y_fe=$(energy_amount 340 100 0)
# The visual record of the edge (read-open after the hosted run): stand east
# of the pocket looking west-down at the slab.
overworld "fill 342 98 -3 346 102 3 minecraft:air"
overworld "tp @s 344.5 99 0.5 90 25"
ctl wait 4
ctl screenshot "$SHOTS/pump-edge.png" >/dev/null || fail "the screenshot of the pump edge failed"
if [ "$SELFTEST" = Y ] || [ "$SELFTEST_Y" = 1 ]; then
    echo "(selftest: must fail): asserting the chain-cell edge was charged twice"
    [ "$y_fe" = 625 ] || fail "the pump charged $y_fe FE, expected the pre-fix double charge 625 (selftest flip: a chain-drained edge is charged once)"
fi

echo "== Z: the pump chain never expands DOWN =="
# Upstream Area.getChainBlocks walks N/S/W/E/UP only, so a water layer
# directly below the dig cell is not part of the chain: one cell is drained
# (125 FE, 1000 mB) and the below layer stays water. If DOWN were a
# direction the chain would be 2 cells, the tank 2000 mB and the debit 250.
overworld "fill 358 98 -2 362 100 2 minecraft:stone"
overworld "setblock 360 100 0 quarryplus:quarry"
say "quarryplus pump 1 360 100 0"
say "quarryplus area 360 100 0 0 1"
overworld "setblock 360 99 0 minecraft:water"
overworld "setblock 360 98 0 minecraft:water"
# A glass window on the west wall keeps both layers in view (and the water in).
overworld "setblock 359 99 0 minecraft:glass"
overworld "setblock 359 98 0 minecraft:glass"
ctl wait 4
expect_info 360 100 0 "mined 0 of 1"
say "quarryplus energy 1000 360 100 0"
ctl wait 20
expect_info 360 100 0 "875/10000 FE"
expect_info 360 100 0 "pump 1 cells"
expect_info 360 100 0 "tank 1000 mB minecraft:water"
z_dig=$(block_name 360 99 0)
z_below=$(block_name 360 98 0)
[ "$z_dig" = "minecraft:air" ] || fail "the pumped dig cell is '$z_dig', expected minecraft:air"
[ "$z_below" = "minecraft:water" ] || fail "the water below the dig became '$z_below', expected minecraft:water (the chain never expands DOWN)"
echo "  dig 360,99,0 -> $z_dig; below 360,98,0 -> $z_below"
# The visual record (read-open after the hosted run): the west glass window
# shows the drained upper cell over the untouched water layer.
overworld "fill 354 99 -2 358 102 2 minecraft:air"
overworld "setblock 356 98 0 minecraft:stone"
overworld "tp @s 356.5 99 0.5 270 15"
ctl wait 4
ctl screenshot "$SHOTS/pump-no-down.png" >/dev/null || fail "the screenshot of the no-DOWN pocket failed"
if [ "$SELFTEST" = Z ] || [ "$SELFTEST_Z" = 1 ]; then
    echo "(selftest: must fail): asserting the water below the dig was drained too"
    [ "$z_below" = "minecraft:air" ] || fail "the water below the dig is '$z_below', expected air (selftest flip: the chain never expands DOWN)"
fi

echo "== AA: the carried quarry recipe crafts in a crafting table =="
# Parity rule: a carried recipe never crafted is dead data. The quarry recipe
# ioi / gDg / iRm names four tags, all declared by the package, and is crafted
# here for real: the table's menu (grid 100-108, result 200) is read with
# `ctl screen`, the player with `ctl inventory`. The table has no block entity,
# so `ctl container X Y Z` cannot read it ("no container there" at this pin);
# the crafted id is round-tripped through a chest's container instead.
overworld "fill 396 96 -4 404 96 4 minecraft:stone"
overworld "fill 396 97 -4 404 106 4 minecraft:air"
overworld "setblock 400 100 0 minecraft:crafting_table"
overworld "tp @s 397.5 100 0.5"
ctl command "clear @s" >/dev/null || true
ctl give minecraft:iron_ingot 3 >/dev/null
ctl give minecraft:obsidian 1 >/dev/null
ctl give minecraft:diamond_pickaxe 1 >/dev/null
ctl give minecraft:diamond_pickaxe 1 >/dev/null
ctl give minecraft:dropper 1 >/dev/null
ctl give minecraft:redstone_block 1 >/dev/null
ctl give quarryplus:marker 1 >/dev/null
ctl wait 4
aa_open=$(ctl interact 400 100 0) || fail "the crafting table did not open: $aa_open"
echo "  interact: $aa_open"
ctl wait 5
aa_screen=$(ctl screen)
aa_craft=$(echo "$aa_screen" | jq -r '.craft_size // 0')
echo "  crafting screen: craft_size $aa_craft"
[ "$aa_craft" = "3" ] || fail "the crafting table did not open a 3x3 grid: $aa_screen"
# Only the player inventory (slots < 100) is a source: a grid slot that already
# holds the ingredient must never be picked up as one.
find_slot() { ctl screen | jq -r --arg item "$1" '[.slots[] | select(.item == $item and .slot < 100) | .slot][0] // empty'; }
place() { # place ITEM GRIDSLOT
    local origin
    origin=$(find_slot "$1"); [ -n "$origin" ] || fail "the inventory holds no $1"
    ctl click-slot "$origin" >/dev/null; ctl wait 1
    ctl click-slot "$2" right >/dev/null; ctl wait 1
    ctl click-slot "$origin" >/dev/null; ctl wait 1
}
place minecraft:iron_ingot 100
place minecraft:obsidian 101
place minecraft:iron_ingot 102
place minecraft:diamond_pickaxe 103
place minecraft:dropper 104
place minecraft:diamond_pickaxe 105
place minecraft:iron_ingot 106
place minecraft:redstone_block 107
place quarryplus:marker 108
aa_result=$(ctl screen | jq -c '[.slots[] | select(.slot == 200 and .item)][0] // null')
aa_count=$(echo "$aa_result" | jq -r '.count // 0')
echo "  result slot 200: $aa_result"
if [ "$SELFTEST" = AA ] || [ "$SELFTEST_AA" = 1 ]; then
    echo "(selftest: must fail): asserting the crafted output count is 2"
    [ "$aa_count" = 2 ] || fail "the crafted quarry count is $aa_count, expected 2 (selftest flip)"
fi
[ "$aa_result" != "null" ] || fail "the quarry recipe produced no result (the grid did not match)"
echo "$aa_result" | grep -q '"item":"quarryplus:quarry"' || fail "the result is not a quarry: $aa_result"
[ "$aa_count" = 1 ] || fail "the result count is $aa_count, not 1"
ctl click-slot 200 shift >/dev/null
ctl wait 5
aa_counts=$(ctl inventory | jq -c '.counts | {quarry: .["quarryplus:quarry"], iron: .["minecraft:iron_ingot"], obs: .["minecraft:obsidian"], pick: .["minecraft:diamond_pickaxe"], dropper: .["minecraft:dropper"], rsblock: .["minecraft:redstone_block"], marker: .["quarryplus:marker"]}')
echo "  inventory after the craft: $aa_counts"
aa_grid=$(ctl screen | jq -c '[.slots[] | select(.slot >= 100 and .slot <= 108 and .item)]')
echo "  grid after the craft: $aa_grid"
[ "$aa_grid" = "[]" ] || fail "the crafting grid is not empty after the craft: $aa_grid"
echo "$aa_counts" | grep -q '"quarry":1' || fail "the crafted quarry count is not 1: $aa_counts"
for k in iron obs pick dropper rsblock marker; do
    echo "$aa_counts" | grep -q "\"$k\":null" || fail "the ingredient $k was not fully consumed: $aa_counts"
done
ctl close >/dev/null
ctl wait 2
overworld "setblock 404 100 0 minecraft:chest"
ctl container 404 100 0 quarryplus:quarry 1 >/dev/null
aa_chest=$(ctl container 404 100 0)
echo "  chest container: $aa_chest"
echo "$aa_chest" | grep -q '"item":"quarryplus:quarry"' || fail "the chest does not hold the crafted quarry: $aa_chest"
echo "$aa_chest" | grep -q '"count":1' || fail "the chest quarry count is not 1: $aa_chest"

echo "== AB: the carried marker recipe crafts in a crafting table =="
# Parity rule: the second carried recipe (marker) is crafted for real too.
# glg / lrl / gl names #c:dusts/glowstone, #c:gems/lapis and a redstone torch;
# the pattern's last row is two wide, so it takes 3 glowstone and 4 lapis.
ctl command "clear @s" >/dev/null || true
ctl give minecraft:glowstone_dust 3 >/dev/null
ctl give minecraft:lapis_lazuli 4 >/dev/null
ctl give minecraft:redstone_torch 1 >/dev/null
ctl wait 4
ab_open=$(ctl interact 400 100 0) || fail "the crafting table did not open for AB: $ab_open"
echo "  interact: $ab_open"
ctl wait 5
ab_screen=$(ctl screen)
ab_craft=$(echo "$ab_screen" | jq -r '.craft_size // 0')
echo "  crafting screen: craft_size $ab_craft"
[ "$ab_craft" = "3" ] || fail "the crafting table did not open a 3x3 grid for AB: $ab_screen"
place minecraft:glowstone_dust 100
place minecraft:lapis_lazuli 101
place minecraft:glowstone_dust 102
place minecraft:lapis_lazuli 103
place minecraft:redstone_torch 104
place minecraft:lapis_lazuli 105
place minecraft:glowstone_dust 106
place minecraft:lapis_lazuli 107
ab_result=$(ctl screen | jq -c '[.slots[] | select(.slot == 200 and .item)][0] // null')
ab_count=$(echo "$ab_result" | jq -r '.count // 0')
echo "  result slot 200: $ab_result"
if [ "$SELFTEST" = AB ] || [ "$SELFTEST_AB" = 1 ]; then
    echo "(selftest: must fail): asserting the crafted marker count is 2"
    [ "$ab_count" = 2 ] || fail "the crafted marker count is $ab_count, expected 2 (selftest flip)"
fi
[ "$ab_result" != "null" ] || fail "the marker recipe produced no result (the grid did not match)"
echo "$ab_result" | grep -q '"item":"quarryplus:marker"' || fail "the result is not a marker: $ab_result"
[ "$ab_count" = 1 ] || fail "the result count is $ab_count, not 1"
ctl click-slot 200 shift >/dev/null
ctl wait 5
ab_counts=$(ctl inventory | jq -c '.counts | {marker: .["quarryplus:marker"], glow: .["minecraft:glowstone_dust"], lapis: .["minecraft:lapis_lazuli"], torch: .["minecraft:redstone_torch"]}')
echo "  inventory after the craft: $ab_counts"
ab_grid=$(ctl screen | jq -c '[.slots[] | select(.slot >= 100 and .slot <= 108 and .item)]')
echo "  grid after the craft: $ab_grid"
[ "$ab_grid" = "[]" ] || fail "the crafting grid is not empty after the marker craft: $ab_grid"
echo "$ab_counts" | grep -q '"marker":1' || fail "the crafted marker count is not 1: $ab_counts"
for k in glow lapis torch; do
    echo "$ab_counts" | grep -q "\"$k\":null" || fail "the ingredient $k was not fully consumed: $ab_counts"
done
ctl close >/dev/null
ctl wait 2

echo "== AC: the flexible marker crafts, follows its plate direction and is adopted =="
# Parity rule: the third carried recipe (flexible_marker) is crafted for real:
# ggg / mmm with green dye and markers.
ctl command "clear @s" >/dev/null || true
ctl give minecraft:green_dye 3 >/dev/null
ctl give quarryplus:marker 3 >/dev/null
ctl wait 4
ac_open=$(ctl interact 400 100 0) || fail "the crafting table did not open for AC: $ac_open"
ctl wait 5
ac_screen=$(ctl screen)
ac_craft=$(echo "$ac_screen" | jq -r '.craft_size // 0')
echo "  crafting screen: craft_size $ac_craft"
[ "$ac_craft" = "3" ] || fail "the crafting table did not open a 3x3 grid for AC: $ac_screen"
place minecraft:green_dye 100
place minecraft:green_dye 101
place minecraft:green_dye 102
place quarryplus:marker 103
place quarryplus:marker 104
place quarryplus:marker 105
ac_result=$(ctl screen | jq -c '[.slots[] | select(.slot == 200 and .item)][0] // null')
ac_count=$(echo "$ac_result" | jq -r '.count // 0')
echo "  result slot 200: $ac_result"
if [ "$SELFTEST" = ACRAFT ] || [ "$SELFTEST_ACRAFT" = 1 ]; then
    echo "(selftest: must fail): asserting the crafted flexible marker count is 2"
    [ "$ac_count" = 2 ] || fail "the crafted flexible marker count is $ac_count, expected 2 (selftest flip)"
fi
[ "$ac_result" != "null" ] || fail "the flexible marker recipe produced no result (the grid did not match)"
echo "$ac_result" | grep -q '"item":"quarryplus:flexible_marker"' || fail "the result is not a flexible marker: $ac_result"
[ "$ac_count" = 1 ] || fail "the result count is $ac_count, not 1"
ctl click-slot 200 shift >/dev/null
ctl wait 5
ac_counts=$(ctl inventory | jq -c '.counts | {flexible: .["quarryplus:flexible_marker"], dye: .["minecraft:green_dye"], marker: .["quarryplus:marker"]}')
echo "  inventory after the craft: $ac_counts"
ac_grid=$(ctl screen | jq -c '[.slots[] | select(.slot >= 100 and .slot <= 108 and .item)]')
echo "  grid after the craft: $ac_grid"
[ "$ac_grid" = "[]" ] || fail "the crafting grid is not empty after the flexible marker craft: $ac_grid"
echo "$ac_counts" | grep -q '"flexible":1' || fail "the crafted flexible marker count is not 1: $ac_counts"
for k in dye marker; do
    echo "$ac_counts" | grep -q "\"$k\":null" || fail "the ingredient $k was not fully consumed: $ac_counts"
done
ctl close >/dev/null
ctl wait 2
# The item placement stores the placer's OWN direction (west for look 90; the
# quarry stores the opposite) and initialises the box from it.
s_clear 420
s_stage 420
ctl command "clear @s" >/dev/null || true
ctl give quarryplus:flexible_marker >/dev/null
ctl wait 2
s_at 420 100 2
ctl look 90 0
ctl wait 6
ac_rot=$(ctl command "data get entity @s Rotation" | jq -r '.chat // [] | join(" ")')
echo "  player Rotation before place: $ac_rot"
ac_yaw=$(printf '%s' "$ac_rot" | sed -E 's/.*\[(-?[0-9.]+)f.*/\1/')
awk -v y="$ac_yaw" 'BEGIN { y = (y % 360 + 360) % 360; exit !(y >= 45 && y < 135) }' \
    || fail "the player does not face west before placing (Rotation: $ac_rot)"
ctl place 420 100 0 --item quarryplus:flexible_marker
ctl wait 6
ac_block=$(block_name 420 100 0)
[ "$ac_block" = "quarryplus:flexible_marker" ] || fail "the flexible marker was not placed (got '$ac_block')"
ac_nbt=$(ctl command "data get block 420 100 0" | jq -r '.chat // [] | join(" ")')
echo "  flexible marker: $ac_nbt"
for want in 'minX: 410' 'minY: 100' 'minZ: -5' 'maxX: 420' 'maxY: 100' 'maxZ: 5' 'direction: "west"'; do
    case "$ac_nbt" in
        *"$want"*) ;;
        *) fail "the placed flexible marker lacks '$want': $ac_nbt" ;;
    esac
done
ctl screenshot "$SHOTS/flexible-marker.png" >/dev/null || fail "the screenshot of the flexible marker failed"
# A forward move grows the bound the plate points at: west moves minX, and
# after merging direction north the same move moves minZ instead.
say "quarryplus flexible forward 1 420 100 0"
ctl wait 4
ac_msg=$(ctl messages 10 | jq -r '.chat[]' | grep -m1 'Flexible marker' || true)
echo "  move west: $ac_msg"
case "$ac_msg" in
    *"min (409, 100, -5)"*"max (420, 100, 5)"*"direction west."*) ;;
    *) fail "the forward move did not follow the west plate: $ac_msg" ;;
esac
ctl command "data merge block 420 100 0 {direction:\"north\"}" >/dev/null
say "quarryplus flexible forward 1 420 100 0"
ctl wait 4
ac_msg=$(ctl messages 10 | jq -r '.chat[]' | grep -m1 'Flexible marker' || true)
echo "  move north: $ac_msg"
case "$ac_msg" in
    *"min (409, 100, -6)"*"max (420, 100, 5)"*"direction north."*) ;;
    *) fail "the forward move did not follow the north plate: $ac_msg" ;;
esac
# First-tick adoption: the quarry's west cell holds the flexible marker, whose
# own 9 x 11 box (with assumeY) is the dig: 8 x 4 x 10 = 320, not the 324
# placement default.
overworld "setblock 421 100 0 quarryplus:quarry"
ctl wait 6
expect_info 421 100 0 "mined 0 of 400"
ac_after=$(block_name 420 100 0)
echo "  flexible marker after adoption: $ac_after"
[ "$ac_after" = "minecraft:air" ] || fail "the flexible marker at 420 was not consumed (got '$ac_after')"
ac_refund=$(container_count 421 100 0 quarryplus:flexible_marker)
echo "  refunded flexible markers: $ac_refund"
[ "$ac_refund" = 1 ] || fail "the quarry refunded $ac_refund flexible markers, expected 1"
if [ "$SELFTEST" = AC ] || [ "$SELFTEST_AC" = 1 ]; then
    echo "(selftest: must fail): asserting the adopted total is the 324 placement default"
    expect_info 421 100 0 "mined 0 of 324"
fi

echo "== AD: the chunk marker keeps its own chunk box, moves and is adopted =="
# Upstream ChunkMarkerBlock/ChunkMarkerEntity: a marker whose link is its own
# X/Z rectangle (one chunk each way by default) with a Y range, oriented by
# the placer's head direction. Its GUI's six buttons only move size/minY/maxY,
# so /quarryplus chunk is the command representation of that screen, as
# /quarryplus flexible is for the flexible marker.
ctl command "clear @s" >/dev/null || true
ctl give minecraft:redstone 3 >/dev/null
ctl give quarryplus:marker 3 >/dev/null
overworld "tp @s 397.5 100 0.5"
ctl wait 4
ad_open=$(ctl interact 400 100 0) || fail "the crafting table did not open for AD: $ad_open"
ctl wait 5
ad_craft=$(ctl screen | jq -r '.craft_size // 0')
echo "  crafting screen: craft_size $ad_craft"
[ "$ad_craft" = "3" ] || fail "the crafting table did not open a 3x3 grid for AD: $ad_craft"
place minecraft:redstone 100
place minecraft:redstone 101
place minecraft:redstone 102
place quarryplus:marker 103
place quarryplus:marker 104
place quarryplus:marker 105
ad_result=$(ctl screen | jq -c '[.slots[] | select(.slot == 200 and .item)][0] // null')
ad_count=$(echo "$ad_result" | jq -r '.count // 0')
echo "  result slot 200: $ad_result"
if [ "$SELFTEST" = ADRAFT ] || [ "$SELFTEST_ADRAFT" = 1 ]; then
    echo "(selftest: must fail): asserting the crafted chunk marker count is 2"
    [ "$ad_count" = 2 ] || fail "the crafted chunk marker count is $ad_count, expected 2 (selftest flip)"
fi
[ "$ad_result" != "null" ] || fail "the chunk marker recipe produced no result (the grid did not match)"
echo "$ad_result" | grep -q '"item":"quarryplus:chunk_marker"' || fail "the result is not a chunk marker: $ad_result"
[ "$ad_count" = 1 ] || fail "the result count is $ad_count, not 1"
ctl click-slot 200 shift >/dev/null
ctl wait 5
ad_counts=$(ctl inventory | jq -c '.counts | {chunk: .["quarryplus:chunk_marker"], redstone: .["minecraft:redstone"], marker: .["quarryplus:marker"]}')
echo "  inventory after the craft: $ad_counts"
ad_grid=$(ctl screen | jq -c '[.slots[] | select(.slot >= 100 and .slot <= 108 and .item)]')
echo "  grid after the craft: $ad_grid"
[ "$ad_grid" = "[]" ] || fail "the crafting grid is not empty after the chunk marker craft: $ad_grid"
echo "$ad_counts" | grep -q '"chunk":1' || fail "the crafted chunk marker count is not 1: $ad_counts"
for k in redstone marker; do
    echo "$ad_counts" | grep -q "\"$k\":null" || fail "the ingredient $k was not fully consumed: $ad_counts"
done
ctl close >/dev/null
ctl wait 2
# The item placement stores the placer's head direction on X/Z (upstream
# setPlacedBy: z positive under 90 or from 270 degrees, x positive past 180)
# and initialises Y to the marker's own cell.
s_clear 440
s_stage 440
ctl command "clear @s" >/dev/null || true
ctl give quarryplus:chunk_marker >/dev/null
ctl wait 2
s_at 440 100 2
ctl look 90 0
ctl wait 6
ad_rot=$(ctl command "data get entity @s Rotation" | jq -r '.chat // [] | join(" ")')
echo "  player Rotation before place: $ad_rot"
ad_yaw=$(printf '%s' "$ad_rot" | sed -E 's/.*\[(-?[0-9.]+)f.*/\1/')
awk -v y="$ad_yaw" 'BEGIN { y = (y % 360 + 360) % 360; exit !(y >= 45 && y < 135) }' \
    || fail "the player does not face west before placing (Rotation: $ad_rot)"
ctl place 440 100 0 --item quarryplus:chunk_marker
ctl wait 6
ad_block=$(block_name 440 100 0)
[ "$ad_block" = "quarryplus:chunk_marker" ] || fail "the chunk marker was not placed (got '$ad_block')"
ad_nbt=$(ctl command "data get block 440 100 0" | jq -r '.chat // [] | join(" ")')
echo "  chunk marker: $ad_nbt"
for want in 'xDirection: "NEGATIVE"' 'zDirection: "NEGATIVE"' 'size: 16' 'minY: 100' 'maxY: 100'; do
    case "$ad_nbt" in
        *"$want"*) ;;
        *) fail "the placed chunk marker lacks '$want': $ad_nbt" ;;
    esac
done
# The visual record (read-open after the hosted run): the marker post,
# standing east of it and looking west.
overworld "tp @s 444.5 97 0.5"
ctl look 90 -15
ctl wait 4
ctl screenshot "$SHOTS/chunk-marker.png" >/dev/null || fail "the screenshot of the chunk marker failed"
# The screen's size/top/bottom buttons move these bounds; the command does
# the same and echoes the new box and its chunk rectangle.
say "quarryplus chunk 4 98 102 440 100 0"
ctl wait 4
ad_msg=$(ctl messages 10 | jq -r '.chat[]' | grep -m1 'Chunk marker' || true)
echo "  move: $ad_msg"
for want in 'size 4' 'min (435, 98, -5)' 'max (440, 102, 0)' 'chunks [27..27] x [-1..0]'; do
    case "$ad_msg" in
        *"$want"*) ;;
        *) fail "the move reply lacks '$want': $ad_msg" ;;
    esac
done
ad_after=$(ctl command "data get block 440 100 0" | jq -r '.chat // [] | join(" ")')
echo "  chunk marker after the move: $ad_after"
for want in 'size: 4' 'minY: 98' 'maxY: 102'; do
    case "$ad_after" in
        *"$want"*) ;;
        *) fail "the moved chunk marker lacks '$want': $ad_after" ;;
    esac
done
# A quarry beside the marker adopts its link at first tick (the marker's own
# box, assumeY interior), consuming the marker and refunding one item.
overworld "setblock 441 100 0 quarryplus:quarry"
ctl wait 8
expect_info 441 100 0 "mined 0 of 64"
ad_gone=$(block_name 440 100 0)
echo "  chunk marker after adoption: $ad_gone"
[ "$ad_gone" = "minecraft:air" ] || fail "the chunk marker at 440 was not consumed (got '$ad_gone')"
ad_refund=$(container_count 441 100 0 quarryplus:chunk_marker)
echo "  refunded chunk markers: $ad_refund"
[ "$ad_refund" = 1 ] || fail "the quarry refunded $ad_refund chunk markers, expected 1"
if [ "$SELFTEST" = AD ] || [ "$SELFTEST_AD" = 1 ]; then
    echo "(selftest: must fail): asserting the adopted total is the flexible marker's 400"
    expect_info 441 100 0 "mined 0 of 400"
fi

echo "== AE: a working quarry holds its own chunk ticket and releases it =="
# Upstream QuarryChunkLoader (enableChunkLoader defaults true): the quarry
# forces its own chunk with setChunkForced while it is working and releases
# it when the state stops working. At this pin the ticket-controller surface
# replaces setChunkForced, and /quarryplus chunks is its readout.
chunk_tickets() { # chunk_tickets X Y Z
    say "quarryplus chunks $1 $2 $3"
    ctl wait 3 >/dev/null
    ctl messages 10 | jq -r '.chat[]' | grep -m1 'Quarry chunk tickets' || true
}
q_clear 460
overworld "fill 460 94 0 460 99 0 minecraft:stone"
overworld "setblock 460 100 0 quarryplus:quarry"
say "quarryplus area 460 100 0 0 6"
ctl wait 6
expect_info 460 100 0 "mined 0 of 6"
ae_fresh=$(chunk_tickets 460 100 0)
echo "  tickets before working: $ae_fresh"
[ "$ae_fresh" = "Quarry chunk tickets: none." ] || fail "an idle quarry holds '$ae_fresh', expected none"
say "quarryplus energy 74 460 100 0"
ctl wait 40
expect_info 460 100 0 "0/10000 FE, mined 2 of 6"
ae_working=$(chunk_tickets 460 100 0)
echo "  tickets while working: $ae_working"
[ "$ae_working" = "Quarry chunk tickets: 1 at [28, 0]." ] \
    || fail "the working quarry holds '$ae_working', expected one ticket at its chunk [28, 0]"
say "quarryplus energy 1000 460 100 0"
ctl wait 100
expect_info 460 100 0 "mined 6 of 6"
ae_done=$(chunk_tickets 460 100 0)
echo "  tickets after finishing: $ae_done"
[ "$ae_done" = "Quarry chunk tickets: none." ] || fail "the finished quarry still holds '$ae_done'"
if [ "$SELFTEST" = AE ] || [ "$SELFTEST_AE" = 1 ]; then
    echo "(selftest: must fail): asserting the finished quarry still holds a ticket"
    [ "$ae_done" = "Quarry chunk tickets: 1 at [28, 0]." ] \
        || fail "the finished quarry reads '$ae_done', expected a held ticket (selftest flip)"
fi

echo "== AF: the advanced quarry breaks a whole column per target =="
# Upstream AdvQuarryEntity: one target is an (x, z) column from the quarry's
# y-1 down to the DigMinY floor. A target pays searchBase (1.25 FE per block
# of its Y) before its column is planned, then the column's blocks cost the
# 30 FE base (45 for stone) and each fluid cell 125 FE.
af_clear() { # af_clear X
    overworld "tp @s $1.5 97 3.5"
    ctl wait 4
    overworld "fill $(($1 - 2)) 96 -3 $(($1 + 2)) 104 3 minecraft:air"
    overworld "fill $(($1 - 2)) 96 -3 $(($1 + 2)) 96 3 minecraft:stone"
}
adv_info() { # adv_info X Y Z
    say "quarryplus info $1 $2 $3"
    ctl wait 3 >/dev/null
    ctl messages 10 | jq -r '.chat[]' | grep -m1 'Adv Quarry:' || true
}
adv_tank_amount() { # adv_tank_amount X Y Z
    adv_info "$1" "$2" "$3" | sed -n 's/.*tank \([0-9]*\) mB.*/\1/p'
}
expect_adv_info() { # expect_adv_info X Y Z TEXT
    local line
    line=$(adv_info "$1" "$2" "$3")
    echo "  adv info($1,$2,$3): $line"
    case "$line" in
        *"$4"*) ;;
        *) fail "expected /quarryplus info to say '$4', got '$line'" ;;
    esac
}
af_clear 500
overworld "setblock 500 99 0 minecraft:stone"
overworld "setblock 500 98 0 minecraft:stone"
overworld "setblock 500 97 0 minecraft:stone"
overworld "setblock 500 100 0 quarryplus:adv_quarry"
ctl wait 6
say "quarryplus floor 98 500 100 0"
ctl wait 2
say "quarryplus area 500 100 0 0 1"
ctl wait 4
expect_adv_info 500 100 0 "mined 0 of 1"
expect_adv_info 500 100 0 "0/50000 FE"
say "quarryplus energy 500 500 100 0"
ctl wait 4
ctl wait 60
# 1.25 FE x 99 (the target's Y) = 123 search + 2 stone x 45 = 213; 500 - 213 = 287.
expect_adv_info 500 100 0 "287/50000 FE, mined 1 of 1, done"
for cell in "500 99 0" "500 98 0"; do
    af_block=$(block_name $cell)
    [ "$af_block" = "minecraft:air" ] || fail "the advanced quarry left $af_block at $cell"
done
af_below=$(block_name 500 97 0)
[ "$af_below" = "minecraft:stone" ] || fail "the advanced quarry mined below its floor (got '$af_below')"
af_count=$(container_count 500 100 0 minecraft:cobblestone)
[ "$af_count" = 2 ] || fail "the advanced quarry collected $af_count cobblestone, expected 2"
echo "  column 99/98 -> air, 97 -> $af_below; inventory $af_count"
overworld "tp @s 503.5 97 0.5"
ctl look 90 -15
ctl wait 4
ctl screenshot "$SHOTS/adv-quarry.png" >/dev/null || fail "the screenshot of the advanced quarry failed"
if [ "$SELFTEST" = AF ] || [ "$SELFTEST_AF" = 1 ]; then
    echo "(selftest: must fail): asserting the advanced quarry kept all 500 FE"
    expect_adv_info 500 100 0 "500/50000 FE"
fi
# The carried adv_quarry recipe is crafted for real too (parity rule): its
# dhd/qsq/eie pattern names #c:storage_blocks/diamond, #c:storage_blocks/emerald,
# #c:nether_stars and the quarry, all declared by the package.
overworld "fill 396 96 -4 404 96 4 minecraft:stone"
overworld "fill 396 97 -4 404 106 4 minecraft:air"
overworld "setblock 400 100 0 minecraft:crafting_table"
overworld "tp @s 397.5 100 0.5"
ctl command "clear @s" >/dev/null || true
ctl give minecraft:diamond_block 2 >/dev/null
ctl give minecraft:emerald_block 2 >/dev/null
ctl give minecraft:dragon_head 1 >/dev/null
ctl give minecraft:nether_star 1 >/dev/null
ctl give minecraft:ender_eye 1 >/dev/null
ctl give quarryplus:quarry 2 >/dev/null
ctl wait 4
af_open=$(ctl interact 400 100 0) || fail "the crafting table did not open for AF: $af_open"
echo "  interact: $af_open"
ctl wait 5
af_screen=$(ctl screen)
af_craft=$(echo "$af_screen" | jq -r '.craft_size // 0')
echo "  crafting screen: craft_size $af_craft"
[ "$af_craft" = "3" ] || fail "the crafting table did not open a 3x3 grid for AF: $af_screen"
place minecraft:diamond_block 100
place minecraft:dragon_head 101
place minecraft:diamond_block 102
place quarryplus:quarry 103
place minecraft:nether_star 104
place quarryplus:quarry 105
place minecraft:emerald_block 106
place minecraft:ender_eye 107
place minecraft:emerald_block 108
af_result=$(ctl screen | jq -c '[.slots[] | select(.slot == 200 and .item)][0] // null')
af_count=$(echo "$af_result" | jq -r '.count // 0')
echo "  result slot 200: $af_result"
[ "$af_result" != "null" ] || fail "the advanced quarry recipe produced no result (the grid did not match)"
echo "$af_result" | grep -q '"item":"quarryplus:adv_quarry"' || fail "the result is not an advanced quarry: $af_result"
[ "$af_count" = 1 ] || fail "the result count is $af_count, not 1"
ctl click-slot 200 shift >/dev/null
ctl wait 5
af_counts=$(ctl inventory | jq -c '.counts | {adv: .["quarryplus:adv_quarry"], diamond: .["minecraft:diamond_block"], emerald: .["minecraft:emerald_block"], head: .["minecraft:dragon_head"], star: .["minecraft:nether_star"], eye: .["minecraft:ender_eye"], quarry: .["quarryplus:quarry"]}')
echo "  inventory after the craft: $af_counts"
af_grid=$(ctl screen | jq -c '[.slots[] | select(.slot >= 100 and .slot <= 108 and .item)]')
echo "  grid after the craft: $af_grid"
[ "$af_grid" = "[]" ] || fail "the crafting grid is not empty after the advanced quarry craft: $af_grid"
echo "$af_counts" | grep -q '"adv":1' || fail "the crafted advanced quarry count is not 1: $af_counts"
for k in diamond emerald head star eye quarry; do
    echo "$af_counts" | grep -q "\"$k\":null" || fail "the ingredient $k was not fully consumed: $af_counts"
done
ctl close >/dev/null
ctl wait 2

echo "== AF2: the advanced quarry charges a fluid cell once and stores no drop =="
# The gate (gate-advquarry-fluidcells.txt): the column plan's fluid branch is
# exclusive with the break branch (upstream AdvQuarryEntity.java:549-587,
# src/lib.rs:1828-1843), so a fluid cell is charged 125 FE once; the drain pass
# stores nothing for it (upstream :598-608, src/lib.rs:1866-1873). A sealed
# pocket holds one stone cell over one water source in the single column, so
# 500 FE pays 123 search (1.25 x 99) + 45 stone + 125 fluid = 293, leaving 207.
af_clear 500
overworld "fill 498 97 -2 502 101 2 minecraft:stone"
overworld "fill 499 99 -1 501 100 1 minecraft:air"
overworld "setblock 500 99 0 minecraft:stone"
overworld "setblock 500 98 0 minecraft:water"
overworld "setblock 500 100 0 quarryplus:adv_quarry"
ctl wait 6
say "quarryplus floor 98 500 100 0"
ctl wait 2
say "quarryplus area 500 100 0 0 1"
ctl wait 4
expect_adv_info 500 100 0 "mined 0 of 1"
expect_adv_info 500 100 0 "0/50000 FE"
say "quarryplus energy 500 500 100 0"
ctl wait 4
ctl wait 60
# 500 - 123 - 45 - 125 = 207: the fluid cell was charged once, as a fluid.
expect_adv_info 500 100 0 "207/50000 FE, mined 1 of 1, done"
# The drained source's bucket is the machine's fluid storage (upstream
# MachineStorage.addFluid), now a bounded tank instead of the nine slots.
expect_adv_info 500 100 0 "tank 1000 mB minecraft:water"
af2_top=$(block_name 500 99 0)
af2_cell=$(block_name 500 98 0)
af2_below=$(block_name 500 97 0)
[ "$af2_top" = "minecraft:air" ] || fail "the stone above the fluid is '$af2_top', expected minecraft:air"
[ "$af2_cell" = "minecraft:air" ] || fail "the drained fluid cell is '$af2_cell', expected minecraft:air"
[ "$af2_below" = "minecraft:stone" ] || fail "the block below the floor is '$af2_below', expected minecraft:stone"
af2_cobble=$(container_count 500 100 0 minecraft:cobblestone)
af2_bucket=$(container_count 500 100 0 minecraft:water_bucket)
[ "$af2_cobble" = 1 ] || fail "the advanced quarry collected $af2_cobble cobblestone, expected 1"
[ "$af2_bucket" = 0 ] || fail "the drained fluid cell stored $af2_bucket water buckets, expected none"
echo "  column 99/98 -> air, 97 -> $af2_below; inventory cobblestone $af2_cobble, water buckets $af2_bucket"
overworld "tp @s 503.5 97 0.5"
ctl look 90 -15
ctl wait 4
ctl screenshot "$SHOTS/adv-quarry-fluid.png" >/dev/null || fail "the screenshot of the advanced quarry fluid column failed"
if [ "$SELFTEST" = AF2 ] || [ "$SELFTEST_AF2" = 1 ]; then
    echo "(selftest: must fail): asserting the fluid cell was not charged"
    expect_adv_info 500 100 0 "332/50000 FE"
fi

echo "== AF3: the advanced quarry damms a frame-edge fluid =="
# Upstream AdvQuarryEntity.removeEdgeFluid/removeFluidAtXZ (678-720): for each
# target column the frame-edge columns at that XZ are swept from the machine's
# Y-1 down to strictly above the DigMinY floor (y > floor - the column pass
# above uses y >= floor), each fluid cell costs 125 FE and is dammed with
# quarryplus:frame[damming=true]. A sealed source at the frame edge 499,99,0
# costs 123 search + 45 stone + 125 edge = 293; without it the same scene costs
# 168 (500 - 332). The floor-layer source at 499,98,-1 is never swept, so it
# stays water in both scenes.
af3_scene() { # af3_scene EDGE(0|1)
    af_clear 500
    overworld "fill 498 97 -2 502 101 2 minecraft:stone"
    overworld "fill 499 99 -1 501 100 1 minecraft:air"
    overworld "setblock 500 99 0 minecraft:stone"
    overworld "setblock 500 98 0 minecraft:air"
    overworld "setblock 499 98 -1 minecraft:water"
    if [ "$1" = 1 ]; then
        overworld "fill 499 99 -1 499 99 1 minecraft:stone"
        overworld "setblock 499 99 0 minecraft:water"
    fi
    overworld "setblock 500 100 0 quarryplus:adv_quarry"
    ctl wait 6
    say "quarryplus floor 98 500 100 0"
    ctl wait 2
    say "quarryplus area 500 100 0 0 1"
    ctl wait 4
    expect_adv_info 500 100 0 "mined 0 of 1"
    expect_adv_info 500 100 0 "0/50000 FE"
    say "quarryplus energy 500 500 100 0"
    ctl wait 4
    ctl wait 60
}
af3_scene 0
expect_adv_info 500 100 0 "332/50000 FE, mined 1 of 1, done"
# No fluid was drained in this scene, so the machine's tank is empty.
expect_adv_info 500 100 0 "tank empty"
af3_floor=$(block_name 499 98 -1)
[ "$af3_floor" = "minecraft:water" ] || fail "the floor-layer fluid changed without an edge sweep (got '$af3_floor')"
af3_scene 1
expect_adv_info 500 100 0 "207/50000 FE, mined 1 of 1, done"
# The edge source was drained into the machine's tank, not discarded.
expect_adv_info 500 100 0 "tank 1000 mB minecraft:water"
af3_tank=$(adv_tank_amount 500 100 0)
af3_dam=$(block_is 499 99 0 'quarryplus:frame[damming=true]')
af3_floor=$(block_name 499 98 -1)
[ "$af3_dam" = true ] || fail "the frame-edge fluid was not dammed (499,99,0 reads $af3_dam)"
[ "$af3_floor" = "minecraft:water" ] || fail "the floor-layer fluid was swept (got '$af3_floor')"
echo "  499,99,0 -> frame[damming=true]: $af3_dam; floor layer 499,98,-1 -> $af3_floor; tank $af3_tank mB"
overworld "tp @s 503.5 97 0.5"
ctl look 90 -15
ctl wait 4
ctl screenshot "$SHOTS/adv-quarry-edge.png" >/dev/null || fail "the screenshot of the advanced quarry edge failed"
if [ "$SELFTEST" = AF3 ] || [ "$SELFTEST_AF3" = 1 ]; then
    echo "(selftest: must fail): asserting the edge fluid was not charged"
    expect_adv_info 500 100 0 "332/50000 FE"
fi
if [ "$SELFTEST" = AF3TANK ] || [ "$SELFTEST_AF3TANK" = 1 ]; then
    echo "(selftest: must fail): asserting the advanced quarry's tank is empty"
    [ "$af3_tank" = 0 ] || fail "the advanced quarry tank holds $af3_tank mB, expected 0 (selftest flip)"
fi

echo "== AF4: the advanced quarry picks a waterlogged fluid cell up with a bucket =="
# Upstream AdvQuarryEntity's drain loop goes through FluidDrain.drainSourceInto:
# a BucketPickup block (a waterlogged slab) decides its own post-removal state -
# the block stays, un-waterlogged - and its picked bucket goes to the machine's
# fluid storage; the port wrote air over every fluid cell and kept the bucket as
# an item because the advanced quarry had no tank. The same 293 FE as AF2 is
# charged (123 search + 45 stone + 125 fluid), so 500 FE leaves 207, the slab
# survives and its 1000 mB sit in the tank (no water bucket in the slots).
af_clear 500
overworld "fill 498 97 -2 502 101 2 minecraft:stone"
overworld "fill 499 99 -1 501 100 1 minecraft:air"
overworld "setblock 500 99 0 minecraft:stone"
overworld "setblock 500 98 0 minecraft:oak_slab[waterlogged=true]"
overworld "setblock 500 100 0 quarryplus:adv_quarry"
ctl wait 6
say "quarryplus floor 98 500 100 0"
ctl wait 2
say "quarryplus area 500 100 0 0 1"
ctl wait 4
expect_adv_info 500 100 0 "mined 0 of 1"
expect_adv_info 500 100 0 "0/50000 FE"
say "quarryplus energy 500 500 100 0"
ctl wait 4
ctl wait 60
expect_adv_info 500 100 0 "207/50000 FE, mined 1 of 1, done"
# The picked-up bucket is the machine's fluid storage, not an item in the slots.
expect_adv_info 500 100 0 "tank 1000 mB minecraft:water"
af4_slab=$(block_name 500 98 0)
af4_dry=$(block_is 500 98 0 'minecraft:oak_slab[waterlogged=false]')
af4_cobble=$(container_count 500 100 0 minecraft:cobblestone)
af4_bucket=$(container_count 500 100 0 minecraft:water_bucket)
af4_tank=$(adv_tank_amount 500 100 0)
[ "$af4_slab" = "minecraft:oak_slab" ] || fail "the picked-up slab is '$af4_slab', expected minecraft:oak_slab"
[ "$af4_dry" = true ] || fail "the picked-up slab does not read waterlogged=false (got $af4_dry)"
[ "$af4_cobble" = 1 ] || fail "the advanced quarry collected $af4_cobble cobblestone, expected 1"
[ "$af4_bucket" = 0 ] || fail "the picked-up bucket stored $af4_bucket water buckets in the slots, expected none (the tank holds it)"
echo "  slab 500,98,0 -> $af4_slab (waterlogged=false: $af4_dry); inventory cobblestone $af4_cobble, water buckets $af4_bucket, tank $af4_tank mB"
overworld "tp @s 503.5 97 0.5"
ctl look 90 -15
ctl wait 4
ctl screenshot "$SHOTS/adv-quarry-bucket.png" >/dev/null || fail "the screenshot of the advanced quarry bucket pickup failed"
if [ "$SELFTEST" = AF4 ] || [ "$SELFTEST_AF4" = 1 ]; then
    echo "(selftest: must fail): asserting the picked-up bucket was not stored"
    [ "$af4_tank" = 0 ] || fail "the advanced quarry tank holds $af4_tank mB from the picked-up slab, expected 0 (selftest flip)"
fi

echo "== AF5: the advanced quarry sweeps entities at every column target =="
# Gate: upstream AdvQuarryEntity.breakBlocks (:498-530) sweeps the COLUMN box
# new AABB(x - 5, digMinY - 5, z - 5, x + 5, getBlockPos().getY() - 1, z + 5)
# at EVERY column target - there is no x/z%3 rule (that is the plain
# quarry's) - reached only while hasEnoughEnergy() holds (serverTick :93-96).
# x=500 is not a multiple of 3, so a plain-quarry rule would never sweep here:
# the item being collected proves the advanced quarry's own rule. The box is
# the whole column, not one block's cube: an entity six blocks away in x is
# outside it and stays. The 0-FE leg is the energy gate.
af_clear 500
overworld "setblock 500 99 0 minecraft:stone"
overworld "setblock 500 98 0 minecraft:stone"
overworld "setblock 500 100 0 quarryplus:adv_quarry"
ctl wait 6
say "quarryplus floor 98 500 100 0"
ctl wait 2
say "quarryplus area 500 100 0 0 1"
ctl wait 4
summon_item() { # summon_item X Y Z
    overworld "summon minecraft:item $1 $2 $3 {Item:{id:\"minecraft:diamond\",count:3},NoGravity:1b,PickupDelay:32767s}"
    ctl wait 2
}
# 1: no FE - the sweep does not run (upstream's hasEnoughEnergy gate).
summon_item 502 98 1
af5_before=$(item_count)
echo "  no-FE diamond entities before: $af5_before ($(item_dump))"
[ "$af5_before" = 1 ] || fail "the summoned no-FE diamond entity is not there ($af5_before)"
ctl wait 20
af5_gate=$(item_count)
af5_gate_stored=$(container_count 500 100 0 minecraft:diamond)
echo "  no-FE control: diamond entities $af5_gate, container diamonds $af5_gate_stored"
[ "$af5_gate" = 1 ] || fail "the 0-FE advanced quarry swept the diamond entity ($af5_gate left)"
[ "$af5_gate_stored" = 0 ] || fail "the 0-FE advanced quarry stored $af5_gate_stored diamonds, expected 0"
# 2: FE - the column target (x=500, not a multiple of 3) sweeps the column box.
say "quarryplus energy 500 500 100 0"
ctl wait 4
ctl wait 60
expect_adv_info 500 100 0 "287/50000 FE, mined 1 of 1, done"
af5_stored=$(container_count 500 100 0 minecraft:diamond)
af5_after=$(item_count)
echo "  sweep target: container diamonds $af5_stored, diamond entities left $af5_after ($(item_dump))"
[ "$af5_stored" = 3 ] || fail "the advanced quarry stored $af5_stored diamonds, expected 3"
[ "$af5_after" = 0 ] || fail "the swept diamond entity is still in the world ($af5_after)"
# 3: an entity outside the column box (506 > x + 5) is kept.
summon_item 506 98 1
af5_out_before=$(item_count)
[ "$af5_out_before" = 1 ] || fail "the summoned outside-box diamond entity is not there ($af5_out_before)"
say "quarryplus area 500 100 0 0 1"
say "quarryplus energy 500 500 100 0"
ctl wait 4
ctl wait 60
af5_out_stored=$(container_count 500 100 0 minecraft:diamond)
af5_out_left=$(item_count)
echo "  outside-box control: container diamonds $af5_out_stored, diamond entities left $af5_out_left"
[ "$af5_out_stored" = 3 ] || fail "the outside-box control stored $af5_out_stored diamonds, expected 3"
[ "$af5_out_left" = 1 ] || fail "the outside-box control lost its diamond entity ($af5_out_left left)"
# 4: the chest-minecart sweep runs in the same column box.
overworld "execute positioned 506 98 1 run kill @e[type=minecraft:item,distance=..2]"
ctl wait 2
overworld "summon minecraft:chest_minecart 502 98 1 {Items:[{Slot:0b,id:\"minecraft:diamond\",count:2}]}"
ctl wait 2
af5_cart=$(cart_probe 502 98 1)
echo "  chest minecart contents before: $af5_cart"
case "$af5_cart" in
    *minecraft:diamond*) ;;
    *) fail "the summoned chest minecart holds no diamond ($af5_cart)" ;;
esac
say "quarryplus area 500 100 0 0 1"
say "quarryplus energy 500 500 100 0"
ctl wait 4
ctl wait 60
af5_cart_stored=$(container_count 500 100 0 minecraft:diamond)
af5_cart_left=$(cart_exists 502 98 1)
echo "  minecart sweep: container diamonds $af5_cart_stored, chest minecart after: $af5_cart_left"
[ "$af5_cart_stored" = 5 ] || fail "the advanced quarry stored $af5_cart_stored diamonds after the cart, expected 5"
case "$af5_cart_left" in
    *"No entity was found"*) ;;
    *) fail "the swept chest minecart is still in the world ($af5_cart_left)" ;;
esac
overworld "tp @s 503.5 97 0.5"
ctl look 90 -15
ctl wait 4
ctl screenshot "$SHOTS/adv-quarry-sweep.png" >/dev/null || fail "the screenshot of the advanced quarry sweep failed"
if [ "$SELFTEST" = AF5 ] || [ "$SELFTEST_AF5" = 1 ]; then
    echo "(selftest: must fail): asserting the swept diamonds were not stored"
    [ "$af5_cart_stored" = 0 ] || fail "the advanced quarry stored $af5_cart_stored diamonds, expected 0 (selftest flip)"
fi

echo "== AF6: the advanced quarry sweeps falling blocks into its slots =="
# Upstream AdvQuarryEntity.breakBlocks sweeps FallingBlockEntity in the column
# box: the carried BlockState's block item goes through the item converter
# into storage, then the entity is discarded. The carried state is read
# through ServerHost::entity_nbt (BlockState -> id / legacy Name) and resolved
# with Host::block_key + Host::block_item. The 0-FE leg is the energy gate.
af_clear 500
overworld "setblock 500 99 0 minecraft:stone"
overworld "setblock 500 98 0 minecraft:stone"
overworld "setblock 500 100 0 quarryplus:adv_quarry"
ctl wait 6
say "quarryplus floor 98 500 100 0"
ctl wait 2
say "quarryplus area 500 100 0 0 1"
ctl wait 4
summon_falling() { # summon_falling X Y Z BLOCK
    overworld "execute positioned $1 $2 $3 run kill @e[type=minecraft:falling_block,distance=..12]"
    overworld "summon minecraft:falling_block $1 $2 $3 {BlockState:\"$4\",NoGravity:1b,Time:1}"
    ctl wait 2
}
falling_state() { # falling_state X Y Z: the nearest falling block's carried state (or the no-entity text)
    ctl command "execute positioned $1 $2 $3 run data get entity @e[type=minecraft:falling_block,distance=..8,limit=1] BlockState" \
        | jq -r '.chat // [] | join(" ")'
}
summon_falling 502 98 1 minecraft:stone
af6_before=$(falling_state 502 98 1)
echo "  falling block before: $af6_before"
case "$af6_before" in
    *minecraft:stone*) ;;
    *) fail "the summoned falling block does not carry minecraft:stone ($af6_before)" ;;
esac
af6_gate=$(container_count 500 100 0 minecraft:stone)
[ "$af6_gate" = 0 ] || fail "the 0-FE advanced quarry stored $af6_gate stone, expected 0"
say "quarryplus energy 500 500 100 0"
ctl wait 4
ctl wait 60
af6_stored=$(container_count 500 100 0 minecraft:stone)
af6_after=$(falling_state 502 98 1)
echo "  sweep target: container stone $af6_stored, falling block after: $af6_after"
[ "$af6_stored" = 1 ] || fail "the advanced quarry stored $af6_stored stone from the falling block, expected 1"
case "$af6_after" in
    *"No entity was found"*) ;;
    *) fail "the swept falling block is still in the world ($af6_after)" ;;
esac
if [ "$SELFTEST" = AF6 ] || [ "$SELFTEST_AF6" = 1 ]; then
    echo "(selftest: must fail): asserting the falling block was not stored"
    [ "$af6_stored" = 0 ] || fail "the advanced quarry stored $af6_stored stone from the falling block, expected 0 (selftest flip)"
fi

echo "== AF7: the advanced quarry sweeps experience orbs with the exp module =="
# Upstream sweeps ExperienceOrb in the column box when the exp module is
# installed (getExpModule). The stored points are the block entity's
# expPoints int (the plain quarry's N phase), read with
# `data get block ... expPoints`.
af_clear 500
overworld "setblock 500 99 0 minecraft:stone"
overworld "setblock 500 98 0 minecraft:stone"
overworld "setblock 500 100 0 quarryplus:adv_quarry"
ctl wait 6
say "quarryplus floor 98 500 100 0"
ctl wait 2
say "quarryplus area 500 100 0 0 1"
ctl wait 4
ctl command "data merge block 500 100 0 {exp:1}" >/dev/null || true
# Keep the player out of the orb's seek range, standing on a floor of its own.
overworld "fill 514 96 -2 518 96 2 minecraft:stone"
overworld "tp @s 516.5 97 0.5"
ctl wait 4
overworld "execute positioned 502 98 1 run kill @e[type=minecraft:experience_orb,distance=..12]"
overworld "summon minecraft:experience_orb 502 98 1 {Value:7s,NoGravity:1b}"
ctl wait 2
be_exp() { # be_exp X Y Z: the stored experience points from the block entity
    ctl command "data get block $1 $2 $3 expPoints" | jq -r '.chat // [] | join(" ")' | grep -oE '[0-9]+$' || true
}
af7_before=$(be_exp 500 100 0)
echo "  exp before: ${af7_before:-none}"
[ -z "$af7_before" ] || [ "$af7_before" = 0 ] || fail "the fresh advanced quarry already stores $af7_before exp"
orb_before=$(ctl command "execute positioned 502 98 1 run data get entity @e[type=minecraft:experience_orb,distance=..8,limit=1] Value" | jq -r '.chat // [] | join(" ")')
echo "  orb before: $orb_before"
case "$orb_before" in
    *7*) ;;
    *) fail "the summoned experience orb is not worth 7 ($orb_before)" ;;
esac
say "quarryplus energy 500 500 100 0"
ctl wait 4
ctl wait 60
af7_points=$(be_exp 500 100 0)
echo "  exp after: ${af7_points:-none}"
[ "$af7_points" = 7 ] || fail "the advanced quarry stored ${af7_points:-no} exp from the orb, expected 7"
if [ "$SELFTEST" = AF7 ] || [ "$SELFTEST_AF7" = 1 ]; then
    echo "(selftest: must fail): asserting the orb was not stored"
    [ "$af7_points" = 0 ] || fail "the advanced quarry stored $af7_points exp from the orb, expected 0 (selftest flip)"
fi

echo "== AF8: the advanced quarry damms the edge fluid of a broken block =="
# Upstream AdvQuarryEntity.breakOneBlock (:488-492): after breaking a block it
# reads area.getEdgeForPos(target) and drains every non-empty frame-edge
# neighbour AT THAT BLOCK'S Y for 125 FE (Area.java:117-133 has no Y bound).
# The 5 x 5 frame's dig is 3 x 3; the first target (501,-1) breaks the
# dig-boundary block 501,98,-1, whose diagonal neighbour 500,98,-2 is a frame
# cell the column sweep (removeEdgeFluid) never reads for that target (it
# scans 502,-1 / 501,-2 / 502,-2). The source is sealed by the shell plus one
# stone at 500,98,-3. Nine targets x (123 search + 45 stone) = 1512; the
# source adds one 125 FE edge cell, so 2000 FE reads 363 with it, 488 without.
af8_scene() { # af8_scene EDGE(0|1)
    af_clear 500
    overworld "fill 498 97 -2 502 101 2 minecraft:stone"
    overworld "fill 499 99 -1 501 100 1 minecraft:air"
    if [ "$1" = 1 ]; then
        overworld "setblock 500 98 -3 minecraft:stone"
        overworld "setblock 500 98 -2 minecraft:water"
    fi
    overworld "setblock 500 100 0 quarryplus:adv_quarry"
    ctl wait 6
    say "quarryplus floor 98 500 100 0"
    ctl wait 2
    say "quarryplus area 500 100 0 1 1"
    ctl wait 4
    expect_adv_info 500 100 0 "mined 0 of 9"
    expect_adv_info 500 100 0 "0/50000 FE"
    say "quarryplus energy 2000 500 100 0"
    ctl wait 4
    ctl wait 60
}
af8_scene 0
expect_adv_info 500 100 0 "488/50000 FE, mined 9 of 9, done"
af8_scene 1
expect_adv_info 500 100 0 "363/50000 FE, mined 9 of 9, done"
af8_dam=$(block_is 500 98 -2 'quarryplus:frame[damming=true]')
[ "$af8_dam" = true ] || fail "the broken block's edge fluid was not dammed (500,98,-2 reads $af8_dam)"
echo "  500,98,-2 -> frame[damming=true]: $af8_dam"
overworld "tp @s 503.5 97 0.5"
ctl look 90 -15
ctl wait 4
ctl screenshot "$SHOTS/adv-quarry-blockedge.png" >/dev/null || fail "the screenshot of the advanced quarry block edge failed"
if [ "$SELFTEST" = AF8 ] || [ "$SELFTEST_AF8" = 1 ]; then
    echo "(selftest: must fail): asserting the block-edge fluid was not charged"
    expect_adv_info 500 100 0 "488/50000 FE"
fi

echo "== AF9: the advanced quarry cleans up soft block and flowing fluid =="
# Upstream AdvQuarryEntity.cleanUp :406-437 -> cleanUpFluid :642-664: when the
# target iterator is exhausted the machine re-walks the area and replaces with
# air the soft block, stone, cobblestone and any non-source fluid from its Y-1
# down to the DigMinY floor, counting 32 successful columns per tick, then it
# is FINISHED. The dig is under-fed (eight columns x 168 = 1344 FE) so the
# leftovers go into already-dug columns before the last column and the
# clean-up: a soft block over a flowing water cell that a source in the same
# layer keeps supplied (a lone flowing cell decays), and that source itself,
# which the clean-up must keep. The last column still holds a water source,
# so 248 = 123 search + 125 fluid leaves 0; the clean-up is free.
# The removed-cell count is the machine's own `cleaned` readout: it is 2 only
# if both the soft block and the flowing cell were there at the walk, so the
# assertion cannot pass vacuously on a vanished cell.
af_clear 540
overworld "fill 538 97 -2 542 101 2 minecraft:stone"
overworld "fill 539 99 -1 541 100 1 minecraft:air"
overworld "setblock 540 100 0 quarryplus:adv_quarry"
ctl wait 6
say "quarryplus floor 98 540 100 0"
ctl wait 2
say "quarryplus area 540 100 0 1 1"
ctl wait 4
expect_adv_info 540 100 0 "mined 0 of 9"
say "quarryplus energy 1344 540 100 0"
ctl wait 40
expect_adv_info 540 100 0 ": 0/50000 FE, mined 8 of 9"
# Leftovers in already-dug columns (0..7), sealed with dirt (not on the clean
# list): 541,99,-1 is a source that stays; 541,99,0 is a soft block; and
# 540,98,-1 is a sealed flowing cell (minecraft:water[level=3], non-source at
# 26.4.1 - a falling cell directly under a source now reads level=8, which the
# pin treats as source-like) that the clean-up removes. 539,98,1 is the last
# column's source, sealed.
overworld "setblock 541 99 -1 minecraft:water"
overworld "setblock 541 99 0 quarryplus:soft_block"
overworld "setblock 541 98 -1 minecraft:dirt"
overworld "setblock 540 98 -1 minecraft:water[level=3]"
overworld "setblock 541 98 0 minecraft:dirt"
overworld "setblock 541 98 1 minecraft:dirt"
overworld "setblock 540 98 0 minecraft:dirt"
overworld "setblock 540 98 1 minecraft:dirt"
overworld "setblock 539 98 0 minecraft:dirt"
overworld "setblock 539 98 1 minecraft:water"
# The y=99 source's sides are sealed too: an open side would spread a second
# flowing cell the walk would count.
overworld "setblock 540 99 -1 minecraft:dirt"
overworld "setblock 542 99 -1 minecraft:dirt"
ctl wait 10
af9_flow_before=$(ctl block 540 98 -1 | jq -c '{name, state}')
echo "  fluid cell before the clean-up: $af9_flow_before (corroboration; the assertion is the cleaned count)"
say "quarryplus energy 248 540 100 0"
# The walk reads y=99 before y=98 in a column, so the soft block turning air
# marks the walk's visit; the count is read after it.
af9_soft=not-read
for _ in $(seq 1 30); do
    af9_soft=$(block_name 541 99 0)
    if [ "$af9_soft" = "minecraft:air" ]; then
        break
    fi
    ctl wait 1 >/dev/null
done
af9_src=$(block_name 541 99 -1)
echo "  after: soft $af9_soft; kept source $af9_src"
[ "$af9_soft" = "minecraft:air" ] || fail "the soft block was not cleaned up (541,99,0 reads '$af9_soft')"
[ "$af9_src" = "minecraft:water" ] || fail "the clean-up removed a source fluid (541,99,-1 reads '$af9_src')"
# The walk reads y=99 before y=98 in a column, so the soft block turning air
# does not mean the flowing cell below has been counted yet; give the walk up
# to 30 ticks to finish before reading the final count (the assertion below
# still fails if it never reaches 2).
af9_line=$(adv_info 540 100 0)
for _ in $(seq 1 30); do
    af9_cleaned=$(printf '%s' "$af9_line" | sed -n 's/.*cleaned \([0-9]*\).*/\1/p')
    [ "$af9_cleaned" = 2 ] && break
    ctl wait 1 >/dev/null
    af9_line=$(adv_info 540 100 0)
done
echo "  adv info(540,100,0): $af9_line"
case "$af9_line" in
    *": 0/50000 FE, mined 9 of 9, done,"*) ;;
    *) fail "expected a finished readout, got '$af9_line'" ;;
esac
# The walk removed the soft block and the flowing cell: exactly two cells.
af9_cleaned=$(printf '%s' "$af9_line" | sed -n 's/.*cleaned \([0-9]*\).*/\1/p')
echo "  clean-up removed $af9_cleaned cell(s)"
if [ "$SELFTEST" = AF9 ] || [ "$SELFTEST_AF9" = 1 ]; then
    echo "(selftest: must fail): asserting the clean-up removed nothing"
    [ "$af9_cleaned" = 0 ] || fail "the clean-up removed $af9_cleaned cells, expected 0 (selftest flip)"
else
    [ "$af9_cleaned" = 2 ] || fail "the clean-up removed $af9_cleaned cells, expected 2 (the soft block and the flowing cell)"
fi
# The visual record: a window into the pit from the east wall.
overworld "fill 542 97 -2 542 100 2 minecraft:air"
overworld "tp @s 544.5 99 0.5"
ctl look 90 -20
ctl wait 4
ctl screenshot "$SHOTS/adv-quarry-cleanup.png" >/dev/null || fail "the screenshot of the clean-up failed"

echo "== AF10: the advanced quarry pushes its tank into a cauldron =="
# Upstream MachineStorage.pushFluidTicker: the advanced quarry registers the
# same fluid push ticker as the quarry (adv_tick runs push_fluids after the
# machine tick, src/lib.rs:1588-1595). At the AF3 scene the edge source fills
# the tank with 1000 mB; a cauldron above the machine takes a bucket's worth
# over its three thirds, and a full cauldron takes nothing more.
af3_scene 1
af10_before=$(adv_tank_amount 500 100 0)
[ "$af10_before" = 1000 ] || fail "the AF3 scene tank reads '$af10_before' mB, expected the edge source's 1000 mB"
overworld "setblock 500 101 0 minecraft:cauldron"
ctl wait 10
af10_after=$(adv_tank_amount 500 100 0)
af10_pushed=$((af10_before - ${af10_after:-0}))
af10_cauldron=$(block_name 500 101 0)
echo "  cauldron above: $af10_cauldron, tank $af10_before -> ${af10_after:-0} mB (pushed $af10_pushed)"
[ "$af10_cauldron" = "minecraft:water_cauldron" ] || fail "the cauldron above the advanced quarry is '$af10_cauldron', expected minecraft:water_cauldron"
[ "$af10_pushed" = 1000 ] || fail "the advanced quarry pushed $af10_pushed mB, expected the cauldron's 1000 mB"
expect_adv_info 500 100 0 "tank empty"
# A full cauldron takes nothing: a fresh scene keeps its 1000 mB.
af3_scene 1
overworld "setblock 500 101 0 minecraft:water_cauldron[level=3]"
ctl wait 10
af10_kept=$(adv_tank_amount 500 100 0)
af10_full=$(block_name 500 101 0)
echo "  full cauldron: $af10_full, tank kept $af10_kept mB"
[ "$af10_full" = "minecraft:water_cauldron" ] || fail "the full cauldron changed to '$af10_full'"
[ "$af10_kept" = 1000 ] || fail "a full cauldron changed the tank ($af10_kept mB vs 1000 mB)"
# Differential: a cauldron away from the machine receives nothing.
overworld "setblock 503 101 0 minecraft:cauldron"
ctl wait 10
af10_away=$(block_name 503 101 0)
echo "  cauldron away: $af10_away"
[ "$af10_away" = "minecraft:cauldron" ] || fail "the cauldron away from the advanced quarry is '$af10_away', expected an untouched minecraft:cauldron"
overworld "tp @s 503.5 97 0.5"
ctl look 90 -15
ctl wait 4
ctl screenshot "$SHOTS/adv-quarry-push.png" >/dev/null || fail "the screenshot of the advanced quarry tank push failed"
if [ "$SELFTEST" = AF10 ] || [ "$SELFTEST_AF10" = 1 ]; then
    echo "(selftest: must fail): asserting the advanced quarry pushed no fluid"
    [ "$af10_pushed" = 0 ] || fail "the advanced quarry pushed $af10_pushed mB into the cauldron, expected 0 (selftest flip)"
fi

echo "== AF11: the advanced quarry's tank stops at its 16-bucket capacity =="
# The 0.2.37 deviation row "the tank is bounded": TANK_CAPACITY is 16,000 mB
# (src/lib.rs:105) and runtime::fill_tank accepts only what fits
# (src/runtime.rs:1128-1143), while the column plan counts every fluid cell
# (src/lib.rs:1757-1775) and charges 125 FE each (runtime::adv_column_charge)
# and the drain pass replaces every one of them with air regardless of the
# tank (src/lib.rs:1812-1854: add_fluid fills, then the replacement is always
# written). So a sealed 17-source shaft in the one target column drains all
# 17 cells - the 17th bucket is refused and lost - for 123 search +
# 17 x 125 = 2248 FE: 5000 reads 2752 and the tank 16000.
af_clear 500
overworld "fill 499 82 -1 501 100 1 minecraft:stone"
overworld "fill 500 83 0 500 99 0 minecraft:water"
overworld "setblock 500 100 0 quarryplus:adv_quarry"
ctl wait 6
say "quarryplus floor 83 500 100 0"
ctl wait 2
say "quarryplus area 500 100 0 0 1"
ctl wait 4
expect_adv_info 500 100 0 "mined 0 of 1"
expect_adv_info 500 100 0 "0/50000 FE"
say "quarryplus energy 5000 500 100 0"
ctl wait 4
ctl wait 60
# 5000 - 123 - 17 x 125 = 2752: all 17 cells were charged in the one action.
expect_adv_info 500 100 0 "2752/50000 FE, mined 1 of 1, done"
# The tank stops at its capacity: 17 drained, 16 stored, one lost.
expect_adv_info 500 100 0 "tank 16000 mB minecraft:water"
af11_tank=$(adv_tank_amount 500 100 0)
af11_left=0
for y in $(seq 83 99); do
    af11_cell=$(block_name 500 "$y" 0)
    if [ "$af11_cell" != "minecraft:air" ]; then
        af11_left=$((af11_left + 1))
        echo "  shaft cell 500,$y,0 is '$af11_cell', expected minecraft:air"
    fi
done
af11_below=$(block_name 500 82 0)
[ "$af11_left" = 0 ] || fail "the column left $af11_left of its 17 fluid cells undrained"
[ "$af11_below" = "minecraft:stone" ] || fail "the block below the floor is '$af11_below', expected minecraft:stone"
echo "  17 shaft cells -> air; block below the floor -> $af11_below; tank $af11_tank mB"
overworld "fill 501 94 -1 501 98 1 minecraft:air"
overworld "tp @s 504.5 96 0.5"
ctl look 90 -10
ctl wait 4
ctl screenshot "$SHOTS/adv-quarry-tankbound.png" >/dev/null || fail "the screenshot of the bounded tank failed"
if [ "$SELFTEST" = AF11 ] || [ "$SELFTEST_AF11" = 1 ]; then
    echo "(selftest: must fail): asserting the unbounded tank holds all 17 buckets"
    [ "$af11_tank" = 17000 ] || fail "the advanced quarry tank holds $af11_tank mB, expected 17000 (selftest flip)"
fi

echo "== AP: the advanced pump drains a water layer =="
# Upstream AdvPumpEntity/AdvPumpTarget: one Y layer at a time, a flood fill
# through fluid and drained placeholders sorted top-outside-in, 100 FE per
# source, the tank holding what it drains. The 3 x 3 x 1 pocket is sealed in
# stone at y=99 under the pump; nine sources cost 900 FE of the 1024 buffer.
ap_clear() { # ap_clear X
    overworld "tp @s $1.5 99 3.5"
    ctl wait 4
    overworld "fill $(($1 - 3)) 98 -4 $(($1 + 3)) 104 4 minecraft:air"
    overworld "fill $(($1 - 3)) 98 -4 $(($1 + 3)) 98 4 minecraft:stone"
}
pump_info() { # pump_info X Y Z
    say "quarryplus info $1 $2 $3"
    ctl wait 3 >/dev/null
    ctl messages 10 | jq -r '.chat[]' | grep -m1 'Adv Pump:' || true
}
expect_pump_info() { # expect_pump_info X Y Z TEXT
    local line
    line=$(pump_info "$1" "$2" "$3")
    echo "  adv pump info($1,$2,$3): $line"
    case "$line" in
        *"$4"*) ;;
        *) fail "expected /quarryplus info to say '$4', got '$line'" ;;
    esac
}
ap_clear 520
overworld "fill 518 99 -2 522 99 2 minecraft:stone"
overworld "fill 519 99 -1 521 99 1 minecraft:water"
overworld "setblock 520 100 0 quarryplus:adv_pump"
ctl wait 6
say "quarryplus energy 1024 520 100 0"
ctl wait 80
# 9 sources x 100 FE = 900 spent of 1024; 9 x 1000 mB in the 512-bucket tank.
expect_pump_info 520 100 0 "Adv Pump: 124/1024 FE, tank 9000 mB/512000 mB minecraft:water"
for x in 519 520 521; do
    for z in -1 0 1; do
        ap_block=$(block_name $x 99 $z)
        [ "$ap_block" = "minecraft:air" ] || fail "the advanced pump left $ap_block at $x 99 $z"
    done
done
echo "  the 3 x 3 water pocket is air and the tank holds 9000 mB"
overworld "tp @s 523.5 99 0.5"
ctl look 90 -15
ctl wait 4
ctl screenshot "$SHOTS/adv-pump.png" >/dev/null || fail "the screenshot of the advanced pump failed"
if [ "$SELFTEST" = AP ] || [ "$SELFTEST_AP" = 1 ]; then
    echo "(selftest: must fail): asserting the advanced pump stored 8000 mB"
    expect_pump_info 520 100 0 "tank 8000 mB/512000 mB"
fi
# The delete switch discards what it drains: one source costs its 100 FE and
# leaves the tank empty; the screen's checkbox is set by the command.
ap_clear 524
overworld "fill 523 99 -1 525 99 1 minecraft:stone"
overworld "fill 524 99 0 524 99 0 minecraft:water"
overworld "setblock 524 100 0 quarryplus:adv_pump"
ctl wait 6
say "quarryplus advpump 1 1 0 524 100 0"
ctl wait 3
ap_msg=$(ctl messages 10 | jq -r '.chat[]' | grep -m1 'Advanced pump:' || true)
echo "  switches: $ap_msg"
case "$ap_msg" in
    *"frame on, delete on, search downward off"*) ;;
    *) fail "the advpump reply lacks the switches: $ap_msg" ;;
esac
say "quarryplus energy 1024 524 100 0"
ctl wait 60
expect_pump_info 524 100 0 "Adv Pump: 924/1024 FE, tank 0 mB/512000 mB empty"

echo "== AP2: a waterlogged slab in the pump layer is picked up with a bucket =="
# Upstream pumpFluid -> FluidDrain.drainSourceInto: a BucketPickup (a
# waterlogged block) is not a LiquidBlock, so its own pickupBlock decides the
# post-removal state - the slab STAYS, un-waterlogged - and the bucket it
# answers goes into the tank. One source costs 100 FE of the 1024 buffer.
ap_tank_amount() { pump_info "$1" "$2" "$3" | sed -n 's/.*tank \([0-9]*\) mB.*/\1/p'; }
ap_clear 528
overworld "fill 527 99 -1 529 99 1 minecraft:stone"
overworld "setblock 528 99 0 minecraft:oak_slab[waterlogged=true]"
overworld "setblock 528 100 0 quarryplus:adv_pump"
ctl wait 6
ap_slab_before=$(block_is 528 99 0 'minecraft:oak_slab[waterlogged=true]')
[ "$ap_slab_before" = true ] || fail "the slab does not read waterlogged=true before the advanced pump"
say "quarryplus energy 1024 528 100 0"
ctl wait 40
expect_pump_info 528 100 0 "Adv Pump: 924/1024 FE, tank 1000 mB/512000 mB minecraft:water"
ap_slab_name=$(block_name 528 99 0)
ap_slab_after=$(block_is 528 99 0 'minecraft:oak_slab[waterlogged=false]')
echo "  slab after: $ap_slab_name (waterlogged=false reads $ap_slab_after)"
[ "$ap_slab_name" = "minecraft:oak_slab" ] || fail "the picked-up slab became '$ap_slab_name', expected the block to stay"
[ "$ap_slab_after" = true ] || fail "the slab does not read waterlogged=false after the advanced pump"
if [ "$SELFTEST" = AP2 ] || [ "$SELFTEST_AP2" = 1 ]; then
    echo "(selftest: must fail): asserting the advanced pump's picked-up slab gave no tank fluid"
    ap_slab_tank=$(ap_tank_amount 528 100 0)
    [ "$ap_slab_tank" = 0 ] || fail "the tank holds $ap_slab_tank mB from the picked-up slab, expected 0 (selftest flip)"
fi

echo "== AP3: a flowing water cell is drained for free and leaves the placeholder =="
# Upstream pumpFluid: a non-source fluid is replaced for free - no FE, no
# bucket - and getStateForReplace writes the placeholder for the whole WATER
# tag, so a flowing cell leaves one too (the port matched only the exact
# minecraft:water id and wrote air). The 100 FE budget drains the one source
# beside it; with the buffer empty the pump idles, so the placeholders stay.
ap_clear 532
overworld "fill 531 99 -1 533 99 1 minecraft:stone"
overworld "setblock 531 99 0 minecraft:water"
overworld "setblock 532 99 0 minecraft:water[level=3]"
overworld "setblock 532 100 0 quarryplus:adv_pump"
ctl wait 6
say "quarryplus energy 100 532 100 0"
ctl wait 20
expect_pump_info 532 100 0 "Adv Pump: 0/1024 FE, tank 1000 mB/512000 mB minecraft:water"
ap_flow=$(block_is 532 99 0 'quarryplus:soft_block')
ap_src=$(block_is 531 99 0 'quarryplus:soft_block')
echo "  drained flowing cell -> $ap_flow; drained source -> $ap_src"
[ "$ap_flow" = true ] || fail "the flowing water cell is not the placeholder (it must be replaced, not removed to air)"
[ "$ap_src" = true ] || fail "the water source cell is not the placeholder"

echo "== AP4: the advanced pump pushes its tank into a cauldron =="
# Upstream MachineStorage.pushFluidTicker (AdvPumpBlock.java:61 registers it):
# the advanced pump runs the same fluid push ticker as the quarry after its
# drain tick (src/lib.rs:1966 push_fluids with ADV_PUMP_FLUID_CAPACITY). The
# AP scene left 9000 mB in the tank; a cauldron above the pump takes a
# bucket's worth over its three thirds, and a full cauldron takes nothing.
ap4_before=$(ap_tank_amount 520 100 0)
[ "$ap4_before" = 9000 ] || fail "the AP scene tank reads '$ap4_before' mB, expected the drained layer's 9000 mB"
overworld "setblock 520 101 0 minecraft:cauldron"
ctl wait 10
ap4_after=$(ap_tank_amount 520 100 0)
ap4_pushed=$((ap4_before - ${ap4_after:-0}))
ap4_cauldron=$(block_name 520 101 0)
echo "  cauldron above: $ap4_cauldron, tank $ap4_before -> ${ap4_after:-0} mB (pushed $ap4_pushed)"
[ "$ap4_cauldron" = "minecraft:water_cauldron" ] || fail "the cauldron above the advanced pump is '$ap4_cauldron', expected minecraft:water_cauldron"
[ "$ap4_pushed" = 1000 ] || fail "the advanced pump pushed $ap4_pushed mB, expected the cauldron's 1000 mB"
expect_pump_info 520 100 0 "Adv Pump: 124/1024 FE, tank 8000 mB/512000 mB minecraft:water"
# A full cauldron takes nothing.
overworld "setblock 520 101 0 minecraft:water_cauldron[level=3]"
ctl wait 10
ap4_kept=$(ap_tank_amount 520 100 0)
ap4_full=$(block_name 520 101 0)
echo "  full cauldron: $ap4_full, tank kept $ap4_kept mB"
[ "$ap4_full" = "minecraft:water_cauldron" ] || fail "the full cauldron changed to '$ap4_full'"
[ "$ap4_kept" = 8000 ] || fail "a full cauldron changed the tank ($ap4_kept mB vs 8000 mB)"
# Differential: a cauldron away from the pump receives nothing.
overworld "setblock 517 101 0 minecraft:cauldron"
ctl wait 10
ap4_away=$(block_name 517 101 0)
echo "  cauldron away: $ap4_away"
[ "$ap4_away" = "minecraft:cauldron" ] || fail "the cauldron away from the advanced pump is '$ap4_away', expected an untouched minecraft:cauldron"
overworld "tp @s 523.5 101 0.5"
ctl look 90 -15
ctl wait 4
ctl screenshot "$SHOTS/adv-pump-push.png" >/dev/null || fail "the screenshot of the advanced pump tank push failed"
if [ "$SELFTEST" = AP4 ] || [ "$SELFTEST_AP4" = 1 ]; then
    echo "(selftest: must fail): asserting the advanced pump pushed no fluid"
    [ "$ap4_pushed" = 0 ] || fail "the advanced pump pushed $ap4_pushed mB into the cauldron, expected 0 (selftest flip)"
fi

echo "== AP5: the advanced pump pushes through its DOWN face =="
# Upstream MachineStorage.passFluids walks {SOUTH, WEST, NORTH, EAST, DOWN, UP}
# and AP4 proved the UP face. The DOWN face is the fifth: after AP4 the tank is
# 8000 mB and both cauldrons are full, so a cauldron under the pump takes the
# next bucket and a diagonal cauldron (not a face) takes nothing. The
# four-transfer budget of one push tick is not separable in game - the ticks
# repeat and no ctl command pauses them - so it stays a unit proof
# (the_push_budget_stops_after_four_transfers).
ap5_before=$(ap_tank_amount 520 100 0)
[ "$ap5_before" = 8000 ] || fail "the AP scene tank reads '$ap5_before' mB, expected the 8000 left after AP4"
overworld "setblock 520 99 0 minecraft:cauldron"
overworld "setblock 519 99 0 minecraft:cauldron"
ctl wait 10
ap5_after=$(ap_tank_amount 520 100 0)
ap5_pushed=$((ap5_before - ${ap5_after:-0}))
ap5_cauldron=$(block_name 520 99 0)
ap5_diag=$(block_name 519 99 0)
echo "  cauldron below: $ap5_cauldron, tank $ap5_before -> ${ap5_after:-0} mB (pushed $ap5_pushed); diagonal cauldron: $ap5_diag"
[ "$ap5_cauldron" = "minecraft:water_cauldron" ] || fail "the cauldron below the advanced pump is '$ap5_cauldron', expected minecraft:water_cauldron"
[ "$ap5_pushed" = 1000 ] || fail "the advanced pump pushed $ap5_pushed mB through its DOWN face, expected the cauldron's 1000 mB"
[ "$ap5_diag" = "minecraft:cauldron" ] || fail "the diagonal cauldron is '$ap5_diag', expected an untouched minecraft:cauldron (it is not a face)"
expect_pump_info 520 100 0 "Adv Pump: 124/1024 FE, tank 7000 mB/512000 mB minecraft:water"
overworld "tp @s 523.5 99 0.5"
ctl look 90 -10
ctl wait 4
ctl screenshot "$SHOTS/adv-pump-push-down.png" >/dev/null || fail "the screenshot of the advanced pump DOWN-face push failed"
if [ "$SELFTEST" = AP5 ] || [ "$SELFTEST_AP5" = 1 ]; then
    echo "(selftest: must fail): asserting the advanced pump pushed no fluid through its DOWN face"
    [ "$ap5_pushed" = 0 ] || fail "the advanced pump pushed $ap5_pushed mB into the DOWN cauldron, expected 0 (selftest flip)"
fi

echo "== AP6: the advanced pump pushes through its four side faces =="
# Upstream MachineStorage.passFluids walks {SOUTH, WEST, NORTH, EAST, DOWN, UP}:
# AP4 proved UP and AP5 DOWN. After AP5 the tank is 7000 mB and the UP/DOWN
# cauldrons are full, so the four side neighbours are the accepting handlers:
# each takes one bucket and the tank reads 3000 mB. Four accepting neighbours
# spend exactly the four-transfer budget of one tick; the cap's exact value is
# still not separable in game (the ticks repeat), so it stays the unit proof
# (the_push_budget_stops_after_four_transfers).
ap6_before=$(ap_tank_amount 520 100 0)
[ "$ap6_before" = 7000 ] || fail "the AP scene tank reads '$ap6_before' mB, expected the 7000 left after AP5"
overworld "setblock 520 100 1 minecraft:cauldron"
overworld "setblock 519 100 0 minecraft:cauldron"
overworld "setblock 520 100 -1 minecraft:cauldron"
overworld "setblock 521 100 0 minecraft:cauldron"
ctl wait 20
ap6_after=$(ap_tank_amount 520 100 0)
ap6_pushed=$((ap6_before - ${ap6_after:-0}))
ap6_s=$(block_name 520 100 1)
ap6_w=$(block_name 519 100 0)
ap6_n=$(block_name 520 100 -1)
ap6_e=$(block_name 521 100 0)
echo "  side cauldrons S/W/N/E: $ap6_s / $ap6_w / $ap6_n / $ap6_e, tank $ap6_before -> ${ap6_after:-0} mB (pushed $ap6_pushed)"
[ "$ap6_s" = "minecraft:water_cauldron" ] || fail "the SOUTH cauldron is '$ap6_s', expected minecraft:water_cauldron"
[ "$ap6_w" = "minecraft:water_cauldron" ] || fail "the WEST cauldron is '$ap6_w', expected minecraft:water_cauldron"
[ "$ap6_n" = "minecraft:water_cauldron" ] || fail "the NORTH cauldron is '$ap6_n', expected minecraft:water_cauldron"
[ "$ap6_e" = "minecraft:water_cauldron" ] || fail "the EAST cauldron is '$ap6_e', expected minecraft:water_cauldron"
[ "$ap6_pushed" = 4000 ] || fail "the advanced pump pushed $ap6_pushed mB through its four side faces, expected four buckets (4000 mB)"
expect_pump_info 520 100 0 "Adv Pump: 124/1024 FE, tank 3000 mB/512000 mB minecraft:water"
# The UP/DOWN cauldrons are full: they stay level 3 and the exact 4000 mB drop
# above shows they took nothing.
ap6_up=$(block_is 520 101 0 'minecraft:water_cauldron[level=3]')
ap6_down=$(block_is 520 99 0 'minecraft:water_cauldron[level=3]')
echo "  full UP/DOWN cauldrons still level 3: $ap6_up / $ap6_down"
[ "$ap6_up" = true ] || fail "the UP cauldron is no longer a full water cauldron"
[ "$ap6_down" = true ] || fail "the DOWN cauldron is no longer a full water cauldron"
overworld "tp @s 524.5 103 4.5"
ctl look 135 -25
ctl wait 4
ctl screenshot "$SHOTS/adv-pump-push-sides.png" >/dev/null || fail "the screenshot of the advanced pump side-face push failed"
if [ "$SELFTEST" = AP6 ] || [ "$SELFTEST_AP6" = 1 ]; then
    echo "(selftest: must fail): asserting the advanced pump pushed no fluid through its side faces"
    [ "$ap6_pushed" = 0 ] || fail "the advanced pump pushed $ap6_pushed mB into the side cauldrons, expected 0 (selftest flip)"
fi

echo "== AP7: the one-fluid tank refuses a second fluid (lava) =="
# The tank holds one fluid (runtime::fill_tank refuses another; the 0.2.9
# pump deviation: a refused bucket is lost). The AP pump is finished by now -
# its layer ended during AP and the finish branch removed its placeholder
# chain - and a finished pump never drains again, so this phase re-places the
# pump at 520,100,0 and re-establishes exactly 3000 mB of water first: three
# sealed water sources cost the whole 300 FE given, which leaves the pump
# idle on 0 FE (it cannot descend without FE). The lava source is placed only
# then, in the same layer as the drained water placeholders (the water is
# gone by that point, so no water ever touches the lava), the pump is
# recharged, and the flood through the placeholders reaches the lava. The
# lava cell is drained to air and refused by the tank: 3000 mB of water stay,
# and 924 of 1024 FE remain (recharged to 1024 after the water's 300, then
# 100 for the lava).
overworld "setblock 520 100 0 minecraft:air"
ctl wait 2
overworld "fill 516 96 -4 524 101 4 minecraft:stone"
overworld "setblock 519 98 0 minecraft:water"
overworld "setblock 520 98 0 minecraft:water"
overworld "setblock 521 98 0 minecraft:water"
overworld "setblock 520 100 0 quarryplus:adv_pump"
ctl wait 4
say "quarryplus energy 300 520 100 0"
ctl wait 30
expect_pump_info 520 100 0 "Adv Pump: 0/1024 FE, tank 3000 mB/512000 mB minecraft:water"
overworld "setblock 520 98 0 minecraft:lava"
ctl wait 2
say "quarryplus energy 1024 520 100 0"
ctl wait 30
ap7_lava=$(block_name 520 98 0)
echo "  lava cell after the drain: $ap7_lava"
[ "$ap7_lava" = "minecraft:air" ] || fail "the lava source was not drained (got '$ap7_lava')"
expect_pump_info 520 100 0 "Adv Pump: 924/1024 FE, tank 3000 mB/512000 mB minecraft:water"
overworld "tp @s 524.5 102 4.5"
ctl look 135 -25
ctl wait 4
ctl screenshot "$SHOTS/adv-pump-one-fluid.png" >/dev/null || fail "the screenshot of the one-fluid tank failed"
if [ "$SELFTEST" = AP7 ] || [ "$SELFTEST_AP7" = 1 ]; then
    echo "(selftest: must fail): asserting the tank holds the drained lava"
    ap7_fluid=$(pump_info 520 100 0 | sed -n 's/.*tank [0-9]* mB\/[0-9]* mB \([a-z_:]*\).*/\1/p')
    [ "$ap7_fluid" = "minecraft:lava" ] || fail "the tank holds $ap7_fluid, expected lava (selftest flip)"
fi

echo "== AP8: the advanced pump's tank stops at its 512-bucket bound =="
# The 0.2.37 deviation row "the tank is bounded": ADV_PUMP_FLUID_CAPACITY is
# 512 x 1000 mB (src/runtime.rs:1730-1734), the registered pump tank
# (src/lib.rs:483-485, read and written with that capacity at :1984 and
# :2074-2076), and runtime::fill_tank accepts only what fits (:1128-1143)
# while remove_fluid_at writes the replacement regardless (src/lib.rs:412-417).
# A sealed flat 23 x 23 pool (529 sources) is one connected flood inside the
# radius-32 circle (its farthest corner sits 11^2 + 11^2 < 32^2 away), so it
# drains completely under repeated 1024 FE recharges (one full buffer pays ten
# sources at 100 FE each; 529 x 100 = 52,900 FE): the tank stores 512 buckets,
# the 17 excess buckets are refused and lost, and the finished flag proves the
# layer search is empty (a remaining source would keep it non-empty).
overworld "tp @s 560.5 102 3.5"
ctl wait 4
overworld "fill 547 98 -13 573 104 13 minecraft:air"
overworld "fill 548 98 -12 572 98 12 minecraft:stone"
overworld "fill 548 99 -12 572 99 12 minecraft:stone"
overworld "fill 549 99 -11 571 99 11 minecraft:water"
overworld "setblock 560 100 0 quarryplus:adv_pump"
ctl wait 6
for _ in $(seq 1 56); do
    say "quarryplus energy 1024 560 100 0"
    ctl wait 5
done
ctl wait 60
ap8_tank=$(ap_tank_amount 560 100 0)
ap8_finished=$(ctl command "data get block 560 100 0 finished" | jq -r '.chat // [] | join(" ")' | grep -oE '[0-9]+$' || true)
echo "  tank $ap8_tank mB; finished flag $ap8_finished (1 = the layer search is empty)"
[ "$ap8_finished" = 1 ] || fail "the advanced pump has not finished its layer (finished flag '$ap8_finished'): a source may remain"
[ "$ap8_tank" = 512000 ] || fail "the advanced pump tank holds $ap8_tank mB, expected its 512000 mB capacity"
expect_pump_info 560 100 0 "tank 512000 mB/512000 mB minecraft:water"
for cell in "560 99 0" "549 99 -11" "571 99 11" "549 99 11" "571 99 -11" "549 99 0" "571 99 0" "560 99 -11" "560 99 11"; do
    ap8_cell=$(block_name $cell)
    [ "$ap8_cell" = "minecraft:air" ] || fail "the pool cell $cell is '$ap8_cell', expected minecraft:air (every source drained)"
done
echo "  529 sealed sources drained; sampled pool cells air; 512 buckets stored, 17 refused"
overworld "tp @s 566.5 101 6.5"
ctl look 138 -12
ctl wait 4
ctl screenshot "$SHOTS/adv-pump-tankbound.png" >/dev/null || fail "the screenshot of the bounded advanced pump tank failed"
if [ "$SELFTEST" = AP8 ] || [ "$SELFTEST_AP8" = 1 ]; then
    echo "(selftest: must fail): asserting the unbounded tank holds all 529 buckets"
    [ "$ap8_tank" = 529000 ] || fail "the advanced pump tank holds $ap8_tank mB, expected 529000 (selftest flip)"
fi

echo "== AP9: the placeholder chain past 4096 is removed whole =="
# Upstream SoftBlock.ChainBreakTask has no total cap: CHAIN_MAX (16,383) is
# one run's batch and the rest is rescheduled. The port used to stop at 4096
# once and never resume; the frontier is now saved in the block entity and
# continues over ticks. A sealed 33 x 33 x 4 pocket is 4,356 sources - 4,356
# connected placeholders across four 26-connected layers, every cell inside
# the radius-32 circle (the farthest corner is 16^2 + 16^2 = 512 < 32^2) -
# drained under 480 x 1024 FE recharges (4,356 x 100 = 435,600 FE; one full
# buffer pays ten sources, so each recharge pays ten more).
overworld "tp @s 600.5 102 3.5"
ctl wait 4
overworld "fill 581 94 -19 619 104 19 minecraft:air"
overworld "fill 583 95 -17 617 95 17 minecraft:stone"
overworld "fill 583 96 -17 617 99 17 minecraft:stone"
overworld "fill 584 96 -16 616 99 16 minecraft:water"
overworld "setblock 600 100 0 quarryplus:adv_pump"
ctl wait 6
for _ in $(seq 1 480); do
    say "quarryplus energy 1024 600 100 0"
    ctl wait 5
done
ctl wait 80
ap9_tank=$(ap_tank_amount 600 100 0)
ap9_finished=$(ctl command "data get block 600 100 0 finished" | jq -r '.chat // [] | join(" ")' | grep -oE '[0-9]+$' || true)
ap9_done=$(ctl command "data get block 600 100 0 leftoverDone" | jq -r '.chat // [] | join(" ")' | grep -oE '[0-9]+$' || true)
echo "  tank $ap9_tank mB; finished flag $ap9_finished; leftover walk done $ap9_done"
[ "$ap9_finished" = 1 ] || fail "the advanced pump has not finished its layers (finished flag '$ap9_finished'): a source may remain"
[ "$ap9_tank" = 512000 ] || fail "the advanced pump tank holds $ap9_tank mB, expected its 512000 mB capacity"
expect_pump_info 600 100 0 "tank 512000 mB/512000 mB minecraft:water"
[ "$ap9_done" = 1 ] || fail "the leftover chain walk has not finished (leftoverDone '$ap9_done')"
ap9_samples=("584 96 -16" "616 96 -16" "584 96 16" "616 96 16" "584 99 -16" "616 99 -16" "584 99 16" "616 99 16" "600 97 0" "592 98 8" "608 98 -8" "600 99 0")
ap9_left=0
for cell in "${ap9_samples[@]}"; do
    read -r sx sy sz <<< "$cell"
    ap9_cell=$(block_name $sx $sy $sz)
    if [ "$ap9_cell" != "minecraft:air" ]; then
        ap9_left=$((ap9_left + 1))
        echo "  leftover placeholder at $cell: $ap9_cell"
    fi
done
echo "  ${#ap9_samples[@]} sampled cells over the four layers; leftover placeholders: $ap9_left"
[ "$ap9_left" = 0 ] || fail "$ap9_left of ${#ap9_samples[@]} sampled placeholder cells were left behind"
overworld "tp @s 606.5 101 6.5"
ctl look 138 -12
ctl wait 4
ctl screenshot "$SHOTS/adv-pump-chaincap.png" >/dev/null || fail "the screenshot of the chain cap failed"
if [ "$SELFTEST" = AP9 ] || [ "$SELFTEST_AP9" = 1 ]; then
    echo "(selftest: must fail): asserting every sampled cell is still a placeholder"
    [ "$ap9_left" = "${#ap9_samples[@]}" ] || fail "the sampled leftover count is $ap9_left, expected ${#ap9_samples[@]} (selftest flip)"
fi

echo "== AP10: breaking one placeholder removes its connected chain =="
# Upstream SoftBlock.onRemove schedules ChainBreakTask whenever a soft block
# is removed by anything; the port removed the chain only from the pump's own
# leftover path. A 3 x 3 x 3 setblock-built sheet (27 cells, 26-connected)
# plus one detached cell: a player's `ctl break` of one cell must take the
# whole connected sheet now and leave the detached cell.
overworld "fill 637 98 -3 649 98 5 minecraft:stone"
overworld "fill 637 99 -3 649 104 5 minecraft:air"
overworld "fill 640 99 -1 642 101 1 quarryplus:soft_block"
overworld "setblock 646 100 0 quarryplus:soft_block"
ctl wait 4
# The reach check reads the player the ctl tool drives: the command tp alone
# left it 20 blocks away (measured in run 51008462705), so both are sent, as
# Phase S does.
overworld "tp @s 641.5 99 3.5"
ctl tp 641.5 99 3.5 >/dev/null
ctl wait 6
ap10_before=$(block_name 641 100 1)
[ "$ap10_before" = "quarryplus:soft_block" ] || fail "the placeholder sheet was not placed (641,100,1 is '$ap10_before')"
# The near face cell: the centre is enclosed by the sheet, so a raycast
# cannot reach it (measured: "no face of block [641, 100, 0] is visible").
ctl break 641 100 1 || fail "the break of one placeholder cell failed"
ctl wait 20
ap10_broken=$(block_name 641 100 1)
[ "$ap10_broken" = "minecraft:air" ] || fail "the broken placeholder cell reads '$ap10_broken', expected minecraft:air"
ap10_left=0
for x in 640 641 642; do
    for y in 99 100 101; do
        for z in -1 0 1; do
            ap10_cell=$(block_name $x $y $z)
            if [ "$ap10_cell" != "minecraft:air" ]; then
                ap10_left=$((ap10_left + 1))
                echo "  placeholder left at $x $y $z: $ap10_cell"
            fi
        done
    done
done
ap10_detached=$(block_name 646 100 0)
echo "  broke one of 27 sheet cells; placeholders left: $ap10_left; detached cell: $ap10_detached"
[ "$ap10_left" = 0 ] || fail "$ap10_left of 27 connected placeholder cells were left behind after a player broke one"
[ "$ap10_detached" = "quarryplus:soft_block" ] || fail "the detached placeholder at 646,100,0 is '$ap10_detached', expected quarryplus:soft_block (only the connected chain goes)"
overworld "tp @s 643.5 102 6.5"
ctl look 128 -30
ctl wait 4
ctl screenshot "$SHOTS/soft-chain-break.png" >/dev/null || fail "the screenshot of the broken placeholder chain failed"
if [ "$SELFTEST" = AP10 ] || [ "$SELFTEST_AP10" = 1 ]; then
    echo "(selftest: must fail): asserting the whole sheet is still there"
    [ "$ap10_left" = 27 ] || fail "the sampled leftover count is $ap10_left, expected 27 (selftest flip)"
fi

echo "== AP11: the searchDownward switch gates the DOWN step of the layer flood =="
# Upstream AdvPumpTarget.search adds DOWN to its direction set only when
# searchDownward is on, but every neighbour is filtered by p.getY() >= floorY
# with floorY = initPos.getY() (the search layer's own Y): DOWN can only
# re-enter the search layer from a cell above it (reached by UP), never leave
# the layer downward - the descent to the next layer is independent of the
# switch. So the distinguishing scene is a same-layer pocket behind a stone
# wall, bridged by placeholders through the layer above: with the switch off
# the far water stays (one source in the tank), with it on the DOWN step from
# the layer above reaches it (two sources).
ap11_build() { # ap11_build X
    overworld "tp @s $1.5 102 3.5"
    ctl wait 4
    overworld "fill $(($1 - 6)) 94 -6 $(($1 + 6)) 106 6 minecraft:air"
    overworld "fill $(($1 - 3)) 97 -2 $(($1 + 3)) 99 2 minecraft:stone"
    overworld "setblock $1 99 0 minecraft:water"
    overworld "setblock $(($1 + 2)) 99 1 minecraft:water"
    overworld "setblock $1 99 1 quarryplus:soft_block"
    overworld "setblock $1 100 1 quarryplus:soft_block"
    overworld "setblock $(($1 + 1)) 100 1 quarryplus:soft_block"
    overworld "setblock $(($1 + 2)) 100 1 quarryplus:soft_block"
    overworld "setblock $1 100 0 quarryplus:adv_pump"
}
ap11_build 680
ap11_build 700
ctl wait 6
say "quarryplus advpump 0 0 0 680 100 0"
ctl wait 2
say "quarryplus advpump 0 0 1 700 100 0"
ctl wait 2
say "quarryplus energy 1024 680 100 0"
say "quarryplus energy 1024 700 100 0"
ctl wait 60
ap11_wall=$(block_name 681 99 1)
ap11_far_off=$(block_name 682 99 1)
ap11_far_on=$(block_name 702 99 1)
ap11_get() { # ap11_get X KEY
    ctl command "data get block $1 100 0 $2" | jq -r '.chat // [] | join(" ")' | grep -oE '[-0-9]+$' || true
}
ap11_tank_off=$(ap11_get 680 'fluids[0].Amount')
ap11_tank_on=$(ap11_get 700 'fluids[0].Amount')
ap11_energy_off=$(ap11_get 680 energy)
ap11_energy_on=$(ap11_get 700 energy)
echo "  wall $ap11_wall; far water: switch off '$ap11_far_off', on '$ap11_far_on'; tank off $ap11_tank_off mB (energy $ap11_energy_off FE), on $ap11_tank_on mB (energy $ap11_energy_on FE)"
[ "$ap11_wall" = "minecraft:stone" ] || fail "the wall between the two same-layer water cells is '$ap11_wall', expected minecraft:stone"
[ "$ap11_far_off" = "minecraft:water" ] || fail "with searchDownward off the far water is '$ap11_far_off', expected minecraft:water (DOWN is not searched)"
[ "$ap11_far_on" = "minecraft:air" ] || fail "with searchDownward on the far water is '$ap11_far_on', expected minecraft:air (the DOWN step reached it)"
[ "$ap11_tank_off" = 1000 ] || fail "the switch-off pump tank holds $ap11_tank_off mB, expected 1000 (one source)"
[ "$ap11_tank_on" = 2000 ] || fail "the switch-on pump tank holds $ap11_tank_on mB, expected 2000 (two sources)"
[ "$ap11_energy_off" = 924 ] || fail "the switch-off pump holds $ap11_energy_off FE, expected 924 (1024 - one source)"
[ "$ap11_energy_on" = 824 ] || fail "the switch-on pump holds $ap11_energy_on FE, expected 824 (1024 - two sources)"
overworld "tp @s 703.5 102 4.5"
ctl look 148 -28
ctl wait 4
ctl screenshot "$SHOTS/adv-pump-searchdown.png" >/dev/null || fail "the screenshot of the searchDownward scene failed"
if [ "$SELFTEST" = AP11 ] || [ "$SELFTEST_AP11" = 1 ]; then
    echo "(selftest: must fail): asserting the switch-on pump stored one bucket"
    [ "$ap11_tank_on" = 1000 ] || fail "the switch-on pump tank holds $ap11_tank_on mB, expected 1000 (selftest flip)"
fi

echo "== AP12: the layer drains top-outside-in (the higher source first) =="
# Upstream AdvPumpTarget.getTarget builds and sorts the WHOLE layer flood
# (Comparator: Y descending, then Manhattan from the init descending) before
# AdvPumpEntity.drainOnce walks it paying 100 FE per source - so the UP step
# always reaches the higher source; the one-source budget only decides how
# many of the sorted list drain. Two connected sources at different Y, fed
# exactly 100 FE: the higher one drains (the water family's placeholder is
# left) and the lower one waits for FE, still water, with one bucket stored.
ap_clear 720
overworld "fill 716 97 -5 726 105 5 minecraft:air"
overworld "fill 716 97 -5 726 105 5 minecraft:stone"
overworld "setblock 720 99 0 quarryplus:soft_block"
overworld "setblock 721 99 0 minecraft:water"
overworld "setblock 721 100 0 minecraft:water"
overworld "setblock 722 99 0 minecraft:glass"
overworld "setblock 722 100 0 minecraft:glass"
overworld "setblock 720 100 0 quarryplus:adv_pump"
overworld "tp @s 727.5 100 0.5"
ctl wait 6
say "quarryplus energy 100 720 100 0"
ctl wait 40
expect_pump_info 720 100 0 "Adv Pump: 0/1024 FE, tank 1000 mB/512000 mB minecraft:water"
ap12_high=$(block_name 721 100 0)
ap12_low=$(block_name 721 99 0)
echo "  higher source cell: '$ap12_high'; lower source cell: '$ap12_low'"
[ "$ap12_high" = "quarryplus:soft_block" ] || fail "the higher source cell is '$ap12_high', expected the drained water's placeholder quarryplus:soft_block"
[ "$ap12_low" = "minecraft:water" ] || fail "the lower source cell is '$ap12_low', expected minecraft:water (the budget was one source)"
ctl look 95 -10
ctl wait 4
ctl screenshot "$SHOTS/adv-pump-topoutin.png" >/dev/null || fail "the screenshot of the top-outside-in scene failed"
if [ "$SELFTEST" = AP12 ] || [ "$SELFTEST_AP12" = 1 ]; then
    echo "(selftest: must fail): asserting the lower source drained first"
    [ "$ap12_low" != "minecraft:water" ] || fail "the lower source is still minecraft:water, expected it drained first (selftest flip)"
fi

echo "== AP13: a refilled cell inside the placeholder sheet drains again without a descent =="
# Upstream AdvPumpTarget.updateToRemainingIterator (AdvPumpTarget.java:47-64):
# when the sorted list is exhausted, upstream maps every processed cell and its
# above neighbour, keeps those holding fluid again, de-duplicates and re-sorts
# them with the same comparator, and re-seeds the iterator - currentY descends
# only when no fluid remains (AdvPumpEntity.java:108-109). The port recomputes
# the whole layer flood every tick through fluid and placeholder cells, so a
# refilled cell inside the placeholder sheet is re-found the same way. Scene:
# one sealed source drains at exactly 100 FE (placeholder left, 0 FE), the same
# cell is set back to water and recharged - it drains again and currentY stays.
ap_clear 800
overworld "fill 799 99 -1 801 99 1 minecraft:stone"
overworld "setblock 800 99 0 minecraft:water"
overworld "setblock 800 100 0 quarryplus:adv_pump"
ctl wait 6
ap13_get() { # ap13_get KEY
    ctl command "data get block 800 100 0 $1" | jq -r '.chat // [] | join(" ")' | grep -oE '[-0-9]+$' || true
}
say "quarryplus energy 100 800 100 0"
ctl wait 20
expect_pump_info 800 100 0 "Adv Pump: 0/1024 FE, tank 1000 mB/512000 mB minecraft:water"
ap13_drained=$(block_name 800 99 0)
ap13_y_before=$(ap13_get currentY)
echo "  after the first drain: $ap13_drained; currentY $ap13_y_before"
[ "$ap13_drained" = "quarryplus:soft_block" ] || fail "the drained source cell is '$ap13_drained', expected the placeholder quarryplus:soft_block"
[ "$ap13_y_before" = 99 ] || fail "the pump's currentY is '$ap13_y_before', expected 99 (its first layer)"
overworld "setblock 800 99 0 minecraft:water"
say "quarryplus energy 100 800 100 0"
ctl wait 20
expect_pump_info 800 100 0 "Adv Pump: 0/1024 FE, tank 2000 mB/512000 mB minecraft:water"
ap13_y_after=$(ap13_get currentY)
echo "  after the refill: currentY $ap13_y_after (never descends)"
[ "$ap13_y_after" = "$ap13_y_before" ] || fail "the pump descended to currentY '$ap13_y_after' while the refilled cell held fluid again (was '$ap13_y_before')"
ctl look 95 -10
ctl wait 4
ctl screenshot "$SHOTS/adv-pump-reflood.png" >/dev/null || fail "the screenshot of the reflood scene failed"
if [ "$SELFTEST" = AP13 ] || [ "$SELFTEST_AP13" = 1 ]; then
    echo "(selftest: must fail): asserting the refilled cell gave no second bucket"
    ap13_tank=$(ap_tank_amount 800 100 0)
    [ "$ap13_tank" = 1000 ] || fail "the tank holds $ap13_tank mB after the refill, expected 1000 (selftest flip)"
fi

echo "== AP14: Efficiency scales the advanced pump's capacity (1024 x 2^eff) =="
# Upstream AdvPumpEntity.updateMaxEnergyWithEnchantment:
# setMaxEnergy(powerMap().maxEnergy() * Math.pow(2, efficiency) * ONE_FE).
# The registered energy domain stays the plain 1024 (the engine's static
# capability), while the internal buffer clamp and the info denominator are
# the enchantment-scaled capacity, as the plain quarry records for its own.
ap_clear 840
overworld "setblock 840 100 0 quarryplus:adv_pump"
ctl wait 6
say "quarryplus energy 32768 840 100 0"
ctl wait 6
ap14_plain=$(pump_info 840 100 0)
echo "  efficiency 0: $ap14_plain"
case "$ap14_plain" in
    *"Adv Pump: 1024/1024 FE"*) ;;
    *) fail "the efficiency-0 advanced pump did not clamp at 1024/1024 FE: $ap14_plain" ;;
esac
ap_clear 840
overworld "setblock 840 100 0 quarryplus:adv_pump"
ctl wait 6
say "quarryplus enchant 5 0 0 0 840 100 0"
ctl wait 4
ap14_msg=$(ctl messages 10 | jq -r '.chat[]' | grep -m1 'Adv Pump enchanted' || true)
echo "  $ap14_msg"
case "$ap14_msg" in
    *"efficiency 5"*) ;;
    *) fail "the enchant command did not accept the advanced pump: $ap14_msg" ;;
esac
# The water goes in BEFORE the FE: with energy and an empty layer the pump
# descends and finishes on the floor, and a finished pump never drains again.
overworld "setblock 840 99 0 minecraft:water"
say "quarryplus energy 32768 840 100 0"
ctl wait 20
expect_pump_info 840 100 0 "Adv Pump: 32668/32768 FE, tank 1000 mB/512000 mB minecraft:water"
ctl look 95 -10
ctl wait 4
ctl screenshot "$SHOTS/adv-pump-efficiency.png" >/dev/null || fail "the screenshot of the efficiency scene failed"
if [ "$SELFTEST" = AP14 ] || [ "$SELFTEST_AP14" = 1 ]; then
    echo "(selftest: must fail): asserting the efficiency-0 pump's denominator is the scaled 32768"
    ap14_den=$(echo "$ap14_plain" | sed -n 's/.*Adv Pump: [0-9]*\/\([0-9]*\) FE.*/\1/p')
    [ "$ap14_den" = 32768 ] || fail "the efficiency-0 pump reads a $ap14_den FE denominator, expected 32768 (selftest flip)"
fi

echo "== AP15: placeFrame damms fluid outside the circular range =="
# Upstream AdvPumpEntity.java:51 (placeFrame = true by default) and :100-104:
# after a successful pumpFluid on target t, each of the four horizontal
# neighbours of t failing target.getPredicate() (inRangePredicate, dx^2+dz^2
# >= range^2, radius 32 by default) is drained with pumpFluid(..., damming
# frame, false) - no FE charge. Here a sealed straight water tube runs from
# x=860 to x=892 at y=99: (891,99,0) is the outermost in-range source (31^2
# < 32^2), (892,99,0) is its horizontal outside neighbour (32^2 >= 32^2).
# With 100 FE the pump drains (891,99,0) for 100 FE and damms (892,99,0) for
# free -> tank 2000 mB; with placeFrame off the outside source stays water.
ap_clear 860
overworld "fill 860 99 -1 892 99 1 minecraft:stone"
overworld "fill 860 100 -1 892 100 1 minecraft:stone"
overworld "fill 860 99 0 892 99 0 minecraft:water"
overworld "setblock 860 100 0 quarryplus:adv_pump"
ctl wait 6
say "quarryplus energy 100 860 100 0"
ctl wait 30
expect_pump_info 860 100 0 "Adv Pump: 0/1024 FE, tank 2000 mB/512000 mB minecraft:water"
ap15_in=$(block_name 891 99 0)
ap15_out=$(block_is 892 99 0 'quarryplus:frame[damming=true]')
echo "  in-range source: $ap15_in; outside neighbour frame[damming=true]: $ap15_out"
[ "$ap15_in" = "quarryplus:soft_block" ] || fail "the in-range source is '$ap15_in', expected quarryplus:soft_block"
[ "$ap15_out" = true ] || fail "the outside-range source was not dammed (block_is frame[damming=true] -> $ap15_out)"
overworld "tp @s 887.5 101 4.5"
ctl look 135 -15
ctl wait 4
ctl screenshot "$SHOTS/adv-pump-placeframe.png" >/dev/null || fail "the screenshot of the placeFrame scene failed"
if [ "$SELFTEST" = AP15 ] || [ "$SELFTEST_AP15" = 1 ]; then
    echo "(selftest: must fail): asserting the outside-range source stayed minecraft:water"
    ap15_still=$(block_is 892 99 0 'minecraft:water')
    [ "$ap15_still" = true ] || fail "the outside-range source is not minecraft:water, expected no damming (selftest flip)"
fi

# Differential: placeFrame off leaves the same outside source untouched.
ap_clear 864
overworld "fill 864 99 -1 896 99 1 minecraft:stone"
overworld "fill 864 100 -1 896 100 1 minecraft:stone"
overworld "fill 864 99 0 896 99 0 minecraft:water"
overworld "setblock 864 100 0 quarryplus:adv_pump"
ctl wait 6
say "quarryplus advpump 0 0 0 864 100 0"
ctl wait 3
ap15_msg=$(ctl messages 10 | jq -r '.chat[]' | grep -m1 'Advanced pump:' || true)
echo "  switches: $ap15_msg"
case "$ap15_msg" in
    *"frame off"*) ;;
    *) fail "the advpump reply lacks frame off: $ap15_msg" ;;
esac
say "quarryplus energy 100 864 100 0"
ctl wait 30
expect_pump_info 864 100 0 "Adv Pump: 0/1024 FE, tank 1000 mB/512000 mB minecraft:water"
ap15_off_in=$(block_name 895 99 0)
ap15_off_out=$(block_name 896 99 0)
echo "  frame off: in-range $ap15_off_in; outside $ap15_off_out"
[ "$ap15_off_in" = "quarryplus:soft_block" ] || fail "the in-range source is '$ap15_off_in', expected quarryplus:soft_block"
[ "$ap15_off_out" = "minecraft:water" ] || fail "with placeFrame off the outside source is '$ap15_off_out', expected minecraft:water"

echo "== AQ: the carried advanced pump recipe crafts in a crafting table =="
# Parity rule: a carried recipe never crafted is dead data. The advanced pump
# recipe ibi / rdr / imi names #c:ingots/iron, minecraft:bucket,
# #c:dusts/redstone, #c:gems/diamond and #quarryplus:markers, all declared by
# the package, and is crafted here for real in the phase-AA table: its menu
# (grid 100-108, result 200) is read with `ctl screen`, the player with
# `ctl inventory`. The player stands at the site first: after AP9 it is ~200
# blocks away and the AQ chunks would be unloaded, so the fills below would
# answer "That position is not loaded" (measured in run 50984735724).
overworld "tp @s 400.5 100 3.5"
ctl wait 4
overworld "fill 396 96 -4 404 96 4 minecraft:stone"
overworld "fill 396 97 -4 404 106 4 minecraft:air"
overworld "setblock 400 100 0 minecraft:crafting_table"
overworld "tp @s 397.5 100 0.5"
ctl command "clear @s" >/dev/null || true
ctl give minecraft:iron_ingot 4 >/dev/null
ctl give minecraft:bucket 1 >/dev/null
ctl give minecraft:redstone 2 >/dev/null
ctl give minecraft:diamond 1 >/dev/null
ctl give quarryplus:marker 1 >/dev/null
ctl wait 4
aq_open=$(ctl interact 400 100 0) || fail "the crafting table did not open for AQ: $aq_open"
echo "  interact: $aq_open"
ctl wait 5
aq_screen=$(ctl screen)
aq_craft=$(echo "$aq_screen" | jq -r '.craft_size // 0')
echo "  crafting screen: craft_size $aq_craft"
[ "$aq_craft" = "3" ] || fail "the crafting table did not open a 3x3 grid for AQ: $aq_screen"
place minecraft:iron_ingot 100
place minecraft:bucket 101
place minecraft:iron_ingot 102
place minecraft:redstone 103
place minecraft:diamond 104
place minecraft:redstone 105
place minecraft:iron_ingot 106
place quarryplus:marker 107
place minecraft:iron_ingot 108
aq_result=$(ctl screen | jq -c '[.slots[] | select(.slot == 200 and .item)][0] // null')
aq_count=$(echo "$aq_result" | jq -r '.count // 0')
echo "  result slot 200: $aq_result"
ctl screenshot "$SHOTS/adv-pump-recipe.png" >/dev/null || fail "the screenshot of the advanced pump recipe failed"
if [ "$SELFTEST" = AQ ] || [ "$SELFTEST_AQ" = 1 ]; then
    echo "(selftest: must fail): asserting the crafted advanced pump count is 2"
    [ "$aq_count" = 2 ] || fail "the crafted advanced pump count is $aq_count, expected 2 (selftest flip)"
fi
[ "$aq_result" != "null" ] || fail "the advanced pump recipe produced no result (the grid did not match)"
echo "$aq_result" | grep -q '"item":"quarryplus:adv_pump"' || fail "the result is not an advanced pump: $aq_result"
[ "$aq_count" = 1 ] || fail "the result count is $aq_count, not 1"
ctl click-slot 200 shift >/dev/null
ctl wait 5
aq_counts=$(ctl inventory | jq -c '.counts | {adv: .["quarryplus:adv_pump"], iron: .["minecraft:iron_ingot"], bucket: .["minecraft:bucket"], redstone: .["minecraft:redstone"], diamond: .["minecraft:diamond"], marker: .["quarryplus:marker"]}')
echo "  inventory after the craft: $aq_counts"
aq_grid=$(ctl screen | jq -c '[.slots[] | select(.slot >= 100 and .slot <= 108 and .item)]')
echo "  grid after the craft: $aq_grid"
[ "$aq_grid" = "[]" ] || fail "the crafting grid is not empty after the advanced pump craft: $aq_grid"
echo "$aq_counts" | grep -q '"adv":1' || fail "the crafted advanced pump count is not 1: $aq_counts"
for k in iron bucket redstone diamond marker; do
    echo "$aq_counts" | grep -q "\"$k\":null" || fail "the ingredient $k was not fully consumed: $aq_counts"
done
ctl close >/dev/null
ctl wait 2

echo "PASS: 1,000 FE mined the 3x3x3 stone cube into 27 cobblestone in the quarry's inventory, no FE mined nothing, an empty area mined nothing and kept its FE, a block outside the area stayed, linked markers bounded a fallback dig area, authentic first-tick adoption consumed the markers, refunded 4, mined exactly 36, frame construction built 44 cells for 660 FE before digging, the placement default area framed 92 cells for 1380 FE and dug its 243-block interior down to the floor exactly, the pump drained a 1-cell chain and dammed a corner frame edge for 250 FE into a 2000 mB water tank, enchantment coefficients debited 187/9/150/150 FE with a 60000 capacity under efficiency 5, the bedrock module charged 5000 FE to remove bottom-window bedrock while keeping the FE elsewhere, the repeat-tick module ran two actions per tick (4 blocks for 148 FE where the plain run mined 2), the filter module voided the matching drop after mining both cells (1 kept vs 2 without it), the experience module stored the catalyst's exact 5 XP at a sweep target, stored none with the module off, and swept the leftover orbs once switched on, and the item-entity sweep stored a dropped 3-diamond stack at a sweep target (the entity removed) while a non-sweep target kept it and the filter voided it, and the chest-minecart sweep emptied a 3-diamond cart into the quarry (removing it) at a sweep target while a non-sweep target kept its cart, the /quarryplus minecart switch gated it, and the filter voided the listed item but kept the rest, and the quarry's own working block state read true while a fed quarry mined and false once it finished, and the quarry's facing came from the player's placement (east) so its north-cell marker set adopted, while the same 5x5 rectangle beside a north-facing /setblock quarry never adopted, and a broken quarry's item carried its 926 FE and 2 cobblestone back into the placed quarry while a plain quarry read an empty buffer, and the quarry's own menu opened with its title, its nine machine slots on the module grid, the mined cobblestone readable and clickable out to the player while a plain stone block opened no screen, and hoppers reached the quarry's nine slots (the up, down and side faces sent their seeded stacks to the hoppers beside them, and a hopper facing away kept its stack), and the quarry pushed its storage out to a chest in all six directions (a chest beside it took a 3-diamond stack and left the quarry empty, while a full chest kept the stack), the quarry pushed its 2000 mB tank into a cauldron above it (which read water_cauldron) while the tank dropped by exactly its 1000 mB, a full cauldron kept the rest and a cauldron away from the quarry stayed empty, and a waterlogged oak slab in a pumped chain was picked up with a bucket (the slab stayed, reading waterlogged=false) for the one cell's 125 FE into a 1000 mB water tank, and a waterlogged slab at a pumped frame edge was picked up by the chain and not charged again (the slab stayed, reading waterlogged=false, with no damming frame written over it) for 2 charged cells' 750 FE into a 2000 mB tank while Phase J's corner edge still dammed, the pump chain never expanded DOWN (one cell drained from a water layer with water directly below it, which stayed), and the carried quarry recipe crafted exactly one quarryplus:quarry in a crafting table from its four tag ingredients, consuming 3 iron ingots, 1 obsidian, 2 diamond pickaxes, 1 dropper, 1 redstone block and 1 marker, and the carried marker recipe crafted exactly one quarryplus:marker from its two tag ingredients and one redstone torch, consuming 3 glowstone dust, 4 lapis lazuli and 1 redstone torch, and the carried flexible marker recipe crafted exactly one quarryplus:flexible_marker from green dye and markers, and a flexible marker placed by a player looking west stored direction west with its init box, moved its minX forward and then its minZ after the plate was turned north, and was adopted by the quarry beside it as its 10 x 10 box (400 blocks), consumed with one refunded, and the carried chunk marker recipe crafted exactly one quarryplus:chunk_marker from redstone dust and markers, and a chunk marker placed by a player looking west stored both axis directions negative with Y on its cell, moved its size and Y range by command (chunks [27..27] x [-1..0]) and was adopted by the quarry beside it as its 4 x 4 x 4 interior (64 blocks), consumed with one refunded, and a working quarry held exactly one chunk ticket at its own chunk, releasing it when the area finished, and the advanced quarry broke its whole (x, z) column for the 123 FE search plus 90 FE of breaks (287 of 500 left), counted 1 of 1 target, kept its 2 cobblestone and left the block below its DigMinY floor, and the advanced quarry charged a fluid cell of its column once (207 of 500 FE left for 123 search + 45 stone + 125 fluid), drained it to air with the source's bucket in its tank (1000 mB), and left the block below its floor, and the advanced quarry picked a waterlogged fluid cell of its column up with a bucket instead (the slab stayed, reading waterlogged=false, its water bucket stored in the tank (1000 mB) instead of the nine slots) for the same 207 of 500 FE, and the carried advanced quarry recipe crafted exactly one quarryplus:adv_quarry from its three tag ingredients and the quarry, consuming 2 diamond blocks, 2 emerald blocks, 1 dragon head, 1 nether star, 1 ender eye and 2 quarries, and the advanced pump drained a sealed 3 x 3 water layer for 900 of its 1024 FE into a 9000 mB water tank (leaving the pocket air), and with its delete switch on discarded one source for 100 FE and an empty tank, and the carried advanced pump recipe crafted exactly one quarryplus:adv_pump from its four tag ingredients and one bucket, consuming 4 iron ingots, 2 redstone dust, 1 diamond and 1 marker, and the advanced quarry dammed its frame-edge fluid for exactly 125 FE (207 of 500 left, 332 without it, tank 1000 mB with it and empty without) while a fluid in the floor layer stayed untouched, and the advanced quarry swept a 3-diamond item entity from its column box at a target that is not an x/z multiple of 3 (stored 3, the entity removed) while keeping one outside the box and sweeping none at 0 FE, and swept a chest minecart's 2 diamonds from the same box, and swept a falling block's carried stone into its slots (the entity removed) while storing nothing at 0 FE, and swept an experience orb into the exp module's stored points (7) with the module switched on, and the advanced quarry dammed the edge fluid of a broken block for one 125 FE edge cell (363 of 2000 left, 488 without it), and its clean-up walk cleared a soft block and a falling fluid cell for free while a source stayed (cleaned 2), and the advanced quarry pushed its 1000 mB tank into a cauldron above it (which read water_cauldron) while the tank read empty, a full cauldron kept the 1000 mB and a cauldron away stayed empty, and the advanced pump pushed its 9000 mB tank into a cauldron above it (which read water_cauldron) while exactly 1000 mB left it, a full cauldron kept the 8000 mB and a cauldron away stayed empty, and a cauldron under it took another bucket through the DOWN face (tank 8000 -> 7000 mB) while a diagonal cauldron stayed empty, then all four side faces took one bucket each (cauldrons S/W/N/E read water_cauldron, tank 7000 -> 3000 mB) while the full UP/DOWN cauldrons kept taking nothing, and the one-fluid tank kept its 3000 mB of water when a sealed lava source was drained (the lava cell gone, 924 of 1024 FE left), then the machine read 0 FE and done, and the advanced quarry drained a sealed 17-source column for all 17 charged fluid cells (2752 of 5000 FE left) while its 16-bucket tank stopped at 16000 mB (the 17th bucket refused and lost), and the advanced pump drained a sealed 23 x 23 pool of 529 water sources under repeated recharges while its 512-bucket tank stopped at 512000 mB (the 17 excess buckets refused and lost, every pooled source gone), and the advanced pump removed a 4,356-cell placeholder sheet spanning four layers whole under its saved frontier (tank 512000 mB, the leftover walk done, sampled cells air over 480 recharges), and a player's break of one placeholder removed its whole 26-connected sheet (all 27 sampled cells air) while a detached placeholder stayed, and the advanced pump's searchDownward switch gated the DOWN step of its layer flood (off: the far same-layer water stayed and the tank read one bucket; on: the DOWN step from the layer above drained it and the tank read two), and the advanced pump drained the higher of two connected sources first under a one-source budget (the higher cell left the pump's placeholder, the lower stayed minecraft:water, the tank read one bucket), and the advanced pump re-drained a cell refilled inside its placeholder sheet (tank 2000 mB at 0 FE) while its saved currentY never descended, and the advanced pump's capacity followed Efficiency (a 32768 FE feed clamped to 1024/1024 on an efficiency-0 pump, while the efficiency-5 pump held 32768/32768 and spent exactly 100 FE on one drained source), and the advanced pump's placeFrame default dammed the outside-range horizontal neighbour to quarryplus:frame[damming=true] for free while draining the in-range source for 100 FE (tank 2000 mB), whereas with placeFrame off the same outside source stayed minecraft:water and only 1000 mB was stored"
