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
#  S  quick-move in (shift-click): B filled to 250/255 cobblestone, then a
#     64-stack shift-clicked from a player slot deposits exactly 5 and
#     leaves 59 in that slot (never voided), title follows, A identical;
#     against the full slot the same shift-click moves nothing.
#  T  quick-move in to the first empty slot: a fresh dirt-only unit, then a
#     64-cobblestone stack shift-clicked from a player slot lands whole in
#     its first (empty) slot, the clicked slot empties, title follows.
#
#  U  the world unit registry + `/psu recover <uuid>`: a fresh unit records
#     its uuid -> dropped location in the save's registry file on drop
#     (parsed from the file itself), and `/psu recover <uuid>` gives the
#     dropped stack back byte-identical with the ground entity gone; a
#     carried unit and an unknown uuid are refused parsed ("Unknown
#     UUID"), with no duplication and no state change.
#
#  W  tier-4 menu paging: a tier-4 unit filled with 55 real `/psu put` kinds
#     pages its six-row menu: page 1 shows slots 0..53, `/psu page 2` re-opens
#     it in place on page 2 (title suffix, slots 54..63), a click on page 2's
#     first cell withdraws slot 54's stack while slot 0 is untouched, a
#     padding cell moves nothing, the page survives the click's refresh
#     (turning back to page 1 shows it), and `/psu page 3` is refused parsed.
#
#  X  drag clicks (mode 5): with a 64-cobblestone cursor over the unit's menu,
#     `ctl drag-at` across a matching cell at 250/255 and an empty cell
#     deposits vanilla's even share into each (the matching one only its 5
#     room), the parsed component reads 255 there and a new 32-entry in the
#     empty slot, the cursor drops by exactly the deposited total (27 left),
#     untouched cells keep their counts, the still-open title follows, and a
#     single-point drag round trip proves the computed cell points first.
#
#  X2 drag clicks crossing the player's own menu cells: the same 64-cobblestone
#     cursor dragged over one unit cell at 250/255 and one empty player
#     inventory cell: the unit takes its 5 room, the player cell its 32 even
#     share through its real menu slot, the cursor drops by both (64 -> 27),
#     the unit's parsed component reads 255 and the player cell parsed 32.
#
#  X3 right drags (DragKind::Single): the same 64-cobblestone cursor dragged
#     with the right button over a matching cell at 250/255 and an empty
#     cell: one item lands in each (250 -> 251, the empty cell 1), the cursor
#     drops by exactly those 2 (64 -> 62), untouched cells keep their counts
#     and the still-open title follows; then a right drag over one unit cell
#     and one empty player cell serves both the same way (unit +1, player
#     cell +1 through its real menu slot, cursor 62 -> 60).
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
# QUICKMOVEIN_SELFTEST=1 flips S's still-open post-quick-move-in title total (FAIL too).
# QUICKMOVEINEMPTY_SELFTEST=1 flips T's still-open first-empty title total (FAIL too).
# RECOVER_SELFTEST=1 flips U's recovered-unit total (FAIL too).
# REGMETA_SELFTEST=1 flips V's expected first-access player name (FAIL too).
# REGFILTER_SELFTEST=1 flips V2's expected filter-match player name (FAIL too).
# PAGE_SELFTEST=1 flips W's post-click slot-54 count (FAIL too), so the paging
# family has its own counterfactual beside SELFTEST=1 (F). DRAG_SELFTEST=1 (or
# SELFTEST=drag) flips X's post-drag empty-slot count (FAIL too), so the drag
# family has its own counterfactual. DRAGPLAYER_SELFTEST=1 (or
# SELFTEST=dragplayer) flips X2's player-cell count (FAIL too).
# DRAGSINGLE_SELFTEST=1 (or SELFTEST=dragsingle) flips X3's deposited total
# (FAIL too), so the right drag has its own counterfactual.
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
QUICKMOVEIN_SELFTEST=${QUICKMOVEIN_SELFTEST:-0}
QUICKMOVEINEMPTY_SELFTEST=${QUICKMOVEINEMPTY_SELFTEST:-0}
RECOVER_SELFTEST=${RECOVER_SELFTEST:-0}
REGMETA_SELFTEST=${REGMETA_SELFTEST:-0}
REGFILTER_SELFTEST=${REGFILTER_SELFTEST:-0}
PAGE_SELFTEST=${PAGE_SELFTEST:-0}
DRAG_SELFTEST=${DRAG_SELFTEST:-0}
DRAGPLAYER_SELFTEST=${DRAGPLAYER_SELFTEST:-0}
DRAGSINGLE_SELFTEST=${DRAGSINGLE_SELFTEST:-0}
# The hosted inverted leg passes SELFTEST=<family>: `drag`, `dragplayer` and
# `dragsingle` are this port's.
if [ "$SELFTEST" = drag ]; then DRAG_SELFTEST=1; fi
if [ "$SELFTEST" = dragplayer ]; then DRAGPLAYER_SELFTEST=1; fi
if [ "$SELFTEST" = dragsingle ]; then DRAGSINGLE_SELFTEST=1; fi
KEEP=${KEEP:-0}

CLONE=${CLONE:-$(cd "$(dirname "$0")/../../.." && pwd)}
PORT=${PORT:-$(cd "$(dirname "$0")/.." && pwd)}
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

# The count in unit slot N of the last read_unit (0 when the slot is absent:
# the component lists only filled slots, so a withdrawn slot has no entry).
unit_slot_count() {
    local want=$1 i var
    for i in $(seq 0 $((KINDS - 1))); do
        var="S${i}_SLOT"
        [ "${!var}" = "$want" ] || continue
        var="S${i}_COUNT"
        printf '%s' "${!var}"
        return 0
    done
    printf '0'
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

echo "== V0: an empty world registry answers [ ] =="
# No unit has been minted in this fresh world yet, so the registry
# listing answers upstream's empty-registry "[ ]" exactly.
say "psu registry"
ctl wait 12 >/dev/null
replies
EMPTY_REG=$(ctl messages 16 | jq -r '.chat[]' | grep -Fx "[ ]" || true)
echo "  empty registry reply (parsed): $EMPTY_REG"
[ -n "$EMPTY_REG" ] || fail "an empty registry did not answer '[ ]': $(ctl messages 16 | jq -c .chat)"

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
    echo "(selftest, must fail)"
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
SHOT=${PSU_MENU_PNG:-${SHOT_DIR:-/tmp/opencode}/pocketstorage-menu.png}
mkdir -p "$(dirname "$SHOT")"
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
TOOLTIP_SHOTS=${PSU_TOOLTIP_PNG_DIR:-${SHOT_DIR:-/tmp/opencode}/pocketstorage-tooltip}
mkdir -p "$TOOLTIP_SHOTS"
hover_at() { # hover_at "X Y"
    ctl scroll-at $1 0 >/dev/null
    ctl wait 14 >/dev/null
}
echo "== M hover 1: unit slot, no Shift (expect only the press-Shift prompt) =="
hover_at "$UNIT_PT"
ctl screenshot "$TOOLTIP_SHOTS/tooltip-noshift.png" >/dev/null 2>&1 || fail "the no-shift hover screenshot did not run"
echo "  no-shift unit hover screenshot: $TOOLTIP_SHOTS/tooltip-noshift.png"
echo "== M hover 2: unit slot, Shift held (expect capacity line + both hints) =="
ctl key shift down >/dev/null
ctl wait 4 >/dev/null
hover_at "$UNIT_PT"
ctl screenshot "$TOOLTIP_SHOTS/tooltip-unit.png" >/dev/null 2>&1 || fail "the unit hover screenshot did not run"
echo "  shift-held unit hover screenshot: $TOOLTIP_SHOTS/tooltip-unit.png"
echo "== M hover 3: plain diamond slot, Shift still held (expect neither line) =="
hover_at "$DIAMOND_PT"
ctl screenshot "$TOOLTIP_SHOTS/tooltip-diamond.png" >/dev/null 2>&1 || fail "the diamond hover screenshot did not run"
echo "  shift-held diamond hover screenshot: $TOOLTIP_SHOTS/tooltip-diamond.png"
ctl key shift up >/dev/null
ctl wait 4 >/dev/null
ctl close >/dev/null
ctl wait 8 >/dev/null
for f in tooltip-noshift tooltip-unit tooltip-diamond; do
    [ -s "$TOOLTIP_SHOTS/$f.png" ] || fail "the $f screenshot is missing or empty: $TOOLTIP_SHOTS/$f.png"
    echo "  $f.png: $(stat -c%s "$TOOLTIP_SHOTS/$f.png") bytes"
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
BOX_NOSHIFT=$(tooltip_box_px "$TOOLTIP_SHOTS/tooltip-noshift.png")
BOX_UNIT=$(tooltip_box_px "$TOOLTIP_SHOTS/tooltip-unit.png")
BOX_DIAMOND=$(tooltip_box_px "$TOOLTIP_SHOTS/tooltip-diamond.png")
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
ctl screenshot "$TOOLTIP_SHOTS/tooltip-uuid.png" >/dev/null 2>&1 || fail "the advanced unit hover screenshot did not run"
echo "  advanced unit hover screenshot: $TOOLTIP_SHOTS/tooltip-uuid.png"
hover_at "$DIAMOND_PT_N"
ctl screenshot "$TOOLTIP_SHOTS/tooltip-uuid-diamond.png" >/dev/null 2>&1 || fail "the advanced diamond hover screenshot did not run"
echo "  advanced diamond hover screenshot: $TOOLTIP_SHOTS/tooltip-uuid-diamond.png"
ctl key shift up >/dev/null
ctl wait 4 >/dev/null
ctl close >/dev/null
ctl wait 8 >/dev/null
BOX_UUID_UNIT=$(tooltip_box_px "$TOOLTIP_SHOTS/tooltip-uuid.png")
BOX_UUID_DIAMOND=$(tooltip_box_px "$TOOLTIP_SHOTS/tooltip-uuid-diamond.png")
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
echo "quickmove PASS: shift-clicking B's cobblestone slot in its by-uuid menu gave exactly that stack to the inventory (parsed B 12 -> 5 dirt-only, loose cobblestone +7, still-open title '1 of 8 kinds, 5 items') while the held first unit stayed byte-identical; an empty-slot shift-click moves nothing (title/unit/loose exact) and the dirt stack shift-clicked out the same way (still-open title '0 of 8 kinds, 0 items', B empty, loose dirt +5)"

echo "== S: shift-clicking a player slot deposits what fits, the remainder stays =="
# B is empty after R. Fill its cobblestone slot to 255 by pickup deposits,
# right-withdraw 5 (one at a time) to leave exactly 250/255, then shift-click
# a 64-stack from a player slot: upstream would void the overflow past 250,
# the port deposits 5 and leaves 59 in that same player slot.
ctl select 1 >/dev/null
ctl wait 4 >/dev/null
read_unit
A_COMPONENT_S0=$COMPONENT
[ "$A_COMPONENT_S0" = "$A_COMPONENT_R0" ] \
    || fail "the held first unit changed before phase S: $A_COMPONENT_S0, expected byte-identical $A_COMPONENT_R0"
say "psu open $BYUUID_B"
ctl wait 12 >/dev/null
MENU_S=$(ctl screen)
jq -e '.screen == "container"' <<<"$MENU_S" >/dev/null \
    || fail "/psu open $BYUUID_B did not open a container menu for the fill: $(jq -c '{screen, container}' <<<"$MENU_S")"
TITLE_S=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU_S")
[ "$TITLE_S" = "$UNIT: 0 of $SLOTS kinds, 0 items" ] \
    || fail "the fill menu title is '$TITLE_S', expected '$UNIT: 0 of $SLOTS kinds, 0 items' (B empty after phase R)"
USLOT_S=$(jq -r '[.slots[]? | select(.slot >= 300) | .slot] | first // empty' <<<"$MENU_S")
[ -n "$USLOT_S" ] || fail "no first unit slot in the fill menu: $(jq -c '[.slots[]? | select(.slot >= 300)]' <<<"$MENU_S")"
FILL_EXPECT=(64 128 192 255)
for n in 0 1 2 3; do
    ctl command "give @s minecraft:cobblestone 64" >/dev/null
    ctl wait 6 >/dev/null
    MENU_S=$(ctl screen)
    PSLOT_S=$(jq -r '[.slots[]? | select(.slot < 300 and .item == "minecraft:cobblestone" and .count == 64) | .slot] | first // empty' <<<"$MENU_S")
    [ -n "$PSLOT_S" ] || fail "no 64-cobblestone player stack for fill deposit $((n + 1)): $(jq -c '[.slots[]? | select(.slot < 300 and .item == "minecraft:cobblestone")]' <<<"$MENU_S")"
    ctl click-slot "$PSLOT_S" >/dev/null
    ctl wait 8 >/dev/null
    ctl click-slot "$USLOT_S" >/dev/null
    ctl wait 12 >/dev/null
    MENU_S=$(ctl screen)
    TITLE_S=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU_S")
    [ "$TITLE_S" = "$UNIT: 1 of $SLOTS kinds, ${FILL_EXPECT[$n]} items" ] \
        || fail "after fill deposit $((n + 1)) the title is '$TITLE_S', expected '$UNIT: 1 of $SLOTS kinds, ${FILL_EXPECT[$n]} items'"
done
echo "  B filled to 255 cobblestone by pickup deposits (titles 64/128/192/255 exact)"
# Park the 1-stack the last deposit left on the cursor: closing the menu
# returns the carried stack to the inventory (phase P's proven form; a
# pickup click merging cursor-into-player-slot is not a path this menu
# executes). Reopen for the right-withdraws.
MENU_S=$(ctl screen)
CARRIED_S_COUNT=$(jq -r '(.carried // .cursor // {}).count // 0' <<<"$MENU_S")
if [ "$CARRIED_S_COUNT" != 0 ]; then
    ctl close >/dev/null
    ctl wait 8 >/dev/null
    say "psu open $BYUUID_B"
    ctl wait 12 >/dev/null
    MENU_S=$(ctl screen)
    USLOT_S=$(jq -r '[.slots[]? | select(.slot >= 300) | .slot] | first // empty' <<<"$MENU_S")
    CARRIED_S_COUNT=$(jq -r '(.carried // .cursor // {}).count // 0' <<<"$MENU_S")
    [ "$CARRIED_S_COUNT" = 0 ] || fail "the cursor still carries $CARRIED_S_COUNT after closing with the deposit remainder, expected empty (the stack back in the inventory)"
fi
echo "== S setup: right-withdraw 5 so B holds exactly 250/255 =="
for i in 1 2 3 4 5; do
    ctl click-slot "$USLOT_S" right >/dev/null
    ctl wait 8 >/dev/null
    MENU_S=$(ctl screen)
    CARRIED_S_ITEM=$(jq -r '(.carried // .cursor // {}).item // ""' <<<"$MENU_S")
    CARRIED_S_COUNT=$(jq -r '(.carried // .cursor // {}).count // 0' <<<"$MENU_S")
    [ "$CARRIED_S_ITEM" = "minecraft:cobblestone" ] && [ "$CARRIED_S_COUNT" = 1 ] \
        || fail "right-withdraw $i put $CARRIED_S_ITEM x$CARRIED_S_COUNT on the cursor, expected exactly 1 cobblestone"
    ctl close >/dev/null
    ctl wait 8 >/dev/null
    say "psu open $BYUUID_B"
    ctl wait 12 >/dev/null
    MENU_S=$(ctl screen)
    USLOT_S=$(jq -r '[.slots[]? | select(.slot >= 300) | .slot] | first // empty' <<<"$MENU_S")
    TITLE_SW=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU_S")
    [ "$TITLE_SW" = "$UNIT: 1 of $SLOTS kinds, $((255 - i)) items" ] \
        || fail "after right-withdraw $i the reopened title is '$TITLE_SW', expected '$UNIT: 1 of $SLOTS kinds, $((255 - i)) items'"
done
MENU_S=$(ctl screen)
TITLE_S=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU_S")
[ "$TITLE_S" = "$UNIT: 1 of $SLOTS kinds, 250 items" ] \
    || fail "after the right-withdraws the title is '$TITLE_S', expected '$UNIT: 1 of $SLOTS kinds, 250 items' (B at 250/255)"
ctl close >/dev/null
ctl wait 8 >/dev/null
ctl select 2 >/dev/null
ctl wait 4 >/dev/null
read_unit
[ "${S0_ITEM:-}" = "minecraft:cobblestone" ] && [ "${S0_COUNT:-}" = 250 ] && [ "$TOTAL" = 250 ] && [ "$KINDS" = 1 ] \
    || fail "B before the shift-click holds ${S0_ITEM:-nothing} x${S0_COUNT:-0} ($TOTAL items), expected exactly 250 cobblestone"
B_COMPONENT_S0=$COMPONENT
echo "  B parsed before the shift-click: $B_COMPONENT_S0"
ctl select 1 >/dev/null
ctl wait 4 >/dev/null
read_unit
[ "$COMPONENT" = "$A_COMPONENT_S0" ] \
    || fail "the held first unit changed during the fill: $COMPONENT, expected byte-identical $A_COMPONENT_S0"
ctl command "give @s minecraft:cobblestone 64" >/dev/null
ctl wait 6 >/dev/null
LOOSE_COBBLE_S0=$(ctl inventory | jq -r '.counts["minecraft:cobblestone"] // 0')
echo "  loose cobblestone before the shift-click (incl. the fresh 64): $LOOSE_COBBLE_S0"
say "psu open $BYUUID_B"
ctl wait 12 >/dev/null
MENU_S=$(ctl screen)
TITLE_S=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU_S")
[ "$TITLE_S" = "$UNIT: 1 of $SLOTS kinds, 250 items" ] \
    || fail "the quick-move-in menu title is '$TITLE_S', expected '$UNIT: 1 of $SLOTS kinds, 250 items' before the shift-click"
PSLOT_S64=$(jq -r '[.slots[]? | select(.slot < 300 and .item == "minecraft:cobblestone" and .count == 64) | .slot] | first // empty' <<<"$MENU_S")
[ -n "$PSLOT_S64" ] || fail "no 64-cobblestone player stack to shift-click: $(jq -c '[.slots[]? | select(.slot < 300 and .item == "minecraft:cobblestone")]' <<<"$MENU_S")"
EXPECT_S_TOTAL=255
if [ "$QUICKMOVEIN_SELFTEST" = 1 ]; then
    EXPECT_S_TOTAL=1254
    echo "(quickmovein-selftest: expecting the still-open title to total $EXPECT_S_TOTAL items after the shift-click)"
fi
echo "== S quick-move-in: shift-click the 64-cobblestone player slot (menu slot $PSLOT_S64) =="
ctl click-slot "$PSLOT_S64" shift >/dev/null
ctl wait 12 >/dev/null
MENU_S2=$(ctl screen)
echo "  still-open menu after the shift-click: $(jq -c '{screen, title: [.title[]?.text], rows: [.slots[]? | select(((.slot >= 300) or (.slot == '$PSLOT_S64')) and ((.item // "") != "")) | {slot, item, count}], carried: (.carried // .cursor // null)}' <<<"$MENU_S2")"
jq -e '.screen == "container"' <<<"$MENU_S2" >/dev/null \
    || fail "the menu is no longer open after the shift-click: $(jq -c '{screen}' <<<"$MENU_S2")"
TITLE_S2=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU_S2")
[ "$TITLE_S2" = "$UNIT: 1 of $SLOTS kinds, $EXPECT_S_TOTAL items" ] \
    || fail "the still-open menu title after the shift-click is '$TITLE_S2', expected '$UNIT: 1 of $SLOTS kinds, $EXPECT_S_TOTAL items' (250 topped up by exactly 5)"
if [ "$QUICKMOVEIN_SELFTEST" = 1 ]; then
    fail "quickmovein-selftest: the still-open title matched the flipped total $EXPECT_S_TOTAL, the flipped expectation fails as it must"
fi
MENU_S2_COBBLE=$(jq -r '[.slots[]? | select(.slot >= 300 and .item == "minecraft:cobblestone") | .count] | first // 0' <<<"$MENU_S2")
[ "$MENU_S2_COBBLE" = 64 ] \
    || fail "the still-open menu shows cobblestone $MENU_S2_COBBLE, expected the 64-capped view of 255"
MENU_S2_REMAINDER=$(jq -r --argjson slot "$PSLOT_S64" '[.slots[]? | select(.slot == $slot) | .count] | first // 0' <<<"$MENU_S2")
[ "$MENU_S2_REMAINDER" = 59 ] \
    || fail "the clicked player slot shows $MENU_S2_REMAINDER after the shift-click, expected exactly 59 remaining (64 - 5 deposited; upstream would have voided the 59)"
CARRIED_S2_ITEM=$(jq -r '(.carried // .cursor // {}).item // ""' <<<"$MENU_S2")
CARRIED_S2_COUNT=$(jq -r '(.carried // .cursor // {}).count // 0' <<<"$MENU_S2")
echo "  carried after the shift-click (parsed): $CARRIED_S2_ITEM x$CARRIED_S2_COUNT; clicked player slot remainder: $MENU_S2_REMAINDER"
[ -z "$CARRIED_S2_ITEM" ] && [ "$CARRIED_S2_COUNT" = 0 ] \
    || fail "the cursor is not empty after the shift-click: $CARRIED_S2_ITEM x$CARRIED_S2_COUNT, expected empty"
SHOT_S=${PSU_QUICKMOVEIN_PNG:-/tmp/opencode/pocketstorage-quickmovein-menu.png}
ctl screenshot "$SHOT_S" >/dev/null 2>&1 || echo "  (the quick-move-in screenshot did not run)"
echo "  quick-move-in menu screenshot (still open, post-shift-click): $SHOT_S"
ctl close >/dev/null
ctl wait 8 >/dev/null
LOOSE_COBBLE_S1=$(ctl inventory | jq -r '.counts["minecraft:cobblestone"] // 0')
[ "$LOOSE_COBBLE_S1" = $((LOOSE_COBBLE_S0 - 5)) ] \
    || fail "loose cobblestone is $LOOSE_COBBLE_S1 after the shift-click and close, expected $((LOOSE_COBBLE_S0 - 5)) (exactly the 5 deposited left the inventory)"
ctl select 2 >/dev/null
ctl wait 4 >/dev/null
read_unit
[ "${S0_ITEM:-}" = "minecraft:cobblestone" ] && [ "${S0_COUNT:-}" = 255 ] && [ "$TOTAL" = 255 ] \
    || fail "B after the shift-click holds ${S0_ITEM:-nothing} x${S0_COUNT:-0} ($TOTAL items), expected exactly 255 cobblestone (250 + 5)"
echo "  B after the shift-click (parsed): $COMPONENT"
ctl select 1 >/dev/null
ctl wait 4 >/dev/null
read_unit
[ "$COMPONENT" = "$A_COMPONENT_S0" ] \
    || fail "the held first unit's component changed through the shift-click: $COMPONENT, expected byte-identical $A_COMPONENT_S0"
echo "== S differential: a full matching slot takes nothing, the stack stays whole =="
ctl command "give @s minecraft:cobblestone 64" >/dev/null
ctl wait 6 >/dev/null
LOOSE_COBBLE_S2=$(ctl inventory | jq -r '.counts["minecraft:cobblestone"] // 0')
say "psu open $BYUUID_B"
ctl wait 12 >/dev/null
MENU_S3=$(ctl screen)
TITLE_S3=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU_S3")
[ "$TITLE_S3" = "$UNIT: 1 of $SLOTS kinds, 255 items" ] \
    || fail "the differential menu title is '$TITLE_S3', expected '$UNIT: 1 of $SLOTS kinds, 255 items' before the full-slot shift-click"
PSLOT_S64B=$(jq -r '[.slots[]? | select(.slot < 300 and .item == "minecraft:cobblestone" and .count == 64) | .slot] | first // empty' <<<"$MENU_S3")
[ -n "$PSLOT_S64B" ] || fail "no 64-cobblestone player stack for the full-slot differential: $(jq -c '[.slots[]? | select(.slot < 300 and .item == "minecraft:cobblestone")]' <<<"$MENU_S3")"
ctl click-slot "$PSLOT_S64B" shift >/dev/null
ctl wait 12 >/dev/null
MENU_S4=$(ctl screen)
TITLE_S4=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU_S4")
echo "  still-open menu after the full-slot shift-click: $(jq -c --argjson slot "$PSLOT_S64B" '{title: [.title[]?.text], clicked: [.slots[]? | select(.slot == $slot)]}' <<<"$MENU_S4")"
[ "$TITLE_S4" = "$UNIT: 1 of $SLOTS kinds, 255 items" ] \
    || fail "the full-slot shift-click changed the title to '$TITLE_S4', expected '255 items' unchanged (nothing deposited, nothing voided)"
MENU_S4_REMAINDER=$(jq -r --argjson slot "$PSLOT_S64B" '[.slots[]? | select(.slot == $slot) | .count] | first // 0' <<<"$MENU_S4")
[ "$MENU_S4_REMAINDER" = 64 ] \
    || fail "the differential player slot shows $MENU_S4_REMAINDER, expected exactly 64 unchanged (upstream would have voided the whole stack into the full slot)"
ctl close >/dev/null
ctl wait 8 >/dev/null
LOOSE_COBBLE_S3=$(ctl inventory | jq -r '.counts["minecraft:cobblestone"] // 0')
[ "$LOOSE_COBBLE_S3" = "$LOOSE_COBBLE_S2" ] \
    || fail "loose cobblestone is $LOOSE_COBBLE_S3 after the differential, expected $LOOSE_COBBLE_S2 unchanged"
ctl select 2 >/dev/null
ctl wait 4 >/dev/null
read_unit
[ "${S0_COUNT:-}" = 255 ] && [ "$TOTAL" = 255 ] \
    || fail "B changed through the full-slot differential (${S0_ITEM:-nothing} x${S0_COUNT:-0}, $TOTAL items), expected 255 cobblestone unchanged"
ctl select 1 >/dev/null
ctl wait 4 >/dev/null
read_unit
[ "$COMPONENT" = "$A_COMPONENT_S0" ] \
    || fail "the held first unit's component changed through phase S: $COMPONENT, expected byte-identical $A_COMPONENT_S0"
echo "quickmovein PASS: shift-clicking a 64-cobblestone player stack against B at 250/255 deposited exactly 5 (parsed B 250 -> 255, loose cobblestone -5 exact, still-open title '1 of 8 kinds, 255 items') and left exactly 59 in the same player slot while the held first unit stayed byte-identical; against the now-full slot the same shift-click deposited nothing and left the whole 64 in place (title/unit/loose exact)"

echo "== T: shift-clicking a player slot into a dirt-only unit takes the first empty slot =="
# A fresh third unit C holds only dirt (slot 0): no matching cobblestone slot
# exists, so upstream's insertItemSlotless falls to its first-empty branch.
# Holding A, open C by UUID and shift-click a 64-cobblestone player stack:
# C's parsed component gains exactly 64 cobblestone at slot 0, the clicked
# player slot empties, and the still-open title follows.
ctl command "item replace entity @s hotbar.2 with $UNIT 1" >/dev/null
ctl wait 6 >/dev/null
ctl select 3 >/dev/null
ctl wait 6 >/dev/null
read_unit
[ "$HELD" = "$UNIT" ] || fail "the fresh third unit is '$HELD', expected $UNIT"
ctl command "give @s minecraft:dirt 5" >/dev/null
ctl wait 6 >/dev/null
say "psu put minecraft:dirt 5"
ctl wait 12 >/dev/null
read_unit
[ "${S0_ITEM:-}" = "minecraft:dirt" ] && [ "${S0_COUNT:-}" = 5 ] && [ "$TOTAL" = 5 ] && [ "$KINDS" = 1 ] \
    || fail "the fresh unit before the shift-click holds ${S0_ITEM:-nothing} x${S0_COUNT:-0} ($TOTAL items), expected exactly 5 dirt and nothing else"
C_COMPONENT_T0=$COMPONENT
C_UUID_T=$(hotbar_uuid 2)
[ -n "$C_UUID_T" ] || C_UUID_T=$UUID
[ -n "$C_UUID_T" ] || fail "the fresh unit has no parsed uuid after minting: component $COMPONENT"
echo "  dirt-only unit before the shift-click (parsed): $C_COMPONENT_T0 uuid $C_UUID_T"
ctl select 1 >/dev/null
ctl wait 4 >/dev/null
read_unit
A_COMPONENT_T0=$COMPONENT
[ "$A_COMPONENT_T0" = "$A_COMPONENT_S0" ] \
    || fail "the held first unit changed before phase T: $A_COMPONENT_T0, expected byte-identical $A_COMPONENT_S0"
ctl command "give @s minecraft:cobblestone 64" >/dev/null
ctl wait 6 >/dev/null
LOOSE_COBBLE_T0=$(ctl inventory | jq -r '.counts["minecraft:cobblestone"] // 0')
echo "  loose cobblestone before the shift-click (incl. the fresh 64): $LOOSE_COBBLE_T0"
say "psu open $C_UUID_T"
ctl wait 12 >/dev/null
MENU_T=$(ctl screen)
echo "  first-empty menu screen: $(jq -c '{screen, title: [.title[]?.text], rows: [.slots[]? | select(.slot >= 300 and ((.item // "") != "")) | {slot, item, count}]}' <<<"$MENU_T")"
jq -e '.screen == "container"' <<<"$MENU_T" >/dev/null \
    || fail "/psu open $C_UUID_T did not open a container menu for the first-empty shift-click: $(jq -c '{screen, container}' <<<"$MENU_T")"
TITLE_T=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU_T")
[ "$TITLE_T" = "$UNIT: 1 of $SLOTS kinds, 5 items" ] \
    || fail "the first-empty menu title is '$TITLE_T', expected '$UNIT: 1 of $SLOTS kinds, 5 items' before the shift-click"
MENU_T_DIRT=$(jq -r '[.slots[]? | select(.slot >= 300 and .item == "minecraft:dirt") | .count] | first // 0' <<<"$MENU_T")
[ "$MENU_T_DIRT" = 5 ] \
    || fail "the first-empty menu shows dirt $MENU_T_DIRT, expected 5 (dirt-only)"
USLOT_T=$(jq -r '[.slots[]? | select(.slot >= 300) | .slot] | first // empty' <<<"$MENU_T")
[ -n "$USLOT_T" ] || fail "no first unit slot in the first-empty menu: $(jq -c '[.slots[]? | select(.slot >= 300)]' <<<"$MENU_T")"
PSLOT_T64=$(jq -r '[.slots[]? | select(.slot < 300 and .item == "minecraft:cobblestone" and .count == 64) | .slot] | first // empty' <<<"$MENU_T")
[ -n "$PSLOT_T64" ] || fail "no 64-cobblestone player stack to shift-click: $(jq -c '[.slots[]? | select(.slot < 300 and .item == "minecraft:cobblestone")]' <<<"$MENU_T")"
EXPECT_T_TOTAL=69
if [ "$QUICKMOVEINEMPTY_SELFTEST" = 1 ]; then
    EXPECT_T_TOTAL=1068
    echo "(quickmoveinempty-selftest: expecting the still-open title to total $EXPECT_T_TOTAL items after the shift-click)"
fi
echo "== T quick-move-in empty: shift-click the 64-cobblestone player slot (menu slot $PSLOT_T64) =="
ctl click-slot "$PSLOT_T64" shift >/dev/null
ctl wait 12 >/dev/null
MENU_T2=$(ctl screen)
echo "  still-open menu after the shift-click: $(jq -c --argjson slot "$PSLOT_T64" '{screen, title: [.title[]?.text], rows: [.slots[]? | select(.slot >= 300 and ((.item // "") != "")) | {slot, item, count}], clicked: [.slots[]? | select(.slot == $slot)], carried: (.carried // .cursor // null)}' <<<"$MENU_T2")"
jq -e '.screen == "container"' <<<"$MENU_T2" >/dev/null \
    || fail "the menu is no longer open after the shift-click: $(jq -c '{screen}' <<<"$MENU_T2")"
TITLE_T2=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU_T2")
[ "$TITLE_T2" = "$UNIT: 2 of $SLOTS kinds, $EXPECT_T_TOTAL items" ] \
    || fail "the still-open menu title after the shift-click is '$TITLE_T2', expected '$UNIT: 2 of $SLOTS kinds, $EXPECT_T_TOTAL items' (dirt 5 + the deposited 64)"
if [ "$QUICKMOVEINEMPTY_SELFTEST" = 1 ]; then
    fail "quickmoveinempty-selftest: the still-open title matched the flipped total $EXPECT_T_TOTAL, the flipped expectation fails as it must"
fi
MENU_T2_COBBLE=$(jq -r '[.slots[]? | select(.slot >= 300 and .item == "minecraft:cobblestone") | .count] | first // 0' <<<"$MENU_T2")
MENU_T2_DIRT=$(jq -r '[.slots[]? | select(.slot >= 300 and .item == "minecraft:dirt") | .count] | first // 0' <<<"$MENU_T2")
[ "$MENU_T2_COBBLE" = 64 ] && [ "$MENU_T2_DIRT" = 5 ] \
    || fail "the still-open menu shows cobblestone $MENU_T2_COBBLE / dirt $MENU_T2_DIRT after the shift-click, expected 64 / 5"
MENU_T2_FIRST=$(jq -r --argjson slot "$USLOT_T" '[.slots[]? | select(.slot == $slot) | .item] | first // ""' <<<"$MENU_T2")
MENU_T2_SECOND=$(jq -r --argjson slot "$((USLOT_T + 1))" '[.slots[]? | select(.slot == $slot) | .item] | first // ""' <<<"$MENU_T2")
[ "$MENU_T2_FIRST" = "minecraft:dirt" ] && [ "$MENU_T2_SECOND" = "minecraft:cobblestone" ] \
    || fail "the first empty slot did not take the stack: slot index 0 shows '$MENU_T2_FIRST', index 1 shows '$MENU_T2_SECOND', expected dirt / cobblestone (dirt already held index 0, so index 1 was the first empty slot)"
MENU_T2_CLICKED=$(jq -r --argjson slot "$PSLOT_T64" '[.slots[]? | select(.slot == $slot) | .count] | first // 0' <<<"$MENU_T2")
[ "$MENU_T2_CLICKED" = 0 ] \
    || fail "the clicked player slot shows $MENU_T2_CLICKED after the shift-click, expected empty (the whole 64 deposited)"
CARRIED_T2_ITEM=$(jq -r '(.carried // .cursor // {}).item // ""' <<<"$MENU_T2")
CARRIED_T2_COUNT=$(jq -r '(.carried // .cursor // {}).count // 0' <<<"$MENU_T2")
echo "  carried after the shift-click (parsed): $CARRIED_T2_ITEM x$CARRIED_T2_COUNT; clicked player slot count: $MENU_T2_CLICKED"
[ -z "$CARRIED_T2_ITEM" ] && [ "$CARRIED_T2_COUNT" = 0 ] \
    || fail "the cursor is not empty after the shift-click: $CARRIED_T2_ITEM x$CARRIED_T2_COUNT, expected empty"
SHOT_T=${PSU_QUICKMOVEINEMPTY_PNG:-/tmp/opencode/pocketstorage-quickmoveinempty-menu.png}
ctl screenshot "$SHOT_T" >/dev/null 2>&1 || echo "  (the first-empty screenshot did not run)"
echo "  first-empty menu screenshot (still open, post-shift-click): $SHOT_T"
ctl close >/dev/null
ctl wait 8 >/dev/null
LOOSE_COBBLE_T1=$(ctl inventory | jq -r '.counts["minecraft:cobblestone"] // 0')
[ "$LOOSE_COBBLE_T1" = $((LOOSE_COBBLE_T0 - 64)) ] \
    || fail "loose cobblestone is $LOOSE_COBBLE_T1 after the shift-click and close, expected $((LOOSE_COBBLE_T0 - 64)) (the deposited 64 left the inventory)"
ctl select 3 >/dev/null
ctl wait 4 >/dev/null
read_unit
[ "${S0_ITEM:-}" = "minecraft:dirt" ] && [ "${S0_COUNT:-}" = 5 ] \
    && [ "${S1_ITEM:-}" = "minecraft:cobblestone" ] && [ "${S1_COUNT:-}" = 64 ] \
    && [ "$TOTAL" = 69 ] && [ "$KINDS" = 2 ] \
    || fail "the dirt-only unit after the shift-click holds ${S0_ITEM:-nothing} x${S0_COUNT:-0} + ${S1_ITEM:-nothing} x${S1_COUNT:-0} ($TOTAL items), expected exactly 5 dirt at slot 0 + 64 cobblestone at slot 1 (the first empty slot) = 69"
echo "  the unit after the shift-click (parsed): $COMPONENT"
ctl select 1 >/dev/null
ctl wait 4 >/dev/null
read_unit
[ "$COMPONENT" = "$A_COMPONENT_T0" ] \
    || fail "the held first unit's component changed through phase T: $COMPONENT, expected byte-identical $A_COMPONENT_T0"
echo "quickmoveinempty PASS: shift-clicking a 64-cobblestone player stack against a dirt-only unit deposited the whole stack into its first empty slot (parsed component slot 0 = 5 dirt, slot 1 = 64 cobblestone (the first empty slot), total 69, loose cobblestone -64 exact, still-open title '2 of 8 kinds, 69 items', clicked player slot empty) while the held first unit stayed byte-identical"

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

echo "== U: the world registry recovers a dropped unit by its UUID =="
# A fresh unit D is minted and filled (its inventory tick registers it as
# carried), dropped in the arena (its item spawn re-registers it as
# dropped at that position), and then recovered with `/psu recover
# <uuid>`: the exact dropped stack, byte-identical component, back in
# the inventory and gone from the ground. The registry file itself is
# parsed in-script, so the recording is proven, not inferred.
ctl close >/dev/null 2>&1 || true
ctl wait 4 >/dev/null
ctl command "gamemode creative @s" >/dev/null
ctl wait 6 >/dev/null
ctl command "execute in minecraft:the_end run tp @s $X0.5 101 0.5" >/dev/null
ctl wait 6 >/dev/null
ctl command "execute in minecraft:the_end run kill @e[type=item]" >/dev/null
ctl wait 6 >/dev/null
ctl command "item replace entity @s hotbar.4 with $UNIT 1" >/dev/null
ctl wait 6 >/dev/null
ctl select 5 >/dev/null
ctl wait 6 >/dev/null
ctl command "give @s minecraft:cobblestone 7" >/dev/null
ctl wait 6 >/dev/null
say "psu put minecraft:cobblestone 7"
ctl wait 12 >/dev/null
read_unit
[ "${S0_ITEM:-}" = "minecraft:cobblestone" ] && [ "${S0_COUNT:-}" = 7 ] && [ "$TOTAL" = 7 ] \
    || fail "the fresh recovery unit holds ${S0_ITEM:-nothing} x${S0_COUNT:-0} ($TOTAL items), expected exactly 7 cobblestone"
D_COMPONENT=$COMPONENT
D_UUID=$(hotbar_uuid 4)
[ -n "$D_UUID" ] || fail "the fresh recovery unit has no parsed uuid: $COMPONENT"
echo "  recovery unit before the drop (parsed): $D_COMPONENT uuid $D_UUID"
ctl select 1 >/dev/null
ctl wait 4 >/dev/null
read_unit
A_COMPONENT_U0=$COMPONENT
ctl select 5 >/dev/null
ctl wait 4 >/dev/null
ctl command "execute in minecraft:the_end run tp @s $X0.5 101 4.5" >/dev/null
ctl wait 6 >/dev/null
ctl drop all >/dev/null
ctl wait 20 >/dev/null
DROP_U=$(ctl entities 8 | jq -c --arg unit "$UNIT" \
    '[.entities[] | select(.kind == "item" and .item.item == $unit)] | first')
[ -n "$DROP_U" ] && [ "$DROP_U" != null ] || fail "the dropped recovery unit is not on the ground: $(ctl inventory | jq -c .held)"
eval "$(printf '%s' "$DROP_U" | python3 "$PORT/tools/unit_state.py")"
[ "$HELD" = "$UNIT" ] && [ "$TOTAL" = 7 ] && [ "$UUID" = "$D_UUID" ] \
    || fail "the dropped recovery stack reads $HELD x$TOTAL uuid '$UUID', expected $UNIT x7 uuid $D_UUID"
echo "  dropped recovery stack (parsed): $COMPONENT uuid $UUID"
REG_FILE=$(find "$SCRATCH" -path '*horizon-mod-data/pocketstorage/units.txt' 2>/dev/null | head -1)
[ -n "$REG_FILE" ] || fail "no world registry file horizon-mod-data/pocketstorage/units.txt under $SCRATCH"
echo "  registry file: $REG_FILE"
REG_LINE=$(grep -F "$D_UUID" "$REG_FILE" || true)
echo "  registry line for the dropped unit: $REG_LINE"
case "$REG_LINE" in
    "$D_UUID dropped minecraft:the_end "*) ;;
    *) fail "the registry does not record the dropped unit at its true location: '$REG_LINE'" ;;
esac
EXPECT_U_TOTAL=7
if [ "$RECOVER_SELFTEST" = 1 ]; then
    EXPECT_U_TOTAL=999
    echo "(recover-selftest: expecting the recovered unit to total $EXPECT_U_TOTAL items)"
fi
say "psu recover $D_UUID"
ctl wait 12 >/dev/null
replies
RECOVER_LINE=$(ctl messages 16 | jq -r '.chat[]' | grep -m1 -Fx "Recovered the unit." || true)
echo "  recover reply (parsed): $RECOVER_LINE"
[ -n "$RECOVER_LINE" ] || fail "/psu recover $D_UUID drew no 'Recovered the unit.' reply: $(ctl messages 16 | jq -c .chat)"
[ "$(ground_entities "$UNIT")" = 0 ] \
    || fail "the dropped recovery unit is still on the ground after the recover (ground count $(ground_count "$UNIT"))"
ctl select "$UNIT" >/dev/null
ctl wait 6 >/dev/null
read_unit
[ "$COMPONENT" = "$D_COMPONENT" ] \
    || fail "the recovered unit's component is $COMPONENT, expected byte-identical $D_COMPONENT"
[ "$TOTAL" = "$EXPECT_U_TOTAL" ] \
    || fail "the recovered unit totals $TOTAL items, expected $EXPECT_U_TOTAL (7 cobblestone dropped and recovered)"
if [ "$RECOVER_SELFTEST" = 1 ]; then
    fail "recover-selftest: the recovered unit matched the flipped total $EXPECT_U_TOTAL, the flipped expectation fails as it must"
fi
echo "  recovered unit (parsed): $COMPONENT uuid $UUID"
echo "== U refusals: a carried unit and an unknown uuid are refused parsed, nothing changes =="
say "psu recover $D_UUID"
ctl wait 12 >/dev/null
replies
REFUSAL_U=$(ctl messages 16 | jq -r '.chat[]' | grep -m1 -Fx "Unknown UUID" || true)
echo "  carried-refusal (parsed): $REFUSAL_U"
[ -n "$REFUSAL_U" ] || fail "recovering the carried unit drew no 'Unknown UUID' refusal: $(ctl messages 16 | jq -c .chat)"
D_COUNT=$(ctl inventory | jq -r --arg u "$D_UUID" '[.hotbar[], .main[]] | map(select((.components // "") | contains($u))) | length')
[ "$D_COUNT" = 1 ] || fail "the carried recovery unit now appears $D_COUNT times, expected exactly 1 (recover must not duplicate a carried unit)"
read_unit
[ "$COMPONENT" = "$D_COMPONENT" ] \
    || fail "the carried-refusal changed the recovery unit: $COMPONENT, expected byte-identical $D_COMPONENT"
UNKNOWN_U="11111111-2222-4333-8444-555555555555"
[ "$UNKNOWN_U" != "$D_UUID" ] || fail "the unknown-uuid fixture collides with the recovery unit"
say "psu recover $UNKNOWN_U"
ctl wait 12 >/dev/null
replies
REFUSAL_U2=$(ctl messages 16 | jq -r '.chat[]' | grep -m1 -Fx "Unknown UUID" || true)
echo "  unknown-refusal (parsed): $REFUSAL_U2"
[ -n "$REFUSAL_U2" ] || fail "recovering the unknown uuid $UNKNOWN_U drew no 'Unknown UUID' refusal: $(ctl messages 16 | jq -c .chat)"
SCREEN_UU=$(ctl screen)
echo "  screen after the recover refusals: $(jq -c '{screen}' <<<"$SCREEN_UU")"
jq -e '.screen != "container"' <<<"$SCREEN_UU" >/dev/null \
    || fail "a refused recover opened a menu: $(jq -c '{screen, title: [.title[]?.text]}' <<<"$SCREEN_UU")"
read_unit
[ "$COMPONENT" = "$D_COMPONENT" ] \
    || fail "the refusals changed the recovery unit: $COMPONENT, expected byte-identical $D_COMPONENT"
ctl select 1 >/dev/null
ctl wait 4 >/dev/null
read_unit
[ "$COMPONENT" = "$A_COMPONENT_U0" ] \
    || fail "the held first unit's component changed through phase U: $COMPONENT, expected byte-identical $A_COMPONENT_U0"
echo "recover PASS: the registry file recorded '$D_UUID dropped minecraft:the_end ...' for the dropped unit (parsed from units.txt), /psu recover $D_UUID gave the exact dropped stack back (component byte-identical, ground entity gone parsed, total $TOTAL) while the held first unit stayed byte-identical, and recovering the now-carried unit and an unknown uuid were both refused parsed ('Unknown UUID', no menu, no duplication, no state change)"

echo "== V: the registry listing names each unit's accessing player =="
# Unit D was minted in phase U (first access) and is opened here (last
# access) by this player: units.txt must carry both accesses' player and
# tick in its meta group, and `/psu registry` must answer the same names
# and ticks under D's UUID prefix, parsed from the ctl messages.
# `ctl state` carries no name at this pin; the system chat names the
# player in its teleport/give lines (the integrateddynamics pattern).
PLAYER_NAME=$(ctl messages 32 | jq -r '[.chat[] | select(test("Teleported Player[0-9]+ to")) | capture("Teleported (?<n>Player[0-9]+) to").n] | last // empty' || true)
[ -n "$PLAYER_NAME" ] || PLAYER_NAME=$(ctl messages 32 | jq -r '[.chat[] | select(test("to Player[0-9]+$")) | capture("to (?<n>Player[0-9]+)$").n] | last // empty' || true)
[ -n "$PLAYER_NAME" ] || fail "no system chat line names the player: $(ctl messages 32 | jq -c .chat)"
echo "  accessing player (parsed from ctl messages): $PLAYER_NAME"
say "psu open $D_UUID"
ctl wait 12 >/dev/null
SCREEN_V=$(ctl screen)
echo "  screen after opening the recovery unit: $(jq -c '{screen, title: [.title[]?.text]}' <<<"$SCREEN_V")"
jq -e '.screen == "container"' <<<"$SCREEN_V" >/dev/null \
    || fail "opening the recovery unit by uuid drew no menu: $(jq -c '{screen, title: [.title[]?.text]}' <<<"$SCREEN_V")"
ctl close >/dev/null 2>&1 || true
ctl wait 6 >/dev/null
REG_LINE_V=$(grep -F "$D_UUID" "$REG_FILE" || true)
echo "  registry line after the open (parsed from units.txt): $REG_LINE_V"
case "$REG_LINE_V" in
    "$D_UUID carried "*" meta "*) ;;
    *) fail "the registry line carries no access-metadata group for the opened unit: '$REG_LINE_V'" ;;
esac
META_REST=$(printf '%s' "$REG_LINE_V" | awk '{for (i = 1; i <= NF; i++) if ($i == "meta") {print $(i+1), $(i+2), $(i+3), $(i+4); exit}}')
read -r META_FIRST META_FTICK META_LAST META_LTICK <<<"$META_REST"
[ -n "${META_FIRST:-}" ] && [ -n "${META_LAST:-}" ] \
    || fail "the registry meta group did not parse into player/tick fields: '$REG_LINE_V'"
[[ "$META_FTICK" =~ ^-?[0-9]+$ ]] && [[ "$META_LTICK" =~ ^-?[0-9]+$ ]] \
    || fail "the registry meta ticks are not numbers (first '$META_FTICK', last '$META_LTICK'): '$REG_LINE_V'"
[ "$META_FIRST" = "$PLAYER_NAME" ] \
    || fail "units.txt first-access player is '$META_FIRST', expected the accessing player '$PLAYER_NAME': '$REG_LINE_V'"
[ "$META_LAST" = "$PLAYER_NAME" ] \
    || fail "units.txt last-access player is '$META_LAST', expected the accessing player '$PLAYER_NAME': '$REG_LINE_V'"
[ "$META_LTICK" -ge "$META_FTICK" ] \
    || fail "the last-access tick $META_LTICK precedes the first-access tick $META_FTICK: '$REG_LINE_V'"
say "psu registry"
ctl wait 12 >/dev/null
replies
PREFIX8="${D_UUID%%-*}"
PREFIX_LINE="${PREFIX8}..."
# The listing is six lines per registered unit and this world holds
# many by now, so fetch deep enough that D's block is in the window
# wherever its UUID sorts.
BLOCK_V=$(ctl messages 512 | jq -r --arg p "$PREFIX_LINE" '.chat | reverse | if index($p) then .[index($p):index($p) + 5][] else empty end')
echo "  listing block for $PREFIX_LINE (parsed from ctl messages):"
printf '%s\n' "$BLOCK_V" | sed 's/^/    /'
OBS_FIRST_LINE=$(printf '%s\n' "$BLOCK_V" | sed -n '2p')
OBS_FTICK=$(printf '%s\n' "$BLOCK_V" | sed -n '3p')
OBS_LAST_LINE=$(printf '%s\n' "$BLOCK_V" | sed -n '4p')
OBS_LTICK=$(printf '%s\n' "$BLOCK_V" | sed -n '5p')
EXPECTED_FIRST_NAME=$PLAYER_NAME
if [ "$REGMETA_SELFTEST" = 1 ]; then
    EXPECTED_FIRST_NAME=NoSuchPlayer999
    echo "(regmeta-selftest: expecting the listing to name $EXPECTED_FIRST_NAME)"
fi
[ "$OBS_FIRST_LINE" = "First: $EXPECTED_FIRST_NAME" ] \
    || fail "the registry listing names the wrong first-access player: observed line '$OBS_FIRST_LINE' under '$PREFIX_LINE' (block: $(printf '%s; ' $BLOCK_V)), expected 'First: $EXPECTED_FIRST_NAME' (accessing player $PLAYER_NAME, units.txt line: $REG_LINE_V)"
[ "$OBS_LAST_LINE" = "Last: $PLAYER_NAME" ] \
    || fail "the registry listing names the wrong last-access player: observed line '$OBS_LAST_LINE' under '$PREFIX_LINE' (block: $(printf '%s; ' $BLOCK_V)), expected 'Last: $PLAYER_NAME' (units.txt line: $REG_LINE_V)"
[ "$OBS_FTICK" = "$META_FTICK" ] \
    || fail "the listing first-access tick '$OBS_FTICK' differs from units.txt '$META_FTICK' under '$PREFIX_LINE': '$REG_LINE_V'"
[ "$OBS_LTICK" = "$META_LTICK" ] \
    || fail "the listing last-access tick '$OBS_LTICK' differs from units.txt '$META_LTICK' under '$PREFIX_LINE': '$REG_LINE_V'"
SEP_LINE=$(printf '=%.0s' $(seq 1 27))
SEP_FOUND=$(ctl messages 32 | jq -r '.chat[]' | grep -Fx "$SEP_LINE" || true)
[ -n "$SEP_FOUND" ] || fail "the registry listing drew no 27-'=' separator line: $(ctl messages 32 | jq -c .chat)"
echo "regmeta PASS: units.txt records '$D_UUID carried ... meta $META_FIRST $META_FTICK $META_LAST $META_LTICK' (parsed from the file), and /psu registry answers under '$PREFIX_LINE' the lines '$OBS_FIRST_LINE' .. tick $OBS_FTICK and '$OBS_LAST_LINE' .. tick $OBS_LTICK (parsed from ctl messages), naming the accessing player $PLAYER_NAME exactly at both ends"

echo "== V2: the registry filters answer only the matching player's blocks =="
# Upstream's firstOpenedBy/lastOpenedBy (commands/List.java:28-33,81-115)
# send a unit's block only when the recorded first (resp. last) accessing
# player equals the queried name. This harness has one integrated player
# and both touch sites (mint, open) name that player, so every recorded
# unit's first and last are $PLAYER_NAME: the filtered reply must carry
# exactly the blocks units.txt records for that name (counted in-script
# from the file), D's block exact, and a non-matching name must answer
# "[ ]" as the newest chat line. (Two-name exclusivity is unit-tested;
# no record is fabricated here.)
EXP_FIRST=$(awk -v p="$PLAYER_NAME" '{for (i = 1; i <= NF; i++) if ($i == "meta" && $(i+1) == p) c++} END {print c+0}' "$REG_FILE")
EXP_LAST=$(awk -v p="$PLAYER_NAME" '{for (i = 1; i <= NF; i++) if ($i == "meta" && $(i+3) == p) c++} END {print c+0}' "$REG_FILE")
echo "  units.txt records $EXP_FIRST unit(s) first opened by $PLAYER_NAME and $EXP_LAST last opened by it (parsed from the file)"
[ "$EXP_FIRST" -ge 1 ] && [ "$EXP_LAST" -ge 1 ] \
    || fail "units.txt records no access by $PLAYER_NAME to filter on: $(cat "$REG_FILE")"
FILTER_EXPECTED_NAME=$PLAYER_NAME
if [ "$REGFILTER_SELFTEST" = 1 ]; then
    FILTER_EXPECTED_NAME=NoSuchPlayer999
    echo "(regfilter-selftest: expecting the filter to name $FILTER_EXPECTED_NAME)"
fi
say "psu registry firstOpenedBy $PLAYER_NAME"
ctl wait 12 >/dev/null
replies
BLOCK_F=$(ctl messages 512 | jq -r --arg p "$PREFIX_LINE" '(.chat | reverse) as $c | (($c | reverse | index($p)) as $r | if $r == null then empty else ($c | length - 1 - $r) as $i | $c[$i:$i + 5][] end)')
echo "  firstOpenedBy block for $PREFIX_LINE (parsed from ctl messages):"
printf '%s\n' "$BLOCK_F" | sed 's/^/    /'
OBS_F_FIRST=$(printf '%s\n' "$BLOCK_F" | sed -n '2p')
OBS_F_LAST=$(printf '%s\n' "$BLOCK_F" | sed -n '4p')
[ "$OBS_F_FIRST" = "First: $FILTER_EXPECTED_NAME" ] \
    || fail "firstOpenedBy $PLAYER_NAME answered the wrong first-access player: observed line '$OBS_F_FIRST' under '$PREFIX_LINE' (block: $(printf '%s; ' $BLOCK_F)), expected 'First: $FILTER_EXPECTED_NAME' (accessing player $PLAYER_NAME, units.txt line: $REG_LINE_V)"
[ "$OBS_F_LAST" = "Last: $PLAYER_NAME" ] \
    || fail "firstOpenedBy $PLAYER_NAME answered the wrong last-access player: observed line '$OBS_F_LAST' under '$PREFIX_LINE' (block: $(printf '%s; ' $BLOCK_F)), expected 'Last: $PLAYER_NAME'"
SEG_F=$(ctl messages 512 | jq -r --argjson n "$((EXP_FIRST * 6))" '.chat | reverse | .[length - $n:][]')
SEG_F_HEADS=$(printf '%s\n' "$SEG_F" | grep -cE '^[0-9a-f]{8}\.\.\.$' || true)
SEG_F_SEPS=$(printf '%s\n' "$SEG_F" | grep -cFx "$SEP_LINE" || true)
SEG_F_FIRSTS=$(printf '%s\n' "$SEG_F" | grep -cFx "First: $PLAYER_NAME" || true)
echo "  firstOpenedBy newest segment (parsed): $SEG_F_HEADS block(s) of $EXP_FIRST expected; separators $SEG_F_SEPS; 'First: $PLAYER_NAME' lines $SEG_F_FIRSTS"
[ "$SEG_F_HEADS" = "$EXP_FIRST" ] && [ "$SEG_F_SEPS" = "$EXP_FIRST" ] && [ "$SEG_F_FIRSTS" = "$EXP_FIRST" ] \
    || fail "firstOpenedBy $PLAYER_NAME segment is not exactly the $EXP_FIRST matching block(s): blocks=$SEG_F_HEADS separators=$SEG_F_SEPS first-lines=$SEG_F_FIRSTS (newest chat: $(ctl messages 16 | jq -c .chat))"
say "psu registry lastOpenedBy $PLAYER_NAME"
ctl wait 12 >/dev/null
replies
BLOCK_L=$(ctl messages 512 | jq -r --arg p "$PREFIX_LINE" '(.chat | reverse) as $c | (($c | reverse | index($p)) as $r | if $r == null then empty else ($c | length - 1 - $r) as $i | $c[$i:$i + 5][] end)')
echo "  lastOpenedBy block for $PREFIX_LINE (parsed from ctl messages):"
printf '%s\n' "$BLOCK_L" | sed 's/^/    /'
OBS_L_FIRST=$(printf '%s\n' "$BLOCK_L" | sed -n '2p')
OBS_L_LAST=$(printf '%s\n' "$BLOCK_L" | sed -n '4p')
OBS_L_LTICK=$(printf '%s\n' "$BLOCK_L" | sed -n '5p')
[ "$OBS_L_LAST" = "Last: $PLAYER_NAME" ] \
    || fail "lastOpenedBy $PLAYER_NAME answered the wrong last-access player: observed line '$OBS_L_LAST' under '$PREFIX_LINE' (block: $(printf '%s; ' $BLOCK_L)), expected 'Last: $PLAYER_NAME' (accessing player $PLAYER_NAME, units.txt line: $REG_LINE_V)"
[ "$OBS_L_FIRST" = "First: $PLAYER_NAME" ] \
    || fail "lastOpenedBy $PLAYER_NAME answered the wrong first-access player: observed line '$OBS_L_FIRST' under '$PREFIX_LINE' (block: $(printf '%s; ' $BLOCK_L)), expected 'First: $PLAYER_NAME'"
[ "$OBS_L_LTICK" = "$META_LTICK" ] \
    || fail "lastOpenedBy $PLAYER_NAME last-access tick '$OBS_L_LTICK' differs from units.txt '$META_LTICK' under '$PREFIX_LINE': '$REG_LINE_V'"
SEG_L=$(ctl messages 512 | jq -r --argjson n "$((EXP_LAST * 6))" '.chat | reverse | .[length - $n:][]')
SEG_L_HEADS=$(printf '%s\n' "$SEG_L" | grep -cE '^[0-9a-f]{8}\.\.\.$' || true)
SEG_L_SEPS=$(printf '%s\n' "$SEG_L" | grep -cFx "$SEP_LINE" || true)
SEG_L_LASTS=$(printf '%s\n' "$SEG_L" | grep -cFx "Last: $PLAYER_NAME" || true)
echo "  lastOpenedBy newest segment (parsed): $SEG_L_HEADS block(s) of $EXP_LAST expected; separators $SEG_L_SEPS; 'Last: $PLAYER_NAME' lines $SEG_L_LASTS"
[ "$SEG_L_HEADS" = "$EXP_LAST" ] && [ "$SEG_L_SEPS" = "$EXP_LAST" ] && [ "$SEG_L_LASTS" = "$EXP_LAST" ] \
    || fail "lastOpenedBy $PLAYER_NAME segment is not exactly the $EXP_LAST matching block(s): blocks=$SEG_L_HEADS separators=$SEG_L_SEPS last-lines=$SEG_L_LASTS (newest chat: $(ctl messages 16 | jq -c .chat))"
EMPTY_BEFORE=$(ctl messages 512 | jq '[.chat[] | select(. == "[ ]")] | length')
say "psu registry firstOpenedBy NoSuchPlayer999"
ctl wait 12 >/dev/null
EMPTIES_AFTER=$(ctl messages 512 | jq '[.chat[] | select(. == "[ ]")] | length')
LAST_LINE=$(ctl messages 16 | jq -r '.chat | first')
echo "  non-matching firstOpenedBy reply (parsed): newest chat line '$LAST_LINE'; '[ ]' replies in the 512 window $EMPTY_BEFORE -> $EMPTIES_AFTER"
[ "$LAST_LINE" = "[ ]" ] && [ "$EMPTIES_AFTER" = "$((EMPTY_BEFORE + 1))" ] \
    || fail "firstOpenedBy NoSuchPlayer999 did not answer exactly '[ ]': newest chat line '$LAST_LINE', '[ ]' replies $EMPTY_BEFORE -> $EMPTIES_AFTER (newest chat: $(ctl messages 16 | jq -c .chat))"
say "psu registry lastOpenedBy NoSuchPlayer999"
ctl wait 12 >/dev/null
LAST_LINE_L=$(ctl messages 16 | jq -r '.chat | first')
[ "$LAST_LINE_L" = "[ ]" ] \
    || fail "lastOpenedBy NoSuchPlayer999 did not answer exactly '[ ]': newest chat line '$LAST_LINE_L' (newest chat: $(ctl messages 16 | jq -c .chat))"
echo "regfilter PASS: /psu registry firstOpenedBy $PLAYER_NAME answered only the $EXP_FIRST matching block(s) (newest segment parsed: $SEG_F_HEADS blocks, every 'First: $PLAYER_NAME', D's block under '$PREFIX_LINE' lines '$OBS_F_FIRST'/'$OBS_F_LAST' exact against units.txt), lastOpenedBy answered only the $EXP_LAST matching block(s) symmetric exact (D's last tick $OBS_L_LTICK vs units.txt $META_LTICK), and both non-matching names answered '[ ]' exact as the newest chat line (parsed from ctl messages)"

echo "== W: tier-4 menu paging: the slots past the sixth row are reachable =="
# The pin caps one chest menu at six rows (54 slots), so a tier-4 unit's
# slots 54..63 are only reachable on a second page. The page is part of the
# open record, so the click mapping and every later in-place refresh keep it.
# 55 kinds are filled with real /psu put calls (the shipped insert path), so
# slot 54 is the 55th kind and the page-2 first cell is exactly that slot.
ctl close >/dev/null 2>&1 || true
ctl command "execute in minecraft:the_end run tp @s $X0.5 101 0.5 0 -90" >/dev/null
ctl wait 6 >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 2 >/dev/null
PAGE_UNIT=pocketstorage:psu_4
PAGE_ITEMS=(
    minecraft:white_wool minecraft:orange_wool minecraft:magenta_wool minecraft:light_blue_wool
    minecraft:yellow_wool minecraft:lime_wool minecraft:pink_wool minecraft:gray_wool
    minecraft:light_gray_wool minecraft:cyan_wool minecraft:purple_wool minecraft:blue_wool
    minecraft:brown_wool minecraft:green_wool minecraft:red_wool minecraft:black_wool
    minecraft:white_concrete minecraft:orange_concrete minecraft:magenta_concrete minecraft:light_blue_concrete
    minecraft:yellow_concrete minecraft:lime_concrete minecraft:pink_concrete minecraft:gray_concrete
    minecraft:light_gray_concrete minecraft:cyan_concrete minecraft:purple_concrete minecraft:blue_concrete
    minecraft:brown_concrete minecraft:green_concrete minecraft:red_concrete minecraft:black_concrete
    minecraft:terracotta minecraft:white_terracotta minecraft:orange_terracotta minecraft:yellow_terracotta
    minecraft:brown_terracotta minecraft:red_terracotta minecraft:light_gray_terracotta minecraft:black_terracotta
    minecraft:oak_planks minecraft:birch_planks minecraft:spruce_planks minecraft:jungle_planks
    minecraft:acacia_planks minecraft:dark_oak_planks minecraft:mangrove_planks minecraft:cherry_planks
    minecraft:stone minecraft:granite minecraft:diorite minecraft:andesite
    minecraft:glass minecraft:sand minecraft:dirt
)
PAGE_KINDS=${#PAGE_ITEMS[@]}
[ "$PAGE_KINDS" = 55 ] || fail "paging: the fill list is $PAGE_KINDS items, expected 55"
ctl command "item replace entity @s hotbar.0 with $PAGE_UNIT 1" >/dev/null
ctl wait 4 >/dev/null
ctl select 1 >/dev/null
ctl wait 2 >/dev/null
for item in "${PAGE_ITEMS[@]}"; do
    ctl command "give @s $item 1" >/dev/null
    ctl wait 2 >/dev/null
    say "psu put $item 1"
    ctl wait 6 >/dev/null
done
read_unit
[ "$HELD" = "$PAGE_UNIT" ] || fail "paging: the held item is '$HELD', expected $PAGE_UNIT"
[ "$KINDS" = "$PAGE_KINDS" ] || fail "paging: the tier-4 unit holds $KINDS kinds, expected $PAGE_KINDS"
SLOT0_BEFORE=$(unit_slot_count 0)
SLOT54_BEFORE=$(unit_slot_count 54)
[ "$SLOT0_BEFORE" = 1 ] && [ "$SLOT54_BEFORE" = 1 ] \
    || fail "paging: slots 0/54 hold $SLOT0_BEFORE/$SLOT54_BEFORE, expected 1/1"
echo "  the tier-4 unit holds $KINDS kinds; slot 0 ${PAGE_ITEMS[0]} x$SLOT0_BEFORE; slot 54 ${PAGE_ITEMS[54]} x$SLOT54_BEFORE"

say "psu open"
ctl wait 12 >/dev/null
MENU=$(ctl screen)
TITLE=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU")
echo "  page-1 title (parsed): $TITLE"
[ "$TITLE" = "$PAGE_UNIT: 55 of 64 kinds, 55 items (page 1/2)" ] \
    || fail "paging: page 1's title is '$TITLE', expected '$PAGE_UNIT: 55 of 64 kinds, 55 items (page 1/2)'"
CELL=$(jq -r '[.slots[]? | select(.slot >= 300) | .slot] | min' <<<"$MENU")
[ -n "$CELL" ] || fail "paging: no unit cell in the page-1 menu: $(jq -c '{screen, rows: [.slots[]? | select(.slot >= 300)]}' <<<"$MENU")"
P1_FIRST=$(jq -r --argjson c "$CELL" '[.slots[]? | select(.slot == $c) | .item] | first // ""' <<<"$MENU")
P1_LAST=$(jq -r --argjson c "$((CELL + 53))" '[.slots[]? | select(.slot == $c) | .item] | first // ""' <<<"$MENU")
[ "$P1_FIRST" = "${PAGE_ITEMS[0]}" ] && [ "$P1_LAST" = "${PAGE_ITEMS[53]}" ] \
    || fail "paging: page 1 shows '$P1_FIRST'..'$P1_LAST', expected ${PAGE_ITEMS[0]}..${PAGE_ITEMS[53]}"
jq -e --arg item "${PAGE_ITEMS[54]}" '[.slots[]? | select(.slot >= 300 and .item == $item)] | length == 0' <<<"$MENU" >/dev/null \
    || fail "paging: page 1 already shows slot 54's ${PAGE_ITEMS[54]}"

say "psu page 2"
ctl wait 12 >/dev/null
MENU2=$(ctl screen)
TITLE2=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU2")
echo "  page-2 title (parsed): $TITLE2"
[ "$TITLE2" = "$PAGE_UNIT: 55 of 64 kinds, 55 items (page 2/2)" ] \
    || fail "paging: page 2's title is '$TITLE2', expected '$PAGE_UNIT: 55 of 64 kinds, 55 items (page 2/2)'"
P2_FIRST=$(jq -r --argjson c "$CELL" '[.slots[]? | select(.slot == $c) | .item] | first // ""' <<<"$MENU2")
[ "$P2_FIRST" = "${PAGE_ITEMS[54]}" ] \
    || fail "paging: page 2's first cell shows '$P2_FIRST', expected slot 54's ${PAGE_ITEMS[54]}"

# A padding cell (page-2 index 10, past the tier's 64 slots) moves nothing.
ctl click-slot "$((CELL + 10))" >/dev/null
ctl wait 8 >/dev/null
MENU3=$(ctl screen)
TITLE3=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU3")
[ "$TITLE3" = "$TITLE2" ] \
    || fail "paging: a click on a padding cell changed the title: '$TITLE3' != '$TITLE2'"
read_unit
SLOT54_PAD=$(unit_slot_count 54)
[ "$SLOT54_PAD" = "$SLOT54_BEFORE" ] \
    || fail "paging: a click on a padding cell moved unit slot 54 ($SLOT54_BEFORE -> $SLOT54_PAD)"

# The real page-2 first cell is unit slot 54: one click withdraws its stack.
ctl click-slot "$CELL" >/dev/null
ctl wait 8 >/dev/null
MENU4=$(ctl screen)
TITLE4=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU4")
echo "  still-open title after the page-2 click (parsed): $TITLE4"
[ "$TITLE4" = "$PAGE_UNIT: 54 of 64 kinds, 54 items (page 2/2)" ] \
    || fail "paging: the still-open page-2 title after the click is '$TITLE4', expected '$PAGE_UNIT: 54 of 64 kinds, 54 items (page 2/2)'"
read_unit
SLOT54_AFTER=$(unit_slot_count 54)
SLOT0_AFTER=$(unit_slot_count 0)
if [ "$PAGE_SELFTEST" = 1 ]; then
    echo "(page-selftest: asserting slot 54 still holds its item)"
    [ "$SLOT54_AFTER" = "$SLOT54_BEFORE" ] \
        || fail "page-selftest: slot 54 holds ${SLOT54_AFTER:-nothing} after the page-2 click, the flipped expectation fails as it must"
fi
[ "$SLOT54_AFTER" = 0 ] \
    || fail "paging: unit slot 54 still holds $SLOT54_AFTER after clicking its page-2 cell, expected the stack withdrawn"
[ "$SLOT0_AFTER" = "$SLOT0_BEFORE" ] \
    || fail "paging: unit slot 0 changed ($SLOT0_BEFORE -> $SLOT0_AFTER) by a click on page 2's first cell"

# The page survives the click's in-place refresh: a turn back shows page 1.
say "psu page 1"
ctl wait 12 >/dev/null
MENU5=$(ctl screen)
TITLE5=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU5")
[ "$TITLE5" = "$PAGE_UNIT: 54 of 64 kinds, 54 items (page 1/2)" ] \
    || fail "paging: turning back to page 1 titled '$TITLE5', expected '$PAGE_UNIT: 54 of 64 kinds, 54 items (page 1/2)'"

# Out-of-range pages are refused with a parsed line, not a silent no-op.
say "psu page 3"
ctl wait 12 >/dev/null
PAGE_REFUSAL=$(ctl messages 16 | jq -r '.chat[]' | grep -m1 -Fx "Page 3 is out of range (1 to 2)." || true)
[ -n "$PAGE_REFUSAL" ] \
    || fail "paging: /psu page 3 drew no 'Page 3 is out of range (1 to 2).' refusal: $(ctl messages 16 | jq -c .chat)"
ctl close >/dev/null
ctl wait 6 >/dev/null
echo "paging PASS: a tier-4 unit filled with 55 kinds pages its menu (page 1 shows slots 0..53, page 2 slots 54..63), a click on page 2's first cell withdrew slot 54's stack while slot 0 stayed untouched, a padding click moved nothing, the title followed in place, and an out-of-range page was refused"

echo "== X: drag clicks over the unit menu distribute the cursor stack =="
# The pin's native menus receive every QUICK_CRAFT step (ClickType 5: a start,
# one add per hovered slot, an end), and `ctl drag-at` drives the real client
# drag state machine (press at the first point, move through the others,
# release at the last). The unit's cells are synthetic, so the mod itself
# distributes: vanilla's even split (or one item per slot on a right drag),
# each slot capped by its room and by what the cursor has left. The menu is a
# chest screen, so cell centres are computed from the survival inventory
# screen's parsed slot-0 widget (the same 176-wide, truncated panel; a one-row
# chest is 132 tall where the inventory is 166, so its top is 17 lower and
# cell row 0's centre is oy+43 = parsed slot-0 y - 99), and the points are
# validated in game by a single-point drag round trip before the real drag.
ctl close >/dev/null 2>&1 || true
ctl command "execute in minecraft:the_end run tp @s $X0.5 101 0.5 0 -90" >/dev/null
ctl wait 6 >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 2 >/dev/null
ctl command "gamemode survival @s" >/dev/null
ctl wait 6 >/dev/null
hold_unit
ctl command "give @s minecraft:cobblestone 250" >/dev/null
ctl command "give @s minecraft:dirt 7" >/dev/null
ctl command "give @s minecraft:stone 5" >/dev/null
ctl wait 4 >/dev/null
say "psu put minecraft:cobblestone 250"
ctl wait 8 >/dev/null
say "psu put minecraft:dirt 7"
ctl wait 8 >/dev/null
say "psu put minecraft:stone 5"
ctl wait 8 >/dev/null
read_unit
[ "${S0_COUNT:-}" = 250 ] && [ "${S1_COUNT:-}" = 7 ] && [ "${S2_COUNT:-}" = 5 ] \
    || fail "drag: the fixture unit holds ${S0_COUNT:-0}/${S1_COUNT:-0}/${S2_COUNT:-0}, expected 250/7/5"

# Calibrate the chest screen's cell centres from the inventory screen's
# parsed slot-0 widget (its x is ox+8, its y oy+142).
ctl open-inventory >/dev/null
ctl wait 12 >/dev/null
UI_X=$(ctl ui)
CAL_X=$(jq -r '.widgets[]? | select(.id == "slot-0") | (.bounds | if type == "array" then .[0] else .x end)' <<<"$UI_X")
CAL_Y=$(jq -r '.widgets[]? | select(.id == "slot-0") | (.bounds | if type == "array" then .[1] else .y end)' <<<"$UI_X")
echo "  inventory slot-0 bounds origin (parsed): $CAL_X $CAL_Y"
[ -n "$CAL_X" ] && [ -n "$CAL_Y" ] && [ "$CAL_X" != null ] && [ "$CAL_Y" != null ] \
    || fail "no parsed slot-0 widget bounds in the inventory: $(jq -c '[.widgets[]? | select(.id | startswith("slot-")) | {id, bounds}] | .[0:4]' <<<"$UI_X")"
ctl close >/dev/null
ctl wait 8 >/dev/null
cell_x() { jq -rn --argjson x "$CAL_X" --argjson c "$1" '$x + 8 + 18 * $c | floor'; }
cell_y() { jq -rn --argjson y "$CAL_Y" --argjson r "$1" '$y - 99 + 18 * $r | floor'; }

say "psu open"
ctl wait 12 >/dev/null
MENU=$(ctl screen)
jq -e '.screen == "container"' <<<"$MENU" >/dev/null \
    || fail "drag: /psu open did not open a container menu: $(jq -c '{screen, title: [.title[]?.text]}' <<<"$MENU")"
TITLE=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU")
[ "$TITLE" = "$UNIT: 3 of $SLOTS kinds, 262 items" ] \
    || fail "drag: the menu title is '$TITLE', expected '$UNIT: 3 of $SLOTS kinds, 262 items'"
CELLS=$(jq -r '[.slots[]? | select(.slot >= 300) | .slot] | length' <<<"$MENU")
[ "$CELLS" = 9 ] || fail "drag: the tier-1 menu shows $CELLS unit cells, expected 9 (8 slots + padding)"

# The computed points are validated in game first: one point is a plain
# click, so a single-point drag on cell 2 withdraws its 5 stone and the next
# one puts them back. A wrong arithmetic would move nothing here.
PX=$(cell_x 2)
PY=$(cell_y 0)
echo "  cell-2 centre (computed): $PX $PY"
ctl drag-at "$PX" "$PY" >/dev/null
ctl wait 8 >/dev/null
CARRIED=$(ctl screen | jq -c '(.carried // .cursor // null)')
echo "  carried after the validation click (parsed): $CARRIED"
[ "$(jq -r '.item // ""' <<<"$CARRIED")" = "minecraft:stone" ] \
    && [ "$(jq -r '.count // 0' <<<"$CARRIED")" = 5 ] \
    || fail "the computed cell-2 point $PX $PY did not withdraw the 5 stone: carried $CARRIED"
ctl drag-at "$PX" "$PY" >/dev/null
ctl wait 8 >/dev/null
CARRIED=$(ctl screen | jq -c '(.carried // .cursor // null)')
[ "$CARRIED" = null ] || fail "the validation deposit left $CARRIED on the cursor, expected empty"
read_unit
[ "${S2_COUNT:-}" = 5 ] || fail "the validation round trip lost stone: slot 2 holds ${S2_COUNT:-nothing}, expected 5"
echo "  the single-point drag round trip put the 5 stone back: the computed points are the cells"

# Load a 64-cobblestone cursor from a player slot of the same menu.
ctl command "give @s minecraft:cobblestone 64" >/dev/null
ctl wait 4 >/dev/null
MENU=$(ctl screen)
PSLOT=$(jq -r '[.slots[]? | select(.slot < 300 and .item == "minecraft:cobblestone" and .count == 64) | .slot] | first // empty' <<<"$MENU")
[ -n "$PSLOT" ] || fail "no 64-cobblestone player slot in the menu: $(jq -c '[.slots[]? | select(.slot < 300 and .item != null)] | .[0:6]' <<<"$MENU")"
ctl click-slot "$PSLOT" >/dev/null
ctl wait 8 >/dev/null
CARRIED=$(ctl screen | jq -c '(.carried // .cursor // null)')
echo "  carried after picking the 64-cobblestone player slot up (parsed): $CARRIED"
[ "$(jq -r '.item // ""' <<<"$CARRIED")" = "minecraft:cobblestone" ] \
    && [ "$(jq -r '.count // 0' <<<"$CARRIED")" = 64 ] \
    || fail "the cursor does not hold 64 cobblestone before the drag: $CARRIED"

# The drag: press on cell 0 (matching, 250/255), cross cell 4 (empty), release.
D0X=$(cell_x 0); D0Y=$(cell_y 0); D1X=$(cell_x 4); D1Y=$(cell_y 0)
echo "  drag points (computed): $D0X $D0Y -> $D1X $D1Y"
ctl drag-at "$D0X" "$D0Y" "$D1X" "$D1Y" >/dev/null
ctl wait 12 >/dev/null
MENU=$(ctl screen)
TITLE=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU")
CARRIED=$(jq -c '(.carried // .cursor // null)' <<<"$MENU")
echo "  after the drag: title '$TITLE', carried $CARRIED"
[ "$TITLE" = "$UNIT: 4 of $SLOTS kinds, 299 items" ] \
    || fail "drag: the still-open title after the drag is '$TITLE', expected '$UNIT: 4 of $SLOTS kinds, 299 items' (250+7+5 + the 37 deposited)"
[ "$(jq -r '.count // 0' <<<"$CARRIED")" = 27 ] \
    || fail "drag: the cursor holds $(jq -r '.count // 0' <<<"$CARRIED") after the drag, expected 27 (64 - 37 deposited)"
# Fresh parse of every slot (the component lists filled slots in order).
read_drag() {
    unset S0_SLOT S0_ITEM S0_COUNT S1_SLOT S1_ITEM S1_COUNT S2_SLOT S2_ITEM S2_COUNT S3_SLOT S3_ITEM S3_COUNT S4_SLOT S4_ITEM S4_COUNT S5_SLOT S5_ITEM S5_COUNT S6_SLOT S6_ITEM S6_COUNT S7_SLOT S7_ITEM S7_COUNT
    eval "$(ctl inventory | python3 "$PORT/tools/unit_state.py")"
}
count_at() {
    local i var
    for i in 0 1 2 3 4 5 6 7; do
        var="S${i}_SLOT"
        [ "${!var:-}" = "$1" ] || continue
        var="S${i}_COUNT"
        printf '%s' "${!var}"
        return 0
    done
    printf '0'
}
read_drag
D_S0=$(count_at 0); D_S1=$(count_at 1); D_S2=$(count_at 2); D_S4=$(count_at 4); D_S5=$(count_at 5)
echo "  the unit after the drag: slot0 $D_S0, slot1 $D_S1, slot2 $D_S2, slot4 $D_S4, slot5 $D_S5"
[ "$D_S0" = 255 ] || fail "drag: slot 0 holds ${D_S0:-nothing} cobblestone after the drag, expected 255 (250 + its 5 room)"
[ "$D_S1" = 7 ] || fail "drag: the untouched dirt slot changed to ${D_S1:-nothing}, expected 7"
[ "$D_S2" = 5 ] || fail "drag: the untouched stone slot changed to ${D_S2:-nothing}, expected 5"
[ "$D_S5" = 0 ] || fail "drag: the undragged cell 5 took $D_S5 cobblestone, expected 0"
if [ "$DRAG_SELFTEST" = 1 ]; then
    echo "(drag-selftest: asserting slot 4 holds 999) (selftest: must fail)"
    [ "$D_S4" = 999 ] || fail "drag-selftest: slot 4 holds ${D_S4:-nothing} after the drag, expected 999 (selftest: must fail)"
fi
[ "$D_S4" = 32 ] || fail "drag: slot 4 holds ${D_S4:-nothing} after the drag, expected 32 (the empty slot's half of 64)"
DRAG_TOTAL=$((D_S0 - 250 + D_S4))
echo "  deposited arithmetic: (255 - 250) + 32 = $DRAG_TOTAL, cursor 64 - $DRAG_TOTAL = $((64 - DRAG_TOTAL))"
[ $((64 - DRAG_TOTAL)) = 27 ] || fail "the deposited total $DRAG_TOTAL does not account for the cursor drop (64 -> 27)"
DRAG_SHOT=${PSU_DRAG_PNG:-${SHOT_DIR:-/tmp/opencode}/pocketstorage-drag.png}
mkdir -p "$(dirname "$DRAG_SHOT")"
ctl screenshot "$DRAG_SHOT" >/dev/null 2>&1 || echo "  (the drag screenshot did not run)"
echo "  drag screenshot: $DRAG_SHOT"
ctl close >/dev/null
ctl wait 6 >/dev/null
echo "drag PASS: with a 64-cobblestone cursor a left drag across the matching 250/255 cell and an empty cell deposited exactly 5 and 32 (the parsed component 255 and a new 32-entry), the cursor dropped 64 -> 27 by exactly the deposited total, untouched slots kept 7 dirt and 5 stone, the still-open title read 4 of 8 kinds, 299 items, and the single-point validation round trip proved the computed cell points"

echo "== X2: a drag crossing a player inventory cell fills the unit and the player cell =="
# The same drag, but its second point is one of the player's own menu cells.
# Vanilla splits the 64 cursor over both collected slots (32 each): the unit
# takes only its 5 room into slot 0, the player cell takes its 32 through the
# real menu slot, and 64 - 5 - 32 = 27 stay on the cursor. Nothing is voided:
# the player cell's place caps the write at its own stack limit.
ctl close >/dev/null 2>&1 || true
ctl command "execute in minecraft:the_end run tp @s $X0.5 101 0.5 0 -90" >/dev/null
ctl wait 6 >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 2 >/dev/null
ctl command "gamemode survival @s" >/dev/null
ctl wait 6 >/dev/null
hold_unit
ctl command "give @s minecraft:cobblestone 250" >/dev/null
ctl command "give @s minecraft:dirt 7" >/dev/null
ctl command "give @s minecraft:stone 5" >/dev/null
ctl wait 4 >/dev/null
say "psu put minecraft:cobblestone 250"
ctl wait 8 >/dev/null
say "psu put minecraft:dirt 7"
ctl wait 8 >/dev/null
say "psu put minecraft:stone 5"
ctl wait 8 >/dev/null
read_unit
[ "${S0_COUNT:-}" = 250 ] && [ "${S1_COUNT:-}" = 7 ] && [ "${S2_COUNT:-}" = 5 ] \
    || fail "dragplayer: the fixture unit holds ${S0_COUNT:-0}/${S1_COUNT:-0}/${S2_COUNT:-0}, expected 250/7/5"
say "psu open"
ctl wait 12 >/dev/null
MENU=$(ctl screen)
jq -e '.screen == "container"' <<<"$MENU" >/dev/null \
    || fail "dragplayer: /psu open did not open a container menu: $(jq -c '{screen, title: [.title[]?.text]}' <<<"$MENU")"
CELLS=$(jq -r '[.slots[]? | select(.slot >= 300) | .slot] | length' <<<"$MENU")
ROWS=$(( (CELLS + 8) / 9 ))
[ "$ROWS" -ge 1 ] || fail "dragplayer: no unit cells in the menu"
# A 64-cobblestone cursor, picked up from a player cell of the same menu.
ctl command "give @s minecraft:cobblestone 64" >/dev/null
ctl wait 4 >/dev/null
MENU=$(ctl screen)
SRC=$(jq -r '[.slots[]? | select(.slot < 300 and .item == "minecraft:cobblestone" and .count == 64) | .slot] | first // empty' <<<"$MENU")
[ -n "$SRC" ] || fail "dragplayer: no 64-cobblestone player slot in the menu: $(jq -c '[.slots[]? | select(.slot < 300 and (.item // null) != null)] | .[0:6]' <<<"$MENU")"
ctl click-slot "$SRC" >/dev/null
ctl wait 8 >/dev/null
CARRIED=$(ctl screen | jq -c '(.carried // .cursor // null)')
echo "  carried after picking the 64-cobblestone player slot up (parsed): $CARRIED"
[ "$(jq -r '.item // ""' <<<"$CARRIED")" = "minecraft:cobblestone" ] \
    && [ "$(jq -r '.count // 0' <<<"$CARRIED")" = 64 ] \
    || fail "dragplayer: the cursor does not hold 64 cobblestone before the drag: $CARRIED"
# An empty player cell of the same menu (its `.slot` is the inventory index).
EMPTY=$(ctl screen | jq -r '[.slots[]? | select(.slot < 300 and (.item // null) == null) | .slot] | first // empty')
[ -n "$EMPTY" ] || fail "dragplayer: no empty player cell in the menu"
# Its centre, from the parsed inventory slot-0 origin: 18 px cells; the player
# inventory grid sits at y 84+shift (hotbar 142+shift) inside the chest panel,
# shift = 1 + (rows - 3) * 18, and the chest panel's top is 26 - 9*rows below
# the inventory panel's (both centred: 166 vs 114+18*rows tall).
if [ "$EMPTY" -lt 9 ]; then
    COL=$EMPTY
    OFF_Y=$(( -19 + 9 * ROWS ))
else
    COL=$(( (EMPTY - 9) % 9 ))
    OFF_Y=$(( -77 + 9 * ROWS + 18 * ((EMPTY - 9) / 9) ))
fi
PX=$(jq -rn --argjson x "$CAL_X" --argjson c "$COL" '$x + 8 + 18 * $c | floor')
PY=$(jq -rn --argjson y "$CAL_Y" --argjson o "$OFF_Y" '$y + $o | floor')
echo "  player cell $EMPTY centre (computed): $PX $PY"
D0X=$(cell_x 0); D0Y=$(cell_y 0)
echo "  drag points (computed): $D0X $D0Y -> $PX $PY"
ctl drag-at "$D0X" "$D0Y" "$PX" "$PY" >/dev/null
ctl wait 12 >/dev/null
MENU=$(ctl screen)
TITLE=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU")
CARRIED=$(jq -c '(.carried // .cursor // null)' <<<"$MENU")
P_COUNT=$(jq -r --argjson cell "$EMPTY" '[.slots[]? | select(.slot == $cell) | .count] | first // 0' <<<"$MENU")
echo "  after the drag: title '$TITLE', carried $CARRIED, player cell $EMPTY holds $P_COUNT"
[ "$TITLE" = "$UNIT: 3 of $SLOTS kinds, 267 items" ] \
    || fail "dragplayer: the still-open title after the drag is '$TITLE', expected '$UNIT: 3 of $SLOTS kinds, 267 items' (262 + the unit's 5)"
[ "$(jq -r '.count // 0' <<<"$CARRIED")" = 27 ] \
    || fail "dragplayer: the cursor holds $(jq -r '.count // 0' <<<"$CARRIED") after the drag, expected 27 (64 - 5 - 32)"
read_drag
D_S0=$(count_at 0)
[ "$D_S0" = 255 ] || fail "dragplayer: slot 0 holds ${D_S0:-nothing} after the drag, expected 255 (250 + its 5 room)"
if [ "$DRAGPLAYER_SELFTEST" = 1 ]; then
    echo "(dragplayer-selftest: asserting the player cell holds 999) (selftest: must fail)"
    [ "$P_COUNT" = 999 ] || fail "dragplayer-selftest: the player cell holds $P_COUNT after the drag, expected 999 (selftest: must fail)"
fi
[ "$P_COUNT" = 32 ] || fail "dragplayer: the player cell holds $P_COUNT after the drag, expected 32 (its even share of 64)"
echo "dragplayer PASS: with a 64-cobblestone cursor a left drag across the matching 250/255 unit cell and an empty player cell gave the unit exactly its 5 room (parsed component 255) and the player cell its 32 even share (parsed 32), the cursor dropped 64 -> 27 by exactly both deposits, and the still-open title read 3 of 8 kinds, 267 items"
ctl close >/dev/null
ctl wait 6 >/dev/null

echo "== X3: right drags put one item into each dragged cell =="
# A right drag is vanilla's single-item distribution: every collected slot
# takes exactly one item (quick_craft_count kind 1), capped by its room and by
# what the cursor has left. The fixture is X's (250/7/5 in slots 0/1/2); the
# first drag serves cell 0 (matching, 5 room) and cell 4 (empty), the second
# serves cell 0 and one empty player menu cell.
ctl close >/dev/null 2>&1 || true
ctl command "execute in minecraft:the_end run tp @s $X0.5 101 0.5 0 -90" >/dev/null
ctl wait 6 >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 2 >/dev/null
ctl command "gamemode survival @s" >/dev/null
ctl wait 6 >/dev/null
hold_unit
ctl command "give @s minecraft:cobblestone 250" >/dev/null
ctl command "give @s minecraft:dirt 7" >/dev/null
ctl command "give @s minecraft:stone 5" >/dev/null
ctl wait 4 >/dev/null
say "psu put minecraft:cobblestone 250"
ctl wait 8 >/dev/null
say "psu put minecraft:dirt 7"
ctl wait 8 >/dev/null
say "psu put minecraft:stone 5"
ctl wait 8 >/dev/null
read_unit
[ "${S0_COUNT:-}" = 250 ] && [ "${S1_COUNT:-}" = 7 ] && [ "${S2_COUNT:-}" = 5 ] \
    || fail "dragsingle: the fixture unit holds ${S0_COUNT:-0}/${S1_COUNT:-0}/${S2_COUNT:-0}, expected 250/7/5"
say "psu open"
ctl wait 12 >/dev/null
MENU=$(ctl screen)
jq -e '.screen == "container"' <<<"$MENU" >/dev/null \
    || fail "dragsingle: /psu open did not open a container menu: $(jq -c '{screen, title: [.title[]?.text]}' <<<"$MENU")"
CELLS=$(jq -r '[.slots[]? | select(.slot >= 300) | .slot] | length' <<<"$MENU")
ROWS=$(( (CELLS + 8) / 9 ))
[ "$ROWS" -ge 1 ] || fail "dragsingle: no unit cells in the menu"
# A 64-cobblestone cursor, picked up from a player cell of the same menu.
ctl command "give @s minecraft:cobblestone 64" >/dev/null
ctl wait 4 >/dev/null
MENU=$(ctl screen)
SRC=$(jq -r '[.slots[]? | select(.slot < 300 and .item == "minecraft:cobblestone" and .count == 64) | .slot] | first // empty' <<<"$MENU")
[ -n "$SRC" ] || fail "dragsingle: no 64-cobblestone player slot in the menu: $(jq -c '[.slots[]? | select(.slot < 300 and (.item // null) != null)] | .[0:6]' <<<"$MENU")"
ctl click-slot "$SRC" >/dev/null
ctl wait 8 >/dev/null
CARRIED=$(ctl screen | jq -c '(.carried // .cursor // null)')
echo "  carried after picking the 64-cobblestone player slot up (parsed): $CARRIED"
[ "$(jq -r '.item // ""' <<<"$CARRIED")" = "minecraft:cobblestone" ] \
    && [ "$(jq -r '.count // 0' <<<"$CARRIED")" = 64 ] \
    || fail "dragsingle: the cursor does not hold 64 cobblestone before the right drag: $CARRIED"
# The right drag: press on cell 0 (matching, 250/255), cross cell 4 (empty), release.
D0X=$(cell_x 0); D0Y=$(cell_y 0); D1X=$(cell_x 4); D1Y=$(cell_y 0)
echo "  right-drag points (computed): $D0X $D0Y -> $D1X $D1Y"
ctl drag-at right "$D0X" "$D0Y" "$D1X" "$D1Y" >/dev/null
ctl wait 12 >/dev/null
MENU=$(ctl screen)
TITLE=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU")
CARRIED=$(jq -c '(.carried // .cursor // null)' <<<"$MENU")
echo "  after the right drag: title '$TITLE', carried $CARRIED"
[ "$TITLE" = "$UNIT: 4 of $SLOTS kinds, 264 items" ] \
    || fail "dragsingle: the still-open title after the right drag is '$TITLE', expected '$UNIT: 4 of $SLOTS kinds, 264 items' (262 + one in each of two cells)"
[ "$(jq -r '.count // 0' <<<"$CARRIED")" = 62 ] \
    || fail "dragsingle: the cursor holds $(jq -r '.count // 0' <<<"$CARRIED") after the right drag, expected 62 (64 - 2 deposited)"
read_drag
D3_S0=$(count_at 0); D3_S1=$(count_at 1); D3_S2=$(count_at 2); D3_S4=$(count_at 4); D3_S5=$(count_at 5)
echo "  the unit after the right drag: slot0 $D3_S0, slot1 $D3_S1, slot2 $D3_S2, slot4 $D3_S4, slot5 $D3_S5"
[ "$D3_S1" = 7 ] || fail "dragsingle: the untouched dirt slot changed to ${D3_S1:-nothing}, expected 7"
[ "$D3_S2" = 5 ] || fail "dragsingle: the untouched stone slot changed to ${D3_S2:-nothing}, expected 5"
[ "$D3_S5" = 0 ] || fail "dragsingle: the undragged cell 5 took $D3_S5 cobblestone, expected 0"
DS_TOTAL=$((D3_S0 - 250 + D3_S4))
echo "  deposited arithmetic: (251 - 250) + 1 = $DS_TOTAL, cursor 64 - $DS_TOTAL = $((64 - DS_TOTAL))"
if [ "$DRAGSINGLE_SELFTEST" = 1 ]; then
    echo "(dragsingle-selftest: asserting the deposited total is 999) (selftest: must fail)"
    [ "$DS_TOTAL" = 999 ] || fail "dragsingle-selftest: the deposited total is $DS_TOTAL after the right drag, expected 999 (selftest: must fail)"
fi
[ "$D3_S0" = 251 ] || fail "dragsingle: slot 0 holds ${D3_S0:-nothing} after the right drag, expected 251 (250 + one)"
[ "$D3_S4" = 1 ] || fail "dragsingle: slot 4 holds ${D3_S4:-nothing} after the right drag, expected 1 (one item)"
[ $((64 - DS_TOTAL)) = 62 ] || fail "the deposited total $DS_TOTAL does not account for the cursor drop (64 -> 62)"
# The second right drag crosses one unit cell and one empty player menu cell.
# The player cell is a hotbar one: that row's centre formula is the branch X2
# proved in game.
EMPTY=$(ctl screen | jq -r '[.slots[]? | select(.slot < 9 and (.item // null) == null) | .slot] | first // empty')
[ -n "$EMPTY" ] || fail "dragsingle: no empty player cell in the menu"
if [ "$EMPTY" -lt 9 ]; then
    COL=$EMPTY
    OFF_Y=$(( -19 + 9 * ROWS ))
else
    COL=$(( (EMPTY - 9) % 9 ))
    OFF_Y=$(( -77 + 9 * ROWS + 18 * ((EMPTY - 9) / 9) ))
fi
PX=$(jq -rn --argjson x "$CAL_X" --argjson c "$COL" '$x + 8 + 18 * $c | floor')
PY=$(jq -rn --argjson y "$CAL_Y" --argjson o "$OFF_Y" '$y + $o | floor')
echo "  player cell $EMPTY centre (computed): $PX $PY"
D0X=$(cell_x 0); D0Y=$(cell_y 0)
echo "  right-drag points (computed): $D0X $D0Y -> $PX $PY"
ctl drag-at right "$D0X" "$D0Y" "$PX" "$PY" >/dev/null
ctl wait 12 >/dev/null
MENU=$(ctl screen)
TITLE=$(jq -r '[.title[]?.text] | join("")' <<<"$MENU")
CARRIED=$(jq -c '(.carried // .cursor // null)' <<<"$MENU")
P_COUNT=$(jq -r --argjson cell "$EMPTY" '[.slots[]? | select(.slot == $cell) | .count] | first // 0' <<<"$MENU")
echo "  after the unit+player right drag: title '$TITLE', carried $CARRIED, player cell $EMPTY holds $P_COUNT"
[ "$TITLE" = "$UNIT: 4 of $SLOTS kinds, 265 items" ] \
    || fail "dragsingle: the still-open title after the unit+player right drag is '$TITLE', expected '$UNIT: 4 of $SLOTS kinds, 265 items' (264 + the unit's one)"
[ "$(jq -r '.count // 0' <<<"$CARRIED")" = 60 ] \
    || fail "dragsingle: the cursor holds $(jq -r '.count // 0' <<<"$CARRIED") after the unit+player right drag, expected 60 (62 - 2 deposited)"
read_drag
D4_S0=$(count_at 0)
[ "$D4_S0" = 252 ] || fail "dragsingle: slot 0 holds ${D4_S0:-nothing} after the second right drag, expected 252 (251 + one)"
[ "$P_COUNT" = 1 ] || fail "dragsingle: the player cell holds $P_COUNT after the right drag, expected 1 (one item)"
DRAGSINGLE_SHOT=${PSU_DRAGSINGLE_PNG:-${SHOT_DIR:-/tmp/opencode}/pocketstorage-dragsingle.png}
mkdir -p "$(dirname "$DRAGSINGLE_SHOT")"
ctl screenshot "$DRAGSINGLE_SHOT" >/dev/null 2>&1 || echo "  (the right-drag screenshot did not run)"
echo "  right-drag screenshot: $DRAGSINGLE_SHOT"
ctl close >/dev/null
ctl wait 6 >/dev/null
echo "dragsingle PASS: with a 64-cobblestone cursor a right drag across the matching 250/255 cell and an empty cell put exactly one item into each (the parsed component 251 and a new 1-entry), the cursor dropped 64 -> 62 by exactly those 2, untouched slots kept 7 dirt and 5 stone, and the still-open title read 4 of 8 kinds, 264 items; a second right drag over one unit cell and one empty player cell gave the unit one more (252) and the player cell one through its real menu slot, the cursor 62 -> 60 and the still-open title 4 of 8 kinds, 265 items"

echo "PASS: the unit registers and holds nothing, reports 8 kinds of 255, fills one slot to exactly 255 and refuses the other 45, takes a second kind in the next slot, deposits all but one of each kind into a chest (254 + 9), withdraws exactly the kinds it holds (the chest's dirt stays), a plain diamond deposits nothing, a locked chest refuses both transfers, both the drop/pickup and the relaunch keep 255 diamonds and 10 cobblestone, the unit's menu opens by command and by plain use with its exact title and kinds, one stack withdraws (255 to 191) and deposits back (191 to 255) through menu clicks with the inventory exact at both ends, the carried tier-1 recipe crafts in a table, and the jar's gold/diamond/nether-star upgrades make tiers 2, 3 and 4 each keeping the unit's 30 diamonds while a tier-4 unit in the tier-2 pattern makes nothing, and pickup absorption takes a dropped 64 into a 250/255 diamond slot as 255 with the ground entity gone and 59 voided while a kind the unit does not hold is never absorbed, and the tooltip draws tier 1's exact capacity line with both sneak-click hints over the unit slot under Shift (neither over a plain diamond, only the press-Shift prompt without it), and each unit carries its own uuid minted on first inventory tick, distinct per unit and preserved across ticks, drop/pickup and the upgrades, shown as ID: <first 8> under advanced tooltips over the unit and never over a plain diamond, and /psu open <uuid> opens the carried unit it names (the second unit's exact title and slot while the held first unit is untouched) while an unknown uuid is refused with no menu, and a click in that by-uuid menu moves the named second unit only (its cobblestone stack out, the held first unit byte-identical) with /psu list <uuid> answering its exact post-click totals and refusing an unknown uuid, and a click that moves items re-titles the still-open by-uuid menu in place (withdraw to 1 kind, 5 items and deposit back to 2 kinds, 12 items, both read parsed without closing, the withdrawn stack staying on the cursor and the held first unit byte-identical, and shift-clicking a unit slot gives its stack to the inventory (cobblestone out with the still-open title following, an empty-slot shift-click moving nothing, and the last kind out to an empty unit, the held first unit byte-identical throughout), and shift-clicking a player slot deposits what fits into the unit with the remainder staying in that slot (250/255 topped up by exactly 5 of a 64-stack with 59 left behind, a full slot taking nothing whole, the held first unit byte-identical throughout), and shift-clicking a player stack into a dirt-only unit deposits the whole stack into its first empty slot (64 cobblestone into its first empty slot beside the dirt, clicked slot emptied, title following, held unit untouched), and the world registry records each minted unit's location (parsed from its units.txt dropped line) and /psu recover <uuid> gives the dropped unit back byte-identical with the ground entity gone while a carried or unknown uuid is refused parsed with no duplication, and the registry listing answers [ ] when empty while a minted-then-opened unit's line names its accessing player with both access ticks exact against units.txt, and the registry filters answer only the matching player's blocks for firstOpenedBy and lastOpenedBy (non-matching names answer [ ] exact) (parsed from ctl messages), and a left drag across a matching 250/255 cell and an empty cell deposits exactly the even shares (5 and 32, cursor 64 -> 27, untouched slots kept, still-open title followed) with the computed cell points validated in game first, and a left drag across a matching 250/255 unit cell and an empty player inventory cell gives the unit its 5 room while the player cell takes its 32 even share through its real menu slot (cursor 64 -> 27 by both, still-open title 267 items), the player-cell count inverted by the DRAGPLAYER selftest leg, and a right drag putting exactly one item into each dragged cell (the 250/255 cell to 251 and an empty cell to 1, cursor 64 -> 62, untouched slots kept, still-open title followed) with its deposited total inverted by the DRAGSINGLE selftest leg, and a second right drag over one unit cell and one empty player cell giving the unit one more and the player cell one through its real menu slot (cursor 62 -> 60, still-open title 265 items)"
