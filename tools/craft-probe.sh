#!/usr/bin/env bash
# Marker recipe craft probe (conditional leg): craft quarryplus:marker in a
# vanilla crafting table (grid slots 100-108, result 200, ctl screen) under
# --offscreen (click-slot needs the rendered layout). Pattern from upstream
# recipe/marker.json: glg / lrl / gl<space> with g=#c:dusts/glowstone,
# l=#c:gems/lapis, r=minecraft:redstone_torch. NEGATIVE=1 flips the result
# assertion and must FAIL.
set -uo pipefail
export LC_ALL=C
CTL=${CTL:?CTL required}
GAME=${GAME:?GAME required}
RES=${RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}
SOCK=${SOCK:-/home/adlf/.cache/horizon-e2e/scratch/quarryplus-craft.sock}
NEGATIVE=${NEGATIVE:-0}
SCRATCH=$(mktemp -d /tmp/opencode/quarryplus-craft-home.XXXXXX)
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
mkdir -p "$XDG_CONFIG_HOME"; rm -f "$SOCK"
ctl() { "$CTL" --socket "$SOCK" "$@"; }
cleanup() { rc=$?; ctl quit >/dev/null 2>&1 || true; sleep 1; rm -rf "$SCRATCH" 2>/dev/null || true; echo "EXIT:$rc"; }
trap cleanup EXIT
fail() { echo "FAIL: $*" >&2; ctl logs --lines 120 >&2 || true; echo "FAIL: $*" >&2; exit 1; }
cd "$SCRATCH"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world QuarryPlusCraft --seed 20261105 --creative --offscreen --wait --resources "$RES" >/dev/null || fail "launch failed"
ctl wait-ready 120 >/dev/null || fail "game never ready"
ctl wait 40 >/dev/null
ctl command "execute in minecraft:overworld run tp @s 0.5 101 3.5" >/dev/null
ctl wait 10
for i in $(seq 1 60); do ctl wait 5; [ "$(ctl block 0 96 0 | jq -r '.loaded // false')" = true ] && break; done
ctl command "execute in minecraft:overworld run fill -8 96 -8 16 96 8 minecraft:stone" >/dev/null
ctl command "execute in minecraft:overworld run fill -8 97 -8 16 110 8 minecraft:air" >/dev/null
ctl command "execute in minecraft:overworld run setblock 0 100 0 minecraft:crafting_table" >/dev/null
ctl command "execute in minecraft:overworld run tp @s -2.5 100 0.5" >/dev/null
ctl wait 4
reply=$(ctl command "recipe give @s quarryplus:marker")
echo "  recipe give quarryplus:marker -> $reply"
echo "$reply" | grep -q "Unlocked 1 recipe" || fail "marker recipe did not unlock: $reply"
reply=$(ctl command "recipe give @s quarryplus:quarry")
echo "  recipe give quarryplus:quarry -> $reply"
echo "$reply" | grep -q "Unlocked 1 recipe" || fail "quarry recipe did not unlock: $reply"
ctl command "clear @s" >/dev/null
ctl give minecraft:glowstone_dust 3 >/dev/null
ctl give minecraft:lapis_lazuli 4 >/dev/null
ctl give minecraft:redstone_torch 1 >/dev/null
ctl wait 4
ctl look-at-block 0 100 0 up >/dev/null
ctl wait 2
ctl interact 0 100 0 >/dev/null
ctl wait 5
screen=$(ctl screen)
echo "  screen craft_size: $(echo "$screen" | jq -r '.craft_size // "none"')"
[ "$(echo "$screen" | jq -r '.craft_size // 0')" = "3" ] || fail "crafting table did not open a 3x3 grid: $screen"
find_slot() { ctl screen | jq -r --arg item "$1" '[.slots[] | select(.item == $item) | .slot][0] // empty'; }
place() { # place ITEM GRIDSLOT
  local origin target
  origin=$(find_slot "$1"); [ -n "$origin" ] || fail "inventory holds no $1"
  ctl click-slot "$origin" >/dev/null; ctl wait 1
  ctl click-slot "$2" right >/dev/null; ctl wait 1
  ctl click-slot "$origin" >/dev/null; ctl wait 1
}
for cell in 100 102 106; do place minecraft:glowstone_dust "$cell"; done
for cell in 101 103 105 107; do place minecraft:lapis_lazuli "$cell"; done
place minecraft:redstone_torch 104
result=$(ctl screen | jq -c '[.slots[] | select(.slot == 200 and .item)][0] // null')
echo "  result slot 200: $result"
if [ "$NEGATIVE" = "1" ]; then
  [ "$result" = "null" ] || fail "NEGATIVE flipped: result $result crafted, expected empty"
  echo "UNEXPECTED-PASS"
  exit 0
fi
[ "$result" != "null" ] || fail "result slot empty (recipe did not match the grid)"
echo "$result" | grep -q '"item":"quarryplus:marker"' || fail "result is not a marker: $result"
echo "$result" | grep -q '"count":1' || fail "result count is not 1: $result"
ctl click-slot 200 shift >/dev/null
ctl wait 5
counts=$(ctl inventory | jq -c '.counts | {marker: .["quarryplus:marker"], glow: .["minecraft:glowstone_dust"], lapis: .["minecraft:lapis_lazuli"], torch: .["minecraft:redstone_torch"]}')
echo "  inventory after craft: $counts"
grid_left=$(ctl screen | jq -c '[.slots[] | select(.slot >= 100 and .slot <= 108 and .item)]')
echo "  grid after craft: $grid_left"
[ "$grid_left" = "[]" ] || fail "grid not empty after craft: $grid_left"
echo "$counts" | grep -q '"marker":1' || fail "marker count after craft is not 1: $counts"
echo "$counts" | grep -q '"glow":null' || fail "glowstone not fully consumed: $counts"
echo "$counts" | grep -q '"lapis":null' || fail "lapis not fully consumed: $counts"
echo "$counts" | grep -q '"torch":null' || fail "redstone torch not consumed: $counts"
echo "PASS: marker recipe crafted 1 quarryplus:marker and consumed 3 glowstone dust, 4 lapis lazuli, 1 redstone torch"

# Second craft: the quarry's own recipe (gap 8: #quarryplus:markers now
# resolves, and the c: convention tags are declared with vanilla members).
if [ "$NEGATIVE" = "1" ]; then exit 0; fi
ctl close >/dev/null; ctl wait 2
ctl command "clear @s" >/dev/null
ctl give minecraft:iron_ingot 3 >/dev/null
ctl give minecraft:obsidian 1 >/dev/null
ctl give minecraft:diamond_pickaxe 2 >/dev/null
ctl give minecraft:dropper 1 >/dev/null
ctl give minecraft:redstone_block 1 >/dev/null
ctl give quarryplus:marker 1 >/dev/null
ctl wait 4
ctl look-at-block 0 100 0 up >/dev/null; ctl wait 2
ctl interact 0 100 0 >/dev/null; ctl wait 5
place minecraft:iron_ingot 100
place minecraft:obsidian 101
place minecraft:iron_ingot 102
place minecraft:diamond_pickaxe 103
place minecraft:dropper 104
place minecraft:diamond_pickaxe 105
place minecraft:iron_ingot 106
place minecraft:redstone_block 107
place quarryplus:marker 108
result=$(ctl screen | jq -c '[.slots[] | select(.slot == 200 and .item)][0] // null')
echo "  quarry result slot 200: $result"
[ "$result" != "null" ] || fail "quarry result slot empty (quarry recipe did not match)"
echo "$result" | grep -q '"item":"quarryplus:quarry"' || fail "quarry result is not a quarry: $result"
ctl click-slot 200 shift >/dev/null; ctl wait 5
counts=$(ctl inventory | jq -c '.counts | {quarry: .["quarryplus:quarry"], iron: .["minecraft:iron_ingot"], obs: .["minecraft:obsidian"], pick: .["minecraft:diamond_pickaxe"], dropper: .["minecraft:dropper"], rsblock: .["minecraft:redstone_block"], marker: .["quarryplus:marker"]}')
echo "  inventory after quarry craft: $counts"
grid_left=$(ctl screen | jq -c '[.slots[] | select(.slot >= 100 and .slot <= 108 and .item)]')
[ "$grid_left" = "[]" ] || fail "grid not empty after quarry craft: $grid_left"
echo "$counts" | grep -q '"quarry":1' || fail "quarry count after craft is not 1: $counts"
for k in iron obs pick dropper rsblock marker; do
  echo "$counts" | grep -q "\"$k\":null" || fail "$k not fully consumed: $counts"
done
echo "PASS: quarry recipe crafted 1 quarryplus:quarry and consumed 3 iron ingots, 1 obsidian, 2 diamond pickaxes, 1 dropper, 1 redstone block, 1 marker"
