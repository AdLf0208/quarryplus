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
# SELFTEST=1 flips X's tank amount (it must FAIL), proving the scenario can
# fail; SELFTEST=Z (or SELFTEST_Z=1) flips Z's below-cell assertion, SELFTEST=Y (or SELFTEST_Y=1) flips Y's charge to the old double charge, SELFTEST_W=1 flips W's pushed amount, SELFTEST_V=1 flips V's pushed
# count, SELFTEST_U=1 flips U's counted transfer; SELFTEST_GUI=1 keeps T's
# machine-slot flip; SELFTEST=AA (or SELFTEST_AA=1) flips AA's crafted output
# count; SELFTEST=AB (or SELFTEST_AB=1) flips AB's crafted marker count.
set -euo pipefail
export LC_ALL=C

CLONE=${CLONE:-$PWD}
PORT=${PORT:-$CLONE}
PIN_BIN=$CLONE/ports/_shared/bin/horizon-7ec3f5b
CTL=${CTL:-$PIN_BIN/horizon-ctl}
GAME=${GAME:-$PORT/target/horizon-cargo/fast/horizon-client}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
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

echo "PASS: 1,000 FE mined the 3x3x3 stone cube into 27 cobblestone in the quarry's inventory, no FE mined nothing, an empty area mined nothing and kept its FE, a block outside the area stayed, linked markers bounded a fallback dig area, authentic first-tick adoption consumed the markers, refunded 4, mined exactly 36, frame construction built 44 cells for 660 FE before digging, the placement default area framed 92 cells for 1380 FE and dug its 243-block interior down to the floor exactly, the pump drained a 1-cell chain and dammed a corner frame edge for 250 FE into a 2000 mB water tank, enchantment coefficients debited 187/9/150/150 FE with a 60000 capacity under efficiency 5, the bedrock module charged 5000 FE to remove bottom-window bedrock while keeping the FE elsewhere, the repeat-tick module ran two actions per tick (4 blocks for 148 FE where the plain run mined 2), the filter module voided the matching drop after mining both cells (1 kept vs 2 without it), the experience module stored the catalyst's exact 5 XP at a sweep target, stored none with the module off, and swept the leftover orbs once switched on, and the item-entity sweep stored a dropped 3-diamond stack at a sweep target (the entity removed) while a non-sweep target kept it and the filter voided it, and the chest-minecart sweep emptied a 3-diamond cart into the quarry (removing it) at a sweep target while a non-sweep target kept its cart, the /quarryplus minecart switch gated it, and the filter voided the listed item but kept the rest, and the quarry's own working block state read true while a fed quarry mined and false once it finished, and the quarry's facing came from the player's placement (east) so its north-cell marker set adopted, while the same 5x5 rectangle beside a north-facing /setblock quarry never adopted, and a broken quarry's item carried its 926 FE and 2 cobblestone back into the placed quarry while a plain quarry read an empty buffer, and the quarry's own menu opened with its title, its nine machine slots on the module grid, the mined cobblestone readable and clickable out to the player while a plain stone block opened no screen, and hoppers reached the quarry's nine slots (the up, down and side faces sent their seeded stacks to the hoppers beside them, and a hopper facing away kept its stack), and the quarry pushed its storage out to a chest in all six directions (a chest beside it took a 3-diamond stack and left the quarry empty, while a full chest kept the stack), the quarry pushed its 2000 mB tank into a cauldron above it (which read water_cauldron) while the tank dropped by exactly its 1000 mB, a full cauldron kept the rest and a cauldron away from the quarry stayed empty, and a waterlogged oak slab in a pumped chain was picked up with a bucket (the slab stayed, reading waterlogged=false) for the one cell's 125 FE into a 1000 mB water tank, and a waterlogged slab at a pumped frame edge was picked up by the chain and not charged again (the slab stayed, reading waterlogged=false, with no damming frame written over it) for 2 charged cells' 750 FE into a 2000 mB tank while Phase J's corner edge still dammed, the pump chain never expanded DOWN (one cell drained from a water layer with water directly below it, which stayed), and the carried quarry recipe crafted exactly one quarryplus:quarry in a crafting table from its four tag ingredients, consuming 3 iron ingots, 1 obsidian, 2 diamond pickaxes, 1 dropper, 1 redstone block and 1 marker, and the carried marker recipe crafted exactly one quarryplus:marker from its two tag ingredients and one redstone torch, consuming 3 glowstone dust, 4 lapis lazuli and 1 redstone torch"
