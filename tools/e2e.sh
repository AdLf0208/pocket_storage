#!/usr/bin/env bash
# In-game check for Pocket Storage slice 1: one `pocketstorage:psu_1` carries its
# own inventory with the jar's capacity (8 kinds, 255 each), fills from a
# container and empties into one by sneak-clicking it, keeps its contents
# through a drop and a relaunch, and refuses more when a slot is full.
#
# Every mod command is typed with `ctl chat "/cmd"` because `ctl command` runs
# the console path and bypasses the native `perform_command` hook.
#
# The End, in the void at x=200 (away from the central island and its dragon
# egg). The arena floor is stone, the air above it is cleared and every
# non-player entity is removed before a phase needs a clean level.
#
# FORMAT (2026-11-18): this port is one flat SDK package, so the code and the content
# travel together. `GAME` must be the game the **launcher** built from this package
# (`ports/tools/launcher-game.sh run pocketstorage` supplies it, with `CTL`,
# `CONTROL_GAME` and `RES`); there is no `--dev-mod` any more.
#
# CONTROL=1 (the launcher run sets `CONTROL_GAME`) first launches the same Nightly
# **without** the package, where the id must be unknown.
#
# Phases:
#  A  the unit item exists and is held;
#  B  a new unit is empty and reports the jar's numbers (8 kinds, 255 each);
#  C  `/psu put` fills one slot to exactly 255 and refuses the rest (the other
#     45 diamonds stay in the inventory);
#  D  a second kind takes the next slot;
#  E  sneak + right-click a chest deposits all but one of each kind: the chest
#     gets 254 diamonds and 9 cobblestone, the unit keeps one of each;
#  F  sneak + left-click the chest takes back exactly the kinds the unit holds
#     (the chest's dirt stays), and a plain item never deposits;
#  G  the contents survive a drop and a pickup;
#  H  the contents survive a relaunch;
#  I  a locked chest refuses both transfers;
#  J  the carried tier-1 recipe and the three `pocketstorage:upgrade` recipes
#     craft in a crafting table, each upgrade keeping the unit's contents, and a
#     tier-2 unit in the tier-2 pattern makes nothing.
#
#  K  the unit's menu (plain use / `/psu open`): opens as a container screen
#     whose title names the exact totals and whose slots show the unit's kinds
#     (a count past the item's stack size shows capped at that size), a click
#     withdraws one stack to the cursor and a click deposits the cursor stack
#     back, both exact in the unit's component and the inventory.
#
#  L  pickup absorption: a unit holding 250/255 diamonds absorbs a dropped
#     stack of 64 on pickup — unit reads 255, the ground entity is gone and
#     the loose inventory is unchanged (59 voided). A kind the unit does not
#     hold is never absorbed: under a pickup delay it stays on the ground
#     (exact count), without one vanilla puts it in the inventory only.
#
#  M  the tooltip lines (upstream's `appendHoverText`): with Shift held, the
#     hovered unit slot's tooltip carries tier 1's exact capacity line, the
#     pickup line and both sneak-click hints; a plain diamond slot shows
#     neither; without Shift the unit shows only "Press <Shift> for info.".
#     The script asserts the geometry from parsed `ctl ui` bounds and a
#     fail-capable tooltip-box pixel differential; the exact text is proven
#     by reading the screenshots (vision) after the run.
#
#  N  the unit UUID (upstream's `PSU_UUID`): a fresh unit mints one on its
#     first inventory tick (craft/give/use mint), a second unit mints a
#     different one, and the first unit's survives a drop/pickup unchanged —
#     all read parsed from `ctl inventory`. With advanced tooltips on
#     (F3+H, parsed flip in `ctl status`), the hovered unit's tooltip gains
#     the `ID: <first 8>` line (screenshot read after the run) and a plain
#     diamond's does not.
#
#  O  `/psu open <uuid>` (upstream's by-UUID open, carried minimum): two
#     carried units with distinct parsed UUIDs and distinct exact contents;
#     holding the first, opening the second by its UUID shows the second
#     unit's parsed title/slots while the first stays untouched, and an
#     unknown UUID is refused with the parsed "Unknown UUID" line and no menu.
#
#  P  by-UUID menu clicks + `/psu list <uuid>`: holding unit A, a click in
#     unit B's by-UUID-opened menu withdraws B's cobblestone stack — B's
#     parsed component drops by exactly that stack while A's parsed
#     component is byte-identical untouched — then `/psu list <B uuid>`
#     answers B's exact post-click totals and an unknown UUID is refused
#     parsed for list with no menu and no state change.
#
#  Q  menu title refresh: holding A, open B (12 items) by UUID, withdraw its
#     cobblestone stack with `ctl click-slot` and read the title WITHOUT
#     closing — it must already read the post-move totals (1 kind, 5 items)
#     with the stack on the cursor and A byte-identical; clicking it back
#     must re-title to 2 kinds, 12 items, still open.
#
#  R  quick-move out (shift-click): holding A, shift-click B's cobblestone
#     slot in its by-UUID menu (`ctl click-slot SLOT shift`) — B's component
#     drops exactly that stack into the inventory, the still-open title
#     follows, A byte-identical; an empty-slot shift-click moves nothing and
#     a second kind (dirt) shift-clicks out exactly the same way.
#
# SELFTEST=1 flips F's "the chest is empty" assertion (it must FAIL), proving the
# scenario can fail. NEGATIVE=1 flips J's contents assertion (it must FAIL too),
# so the upgrade family has its own counterfactual. MENU_SELFTEST=1 flips K's
# withdraw-count assertion (it must FAIL too), so the menu family has its own.
# PICKUP_SELFTEST=1 flips L's absorbed-count assertion (it must FAIL too).
# TOOLTIP_SELFTEST=1 flips M's box-size assertion (it must FAIL too).
# UUID_SELFTEST=1 flips N's expected UUID prefix (it must FAIL too).
# BYUUID_SELFTEST=1 flips O's expected second-unit total (it must FAIL too).
# BYUUIDCLICKS_SELFTEST=1 flips P's post-click second-unit total (FAIL too).
# TITLEREFRESH_SELFTEST=1 flips Q's still-open post-click title total (FAIL too).
# QUICKMOVE_SELFTEST=1 flips R's still-open post-quick-move title total (FAIL too).
set -Eeuo pipefail
export LC_ALL=C
[ -z "${PS_DEBUG:-}" ] || set -x

CONTROL=${CONTROL:-0}
SELFTEST=${SELFTEST:-0}
MENU_SELFTEST=${MENU_SELFTEST:-0}
PICKUP_SELFTEST=${PICKUP_SELFTEST:-0}
TOOLTIP_SELFTEST=${TOOLTIP_SELFTEST:-0}
UUID_SELFTEST=${UUID_SELFTEST:-0}
BYUUID_SELFTEST=${BYUUID_SELFTEST:-0}
BYUUIDCLICKS_SELFTEST=${BYUUIDCLICKS_SELFTEST:-0}
TITLEREFRESH_SELFTEST=${TITLEREFRESH_SELFTEST:-0}
QUICKMOVE_SELFTEST=${QUICKMOVE_SELFTEST:-0}
KEEP=${KEEP:-0}

CLONE=${CLONE:-$(cd "$(dirname "$0")/../../.." && pwd)}
PORT=$CLONE/ports/pocketstorage
PIN_BIN=$CLONE/ports/_shared/bin/horizon-7ec3f5b
CTL=${CTL:-}
GAME=${GAME:-}
CONTROL_GAME=${CONTROL_GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/tmp/opencode/pocketstorage-e2e.sock}
WORLD=PocketStorageE2E
CONTROL_WORLD=PocketStorageControl
UNIT=pocketstorage:psu_1
# The arena: the End's void, far from the central island.
X0=200
CHEST_X=$((X0 + 2))
CAPACITY=255
SLOTS=8  # the tier-1 slots, for the readout assertions

command -v jq >/dev/null || { echo "missing jq (every assertion parses a ctl reply)" >&2; exit 1; }
[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing horizon-client: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }

SCRATCH=$(mktemp -d /tmp/opencode/pocketstorage-home.XXXXXX)
export HORIZON_HOME=$SCRATCH/game
export HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data
export XDG_CONFIG_HOME=$SCRATCH/config
export HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME"
rm -f "$SOCK"

ctl() { "$CTL" --socket "$SOCK" "$@"; }
say() { ctl chat "/$1" >/dev/null; }
fail() { echo "FAIL: $*" >&2; ctl logs --lines 60 >&2 || true; echo "FAIL: $*" >&2; exit 1; }
on_error() { echo "FAIL: line $1: '$2' exited $?" >&2; ctl logs --lines 40 >&2 || true; echo "FAIL: line $1: '$2'" >&2; }
trap 'on_error "$LINENO" "$BASH_COMMAND"' ERR

cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true
    sleep 1
    if [ "$KEEP" = 1 ]; then
        echo "kept scratch: $SCRATCH" >&2
    else
        rm -rf "$SCRATCH" 2>/dev/null || true
    fi
    # Last line of every run: `check-e2e-logs.py` reads it as the verdict.
    echo "EXIT:$status"
}
trap cleanup EXIT

launch() { # launch [WORLD] [GAME]
    local world=${1:-$WORLD}
    local game=${2:-$GAME}
    rm -f "$SOCK"
    cd "$SCRATCH"
    # `--offscreen`, not `--headless`: the recipe phase opens a crafting-table menu
    # and clicks its slots, and a headless client never opens a screen (the same
    # reason chisel and additional_lights launch offscreen for their craft phases).
    "$CTL" --socket "$SOCK" launch --game "$game" --world "$world" --seed 20261105 \
        --creative --offscreen --wait --resources "$RES" >/dev/null
    ctl wait-ready 120 >/dev/null
    ctl wait 40 >/dev/null
}

block_name() { ctl block "$1" "$2" "$3" | jq -r '.name // .block // empty'; }

# The End's void at X0: a stone floor and clear air above it. The player is
# teleported first, so the chunks the fills touch are loaded; the floor is laid
# before anything is placed, because a player over the void falls.
arena() {
    ctl command "execute in minecraft:the_end run tp @s $X0.5 104 0.5" >/dev/null
    local loaded=false
    for _ in $(seq 1 120); do
        ctl wait 5 >/dev/null
        if [ "$(ctl block "$X0" 100 0 | jq -r '.loaded // false')" = true ]; then
            loaded=true
            break
        fi
    done
    [ "$loaded" = true ] || fail "the End arena chunk never loaded"
    ctl command "execute in minecraft:the_end run fill $((X0 - 2)) 100 -14 $((X0 + 4)) 100 14 minecraft:stone" >/dev/null
    ctl wait 6 >/dev/null
    ctl command "execute in minecraft:the_end run fill $((X0 - 2)) 101 -14 $((X0 + 4)) 108 14 minecraft:air" >/dev/null
    ctl wait 6 >/dev/null
    ctl command "execute in minecraft:the_end run kill @e[type=!player]" >/dev/null
    ctl command "execute in minecraft:the_end run tp @s $X0.5 101 0.5" >/dev/null
    ctl wait 20 >/dev/null
    [ "$(block_name "$X0" 100 0)" = "minecraft:stone" ] || fail "the arena floor is not stone"
    [ "$(block_name "$X0" 101 0)" = "minecraft:air" ] || fail "the arena air above the floor is not air"
}

# Hold a fresh unit in the first hotbar slot.
hold_unit() {
    ctl command "item replace entity @s hotbar.0 with $UNIT 1" >/dev/null
    ctl wait 4 >/dev/null
    ctl select 1 >/dev/null
    ctl wait 2 >/dev/null
}

# The held stack's own data, as shell assignments: HELD, SLOTS, S<n>_ITEM,
# S<n>_COUNT, TOTAL.
read_unit() {
    HELD='' KINDS=0 TOTAL=0 COMPONENT='' UUID='' S0_ITEM='' S0_COUNT='' S1_ITEM='' S1_COUNT=''
    eval "$(ctl inventory | python3 "$PORT/tools/unit_state.py")"
}

# The last lines a mod command answered, for the transcript.
replies() { ctl messages 16 | jq -r '.chat[]' | tail -4 | sed 's/^/  | /' >&2; }

expect_unit() { # expect_unit COUNT_0 [COUNT_1]
    read_unit
    [ "$HELD" = "$UNIT" ] || fail "the held item is '$HELD', expected $UNIT"
    [ "$KINDS" = "${3:-1}" ] || fail "the unit holds $KINDS kinds, expected ${3:-1}"
    [ "${S0_ITEM:-}" = "minecraft:diamond" ] || fail "slot 0 holds '${S0_ITEM:-}', expected diamonds"
    [ "$S0_COUNT" = "$1" ] || fail "slot 0 holds $S0_COUNT diamonds, expected $1"
    if [ -n "${2:-}" ]; then
        [ "${S1_ITEM:-}" = "minecraft:cobblestone" ] || fail "slot 1 holds '${S1_ITEM:-}', expected cobblestone"
        [ "${S1_COUNT:-}" = "$2" ] || fail "slot 1 holds ${S1_COUNT:-} cobblestone, expected $2"
    fi
    echo "  unit: $KINDS kinds, $TOTAL items (diamonds ${S0_COUNT}${2:+, cobblestone ${S1_COUNT:-}})"
}

# `/psu list`: the human-readable readout, and the numbers in it.
list_line() {
    say "psu list"
    ctl wait 12 >/dev/null
    ctl messages 16 | jq -r '.chat[]' | grep -m1 '^pocketstorage:psu_1: ' || true
}

# The container at X Y Z: how many of ITEM it holds.
container_count() { # container_count X Y Z ITEM
    ctl container "$1" "$2" "$3" | jq -r --arg item "$4" \
        '[.slots[] | select(.item == $item) | .count] | add // 0'
}

container_total() { ctl container "$1" "$2" "$3" | jq -r '[.slots[] | select(.item != null) | .count] | add // 0'; }

# Dropped item entities of ITEM near the player: how many entities, and the
# total count they hold (both parsed from the `ctl entities` reply).
ground_entities() { # ground_entities ITEM [RANGE]
    ctl entities "${2:-8}" | jq -r --arg item "$1" \
        '[.entities[] | select(.kind == "item" and .item.item == $item)] | length'
}
ground_count() { # ground_count ITEM [RANGE]
    ctl entities "${2:-8}" | jq -r --arg item "$1" \
        '[.entities[] | select(.kind == "item" and .item.item == $item) | .item.count] | add // 0'
}
ground_first() { # ground_first ITEM [RANGE]
    ctl entities "${2:-8}" | jq -c --arg item "$1" \
        '[.entities[] | select(.kind == "item" and .item.item == $item)] | first'
}

# Stand two blocks west of the chest and click one of its faces.
aim_chest() { # aim_chest FACE [X]
    local x=${2:-$CHEST_X}
    ctl command "execute in minecraft:the_end run tp @s $((x - 2)).5 101 0.5" >/dev/null
    ctl wait 6 >/dev/null
    ctl look-at-block "$x" 101 0 "$1" >/dev/null
    ctl wait 2 >/dev/null
}

sneak_click() { # sneak_click right|left FACE [X]
    local x=${3:-$CHEST_X}
    aim_chest "$2" "$x"
    ctl key shift down >/dev/null
    ctl wait 4 >/dev/null
    if [ "$1" = right ]; then
        ctl interact "$x" 101 0 "$2" >/dev/null
    else
        ctl mouse left click >/dev/null
    fi
    ctl wait 8 >/dev/null
    ctl key shift up >/dev/null
    ctl wait 6 >/dev/null
}

# The control: the same Nightly, unmodified (the launcher exports it as
# `CONTROL_GAME`), so the only difference is the package. The id must be unknown.
control_leg() {
    echo "== control: the same Nightly without this package =="
    launch "$CONTROL_WORLD" "$CONTROL_GAME"
    arena
    ctl command "item replace entity @s hotbar.0 with $UNIT 1" >/dev/null 2>&1 || true
    ctl wait 4 >/dev/null
    ctl inventory | jq -e "[.hotbar[], .main[] | select(.item == \"$UNIT\")] | length == 0" >/dev/null \
        || fail "the control game has the unit item, so the package was in it"
    ctl command "execute in minecraft:the_end run setblock $CHEST_X 101 0 $UNIT" >/dev/null 2>&1 || true
    ctl wait 4 >/dev/null
    local name
    name=$(block_name "$CHEST_X" 101 0)
    [ "$name" = "minecraft:air" ] || fail "the control game holds $name, so the item id was known"
    echo "  without the package: no unit item, the id is unknown"
    ctl quit >/dev/null 2>&1 || true
}

echo "== launch (The End arena, content + native bundle) =="
if [ "$CONTROL" = 1 ]; then
    [ -n "$CONTROL_GAME" ] || { echo "CONTROL=1 needs CONTROL_GAME" >&2; exit 2; }
    control_leg
fi
launch
arena

echo "== A: the unit item registers and is held =="
ctl command "item replace entity @s hotbar.0 with $UNIT 1" >/dev/null
ctl wait 4 >/dev/null
ctl select 1 >/dev/null
ctl inventory | jq -e "[.hotbar[], .main[] | select(.item == \"$UNIT\")] | length >= 1" >/dev/null \
    || fail "the unit item did not register: $(ctl inventory | jq -c '{hotbar,main}')"
read_unit
[ "$HELD" = "$UNIT" ] || fail "the held item is '$HELD', expected $UNIT"
echo "  held: $HELD, no contents component: $([ -z "$COMPONENT" ] && echo yes || echo no)"

echo "== B: a new unit is empty and reports the jar's numbers =="
LINE=$(list_line)
echo "  $LINE"
case "$LINE" in
    "$UNIT: 0 of $SLOTS kinds, 0 items, $CAPACITY each at most") ;;
    *) fail "a new unit does not report 0 of $SLOTS kinds of $CAPACITY: $LINE" ;;
esac
ctl messages 16 | jq -r '.chat[]' | grep -qx -- "- empty" || fail "a new unit does not list as empty"
[ "$KINDS" = 0 ] || fail "an empty unit carries contents: $COMPONENT"

echo "== C: one slot fills to exactly 255 and refuses the rest =="
ctl command "give @s minecraft:diamond 300" >/dev/null
ctl wait 6 >/dev/null
say "psu put minecraft:diamond 300"
ctl wait 12 >/dev/null
replies
read_unit
echo "  held: $HELD, $KINDS kinds, component: ${COMPONENT:-<none>}"
[ "$S0_COUNT" = "$CAPACITY" ] || fail "the unit took '${S0_COUNT:-nothing}' diamonds, expected $CAPACITY"
LEFT=$(ctl inventory | jq -r '.counts["minecraft:diamond"] // 0')
[ "$LEFT" = 45 ] || fail "the inventory holds $LEFT diamonds, expected the 45 the unit refused"
echo "  the unit took $CAPACITY of 300; $LEFT stayed in the inventory"

echo "== D: a second kind takes the next slot =="
ctl command "give @s minecraft:cobblestone 10" >/dev/null
ctl wait 6 >/dev/null
say "psu put minecraft:cobblestone 10"
ctl wait 12 >/dev/null
expect_unit "$CAPACITY" 10 2

echo "== E: sneak right-click a chest deposits all but one of each kind =="
ctl command "execute in minecraft:the_end run setblock $CHEST_X 101 0 minecraft:chest" >/dev/null
ctl wait 6 >/dev/null
[ "$(block_name "$CHEST_X" 101 0)" = "minecraft:chest" ] || fail "the chest did not place"
sneak_click right west
DIAMONDS=$(container_count "$CHEST_X" 101 0 minecraft:diamond)
COBBLE=$(container_count "$CHEST_X" 101 0 minecraft:cobblestone)
[ "$DIAMONDS" = 254 ] || fail "the chest holds $DIAMONDS diamonds, expected 254 (all but one)"
[ "$COBBLE" = 9 ] || fail "the chest holds $COBBLE cobblestone, expected 9 (all but one)"
[ "$(block_name "$CHEST_X" 101 0)" = "minecraft:chest" ] || fail "the chest is gone"
expect_unit 1 1 2

echo "== F: sneak left-click the chest takes back the kinds the unit holds =="
sneak_click left west
DIAMONDS=$(container_count "$CHEST_X" 101 0 minecraft:diamond)
COBBLE=$(container_count "$CHEST_X" 101 0 minecraft:cobblestone)
if [ "$SELFTEST" = 1 ]; then
    echo "(selftest: asserting the chest still holds 254 diamonds)"
    [ "$DIAMONDS" = 254 ] || fail "selftest: the chest holds $DIAMONDS diamonds, the flipped expectation fails as it must"
fi
[ "$DIAMONDS" = 0 ] || fail "the chest still holds $DIAMONDS diamonds after the withdraw"
[ "$COBBLE" = 0 ] || fail "the chest still holds $COBBLE cobblestone after the withdraw"
expect_unit "$CAPACITY" 10 2
[ "$(block_name "$CHEST_X" 101 0)" = "minecraft:chest" ] || fail "the withdraw broke the chest"

echo "== F2: a kind the unit does not hold stays, and a plain item deposits nothing =="
ctl container "$CHEST_X" 101 0 minecraft:dirt 16 >/dev/null
ctl wait 6 >/dev/null
sneak_click left west
[ "$(container_count "$CHEST_X" 101 0 minecraft:dirt)" = 16 ] || fail "the unit took dirt it does not hold"
expect_unit "$CAPACITY" 10 2
ctl command "give @s minecraft:diamond 1" >/dev/null
ctl wait 4 >/dev/null
ctl command "item replace entity @s hotbar.1 with minecraft:diamond 1" >/dev/null
ctl wait 4 >/dev/null
ctl select 2 >/dev/null
ctl wait 2 >/dev/null
sneak_click right west
[ "$(container_count "$CHEST_X" 101 0 minecraft:dirt)" = 16 ] || fail "a plain item changed the chest"
[ "$(container_total "$CHEST_X" 101 0)" = 16 ] || fail "a plain item deposited into the chest"
ctl select 1 >/dev/null
ctl wait 2 >/dev/null
echo "  the chest still holds its 16 dirt; a plain diamond deposited nothing"

echo "== G: the contents survive a drop and a pickup =="
read_unit
BEFORE_TOTAL=$TOTAL
[ "$BEFORE_TOTAL" = 265 ] || fail "the unit holds $BEFORE_TOTAL items before the drop, expected 265"
ctl command "execute in minecraft:the_end run tp @s $X0.5 101 4.5" >/dev/null
ctl wait 6 >/dev/null
ctl drop all >/dev/null
ctl wait 20 >/dev/null
DROP=$(ctl entities 8 | jq -c --arg unit "$UNIT" \
    '[.entities[] | select(.kind == "item" and .item.item == $unit)] | first')
[ -n "$DROP" ] && [ "$DROP" != null ] || fail "the dropped unit is not on the ground: $(ctl inventory | jq -c .held)"
DROPPED=$(printf '%s' "$DROP" | python3 "$PORT/tools/unit_state.py")
eval "$DROPPED"
[ "$HELD" = "$UNIT" ] || fail "the dropped stack is '$HELD', expected $UNIT"
[ "$TOTAL" = "$BEFORE_TOTAL" ] || fail "the dropped stack holds $TOTAL items, expected $BEFORE_TOTAL"
echo "  the dropped stack still holds $TOTAL items in $KINDS kinds: $COMPONENT"
POS=$(printf '%s' "$DROP" | jq -r '"\(.pos[0]) \(.pos[1]) \(.pos[2])"')
ctl tp $POS >/dev/null
ctl wait 60 >/dev/null
ctl select "$UNIT" >/dev/null
ctl wait 4 >/dev/null
read_unit
[ "$HELD" = "$UNIT" ] || fail "the dropped unit was not picked back up (held '$HELD')"
[ "$TOTAL" = "$BEFORE_TOTAL" ] || fail "the unit holds $TOTAL items after the pickup, expected $BEFORE_TOTAL"
expect_unit "$CAPACITY" 10 2

echo "== H: the contents survive a relaunch =="
ctl quit >/dev/null 2>&1 || true
sleep 2
launch
ctl wait 20 >/dev/null
ctl select 1 >/dev/null
ctl wait 4 >/dev/null
expect_unit "$CAPACITY" 10 2
LINE=$(list_line)
echo "  after the relaunch: $LINE"
case "$LINE" in
    "$UNIT: 2 of $SLOTS kinds, 265 items, $CAPACITY each at most") ;;
    *) fail "the relaunched unit does not report 2 kinds of 265 items: $LINE" ;;
esac
echo "  the chest still holds its 16 dirt: $(container_count "$CHEST_X" 101 0 minecraft:dirt)"

echo "== K: the unit's menu opens, shows its contents, and moves one stack each way =="
# State carried in from H: the held tier-1 unit holds 255 diamonds and 10
# cobblestone. The menu is the engine chest screen: its title carries the
# exact totals, its first slots the kinds (the diamond count shows capped at
# the 64 stack size — the engine refuses a larger slot count — while the unit's
# own component keeps 255). Clicks move one stack at a time between the menu,
# the cursor and the unit.
ctl command "execute in minecraft:the_end run tp @s $X0.5 101 0.5 0 -90" >/dev/null
ctl wait 6 >/dev/null
INV_BEFORE=$(ctl inventory | jq -r '.counts["minecraft:diamond"] // 0')
say "psu open"
ctl wait 12 >/dev/null
MENU=$(ctl screen)
echo "  menu screen: $(jq -c '{screen, title: [.title[]?.text], rows: [.slots[]? | select(.slot >= 300 and ((.item // "") != "")) | {slot, item, count}]}' <<<"$MENU")"
jq -e '.screen == "container"' <<<"$MENU" >/dev/null \
    || fail "/psu open did not open a container menu: $(jq -c '{screen, container}' <<<"$MENU")"
TITLE=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU")
[ "$TITLE" = "$UNIT: 2 of $SLOTS kinds, 265 items" ] \
    || fail "the menu title is '$TITLE', expected '$UNIT: 2 of $SLOTS kinds, 265 items'"
MENU_DIAMOND=$(jq -r '[.slots[]? | select(.slot >= 300 and .item == "minecraft:diamond") | .count] | first // 0' <<<"$MENU")
MENU_COBBLE=$(jq -r '[.slots[]? | select(.slot >= 300 and .item == "minecraft:cobblestone") | .count] | first // 0' <<<"$MENU")
[ "$MENU_DIAMOND" = 64 ] || fail "the menu shows $MENU_DIAMOND diamonds, expected the 64-capped view of 255"
[ "$MENU_COBBLE" = 10 ] || fail "the menu shows $MENU_COBBLE cobblestone, expected 10"
DSLOT=$(jq -r '[.slots[]? | select(.slot >= 300 and .item == "minecraft:diamond") | .slot] | first // empty' <<<"$MENU")
[ -n "$DSLOT" ] || fail "no diamond slot in the unit menu: $(jq -c '[.slots[]? | select(.slot >= 300)]' <<<"$MENU")"
SHOT=${PSU_MENU_PNG:-/tmp/opencode/pocketstorage-menu.png}
ctl screenshot "$SHOT" >/dev/null 2>&1 || echo "  (the menu screenshot did not run)"
echo "  menu screenshot: $SHOT"
echo "== K withdraw: click the diamond slot takes one stack onto the cursor =="
ctl click-slot "$DSLOT" >/dev/null
ctl wait 8 >/dev/null
MENU2=$(ctl screen)
echo "  after the withdraw click: $(jq -c '{rows: [.slots[]? | select((.slot >= 300 and ((.item // "") != "")) or (.item == "minecraft:diamond" and .slot < 0)) | {slot, item, count}], carried: (.carried // .cursor // null)}' <<<"$MENU2")"
TITLE2=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU2")
echo "  still-open title after the withdraw click (parsed): $TITLE2"
[ "$TITLE2" = "$UNIT: 2 of $SLOTS kinds, 201 items" ] \
    || fail "the still-open menu title after the withdraw click is '$TITLE2', expected '$UNIT: 2 of $SLOTS kinds, 201 items' (191 diamonds + 10 cobblestone, refreshed in place without closing)"
CARRIED2_ITEM=$(jq -r '(.carried // .cursor // {}).item // ""' <<<"$MENU2")
CARRIED2_COUNT=$(jq -r '(.carried // .cursor // {}).count // 0' <<<"$MENU2")
echo "  carried after the withdraw click (parsed): $CARRIED2_ITEM x$CARRIED2_COUNT"
[ "$CARRIED2_ITEM" = "minecraft:diamond" ] && [ "$CARRIED2_COUNT" = 64 ] \
    || fail "the withdrawn stack is not on the cursor after the title refresh: $CARRIED2_ITEM x$CARRIED2_COUNT, expected 64 diamonds"
ctl close >/dev/null
ctl wait 8 >/dev/null
read_unit
if [ "$MENU_SELFTEST" = 1 ]; then
    echo "(menu-selftest: asserting the unit still holds 255 diamonds)"
    [ "$S0_COUNT" = 255 ] || fail "menu-selftest: the unit holds ${S0_COUNT:-nothing} diamonds after the menu withdraw, the flipped expectation fails as it must"
fi
[ "$S0_COUNT" = 191 ] || fail "after the menu withdraw the unit holds ${S0_COUNT:-nothing} diamonds, expected 191 (255 - 64)"
INV_AFTER_WITHDRAW=$(ctl inventory | jq -r '.counts["minecraft:diamond"] // 0')
[ "$INV_AFTER_WITHDRAW" = $((INV_BEFORE + 64)) ] \
    || fail "the inventory holds $INV_AFTER_WITHDRAW diamonds after the withdraw and close, expected $((INV_BEFORE + 64))"
echo "  the unit holds 191 diamonds and the inventory gained the withdrawn 64"
echo "== K deposit: pick a diamond stack up from the inventory and click it back in =="
say "psu open"
ctl wait 12 >/dev/null
MENU=$(ctl screen)
DSLOT=$(jq -r '[.slots[]? | select(.slot >= 300 and .item == "minecraft:diamond") | .slot] | first // empty' <<<"$MENU")
[ -n "$DSLOT" ] || fail "the reopened menu has no diamond slot: $(jq -c '{screen, title: [.title[]?.text]}' <<<"$MENU")"
PSLOT=$(jq -r '[.slots[]? | select(.slot < 300 and .item == "minecraft:diamond" and .count == 64) | .slot] | first // empty' <<<"$MENU")
[ -n "$PSLOT" ] || fail "no 64-diamond stack in the menu's player inventory: $(jq -c '[.slots[]? | select(.slot < 300 and .item != null)]' <<<"$MENU")"
ctl click-slot "$PSLOT" >/dev/null
ctl wait 8 >/dev/null
ctl click-slot "$DSLOT" >/dev/null
ctl wait 8 >/dev/null
MENU3=$(ctl screen)
echo "  after the deposit click: $(jq -c '{screen, rows: [.slots[]? | select(.slot >= 300 and ((.item // "") != "")) | {slot, item, count}]}' <<<"$MENU3")"
TITLE3=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU3")
echo "  still-open title after the deposit click (parsed): $TITLE3"
[ "$TITLE3" = "$UNIT: 2 of $SLOTS kinds, 265 items" ] \
    || fail "the still-open menu title after the deposit click is '$TITLE3', expected '$UNIT: 2 of $SLOTS kinds, 265 items' (refreshed in place without closing)"
ctl close >/dev/null
ctl wait 8 >/dev/null
read_unit
[ "$HELD" = "$UNIT" ] || fail "after the menu deposit the held item is '$HELD'"
[ "$S0_COUNT" = 255 ] || fail "after the menu deposit the unit holds ${S0_COUNT:-nothing} diamonds, expected 255 (191 + 64)"
INV_AFTER_DEPOSIT=$(ctl inventory | jq -r '.counts["minecraft:diamond"] // 0')
[ "$INV_AFTER_DEPOSIT" = "$INV_BEFORE" ] \
    || fail "the inventory holds $INV_AFTER_DEPOSIT diamonds after the deposit round trip, expected $INV_BEFORE"
expect_unit "$CAPACITY" 10 2
echo "== K use: plain right-click in air opens the same menu =="
ctl command "execute in minecraft:the_end run tp @s $X0.5 101 0.5 0 -90" >/dev/null
ctl wait 6 >/dev/null
ctl select 1 >/dev/null
ctl wait 4 >/dev/null
ctl use-item >/dev/null
ctl wait 12 >/dev/null
MENU=$(ctl screen)
echo "  use-item menu: $(jq -c '{screen, title: [.title[]?.text]}' <<<"$MENU")"
jq -e '.screen == "container"' <<<"$MENU" >/dev/null \
    || fail "plain use of the unit did not open its menu: $(jq -c '{screen, container}' <<<"$MENU")"
TITLE=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU")
[ "$TITLE" = "$UNIT: 2 of $SLOTS kinds, 265 items" ] || fail "the use-opened menu title is '$TITLE'"
ctl close >/dev/null
ctl wait 6 >/dev/null
echo "menu PASS: title and slots exact, one stack withdrawn (255 -> 191) and deposited back (191 -> 255) through menu clicks, inventory exact at both ends"

echo "== L: pickup absorption — a held kind absorbs on pickup and voids the excess =="
# A fresh unit at exactly 250/255 diamonds (the menu's unit above is spent).
ctl command "execute in minecraft:the_end run kill @e[type=item]" >/dev/null
ctl wait 6 >/dev/null
ctl command "item replace entity @s hotbar.0 with $UNIT 1" >/dev/null
ctl wait 6 >/dev/null
ctl select 1 >/dev/null
ctl wait 4 >/dev/null
ctl command "execute in minecraft:the_end run tp @s $X0.5 101 0.5" >/dev/null
ctl wait 6 >/dev/null
ctl command "give @s minecraft:diamond 250" >/dev/null
ctl wait 6 >/dev/null
say "psu put minecraft:diamond 250"
ctl wait 12 >/dev/null
read_unit
[ "${S0_COUNT:-}" = 250 ] || fail "the pickup fixture unit holds ${S0_COUNT:-none} diamonds, expected 250"
LOOSE_DIAMONDS_BEFORE=$(ctl inventory | jq -r '.counts["minecraft:diamond"] // 0')
echo "  arranged: unit 250/255 diamonds, loose diamonds in inventory: $LOOSE_DIAMONDS_BEFORE"
echo "  summon 64 diamonds on the ground: $(ctl command "execute in minecraft:the_end run summon minecraft:item $((X0 + 1)).5 102 0.5 {Item:{id:\"minecraft:diamond\",count:64},PickupDelay:0s}")"
ctl wait 20 >/dev/null
echo "  ground before the touch: entities=$(ground_entities minecraft:diamond) count=$(ground_count minecraft:diamond) first=$(ground_first minecraft:diamond)"
ctl command "execute in minecraft:the_end run tp @s $((X0 + 1)).5 101 0.5" >/dev/null
ctl wait 60 >/dev/null
GROUND_AFTER=$(ground_entities minecraft:diamond)
GROUND_COUNT_AFTER=$(ground_count minecraft:diamond)
LOOSE_DIAMONDS_AFTER=$(ctl inventory | jq -r '.counts["minecraft:diamond"] // 0')
echo "  ground after the pickup: entities=$GROUND_AFTER count=$GROUND_COUNT_AFTER loose diamonds=$LOOSE_DIAMONDS_AFTER (before $LOOSE_DIAMONDS_BEFORE)"
[ "$GROUND_AFTER" = 0 ] || fail "the ground diamond entity is still there ($GROUND_AFTER entities, $GROUND_COUNT_AFTER diamonds), expected gone"
[ "$GROUND_COUNT_AFTER" = 0 ] || fail "the ground still holds $GROUND_COUNT_AFTER diamonds, expected 0"
read_unit
if [ "$PICKUP_SELFTEST" = 1 ]; then
    echo "(pickup-selftest: asserting the unit still holds 250 diamonds)"
    [ "${S0_COUNT:-}" = 250 ] || fail "pickup-selftest: the unit holds ${S0_COUNT:-nothing} diamonds after the pickup, the flipped expectation fails as it must"
fi
[ "${S0_COUNT:-}" = 255 ] || fail "after the pickup the unit holds ${S0_COUNT:-nothing} diamonds, expected 255 (250 + 5 absorbed)"
[ "$KINDS" = 1 ] && [ "$TOTAL" = 255 ] || fail "after the pickup the unit reads $KINDS kinds / $TOTAL items, expected 1 / 255"
[ "$LOOSE_DIAMONDS_AFTER" = "$LOOSE_DIAMONDS_BEFORE" ] \
    || fail "loose diamonds are $LOOSE_DIAMONDS_AFTER after the pickup, expected $LOOSE_DIAMONDS_BEFORE unchanged (the absorbed 5 came out of the ground stack, not the inventory)"
VOIDED=$((64 - 5 - (LOOSE_DIAMONDS_AFTER - LOOSE_DIAMONDS_BEFORE) - GROUND_COUNT_AFTER))
echo "  voided arithmetic: 64 dropped - 5 absorbed - 0 loose delta - $GROUND_COUNT_AFTER on the ground = $VOIDED voided"
[ "$VOIDED" = 59 ] || fail "the voided count computes to $VOIDED, expected 59"
echo "  the unit absorbed 5 into its diamond slot (250 -> 255), the ground entity is gone, and 59 were voided"

echo "== L counterfactual: a kind the unit does not hold is never absorbed =="
EMERALD_LOOSE_BEFORE=$(ctl inventory | jq -r '.counts["minecraft:emerald"] // 0')
echo "  summon 64 emeralds with a pickup delay: $(ctl command "execute in minecraft:the_end run summon minecraft:item $((X0 + 1)).5 102 3.5 {Item:{id:\"minecraft:emerald\",count:64},PickupDelay:32767s}")"
ctl wait 20 >/dev/null
ctl command "execute in minecraft:the_end run tp @s $((X0 + 1)).5 101 3.5" >/dev/null
ctl wait 40 >/dev/null
EMERALD_GROUND_ENTITIES=$(ground_entities minecraft:emerald)
EMERALD_GROUND_COUNT=$(ground_count minecraft:emerald)
echo "  ground emeralds under the delay: entities=$EMERALD_GROUND_ENTITIES count=$EMERALD_GROUND_COUNT first=$(ground_first minecraft:emerald)"
[ "$EMERALD_GROUND_ENTITIES" = 1 ] || fail "the delayed emerald entity is not on the ground ($EMERALD_GROUND_ENTITIES entities), expected exactly 1 present"
[ "$EMERALD_GROUND_COUNT" = 64 ] || fail "the delayed ground emeralds count $EMERALD_GROUND_COUNT, expected exactly 64 present"
read_unit
[ "${S0_COUNT:-}" = 255 ] || fail "the unit changed under the delayed emerald (${S0_COUNT:-nothing} diamonds), expected 255 unchanged"
[ "$(ctl inventory | jq -r '.counts["minecraft:emerald"] // 0')" = "$EMERALD_LOOSE_BEFORE" ] \
    || fail "the delayed emerald pickup reached the inventory, expected loose emeralds unchanged at $EMERALD_LOOSE_BEFORE"
echo "  under its pickup delay the kind-not-held stack stays on the ground, exact: 1 entity of 64 emeralds, unit unchanged"
ctl command "execute in minecraft:the_end run kill @e[type=item]" >/dev/null
ctl wait 6 >/dev/null
[ "$(ground_entities minecraft:emerald)" = 0 ] || fail "the delayed emerald cleanup left entities behind"
echo "  summon 64 emeralds with no pickup delay: $(ctl command "execute in minecraft:the_end run summon minecraft:item $((X0 + 1)).5 102 3.5 {Item:{id:\"minecraft:emerald\",count:64},PickupDelay:0s}")"
ctl wait 20 >/dev/null
ctl command "execute in minecraft:the_end run tp @s $((X0 + 1)).5 101 3.5" >/dev/null
ctl wait 60 >/dev/null
EMERALD_GROUND_AFTER=$(ground_entities minecraft:emerald)
EMERALD_LOOSE_AFTER=$(ctl inventory | jq -r '.counts["minecraft:emerald"] // 0')
echo "  ground emeralds after the touch: entities=$EMERALD_GROUND_AFTER loose emeralds=$EMERALD_LOOSE_AFTER (before $EMERALD_LOOSE_BEFORE)"
[ "$EMERALD_GROUND_AFTER" = 0 ] || fail "the undelayed emerald entity is still on the ground ($EMERALD_GROUND_AFTER), expected vanilla pickup"
[ "$EMERALD_LOOSE_AFTER" = $((EMERALD_LOOSE_BEFORE + 64)) ] \
    || fail "loose emeralds are $EMERALD_LOOSE_AFTER, expected $((EMERALD_LOOSE_BEFORE + 64)) (vanilla took all 64, the unit none)"
read_unit
[ "${S0_COUNT:-}" = 255 ] && [ "$KINDS" = 1 ] \
    || fail "the unit absorbed a kind it does not hold (${S0_COUNT:-nothing} diamonds in $KINDS kinds), expected 255 in 1 kind unchanged"
echo "  without the delay vanilla took the kind-not-held stack into the inventory (64 exact) and the unit absorbed and voided none of it"
ctl command "clear @s minecraft:emerald" >/dev/null
ctl wait 6 >/dev/null
[ "$(ctl inventory | jq -r '.counts["minecraft:emerald"] // 0')" = 0 ] || fail "the emerald cleanup left loose emeralds behind"
echo "pickup PASS: unit 250/255 + dropped 64 diamonds -> unit 255 parsed exact, ground entity gone parsed (0 entities, 0 count), loose inventory unchanged so 59 voided; kind-not-held stays on the ground exact under pickup delay and goes to the inventory only without one, unit unchanged both times"

echo "== M: the tooltip — exact capacity line and hints over the unit, neither over a plain diamond =="
# Arrange the hover fixture: the unit in hotbar slot 0, a plain diamond stack
# in hotbar slot 1. The inventory screen is opened and the cursor moved over
# each slot with `ctl scroll-at X Y 0` (a pure cursor move, no click) to the
# centre of the slot's parsed `ctl ui` widget bounds. No ctl reply carries
# tooltip text, so the script's own assertions are the parsed slot geometry,
# the screenshots existing, and a tooltip-box pixel differential (the unit's
# six-line box against the diamond's name-only box); the exact wording is
# proven by reading the three PNGs after the run (vision).
ctl command "item replace entity @s hotbar.0 with $UNIT 1" >/dev/null
ctl command "item replace entity @s hotbar.1 with minecraft:diamond 5" >/dev/null
ctl wait 6 >/dev/null
ctl select 1 >/dev/null
ctl wait 4 >/dev/null
ctl inventory | jq -e '[.hotbar[] | select(.item == "pocketstorage:psu_1")] | length == 1' >/dev/null \
    || fail "the tooltip fixture's unit is not in the hotbar: $(ctl inventory | jq -c .hotbar)"
HOTBAR_DIAMOND=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "minecraft:diamond") | .count] | add // 0')
echo "  arranged: unit in hotbar slot 0, plain diamonds in hotbar: $HOTBAR_DIAMOND"
[ "$HOTBAR_DIAMOND" -ge 1 ] || fail "the tooltip fixture's plain diamond is not in the hotbar"
# Survival, so `open-inventory` is the slot-bearing inventory screen (the
# creative screen's parsed reply carries no slots); phase J sets it too.
ctl command "gamemode survival @s" >/dev/null
ctl wait 6 >/dev/null
ctl open-inventory >/dev/null
ctl wait 12 >/dev/null
SCREEN_M=$(ctl screen)
echo "  inventory screen: $(jq -c '{screen, hotbar: [.slots[]? | select(.slot == 0 or .slot == 1) | {slot, item, count}]}' <<<"$SCREEN_M")"
jq -e '.slots[]? | select(.slot == 0 and .item == "pocketstorage:psu_1")' <<<"$SCREEN_M" >/dev/null \
    || fail "the open inventory's slot 0 is not the unit (parsed): $(jq -c '.slots[0:3]' <<<"$SCREEN_M")"
jq -e '.slots[]? | select(.slot == 1 and .item == "minecraft:diamond")' <<<"$SCREEN_M" >/dev/null \
    || fail "the open inventory's slot 1 is not a plain diamond (parsed): $(jq -c '.slots[0:3]' <<<"$SCREEN_M")"
UI_M=$(ctl ui)
echo "  slot widgets: $(jq -c '[.widgets[]? | select(.id | startswith("slot-")) | .id] | .[0:12]' <<<"$UI_M")"
echo "  slot-0 bounds (parsed): $(jq -c '.widgets[]? | select(.id == "slot-0") | {bounds, stack}' <<<"$UI_M")"
slot_centre() { # slot_centre SLOT_ID -> "X Y" GUI px (parsed bounds centre)
    jq -r --arg id "$1" '.widgets[]? | select(.id == $id) | (.bounds | if type == "array" then "\((.[0] + .[2] / 2) | floor) \(((.[1] + .[3] / 2) | floor))" else "\((.x + .w / 2) | floor) \(((.y + .h / 2) | floor))" end)' <<<"$UI_M"
}
UNIT_PT=$(slot_centre slot-0)
DIAMOND_PT=$(slot_centre slot-1)
echo "  hover points (parsed ui bounds): unit slot-0 at $UNIT_PT, diamond slot-1 at $DIAMOND_PT"
[ -n "$UNIT_PT" ] && [ -n "$DIAMOND_PT" ] || fail "no parsed ui bounds for the hotbar slots: $(jq -c '.widgets[]? | select(.id | startswith("slot-")) | {id, bounds}' <<<"$UI_M" | head -c 600)"
SHOT_DIR=${PSU_TOOLTIP_PNG_DIR:-/tmp/opencode/pocketstorage-tooltip}
mkdir -p "$SHOT_DIR"
hover_at() { # hover_at "X Y"
    ctl scroll-at $1 0 >/dev/null
    ctl wait 14 >/dev/null
}
echo "== M hover 1: unit slot, no Shift (expect only the press-Shift prompt) =="
hover_at "$UNIT_PT"
ctl screenshot "$SHOT_DIR/tooltip-noshift.png" >/dev/null 2>&1 || fail "the no-shift hover screenshot did not run"
echo "  no-shift unit hover screenshot: $SHOT_DIR/tooltip-noshift.png"
echo "== M hover 2: unit slot, Shift held (expect capacity line + both hints) =="
ctl key shift down >/dev/null
ctl wait 4 >/dev/null
hover_at "$UNIT_PT"
ctl screenshot "$SHOT_DIR/tooltip-unit.png" >/dev/null 2>&1 || fail "the unit hover screenshot did not run"
echo "  shift-held unit hover screenshot: $SHOT_DIR/tooltip-unit.png"
echo "== M hover 3: plain diamond slot, Shift still held (expect neither line) =="
hover_at "$DIAMOND_PT"
ctl screenshot "$SHOT_DIR/tooltip-diamond.png" >/dev/null 2>&1 || fail "the diamond hover screenshot did not run"
echo "  shift-held diamond hover screenshot: $SHOT_DIR/tooltip-diamond.png"
ctl key shift up >/dev/null
ctl wait 4 >/dev/null
ctl close >/dev/null
ctl wait 8 >/dev/null
for f in tooltip-noshift tooltip-unit tooltip-diamond; do
    [ -s "$SHOT_DIR/$f.png" ] || fail "the $f screenshot is missing or empty: $SHOT_DIR/$f.png"
    echo "  $f.png: $(stat -c%s "$SHOT_DIR/$f.png") bytes"
done
# Tooltip-box pixel differential: count the dark-purple tooltip fill pixels
# in each frame. The window, icons and cursor slot are the same in all three;
# only the tooltip box changes (name only / name + prompt / name + five
# detail lines), so the counts must grow with the lines drawn.
tooltip_box_px() { # tooltip_box_px PNG -> dark-fill pixel count in the hover quadrant
    python3 - "$1" <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGB")
px = im.load()
w, h = im.size
n = 0
for y in range(h):
    for x in range(w):
        r, g, b = px[x, y]
        if r < 48 and g < 32 and 8 < b < 96:
            n += 1
print(n)
PY
}
BOX_NOSHIFT=$(tooltip_box_px "$SHOT_DIR/tooltip-noshift.png")
BOX_UNIT=$(tooltip_box_px "$SHOT_DIR/tooltip-unit.png")
BOX_DIAMOND=$(tooltip_box_px "$SHOT_DIR/tooltip-diamond.png")
echo "  tooltip-box dark pixels: unit(shift)=$BOX_UNIT noshift=$BOX_NOSHIFT diamond(shift)=$BOX_DIAMOND"
if [ "$TOOLTIP_SELFTEST" = 1 ]; then
    echo "(tooltip-selftest: asserting the diamond box is at least the unit box)"
    [ "$BOX_DIAMOND" -ge "$BOX_UNIT" ] || fail "tooltip-selftest: the diamond tooltip box ($BOX_DIAMOND px) is smaller than the unit's ($BOX_UNIT px), the flipped expectation fails as it must"
fi
[ "$BOX_UNIT" -gt "$BOX_DIAMOND" ] \
    || fail "the unit tooltip box ($BOX_UNIT dark px) is not larger than the plain diamond's ($BOX_DIAMOND dark px) under Shift — the detail lines were not drawn"
[ "$BOX_NOSHIFT" -gt "$BOX_DIAMOND" ] \
    || fail "the no-shift unit tooltip box ($BOX_NOSHIFT dark px) is not larger than the diamond's ($BOX_DIAMOND dark px) — the press-Shift prompt was not drawn"
echo "tooltip PASS: shift-held unit hover draws a strictly larger tooltip box than the plain diamond hover (parsed geometry, screenshots taken), and the no-shift unit hover draws the smaller prompt box; exact wording read from the PNGs after the run"

echo "== N: the unit UUID — minted per unit, preserved, and shown under advanced tooltips =="
# The unit M arranged in hotbar.0 has ticked in the inventory since its
# `item replace` (the give/craft mint): its UUID is read parsed from
# `ctl inventory`, never from a message.
ctl wait 12 >/dev/null
ctl select 1 >/dev/null
ctl wait 4 >/dev/null
read_unit
[ "$HELD" = "$UNIT" ] || fail "the UUID fixture unit is not held (held '$HELD')"
UUID1=$UUID
echo "  unit uuid (parsed from ctl inventory): $UUID1"
case "$UUID1" in
    ????????-????-4???-[89ab]???-????????????) ;;
    *) fail "the unit's uuid is '$UUID1', not a canonical version-4 UUID string" ;;
esac
PREFIX=${UUID1:0:8}
echo "  its first 8 chars: $PREFIX"
if [ "$UUID_SELFTEST" = 1 ]; then
    case "${PREFIX:0:1}" in
        0) FLIPPED="1${PREFIX:1}" ;;
        *) FLIPPED="0${PREFIX:1}" ;;
    esac
    echo "(uuid-selftest: expecting the flipped prefix $FLIPPED)"
    [ "$FLIPPED" = "$PREFIX" ] || fail "uuid-selftest: the flipped prefix expectation fails as it must (expected $FLIPPED, the unit's uuid starts $PREFIX)"
fi
echo "== N: a second unit mints a different UUID, and the first keeps its own =="
ctl command "item replace entity @s hotbar.2 with $UNIT 1" >/dev/null
ctl wait 12 >/dev/null
ctl select 3 >/dev/null
ctl wait 4 >/dev/null
read_unit
UUID2=$UUID
echo "  second unit uuid (parsed): $UUID2"
case "$UUID2" in
    ????????-????-4???-[89ab]???-????????????) ;;
    *) fail "the second unit's uuid is '$UUID2', not a canonical version-4 UUID string" ;;
esac
[ "$UUID2" != "$UUID1" ] || fail "two units share the uuid $UUID1; each unit must mint its own"
ctl select 1 >/dev/null
ctl wait 4 >/dev/null
read_unit
[ "$UUID" = "$UUID1" ] || fail "the first unit's uuid changed to '$UUID' on a later tick, expected $UUID1 unchanged (no re-mint)"
echo "  distinct per unit, stable across ticks: $UUID1 vs $UUID2"
echo "== N: the UUID survives a drop and a pickup =="
ctl command "execute in minecraft:the_end run tp @s $X0.5 101 4.5" >/dev/null
ctl wait 6 >/dev/null
ctl drop all >/dev/null
ctl wait 20 >/dev/null
DROP=$(ctl entities 8 | jq -c --arg unit "$UNIT" \
    '[.entities[] | select(.kind == "item" and .item.item == $unit)] | first')
[ -n "$DROP" ] && [ "$DROP" != null ] || fail "the dropped unit is not on the ground: $(ctl inventory | jq -c .held)"
eval "$(printf '%s' "$DROP" | python3 "$PORT/tools/unit_state.py")"
echo "  dropped unit uuid (parsed from the entity): $UUID"
[ "$UUID" = "$UUID1" ] || fail "the dropped unit's uuid is '$UUID', expected $UUID1 unchanged"
POS=$(printf '%s' "$DROP" | jq -r '"\(.pos[0]) \(.pos[1]) \(.pos[2])"')
ctl tp $POS >/dev/null
ctl wait 60 >/dev/null
ctl select "$UNIT" >/dev/null
ctl wait 4 >/dev/null
read_unit
[ "$HELD" = "$UNIT" ] || fail "the dropped unit was not picked back up (held '$HELD')"
[ "$UUID" = "$UUID1" ] || fail "the picked-up unit's uuid is '$UUID', expected $UUID1 unchanged"
echo "  drop/pickup preserved the uuid exactly: $UUID1"
echo "== N hover: advanced tooltips on — ID line over the unit, none over a plain diamond =="
# Hover the known-UUID1 unit wherever pickup left it in the hotbar (found
# by its parsed uuid; replacing it would mint a different identity), with
# a plain diamond in another hotbar slot, then flip advanced tooltips with
# the real F3+H chord and assert the parsed `ctl status` flip both ways.
UNIT_SLOT=$(ctl inventory | jq -r --arg u "$UUID1" \
    '[.hotbar[] | select(.item == "pocketstorage:psu_1" and ((.components // "") | contains($u))) | .slot] | first // empty')
[ -n "$UNIT_SLOT" ] || fail "no hotbar unit carries uuid $UUID1: $(ctl inventory | jq -c .hotbar)"
DIAMOND_SLOT=1
[ "$UNIT_SLOT" = 1 ] && DIAMOND_SLOT=2
echo "  the known-uuid unit is in hotbar slot $UNIT_SLOT; the plain diamond goes in hotbar slot $DIAMOND_SLOT"
ctl command "item replace entity @s hotbar.$DIAMOND_SLOT with minecraft:diamond 5" >/dev/null
ctl wait 6 >/dev/null
ctl command "gamemode survival @s" >/dev/null
ctl wait 6 >/dev/null
ADV_BEFORE=$(ctl status | jq -r '.debug.advanced_tooltips')
echo "  advanced_tooltips before (parsed status): $ADV_BEFORE"
[ "$ADV_BEFORE" = false ] || fail "advanced tooltips are already on ($ADV_BEFORE); the F3+H flip leg needs them off first"
ctl key f3 down >/dev/null
ctl wait 5 >/dev/null
ctl key h tap >/dev/null
ctl wait 5 >/dev/null
ctl key f3 up >/dev/null
ctl wait 8 >/dev/null
ADV_AFTER=$(ctl status | jq -r '.debug.advanced_tooltips')
echo "  advanced_tooltips after F3+H (parsed status): $ADV_AFTER"
[ "$ADV_AFTER" = true ] || fail "the F3+H chord did not turn advanced tooltips on (parsed $ADV_AFTER)"
ctl open-inventory >/dev/null
ctl wait 12 >/dev/null
SCREEN_N=$(ctl screen)
jq -e --argjson s "$UNIT_SLOT" '.slots[]? | select(.slot == $s and .item == "pocketstorage:psu_1")' <<<"$SCREEN_N" >/dev/null \
    || fail "the UUID hover fixture's slot $UNIT_SLOT is not the unit (parsed): $(jq -c '.slots[0:12]' <<<"$SCREEN_N")"
jq -e --argjson s "$DIAMOND_SLOT" '.slots[]? | select(.slot == $s and .item == "minecraft:diamond")' <<<"$SCREEN_N" >/dev/null \
    || fail "the UUID hover fixture's slot $DIAMOND_SLOT is not a plain diamond (parsed): $(jq -c '.slots[0:12]' <<<"$SCREEN_N")"
UI_N=$(ctl ui)
slot_centre_n() {
    jq -r --arg id "$1" '.widgets[]? | select(.id == $id) | (.bounds | if type == "array" then "\((.[0] + .[2] / 2) | floor) \(((.[1] + .[3] / 2) | floor))" else "\((.x + .w / 2) | floor) \(((.y + .h / 2) | floor))" end)' <<<"$UI_N"
}
UNIT_PT_N=$(slot_centre_n "slot-$UNIT_SLOT")
DIAMOND_PT_N=$(slot_centre_n "slot-$DIAMOND_SLOT")
echo "  hover points (parsed ui bounds): unit slot-$UNIT_SLOT at $UNIT_PT_N, diamond slot-$DIAMOND_SLOT at $DIAMOND_PT_N"
[ -n "$UNIT_PT_N" ] && [ -n "$DIAMOND_PT_N" ] || fail "no parsed ui bounds for the UUID hover slots"
ctl key shift down >/dev/null
ctl wait 4 >/dev/null
hover_at "$UNIT_PT_N"
ctl screenshot "$SHOT_DIR/tooltip-uuid.png" >/dev/null 2>&1 || fail "the advanced unit hover screenshot did not run"
echo "  advanced unit hover screenshot: $SHOT_DIR/tooltip-uuid.png"
hover_at "$DIAMOND_PT_N"
ctl screenshot "$SHOT_DIR/tooltip-uuid-diamond.png" >/dev/null 2>&1 || fail "the advanced diamond hover screenshot did not run"
echo "  advanced diamond hover screenshot: $SHOT_DIR/tooltip-uuid-diamond.png"
ctl key shift up >/dev/null
ctl wait 4 >/dev/null
ctl close >/dev/null
ctl wait 8 >/dev/null
BOX_UUID_UNIT=$(tooltip_box_px "$SHOT_DIR/tooltip-uuid.png")
BOX_UUID_DIAMOND=$(tooltip_box_px "$SHOT_DIR/tooltip-uuid-diamond.png")
echo "  tooltip-box dark pixels: unit(advanced)=$BOX_UUID_UNIT diamond(advanced)=$BOX_UUID_DIAMOND noshift-off=$BOX_NOSHIFT"
[ "$BOX_UUID_UNIT" -gt "$BOX_UUID_DIAMOND" ] \
    || fail "the advanced unit tooltip box ($BOX_UUID_UNIT dark px) is not larger than the plain diamond's ($BOX_UUID_DIAMOND dark px) — the ID line was not drawn"
[ "$BOX_UUID_UNIT" -gt "$BOX_NOSHIFT" ] \
    || fail "the advanced unit tooltip box ($BOX_UUID_UNIT dark px) is not larger than its own advanced-off prompt box ($BOX_NOSHIFT dark px) — the ID line was not drawn"
# Back off, parsed, so later phases run in the state M left them in.
ctl key f3 down >/dev/null
ctl wait 5 >/dev/null
ctl key h tap >/dev/null
ctl wait 5 >/dev/null
ctl key f3 up >/dev/null
ctl wait 8 >/dev/null
ADV_RESTORED=$(ctl status | jq -r '.debug.advanced_tooltips')
echo "  advanced_tooltips restored (parsed status): $ADV_RESTORED"
[ "$ADV_RESTORED" = false ] || fail "advanced tooltips did not turn back off (parsed $ADV_RESTORED)"
echo "uuid PASS: the unit's uuid parsed exact from ctl inventory ($UUID1, prefix $PREFIX), distinct per unit, preserved across ticks and a drop/pickup, and the advanced-on unit hover draws a strictly larger tooltip box than the plain diamond and than its own advanced-off box; the ID text itself is read from the PNGs after the run"

echo "== O: /psu open <uuid> opens the carried unit it names, and refuses an unknown uuid =="
# Two fresh units with distinct parsed UUIDs and distinct exact contents:
# the first (hotbar 0, held) holds 10 diamonds, the second (hotbar 1) 7
# cobblestone. Opening the second by UUID while holding the first must show
# the second unit's menu and leave the first untouched (parsed both ends).
ctl command "gamemode creative @s" >/dev/null
ctl wait 6 >/dev/null
ctl command "clear @s $UNIT" >/dev/null
ctl wait 6 >/dev/null
ctl command "item replace entity @s hotbar.0 with $UNIT 1" >/dev/null
ctl command "item replace entity @s hotbar.1 with $UNIT 1" >/dev/null
ctl wait 20 >/dev/null
hotbar_uuid() { # hotbar_uuid SLOT -> the slot's unit uuid, parsed from its components
    ctl inventory | jq -r --argjson s "$1" \
        '[.hotbar[] | select(.slot == $s) | .components // ""] | first' \
        | grep -oE '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' | head -1
}
BYUUID_A=$(hotbar_uuid 0)
BYUUID_B=$(hotbar_uuid 1)
echo "  first unit uuid (parsed): $BYUUID_A"
echo "  second unit uuid (parsed): $BYUUID_B"
case "$BYUUID_A" in
    ????????-????-????-????-????????????) ;;
    *) fail "the first arranged unit's uuid is '$BYUUID_A', not a canonical UUID string" ;;
esac
case "$BYUUID_B" in
    ????????-????-????-????-????????????) ;;
    *) fail "the second arranged unit's uuid is '$BYUUID_B', not a canonical UUID string" ;;
esac
[ "$BYUUID_A" != "$BYUUID_B" ] || fail "the two arranged units share the uuid $BYUUID_A"
TOTAL_A=10
TOTAL_B=7
ctl select 1 >/dev/null
ctl wait 4 >/dev/null
ctl command "give @s minecraft:diamond $TOTAL_A" >/dev/null
ctl wait 6 >/dev/null
say "psu put minecraft:diamond $TOTAL_A"
ctl wait 12 >/dev/null
read_unit
[ "${S0_ITEM:-}" = "minecraft:diamond" ] && [ "${S0_COUNT:-}" = "$TOTAL_A" ] \
    || fail "the first arranged unit holds ${S0_ITEM:-nothing} x${S0_COUNT:-0}, expected $TOTAL_A diamonds"
ctl select 2 >/dev/null
ctl wait 4 >/dev/null
ctl command "give @s minecraft:cobblestone $TOTAL_B" >/dev/null
ctl wait 6 >/dev/null
say "psu put minecraft:cobblestone $TOTAL_B"
ctl wait 12 >/dev/null
read_unit
[ "${S0_ITEM:-}" = "minecraft:cobblestone" ] && [ "${S0_COUNT:-}" = "$TOTAL_B" ] \
    || fail "the second arranged unit holds ${S0_ITEM:-nothing} x${S0_COUNT:-0}, expected $TOTAL_B cobblestone"
BYUUID_A2=$(hotbar_uuid 0)
BYUUID_B2=$(hotbar_uuid 1)
[ "$BYUUID_A2" = "$BYUUID_A" ] || fail "the first unit's uuid changed through puts: $BYUUID_A2, expected $BYUUID_A"
[ "$BYUUID_B2" = "$BYUUID_B" ] || fail "the second unit's uuid changed through puts: $BYUUID_B2, expected $BYUUID_B"
echo "  two carried units: $BYUUID_A (10 diamonds) and $BYUUID_B (7 cobblestone), distinct parsed"
ctl select 1 >/dev/null
ctl wait 4 >/dev/null
read_unit
[ "${S0_COUNT:-}" = "$TOTAL_A" ] || fail "the held first unit does not hold $TOTAL_A diamonds before the by-uuid open (${S0_COUNT:-nothing})"
EXPECT_B_TOTAL=$TOTAL_B
if [ "$BYUUID_SELFTEST" = 1 ]; then
    EXPECT_B_TOTAL=999
    echo "(byuuid-selftest: expecting the second unit to total $EXPECT_B_TOTAL items)"
fi
say "psu open $BYUUID_B"
ctl wait 12 >/dev/null
MENU_O=$(ctl screen)
echo "  by-uuid menu screen: $(jq -c '{screen, title: [.title[]?.text], rows: [.slots[]? | select(.slot >= 300 and ((.item // "") != "")) | {slot, item, count}]}' <<<"$MENU_O")"
jq -e '.screen == "container"' <<<"$MENU_O" >/dev/null \
    || fail "/psu open $BYUUID_B did not open a container menu: $(jq -c '{screen, container}' <<<"$MENU_O")"
TITLE_O=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU_O")
[ "$TITLE_O" = "$UNIT: 1 of $SLOTS kinds, $EXPECT_B_TOTAL items" ] \
    || fail "the by-uuid menu title is '$TITLE_O', expected '$UNIT: 1 of $SLOTS kinds, $EXPECT_B_TOTAL items' (the second unit's exact totals, not the held unit's)"
if [ "$BYUUID_SELFTEST" = 1 ]; then
    fail "byuuid-selftest: the by-uuid menu title matched the flipped total $EXPECT_B_TOTAL, the flipped expectation fails as it must"
fi
MENU_O_COBBLE=$(jq -r '[.slots[]? | select(.slot >= 300 and .item == "minecraft:cobblestone") | .count] | first // 0' <<<"$MENU_O")
MENU_O_DIAMOND=$(jq -r '[.slots[]? | select(.slot >= 300 and .item == "minecraft:diamond") | .count] | first // 0' <<<"$MENU_O")
[ "$MENU_O_COBBLE" = "$TOTAL_B" ] || fail "the by-uuid menu shows $MENU_O_COBBLE cobblestone, expected $TOTAL_B (the second unit's slot)"
[ "$MENU_O_DIAMOND" = 0 ] || fail "the by-uuid menu shows the held first unit's $MENU_O_DIAMOND diamonds, expected none (the second unit has no diamond slot)"
SHOT_O=${PSU_BYUUID_PNG:-/tmp/opencode/pocketstorage-byuuid-menu.png}
ctl screenshot "$SHOT_O" >/dev/null 2>&1 || echo "  (the by-uuid menu screenshot did not run)"
echo "  by-uuid menu screenshot: $SHOT_O"
ctl close >/dev/null
ctl wait 8 >/dev/null
ctl select 1 >/dev/null
ctl wait 4 >/dev/null
read_unit
[ "${S0_ITEM:-}" = "minecraft:diamond" ] && [ "${S0_COUNT:-}" = "$TOTAL_A" ] && [ "$TOTAL" = "$TOTAL_A" ] \
    || fail "the first unit changed through the by-uuid open: ${S0_ITEM:-nothing} x${S0_COUNT:-0} ($TOTAL items), expected $TOTAL_A diamonds untouched"
echo "  the by-uuid menu is the second unit's (title and 7-cobblestone slot exact); the held first unit still holds its 10 diamonds parsed exact"
echo "== O refusal: an unknown UUID is refused parsed, with no menu =="
UNKNOWN_UUID="11111111-2222-4333-8444-555555555555"
[ "$UNKNOWN_UUID" != "$BYUUID_A" ] && [ "$UNKNOWN_UUID" != "$BYUUID_B" ] \
    || fail "the unknown-uuid fixture collides with a carried unit"
say "psu open $UNKNOWN_UUID"
ctl wait 12 >/dev/null
replies
REFUSAL=$(ctl messages 16 | jq -r '.chat[]' | grep -m1 -Fx "Unknown UUID" || true)
echo "  refusal (parsed): $REFUSAL"
[ -n "$REFUSAL" ] || fail "opening the unknown uuid $UNKNOWN_UUID drew no 'Unknown UUID' refusal: $(ctl messages 16 | jq -c .chat)"
SCREEN_U=$(ctl screen)
echo "  screen after the refusal: $(jq -c '{screen}' <<<"$SCREEN_U")"
jq -e '.screen != "container"' <<<"$SCREEN_U" >/dev/null \
    || fail "the unknown uuid opened a menu: $(jq -c '{screen, title: [.title[]?.text]}' <<<"$SCREEN_U")"
read_unit
[ "${S0_COUNT:-}" = "$TOTAL_A" ] || fail "the refusal changed the first unit (${S0_COUNT:-nothing} diamonds), expected $TOTAL_A unchanged"
echo "byuuid PASS: /psu open <second uuid> opened the second unit's menu (parsed title '1 of 8 kinds, 7 items' and its 7-cobblestone slot exact while the held first unit's 10 diamonds stayed parsed untouched), and the unknown uuid was refused with the parsed 'Unknown UUID' line and no menu"

echo "== P: by-UUID menu clicks move the named unit only, and /psu list <uuid> reads it =="
# Give the second unit a second kind (5 dirt beside its 7 cobblestone) so a
# post-click readout is non-trivial: withdrawing its cobblestone stack (7)
# must leave exactly 1 kind / 5 dirt, and the held first unit's component
# must stay byte-identical throughout.
ctl select 2 >/dev/null
ctl wait 4 >/dev/null
ctl command "give @s minecraft:dirt 5" >/dev/null
ctl wait 6 >/dev/null
say "psu put minecraft:dirt 5"
ctl wait 12 >/dev/null
read_unit
B_BEFORE_TOTAL=$TOTAL
[ "${S0_ITEM:-}" = "minecraft:cobblestone" ] && [ "${S0_COUNT:-}" = "$TOTAL_B" ] \
    && [ "${S1_ITEM:-}" = "minecraft:dirt" ] && [ "${S1_COUNT:-}" = 5 ] \
    && [ "$TOTAL" = 12 ] && [ "$KINDS" = 2 ] \
    || fail "the second unit before the click holds ${S0_ITEM:-nothing} x${S0_COUNT:-0} (total $TOTAL), expected 7 cobblestone + 5 dirt = 12"
B_COMPONENT_BEFORE=$COMPONENT
echo "  second unit before the click (parsed): $B_COMPONENT_BEFORE"
ctl select 1 >/dev/null
ctl wait 4 >/dev/null
read_unit
[ "${S0_ITEM:-}" = "minecraft:diamond" ] && [ "${S0_COUNT:-}" = "$TOTAL_A" ] && [ "$TOTAL" = "$TOTAL_A" ] \
    || fail "the held first unit does not hold $TOTAL_A diamonds before the by-uuid click (${S0_ITEM:-nothing} x${S0_COUNT:-0})"
A_COMPONENT_BEFORE=$COMPONENT
echo "  first unit before the click, held (parsed): $A_COMPONENT_BEFORE"
LOOSE_COBBLE_BEFORE=$(ctl inventory | jq -r '.counts["minecraft:cobblestone"] // 0')
echo "  loose cobblestone before the click: $LOOSE_COBBLE_BEFORE"
say "psu open $BYUUID_B"
ctl wait 12 >/dev/null
MENU_P=$(ctl screen)
echo "  by-uuid clicks menu screen: $(jq -c '{screen, title: [.title[]?.text], rows: [.slots[]? | select(.slot >= 300 and ((.item // "") != "")) | {slot, item, count}]}' <<<"$MENU_P")"
jq -e '.screen == "container"' <<<"$MENU_P" >/dev/null \
    || fail "/psu open $BYUUID_B did not open a container menu for the click: $(jq -c '{screen, container}' <<<"$MENU_P")"
TITLE_P=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU_P")
[ "$TITLE_P" = "$UNIT: 2 of $SLOTS kinds, 12 items" ] \
    || fail "the by-uuid clicks menu title is '$TITLE_P', expected '$UNIT: 2 of $SLOTS kinds, 12 items' (the second unit's exact totals)"
MENU_P_COBBLE=$(jq -r '[.slots[]? | select(.slot >= 300 and .item == "minecraft:cobblestone") | .count] | first // 0' <<<"$MENU_P")
MENU_P_DIRT=$(jq -r '[.slots[]? | select(.slot >= 300 and .item == "minecraft:dirt") | .count] | first // 0' <<<"$MENU_P")
[ "$MENU_P_COBBLE" = 7 ] && [ "$MENU_P_DIRT" = 5 ] \
    || fail "the by-uuid clicks menu shows cobblestone $MENU_P_COBBLE / dirt $MENU_P_DIRT, expected 7 / 5"
CSLOT=$(jq -r '[.slots[]? | select(.slot >= 300 and .item == "minecraft:cobblestone") | .slot] | first // empty' <<<"$MENU_P")
[ -n "$CSLOT" ] || fail "no cobblestone slot in the by-uuid menu: $(jq -c '[.slots[]? | select(.slot >= 300)]' <<<"$MENU_P")"
SHOT_P=${PSU_BYUUIDCLICKS_PNG:-/tmp/opencode/pocketstorage-byuuidclicks-menu.png}
ctl screenshot "$SHOT_P" >/dev/null 2>&1 || echo "  (the by-uuid clicks menu screenshot did not run)"
echo "  by-uuid clicks menu screenshot: $SHOT_P"
echo "== P withdraw: click the second unit's cobblestone slot =="
ctl click-slot "$CSLOT" >/dev/null
ctl wait 8 >/dev/null
MENU_P2=$(ctl screen)
echo "  after the by-uuid withdraw click: $(jq -c '{rows: [.slots[]? | select(.slot >= 300 and ((.item // "") != "")) | {slot, item, count}], carried: (.carried // .cursor // null)}' <<<"$MENU_P2")"
ctl close >/dev/null
ctl wait 8 >/dev/null
LOOSE_COBBLE_AFTER=$(ctl inventory | jq -r '.counts["minecraft:cobblestone"] // 0')
[ "$LOOSE_COBBLE_AFTER" = $((LOOSE_COBBLE_BEFORE + 7)) ] \
    || fail "loose cobblestone is $LOOSE_COBBLE_AFTER after the click and close, expected $((LOOSE_COBBLE_BEFORE + 7)) (the withdrawn stack on the cursor, back in the inventory)"
ctl select 2 >/dev/null
ctl wait 4 >/dev/null
read_unit
if [ "$BYUUIDCLICKS_SELFTEST" = 1 ]; then
    echo "(byuuidclicks-selftest: asserting the second unit still totals 999 after the click)"
    [ "$TOTAL" = 999 ] || fail "byuuidclicks-selftest: the second unit totals $TOTAL after the click, the flipped expectation fails as it must"
fi
[ "$TOTAL" = 5 ] && [ "$KINDS" = 1 ] \
    && [ "${S0_ITEM:-}" = "minecraft:dirt" ] && [ "${S0_COUNT:-}" = 5 ] \
    || fail "the second unit after the click holds ${S0_ITEM:-nothing} x${S0_COUNT:-0} ($TOTAL items), expected exactly its 5 dirt (12 - the withdrawn 7 cobblestone)"
case "$COMPONENT" in
    *cobblestone*) fail "the second unit's component still names cobblestone after the withdraw: $COMPONENT" ;;
esac
[ "$B_BEFORE_TOTAL" = 12 ] || fail "internal: the second unit's pre-click total was $B_BEFORE_TOTAL, expected 12"
echo "  the second unit's parsed component dropped by exactly the withdrawn 7-cobblestone stack: $B_COMPONENT_BEFORE -> $COMPONENT"
ctl select 1 >/dev/null
ctl wait 4 >/dev/null
read_unit
[ "$COMPONENT" = "$A_COMPONENT_BEFORE" ] \
    || fail "the held first unit's component changed through the by-uuid click: before $A_COMPONENT_BEFORE, after $COMPONENT (expected byte-identical untouched)"
echo "  the held first unit's parsed component is byte-identical untouched: $COMPONENT"
echo "== P list: /psu list <second uuid> answers its exact post-click totals =="
say "psu list $BYUUID_B"
ctl wait 12 >/dev/null
replies
LIST_LINE_P=$(ctl messages 16 | jq -r '.chat[]' | grep -Fx "$UNIT: 1 of $SLOTS kinds, 5 items, $CAPACITY each at most" || true)
echo "  list line (parsed): $LIST_LINE_P"
[ -n "$LIST_LINE_P" ] || fail "/psu list $BYUUID_B did not answer the second unit's exact post-click totals (1 kind, 5 items): $(ctl messages 16 | jq -c .chat)"
LIST_SLOT_P=$(ctl messages 16 | jq -r '.chat[]' | grep -Fx -- "- slot 1: minecraft:dirt x5" || true)
echo "  list slot line (parsed): $LIST_SLOT_P"
[ -n "$LIST_SLOT_P" ] || fail "/psu list $BYUUID_B did not name the second unit's remaining slot (dirt x5 at slot 1): $(ctl messages 16 | jq -c .chat)"
read_unit
[ "$COMPONENT" = "$A_COMPONENT_BEFORE" ] \
    || fail "the /psu list changed the held first unit: $COMPONENT, expected byte-identical $A_COMPONENT_BEFORE"
echo "== P list refusal: an unknown UUID is refused parsed for list, with no menu and no change =="
UNKNOWN_UUID_P="11111111-2222-4333-8444-555555555555"
[ "$UNKNOWN_UUID_P" != "$BYUUID_A" ] && [ "$UNKNOWN_UUID_P" != "$BYUUID_B" ] \
    || fail "the unknown-uuid list fixture collides with a carried unit"
say "psu list $UNKNOWN_UUID_P"
ctl wait 12 >/dev/null
replies
REFUSAL_P=$(ctl messages 16 | jq -r '.chat[]' | grep -m1 -Fx "Unknown UUID" || true)
echo "  list refusal (parsed): $REFUSAL_P"
[ -n "$REFUSAL_P" ] || fail "listing the unknown uuid $UNKNOWN_UUID_P drew no 'Unknown UUID' refusal: $(ctl messages 16 | jq -c .chat)"
SCREEN_P=$(ctl screen)
echo "  screen after the list refusal: $(jq -c '{screen}' <<<"$SCREEN_P")"
jq -e '.screen != "container"' <<<"$SCREEN_P" >/dev/null \
    || fail "the unknown-uuid list opened a menu: $(jq -c '{screen, title: [.title[]?.text]}' <<<"$SCREEN_P")"
read_unit
[ "$COMPONENT" = "$A_COMPONENT_BEFORE" ] \
    || fail "the unknown-uuid list changed the held first unit: $COMPONENT, expected byte-identical $A_COMPONENT_BEFORE"
ctl select 2 >/dev/null
ctl wait 4 >/dev/null
read_unit
[ "$TOTAL" = 5 ] && [ "${S0_COUNT:-}" = 5 ] \
    || fail "the unknown-uuid list changed the second unit (${S0_ITEM:-nothing} x${S0_COUNT:-0}, $TOTAL items), expected 5 dirt unchanged"
ctl select 1 >/dev/null
ctl wait 4 >/dev/null
read_unit
[ "${S0_ITEM:-}" = "minecraft:diamond" ] && [ "${S0_COUNT:-}" = "$TOTAL_A" ] \
    || fail "the first unit changed through phase P: ${S0_ITEM:-nothing} x${S0_COUNT:-0}, expected $TOTAL_A diamonds"
echo "byuuidclicks PASS: clicking the by-uuid menu's cobblestone slot withdrew exactly that stack from the second unit (parsed 12 -> 5, cobblestone gone, loose cobblestone +7) while the held first unit's parsed component stayed byte-identical at 10 diamonds; /psu list <second uuid> answered its exact post-click totals (1 kind, 5 items, dirt x5 at slot 1) and an unknown uuid was refused parsed for list with no menu and no state change"

echo "== Q: a click move re-titles the still-open menu in place, carried stack on the cursor =="
# Restore B to 12 first (its 7 loose cobblestone back in beside the 5 dirt P
# left), then holding A open B by UUID and withdraw the cobblestone stack
# WITHOUT closing: the parsed title must already read the post-move totals
# (1 kind, 5 items), the stack on the cursor, A's component byte-identical.
# Clicking it back must re-title to 2 kinds, 12 items, still open.
ctl select 2 >/dev/null
ctl wait 4 >/dev/null
say "psu put minecraft:cobblestone 7"
ctl wait 12 >/dev/null
read_unit
[ "${S0_ITEM:-}" = "minecraft:cobblestone" ] && [ "${S0_COUNT:-}" = 7 ] \
    && [ "${S1_ITEM:-}" = "minecraft:dirt" ] && [ "${S1_COUNT:-}" = 5 ] \
    && [ "$TOTAL" = 12 ] && [ "$KINDS" = 2 ] \
    || fail "the second unit before the title-refresh click holds ${S0_ITEM:-nothing} x${S0_COUNT:-0} (total $TOTAL), expected 7 cobblestone + 5 dirt = 12"
B_COMPONENT_Q0=$COMPONENT
echo "  second unit restored before the click (parsed): $B_COMPONENT_Q0"
ctl select 1 >/dev/null
ctl wait 4 >/dev/null
read_unit
A_COMPONENT_Q0=$COMPONENT
[ "$A_COMPONENT_Q0" = "$A_COMPONENT_BEFORE" ] \
    || fail "the first unit changed before phase Q: $A_COMPONENT_Q0, expected byte-identical $A_COMPONENT_BEFORE"
LOOSE_COBBLE_Q0=$(ctl inventory | jq -r '.counts["minecraft:cobblestone"] // 0')
echo "  loose cobblestone before the click: $LOOSE_COBBLE_Q0"
say "psu open $BYUUID_B"
ctl wait 12 >/dev/null
MENU_Q=$(ctl screen)
echo "  title-refresh menu screen: $(jq -c '{screen, title: [.title[]?.text], rows: [.slots[]? | select(.slot >= 300 and ((.item // "") != "")) | {slot, item, count}]}' <<<"$MENU_Q")"
jq -e '.screen == "container"' <<<"$MENU_Q" >/dev/null \
    || fail "/psu open $BYUUID_B did not open a container menu for the title-refresh click: $(jq -c '{screen, container}' <<<"$MENU_Q")"
TITLE_Q=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU_Q")
[ "$TITLE_Q" = "$UNIT: 2 of $SLOTS kinds, 12 items" ] \
    || fail "the title-refresh menu title is '$TITLE_Q', expected '$UNIT: 2 of $SLOTS kinds, 12 items' before the click"
CSLOT_Q=$(jq -r '[.slots[]? | select(.slot >= 300 and .item == "minecraft:cobblestone") | .slot] | first // empty' <<<"$MENU_Q")
[ -n "$CSLOT_Q" ] || fail "no cobblestone slot in the title-refresh menu: $(jq -c '[.slots[]? | select(.slot >= 300)]' <<<"$MENU_Q")"
EXPECT_Q_TOTAL=5
if [ "$TITLEREFRESH_SELFTEST" = 1 ]; then
    EXPECT_Q_TOTAL=999
    echo "(titlerefresh-selftest: expecting the still-open title to total $EXPECT_Q_TOTAL items after the withdraw)"
fi
echo "== Q withdraw: click the cobblestone slot, then read the title WITHOUT closing =="
ctl click-slot "$CSLOT_Q" >/dev/null
ctl wait 12 >/dev/null
MENU_Q2=$(ctl screen)
echo "  still-open menu after the withdraw click: $(jq -c '{screen, title: [.title[]?.text], rows: [.slots[]? | select(.slot >= 300 and ((.item // "") != "")) | {slot, item, count}], carried: (.carried // .cursor // null)}' <<<"$MENU_Q2")"
jq -e '.screen == "container"' <<<"$MENU_Q2" >/dev/null \
    || fail "the menu is no longer open after the withdraw click (no in-place title refresh): $(jq -c '{screen}' <<<"$MENU_Q2")"
TITLE_Q2=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU_Q2")
[ "$TITLE_Q2" = "$UNIT: 1 of $SLOTS kinds, $EXPECT_Q_TOTAL items" ] \
    || fail "the still-open menu title after the withdraw click is '$TITLE_Q2', expected '$UNIT: 1 of $SLOTS kinds, $EXPECT_Q_TOTAL items' without closing/reopening"
if [ "$TITLEREFRESH_SELFTEST" = 1 ]; then
    fail "titlerefresh-selftest: the still-open title matched the flipped total $EXPECT_Q_TOTAL, the flipped expectation fails as it must"
fi
MENU_Q2_COBBLE=$(jq -r '[.slots[]? | select(.slot >= 300 and .item == "minecraft:cobblestone") | .count] | first // 0' <<<"$MENU_Q2")
MENU_Q2_DIRT=$(jq -r '[.slots[]? | select(.slot >= 300 and .item == "minecraft:dirt") | .count] | first // 0' <<<"$MENU_Q2")
[ "$MENU_Q2_COBBLE" = 0 ] && [ "$MENU_Q2_DIRT" = 5 ] \
    || fail "the still-open menu shows cobblestone $MENU_Q2_COBBLE / dirt $MENU_Q2_DIRT after the withdraw, expected 0 / 5"
CARRIED_Q2=$(jq -c '.carried // .cursor // null' <<<"$MENU_Q2")
CARRIED_Q2_ITEM=$(jq -r '(.carried // .cursor // {}).item // ""' <<<"$MENU_Q2")
CARRIED_Q2_COUNT=$(jq -r '(.carried // .cursor // {}).count // 0' <<<"$MENU_Q2")
echo "  carried after the withdraw click (parsed): $CARRIED_Q2"
[ "$CARRIED_Q2_ITEM" = "minecraft:cobblestone" ] && [ "$CARRIED_Q2_COUNT" = 7 ] \
    || fail "the withdrawn stack is not on the cursor after the title refresh: carried $CARRIED_Q2, expected 7 cobblestone"
SHOT_Q=${PSU_TITLEREFRESH_PNG:-/tmp/opencode/pocketstorage-titlerefresh-menu.png}
ctl screenshot "$SHOT_Q" >/dev/null 2>&1 || echo "  (the title-refresh screenshot did not run)"
echo "  title-refresh menu screenshot (still open, post-withdraw): $SHOT_Q"
echo "== Q deposit: click the stack back in, the title must follow without closing =="
ESLOT_Q=$(jq -r '[.slots[]? | select(.slot >= 300) | .slot] | first // empty' <<<"$MENU_Q2")
[ -n "$ESLOT_Q" ] || fail "no first menu slot in the title-refresh menu: $(jq -c '[.slots[]? | select(.slot >= 300)]' <<<"$MENU_Q2")"
ctl click-slot "$ESLOT_Q" >/dev/null
ctl wait 12 >/dev/null
MENU_Q3=$(ctl screen)
echo "  still-open menu after the deposit click: $(jq -c '{screen, title: [.title[]?.text], rows: [.slots[]? | select(.slot >= 300 and ((.item // "") != "")) | {slot, item, count}], carried: (.carried // .cursor // null)}' <<<"$MENU_Q3")"
jq -e '.screen == "container"' <<<"$MENU_Q3" >/dev/null \
    || fail "the menu is no longer open after the deposit click (no in-place title refresh): $(jq -c '{screen}' <<<"$MENU_Q3")"
TITLE_Q3=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU_Q3")
[ "$TITLE_Q3" = "$UNIT: 2 of $SLOTS kinds, 12 items" ] \
    || fail "the still-open menu title after the deposit click is '$TITLE_Q3', expected '$UNIT: 2 of $SLOTS kinds, 12 items' without closing/reopening"
MENU_Q3_COBBLE=$(jq -r '[.slots[]? | select(.slot >= 300 and .item == "minecraft:cobblestone") | .count] | first // 0' <<<"$MENU_Q3")
MENU_Q3_DIRT=$(jq -r '[.slots[]? | select(.slot >= 300 and .item == "minecraft:dirt") | .count] | first // 0' <<<"$MENU_Q3")
[ "$MENU_Q3_COBBLE" = 7 ] && [ "$MENU_Q3_DIRT" = 5 ] \
    || fail "the still-open menu shows cobblestone $MENU_Q3_COBBLE / dirt $MENU_Q3_DIRT after the deposit, expected 7 / 5"
CARRIED_Q3_ITEM=$(jq -r '(.carried // .cursor // {}).item // ""' <<<"$MENU_Q3")
CARRIED_Q3_COUNT=$(jq -r '(.carried // .cursor // {}).count // 0' <<<"$MENU_Q3")
echo "  carried after the deposit click (parsed): $CARRIED_Q3_ITEM x$CARRIED_Q3_COUNT"
[ -z "$CARRIED_Q3_ITEM" ] && [ "$CARRIED_Q3_COUNT" = 0 ] \
    || fail "the cursor is not empty after the deposit click: $CARRIED_Q3_ITEM x$CARRIED_Q3_COUNT, expected empty"
SHOT_Q3=${PSU_TITLEREFRESH_DEPOSIT_PNG:-/tmp/opencode/pocketstorage-titlerefresh-deposit-menu.png}
ctl screenshot "$SHOT_Q3" >/dev/null 2>&1 || echo "  (the title-refresh deposit screenshot did not run)"
echo "  title-refresh deposit menu screenshot (still open, post-deposit): $SHOT_Q3"
ctl close >/dev/null
ctl wait 8 >/dev/null
ctl select 2 >/dev/null
ctl wait 4 >/dev/null
read_unit
[ "$TOTAL" = 12 ] && [ "$KINDS" = 2 ] \
    && [ "${S0_ITEM:-}" = "minecraft:cobblestone" ] && [ "${S0_COUNT:-}" = 7 ] \
    && [ "${S1_ITEM:-}" = "minecraft:dirt" ] && [ "${S1_COUNT:-}" = 5 ] \
    || fail "the second unit after the deposit-back holds ${S0_ITEM:-nothing} x${S0_COUNT:-0} ($TOTAL items), expected 7 cobblestone + 5 dirt (12) restored"
[ "$COMPONENT" = "$B_COMPONENT_Q0" ] \
    || fail "the second unit's component after the deposit-back is $COMPONENT, expected byte-identical $B_COMPONENT_Q0"
echo "  the second unit's parsed component is restored byte-identical: $COMPONENT"
LOOSE_COBBLE_Q1=$(ctl inventory | jq -r '.counts["minecraft:cobblestone"] // 0')
[ "$LOOSE_COBBLE_Q1" = "$LOOSE_COBBLE_Q0" ] \
    || fail "loose cobblestone is $LOOSE_COBBLE_Q1 after the deposit-back, expected $LOOSE_COBBLE_Q0 (the withdrawn 7 came back in)"
ctl select 1 >/dev/null
ctl wait 4 >/dev/null
read_unit
[ "$COMPONENT" = "$A_COMPONENT_Q0" ] \
    || fail "the held first unit's component changed through phase Q: $COMPONENT, expected byte-identical $A_COMPONENT_Q0"
echo "  the held first unit's parsed component is byte-identical untouched through phase Q: $COMPONENT"
echo "titlerefresh PASS: withdrawing B's cobblestone stack re-titled the still-open by-uuid menu parsed to '1 of 8 kinds, 5 items' with the 7-stack on the cursor and A byte-identical, and clicking it back re-titled it parsed to '2 of 8 kinds, 12 items' still open (B's component restored byte-identical, loose cobblestone exact at both ends)"

echo "== R: shift-clicking a unit slot gives its stack to the inventory =="
# B is back at 12 after Q. Holding A, open B by UUID and shift-click its
# cobblestone slot: B drops exactly that stack into the loose inventory,
# the still-open title follows, A byte-identical. An empty-slot shift-click
# then moves nothing, and B's remaining kind shift-clicks out the same way.
ctl select 1 >/dev/null
ctl wait 4 >/dev/null
read_unit
A_COMPONENT_R0=$COMPONENT
[ "$A_COMPONENT_R0" = "$A_COMPONENT_BEFORE" ] \
    || fail "the held first unit changed before phase R: $A_COMPONENT_R0, expected byte-identical $A_COMPONENT_BEFORE"
LOOSE_COBBLE_R0=$(ctl inventory | jq -r '.counts["minecraft:cobblestone"] // 0')
LOOSE_DIRT_R0=$(ctl inventory | jq -r '.counts["minecraft:dirt"] // 0')
echo "  loose cobblestone/dirt before the shift-clicks: $LOOSE_COBBLE_R0/$LOOSE_DIRT_R0"
say "psu open $BYUUID_B"
ctl wait 12 >/dev/null
MENU_R=$(ctl screen)
echo "  quick-move menu screen: $(jq -c '{screen, title: [.title[]?.text], rows: [.slots[]? | select(.slot >= 300 and ((.item // "") != "")) | {slot, item, count}]}' <<<"$MENU_R")"
jq -e '.screen == "container"' <<<"$MENU_R" >/dev/null \
    || fail "/psu open $BYUUID_B did not open a container menu for the shift-click: $(jq -c '{screen, container}' <<<"$MENU_R")"
TITLE_R=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU_R")
[ "$TITLE_R" = "$UNIT: 2 of $SLOTS kinds, 12 items" ] \
    || fail "the quick-move menu title is '$TITLE_R', expected '$UNIT: 2 of $SLOTS kinds, 12 items' before the shift-click"
CSLOT_R=$(jq -r '[.slots[]? | select(.slot >= 300 and .item == "minecraft:cobblestone") | .slot] | first // empty' <<<"$MENU_R")
[ -n "$CSLOT_R" ] || fail "no cobblestone slot in the quick-move menu: $(jq -c '[.slots[]? | select(.slot >= 300)]' <<<"$MENU_R")"
EXPECT_R_TOTAL=5
if [ "$QUICKMOVE_SELFTEST" = 1 ]; then
    EXPECT_R_TOTAL=999
    echo "(quickmove-selftest: expecting the still-open title to total $EXPECT_R_TOTAL items after the shift-click)"
fi
echo "== R quick-move: shift-click the cobblestone slot =="
ctl click-slot "$CSLOT_R" shift >/dev/null
ctl wait 12 >/dev/null
MENU_R2=$(ctl screen)
echo "  still-open menu after the shift-click: $(jq -c '{screen, title: [.title[]?.text], rows: [.slots[]? | select(.slot >= 300 and ((.item // "") != "")) | {slot, item, count}], carried: (.carried // .cursor // null)}' <<<"$MENU_R2")"
jq -e '.screen == "container"' <<<"$MENU_R2" >/dev/null \
    || fail "the menu is no longer open after the shift-click: $(jq -c '{screen}' <<<"$MENU_R2")"
TITLE_R2=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU_R2")
[ "$TITLE_R2" = "$UNIT: 1 of $SLOTS kinds, $EXPECT_R_TOTAL items" ] \
    || fail "the still-open menu title after the shift-click is '$TITLE_R2', expected '$UNIT: 1 of $SLOTS kinds, $EXPECT_R_TOTAL items' (the cobblestone stack given out)"
if [ "$QUICKMOVE_SELFTEST" = 1 ]; then
    fail "quickmove-selftest: the still-open title matched the flipped total $EXPECT_R_TOTAL, the flipped expectation fails as it must"
fi
MENU_R2_COBBLE=$(jq -r '[.slots[]? | select(.slot >= 300 and .item == "minecraft:cobblestone") | .count] | first // 0' <<<"$MENU_R2")
MENU_R2_DIRT=$(jq -r '[.slots[]? | select(.slot >= 300 and .item == "minecraft:dirt") | .count] | first // 0' <<<"$MENU_R2")
[ "$MENU_R2_COBBLE" = 0 ] && [ "$MENU_R2_DIRT" = 5 ] \
    || fail "the still-open menu shows cobblestone $MENU_R2_COBBLE / dirt $MENU_R2_DIRT after the shift-click, expected 0 / 5"
CARRIED_R2_ITEM=$(jq -r '(.carried // .cursor // {}).item // ""' <<<"$MENU_R2")
CARRIED_R2_COUNT=$(jq -r '(.carried // .cursor // {}).count // 0' <<<"$MENU_R2")
echo "  carried after the shift-click (parsed): $CARRIED_R2_ITEM x$CARRIED_R2_COUNT"
[ -z "$CARRIED_R2_ITEM" ] && [ "$CARRIED_R2_COUNT" = 0 ] \
    || fail "the cursor is not empty after the shift-click: $CARRIED_R2_ITEM x$CARRIED_R2_COUNT, expected empty (the stack went to the inventory, not the cursor)"
SHOT_R=${PSU_QUICKMOVE_PNG:-/tmp/opencode/pocketstorage-quickmove-menu.png}
ctl screenshot "$SHOT_R" >/dev/null 2>&1 || echo "  (the quick-move screenshot did not run)"
echo "  quick-move menu screenshot (still open, post-shift-click): $SHOT_R"
ctl close >/dev/null
ctl wait 8 >/dev/null
LOOSE_COBBLE_R1=$(ctl inventory | jq -r '.counts["minecraft:cobblestone"] // 0')
[ "$LOOSE_COBBLE_R1" = $((LOOSE_COBBLE_R0 + 7)) ] \
    || fail "loose cobblestone is $LOOSE_COBBLE_R1 after the shift-click and close, expected $((LOOSE_COBBLE_R0 + 7)) (the given-out stack, exact)"
ctl select 2 >/dev/null
ctl wait 4 >/dev/null
read_unit
[ "$TOTAL" = 5 ] && [ "$KINDS" = 1 ] \
    && [ "${S0_ITEM:-}" = "minecraft:dirt" ] && [ "${S0_COUNT:-}" = 5 ] \
    || fail "the second unit after the shift-click holds ${S0_ITEM:-nothing} x${S0_COUNT:-0} ($TOTAL items), expected exactly its 5 dirt (12 - the given-out 7 cobblestone)"
case "$COMPONENT" in
    *cobblestone*) fail "the second unit's component still names cobblestone after the shift-click: $COMPONENT" ;;
esac
echo "  the second unit's parsed component dropped exactly the given-out cobblestone stack: $COMPONENT"
ctl select 1 >/dev/null
ctl wait 4 >/dev/null
read_unit
[ "$COMPONENT" = "$A_COMPONENT_R0" ] \
    || fail "the held first unit's component changed through the shift-click: $COMPONENT, expected byte-identical $A_COMPONENT_R0"
echo "  the held first unit's parsed component is byte-identical untouched through the shift-click: $COMPONENT"
echo "== R control: an empty-slot shift-click moves nothing =="
say "psu open $BYUUID_B"
ctl wait 12 >/dev/null
MENU_R3=$(ctl screen)
TITLE_R3=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU_R3")
[ "$TITLE_R3" = "$UNIT: 1 of $SLOTS kinds, 5 items" ] \
    || fail "the quick-move control menu title is '$TITLE_R3', expected '$UNIT: 1 of $SLOTS kinds, 5 items' before the empty-slot shift-click"
ESLOT_R=$(jq -r '[.slots[]? | select(.slot >= 300) | .slot] | first // empty' <<<"$MENU_R3")
[ -n "$ESLOT_R" ] || fail "no first menu slot in the quick-move control menu: $(jq -c '[.slots[]? | select(.slot >= 300)]' <<<"$MENU_R3")"
ctl click-slot "$ESLOT_R" shift >/dev/null
ctl wait 12 >/dev/null
MENU_R4=$(ctl screen)
echo "  still-open menu after the empty-slot shift-click: $(jq -c '{screen, title: [.title[]?.text], rows: [.slots[]? | select(.slot >= 300 and ((.item // "") != "")) | {slot, item, count}], carried: (.carried // .cursor // null)}' <<<"$MENU_R4")"
TITLE_R4=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU_R4")
[ "$TITLE_R4" = "$UNIT: 1 of $SLOTS kinds, 5 items" ] \
    || fail "the still-open title after the empty-slot shift-click is '$TITLE_R4', expected '$UNIT: 1 of $SLOTS kinds, 5 items' unchanged"
ctl close >/dev/null
ctl wait 8 >/dev/null
ctl select 2 >/dev/null
ctl wait 4 >/dev/null
read_unit
[ "$TOTAL" = 5 ] && [ "${S0_ITEM:-}" = "minecraft:dirt" ] && [ "${S0_COUNT:-}" = 5 ] \
    || fail "the empty-slot shift-click changed the second unit (${S0_ITEM:-nothing} x${S0_COUNT:-0}, $TOTAL items), expected 5 dirt unchanged"
LOOSE_DIRT_R1=$(ctl inventory | jq -r '.counts["minecraft:dirt"] // 0')
[ "$LOOSE_DIRT_R1" = "$LOOSE_DIRT_R0" ] \
    || fail "loose dirt is $LOOSE_DIRT_R1 after the empty-slot shift-click, expected $LOOSE_DIRT_R0 unchanged"
echo "  the empty-slot shift-click moved nothing: title, unit and loose dirt exact unchanged"
echo "== R second kind: shift-click the dirt slot out the same way =="
ctl select 1 >/dev/null
ctl wait 4 >/dev/null
say "psu open $BYUUID_B"
ctl wait 12 >/dev/null
MENU_R5=$(ctl screen)
DSLOT_R=$(jq -r '[.slots[]? | select(.slot >= 300 and .item == "minecraft:dirt") | .slot] | first // empty' <<<"$MENU_R5")
[ -n "$DSLOT_R" ] || fail "no dirt slot in the quick-move second-kind menu: $(jq -c '[.slots[]? | select(.slot >= 300)]' <<<"$MENU_R5")"
ctl click-slot "$DSLOT_R" shift >/dev/null
ctl wait 12 >/dev/null
MENU_R6=$(ctl screen)
echo "  still-open menu after the dirt shift-click: $(jq -c '{screen, title: [.title[]?.text], rows: [.slots[]? | select(.slot >= 300 and ((.item // "") != "")) | {slot, item, count}], carried: (.carried // .cursor // null)}' <<<"$MENU_R6")"
TITLE_R6=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU_R6")
[ "$TITLE_R6" = "$UNIT: 0 of $SLOTS kinds, 0 items" ] \
    || fail "the still-open title after the dirt shift-click is '$TITLE_R6', expected '$UNIT: 0 of $SLOTS kinds, 0 items' (the last kind given out)"
ctl close >/dev/null
ctl wait 8 >/dev/null
ctl select 2 >/dev/null
ctl wait 4 >/dev/null
read_unit
[ "$TOTAL" = 0 ] && [ "$KINDS" = 0 ] \
    || fail "the second unit after the dirt shift-click holds $TOTAL items in $KINDS kinds, expected empty (0 items)"
case "$COMPONENT" in
    *contents*) fail "the emptied second unit still carries a contents component: $COMPONENT" ;;
esac
LOOSE_DIRT_R2=$(ctl inventory | jq -r '.counts["minecraft:dirt"] // 0')
[ "$LOOSE_DIRT_R2" = $((LOOSE_DIRT_R0 + 5)) ] \
    || fail "loose dirt is $LOOSE_DIRT_R2 after the dirt shift-click, expected $((LOOSE_DIRT_R0 + 5)) (the given-out 5, exact)"
ctl select 1 >/dev/null
ctl wait 4 >/dev/null
read_unit
[ "$COMPONENT" = "$A_COMPONENT_R0" ] \
    || fail "the held first unit's component changed through phase R: $COMPONENT, expected byte-identical $A_COMPONENT_R0"
echo "  the held first unit's parsed component is byte-identical untouched through phase R: $COMPONENT"
echo "quickmove PASS: shift-clicking B's cobblestone slot in its by-uuid menu gave exactly that stack to the inventory (parsed B 12 -> 5 dirt-only, loose cobblestone +7, still-open title '1 of 8 kinds, 5 items') while the held first unit stayed byte-identical; an empty-slot shift-click moved nothing (title/unit/loose exact) and the dirt stack shift-clicked out the same way (still-open title '0 of 8 kinds, 0 items', B empty, loose dirt +5)"

echo "== I: a locked chest refuses both transfers =="
# A container's vanilla lock (`BlockEntity.lock`, set here with `data merge block`) is the
# access rule its open path asks; the unit's transfers go through the sided capability,
# which bypasses it, so a locked chest must take nothing and give nothing. A fresh unit
# is used so both directions have room, and the main unit's 265 items are not touched.
LOCKED_X=$((X0 + 3))
ctl command "item replace entity @s hotbar.0 with $UNIT 1" >/dev/null
ctl wait 6 >/dev/null
ctl select 1 >/dev/null
ctl wait 4 >/dev/null
ctl command "give @s minecraft:diamond 4" >/dev/null
ctl wait 6 >/dev/null
say "psu put minecraft:diamond 4"
ctl wait 12 >/dev/null
read_unit
[ "${S0_COUNT:-}" = 4 ] || fail "the fresh unit took ${S0_COUNT:-none} diamonds, expected 4"
ctl command "execute in minecraft:the_end run setblock $LOCKED_X 101 0 minecraft:chest" >/dev/null
ctl wait 6 >/dev/null
LOCK_REPLY=$(ctl command "data merge block $LOCKED_X 101 0 {lock:{items:\"minecraft:barrier\"}}" 2>&1 || true)
echo "  lock: $LOCK_REPLY"
ctl wait 6 >/dev/null
ctl container "$LOCKED_X" 101 0 minecraft:diamond 6 >/dev/null
ctl wait 6 >/dev/null
[ "$(container_count "$LOCKED_X" 101 0 minecraft:diamond)" = 6 ] || fail "the locked chest did not take its 6 diamonds"
ctl command "execute in minecraft:the_end run tp @s $((LOCKED_X - 2)).5 101 0.5" >/dev/null
ctl wait 6 >/dev/null
ctl key shift down >/dev/null
ctl wait 4 >/dev/null
ctl interact "$LOCKED_X" 101 0 west >/dev/null 2>&1 || true
ctl wait 8 >/dev/null
ctl key shift up >/dev/null
ctl wait 6 >/dev/null
LOCKED_DEPOSIT=$(container_count "$LOCKED_X" 101 0 minecraft:diamond)
[ "$LOCKED_DEPOSIT" = 6 ] || fail "the unit deposited into a locked chest ($LOCKED_DEPOSIT diamonds, expected 6)"
ctl key shift down >/dev/null
ctl wait 4 >/dev/null
ctl mouse left click >/dev/null 2>&1 || true
ctl wait 8 >/dev/null
ctl key shift up >/dev/null
ctl wait 6 >/dev/null
LOCKED_WITHDRAW=$(container_count "$LOCKED_X" 101 0 minecraft:diamond)
[ "$LOCKED_WITHDRAW" = 6 ] || fail "the unit withdrew from a locked chest ($LOCKED_WITHDRAW diamonds, expected 6)"
read_unit
[ "${S0_COUNT:-}" = 4 ] || fail "the unit's diamonds changed through a locked chest (${S0_COUNT:-none}, expected 4)"
echo "  the locked chest still holds 6 diamonds; the unit still holds 4 (deposit and withdraw both refused)"

echo "== J: the carried recipes craft, and the three upgrades keep the contents =="
# The tier-1 recipe and the three `pocketstorage:upgrade` recipes, crafted the way
# they declare in a real crafting table, with the ingredient consumption and the
# contents-riding assert. A tier-2 unit in the tier-2 pattern must make nothing.
# `NEGATIVE=1` flips the contents assertion, so this leg must exit 1 (a second,
# family-specific counterfactual beside SELFTEST's phase-F flip).
ctl command "gamemode survival @s" >/dev/null
ctl wait 6 >/dev/null
ctl command "execute in minecraft:the_end run setblock $((X0 + 4)) 101 0 minecraft:crafting_table" >/dev/null
ctl wait 6 >/dev/null
python3 "$PORT/tools/craft_upgrade.py" "$SOCK" "$CTL" $((X0 + 4)) 101 0 || fail "the recipe/upgrade check failed"
echo "recipes PASS"

echo "PASS: the unit registers and holds nothing, reports 8 kinds of 255, fills one slot to exactly 255 and refuses the other 45, takes a second kind in the next slot, deposits all but one of each kind into a chest (254 + 9), withdraws exactly the kinds it holds (the chest's dirt stays), a plain diamond deposits nothing, a locked chest refuses both transfers, both the drop/pickup and the relaunch keep 255 diamonds and 10 cobblestone, the unit's menu opens by command and by plain use with its exact title and kinds, one stack withdraws (255 to 191) and deposits back (191 to 255) through menu clicks with the inventory exact at both ends, the carried tier-1 recipe crafts in a table, and the jar's gold/diamond/nether-star upgrades make tiers 2, 3 and 4 each keeping the unit's 30 diamonds while a tier-4 unit in the tier-2 pattern makes nothing, and pickup absorption takes a dropped 64 into a 250/255 diamond slot as 255 with the ground entity gone and 59 voided while a kind the unit does not hold is never absorbed, and the tooltip draws tier 1's exact capacity line with both sneak-click hints over the unit slot under Shift (neither over a plain diamond, only the press-Shift prompt without it), and each unit carries its own uuid minted on first inventory tick, distinct per unit and preserved across ticks, drop/pickup and the upgrades, shown as ID: <first 8> under advanced tooltips over the unit and never over a plain diamond, and /psu open <uuid> opens the carried unit it names (the second unit's exact title and slot while the held first unit is untouched) while an unknown uuid is refused with no menu, and a click in that by-uuid menu moves the named second unit only (its cobblestone stack out, the held first unit byte-identical) with /psu list <uuid> answering its exact post-click totals and refusing an unknown uuid, and a click that moves items re-titles the still-open by-uuid menu in place (withdraw to 1 kind, 5 items and deposit back to 2 kinds, 12 items, both read parsed without closing, the withdrawn stack staying on the cursor and the held first unit byte-identical, and shift-clicking a unit slot gives its stack to the inventory (cobblestone out with the still-open title following, an empty-slot shift-click moving nothing, and the last kind out to an empty unit, the held first unit byte-identical throughout)"
