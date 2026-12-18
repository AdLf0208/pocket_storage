// Pocket Storage's pure rules: the tier table and one unit's slots.
//
// The numbers are the mod's own (`PSUTier.java` 1.2.5, repeated in its
// `README.MD`): tier 1 holds 8 kinds of item with up to 255 of each, tier 2
// 16 × 4095, tier 3 32 × 65535, tier 4 64 × 1048575. The insert, extract,
// deposit and withdraw arithmetic is upstream's `PSUItemHandler`: a matching
// slot tops up to the capacity, else the first empty slot takes the stack,
// else the stack is refused; a deposit sends all but one of each kind so the
// slot keeps its filter; a withdraw only moves a container's stack when the
// unit already holds that item.
//
// Nothing here touches the game: the glue reads the stack component, calls
// these rules and writes the result back.

/// The registered item component that holds a unit's contents.
pub const COMPONENT: &str = "pocketstorage:contents";

/// The registered item component that holds a unit's own UUID: upstream's
/// `PSU_UUID` (`PocketStorage.PSU_UUID`, a persistent/networked UUID
/// component), stored here as its canonical string form.
pub const UUID_COMPONENT: &str = "pocketstorage:uuid";

/// One of the four tiers the mod ships: its item, its slots and its capacity.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Tier {
    /// The tier's item id, `pocketstorage:psu_<n>`.
    pub item: &'static str,
    /// How many different items the unit holds.
    pub slots: usize,
    /// The most of one item one slot holds (`PSUTier.capacity`).
    pub capacity: u32,
}

/// Tier 1: 8 kinds of item, up to 255 of each.
pub const TIER1: Tier = Tier {
    item: "pocketstorage:psu_1",
    slots: 8,
    capacity: 255,
};

/// Tier 2: 16 kinds of item, up to 4,095 of each.
pub const TIER2: Tier = Tier {
    item: "pocketstorage:psu_2",
    slots: 16,
    capacity: 4095,
};

/// Tier 3: 32 kinds of item, up to 65,535 of each.
pub const TIER3: Tier = Tier {
    item: "pocketstorage:psu_3",
    slots: 32,
    capacity: 65535,
};

/// Tier 4: 64 kinds of item, up to 1,048,575 of each.
pub const TIER4: Tier = Tier {
    item: "pocketstorage:psu_4",
    slots: 64,
    capacity: 1048575,
};

/// The four tiers, lowest first.
pub const TIERS: [Tier; 4] = [TIER1, TIER2, TIER3, TIER4];

/// The tier an item id is, or `None` when it is not a storage unit.
#[must_use]
pub fn tier_of(item: &str) -> Option<Tier> {
    TIERS.iter().copied().find(|tier| tier.item == item)
}

/// The lines a unit's tooltip adds, as upstream's `appendHoverText` does
/// (PocketStorageUnit.java:63-87) with the jar's lang text. With Shift down:
/// the tier's capacity line, the pickup-absorption line, and the deposit and
/// withdraw hints. Without Shift, only the prompt to press it. A non-unit
/// adds no lines. The advanced-tooltip UUID line is separate
/// ([`advanced_id_line`]): it is not Shift-gated upstream, and the global
/// tooltip event that carries the advanced flag inserts it after these.
#[must_use]
pub fn tooltip_lines(item: &str, shift_down: bool) -> Vec<String> {
    let Some(tier) = tier_of(item) else {
        return Vec::new();
    };
    if !shift_down {
        return vec!["Press <Shift> for info.".to_owned()];
    }
    vec![
        format!(
            "Holds {} different items, up to {} of each.",
            tier.slots, tier.capacity
        ),
        "Automatically absorbs like items".to_owned(),
        "on pickup, voids excess.".to_owned(),
        "Sneak right-click a chest to deposit contents.".to_owned(),
        "Sneak left-click a chest to withdraw matching contents.".to_owned(),
    ]
}

/// Whether `text` is a canonical UUID string (`8-4-4-4-12` hex groups).
#[must_use]
pub fn is_uuid(text: &str) -> bool {
    let bytes = text.as_bytes();
    if bytes.len() != 36 {
        return false;
    }
    bytes.iter().enumerate().all(|(index, byte)| {
        if matches!(index, 8 | 13 | 18 | 23) {
            *byte == b'-'
        } else {
            byte.is_ascii_hexdigit()
        }
    })
}

/// A canonical version-4 UUID string minted from `entropy` (upstream's
/// `UUID.randomUUID()`): the version and variant nibbles are forced, the
/// rest is the entropy. The glue feeds call time and a counter in.
#[must_use]
pub fn uuid_from_entropy(mut entropy: u128) -> String {
    // Version 4 is the `4` at the start of the third group; the variant is
    // `10xx` at the start of the fourth.
    entropy = (entropy & !(0xfu128 << 76)) | (0x4u128 << 76);
    entropy = (entropy & !(0x3u128 << 62)) | (0x2u128 << 62);
    let hex: Vec<char> = format!("{entropy:032x}").chars().collect();
    let group = |range: std::ops::Range<usize>| hex[range].iter().collect::<String>();
    format!(
        "{}-{}-{}-{}-{}",
        group(0..8),
        group(8..12),
        group(12..16),
        group(16..20),
        group(20..32)
    )
}

/// The first group of a canonical UUID (upstream's `substring(0, 8)`), or
/// `None` when the text is not one.
#[must_use]
pub fn uuid_prefix(uuid: &str) -> Option<String> {
    if is_uuid(uuid) {
        Some(uuid[..8].to_owned())
    } else {
        None
    }
}

/// The stored UUID worth keeping, or a freshly minted one: `getData` keeps
/// an existing UUID (so drop, pickup and upgrade preserve it) and mints a
/// `randomUUID()` only when the stack carries none worth keeping.
#[must_use]
pub fn uuid_or_mint(existing: Option<&str>, entropy: u128) -> String {
    match existing {
        Some(uuid) if is_uuid(uuid) => uuid.to_owned(),
        _ => uuid_from_entropy(entropy),
    }
}

/// The advanced-tooltip line of `appendHoverText`: with advanced tooltips
/// (F3+H) and a UUID on the stack, `ID: <first 8 chars>`; nothing otherwise.
#[must_use]
pub fn advanced_id_line(uuid: Option<&str>, advanced: bool) -> Option<String> {
    if !advanced {
        return None;
    }
    uuid_prefix(uuid?).map(|prefix| format!("ID: {prefix}"))
}

/// Where the `ID:` line goes in the finished tooltip list the global
/// `item_tooltip` event sees: after the name line and this mod's part lines
/// (upstream's position, before component and advanced lines), clamped to
/// the list when it is shorter than expected.
#[must_use]
pub fn id_line_insert_index(part_lines: usize, total_lines: usize) -> usize {
    (1 + part_lines).min(total_lines)
}

/// Whether an item id is one of the mod's storage units.
#[must_use]
/// Whether a deposit or withdraw may touch a container. The unit's transfers go through the
/// block's automation capability, which bypasses the player-facing lock, so a container that
/// carries one is refused: the player would otherwise reach inside a chest they cannot open.
pub fn container_allows_transfer(locked: bool) -> bool {
    !locked
}

pub fn is_unit(item: &str) -> bool {
    tier_of(item).is_some()
}

/// One filled slot: an item id and how many of it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Entry {
    /// The item id, `minecraft:diamond`.
    pub item: String,
    /// How many of it, at least 1 and at most the tier's capacity.
    pub count: u32,
}

impl Entry {
    /// An entry for `count` of `item`.
    #[must_use]
    pub fn new(item: &str, count: u32) -> Self {
        Self {
            item: item.to_owned(),
            count,
        }
    }
}

/// A unit's contents: exactly the tier's slots, in slot order.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Contents {
    tier: Tier,
    slots: Vec<Option<Entry>>,
}

impl Contents {
    /// An empty unit of `tier`.
    #[must_use]
    pub fn new(tier: Tier) -> Self {
        Self {
            tier,
            slots: vec![None; tier.slots],
        }
    }

    /// The contents a saved component describes: entries past the tier's slots
    /// and entries with no count are dropped, a saved count above the capacity
    /// is clamped, and the first entry for a slot wins.
    #[must_use]
    pub fn from_entries(tier: Tier, entries: impl IntoIterator<Item = (usize, Entry)>) -> Self {
        let mut contents = Self::new(tier);
        for (slot, entry) in entries {
            if entry.count == 0 || entry.item.is_empty() {
                continue;
            }
            let Some(target) = contents.slots.get_mut(slot) else {
                continue;
            };
            if target.is_some() {
                continue;
            }
            *target = Some(Entry {
                item: entry.item,
                count: entry.count.min(tier.capacity),
            });
        }
        contents
    }

    /// How many slots the tier has.
    #[must_use]
    pub fn len(&self) -> usize {
        self.slots.len()
    }

    /// Whether the unit holds nothing at all.
    #[must_use]
    pub fn is_empty(&self) -> bool {
        self.slots.iter().all(Option::is_none)
    }

    /// The entry in `slot`, if it is filled.
    #[allow(
        dead_code,
        reason = "the standalone lib and its tests use it; the injected module does not"
    )]
    #[must_use]
    pub fn get(&self, slot: usize) -> Option<&Entry> {
        self.slots.get(slot).and_then(Option::as_ref)
    }

    /// The filled slots, in slot order, with their numbers.
    pub fn slots(&self) -> impl Iterator<Item = (usize, &Entry)> {
        self.slots
            .iter()
            .enumerate()
            .filter_map(|(slot, entry)| entry.as_ref().map(|entry| (slot, entry)))
    }

    /// How many kinds the unit holds.
    #[must_use]
    pub fn filled(&self) -> usize {
        self.slots().count()
    }

    /// How many items the unit holds in all.
    #[must_use]
    pub fn total(&self) -> u64 {
        self.slots().map(|(_, entry)| u64::from(entry.count)).sum()
    }

    /// Whether the unit holds `item` at all.
    #[must_use]
    pub fn has(&self, item: &str) -> bool {
        self.matching(item).is_some()
    }

    /// The slot holding `item`, if any.
    #[must_use]
    pub fn matching(&self, item: &str) -> Option<usize> {
        self.slots()
            .find(|(_, entry)| entry.item == item)
            .map(|(slot, _)| slot)
    }

    /// Puts `count` of `item` in, as upstream's `insertItemSlotless`: the first
    /// slot holding the item tops up to the capacity, else the first empty slot
    /// takes what fits, else the unit refuses it. Returns what did not fit.
    pub fn insert(&mut self, item: &str, count: u32) -> u32 {
        if count == 0 || item.is_empty() {
            return count;
        }
        let capacity = self.tier.capacity;
        if let Some(slot) = self.matching(item) {
            let at = self.slots[slot]
                .as_mut()
                .expect("a matching slot holds an entry");
            let taken = capacity.saturating_sub(at.count).min(count);
            at.count += taken;
            return count - taken;
        }
        let Some(slot) = self.slots.iter().position(Option::is_none) else {
            return count;
        };
        let taken = count.min(capacity);
        self.slots[slot] = Some(Entry {
            item: item.to_owned(),
            count: taken,
        });
        count - taken
    }

    /// The room left in `item`'s slot: 0 when the unit does not hold the item.
    #[must_use]
    pub fn room(&self, item: &str) -> u32 {
        let Some(slot) = self.matching(item) else {
            return 0;
        };
        let held = self.slots[slot].as_ref().map_or(0, |entry| entry.count);
        self.tier.capacity.saturating_sub(held)
    }

    /// Takes up to `max` of `slot` out; an emptied slot becomes empty again.
    #[allow(
        dead_code,
        reason = "the standalone lib and its tests use it; the injected module does not"
    )]
    pub fn extract(&mut self, slot: usize, max: u32) -> Option<Entry> {
        let entry = self.slots.get(slot)?.as_ref()?;
        let taken = entry.count.min(max);
        if taken == 0 {
            return None;
        }
        let item = entry.item.clone();
        let left = entry.count - taken;
        self.slots[slot] = (left > 0).then(|| Entry {
            item: item.clone(),
            count: left,
        });
        Some(Entry { item, count: taken })
    }

    /// What a deposit sends to a container: all but one of each held kind, so
    /// the slot keeps the kind as a filter (upstream's `giveItems`).
    #[must_use]
    pub fn deposit_plan(&self) -> Vec<(usize, Entry)> {
        self.slots()
            .filter(|(_, entry)| entry.count > 1)
            .map(|(slot, entry)| {
                (
                    slot,
                    Entry {
                        item: entry.item.clone(),
                        count: entry.count - 1,
                    },
                )
            })
            .collect()
    }

    /// How much of a container's stack of `item` a withdraw takes: only what
    /// the unit already holds, and only up to its slot's room.
    #[must_use]
    pub fn withdraw_amount(&self, item: &str, available: u32) -> u32 {
        self.room(item).min(available)
    }

    /// What a withdraw may take from a container slot whose stack is `item`,
    /// `count` strong, at `damage` and possibly carrying components.
    ///
    /// A saved slot is one `{id, count}` entry, so a stack that is more than its
    /// item id — a damaged tool, a renamed or enchanted item, anything with a
    /// component — cannot be stored: rebuilding it from the entry would hand the
    /// player a plain one and destroy the custom state for good. Those stacks are
    /// refused whole and stay where they are; the slice is plain-items-only, which
    /// is what the command path already says.
    #[must_use]
    pub fn withdrawable(&self, item: &str, count: u32, damage: u32, has_extra: bool) -> u32 {
        if damage != 0 || has_extra {
            return 0;
        }
        self.withdraw_amount(item, count)
    }

    /// The most of `item` the unit could still take: the room in its slot, the
    /// capacity of an empty slot for a kind it does not hold yet, else 0.
    #[must_use]
    pub fn space_for(&self, item: &str) -> u32 {
        if self.has(item) {
            return self.room(item);
        }
        if self.filled() < self.slots.len() {
            return self.tier.capacity;
        }
        0
    }

    /// Absorbs a ground pickup the way upstream's `pickupEvent` does: into the
    /// matching slot only, capped at the capacity, the excess voided. `plain` is
    /// the pick-up stack being nothing but its item id (upstream matches same
    /// item and same components, and a saved slot is `{id, count}` only).
    /// Returns `None` — the ground stack is left exactly where vanilla leaves
    /// it — when the stack is not plain, is a unit, is empty, or its kind is not
    /// held. A full matching slot still matches: absorbed 0 and the whole stack
    /// voided, the unit unchanged.
    pub fn absorb_pickup(&mut self, item: &str, count: u32, plain: bool) -> Option<PickupAbsorb> {
        if !plain || count == 0 || item.is_empty() || is_unit(item) {
            return None;
        }
        let slot = self.matching(item)?;
        let held = self.slots[slot].as_ref().map_or(0, |entry| entry.count);
        let absorbed = self.tier.capacity.saturating_sub(held).min(count);
        if let Some(entry) = self.slots[slot].as_mut() {
            entry.count += absorbed;
        }
        Some(PickupAbsorb {
            slot,
            absorbed,
            voided: count - absorbed,
        })
    }

    /// Writes one slot back, or empties it: the glue's path for a deposit's
    /// remainder. A count past the capacity is clamped and a zero count empties.
    pub fn set(&mut self, slot: usize, entry: Option<Entry>) {
        let capacity = self.tier.capacity;
        let Some(target) = self.slots.get_mut(slot) else {
            return;
        };
        *target = entry.filter(|entry| entry.count > 0).map(|entry| Entry {
            item: entry.item,
            count: entry.count.min(capacity),
        });
    }

    /// The room a drag deposits into `slot`: the matching entry's remaining
    /// capacity, an empty slot's whole capacity, nothing for another kind or
    /// a slot past the tier. [`drag_shares`] caps each dragged slot by this.
    #[must_use]
    pub fn drag_room(&self, slot: usize, item: &str) -> u32 {
        match self.slots.get(slot) {
            None => 0,
            Some(None) => self.tier.capacity,
            Some(Some(entry)) if entry.item == item => {
                self.tier.capacity.saturating_sub(entry.count)
            }
            Some(Some(_)) => 0,
        }
    }

    /// Puts `count` of `item` into exactly `slot` — the per-slot write a drag
    /// makes, where [`insert`](Self::insert) chooses its own slot. Capped at
    /// the tier's capacity. Returns what went in: nothing for a filled slot of
    /// another kind or for a slot past the tier.
    pub fn deposit_at(&mut self, slot: usize, item: &str, count: u32) -> u32 {
        let capacity = self.tier.capacity;
        let Some(target) = self.slots.get_mut(slot) else {
            return 0;
        };
        if let Some(entry) = target.as_mut() {
            if entry.item != item {
                return 0;
            }
            let taken = capacity.saturating_sub(entry.count).min(count);
            entry.count += taken;
            return taken;
        }
        let taken = count.min(capacity);
        if taken > 0 {
            *target = Some(Entry {
                item: item.to_owned(),
                count: taken,
            });
        }
        taken
    }
}

/// What a ground pickup did to a unit: which slot matched, how many of the
/// stack went in, and how many were voided with the ground entity.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct PickupAbsorb {
    /// The slot holding the picked-up kind.
    pub slot: usize,
    /// How many entered the unit (the slot's room, at most the stack).
    pub absorbed: u32,
    /// How many were voided: the stack minus what the slot took.
    pub voided: u32,
}

/// How many 9-slot rows a menu showing `slots` unit slots needs, at most the
/// six rows a chest menu has. Tier 4's 64 slots do not fit six rows, so its
/// menu pages them ([`menu_pages`]).
#[must_use]
pub fn menu_rows(slots: usize) -> u8 {
    u8::try_from(slots.div_ceil(9))
        .unwrap_or(u8::MAX)
        .clamp(1, 6)
}

/// How many unit slots one menu page shows: six chest rows of nine, the
/// engine's cap on a chest-shaped menu ([`menu_rows`]).
pub const MENU_PAGE_SLOTS: usize = 54;

/// The menu pages a tier needs: one at least, two for tier 4 (64 slots).
#[must_use]
pub fn menu_pages(slots: usize) -> usize {
    slots.div_ceil(MENU_PAGE_SLOTS).max(1)
}

/// The unit slots one page shows, `start..end`, with `page` clamped to the
/// last page so a stale page after emptying never panics.
#[must_use]
pub fn menu_page_range(slots: usize, page: usize) -> std::ops::Range<usize> {
    let page = page.min(menu_pages(slots) - 1);
    let start = page * MENU_PAGE_SLOTS;
    start..(start + MENU_PAGE_SLOTS).min(slots)
}

/// Which mouse button a menu click used.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MenuButton {
    /// The left button: a whole stack moves.
    Left,
    /// The right button: one item moves.
    Right,
}

/// The shape of the stack on the player's cursor, as a click plan sees it:
/// its item, how many, and whether it is plain (no damage, no extra
/// components — the only stacks a unit can store).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct CursorStack<'a> {
    /// The item id, `minecraft:diamond`.
    pub item: &'a str,
    /// How many are on the cursor.
    pub count: u32,
    /// Whether the stack is more than its item id (damaged or component-bearing).
    pub plain: bool,
}

/// What one click in the unit's menu does.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MenuMove {
    /// Nothing moves.
    Nothing,
    /// Take `amount` of `slot`'s entry out of the unit, onto the cursor.
    Withdraw {
        /// The unit slot clicked.
        slot: usize,
        /// How many move.
        amount: u32,
    },
    /// Put `amount` of the cursor stack into `slot`.
    Deposit {
        /// The unit slot clicked.
        slot: usize,
        /// How many move.
        amount: u32,
    },
}

/// The move one pickup click in the unit's menu makes. With an empty cursor a
/// filled slot withdraws one stack at most (upstream's `extractItem` cap; a
/// right click takes one). With a plain cursor stack a slot takes what it has
/// room for — its matching entry's room, or a whole capacity in an empty
/// slot — and a right click places one. A non-plain cursor, a unit, a
/// different kind in a filled slot, a full slot and a slot past the tier
/// (menu padding) move nothing.
#[must_use]
pub fn menu_click_plan(
    contents: &Contents,
    slot: usize,
    cursor: Option<CursorStack<'_>>,
    button: MenuButton,
    max_stack: u32,
) -> MenuMove {
    let Some(entry) = contents.slots.get(slot) else {
        return MenuMove::Nothing;
    };
    match cursor {
        None => {
            let Some(entry) = entry else {
                return MenuMove::Nothing;
            };
            let amount = match button {
                MenuButton::Left => entry.count.min(max_stack.max(1)),
                MenuButton::Right => 1,
            };
            MenuMove::Withdraw { slot, amount }
        }
        Some(cursor) => {
            if !cursor.plain || cursor.count == 0 || is_unit(cursor.item) {
                return MenuMove::Nothing;
            }
            let space = match entry {
                Some(held) if held.item == cursor.item => contents.room(cursor.item),
                Some(_) => return MenuMove::Nothing,
                None => contents.tier.capacity,
            };
            if space == 0 {
                return MenuMove::Nothing;
            }
            let amount = match button {
                MenuButton::Left => cursor.count.min(space),
                MenuButton::Right => space.min(1),
            };
            MenuMove::Deposit { slot, amount }
        }
    }
}

/// What a quick-move (shift-click) on one of the unit's own menu slots does.
/// Upstream's custom screen gives the clicked stack to the player when the
/// cursor is empty (`networkSlotClick`'s shift branch), extracting one stack
/// at most (`PSUItemHandler.extractItem` caps at the item's max stack size
/// and at the 64 the click asks for).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum QuickMove {
    /// Nothing moves: an empty or padding slot, or a loaded cursor (with a
    /// stack carried upstream's click is the deposit branch, never a give).
    Nothing,
    /// Move `amount` of `slot`'s entry out of the unit, into the inventory.
    MoveOut {
        /// The unit slot clicked.
        slot: usize,
        /// How many move: the entry's count capped at one stack.
        amount: u32,
    },
}

/// The move one quick-move click on a unit slot makes: with an empty cursor
/// a filled slot gives one stack at most — its count capped at the item's
/// max stack size and at 64. Anything else moves nothing.
#[must_use]
pub fn quick_move_out_plan(
    contents: &Contents,
    slot: usize,
    cursor_empty: bool,
    max_stack: u32,
) -> QuickMove {
    if !cursor_empty {
        return QuickMove::Nothing;
    }
    let Some(Some(entry)) = contents.slots.get(slot) else {
        return QuickMove::Nothing;
    };
    QuickMove::MoveOut {
        slot,
        amount: entry.count.min(max_stack.max(1)).min(64),
    }
}

/// What a quick-move (shift-click) on one of the player's own menu slots does
/// to the unit. Upstream's vanilla-menu route (`quickMoveStack` →
/// `insertItemSlotless(stack, true, true)`) tops up the matching slot, else
/// takes the first empty slot — and with `allowVoid` destroys whatever does
/// not fit. The port keeps the order and drops the void: what did not fit
/// stays in the player slot, so deposited + remainder is the clicked count.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum QuickMoveIn {
    /// Nothing moves: a non-plain or unit stack, an empty count, or no room
    /// (matching slot full and no empty slot).
    Nothing,
    /// Put `deposited` into the unit; `remainder` stays in the player slot.
    MoveIn {
        /// How many the unit takes.
        deposited: u32,
        /// How many stay in the player slot (never destroyed).
        remainder: u32,
    },
}

/// The move one quick-move click on a player slot makes against the unit:
/// the matching slot tops up first, else the first empty slot takes what
/// fits, else nothing. There is no cursor condition — upstream's
/// `quickMoveStack` route ignores the cursor, unlike the custom-GUI
/// shift-give that quick-move-out mirrors.
#[must_use]
pub fn quick_move_in_plan(contents: &Contents, item: &str, count: u32, plain: bool) -> QuickMoveIn {
    if !plain || count == 0 || item.is_empty() || is_unit(item) {
        return QuickMoveIn::Nothing;
    }
    let deposited = if contents.has(item) {
        contents.room(item).min(count)
    } else if contents.slots.iter().any(Option::is_none) {
        count.min(contents.tier.capacity)
    } else {
        0
    };
    if deposited == 0 {
        return QuickMoveIn::Nothing;
    }
    QuickMoveIn::MoveIn {
        deposited,
        remainder: count - deposited,
    }
}

/// The kind of a quick-craft drag, from the click's button header.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DragKind {
    /// The left drag: the cursor stack is split evenly over the dragged slots.
    Split,
    /// The right drag: one item per dragged slot.
    Single,
}

/// One step of a quick-craft drag (`ClickType.QUICK_CRAFT`): the button's low
/// two bits are the stage, the next two the kind.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DragStep {
    /// A drag starts, of this kind.
    Start(DragKind),
    /// A slot was dragged over: it joins the collected slots.
    Add,
    /// The drag ends: the collected slots are served.
    End,
}

/// The step a mode-5 click's `button` carries: stage `button & 3` (0 start,
/// 1 add, 2 end), kind `(button >> 2) & 3` (0 split, 1 single, 2 clone).
/// `None` for stage 3 (vanilla's "no stage", which resets a drag) and for the
/// clone kind, which needs infinite materials and is not carried.
#[must_use]
pub fn drag_step(button: i32) -> Option<DragStep> {
    let kind = match (button >> 2) & 3 {
        0 => DragKind::Split,
        1 => DragKind::Single,
        _ => return None,
    };
    match button & 3 {
        0 => Some(DragStep::Start(kind)),
        1 => Some(DragStep::Add),
        2 => Some(DragStep::End),
        _ => None,
    }
}

/// What one finished drag over menu slots deposits: the unit slots served, in
/// drag order, each with its amount, and their total.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct DragPlan {
    /// The unit slot and how many go into it.
    pub deposits: Vec<(usize, u32)>,
    /// How many leave the cursor: the sum of the deposits.
    pub total: u32,
}

/// The amount each dragged slot takes from the cursor, in drag order:
/// vanilla's share per collected slot (an even split for a split drag, one
/// item for a single drag), each capped by that slot's room and by what the
/// cursor has left. `rooms` carries one room per collected slot, whatever the
/// slot is (a unit's cell or one of the player's own menu slots): a slot of
/// another kind or a full one has room 0 and still counts in the split, as
/// vanilla keeps it in the drag's size.
#[must_use]
pub fn drag_shares(count: u32, rooms: &[u32], kind: DragKind) -> Vec<u32> {
    let split_over = u32::try_from(rooms.len()).unwrap_or(u32::MAX);
    if count == 0 || split_over == 0 {
        return vec![0; rooms.len()];
    }
    let share = match kind {
        DragKind::Split => count / split_over,
        DragKind::Single => 1,
    };
    let mut remaining = count;
    rooms
        .iter()
        .map(|&room| {
            let amount = share.min(room).min(remaining);
            remaining -= amount;
            amount
        })
        .collect()
}

/// The deposits a finished quick-craft drag makes: vanilla's share per
/// dragged slot (an even split for a split drag, one item for a single drag)
/// out of the cursor stack, each slot capped by its room and by what the
/// cursor has left. A slot of another kind, a padding slot past the tier and
/// a cursor that is not a plain item take nothing; a collected slot past the
/// tier still counts in the split, as vanilla keeps it in the drag's size.
#[must_use]
pub fn drag_plan(
    contents: &Contents,
    slots: &[usize],
    cursor: CursorStack<'_>,
    kind: DragKind,
) -> DragPlan {
    let mut plan = DragPlan::default();
    if !cursor.plain || cursor.count == 0 || cursor.item.is_empty() || is_unit(cursor.item) {
        return plan;
    }
    let mut collected: Vec<usize> = Vec::with_capacity(slots.len());
    for &slot in slots {
        if !collected.contains(&slot) {
            collected.push(slot);
        }
    }
    let rooms: Vec<u32> = collected
        .iter()
        .map(|&slot| contents.drag_room(slot, cursor.item))
        .collect();
    for (slot, amount) in collected
        .into_iter()
        .zip(drag_shares(cursor.count, &rooms, kind))
    {
        if amount == 0 {
            continue;
        }
        plan.total += amount;
        plan.deposits.push((slot, amount));
    }
    plan
}

impl Contents {
    /// The menu's slots: the unit's first slots in order, with their exact
    /// counts, padded with empties to whole rows. Tier 4 shows 54 of 64.
    #[must_use]
    pub fn menu_view(&self) -> Vec<Option<Entry>> {
        self.menu_view_page(0)
    }

    /// One page of the menu's slots: the page's unit slots in order, padded
    /// with empties to the same whole rows the menu opens with (so a page turn
    /// keeps the chest screen's shape). Page 2 of tier 4 shows slots 54..64.
    #[must_use]
    pub fn menu_view_page(&self, page: usize) -> Vec<Option<Entry>> {
        let rows = usize::from(menu_rows(self.len()));
        let mut view: Vec<Option<Entry>> = self.slots[menu_page_range(self.len(), page)].to_vec();
        view.resize(rows * 9, None);
        view
    }

    /// The unit slot a menu cell shows on `page`, or `None` for the padding
    /// past the tier (a click there moves nothing). This is the inverse of the
    /// cell order [`menu_view_page`](Self::menu_view_page) sends.
    #[must_use]
    pub fn menu_slot_at(&self, page: usize, index: usize) -> Option<usize> {
        let range = menu_page_range(self.len(), page);
        let slot = range.start.checked_add(index)?;
        (index < range.len() && slot < self.len()).then_some(slot)
    }

    /// The menu's title line: the tier's item and its exact totals.
    #[must_use]
    pub fn menu_title(&self) -> String {
        format!(
            "{}: {} of {} kinds, {} items",
            self.tier.item,
            self.filled(),
            self.len(),
            self.total()
        )
    }

    /// The title of one page: [`menu_title`](Self::menu_title) plus the page
    /// when the tier has more than one (a one-page menu keeps the plain title,
    /// so every earlier assertion and readout is unchanged).
    #[must_use]
    pub fn menu_title_page(&self, page: usize) -> String {
        let pages = menu_pages(self.len());
        if pages == 1 {
            return self.menu_title();
        }
        format!(
            "{} (page {}/{})",
            self.menu_title(),
            page.min(pages - 1) + 1,
            pages
        )
    }
}

/// What refreshing the still-open menu's title after a click move means. The
/// pin's whole-contents refresh (`menu_set_items`) keeps the opened title, so
/// a move that changed the totals can only re-title by re-opening the menu in
/// place under the post-move readout — and that re-open server-closes the old
/// window, whose close puts the cursor stack back into the inventory unless
/// the glue lifts it off the old cursor and restores it onto the new one.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum TitleRefresh {
    /// Re-open in place under `title` (the unit's post-move readout), with a
    /// carried stack that fits its item's max stack size riding across.
    ReopenInPlace {
        /// The title the re-opened menu carries.
        title: String,
    },
    /// Keep the opened title this click (the slots still refresh): the
    /// carried stack cannot ride a re-open, so the pre-move title stands
    /// until the next open rather than risk the carried items.
    KeepTitle,
}

/// The title refresh for `contents` after a click move, given the carried
/// stack as `(count, its item's max stack size)` — `None` when the cursor is
/// empty. A moved click whose carried stack fits a fresh cursor (the shape
/// every withdraw and deposit makes) re-opens in place; anything else keeps
/// the title.
#[must_use]
pub fn title_refresh(contents: &Contents, carried: Option<(u32, u32)>) -> TitleRefresh {
    let rides_along = match carried {
        None => true,
        Some((count, max_stack)) => count > 0 && count <= max_stack.max(1),
    };
    if rides_along {
        TitleRefresh::ReopenInPlace {
            title: contents.menu_title(),
        }
    } else {
        TitleRefresh::KeepTitle
    }
}

/// One cell of an upgrade recipe's 3×3 pattern: nothing, an item, or an item tag.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum PatternCell {
    /// The cell must be empty.
    Empty,
    /// The cell must hold this item id.
    Stack(String),
    /// The cell must hold an item of this tag (a `#c:chests`-style name, no `#`).
    Tagged(String),
}

impl PatternCell {
    /// A cell from a recipe file's ingredient: `#c:chests` is a tag, anything else
    /// an item id. Both need a namespace, as 26.3's own data does.
    pub fn from_ingredient(text: &str) -> Result<Self, String> {
        let text = text.trim();
        let (tag, name) = match text.strip_prefix('#') {
            Some(name) => (true, name),
            None => (false, text),
        };
        match name.split_once(':') {
            Some((namespace, path)) if !namespace.is_empty() && !path.is_empty() => Ok(if tag {
                Self::Tagged(name.to_owned())
            } else {
                Self::Stack(name.to_owned())
            }),
            _ => Err(format!(
                "{text} is not a namespaced {}",
                if tag { "tag" } else { "item id" }
            )),
        }
    }

    /// The ingredient as the recipe file writes it: `#` for a tag.
    #[must_use]
    pub fn ingredient(&self) -> Option<String> {
        match self {
            Self::Empty => None,
            Self::Stack(id) => Some(id.clone()),
            Self::Tagged(tag) => Some(format!("#{tag}")),
        }
    }
}

/// A `pocketstorage:upgrade` recipe: a 3×3 shaped pattern with exactly one cell
/// naming the unit it upgrades, whose result is that unit's next tier. The unit
/// keeps what it holds (the ingredient's `pocketstorage:contents` rides onto the
/// result); that part is the glue's, and the rule here is which grid it accepts.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Upgrade {
    cells: [PatternCell; 9],
    result: String,
    unit_cell: usize,
}

impl Upgrade {
    /// The recipe the pattern declares, or the reason it is not an upgrade.
    ///
    /// Upstream's `UpgradeRecipe` is a shaped recipe whose one unit ingredient is a
    /// tier and whose result is the next: exactly one cell must name a unit, that
    /// unit must have a next tier, and the result must be that tier's item.
    pub fn new(cells: [PatternCell; 9], result: &str) -> Result<Self, String> {
        let mut unit = None;
        for (index, cell) in cells.iter().enumerate() {
            let PatternCell::Stack(id) = cell else {
                continue;
            };
            if !is_unit(id) {
                continue;
            }
            if let Some(previous) = unit {
                return Err(format!("two units in one upgrade ({previous} and {index})"));
            }
            unit = Some(index);
        }
        let Some(unit_cell) = unit else {
            return Err("an upgrade recipe names no storage unit".to_owned());
        };
        let PatternCell::Stack(unit) = &cells[unit_cell] else {
            unreachable!("the unit cell was found as an item");
        };
        let tier = tier_of(unit).ok_or_else(|| format!("{unit} is not a storage unit"))?;
        let next = TIERS
            .iter()
            .position(|known| known.item == tier.item)
            .and_then(|index| TIERS.get(index + 1))
            .ok_or_else(|| format!("{unit} is the highest tier"))?;
        if next.item != result {
            return Err(format!(
                "an upgrade of {unit} makes {}, not {result}",
                next.item
            ));
        }
        Ok(Self {
            cells,
            result: result.to_owned(),
            unit_cell,
        })
    }

    /// The nine cells, row-major.
    #[must_use]
    pub fn cells(&self) -> &[PatternCell; 9] {
        &self.cells
    }

    /// The item the recipe makes.
    #[must_use]
    pub fn result(&self) -> &str {
        &self.result
    }

    /// The cell the unit ingredient is in.
    #[must_use]
    pub fn unit_cell(&self) -> usize {
        self.unit_cell
    }

    /// The unit item the recipe upgrades.
    #[must_use]
    pub fn unit(&self) -> &str {
        match &self.cells[self.unit_cell] {
            PatternCell::Stack(id) => id,
            _ => unreachable!("a recipe is built with a unit in its unit cell"),
        }
    }

    /// Whether `grid` is this recipe's pattern. The caller resolves an item id to
    /// the key the grid holds (`resolve`) and answers tag membership (`in_tag`),
    /// because a craft-time match has no host to ask the registries.
    #[must_use]
    pub fn matches<Key: Copy + Eq>(
        &self,
        grid: &[Option<Key>; 9],
        resolve: impl Fn(&str) -> Option<Key>,
        in_tag: impl Fn(&str, Key) -> bool,
    ) -> bool {
        self.cells
            .iter()
            .zip(grid)
            .all(|(cell, here)| match (cell, here) {
                (PatternCell::Empty, None) => true,
                (PatternCell::Empty, Some(_)) => false,
                (PatternCell::Stack(id), Some(key)) => {
                    resolve(id).is_some_and(|wanted| wanted == *key)
                }
                (PatternCell::Stack(_), None) => false,
                (PatternCell::Tagged(tag), Some(key)) => in_tag(tag, *key),
                (PatternCell::Tagged(_), None) => false,
            })
    }
}

/// The command a line asks for (`/psu …`), as the mod's command fallback for
/// the screen this slice does not carry.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Action {
    /// Put `count` of `item` from the player's inventory into the held unit.
    Put { item: String, count: u32 },
    /// List the held unit's contents.
    List,
    /// List the carried unit whose UUID is `uuid` (a carried-minimum
    /// extension of the held readout: upstream's `/psu list` names no
    /// unit — it lists the world registry with access metadata this port
    /// does not track).
    ListByUuid { uuid: String },
    /// Open the held unit's menu (upstream's `/psu open`).
    Open,
    /// Open the carried unit whose UUID is `uuid` (upstream's `/psu open <uuid>`,
    /// narrowed to the caller's own inventory; `/psu recover` is the
    /// registry command, below).
    OpenByUuid { uuid: String },
    /// Re-open the player's open unit menu (or the held unit's) at page
    /// `page`, one-based: the tier-4 slots past the sixth chest row.
    Page { page: usize },
    /// Recover the dropped unit whose UUID is `uuid` (upstream's
    /// `/psu recover <uuid>`, permission 1 there): the world registry
    /// knows the unit, the caller does not carry it, and the dropped
    /// stack itself is given back exactly as it lay.
    RecoverByUuid { uuid: String },
    /// List the world registry with each unit's access metadata
    /// (upstream's `/psu list`, permission 1 there; this port's `/psu list`
    /// stays the held readout, so the registry listing is its own word).
    RegistryList,
    /// List only the units whose first accessing player is `player`
    /// (upstream's `/psu list firstOpenedBy <player>`, List.java:28-30,81-97).
    RegistryFirstOpenedBy { player: String },
    /// List only the units whose last accessing player is `player`
    /// (upstream's `/psu list lastOpenedBy <player>`, List.java:31-33,99-115).
    RegistryLastOpenedBy { player: String },
    /// The usage text.
    Help,
    /// Another mod's command, or one this port does not have.
    Unknown,
}

/// The command's root word.
pub const ROOT: &str = "psu";

/// Upstream's refusal for a UUID that names no known unit
/// (`pocketstorage.util.invalid_uuid`): no carried unit answers it, so no
/// menu opens.
pub const UNKNOWN_UUID: &str = "Unknown UUID";

/// The inventory slot of the carried unit whose UUID is `requested`, if the
/// caller carries one: `carried` is the player's units as `(inventory slot,
/// uuid)` pairs (a unit that has not minted yet carries `None` and answers
/// nothing). Upstream looks the UUID up in its world `StorageManager`; this
/// port's contents ride the stack, so the search is the caller's own
/// inventory — the carried minimum of `/psu open <uuid>`.
#[must_use]
pub fn slot_for_carried_uuid(requested: &str, carried: &[(u32, Option<&str>)]) -> Option<u32> {
    if !is_uuid(requested) {
        return None;
    }
    carried
        .iter()
        .find(|(_, uuid)| *uuid == Some(requested))
        .map(|(slot, _)| *slot)
}

/// Where a unit was last known to be, as the world registry records it
/// (upstream's `StorageManager` map, one entry per minted unit): carried
/// by a player, or lying dropped at a position. The registry file's form
/// is one line per unit — `{uuid} carried {player}` or
/// `{uuid} dropped {dimension} {x} {y} {z}` — kept sorted by UUID.
#[derive(Clone, Debug, PartialEq)]
pub enum UnitLocation {
    /// Carried by the player with this UUID (its canonical string).
    Carried { player: String },
    /// Lying on the ground in `dimension` at this position.
    Dropped {
        dimension: String,
        x: f64,
        y: f64,
        z: f64,
    },
}

/// When a unit was first and last accessed, and by whom (upstream's
/// `PSUData.Metadata`): the first access sets both halves once, every
/// later access replaces only the last. Recorded in the registry line as
/// an optional trailing `meta {first_player} {first_tick} {last_player}
/// {last_tick}` group (ticks are the level's game time, rendered raw in
/// the listing — the recorded deviation from upstream's date rendering);
/// a 0.2.15 line without the group carries no metadata.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AccessMeta {
    /// The player who first accessed the unit.
    pub first_player: String,
    /// The game tick of that first access.
    pub first_tick: i64,
    /// The player who last accessed the unit.
    pub last_player: String,
    /// The game tick of that last access.
    pub last_tick: i64,
}

/// One registry line read back, or `None` when it is not a complete entry
/// (a hand-edited or torn file must not invent units). The location words
/// are followed by either nothing (a 0.2.15 line) or the `meta` group.
fn registry_line_parse(line: &str) -> Option<(String, UnitLocation, Option<AccessMeta>)> {
    let mut words = line.split_whitespace();
    let uuid = words.next()?;
    if !is_uuid(uuid) {
        return None;
    }
    let location = match words.next()? {
        "carried" => UnitLocation::Carried {
            player: words.next()?.to_owned(),
        },
        "dropped" => UnitLocation::Dropped {
            dimension: words.next()?.to_owned(),
            x: words.next()?.parse().ok()?,
            y: words.next()?.parse().ok()?,
            z: words.next()?.parse().ok()?,
        },
        _ => return None,
    };
    let meta = match words.next() {
        None => None,
        Some("meta") => Some(AccessMeta {
            first_player: words.next()?.to_owned(),
            first_tick: words.next()?.parse().ok()?,
            last_player: words.next()?.to_owned(),
            last_tick: words.next()?.parse().ok()?,
        }),
        Some(_) => return None,
    };
    if words.next().is_some() {
        return None;
    }
    Some((uuid.to_owned(), location, meta))
}

/// Every parseable registry entry as `(uuid, location, access metadata)`,
/// sorted by UUID. Malformed lines answer nothing.
#[must_use]
pub fn registry_entries(text: &str) -> Vec<(String, UnitLocation, Option<AccessMeta>)> {
    let mut entries: Vec<(String, UnitLocation, Option<AccessMeta>)> =
        text.lines().filter_map(registry_line_parse).collect();
    entries.sort_by(|left, right| left.0.cmp(&right.0));
    entries
}

/// The location the registry text holds for `uuid`, if it knows the unit.
#[must_use]
pub fn registry_lookup(text: &str, uuid: &str) -> Option<UnitLocation> {
    registry_entries(text)
        .into_iter()
        .find(|(known, _, _)| known == uuid)
        .map(|(_, location, _)| location)
}

/// The registry text for `entries`, one line per unit, sorted by UUID.
fn registry_format(entries: &[(String, UnitLocation, Option<AccessMeta>)]) -> String {
    let mut out = String::new();
    for (known, location, meta) in entries {
        match location {
            UnitLocation::Carried { player } => {
                out.push_str(&format!("{known} carried {player}"));
            }
            UnitLocation::Dropped { dimension, x, y, z } => {
                out.push_str(&format!("{known} dropped {dimension} {x} {y} {z}"));
            }
        }
        if let Some(meta) = meta {
            out.push_str(&format!(
                " meta {} {} {} {}",
                meta.first_player, meta.first_tick, meta.last_player, meta.last_tick
            ));
        }
        out.push('\n');
    }
    out
}

/// The registry text with `uuid`'s location recorded: its old line (if
/// any) is replaced and every other parseable line kept, sorted by UUID;
/// a malformed line is dropped rather than carried forever. The location
/// move alone carries the access metadata the line already has.
#[must_use]
pub fn registry_with(text: &str, uuid: &str, location: &UnitLocation) -> String {
    let mut meta = None;
    let mut entries: Vec<(String, UnitLocation, Option<AccessMeta>)> = Vec::new();
    for entry in registry_entries(text) {
        if entry.0 == uuid {
            meta = entry.2.clone();
        } else {
            entries.push(entry);
        }
    }
    entries.push((uuid.to_owned(), location.clone(), meta));
    entries.sort_by(|left, right| left.0.cmp(&right.0));
    registry_format(&entries)
}

/// The registry text with `uuid`'s location recorded and its access
/// metadata touched by `player` at `tick` (upstream's
/// `updateAccessRecords`): a first access sets first and last alike,
/// every later one replaces only the last.
#[must_use]
pub fn registry_touch(
    text: &str,
    uuid: &str,
    location: &UnitLocation,
    player: &str,
    tick: i64,
) -> String {
    let mut prior = None;
    let mut entries: Vec<(String, UnitLocation, Option<AccessMeta>)> = Vec::new();
    for entry in registry_entries(text) {
        if entry.0 == uuid {
            prior = entry.2.clone();
        } else {
            entries.push(entry);
        }
    }
    let meta = match prior {
        Some(meta) => AccessMeta {
            last_player: player.to_owned(),
            last_tick: tick,
            ..meta
        },
        None => AccessMeta {
            first_player: player.to_owned(),
            first_tick: tick,
            last_player: player.to_owned(),
            last_tick: tick,
        },
    };
    entries.push((uuid.to_owned(), location.clone(), Some(meta)));
    entries.sort_by(|left, right| left.0.cmp(&right.0));
    registry_format(&entries)
}

/// Upstream's registry listing answer (`commands/List.java`): `[ ]` for
/// an empty registry (a file with no parseable entry is empty), else per
/// unit a 27-`=` separator, the UUID's first 8 chars, and the first/last
/// accessing player with its time (here the raw game tick — the recorded
/// deviation from upstream's `yyyy/MM/dd HH:mm:ss` rendering). A legacy
/// line with no metadata renders empty names at tick 0, as upstream
/// renders a never-opened unit's zeroed metadata. The clickable
/// Open/Recover links are not carried (plain text only).
#[must_use]
pub fn registry_listing_lines(text: &str) -> Vec<String> {
    listing_lines_for(&registry_entries(text))
}

/// Which recorded access a registry filter matches on (upstream's
/// `firstOpenedBy` / `lastOpenedBy` subcommands, `commands/List.java:28-33`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RegistryAccess {
    /// The first accessing player (`getFirstAccessedPlayer`).
    First,
    /// The last accessing player (`getLastAccessedPlayer`).
    Last,
}

/// The filtered registry listing answer: only the blocks whose recorded
/// first (resp. last) accessing player equals `player`, compared
/// case-insensitively as upstream's `equalsIgnoreCase` does
/// (List.java:91,109). No match — an empty registry, a name nobody
/// recorded, or lines without metadata — answers `[ ]`, upstream's empty
/// form (List.java:48); upstream sends nothing for a non-matching name on
/// a non-empty registry, a silence this port replaces with `[ ]` so the
/// answer is always readable (recorded deviation).
#[must_use]
pub fn registry_listing_lines_filtered(
    text: &str,
    access: RegistryAccess,
    player: &str,
) -> Vec<String> {
    let entries: Vec<(String, UnitLocation, Option<AccessMeta>)> = registry_entries(text)
        .into_iter()
        .filter(|(_, _, meta)| match (access, meta) {
            (RegistryAccess::First, Some(meta)) => meta.first_player.eq_ignore_ascii_case(player),
            (RegistryAccess::Last, Some(meta)) => meta.last_player.eq_ignore_ascii_case(player),
            (_, None) => false,
        })
        .collect();
    listing_lines_for(&entries)
}

/// The listing lines for `entries`: `[ ]` for none, else one block per
/// unit (see `registry_listing_lines`).
fn listing_lines_for(entries: &[(String, UnitLocation, Option<AccessMeta>)]) -> Vec<String> {
    if entries.is_empty() {
        return vec!["[ ]".to_owned()];
    }
    let mut lines = Vec::new();
    for (uuid, _, meta) in entries {
        let (first_player, first_tick, last_player, last_tick) = match meta {
            Some(meta) => (
                meta.first_player.as_str(),
                meta.first_tick,
                meta.last_player.as_str(),
                meta.last_tick,
            ),
            None => ("", 0, "", 0),
        };
        lines.push("===========================".to_owned());
        lines.push(format!("{}...", &uuid[..8]));
        lines.push(format!("First: {first_player}"));
        lines.push(format!("{first_tick}"));
        lines.push(format!("Last: {last_player}"));
        lines.push(format!("{last_tick}"));
    }
    lines
}

/// Whether `/psu recover <requested>` may answer: the registry must know
/// the unit and the caller must not already carry it (this port's contents
/// ride the stack, so handing back a carried unit would duplicate them;
/// upstream's shared-handler stack cannot). A malformed or unknown UUID
/// is refused without state change, as by-UUID open/list already are.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RecoverPlan {
    /// Give the dropped unit back.
    Recover,
    /// Refuse it (`Unknown UUID`).
    Refuse,
}

/// The recover decision for one request.
#[must_use]
pub fn recover_plan(
    requested: &str,
    known: Option<&UnitLocation>,
    carried_by_caller: bool,
) -> RecoverPlan {
    if is_uuid(requested) && known.is_some() && !carried_by_caller {
        RecoverPlan::Recover
    } else {
        RecoverPlan::Refuse
    }
}

/// Reads one command line, with or without the leading slash the player types.
#[must_use]
pub fn parse(line: &str) -> Action {
    let line = line.trim().strip_prefix('/').unwrap_or(line.trim());
    let mut words = line.split_whitespace();
    if words.next() != Some(ROOT) {
        return Action::Unknown;
    }
    match words.next() {
        Some("list") => match words.next() {
            None => Action::List,
            Some(uuid) if words.next().is_none() => Action::ListByUuid {
                uuid: uuid.to_owned(),
            },
            Some(_) => Action::Unknown,
        },
        Some("put") => {
            let Some(item) = words.next() else {
                return Action::Unknown;
            };
            let count = match words.next() {
                Some(count) => match count.parse::<u32>() {
                    Ok(count) if count > 0 => count,
                    _ => return Action::Unknown,
                },
                None => 1,
            };
            if words.next().is_some() {
                return Action::Unknown;
            }
            Action::Put {
                item: item.to_owned(),
                count,
            }
        }
        Some("open") => match words.next() {
            None => Action::Open,
            Some(uuid) if words.next().is_none() => Action::OpenByUuid {
                uuid: uuid.to_owned(),
            },
            Some(_) => Action::Unknown,
        },
        Some("page") => match (words.next(), words.next()) {
            (Some(page), None) => match page.parse::<usize>() {
                Ok(page) if page >= 1 => Action::Page { page },
                _ => Action::Unknown,
            },
            _ => Action::Unknown,
        },
        Some("recover") => match words.next() {
            Some(uuid) if words.next().is_none() => Action::RecoverByUuid {
                uuid: uuid.to_owned(),
            },
            _ => Action::Unknown,
        },
        Some("registry") => match words.next() {
            None => Action::RegistryList,
            Some("firstOpenedBy") => match (words.next(), words.next()) {
                (Some(player), None) => Action::RegistryFirstOpenedBy {
                    player: player.to_owned(),
                },
                _ => Action::Unknown,
            },
            Some("lastOpenedBy") => match (words.next(), words.next()) {
                (Some(player), None) => Action::RegistryLastOpenedBy {
                    player: player.to_owned(),
                },
                _ => Action::Unknown,
            },
            Some(_) => Action::Unknown,
        },
        Some("help") | None => Action::Help,
        Some(_) => Action::Unknown,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn contents(tier: Tier, entries: &[(usize, &str, u32)]) -> Contents {
        Contents::from_entries(
            tier,
            entries
                .iter()
                .map(|(slot, item, count)| (*slot, Entry::new(item, *count))),
        )
    }

    #[test]
    fn a_locked_container_refuses_the_transfer_a_player_could_not_make() {
        // The deposit and the withdraw use the sided automation capability, which does not
        // ask the lock; a locked chest is therefore refused explicitly, so the unit cannot
        // take from or put into a container its owner locked.
        assert!(container_allows_transfer(false));
        assert!(!container_allows_transfer(true));
    }

    #[test]
    fn the_four_tiers_are_the_jars_numbers() {
        assert_eq!(
            (TIER1.slots, TIER1.capacity),
            (8, 255),
            "tier 1 is 8 slots of 255"
        );
        assert_eq!(
            (TIER2.slots, TIER2.capacity),
            (16, 4095),
            "tier 2 is 16 slots of 4095"
        );
        assert_eq!(
            (TIER3.slots, TIER3.capacity),
            (32, 65535),
            "tier 3 is 32 slots of 65535"
        );
        assert_eq!(
            (TIER4.slots, TIER4.capacity),
            (64, 1048575),
            "tier 4 is 64 slots of 1048575"
        );
    }

    #[test]
    fn a_tier_is_found_by_its_item_id_and_nothing_else() {
        assert_eq!(tier_of("pocketstorage:psu_1"), Some(TIER1));
        assert_eq!(tier_of("pocketstorage:psu_4"), Some(TIER4));
        assert_eq!(tier_of("pocketstorage:psu_5"), None);
        assert_eq!(tier_of("minecraft:chest"), None);
        assert!(is_unit("pocketstorage:psu_3"));
        assert!(!is_unit("pocketstorage:contents"));
    }

    #[test]
    fn a_slot_takes_its_capacity_and_then_refuses_more() {
        let mut unit = Contents::new(TIER1);
        assert_eq!(unit.insert("minecraft:cobblestone", 255), 0);
        assert_eq!(unit.get(0), Some(&Entry::new("minecraft:cobblestone", 255)));
        assert_eq!(
            unit.insert("minecraft:cobblestone", 1),
            1,
            "a full slot refuses the rest"
        );
        assert_eq!(unit.get(0), Some(&Entry::new("minecraft:cobblestone", 255)));
        assert_eq!(unit.len(), 8);
    }

    #[test]
    fn a_second_kind_takes_the_next_slot_and_the_first_slot_keeps_its_item() {
        let mut unit = Contents::new(TIER1);
        unit.insert("minecraft:cobblestone", 10);
        assert_eq!(unit.insert("minecraft:dirt", 5), 0);
        assert_eq!(unit.get(0), Some(&Entry::new("minecraft:cobblestone", 10)));
        assert_eq!(unit.get(1), Some(&Entry::new("minecraft:dirt", 5)));
    }

    #[test]
    fn a_repeat_of_a_held_item_tops_up_its_slot_instead_of_taking_a_new_one() {
        let mut unit = contents(TIER1, &[(0, "minecraft:cobblestone", 10)]);
        assert_eq!(unit.insert("minecraft:cobblestone", 20), 0);
        assert_eq!(unit.get(0), Some(&Entry::new("minecraft:cobblestone", 30)));
        assert_eq!(unit.get(1), None);
    }

    #[test]
    fn the_overflow_of_a_nearly_full_slot_is_returned() {
        let mut unit = contents(TIER1, &[(0, "minecraft:cobblestone", 250)]);
        assert_eq!(unit.insert("minecraft:cobblestone", 10), 5);
        assert_eq!(unit.get(0), Some(&Entry::new("minecraft:cobblestone", 255)));
    }

    #[test]
    fn eight_kinds_fill_the_unit_and_a_ninth_is_refused_whole() {
        let mut unit = Contents::new(TIER1);
        for index in 0..8 {
            assert_eq!(unit.insert(&format!("minecraft:item{index}"), 1), 0);
        }
        assert_eq!(
            unit.insert("minecraft:diamond", 64),
            64,
            "a full unit of eight kinds refuses the whole stack"
        );
        assert_eq!(unit.get(8), None, "there is no ninth slot");
    }

    #[test]
    fn inserting_nothing_changes_nothing() {
        let mut unit = Contents::new(TIER1);
        assert_eq!(unit.insert("minecraft:diamond", 0), 0);
        assert!(unit.is_empty());
    }

    #[test]
    fn extract_takes_at_most_the_count_and_clears_an_emptied_slot() {
        let mut unit = contents(TIER1, &[(2, "minecraft:diamond", 40)]);
        assert_eq!(
            unit.extract(2, 16),
            Some(Entry::new("minecraft:diamond", 16))
        );
        assert_eq!(unit.get(2), Some(&Entry::new("minecraft:diamond", 24)));
        assert_eq!(
            unit.extract(2, 64),
            Some(Entry::new("minecraft:diamond", 24))
        );
        assert_eq!(unit.get(2), None, "an emptied slot is empty again");
    }

    #[test]
    fn extract_from_an_empty_slot_or_past_the_end_is_nothing() {
        let mut unit = contents(TIER1, &[(0, "minecraft:diamond", 4)]);
        assert_eq!(unit.extract(1, 4), None);
        assert_eq!(unit.extract(8, 4), None, "tier 1 has slots 0..=7");
        assert_eq!(unit.get(0), Some(&Entry::new("minecraft:diamond", 4)));
    }

    #[test]
    fn a_deposit_sends_all_but_one_of_each_kind() {
        let unit = contents(
            TIER1,
            &[
                (0, "minecraft:cobblestone", 255),
                (3, "minecraft:diamond", 1),
                (5, "minecraft:dirt", 12),
            ],
        );
        assert_eq!(
            unit.deposit_plan(),
            vec![
                (0, Entry::new("minecraft:cobblestone", 254)),
                (5, Entry::new("minecraft:dirt", 11)),
            ],
            "one of each kind stays behind; a lone item sends nothing"
        );
    }

    #[test]
    fn a_withdraw_takes_only_what_the_unit_already_holds_and_has_room_for() {
        let unit = contents(TIER1, &[(0, "minecraft:cobblestone", 250)]);
        assert_eq!(unit.withdraw_amount("minecraft:cobblestone", 64), 5);
        assert_eq!(
            unit.withdraw_amount("minecraft:iron_ingot", 64),
            0,
            "a kind the unit does not hold stays in the container"
        );
        let empty = Contents::new(TIER1);
        assert_eq!(empty.withdraw_amount("minecraft:cobblestone", 64), 0);
        let full = contents(TIER1, &[(0, "minecraft:cobblestone", 255)]);
        assert_eq!(
            full.withdraw_amount("minecraft:cobblestone", 64),
            0,
            "a full slot has no room"
        );
    }

    #[test]
    fn saved_entries_that_do_not_fit_the_tier_are_dropped() {
        let unit = contents(
            TIER1,
            &[
                (0, "minecraft:diamond", 300),
                (8, "minecraft:dirt", 1),
                (1, "minecraft:stone", 0),
                (2, "minecraft:cobblestone", 7),
            ],
        );
        assert_eq!(
            unit.get(0),
            Some(&Entry::new("minecraft:diamond", 255)),
            "a saved count is clamped to the capacity"
        );
        assert_eq!(unit.get(8), None, "slot 8 is past tier 1");
        assert_eq!(unit.get(1), None, "a zero count is an empty slot");
        assert_eq!(unit.get(2), Some(&Entry::new("minecraft:cobblestone", 7)));
    }

    #[test]
    fn a_withdraw_refuses_a_stack_that_is_more_than_its_item_id() {
        let unit = contents(TIER1, &[(0, "minecraft:diamond_sword", 3)]);
        assert_eq!(
            unit.withdrawable("minecraft:diamond_sword", 1, 0, false),
            1,
            "a plain sword is withdrawn as before"
        );
        assert_eq!(
            unit.withdrawable("minecraft:diamond_sword", 1, 137, false),
            0,
            "a damaged sword stays in the container: a saved slot is id and count only"
        );
        assert_eq!(
            unit.withdrawable("minecraft:diamond_sword", 1, 0, true),
            0,
            "a renamed or enchanted sword stays too: its components cannot be rebuilt"
        );
        let full = contents(TIER1, &[(0, "minecraft:diamond_sword", 255)]);
        assert_eq!(
            full.withdrawable("minecraft:diamond_sword", 1, 0, false),
            0,
            "a full slot has no room either"
        );
        let empty = Contents::new(TIER1);
        assert_eq!(
            empty.withdrawable("minecraft:diamond_sword", 1, 0, false),
            0,
            "a kind the unit does not hold stays in the container"
        );
    }

    #[test]
    fn a_pickup_absorbs_into_the_matching_slot_and_voids_the_excess() {
        // Upstream's pickup (PocketStorageUnit.pickupEvent): a ground stack whose
        // kind the unit already holds goes into that slot capped at the capacity,
        // and the rest is voided with the ground stack — 250 + 64 at tier 1 is
        // 255 held and 59 gone, not 59 left anywhere.
        let mut unit = contents(TIER1, &[(0, "minecraft:diamond", 250)]);
        assert_eq!(
            unit.absorb_pickup("minecraft:diamond", 64, true),
            Some(PickupAbsorb {
                slot: 0,
                absorbed: 5,
                voided: 59,
            })
        );
        assert_eq!(unit.get(0), Some(&Entry::new("minecraft:diamond", 255)));
        assert_eq!(unit.total(), 255);
    }

    #[test]
    fn a_pickup_of_a_kind_the_unit_does_not_hold_is_left_alone() {
        // Upstream matches a held slot only: a new kind never fills an empty slot
        // on pickup (that is what `/psu put` and the menu are for), so the ground
        // stack stays exactly where vanilla leaves it.
        let mut unit = contents(TIER1, &[(0, "minecraft:cobblestone", 10)]);
        assert_eq!(unit.absorb_pickup("minecraft:diamond", 64, true), None);
        assert_eq!(unit.get(0), Some(&Entry::new("minecraft:cobblestone", 10)));
        assert_eq!(unit.get(1), None, "no empty slot took the new kind");
        let mut empty = Contents::new(TIER1);
        assert_eq!(empty.absorb_pickup("minecraft:diamond", 64, true), None);
        assert!(empty.is_empty());
    }

    #[test]
    fn a_pickup_into_a_full_matching_slot_voids_the_whole_stack() {
        // Upstream still matches a full slot (insertItem takes 0, the ground stack
        // is zeroed and pickup refused): the whole stack is voided, unit unchanged.
        let mut unit = contents(TIER1, &[(2, "minecraft:diamond", 255)]);
        assert_eq!(
            unit.absorb_pickup("minecraft:diamond", 64, true),
            Some(PickupAbsorb {
                slot: 2,
                absorbed: 0,
                voided: 64,
            })
        );
        assert_eq!(unit.get(2), Some(&Entry::new("minecraft:diamond", 255)));
    }

    #[test]
    fn a_pickup_refuses_a_stack_that_is_more_than_its_item_id() {
        // Upstream matches same item AND same components: a plain slot can never
        // match a damaged or component-bearing stack, and a unit is never stored.
        let mut unit = contents(TIER1, &[(0, "minecraft:diamond", 250)]);
        assert_eq!(unit.absorb_pickup("minecraft:diamond", 64, false), None);
        assert_eq!(unit.get(0), Some(&Entry::new("minecraft:diamond", 250)));
        let mut nested = contents(TIER1, &[(0, "pocketstorage:psu_1", 1)]);
        assert_eq!(nested.absorb_pickup("pocketstorage:psu_1", 1, true), None);
        assert_eq!(nested.absorb_pickup("minecraft:diamond", 0, true), None);
    }

    #[test]
    fn a_unit_totals_every_slot_and_knows_what_it_holds() {
        let unit = contents(
            TIER1,
            &[
                (0, "minecraft:cobblestone", 255),
                (1, "minecraft:diamond", 4),
            ],
        );
        assert_eq!(unit.total(), 259);
        assert!(unit.has("minecraft:diamond"));
        assert!(!unit.has("minecraft:dirt"));
        assert_eq!(unit.matching("minecraft:cobblestone"), Some(0));
        assert_eq!(unit.matching("minecraft:dirt"), None);
        assert_eq!(unit.filled(), 2);
        assert!(!unit.is_empty());
    }

    #[test]
    fn a_slot_can_be_written_back_and_an_empty_one_cleared() {
        let mut unit = contents(TIER1, &[(0, "minecraft:cobblestone", 5)]);
        unit.set(0, Some(Entry::new("minecraft:cobblestone", 12)));
        assert_eq!(unit.get(0), Some(&Entry::new("minecraft:cobblestone", 12)));
        unit.set(0, None);
        assert_eq!(unit.get(0), None);
        assert!(unit.is_empty());
        unit.set(0, Some(Entry::new("minecraft:dirt", 999)));
        assert_eq!(
            unit.get(0),
            Some(&Entry::new("minecraft:dirt", 255)),
            "a written count past the capacity is clamped"
        );
    }

    #[test]
    fn a_put_only_takes_what_the_unit_can_still_hold() {
        let unit = contents(TIER1, &[(0, "minecraft:cobblestone", 250)]);
        assert_eq!(unit.space_for("minecraft:cobblestone"), 5);
        assert_eq!(
            unit.space_for("minecraft:diamond"),
            255,
            "a new kind takes an empty slot's whole capacity"
        );
        let full = contents(TIER1, &[(0, "minecraft:cobblestone", 255)]);
        assert_eq!(full.space_for("minecraft:cobblestone"), 0);
        let eight = contents(
            TIER1,
            &[
                (0, "minecraft:a", 1),
                (1, "minecraft:b", 1),
                (2, "minecraft:c", 1),
                (3, "minecraft:d", 1),
                (4, "minecraft:e", 1),
                (5, "minecraft:f", 1),
                (6, "minecraft:g", 1),
                (7, "minecraft:h", 1),
            ],
        );
        assert_eq!(
            eight.space_for("minecraft:diamond"),
            0,
            "eight kinds leave no slot for a ninth"
        );
    }

    #[test]
    fn the_command_reads_the_held_units_actions() {
        assert_eq!(parse("psu list"), Action::List);
        assert_eq!(
            parse("psu put minecraft:diamond 5"),
            Action::Put {
                item: "minecraft:diamond".to_owned(),
                count: 5
            }
        );
        assert_eq!(
            parse("psu put minecraft:diamond"),
            Action::Put {
                item: "minecraft:diamond".to_owned(),
                count: 1
            },
            "a put without a count takes one"
        );
        assert_eq!(parse("/psu list"), Action::List, "a typed slash is ignored");
        assert_eq!(parse("psu"), Action::Help);
        assert_eq!(parse("psu help"), Action::Help);
        assert_eq!(parse("psu put"), Action::Unknown, "a put needs an item");
        assert_eq!(
            parse("psu put minecraft:diamond none"),
            Action::Unknown,
            "a count that is not a number is refused"
        );
        assert_eq!(parse("other list"), Action::Unknown);
        assert_eq!(parse("psu take minecraft:diamond 1"), Action::Unknown);
        assert_eq!(
            parse("psu open"),
            Action::Open,
            "the upstream open command opens the held unit's menu"
        );
    }

    #[test]
    fn an_open_by_uuid_reads_the_uuid_and_looks_up_only_carried_units() {
        let first = "0022f30c-2ac1-4ef8-b028-39dfb19a7f04";
        let second = "0022f248-99b4-41f7-a520-17e155cd06e1";
        assert_eq!(
            parse(&format!("psu open {second}")),
            Action::OpenByUuid {
                uuid: second.to_owned()
            },
            "an open with one argument names the unit by its uuid"
        );
        assert_eq!(
            parse(&format!("psu open {second} extra")),
            Action::Unknown,
            "an open with two arguments is not a usage"
        );
        let carried: [(u32, Option<&str>); 3] = [(0, Some(first)), (2, Some(second)), (3, None)];
        assert_eq!(
            slot_for_carried_uuid(second, &carried),
            Some(2),
            "the second carried unit answers its own uuid, not the held first unit's slot"
        );
        assert_eq!(
            slot_for_carried_uuid(first, &carried),
            Some(0),
            "the first carried unit answers its own uuid"
        );
        assert_eq!(
            slot_for_carried_uuid("11111111-2222-4333-8444-555555555555", &carried),
            None,
            "a well-formed uuid no carried unit holds matches nothing"
        );
        assert_eq!(
            slot_for_carried_uuid("not-a-uuid", &carried),
            None,
            "a malformed uuid matches nothing (the caller refuses it as unknown)"
        );
        assert_eq!(
            slot_for_carried_uuid(second, &[]),
            None,
            "with nothing carried, even a well-formed uuid opens nothing"
        );
        assert_eq!(UNKNOWN_UUID, "Unknown UUID", "upstream's refusal line");
    }

    #[test]
    fn a_list_by_uuid_reads_the_uuid_and_looks_up_only_carried_units() {
        let first = "0022f30c-2ac1-4ef8-b028-39dfb19a7f04";
        let second = "0022f248-99b4-41f7-a520-17e155cd06e1";
        assert_eq!(
            parse(&format!("psu list {second}")),
            Action::ListByUuid {
                uuid: second.to_owned()
            },
            "a list with one argument names the unit by its uuid"
        );
        assert_eq!(
            parse("psu list"),
            Action::List,
            "a list with no argument still reads the held unit"
        );
        assert_eq!(
            parse(&format!("psu list {second} extra")),
            Action::Unknown,
            "a list with two arguments is not a usage"
        );
        let carried: [(u32, Option<&str>); 3] = [(0, Some(first)), (2, Some(second)), (3, None)];
        assert_eq!(
            slot_for_carried_uuid(second, &carried),
            Some(2),
            "the second carried unit answers a list for its own uuid, not the held first unit's slot"
        );
        assert_eq!(
            slot_for_carried_uuid("11111111-2222-4333-8444-555555555555", &carried),
            None,
            "a well-formed uuid no carried unit holds lists nothing (the caller refuses it as unknown)"
        );
    }

    #[test]
    fn an_empty_unit_of_any_tier_reports_nothing() {
        for tier in TIERS {
            let unit = Contents::new(tier);
            assert!(unit.is_empty());
            assert_eq!(unit.total(), 0);
            assert_eq!(unit.filled(), 0);
            assert_eq!(unit.len(), tier.slots);
            assert_eq!(unit.slots().count(), 0);
        }
    }

    // The upgrade family: `pocketstorage:upgrade` is a shaped 3×3 recipe whose
    // central cell is the previous tier's unit and whose result is the next tier,
    // keeping what the unit holds. The rule is pure: who is in the grid is a key
    // the caller resolves, and a tag cell asks the caller whether a key is a member.

    /// The jar's tier-2 recipe as a pattern: gold in the corners, pistons above and
    /// below, chests left and right, the unit in the centre.
    fn tier2_pattern(unit: &str) -> [PatternCell; 9] {
        [
            PatternCell::Tagged("c:ingots/gold".to_owned()),
            PatternCell::Stack("minecraft:piston".to_owned()),
            PatternCell::Tagged("c:ingots/gold".to_owned()),
            PatternCell::Tagged("c:chests".to_owned()),
            PatternCell::Stack(unit.to_owned()),
            PatternCell::Tagged("c:chests".to_owned()),
            PatternCell::Tagged("c:ingots/gold".to_owned()),
            PatternCell::Stack("minecraft:piston".to_owned()),
            PatternCell::Tagged("c:ingots/gold".to_owned()),
        ]
    }

    /// Each ingredient as a key: 1 = gold, 2 = piston, 3 = chest, 10 = unit.
    fn tier2_grid(corner: u32, middle: u32, unit: u32) -> [Option<u32>; 9] {
        [
            Some(corner),
            Some(2),
            Some(corner),
            Some(middle),
            Some(unit),
            Some(middle),
            Some(corner),
            Some(2),
            Some(corner),
        ]
    }

    #[test]
    fn an_upgrade_recipe_is_the_next_tier_and_refuses_anything_else() {
        let recipe = Upgrade::new(tier2_pattern(TIER1.item), TIER2.item)
            .expect("the jar's tier-2 shape is an upgrade");
        assert_eq!(recipe.unit(), TIER1.item);
        assert_eq!(recipe.result(), TIER2.item);
        assert_eq!(recipe.unit_cell(), 4, "the unit is the centre cell");

        assert!(
            Upgrade::new(tier2_pattern(TIER1.item), TIER1.item).is_err(),
            "an upgrade from a tier to itself is not one"
        );
        assert!(
            Upgrade::new(tier2_pattern(TIER1.item), TIER3.item).is_err(),
            "an upgrade skips no tier"
        );
        assert!(
            Upgrade::new(tier2_pattern(TIER3.item), TIER2.item).is_err(),
            "an upgrade is never downward"
        );
        assert!(
            Upgrade::new(tier2_pattern(TIER4.item), TIER4.item).is_err(),
            "tier 4 has no next tier"
        );
        let mut no_unit = tier2_pattern(TIER1.item);
        no_unit[4] = PatternCell::Stack("minecraft:diamond".to_owned());
        assert!(
            Upgrade::new(no_unit, TIER2.item).is_err(),
            "a recipe whose centre is not a unit cannot upgrade"
        );
        let mut two_units = tier2_pattern(TIER1.item);
        two_units[0] = PatternCell::Stack(TIER1.item.to_owned());
        assert!(
            Upgrade::new(two_units, TIER2.item).is_err(),
            "a recipe with two units is ambiguous"
        );
    }

    #[test]
    fn an_upgrade_matches_only_its_own_pattern() {
        let recipe = Upgrade::new(tier2_pattern(TIER1.item), TIER2.item).unwrap();
        let resolve = |id: &str| match id {
            "minecraft:piston" => Some(2_u32),
            "pocketstorage:psu_1" => Some(10),
            "pocketstorage:psu_2" => Some(11),
            _ => None,
        };
        let in_tag = |tag: &str, key: u32| match tag {
            "c:ingots/gold" => key == 1,
            "c:chests" => key == 3,
            _ => false,
        };
        assert!(
            recipe.matches(&tier2_grid(1, 3, 10), resolve, in_tag),
            "the jar's pattern matches"
        );
        assert!(
            !recipe.matches(&tier2_grid(1, 3, 11), resolve, in_tag),
            "a tier-2 unit is not the tier-1 ingredient"
        );
        assert!(
            !recipe.matches(&tier2_grid(4, 3, 10), resolve, in_tag),
            "a corner that is not gold refuses the recipe"
        );
        assert!(
            !recipe.matches(&tier2_grid(1, 4, 10), resolve, in_tag),
            "a side that is not a chest refuses the recipe"
        );
        let mut hole = tier2_grid(1, 3, 10);
        hole[8] = None;
        assert!(
            !recipe.matches(&hole, resolve, in_tag),
            "a missing ingredient refuses the recipe"
        );
        assert!(
            !recipe.matches(&tier2_grid(1, 3, 10), |_| None::<u32>, |_, _| false),
            "with no item resolved and no tag loaded nothing matches"
        );
    }

    #[test]
    fn a_tag_cell_asks_membership_and_an_item_cell_does_not() {
        let recipe = Upgrade::new(tier2_pattern(TIER1.item), TIER2.item).unwrap();
        let asked = std::cell::RefCell::new(Vec::new());
        let resolve = |id: &str| match id {
            "minecraft:piston" => Some(2_u32),
            _ => None,
        };
        let in_tag = |tag: &str, key: u32| {
            asked.borrow_mut().push(tag.to_owned());
            // Gold arrives under both the convention tag and vanilla's own, which is
            // the compatibility the campaign rule asks for: either answer accepts it.
            (tag == "c:ingots/gold" || tag == "minecraft:gold_ingots") && key == 1
        };
        let mut unit = tier2_grid(1, 3, 10);
        unit[4] = Some(10);
        // The unit cell is an item cell, so it never reaches the tag lookup.
        assert!(
            !recipe.matches(&unit, resolve, in_tag),
            "the unit does not resolve"
        );
        let asks = asked.borrow();
        assert!(asks.iter().any(|tag| tag == "c:ingots/gold"));
        assert!(
            !asks.iter().any(|tag| tag.contains("psu")),
            "the unit cell is an item, not a tag: {asks:?}"
        );
    }

    #[test]
    fn the_shipped_upgrade_recipes_are_the_jars_three() {
        let tier2 = crate::decode_upgrade(include_str!("../data/pocketstorage/recipe/tier2.json"))
            .expect("tier2.json is a valid upgrade recipe");
        assert_eq!((tier2.unit(), tier2.result()), (TIER1.item, TIER2.item));
        assert_eq!(tier2.unit_cell(), 4);

        let tier3 = crate::decode_upgrade(include_str!("../data/pocketstorage/recipe/tier3.json"))
            .expect("tier3.json is a valid upgrade recipe");
        assert_eq!((tier3.unit(), tier3.result()), (TIER2.item, TIER3.item));

        let tier4 = crate::decode_upgrade(include_str!("../data/pocketstorage/recipe/tier4.json"))
            .expect("tier4.json is a valid upgrade recipe");
        assert_eq!((tier4.unit(), tier4.result()), (TIER3.item, TIER4.item));
    }

    #[test]
    fn the_upgrade_files_name_the_jars_ingredients() {
        // Upstream's three upgrades: tiers 2 and 3 put the tier's material in the
        // corners, a piston above and below and chests left and right; tier 4 turns
        // the shape around (pistons in the corners, chests above and below, nether
        // stars on the sides). The unit is always the centre.
        let tier2 = crate::decode_upgrade(include_str!("../data/pocketstorage/recipe/tier2.json"))
            .expect("a shipped upgrade");
        let tier3 = crate::decode_upgrade(include_str!("../data/pocketstorage/recipe/tier3.json"))
            .expect("a shipped upgrade");
        let tier4 = crate::decode_upgrade(include_str!("../data/pocketstorage/recipe/tier4.json"))
            .expect("a shipped upgrade");
        for (recipe, corner, middle, side) in [
            (tier2, "#c:ingots/gold", "minecraft:piston", "#c:chests"),
            (tier3, "#c:gems/diamond", "minecraft:piston", "#c:chests"),
            (tier4, "minecraft:piston", "#c:chests", "#c:nether_stars"),
        ] {
            let cells = recipe.cells();
            let corner = PatternCell::from_ingredient(corner).unwrap();
            let middle = PatternCell::from_ingredient(middle).unwrap();
            let side = PatternCell::from_ingredient(side).unwrap();
            for index in [0, 2, 6, 8] {
                assert_eq!(
                    cells[index],
                    corner,
                    "corner {index} of {}",
                    recipe.result()
                );
            }
            for index in [1, 7] {
                assert_eq!(
                    cells[index],
                    middle,
                    "middle {index} of {}",
                    recipe.result()
                );
            }
            for index in [3, 5] {
                assert_eq!(cells[index], side, "side {index} of {}", recipe.result());
            }
            assert_eq!(cells[4], PatternCell::Stack(recipe.unit().to_owned()));
        }
    }

    // The screen/menu slice: the unit's contents shown in a chest-shaped menu
    // (9 slots a row) and the one-stack deposit/withdraw a click on it makes.
    // The counts a slot shows are the unit's own, past a vanilla stack size;
    // a click moves at most one vanilla stack, as upstream's `extractItem`
    // caps a take at the item's stack size.

    #[test]
    fn the_menu_has_one_row_per_nine_slots_and_never_more_than_six() {
        assert_eq!(menu_rows(0), 1, "an empty view still opens one row");
        assert_eq!(menu_rows(8), 1, "tier 1 fits one row");
        assert_eq!(menu_rows(9), 1);
        assert_eq!(menu_rows(10), 2);
        assert_eq!(menu_rows(16), 2, "tier 2 fits two rows");
        assert_eq!(menu_rows(32), 4, "tier 3 fits four rows");
        assert_eq!(
            menu_rows(64),
            6,
            "tier 4 is capped at the chest menu's six rows"
        );
    }

    #[test]
    fn the_menu_view_shows_the_units_slots_in_order_with_their_exact_counts() {
        let unit = contents(
            TIER1,
            &[
                (0, "minecraft:diamond", 255),
                (1, "minecraft:cobblestone", 10),
            ],
        );
        let view = unit.menu_view();
        assert_eq!(
            view.len(),
            9,
            "one row of nine, slots past the tier are padding"
        );
        assert_eq!(view[0], Some(Entry::new("minecraft:diamond", 255)));
        assert_eq!(view[1], Some(Entry::new("minecraft:cobblestone", 10)));
        assert!(view[2..].iter().all(Option::is_none));

        let wide = Contents::new(TIER4);
        assert_eq!(
            wide.menu_view().len(),
            54,
            "tier 4 shows its first 54 slots"
        );
        assert!(wide.menu_view().iter().all(Option::is_none));

        let tier2 = contents(TIER2, &[(15, "minecraft:emerald", 7)]);
        let view = tier2.menu_view();
        assert_eq!(view.len(), 18);
        assert_eq!(view[15], Some(Entry::new("minecraft:emerald", 7)));
    }

    // Paging: one chest view is six rows (54 slots), so tier 4's 64 slots need
    // two pages. Page 1 shows slots 0..54, page 2 slots 54..64 (10 of them,
    // padded to whole rows). A page index past the last clamps to the last, so
    // a stale page after emptying never panics.

    #[test]
    fn a_tier_pages_its_menu_by_the_six_chest_rows() {
        assert_eq!(MENU_PAGE_SLOTS, 54, "six chest rows of nine");
        assert_eq!(menu_pages(TIER1.slots), 1, "tier 1 fits one page");
        assert_eq!(menu_pages(TIER2.slots), 1);
        assert_eq!(menu_pages(TIER3.slots), 1);
        assert_eq!(
            menu_pages(TIER4.slots),
            2,
            "tier 4's 64 slots need two pages"
        );
        assert_eq!(menu_pages(0), 1, "an empty menu is still one page");
        assert_eq!(
            menu_page_range(TIER4.slots, 0),
            0..54,
            "page 1 is the first six rows"
        );
        assert_eq!(
            menu_page_range(TIER4.slots, 1),
            54..64,
            "page 2 is the remaining ten slots"
        );
        assert_eq!(
            menu_page_range(TIER4.slots, 9),
            54..64,
            "a page past the last clamps to the last page"
        );
        assert_eq!(menu_page_range(TIER1.slots, 0), 0..8);
    }

    #[test]
    fn the_page_view_shows_that_pages_slots_and_pads_whole_rows() {
        let unit = contents(
            TIER4,
            &[(0, "minecraft:diamond", 5), (54, "minecraft:emerald", 7)],
        );
        let first = unit.menu_view_page(0);
        assert_eq!(first.len(), 54, "page 1 is six rows");
        assert_eq!(first[0], Some(Entry::new("minecraft:diamond", 5)));
        assert!(
            !first.contains(&Some(Entry::new("minecraft:emerald", 7))),
            "slot 54 is not on page 1"
        );
        let second = unit.menu_view_page(1);
        assert_eq!(second.len(), 54, "page 2 is padded to the same six rows");
        assert_eq!(
            second[0],
            Some(Entry::new("minecraft:emerald", 7)),
            "page 2 starts at unit slot 54"
        );
        assert!(second[1..].iter().all(Option::is_none));

        let tier1 = contents(TIER1, &[(0, "minecraft:diamond", 255)]);
        assert_eq!(
            tier1.menu_view_page(0),
            tier1.menu_view(),
            "a one-page tier's view is unchanged"
        );
    }

    #[test]
    fn a_menu_index_maps_to_its_unit_slot_on_the_page() {
        let unit = Contents::new(TIER4);
        assert_eq!(unit.menu_slot_at(0, 0), Some(0));
        assert_eq!(unit.menu_slot_at(0, 53), Some(53), "page 1's last slot");
        assert_eq!(unit.menu_slot_at(1, 0), Some(54), "page 2 starts at 54");
        assert_eq!(unit.menu_slot_at(1, 9), Some(63), "page 2's last unit slot");
        assert_eq!(
            unit.menu_slot_at(1, 10),
            None,
            "page 2's padding is not a unit slot"
        );
        assert_eq!(
            unit.menu_slot_at(1, 53),
            None,
            "a click past the tier is padding, not slot 107"
        );
        let tier1 = Contents::new(TIER1);
        assert_eq!(tier1.menu_slot_at(0, 7), Some(7));
        assert_eq!(
            tier1.menu_slot_at(0, 8),
            None,
            "tier 1's ninth cell is padding"
        );
    }

    #[test]
    fn only_a_multi_page_menu_names_the_page_in_its_title() {
        let tier1 = contents(TIER1, &[(0, "minecraft:diamond", 5)]);
        assert_eq!(
            tier1.menu_title_page(0),
            tier1.menu_title(),
            "a one-page menu keeps its plain title"
        );
        let tier4 = contents(TIER4, &[(0, "minecraft:diamond", 5)]);
        assert_eq!(
            tier4.menu_title_page(0),
            format!("{} (page 1/2)", tier4.menu_title())
        );
        assert_eq!(
            tier4.menu_title_page(1),
            format!("{} (page 2/2)", tier4.menu_title())
        );
        assert_eq!(
            tier4.menu_title_page(7),
            format!("{} (page 2/2)", tier4.menu_title()),
            "a page past the last reads as the last page"
        );
    }

    #[test]
    fn the_page_command_reads_a_one_based_page() {
        assert_eq!(parse("psu page 2"), Action::Page { page: 2 });
        assert_eq!(parse("/psu page 1"), Action::Page { page: 1 });
        assert_eq!(parse("psu page"), Action::Unknown, "a page needs a number");
        assert_eq!(parse("psu page 0"), Action::Unknown, "pages start at 1");
        assert_eq!(
            parse("psu page two"),
            Action::Unknown,
            "a page that is not a number is refused"
        );
        assert_eq!(parse("psu page 2 extra"), Action::Unknown);
    }

    #[test]
    fn a_menu_click_with_an_empty_cursor_withdraws_one_stack_at_most() {
        let unit = contents(TIER1, &[(0, "minecraft:diamond", 255)]);
        assert_eq!(
            menu_click_plan(&unit, 0, None, MenuButton::Left, 64),
            MenuMove::Withdraw {
                slot: 0,
                amount: 64
            },
            "a left click takes one vanilla stack, upstream's extract cap"
        );
        assert_eq!(
            menu_click_plan(&unit, 0, None, MenuButton::Right, 64),
            MenuMove::Withdraw { slot: 0, amount: 1 },
            "a right click takes one item"
        );
        assert_eq!(
            menu_click_plan(&unit, 1, None, MenuButton::Left, 64),
            MenuMove::Nothing,
            "an empty slot gives nothing"
        );
        assert_eq!(
            menu_click_plan(&unit, 8, None, MenuButton::Left, 64),
            MenuMove::Nothing,
            "slot 8 is padding past tier 1, not a ninth slot"
        );
    }

    #[test]
    fn a_menu_click_with_a_plain_cursor_deposits_only_what_the_slot_takes() {
        let unit = contents(TIER1, &[(0, "minecraft:diamond", 250)]);
        let cursor = CursorStack {
            item: "minecraft:diamond",
            count: 64,
            plain: true,
        };
        assert_eq!(
            menu_click_plan(&unit, 0, Some(cursor), MenuButton::Left, 64),
            MenuMove::Deposit { slot: 0, amount: 5 },
            "only the matching slot's room goes in"
        );
        assert_eq!(
            menu_click_plan(&unit, 1, Some(cursor), MenuButton::Right, 64),
            MenuMove::Deposit { slot: 1, amount: 1 },
            "a right click places one item into an empty slot"
        );
        let cobble = CursorStack {
            item: "minecraft:cobblestone",
            count: 10,
            plain: true,
        };
        assert_eq!(
            menu_click_plan(&unit, 0, Some(cobble), MenuButton::Left, 64),
            MenuMove::Nothing,
            "a different kind cannot enter a filled slot"
        );
        let fancy = CursorStack {
            item: "minecraft:diamond",
            count: 3,
            plain: false,
        };
        assert_eq!(
            menu_click_plan(&unit, 0, Some(fancy), MenuButton::Left, 64),
            MenuMove::Nothing,
            "a stack that is more than its item id cannot be stored"
        );
        let nested = CursorStack {
            item: "pocketstorage:psu_1",
            count: 1,
            plain: true,
        };
        assert_eq!(
            menu_click_plan(&unit, 2, Some(nested), MenuButton::Left, 64),
            MenuMove::Nothing,
            "a unit cannot hold a unit"
        );
        let full = contents(TIER1, &[(0, "minecraft:diamond", 255)]);
        assert_eq!(
            menu_click_plan(&full, 0, Some(cursor), MenuButton::Left, 64),
            MenuMove::Nothing,
            "a full slot takes nothing"
        );
    }

    #[test]
    fn the_menu_title_names_the_tier_and_its_exact_totals() {
        let unit = contents(
            TIER1,
            &[
                (0, "minecraft:diamond", 255),
                (1, "minecraft:cobblestone", 10),
            ],
        );
        assert_eq!(
            unit.menu_title(),
            "pocketstorage:psu_1: 2 of 8 kinds, 265 items"
        );
        assert_eq!(
            Contents::new(TIER2).menu_title(),
            "pocketstorage:psu_2: 0 of 16 kinds, 0 items"
        );
    }

    #[test]
    fn title_refresh_after_a_withdraw_names_the_new_totals_and_the_carried_stack_rides_along() {
        // The by-UUID click shape: B held 7 cobblestone + 5 dirt; the click
        // withdrew the cobblestone stack onto the cursor, leaving dirt only.
        // The still-open menu must re-title in place to the post-move totals,
        // and the carried 7-stack (max 64) fits a fresh cursor, so it rides.
        let after_withdraw = contents(TIER1, &[(1, "minecraft:dirt", 5)]);
        assert_eq!(
            title_refresh(&after_withdraw, Some((7, 64))),
            TitleRefresh::ReopenInPlace {
                title: "pocketstorage:psu_1: 1 of 8 kinds, 5 items".to_owned(),
            }
        );
    }

    #[test]
    fn title_refresh_after_a_deposit_names_the_restored_totals_with_no_carried_stack() {
        // Clicking the withdrawn stack back in empties the cursor; the title
        // refreshes to the restored totals with nothing to carry across.
        let after_deposit = contents(
            TIER1,
            &[(0, "minecraft:cobblestone", 7), (1, "minecraft:dirt", 5)],
        );
        assert_eq!(
            title_refresh(&after_deposit, None),
            TitleRefresh::ReopenInPlace {
                title: "pocketstorage:psu_1: 2 of 8 kinds, 12 items".to_owned(),
            }
        );
    }

    #[test]
    fn quick_move_out_takes_one_stack_from_a_filled_slot_with_an_empty_cursor() {
        // The by-UUID menu shape: B's cobblestone slot holds 7; a shift-click
        // with nothing on the cursor moves exactly that stack out.
        let unit = contents(
            TIER1,
            &[(0, "minecraft:cobblestone", 7), (1, "minecraft:dirt", 5)],
        );
        assert_eq!(
            quick_move_out_plan(&unit, 0, true, 64),
            QuickMove::MoveOut { slot: 0, amount: 7 }
        );
        // One stack at most (upstream's extract cap): a 255-count slot moves
        // one max stack, and the item's own max caps below that.
        let deep = contents(TIER1, &[(0, "minecraft:diamond", 255)]);
        assert_eq!(
            quick_move_out_plan(&deep, 0, true, 64),
            QuickMove::MoveOut {
                slot: 0,
                amount: 64
            }
        );
        assert_eq!(
            quick_move_out_plan(&deep, 0, true, 16),
            QuickMove::MoveOut {
                slot: 0,
                amount: 16
            }
        );
    }

    #[test]
    fn quick_move_out_moves_nothing_for_an_empty_slot_past_the_tier_or_a_loaded_cursor() {
        let unit = contents(TIER1, &[(1, "minecraft:dirt", 5)]);
        // An empty in-tier slot and a slot past the tier (menu padding).
        assert_eq!(quick_move_out_plan(&unit, 0, true, 64), QuickMove::Nothing);
        assert_eq!(quick_move_out_plan(&unit, 8, true, 64), QuickMove::Nothing);
        // Upstream's shift-give branch only runs with an empty cursor; with a
        // stack carried the click is the deposit branch, not a quick-move.
        assert_eq!(quick_move_out_plan(&unit, 1, false, 64), QuickMove::Nothing);
    }

    #[test]
    fn quick_move_in_tops_up_the_matching_slot_and_the_remainder_stays() {
        // The corrected shape: B's cobblestone slot has 5 room (250/255);
        // a shift-clicked 64-stack deposits exactly 5 and the remaining 59
        // stay in the player slot. Upstream's allowVoid would destroy the 59.
        let unit = contents(TIER1, &[(0, "minecraft:cobblestone", 250)]);
        assert_eq!(
            quick_move_in_plan(&unit, "minecraft:cobblestone", 64, true),
            QuickMoveIn::MoveIn {
                deposited: 5,
                remainder: 59
            }
        );
        // A stack that fits whole moves whole.
        assert_eq!(
            quick_move_in_plan(&unit, "minecraft:cobblestone", 5, true),
            QuickMoveIn::MoveIn {
                deposited: 5,
                remainder: 0
            }
        );
    }

    #[test]
    fn quick_move_in_takes_the_first_empty_slot_for_a_new_kind() {
        let unit = contents(TIER1, &[(1, "minecraft:dirt", 5)]);
        assert_eq!(
            quick_move_in_plan(&unit, "minecraft:cobblestone", 7, true),
            QuickMoveIn::MoveIn {
                deposited: 7,
                remainder: 0
            }
        );
    }

    #[test]
    fn quick_move_in_moves_nothing_when_full_or_invalid() {
        // Matching slot at capacity: nothing fits, the stack stays whole.
        let full_match = contents(TIER1, &[(0, "minecraft:cobblestone", 255)]);
        assert_eq!(
            quick_move_in_plan(&full_match, "minecraft:cobblestone", 64, true),
            QuickMoveIn::Nothing
        );
        // No matching slot and no empty slot (all 8 kinds held).
        let full_unit = contents(
            TIER1,
            &[
                (0, "minecraft:cobblestone", 1),
                (1, "minecraft:dirt", 1),
                (2, "minecraft:diamond", 1),
                (3, "minecraft:emerald", 1),
                (4, "minecraft:gold_ingot", 1),
                (5, "minecraft:iron_ingot", 1),
                (6, "minecraft:sand", 1),
                (7, "minecraft:gravel", 1),
            ],
        );
        assert_eq!(
            quick_move_in_plan(&full_unit, "minecraft:stone", 64, true),
            QuickMoveIn::Nothing
        );
        // Invalid clicks: a unit, a non-plain stack, an empty count/item.
        let unit = contents(TIER1, &[(0, "minecraft:cobblestone", 250)]);
        assert_eq!(
            quick_move_in_plan(&unit, "pocketstorage:psu_1", 1, true),
            QuickMoveIn::Nothing
        );
        assert_eq!(
            quick_move_in_plan(&unit, "minecraft:cobblestone", 64, false),
            QuickMoveIn::Nothing
        );
        assert_eq!(
            quick_move_in_plan(&unit, "minecraft:cobblestone", 0, true),
            QuickMoveIn::Nothing
        );
        assert_eq!(
            quick_move_in_plan(&unit, "", 64, true),
            QuickMoveIn::Nothing
        );
    }

    #[test]
    fn title_refresh_keeps_the_title_when_the_carried_stack_cannot_ride_along() {
        // A carried stack above its item's max can never land on the fresh
        // cursor a re-open starts with, and an empty "stack" is no stack:
        // both keep the old title (the menu_set_items fallback) rather than
        // risk the carried items.
        let unit = contents(TIER1, &[(0, "minecraft:diamond", 10)]);
        assert_eq!(
            title_refresh(&unit, Some((65, 64))),
            TitleRefresh::KeepTitle
        );
        assert_eq!(title_refresh(&unit, Some((0, 64))), TitleRefresh::KeepTitle);
    }

    #[test]
    fn a_tooltip_with_shift_down_names_the_tiers_capacity_and_both_gestures() {
        // Upstream's `appendHoverText` shift branch (PocketStorageUnit.java:67-74)
        // with the jar's lang text: the capacity line for the held tier, the
        // pickup-absorption line split over info2/info3, and the two hints.
        assert_eq!(
            tooltip_lines("pocketstorage:psu_1", true),
            vec![
                "Holds 8 different items, up to 255 of each.".to_owned(),
                "Automatically absorbs like items".to_owned(),
                "on pickup, voids excess.".to_owned(),
                "Sneak right-click a chest to deposit contents.".to_owned(),
                "Sneak left-click a chest to withdraw matching contents.".to_owned(),
            ]
        );
        assert_eq!(
            tooltip_lines("pocketstorage:psu_4", true)[0],
            "Holds 64 different items, up to 1048575 of each."
        );
        assert_eq!(
            tooltip_lines("pocketstorage:psu_2", true)[0],
            "Holds 16 different items, up to 4095 of each."
        );
        assert_eq!(
            tooltip_lines("pocketstorage:psu_3", true)[0],
            "Holds 32 different items, up to 65535 of each."
        );
    }

    #[test]
    fn a_tooltip_without_shift_asks_for_shift_and_nothing_more() {
        assert_eq!(
            tooltip_lines("pocketstorage:psu_1", false),
            vec!["Press <Shift> for info.".to_owned()]
        );
    }

    #[test]
    fn a_tooltip_for_anything_else_adds_no_lines() {
        assert!(tooltip_lines("minecraft:diamond", true).is_empty());
        assert!(tooltip_lines("minecraft:diamond", false).is_empty());
        assert!(tooltip_lines("pocketstorage:psu_5", true).is_empty());
    }

    #[test]
    fn a_minted_uuid_is_canonical_and_carries_its_first_eight() {
        // Upstream mints `UUID.randomUUID()` (PocketStorageUnit.getData) and
        // shows `ID: ` + its first 8 chars: the minted text is a canonical
        // version-4 UUID string and the prefix is its first group.
        let uuid = uuid_from_entropy(0x0123_4567_89ab_cdef_0123_4567_89ab_cdef);
        assert_eq!(uuid.len(), 36, "a canonical UUID string: {uuid}");
        assert!(is_uuid(&uuid), "the minted text parses as a UUID: {uuid}");
        assert_eq!(&uuid[14..15], "4", "version nibble: {uuid}");
        assert!(
            matches!(&uuid[19..20], "8" | "9" | "a" | "b"),
            "variant nibble: {uuid}"
        );
        assert_eq!(uuid_prefix(&uuid), Some(uuid[..8].to_owned()));
        assert_eq!(uuid_prefix(&uuid).unwrap().len(), 8);
    }

    #[test]
    fn the_advanced_id_line_needs_advanced_mode_and_a_valid_uuid() {
        // `appendHoverText`: advanced (F3+H) + a UUID on the stack adds
        // `ID: <first 8>`; without advanced, or with no/invalid UUID, nothing.
        let uuid = "9f3ac217-44b0-4c1d-8e2a-0123456789ab";
        assert_eq!(
            advanced_id_line(Some(uuid), true),
            Some("ID: 9f3ac217".to_owned())
        );
        assert_eq!(advanced_id_line(Some(uuid), false), None);
        assert_eq!(advanced_id_line(None, true), None);
        assert_eq!(advanced_id_line(Some("not-a-uuid"), true), None);
        assert_eq!(advanced_id_line(Some("9f3ac217"), true), None);
    }

    #[test]
    fn an_existing_uuid_is_preserved_and_a_missing_one_is_minted() {
        // `getData` keeps the stack's UUID (drop/pickup/upgrade preserve it)
        // and mints only when there is none worth keeping.
        let existing = "9f3ac217-44b0-4c1d-8e2a-0123456789ab";
        assert_eq!(uuid_or_mint(Some(existing), 0), existing);
        let minted = uuid_or_mint(None, 0x0123_4567_89ab_cdef_0123_4567_89ab_cdef);
        assert!(is_uuid(&minted), "the minted fallback is a UUID: {minted}");
        let replaced = uuid_or_mint(Some("garbage"), 0);
        assert!(
            is_uuid(&replaced),
            "an invalid stored value is re-minted: {replaced}"
        );
        assert_ne!(replaced, "garbage");
    }

    #[test]
    fn the_id_line_inserts_after_the_parts_lines_and_clamps_to_the_list() {
        // The global tooltip event sees name + part lines + component lines;
        // upstream's ID line sits right after the part (shift/prompt) lines.
        assert_eq!(id_line_insert_index(5, 9), 6);
        assert_eq!(id_line_insert_index(1, 3), 2);
        assert_eq!(id_line_insert_index(5, 4), 4);
    }

    #[test]
    fn the_tier_one_recipe_is_264s_ingredient_form() {
        // A carried recipe written in 1.21.1's object form (`{"item": …}`) never
        // crafts at 26.3 (measured, ARCHITECTURE.md §3): the tier-1 recipe must name
        // bare ids and `#tags` in its key, and it must be the jar's 3×3 shape.
        let file = include_str!("../data/pocketstorage/recipe/tier1.json");
        assert!(
            !file.contains("\"item\"") && !file.contains("\"tag\""),
            "the tier-1 recipe uses the 26.3 ingredient form, not 1.21.1's object form"
        );
        assert!(file.contains("\"#c:ingots/iron\""));
        assert!(file.contains("minecraft:crafting_shaped"));
        assert!(file.contains("\"ABA\"") && file.contains("\"CDC\""));
    }

    #[test]
    fn a_registry_line_round_trips_carried_and_dropped_locations() {
        // The world registry (`horizon-mod-data/pocketstorage/units.txt`,
        // upstream's `StorageManager` map) records where each minted unit
        // was last known: carried by whom, or dropped where. A line must
        // read back exactly, and an unknown or malformed line answers
        // nothing.
        let carried = UnitLocation::Carried {
            player: "9f3ac217-44b0-4c1d-8e2a-0123456789ab".to_owned(),
        };
        let dropped = UnitLocation::Dropped {
            dimension: "minecraft:the_end".to_owned(),
            x: 202.5,
            y: 101.0,
            z: -3.25,
        };
        let text = registry_with("", "11111111-2222-4333-8444-555555555555", &carried);
        let text = registry_with(&text, "9f3ac217-44b0-4c1d-8e2a-0123456789ab", &dropped);
        assert_eq!(
            registry_lookup(&text, "11111111-2222-4333-8444-555555555555"),
            Some(carried.clone())
        );
        assert_eq!(
            registry_lookup(&text, "9f3ac217-44b0-4c1d-8e2a-0123456789ab"),
            Some(dropped.clone())
        );
        assert_eq!(registry_lookup(&text, "not-a-uuid"), None);
        assert_eq!(
            registry_lookup("garbage line\n", "11111111-2222-4333-8444-555555555555"),
            None
        );
        assert_eq!(
            registry_lookup("", "11111111-2222-4333-8444-555555555555"),
            None
        );
    }

    #[test]
    fn a_registry_upsert_replaces_only_the_named_unit() {
        // Recording a unit's new location rewrites its line and leaves
        // every other unit's line (and order) intact; a line that does
        // not parse is dropped rather than carried forever.
        let a = "11111111-2222-4333-8444-555555555555";
        let b = "9f3ac217-44b0-4c1d-8e2a-0123456789ab";
        let first = UnitLocation::Carried {
            player: "aaaaaaaa-1111-4111-8111-111111111111".to_owned(),
        };
        let second = UnitLocation::Carried {
            player: "bbbbbbbb-2222-4222-8222-222222222222".to_owned(),
        };
        let text = registry_with("", a, &first);
        let text = registry_with(&text, b, &second);
        let dropped = UnitLocation::Dropped {
            dimension: "minecraft:overworld".to_owned(),
            x: 1.0,
            y: 64.0,
            z: 2.0,
        };
        let text = registry_with(&format!("{text}garbage\n"), a, &dropped);
        assert_eq!(registry_lookup(&text, a), Some(dropped.clone()));
        assert_eq!(registry_lookup(&text, b), Some(second.clone()));
        assert!(
            !text.contains("garbage"),
            "the malformed line is dropped: {text}"
        );
        // Lines come out sorted by uuid, one per unit.
        let lines: Vec<&str> = text.lines().collect();
        assert_eq!(lines.len(), 2, "one line per registered unit: {text}");
        assert!(
            lines[0].starts_with(a) && lines[1].starts_with(b),
            "sorted by uuid: {text}"
        );
    }

    #[test]
    fn a_recover_reads_a_uuid_and_only_answers_a_known_uncarried_unit() {
        // `/psu recover <uuid>` (upstream's `Recover`, permission 1): the
        // command reads its uuid, and the plan recovers only a unit the
        // registry knows that the caller does not already carry — an
        // unknown or malformed uuid, or a carried unit, is refused without
        // state change.
        let uuid = "9f3ac217-44b0-4c1d-8e2a-0123456789ab";
        assert_eq!(
            parse(&format!("psu recover {uuid}")),
            Action::RecoverByUuid {
                uuid: uuid.to_owned()
            }
        );
        assert_eq!(parse(&format!("psu recover {uuid} extra")), Action::Unknown);
        let known = UnitLocation::Dropped {
            dimension: "minecraft:the_end".to_owned(),
            x: 200.5,
            y: 101.0,
            z: 0.5,
        };
        assert_eq!(
            recover_plan(uuid, Some(&known), false),
            RecoverPlan::Recover
        );
        assert_eq!(recover_plan(uuid, None, false), RecoverPlan::Refuse);
        assert_eq!(recover_plan(uuid, Some(&known), true), RecoverPlan::Refuse);
        assert_eq!(
            recover_plan("garbage", Some(&known), false),
            RecoverPlan::Refuse
        );
    }

    #[test]
    fn a_registry_touch_sets_first_once_and_last_always() {
        // Upstream's `updateAccessRecords`: the first access sets
        // first+last, every later access replaces only last (and the
        // recorded location follows the touch). The location lookup —
        // recover's read — answers the same after a touch as before.
        let uuid = "9f3ac217-44b0-4c1d-8e2a-0123456789ab";
        let carried = UnitLocation::Carried {
            player: "aaaaaaaa-1111-4111-8111-111111111111".to_owned(),
        };
        let text = registry_touch("", uuid, &carried, "PlayerOne", 100);
        assert_eq!(registry_lookup(&text, uuid), Some(carried.clone()));
        assert_eq!(
            registry_entries(&text),
            vec![(
                uuid.to_owned(),
                carried.clone(),
                Some(AccessMeta {
                    first_player: "PlayerOne".to_owned(),
                    first_tick: 100,
                    last_player: "PlayerOne".to_owned(),
                    last_tick: 100,
                })
            )]
        );
        let dropped = UnitLocation::Dropped {
            dimension: "minecraft:the_end".to_owned(),
            x: 200.5,
            y: 102.0,
            z: 4.5,
        };
        let text = registry_touch(&text, uuid, &dropped, "PlayerTwo", 250);
        assert_eq!(registry_lookup(&text, uuid), Some(dropped.clone()));
        assert_eq!(
            registry_entries(&text)[0].2,
            Some(AccessMeta {
                first_player: "PlayerOne".to_owned(),
                first_tick: 100,
                last_player: "PlayerTwo".to_owned(),
                last_tick: 250,
            })
        );
    }

    #[test]
    fn legacy_registry_lines_still_parse_and_keep_their_meta() {
        // Back-compat: a 0.2.15 line (no meta group) still parses for
        // recover and lists with no access metadata, and a
        // location-only upsert (`registry_with`) preserves the meta a
        // line already carries instead of dropping it.
        let uuid = "9f3ac217-44b0-4c1d-8e2a-0123456789ab";
        let legacy = format!("{uuid} dropped minecraft:the_end 200.5 102.31999999284744 4.5\n");
        assert_eq!(
            registry_lookup(&legacy, uuid),
            Some(UnitLocation::Dropped {
                dimension: "minecraft:the_end".to_owned(),
                x: 200.5,
                y: 102.31999999284744,
                z: 4.5,
            })
        );
        assert_eq!(registry_entries(&legacy)[0].2, None);
        let carried = UnitLocation::Carried {
            player: "aaaaaaaa-1111-4111-8111-111111111111".to_owned(),
        };
        let text = registry_touch(&legacy, uuid, &carried, "PlayerOne", 100);
        let moved = registry_with(
            &text,
            uuid,
            &UnitLocation::Dropped {
                dimension: "minecraft:the_end".to_owned(),
                x: 1.0,
                y: 64.0,
                z: 2.0,
            },
        );
        assert_eq!(
            registry_entries(&moved)[0].2,
            Some(AccessMeta {
                first_player: "PlayerOne".to_owned(),
                first_tick: 100,
                last_player: "PlayerOne".to_owned(),
                last_tick: 100,
            })
        );
    }

    #[test]
    fn the_registry_listing_answers_empty_then_names_each_access() {
        // Upstream's list answer: "[ ]" for an empty registry, else per
        // unit a separator, the UUID's first 8 chars, and the
        // First/Last accessing player with its time (here the level's
        // game tick, rendered raw — the recorded deviation).
        assert_eq!(registry_listing_lines(""), vec!["[ ]".to_owned()]);
        assert_eq!(registry_listing_lines("garbage\n"), vec!["[ ]".to_owned()]);
        let uuid = "9f3ac217-44b0-4c1d-8e2a-0123456789ab";
        let carried = UnitLocation::Carried {
            player: "aaaaaaaa-1111-4111-8111-111111111111".to_owned(),
        };
        let text = registry_touch("", uuid, &carried, "PlayerOne", 100);
        let text = registry_touch(&text, uuid, &carried, "PlayerTwo", 250);
        assert_eq!(
            registry_listing_lines(&text),
            vec![
                "===========================".to_owned(),
                "9f3ac217...".to_owned(),
                "First: PlayerOne".to_owned(),
                "100".to_owned(),
                "Last: PlayerTwo".to_owned(),
                "250".to_owned(),
            ]
        );
        // A legacy line with no metadata lists empty names at tick 0,
        // as upstream renders a never-opened unit's zeroed metadata.
        let legacy = format!("{uuid} carried aaaaaaaa-1111-4111-8111-111111111111\n");
        let lines = registry_listing_lines(&legacy);
        assert_eq!(lines[2], "First: ");
        assert_eq!(lines[3], "0");
        assert_eq!(lines[4], "Last: ");
        assert_eq!(lines[5], "0");
    }

    #[test]
    fn a_registry_command_reads_the_registry_word() {
        // `/psu list` stays the held readout (the recorded slice-1
        // deviation); the registry listing is its own subcommand.
        assert_eq!(parse("psu registry"), Action::RegistryList);
        assert_eq!(parse("psu registry extra"), Action::Unknown);
    }

    #[test]
    fn the_registry_filters_answer_only_the_matching_players_blocks() {
        // Upstream's firstOpenedBy/lastOpenedBy (commands/List.java:81-115):
        // a unit's block is sent only when the recorded first (resp. last)
        // accessing player equals the queried name, case-insensitively.
        let a = "11111111-2222-4333-8444-555555555555";
        let b = "9f3ac217-44b0-4c1d-8e2a-0123456789ab";
        let carried = UnitLocation::Carried {
            player: "aaaaaaaa-1111-4111-8111-111111111111".to_owned(),
        };
        let mut text = registry_touch("", a, &carried, "PlayerOne", 100);
        text = registry_touch(&text, a, &carried, "PlayerTwo", 250);
        text = registry_touch(&text, b, &carried, "PlayerTwo", 300);
        // firstOpenedBy PlayerOne: only a's block, both access lines kept.
        assert_eq!(
            registry_listing_lines_filtered(&text, RegistryAccess::First, "PLAYERONE"),
            vec![
                "===========================".to_owned(),
                "11111111...".to_owned(),
                "First: PlayerOne".to_owned(),
                "100".to_owned(),
                "Last: PlayerTwo".to_owned(),
                "250".to_owned(),
            ],
            "firstOpenedBy matches the first player only, case-insensitively"
        );
        // lastOpenedBy PlayerTwo: both blocks (a last touched by PlayerTwo,
        // b first-and-last PlayerTwo), sorted by UUID.
        let last_two = registry_listing_lines_filtered(&text, RegistryAccess::Last, "PlayerTwo");
        assert_eq!(
            last_two.len(),
            12,
            "lastOpenedBy PlayerTwo answers both blocks"
        );
        assert_eq!(last_two[1], "11111111...".to_owned());
        assert_eq!(last_two[7], "9f3ac217...".to_owned());
        // lastOpenedBy PlayerOne matches nothing: a's last is PlayerTwo.
        assert_eq!(
            registry_listing_lines_filtered(&text, RegistryAccess::Last, "PlayerOne"),
            vec!["[ ]".to_owned()],
            "a name no unit's last access names answers the empty form"
        );
        // A legacy line with no metadata never matches any name.
        let legacy = format!("{b} carried aaaaaaaa-1111-4111-8111-111111111111\n");
        assert_eq!(
            registry_listing_lines_filtered(&legacy, RegistryAccess::First, "PlayerOne"),
            vec!["[ ]".to_owned()]
        );
    }

    #[test]
    fn a_registry_filter_command_reads_its_player_name() {
        assert_eq!(
            parse("psu registry firstOpenedBy PlayerOne"),
            Action::RegistryFirstOpenedBy {
                player: "PlayerOne".to_owned()
            }
        );
        assert_eq!(
            parse("psu registry lastOpenedBy PlayerTwo"),
            Action::RegistryLastOpenedBy {
                player: "PlayerTwo".to_owned()
            }
        );
        assert_eq!(parse("psu registry firstOpenedBy"), Action::Unknown);
        assert_eq!(
            parse("psu registry firstOpenedBy PlayerOne extra"),
            Action::Unknown
        );
        assert_eq!(parse("psu registry bogusFilter PlayerOne"), Action::Unknown);
    }

    #[test]
    fn a_drag_step_reads_its_stage_and_kind() {
        // The ClickType QUICK_CRAFT header: button & 3 is the stage (0 start,
        // 1 add, 2 end), button >> 2 the kind (0 split, 1 single, 2 clone).
        assert_eq!(drag_step(0), Some(DragStep::Start(DragKind::Split)));
        assert_eq!(drag_step(1), Some(DragStep::Add));
        assert_eq!(drag_step(2), Some(DragStep::End));
        assert_eq!(drag_step(4), Some(DragStep::Start(DragKind::Single)));
        assert_eq!(drag_step(5), Some(DragStep::Add));
        assert_eq!(drag_step(6), Some(DragStep::End));
        assert_eq!(
            drag_step(8),
            None,
            "a clone drag needs infinite materials and is not carried"
        );
        assert_eq!(drag_step(3), None, "stage 3 is no stage: the drag resets");
    }

    #[test]
    fn a_split_drag_divides_the_cursor_over_the_dragged_slots() {
        let unit = contents(TIER1, &[(0, "minecraft:cobblestone", 250)]);
        let cursor = CursorStack {
            item: "minecraft:cobblestone",
            count: 64,
            plain: true,
        };
        let plan = drag_plan(&unit, &[0, 4], cursor, DragKind::Split);
        assert_eq!(
            plan.deposits,
            vec![(0, 5), (4, 32)],
            "the matching slot takes its room first, the empty one the even share"
        );
        assert_eq!(plan.total, 37);
    }

    #[test]
    fn a_single_drag_puts_one_item_in_each_slot() {
        let unit = contents(TIER1, &[]);
        let cursor = CursorStack {
            item: "minecraft:diamond",
            count: 10,
            plain: true,
        };
        assert_eq!(
            drag_plan(&unit, &[2, 5], cursor, DragKind::Single).deposits,
            vec![(2, 1), (5, 1)]
        );
    }

    #[test]
    fn a_drag_spends_nothing_on_a_slot_of_another_kind_or_a_cursor_it_cannot_store() {
        let unit = contents(TIER1, &[(1, "minecraft:dirt", 7)]);
        let cursor = CursorStack {
            item: "minecraft:cobblestone",
            count: 64,
            plain: true,
        };
        let plan = drag_plan(&unit, &[1, 4], cursor, DragKind::Split);
        assert_eq!(
            plan.deposits,
            vec![(4, 32)],
            "the dirt slot takes no cobblestone, and it still splits the drag"
        );
        let fancy = CursorStack {
            item: "minecraft:cobblestone",
            count: 64,
            plain: false,
        };
        assert_eq!(drag_plan(&unit, &[4], fancy, DragKind::Split).total, 0);
        let nested = CursorStack {
            item: "pocketstorage:psu_1",
            count: 1,
            plain: true,
        };
        assert_eq!(drag_plan(&unit, &[4], nested, DragKind::Split).total, 0);
    }

    #[test]
    fn a_drag_into_a_full_slot_takes_nothing_and_keeps_the_rest_for_the_others() {
        let unit = contents(TIER1, &[(0, "minecraft:cobblestone", 255)]);
        let cursor = CursorStack {
            item: "minecraft:cobblestone",
            count: 64,
            plain: true,
        };
        let plan = drag_plan(&unit, &[0, 4], cursor, DragKind::Split);
        assert_eq!(
            plan.deposits,
            vec![(4, 32)],
            "a full slot contributes its share to nobody"
        );
        assert_eq!(plan.total, 32);
    }

    #[test]
    fn the_drag_share_is_vanillas_split_capped_by_each_slots_room() {
        // Vanilla's quick_craft_count: an even split (floor) for a left drag,
        // one item for a right drag, each slot capped by its room and by what
        // the cursor has left. The in-game case is one unit cell with 5 room
        // and one empty player slot: 64 over two slots is 32 each, the unit
        // takes its 5, the player slot its 32, and 27 stay on the cursor.
        assert_eq!(drag_shares(64, &[5, 64], DragKind::Split), vec![5, 32]);
        assert_eq!(
            drag_shares(64, &[64, 5], DragKind::Split),
            vec![32, 5],
            "the split is the same whichever slot comes first"
        );
        assert_eq!(
            drag_shares(64, &[0, 255], DragKind::Split),
            vec![0, 32],
            "a full slot takes nothing and keeps its share out of nobody else's"
        );
        assert_eq!(drag_shares(64, &[5, 64], DragKind::Single), vec![1, 1]);
        assert_eq!(
            drag_shares(10, &[64, 64, 64], DragKind::Split),
            vec![3, 3, 3],
            "the floor leaves the remainder on the cursor"
        );
        assert_eq!(drag_shares(2, &[64, 64], DragKind::Split), vec![1, 1]);
        assert_eq!(
            drag_shares(1, &[64, 64], DragKind::Split),
            vec![0, 0],
            "one item over two slots is no share at all"
        );
        assert_eq!(drag_shares(5, &[4, 0], DragKind::Split), vec![2, 0]);
        assert_eq!(drag_shares(0, &[64], DragKind::Split), vec![0]);
        assert_eq!(drag_shares(64, &[], DragKind::Split), Vec::<u32>::new());
    }

    #[test]
    fn a_drag_room_is_the_matching_room_an_empty_capacity_or_nothing() {
        // What a unit cell offers a drag: its own entry's room, a whole
        // capacity for an empty slot, nothing for another kind or past the tier.
        let unit = contents(
            TIER1,
            &[(0, "minecraft:cobblestone", 250), (1, "minecraft:dirt", 7)],
        );
        assert_eq!(unit.drag_room(0, "minecraft:cobblestone"), 5);
        assert_eq!(unit.drag_room(2, "minecraft:cobblestone"), 255);
        assert_eq!(unit.drag_room(1, "minecraft:cobblestone"), 0);
        assert_eq!(unit.drag_room(8, "minecraft:cobblestone"), 0);
    }

    #[test]
    fn a_drag_deposit_lands_in_its_own_slot_and_never_past_the_capacity() {
        let mut unit = contents(TIER1, &[(0, "minecraft:cobblestone", 250)]);
        assert_eq!(
            unit.deposit_at(0, "minecraft:cobblestone", 10),
            5,
            "the tier's capacity caps it"
        );
        assert_eq!(
            unit.deposit_at(3, "minecraft:diamond", 4),
            4,
            "an empty slot takes a new kind"
        );
        assert_eq!(
            unit.deposit_at(0, "minecraft:diamond", 1),
            0,
            "a filled slot keeps its kind"
        );
        assert_eq!(
            unit.deposit_at(99, "minecraft:diamond", 1),
            0,
            "past the tier is no slot"
        );
        assert_eq!(unit.get(3).map(|entry| entry.count), Some(4));
    }
}
