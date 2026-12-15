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
#  H  (60,100,0), NO markers and NO area command: the placement-derived
#     default area (11x11x5 frame, 9x9x4 interior = 324) frames itself
#     (92 cells, 1380 FE) and digs the interior; outside column x=66 stays.
#
# SELFTEST=1 flips H's frame-census assertion (it must FAIL, naming the
# observed census), proving the scenario can fail.
set -euo pipefail
export LC_ALL=C

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
PORT=$CLONE/ports/quarryplus
PIN_BIN=$CLONE/ports/_shared/bin/horizon-7ec3f5b
CTL=${CTL:-$PIN_BIN/horizon-ctl}
GAME=${GAME:-$PORT/target/horizon-cargo/fast/horizon-client}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/tmp/opencode/quarryplus-e2e.sock}
SELFTEST=${SELFTEST:-0}
KEEP=${KEEP:-0}
WORLD=QuarryPlusE2E
CONTROL_WORLD=QuarryPlusControl

[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing horizon-client: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }

SCRATCH=$(mktemp -d /tmp/opencode/quarryplus-home.XXXXXX)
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
    local world=${1:-$WORLD}
    rm -f "$SOCK"
    cd "$SCRATCH"
    "$CTL" --socket "$SOCK" launch \
        --game "$GAME" --world "$world" --seed 20261105 --creative --headless --wait \
        --resources "$RES" >/dev/null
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
expect_info 30 100 -1 "mined 0 of 324"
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

echo "== H: upstream placement default area, no area command =="
overworld "fill 54 97 -4 72 110 14 minecraft:air"
overworld "fill 56 100 2 64 103 10 minecraft:stone"
overworld "fill 66 100 8 66 103 8 minecraft:stone"
overworld "setblock 60 100 0 quarryplus:quarry"
ctl wait 8
h_census() {
    local n=0 x y z
    for x in $(seq 55 65); do
        for z in 1 11; do
            for y in 100 104; do
                [ "$(block_name $x $y $z)" = "quarryplus:frame" ] && n=$((n + 1))
            done
        done
    done
    for z in $(seq 2 10); do
        for y in 100 104; do
            for x in 55 65; do
                [ "$(block_name $x $y $z)" = "quarryplus:frame" ] && n=$((n + 1))
            done
        done
    done
    for y in 101 102 103; do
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
expect_info 60 100 0 "0/10000 FE"
expect_info 60 100 0 "mined 0 of 324"
say "quarryplus energy 10000 60 100 0"
ctl wait 4
h_census=$(h_census)
echo "  frame census after FE: $h_census"
if [ "$SELFTEST" = 1 ]; then
    echo "(selftest: asserting H's frame census is empty)"
    [ "$h_census" = 0 ] || fail "placement frame census is $h_census, expected 0 (selftest flip; observed census $h_census)"
else
    [ "$h_census" = 92 ] || fail "placement frame census is $h_census, expected 92 (1380 FE at 15 per cell)"
fi
# FE identity from one info line: balance + 37*mined == 8620 proves the
# 1380 FE frame debit whatever the census duration cost in dig ticks.
h_line=$(info 60 100 0)
echo "  info(60,100,0): $h_line"
h_mined=$(echo "$h_line" | sed -E 's/.*mined ([0-9]+) of.*/\1/')
h_fe=$(echo "$h_line" | sed -E 's/.*: ([0-9]+)\/10000.*/\1/')
[ -n "$h_mined" ] && [ -n "$h_fe" ] || fail "could not parse H info line: $h_line"
[ $((h_fe + 37 * h_mined)) = 8620 ] || fail "H FE identity broken: FE $h_fe + 37*$h_mined != 8620 (10000 - 1380 frame)"
ctl wait 1100
expect_info 60 100 0 "mined 232 of 324"
expect_info 60 100 0 "36/10000 FE"
say "quarryplus energy 10000 60 100 0"
ctl wait 4
ctl wait 600
expect_info 60 100 0 "mined 324 of 324"
expect_info 60 100 0 "6596/10000 FE"
h_count=$(container_count 60 100 0 minecraft:cobblestone)
[ "$h_count" = 324 ] || fail "H's inventory holds $h_count cobblestone, expected 324"
h_in=$(block_name 60 103 6)
h_out=$(block_name 66 100 8)
[ "$h_in" = "minecraft:air" ] || fail "H's interior is not air (got '$h_in')"
[ "$h_out" = "minecraft:stone" ] || fail "H's outside column changed (got '$h_out')"
echo "  inside 60,103,6 -> $h_in; outside 66,100,8 -> $h_out; inventory $h_count"

echo "PASS: 1,000 FE mined the 3x3x3 stone cube into 27 cobblestone in the quarry's inventory, no FE mined nothing, an empty area mined nothing and kept its FE, a block outside the area stayed, linked markers bounded a fallback dig area, authentic first-tick adoption consumed the markers, refunded 4, mined exactly 36, frame construction built 44 cells for 660 FE before digging, and the placement default area framed 92 cells for 1380 FE and mined its 324-block interior exactly"
