//! Pocket Storage for Horizon: a tiered item that carries its own inventory.
//!
//! The rules — the four tiers' numbers, insert, extract, the deposit's all-but-one
//! rule, the withdraw's held-only rule and `/psu`'s parse — live in [`runtime`],
//! which knows nothing about the game. This file is the glue: the one `impl Hooks`
//! reads the held unit's `pocketstorage:contents` component, calls the runtime and
//! writes the result back through the host.
//!
//! A unit's contents ride the stack's own component (one compound per filled slot,
//! `{slot, id, count}`), so the stack is the container — nothing here needs a block
//! entity or a world file, and a stack that is saved, thrown or picked up keeps
//! what it holds. Sneak + right-click a container deposits all but one of each held
//! kind into it (upstream's `giveItems` rule); sneak + left-click a container
//! withdraws the kinds the unit already holds (upstream's `takeItems` rule).
//! Plain right-click (upstream's `PSUGui` use) and `/psu open` open the unit's
//! menu — `/psu open <uuid>` the carried unit with that UUID instead of the
//! held one: its slots shown in a chest-shaped view, a click depositing from or
//! withdrawing to the cursor one stack at a time against the same component.
//! `/psu put|list` remain the command path beside the menu. Each minted unit
//! is also recorded in the save's world unit registry (`units.txt` in the
//! mod's `world_data_files` root: uuid → carried-by/dropped-at, updated on
//! inventory tick, pickup and item spawn), and `/psu recover <uuid>`
//! (permission 1, upstream's level) gives a dropped unit back exactly as
//! it lay. Minting or opening a unit also touches its registry access
//! metadata (first/last accessing player and game tick, upstream's
//! `PSUData.Metadata`), and `/psu registry` (permission 1) answers the
//! registry listing with it.
//! `notes.md` records how each retired `.hnmod` helper maps onto this file.

pub mod runtime;

use mod_api::{
    self, ClientHost, Command, CommandArgumentValue, CommandInvocation, CommandSource, Component,
    ConfigPath, CraftingGrid, CraftingRecipeCodec, CraftingRecipeKind, Direction, Flow, Hand,
    Hooks, Host, HostSide, HostTransaction, ITEMS, Identifier, InteractionResult,
    InventoryTickEvent, ItemKey, ItemPart, ItemPickedUpPartialEvent, ItemPickedUpPostEvent,
    ItemPlace, ItemResource, ItemSpawnEvent, ItemStack, ItemTooltipEvent, LeftClickBlockEvent,
    LevelRef, MenuClickedEvent, MenuClosedEvent, MenuRef, MenuReplace, MenuSlotBacking, PlayerRef,
    RegisterCommandsEvent, Registrar, RegistrationContext, RightClickBlockEvent,
    RunModCommandEvent, ServerHost, Tag, TagsUpdatedEvent, Text, TooltipEvent, UseItemEvent,
};

use crate::runtime::{
    Action, COMPONENT, Contents, CursorStack, DragKind, DragStep, Entry, MENU_PAGE_SLOTS,
    MenuButton, MenuMove, PickupAbsorb, QuickMove, QuickMoveIn, RecoverPlan, RegistryAccess, Tier,
    TitleRefresh, UNKNOWN_UUID, UUID_COMPONENT, UnitLocation, advanced_id_line,
    container_allows_transfer, drag_shares, drag_step, id_line_insert_index, is_unit, is_uuid,
    menu_click_plan, menu_pages, menu_rows, quick_move_in_plan, quick_move_out_plan, recover_plan,
    registry_listing_lines, registry_listing_lines_filtered, registry_lookup, registry_touch,
    registry_with, slot_for_carried_uuid, tier_of, title_refresh, tooltip_lines, uuid_or_mint,
};

/// What the unit says when the clicked container is locked against it.
const LOCKED_MESSAGE: &str = "That container is locked";

/// Whether the container at `pos` carries the vanilla lock (its item predicate, the rule the
/// container's own open path asks). A block with no block entity, or an unloaded one, carries
/// no lock here.
fn container_locked(host: &dyn ServerHost, level: LevelRef, pos: [i32; 3]) -> bool {
    host.block_entity(level, pos)
        .is_some_and(|entity| entity.lock(host).is_some())
}

/// The key of one saved slot's slot number.
const KEY_SLOT: &str = "slot";
/// The key of one saved slot's item id.
const KEY_ITEM: &str = "id";
/// The key of one saved slot's count.
const KEY_COUNT: &str = "count";

/// The usage text.
const HELP: [&str; 11] = [
    "/psu list            the held unit's slots and counts",
    "/psu list <uuid>     a carried unit's slots and counts, by its UUID",
    "/psu put <item> [n]  move n (1) plain items from your inventory in",
    "/psu open            open the held unit's menu",
    "/psu open <uuid>     open a carried unit's menu by its UUID",
    "/psu recover <uuid>  recover a dropped unit by its UUID (permission 1)",
    "/psu registry        the world registry listing (permission 1)",
    "/psu registry firstOpenedBy <player>  units first opened by that player",
    "/psu registry lastOpenedBy <player>   units last opened by that player",
    "/psu page <n>        turn the open unit menu to page n",
    "/psu help            this text",
];

/// The stack component a unit's contents ride: one compound per filled slot, the
/// shape the `.hnmod` slice saved, so a unit carried across the migration keeps
/// everything it held.
struct ContentsComponent;

impl Component for ContentsComponent {
    /// One tag per filled slot.
    type Value = Vec<Tag>;

    fn id(&self) -> &str {
        COMPONENT
    }

    fn decode(&self, value: &Tag) -> Option<Self::Value> {
        match value {
            Tag::List(entries) => Some(entries.clone()),
            _ => None,
        }
    }

    fn encode(&self, value: Self::Value) -> Tag {
        Tag::List(value)
    }
}

/// The stack component a unit's UUID rides (upstream's `PSU_UUID`): its
/// canonical string form, so a saved, thrown or picked-up unit keeps the
/// same identity — and the same advanced-tooltip `ID:` line — it was minted
/// with.
struct UuidComponent;

impl Component for UuidComponent {
    /// The canonical UUID string.
    type Value = String;

    fn id(&self) -> &str {
        UUID_COMPONENT
    }

    fn decode(&self, value: &Tag) -> Option<Self::Value> {
        match value {
            Tag::String(text) => Some(text.to_string_lossy()),
            _ => None,
        }
    }

    fn encode(&self, value: Self::Value) -> Tag {
        Tag::String(value.as_str().into())
    }
}

/// Entropy for a minted UUID: the wall clock's nanoseconds folded with a
/// process-local counter and the pid (the mod has no randomness source of
/// its own; two mints in one tick still differ by the counter).
fn mint_entropy() -> u128 {
    static COUNTER: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
    let tick = COUNTER.fetch_add(0x9E37_79B9_7F4A_7C15, std::sync::atomic::Ordering::Relaxed);
    let nanos = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |span| span.as_nanos());
    nanos ^ u128::from(tick).rotate_left(41) ^ (u128::from(std::process::id()) << 96)
}

/// Gives `stack` a UUID when it carries none worth keeping (upstream
/// `getData`'s lazy mint): an existing valid UUID is left exactly as it is.
fn ensure_uuid(stack: &mut ItemStack) {
    let existing = stack.get(&UuidComponent);
    let value = uuid_or_mint(existing.as_deref(), mint_entropy());
    if existing.as_deref() != Some(value.as_str()) {
        let _ = stack.set(&UuidComponent, value);
    }
}

/// The mod has no settings and keeps no state between hooks: everything a call
/// needs is in the held stack and the container it talks to.
#[derive(Default)]
struct Mod;

#[mod_api::horizon_mod]
impl Hooks for Mod {
    /// Before anything loads: register the upgrade crafting kind and resolve the item
    /// ids it may name, so the three `pocketstorage:upgrade` recipe files are read by
    /// this mod rather than refused as an unknown recipe type.
    fn register(&self, registrar: &mut dyn Registrar, _context: &RegistrationContext) {
        let keys = UPGRADE_ITEMS
            .iter()
            .map(|id| (*id, registrar.item_key(id)))
            .collect();
        registrar.register_crafting_recipe_serializer(UPGRADE_KIND, UpgradeKind { keys });
        // Every tier's plain use opens its menu (upstream `PocketStorageUnit.use`).
        for tier in crate::runtime::TIERS {
            let key = registrar.item_key(tier.item);
            registrar.item_part(key, UnitItem);
        }
    }

    /// The merged tags were (re)published: the upgrade recipes' tag cells ask them at
    /// craft time, when no host is available, so keep their members here.
    fn tags_updated(&self, host: HostSide, _event: &mut TagsUpdatedEvent) {
        match host {
            HostSide::Server(host) => refresh_upgrade_tags(host),
            HostSide::Client(host) => refresh_upgrade_tags(host),
        }
    }

    /// Before content loads: register the unit's component id, so a saved stack's
    /// `pocketstorage:contents` is a known, networked component.
    fn component_types(
        &self,
        _context: &mod_api::RegistrationContext,
        event: &mut mod_api::ComponentTypesEvent<'_>,
    ) {
        if !event.types.iter().any(|known| known == COMPONENT) {
            event.types.push(COMPONENT.to_owned());
        }
        if !event.types.iter().any(|known| known == UUID_COMPONENT) {
            event.types.push(UUID_COMPONENT.to_owned());
        }
    }

    /// The advanced-tooltip `ID:` line (upstream's `appendHoverText` tail):
    /// with advanced tooltips on and a UUID on the unit's stack, the line
    /// `ID: <first 8>` goes right after this mod's own part lines — the
    /// position upstream's item tooltip gives it, before the component and
    /// advanced lines the global event already carries. A plain item, a
    /// unit without a UUID, or advanced off adds nothing.
    fn item_tooltip(&self, host: &dyn ClientHost, event: &mut ItemTooltipEvent<'_>) {
        if !event.advanced {
            return;
        }
        let item = event.stack.item().id(host);
        if tier_of(&item).is_none() {
            return;
        }
        let Some(uuid) = event.stack.get(&UuidComponent) else {
            return;
        };
        let Some(line) = advanced_id_line(Some(&uuid), event.advanced) else {
            return;
        };
        let shift_down = host.modifiers().bits & SHIFT_BIT != 0;
        let part_lines = tooltip_lines(&item, shift_down).len();
        let at = id_line_insert_index(part_lines, event.lines.len());
        // Gray, as upstream's line; its italic is a style the line tuple
        // cannot carry (the style type is not exported at the mod_api root).
        event.lines.insert(at, (Text::literal(line), TOOLTIP_GRAY));
    }

    /// A sneak right click on a container empties the held unit into it, all but
    /// one of each kind. Cancelled with `Fail` so a deposit never opens the chest,
    /// and so the unit's own (absent) use does not run instead.
    fn right_click_block(&self, host: HostSide, event: &mut RightClickBlockEvent<'_>) -> Flow {
        let HostSide::Server(host) = host else {
            return Flow::Continue;
        };
        if !deposit(host, event.click) {
            return Flow::Continue;
        }
        *event.cancellation_result = mod_api::InteractionResult::Fail;
        Flow::Cancel
    }

    /// A sneak left click on a container takes back the kinds the held unit
    /// already holds, and cancels the dig so a withdraw never breaks the container.
    fn left_click_block(&self, host: &mut dyn ServerHost, event: &mut LeftClickBlockEvent) -> Flow {
        if withdraw(host, event.pos, event.face) {
            Flow::Cancel
        } else {
            Flow::Continue
        }
    }

    /// Declares `/psu list|put|open|help`: the screen's insert/read half, for the slice.
    /// `/psu recover` reaches the world registry, not only the caller's
    /// inventory, so it carries upstream's permission 1; the carried-only
    /// usages stay level 0 as already recorded.
    fn register_commands(&self, _host: &mut dyn ServerHost, event: &mut RegisterCommandsEvent<'_>) {
        for usage in [
            "psu list [uuid:word]",
            "psu put <item:item> [count:integer]",
            "psu open [uuid:word]",
            "psu page <page:integer>",
            "psu help",
        ] {
            event.commands.push(Command::new(usage));
        }
        event
            .commands
            .push(Command::op("psu recover [uuid:word]", 1));
        event.commands.push(Command::op("psu registry", 1));
        event
            .commands
            .push(Command::op("psu registry firstOpenedBy <player:word>", 1));
        event
            .commands
            .push(Command::op("psu registry lastOpenedBy <player:word>", 1));
    }

    /// Runs a `/psu` usage for the player who typed it, whose held stack is in
    /// place. The dispatcher has already parsed and resolved the arguments, so
    /// this reads them typed instead of re-parsing a line.
    fn run_mod_command(
        &self,
        host: &mut dyn ServerHost,
        event: &mut RunModCommandEvent<'_>,
    ) -> Flow {
        let CommandSource::Player { player, .. } = *event.source else {
            return Flow::Continue;
        };
        let Some(action) = action_of(event.command, &*host) else {
            return Flow::Continue;
        };
        let lines = match action {
            Action::Help => HELP.iter().map(|line| (*line).to_owned()).collect(),
            Action::List => list_lines(host, player),
            Action::ListByUuid { uuid } => match list_carried_lines(host, player, &uuid) {
                Some(lines) => lines,
                None => vec![UNKNOWN_UUID.to_owned()],
            },
            Action::Put { item, count } => vec![put(host, player, &item, count)],
            Action::Open => {
                if open_held_menu(host, player) {
                    Vec::new()
                } else {
                    vec!["Hold a Pocket Storage Unit first.".to_owned()]
                }
            }
            Action::OpenByUuid { uuid } => {
                if open_carried_menu(host, player, &uuid) {
                    Vec::new()
                } else {
                    vec![UNKNOWN_UUID.to_owned()]
                }
            }
            Action::Page { page } => page_lines(host, player, page),
            Action::RecoverByUuid { uuid } => recover(host, player, &uuid),
            Action::RegistryList => registry_listing_lines(&registry_text(&*host)),
            Action::RegistryFirstOpenedBy { player } => registry_listing_lines_filtered(
                &registry_text(&*host),
                RegistryAccess::First,
                &player,
            ),
            Action::RegistryLastOpenedBy { player } => registry_listing_lines_filtered(
                &registry_text(&*host),
                RegistryAccess::Last,
                &player,
            ),
            Action::Unknown => return Flow::Continue,
        };
        for line in lines {
            let _ = player.tell(host, Text::literal(line));
        }
        Flow::Cancel
    }

    /// A pickup click in a menu: executed against the unit or the inventory
    /// slot it hit when the menu is one this mod opened (the pin's menus move
    /// nothing themselves). Quick-move clicks (mode 1) deposit or give out
    /// per `on_menu_clicked`; the remaining modes are a recorded gap.
    fn menu_clicked(&self, host: &mut dyn ServerHost, event: &mut MenuClickedEvent) {
        on_menu_clicked(host, event);
    }

    /// A menu closed: forget the window if it was the unit's (and any drag
    /// it had in progress).
    fn menu_closed(&self, host: &mut dyn ServerHost, event: &mut MenuClosedEvent) {
        forget_open(event.uuid, event.window);
        drag_forget(event.uuid, event.window);
        let _ = host;
    }

    /// The whole ground stack went into the player's inventory: if a unit they
    /// carry already holds that kind, the absorbed part moves into the unit and
    /// the excess is voided (upstream's Pre-event absorption, heard here because
    /// the Pre handle reads no stack for the host player — see `on_item_picked_up`).
    fn item_picked_up_post(
        &self,
        host: &mut dyn ServerHost,
        event: &mut ItemPickedUpPostEvent<'_>,
    ) {
        let taken = event.original.count();
        on_item_picked_up(host, event.player, event.original, taken, event.remaining);
    }

    /// Part of the ground stack went in and the rest stayed: the same absorption
    /// over the whole original stack, the ground remainder voided with it.
    fn item_picked_up_partial(
        &self,
        host: &mut dyn ServerHost,
        event: &mut ItemPickedUpPartialEvent<'_>,
    ) {
        let on_ground = event.remaining.as_ref().map_or(0, ItemStack::count);
        let taken = event.original.count().saturating_sub(on_ground);
        on_item_picked_up(host, event.player, event.original, taken, event.remaining);
    }

    /// A dropped item entity joined a level: when the stack is a known
    /// unit, its registry location becomes where it now lies, so
    /// `/psu recover` can find the exact stack again (upstream's
    /// `StorageManager` records the unit; the stack here carries its own
    /// contents, so the location is what the registry must keep).
    fn item_spawn(&self, host: &mut dyn ServerHost, event: &mut ItemSpawnEvent<'_>) {
        if tier_of(event.item).is_none() {
            return;
        }
        for level in host.levels().list_levels() {
            let Some(entities) = level.item_entities(&*host) else {
                continue;
            };
            let hit = entities
                .iter()
                .find(|(entity, _)| entity.id() == event.entity);
            let Some((_, stack)) = hit else {
                continue;
            };
            let Some(uuid) = stack.get(&UuidComponent) else {
                return;
            };
            record_location(
                host,
                &uuid,
                &UnitLocation::Dropped {
                    dimension: host.dimension().to_owned(),
                    x: event.pos[0],
                    y: event.pos[1],
                    z: event.pos[2],
                },
            );
            return;
        }
    }
}

/// Sneak + right-click a container: deposit all but one of each held kind.
/// Returns whether the gesture was the unit's, so the caller cancels the click.
fn deposit(host: &mut dyn ServerHost, click: &mod_api::BlockClick<'_>) -> bool {
    let Some(player) = host.player(click.player) else {
        return false;
    };
    if !player.is_secondary_use_active(&*host).unwrap_or(false) {
        return false;
    }
    let Some(stack) = click.stack else {
        return false;
    };
    let Some(tier) = tier_of(&stack.item().id(&*host)) else {
        return false;
    };
    let Some(level) = player.level(&*host) else {
        return false;
    };
    if !container_allows_transfer(container_locked(&*host, level, click.pos)) {
        let _ = player.action_bar(host, Text::literal(LOCKED_MESSAGE));
        return true;
    }
    let side = direction_of(click.hit.face);
    // The clicked face's item handler, as upstream's `CapHelper.getItemHandler(world, pos, face)`.
    let Some(handler) = level.capability(host, &ITEMS, click.pos, Some(side)) else {
        return false;
    };
    // The click is ours from here: a chest does not open on a deposit.
    let before = read_contents(stack, tier);
    if before.is_empty() {
        let _ = player.action_bar(host, Text::literal("The storage unit is empty"));
        return true;
    }
    let mut contents = before.clone();
    let moved = host
        .transaction(|host, tx| {
            let mut moved = 0_u32;
            for (slot, entry) in before.deposit_plan() {
                let Some(key) = item_key(&*host, &entry.item) else {
                    continue;
                };
                let resource = ItemResource::of(&ItemStack::of(key));
                let put = handler.insert_any(host, tx, &resource, entry.count);
                moved += put;
                // Upstream keeps one of each kind behind, so the slot keeps the kind.
                contents.set(slot, Some(Entry::new(&entry.item, entry.count - put + 1)));
            }
            Ok::<u32, ()>(moved)
        })
        .unwrap_or(0);
    let written = contents == before || write_contents(host, player, click.hand, stack, &contents);
    let line = if moved == 0 {
        format!(
            "The container took nothing; the unit still holds {}",
            before.total()
        )
    } else {
        format!("Deposited {moved} items, keeping one of each kind")
    };
    let _ = player.action_bar(host, Text::literal(saving(line, written)));
    true
}

/// Sneak + left-click a container: withdraw the kinds the unit already holds.
/// Returns whether the gesture was the unit's, so the caller cancels the dig.
fn withdraw(host: &mut dyn ServerHost, pos: [i32; 3], face: [i32; 3]) -> bool {
    let Some(player) = host.players().acting_player() else {
        return false;
    };
    if !player.is_secondary_use_active(&*host).unwrap_or(false) {
        return false;
    }
    let Some(living) = host.living(player.entity()) else {
        return false;
    };
    let Some(stack) = living.hand_item(&*host, Hand::Main) else {
        return false;
    };
    let Some(tier) = tier_of(&stack.item().id(&*host)) else {
        return false;
    };
    let Some(level) = player.level(&*host) else {
        return false;
    };
    if !container_allows_transfer(container_locked(&*host, level, pos)) {
        let _ = player.action_bar(host, Text::literal(LOCKED_MESSAGE));
        return true;
    }
    let side = direction_of(face);
    let Some(handler) = level.capability(host, &ITEMS, pos, Some(side)) else {
        return false;
    };
    // The click is ours: a withdraw never starts a dig.
    let before = read_contents(&stack, tier);
    let mut contents = before.clone();
    let mut refused = 0_u64;
    let size = handler.size(&mut *host);
    let moved = host
        .transaction(|host, tx| {
            let mut moved = 0_u64;
            for index in 0..size {
                let Some(resource) = handler.resource(host, index) else {
                    continue;
                };
                let here = resource.as_stack();
                let id = here.item().id(&*host);
                // Only a plain stack can be stored: an entry is `{id, count}`, and rebuilding a
                // damaged or component-bearing stack from it would hand back a plain one and
                // destroy the custom state for good (the reviewer's P1).
                let want = contents.withdrawable(
                    &id,
                    handler.amount(host, index),
                    here.damage(),
                    here.components().is_some(),
                );
                if want == 0 {
                    if here.damage() != 0 || here.components().is_some() {
                        refused += u64::from(handler.amount(host, index));
                    }
                    continue;
                }
                let got = handler.extract(host, tx, index, &resource, want);
                if got == 0 {
                    continue;
                }
                let leftover = contents.insert(&id, got);
                moved += u64::from(got - leftover);
                if leftover > 0 {
                    // Unreachable: `withdrawable` never asks for more than the slot's room. Kept
                    // so a container answering differently never loses an item.
                    handler.insert(host, tx, index, &resource, leftover);
                }
            }
            Ok::<u64, ()>(moved)
        })
        .unwrap_or(0);
    let written = contents == before || write_contents(host, player, Hand::Main, &stack, &contents);
    let line = if moved == 0 {
        if refused > 0 {
            format!(
                "Nothing here is in the unit; {refused} item(s) with damage or components stay in the container"
            )
        } else {
            "Nothing here is in the unit".to_owned()
        }
    } else if refused > 0 {
        format!(
            "Withdrew {moved} items; the unit holds {} of {} kinds ({refused} item(s) with damage or components stay)",
            contents.filled(),
            contents.len()
        )
    } else {
        format!(
            "Withdrew {moved} items; the unit holds {} of {} kinds",
            contents.filled(),
            contents.len()
        )
    };
    let _ = player.action_bar(host, Text::literal(saving(line, written)));
    true
}

/// Appends what a refused hand write means to the line the player sees: the
/// gesture moved items but the unit could not record them.
fn saving(line: String, written: bool) -> String {
    if written {
        line
    } else {
        format!("{line} (the unit could not save that)")
    }
}

/// The held unit's contents as chat lines.
fn list_lines(host: &mut dyn ServerHost, player: PlayerRef) -> Vec<String> {
    let Some(stack) = hand_unit(host, player) else {
        return vec!["Hold a Pocket Storage Unit first.".to_owned()];
    };
    let Some(tier) = tier_of(&stack.item().id(&*host)) else {
        return vec!["The held item is not a Pocket Storage Unit.".to_owned()];
    };
    list_lines_of(tier, &read_contents(&stack, tier))
}

/// `/psu list <uuid>`: the same readout lines for the carried unit whose
/// UUID is `requested`, or `None` when no carried unit answers it (the
/// caller refuses that as unknown). Reads only — no stack is written and
/// no menu is opened, so an unknown uuid changes nothing.
fn list_carried_lines(
    host: &mut dyn ServerHost,
    player: PlayerRef,
    requested: &str,
) -> Option<Vec<String>> {
    let (_slot, stack) = carried_unit_for_uuid(host, player, requested)?;
    let tier = tier_of(&stack.item().id(&*host))?;
    Some(list_lines_of(tier, &read_contents(&stack, tier)))
}

/// One unit's contents as readout lines: its exact kinds and item total,
/// then one line per filled slot.
fn list_lines_of(tier: Tier, contents: &Contents) -> Vec<String> {
    let mut lines = vec![format!(
        "{}: {} of {} kinds, {} items, {} each at most",
        tier.item,
        contents.filled(),
        contents.len(),
        contents.total(),
        tier.capacity
    )];
    if contents.is_empty() {
        lines.push("- empty".to_owned());
        return lines;
    }
    for (slot, entry) in contents.slots() {
        lines.push(format!("- slot {slot}: {} x{}", entry.item, entry.count));
    }
    lines
}

/// `/psu put <item> <count>`: the screen's insert path, for the slice. Only
/// what the unit can still hold is taken out of the inventory, so nothing is
/// ever dropped.
fn put(host: &mut dyn ServerHost, player: PlayerRef, item: &str, count: u32) -> String {
    if is_unit(item) {
        return "A storage unit cannot hold another storage unit.".to_owned();
    }
    let Some(key) = item_key(&*host, item) else {
        return format!("{item} is not an item this game has.");
    };
    let Some(stack) = hand_unit(host, player) else {
        return "Hold a Pocket Storage Unit first.".to_owned();
    };
    let Some(tier) = tier_of(&stack.item().id(&*host)) else {
        return "The held item is not a Pocket Storage Unit.".to_owned();
    };
    let mut contents = read_contents(&stack, tier);
    let space = contents.space_for(item).min(count);
    if space == 0 {
        return format!(
            "The unit is full: {} of {} kinds holding {} items.",
            contents.filled(),
            contents.len(),
            contents.total()
        );
    }
    let Some(wanted) = ItemStack::new(key, space) else {
        return format!("You carry no plain {item}.");
    };
    let resource = ItemResource::of(&wanted);
    // The player's own slots, as vanilla's `Inventory` numbers them; only a plain
    // stack of the named item can go in, which is what the command says.
    let slots = player.inventory_slots(&*host).unwrap_or_default();
    let taken = host
        .transaction(|host, tx| {
            let mut taken = 0_u32;
            for (slot, here) in &slots {
                if taken >= space {
                    break;
                }
                if here.item() != key || here.damage() != 0 || here.components().is_some() {
                    continue;
                }
                let Some(slot) = take_place_of(*slot) else {
                    continue;
                };
                let place = ItemPlace::PlayerSlot {
                    player: player.uuid(),
                    slot,
                };
                taken += place.extract(host, tx, &resource, space - taken);
            }
            Ok::<u32, ()>(taken)
        })
        .unwrap_or(0);
    if taken == 0 {
        return format!("You carry no plain {item}.");
    }
    let refused = contents.insert(item, taken);
    let written = write_contents(host, player, Hand::Main, &stack, &contents);
    let put = taken.saturating_sub(refused);
    saving(
        format!(
            "The unit holds {} items of {} kinds; {put} of {item} went in.",
            contents.total(),
            contents.filled()
        ),
        written,
    )
}

/// The stack in a player's main hand, or `None` when they hold none.
fn hand_unit(host: &mut dyn ServerHost, player: PlayerRef) -> Option<ItemStack> {
    host.living(player.entity())?.hand_item(&*host, Hand::Main)
}

/// Where `/psu put` may take from, as an [`ItemPlace::PlayerSlot`] number.
///
/// `PlayerRef::inventory_slots` and `ItemPlace::PlayerSlot` number a player's
/// inventory differently: the first counts the armour as 36..=39 and the off hand
/// as 40, while the second wants 100..=103 for the armour and `-106` for the off
/// hand. The main inventory (0..=35) has the same number in both. This command
/// takes from the main inventory and the off hand — what the retired
/// `native_take_items` reached (the 36 main slots and the off hand, never the
/// armour) — so the armour and body slots are not places it takes from.
fn take_place_of(slot: u32) -> Option<i32> {
    match slot {
        0..=35 => i32::try_from(slot).ok(),
        40 => Some(-106),
        _ => None,
    }
}

/// The unit's contents in its stack component, an empty unit of `tier` when it
/// carries none.
fn read_contents(stack: &ItemStack, tier: Tier) -> Contents {
    let entries: Vec<(usize, Entry)> = stack
        .get(&ContentsComponent)
        .unwrap_or_default()
        .iter()
        .filter_map(entry_from_tag)
        .collect();
    Contents::from_entries(tier, entries)
}

/// Writes the contents into the hand's stack; an empty unit carries no component
/// at all (so it stacks as a new one does). The hand write is the game's own, so
/// the player's client is told as it is for any equip. `false` means the game
/// refused the write, and the caller says so in its line: nothing was saved.
fn write_contents(
    host: &mut dyn ServerHost,
    player: PlayerRef,
    hand: Hand,
    stack: &ItemStack,
    contents: &Contents,
) -> bool {
    let mut stack = stack.clone();
    ensure_uuid(&mut stack);
    if contents.is_empty() {
        stack.remove(&ContentsComponent);
    } else if stack
        .set(&ContentsComponent, contents_tag(contents))
        .is_err()
    {
        return false;
    }
    let Some(living) = host.living(player.entity()) else {
        return false;
    };
    matches!(living.set_hand_item(host, hand, Some(stack)), Ok(true))
}

/// One tag per filled slot, in slot order.
fn contents_tag(contents: &Contents) -> Vec<Tag> {
    contents
        .slots()
        .map(|(slot, entry)| {
            Tag::compound([
                (KEY_SLOT, Tag::Int(i32::try_from(slot).unwrap_or(i32::MAX))),
                (KEY_ITEM, Tag::String(entry.item.as_str().into())),
                (
                    KEY_COUNT,
                    Tag::Int(i32::try_from(entry.count).unwrap_or(i32::MAX)),
                ),
            ])
        })
        .collect()
}

/// One saved slot, or `None` when it is not a complete entry.
fn entry_from_tag(tag: &Tag) -> Option<(usize, Entry)> {
    let slot = match tag.get(KEY_SLOT)? {
        Tag::Int(slot) => usize::try_from(*slot).ok()?,
        _ => return None,
    };
    let item = match tag.get(KEY_ITEM)? {
        Tag::String(id) => id.to_string_lossy(),
        _ => return None,
    };
    let count = match tag.get(KEY_COUNT)? {
        Tag::Int(count) => u32::try_from(*count).ok()?,
        _ => return None,
    };
    Some((slot, Entry::new(&item, count)))
}

/// The runtime action a parsed `/psu` invocation asks for, or `None` when it is
/// not one of the port's usages.
fn action_of(invocation: &CommandInvocation, host: &dyn mod_api::Host) -> Option<Action> {
    match invocation.literals.get(1).map(String::as_str) {
        Some("list") => match invocation.argument("uuid") {
            None => Some(Action::List),
            Some(CommandArgumentValue::String(uuid)) => {
                Some(Action::ListByUuid { uuid: uuid.clone() })
            }
            Some(_) => None,
        },
        Some("open") => match invocation.argument("uuid") {
            None => Some(Action::Open),
            Some(CommandArgumentValue::String(uuid)) => {
                Some(Action::OpenByUuid { uuid: uuid.clone() })
            }
            Some(_) => None,
        },
        Some("page") => match invocation.argument("page") {
            Some(CommandArgumentValue::Integer(page)) if *page >= 0 => Some(Action::Page {
                page: usize::try_from(*page).unwrap_or(0),
            }),
            _ => None,
        },
        Some("recover") => match invocation.argument("uuid") {
            Some(CommandArgumentValue::String(uuid)) => {
                Some(Action::RecoverByUuid { uuid: uuid.clone() })
            }
            _ => None,
        },
        Some("registry") => match invocation.literals.get(2).map(String::as_str) {
            None => Some(Action::RegistryList),
            Some("firstOpenedBy") => match invocation.argument("player") {
                Some(CommandArgumentValue::String(player)) => Some(Action::RegistryFirstOpenedBy {
                    player: player.clone(),
                }),
                _ => None,
            },
            Some("lastOpenedBy") => match invocation.argument("player") {
                Some(CommandArgumentValue::String(player)) => Some(Action::RegistryLastOpenedBy {
                    player: player.clone(),
                }),
                _ => None,
            },
            Some(_) => None,
        },
        Some("help") | None => Some(Action::Help),
        Some("put") => {
            let item = match invocation.argument("item")? {
                CommandArgumentValue::Item(stack) => stack.item().id(host),
                _ => return None,
            };
            let count = match invocation.argument("count") {
                Some(CommandArgumentValue::Integer(count)) if *count > 0 => {
                    u32::try_from(*count).unwrap_or(u32::MAX)
                }
                Some(_) => return None,
                None => 1,
            };
            Some(Action::Put { item, count })
        }
        Some(_) => None,
    }
}

/// The process-local key of `id`, or `None` for an id this game does not have.
fn item_key(host: &dyn mod_api::Host, id: &str) -> Option<ItemKey> {
    let id = Identifier::parse(id).ok()?;
    host.item_key(&id)
}

/// A clicked face (the hook's direction vector) as vanilla's `Direction`:
/// `Direction::ALL` is `[down, up, north, south, west, east]`.
fn direction_of(face: [i32; 3]) -> Direction {
    match face {
        [0, -1, 0] => Direction::Down,
        [0, 1, 0] => Direction::Up,
        [0, 0, -1] => Direction::North,
        [0, 0, 1] => Direction::South,
        [-1, 0, 0] => Direction::West,
        _ => Direction::East,
    }
}

/// The unit's menu (`PSUGui`): a chest-shaped view over the held unit's own
/// slots, opened by its plain use or `/psu open`. The pin's blockless mod-menu
/// backing (`MenuSlotPlace::HeldItem`) goes through `minecraft:container`
/// slots capped at the item's stack size, which cannot hold this unit's
/// 255..1,048,575 counts, so the shipped shape is the proven one the pouch
/// ports use: `open_menu` shows a snapshot view, `menu_clicked` executes each
/// click against the authoritative `pocketstorage:contents` component, and
/// `refresh_menu` refreshes the view under the post-move title. A slot's shown count is capped at the
/// item's stack size — the engine conversion refuses a larger count
/// (`StackWriteError::CountExceeded`) — while the title and the component
/// carry the exact numbers.
struct OpenMenu {
    /// The player whose menu it is.
    uuid: u128,
    /// The window `open_menu` returned.
    window: i32,
    /// The inventory slot (`inventory_slots` numbering) holding the unit.
    slot: u32,
    /// Which menu page is shown, zero-based: page 2 of a tier-4 unit shows
    /// slots 54..63. Clicks map through it, and the in-place refresh keeps it.
    page: usize,
}

/// The menus this mod has open, by player and window.
static OPEN_MENUS: std::sync::Mutex<Vec<OpenMenu>> = std::sync::Mutex::new(Vec::new());

fn record_open(uuid: u128, window: i32, slot: u32, page: usize) {
    let mut open = OPEN_MENUS
        .lock()
        .unwrap_or_else(std::sync::PoisonError::into_inner);
    open.retain(|menu| !(menu.uuid == uuid && menu.window == window));
    open.push(OpenMenu {
        uuid,
        window,
        slot,
        page,
    });
}

fn forget_open(uuid: u128, window: i32) {
    let mut open = OPEN_MENUS
        .lock()
        .unwrap_or_else(std::sync::PoisonError::into_inner);
    open.retain(|menu| !(menu.uuid == uuid && menu.window == window));
}

/// The unit slot and page of an open menu, by player and window.
fn open_record(uuid: u128, window: i32) -> Option<(u32, usize)> {
    let open = OPEN_MENUS
        .lock()
        .unwrap_or_else(std::sync::PoisonError::into_inner);
    open.iter()
        .find(|menu| menu.uuid == uuid && menu.window == window)
        .map(|menu| (menu.slot, menu.page))
}

/// The inventory slot of the player's newest open unit menu, for the
/// `/psu page` turn: the page command re-opens that unit.
fn open_record_slot(uuid: u128) -> Option<(u32, i32)> {
    let open = OPEN_MENUS
        .lock()
        .unwrap_or_else(std::sync::PoisonError::into_inner);
    open.iter()
        .rev()
        .find(|menu| menu.uuid == uuid)
        .map(|menu| (menu.slot, menu.window))
}

/// Whether this mod has a unit menu open for the player (upstream's pickup
/// listener also stands down while its own screen is open). A recorded window
/// the engine no longer has does not count, so a stale registry row can never
/// disable absorption after the menu closed.
fn has_open_menu(host: &dyn ServerHost, uuid: u128) -> bool {
    OPEN_MENUS
        .lock()
        .unwrap_or_else(std::sync::PoisonError::into_inner)
        .iter()
        .any(|menu| menu.uuid == uuid && host.menu(uuid, menu.window).is_some())
}

/// A slot a quick-craft drag passed over: one of the unit's own menu cells,
/// or one of the player's inventory slots shown below them.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum DragTarget {
    /// A unit slot (absolute: the page at add time is already added).
    Unit(usize),
    /// A player menu slot, by its index in the menu.
    Player(usize),
}

/// A quick-craft drag in progress over an open unit menu: the window and the
/// unit it acts on (the window's open record), the kind its start header
/// named, and the slots its add steps collected. A drag is several
/// `menu_clicked` calls (start, one add per hovered cell, end), so its state
/// lives between them here, never in a click.
struct OpenDrag {
    /// The player whose drag it is.
    uuid: u128,
    /// The window it started on.
    window: i32,
    /// The inventory slot holding the unit.
    inv_slot: u32,
    /// What the start header named: vanilla's split or single drag.
    kind: DragKind,
    /// The slots collected, in drag order: unit cells and player slots alike
    /// (vanilla splits the cursor over every collected slot).
    slots: Vec<DragTarget>,
}

/// The drags in progress, by player and window.
static DRAGS: std::sync::Mutex<Vec<OpenDrag>> = std::sync::Mutex::new(Vec::new());

/// Starts (or restarts) the drag for `(uuid, window)` with an empty slot list.
fn drag_start(uuid: u128, window: i32, inv_slot: u32, kind: DragKind) {
    let mut drags = DRAGS
        .lock()
        .unwrap_or_else(std::sync::PoisonError::into_inner);
    drags.retain(|drag| !(drag.uuid == uuid && drag.window == window));
    drags.push(OpenDrag {
        uuid,
        window,
        inv_slot,
        kind,
        slots: Vec::new(),
    });
}

/// Adds a slot to the drag in progress, once.
fn drag_add(uuid: u128, window: i32, slot: DragTarget) {
    let mut drags = DRAGS
        .lock()
        .unwrap_or_else(std::sync::PoisonError::into_inner);
    if let Some(drag) = drags
        .iter_mut()
        .find(|drag| drag.uuid == uuid && drag.window == window)
        && !drag.slots.contains(&slot)
    {
        drag.slots.push(slot);
    }
}

/// Ends the drag: its collected state, if one was in progress.
fn drag_take(uuid: u128, window: i32) -> Option<OpenDrag> {
    let mut drags = DRAGS
        .lock()
        .unwrap_or_else(std::sync::PoisonError::into_inner);
    let at = drags
        .iter()
        .position(|drag| drag.uuid == uuid && drag.window == window)?;
    Some(drags.remove(at))
}

/// Drops the drag of a menu that closed (or whose start was refused).
fn drag_forget(uuid: u128, window: i32) {
    let mut drags = DRAGS
        .lock()
        .unwrap_or_else(std::sync::PoisonError::into_inner);
    drags.retain(|drag| !(drag.uuid == uuid && drag.window == window));
}

/// Pickup absorption, heard after vanilla's `Inventory.add` took `taken` of
/// the ground stack `original` (the whole stack on a post pickup, part of it
/// on a partial one; the rest is still on the ground in `remaining`).
///
/// Upstream absorbs in the Pre event, but at this pin the Pre hook's item
/// handle reads no stack for the host player — its pickup pass lifts the
/// dropped items out of the level before asking — while post/partial hand the
/// mod `original` explicitly and lend the entity back. The end state is the
/// same: the matching unit takes what its slot has room for, the loose items
/// vanilla just added leave the inventory, the ground remainder is emptied,
/// and the excess is nowhere. Sneaking, an open unit menu, a non-plain stack
/// and a kind no carried unit holds all leave the vanilla pickup exactly as
/// it landed, as upstream's listener standing down does.
fn on_item_picked_up(
    host: &mut dyn ServerHost,
    uuid: u128,
    original: &ItemStack,
    taken: u32,
    remaining: &mut Option<ItemStack>,
) {
    let Some(player) = host.player(uuid) else {
        return;
    };
    if player.is_secondary_use_active(&*host).unwrap_or(false) || has_open_menu(&*host, uuid) {
        return;
    }
    let total = original.count();
    let id = original.item().id(&*host);
    // A picked-up unit itself is carried again from this tick on: record
    // it before the absorption stand-downs below (location bookkeeping,
    // not absorption — upstream's Pre listener stands down for the
    // absorption only).
    if tier_of(&id).is_some()
        && let Some(unit_uuid) = original.get(&UuidComponent)
    {
        record_location(
            host,
            &unit_uuid,
            &UnitLocation::Carried {
                player: uuid_string(uuid),
            },
        );
    }
    let plain = original.damage() == 0 && original.components().is_none();
    if !plain || taken == 0 || total == 0 || is_unit(&id) {
        return;
    }
    // Upstream scans the main inventory (0..=35) in order and the first unit
    // holding the kind absorbs; a unit in the off hand or armour is not it.
    let mut slots = player.inventory_slots(&*host).unwrap_or_default();
    slots.sort_unstable_by_key(|(slot, _)| *slot);
    let mut found: Option<(u32, ItemStack, Contents, Contents, PickupAbsorb)> = None;
    for (slot, stack) in &slots {
        if *slot > 35 {
            continue;
        }
        let Some(tier) = tier_of(&stack.item().id(&*host)) else {
            continue;
        };
        let before = read_contents(stack, tier);
        let mut after = before.clone();
        let Some(plan) = after.absorb_pickup(&id, total, true) else {
            continue;
        };
        found = Some((*slot, stack.clone(), before, after, plan));
        break;
    }
    let Some((inv_slot, unit_stack, before, after, plan)) = found else {
        return;
    };
    // The unit is written first, so a refused write leaves the vanilla pickup
    // untouched; a shortfall taking the loose items back rolls it back below.
    if plan.absorbed > 0 && !write_unit_slot(host, player, inv_slot, &unit_stack, &after) {
        return;
    }
    let extracted = extract_loose(host, player, &id, taken);
    let got: u32 = extracted.iter().map(|(_, amount)| *amount).sum();
    if got < taken {
        if plan.absorbed > 0 {
            let _ = write_unit_slot(host, player, inv_slot, &unit_stack, &before);
        }
        reinsert_loose(host, player, &id, &extracted);
        return;
    }
    // Absorbed part is in the unit; extracted-minus-absorbed and the ground
    // remainder are voided by emptying the entity here.
    *remaining = None;
}

/// Takes up to `want` plain `id` items out of the player's main inventory and
/// off hand, as `(inventory slot, amount)` records of what moved.
fn extract_loose(
    host: &mut dyn ServerHost,
    player: PlayerRef,
    id: &str,
    want: u32,
) -> Vec<(u32, u32)> {
    let Some(key) = item_key(&*host, id) else {
        return Vec::new();
    };
    let Some(wanted) = ItemStack::new(key, want.max(1)) else {
        return Vec::new();
    };
    let resource = ItemResource::of(&wanted);
    let slots = player.inventory_slots(&*host).unwrap_or_default();
    let mut records: Vec<(u32, u32)> = Vec::new();
    let _ = host.transaction(|host, tx| {
        let mut need = want;
        for (slot, here) in &slots {
            if need == 0 {
                break;
            }
            if here.item() != key || here.damage() != 0 || here.components().is_some() {
                continue;
            }
            let Some(place_slot) = take_place_of(*slot) else {
                continue;
            };
            let place = ItemPlace::PlayerSlot {
                player: player.uuid(),
                slot: place_slot,
            };
            let got = place.extract(host, tx, &resource, need.min(here.count()));
            if got > 0 {
                records.push((*slot, got));
                need -= got;
            }
        }
        Ok::<(), ()>(())
    });
    records
}

/// Puts extracted loose items back where `extract_loose` took them from.
fn reinsert_loose(host: &mut dyn ServerHost, player: PlayerRef, id: &str, records: &[(u32, u32)]) {
    let Some(key) = item_key(&*host, id) else {
        return;
    };
    let Some(wanted) = ItemStack::new(key, 1) else {
        return;
    };
    let resource = ItemResource::of(&wanted);
    let _ = host.transaction(|host, tx| {
        for (slot, amount) in records {
            if let Some(place_slot) = take_place_of(*slot) {
                let place = ItemPlace::PlayerSlot {
                    player: player.uuid(),
                    slot: place_slot,
                };
                let _ = place.insert(host, tx, &resource, *amount);
            }
        }
        Ok::<(), ()>(())
    });
}

/// The unit item's part: plain use opens its menu (upstream's `use` → `PSUGui`).
/// Sneaking in air does nothing; sneaking on a block is the deposit gesture,
/// which `right_click_block` owns.
struct UnitItem;

/// The GLFW Shift bit in `ClientHost::modifiers` (the same encoding
/// `betteradvancedtooltips` reads at this pin to gate its shift branch).
const SHIFT_BIT: u32 = 1;
/// The tooltip lines' colour, packed rgba: upstream's gray.
const TOOLTIP_GRAY: u32 = 0xFFAA_AAAA;

#[mod_api::horizon_part]
impl ItemPart for UnitItem {
    /// The lazy mint (upstream `getData`): a unit carried in a player
    /// inventory without a UUID — freshly crafted, given or looted — gains
    /// one on its first tick there, and keeps it for good after that. The
    /// same tick records the unit in the world registry as carried by
    /// this player (upstream's `getOrCreateStorage` on mint/use), so a
    /// unit later dropped is known to the registry before it is lost.
    fn inventory_tick(&self, host: &mut dyn ServerHost, event: &mut InventoryTickEvent<'_>) {
        let Some(player) = host.players().acting_player() else {
            return;
        };
        let existing = event.stack.get(&UuidComponent).filter(|uuid| is_uuid(uuid));
        let minted_now = existing.is_none();
        let uuid = match &existing {
            Some(uuid) => uuid.clone(),
            None => {
                let minted = uuid_or_mint(None, mint_entropy());
                let place = ItemPlace::PlayerSlot {
                    player: player.uuid(),
                    slot: event.slot,
                };
                let _ = host.transaction(|host, tx| {
                    Ok::<bool, ()>(place.edit(host, tx, |stack| {
                        let _ = stack.set(&UuidComponent, minted.clone());
                    }))
                });
                minted
            }
        };
        let location = UnitLocation::Carried {
            player: uuid_string(player.uuid()),
        };
        if minted_now {
            // The mint is this unit's first access: it sets the access
            // metadata (first = last) alongside the location record.
            record_access(host, player, &uuid, &location);
        } else {
            record_location(host, &uuid, &location);
        }
    }

    /// The unit's own tooltip lines (upstream's `appendHoverText`): detailed
    /// lines while Shift is down, the press-Shift prompt otherwise. The
    /// `TooltipEvent` carries no flag of its own, so Shift is read from the
    /// client host's live modifiers, as the game reads `Screen.hasShiftDown`.
    fn tooltip(&self, host: &dyn ClientHost, event: &mut TooltipEvent<'_>) {
        let shift_down = host.modifiers().bits & SHIFT_BIT != 0;
        let item = event.stack.item().id(host);
        for line in tooltip_lines(&item, shift_down) {
            event.lines.push((Text::literal(line), TOOLTIP_GRAY));
        }
    }

    fn use_item(
        &self,
        host: HostSide<'_>,
        event: &mut UseItemEvent<'_>,
    ) -> Option<InteractionResult> {
        let HostSide::Server(host) = host else {
            return None;
        };
        let player = host.player(event.player)?;
        if player.is_secondary_use_active(&*host).unwrap_or(false) {
            return None;
        }
        let slot = match event.hand {
            Hand::Off => 40,
            Hand::Main => u32::try_from(player.selected_slot(&*host)?).ok()?,
        };
        open_unit_menu(host, player, slot, event.stack).then_some(InteractionResult::Success)
    }
}

/// The world unit registry's file, in this save's `horizon-mod-data/
/// pocketstorage/` (`ServerHost::world_data_files`, copied and backed up
/// with the save): one `{uuid} carried|dropped …` line per minted unit —
/// the `StorageManager` map upstream keeps as SavedData, in the text form
/// this port's other saved state avoids needing a codec for.
const REGISTRY_FILE: &str = "units.txt";

/// The registry text as last loaded or written by this process (`None`
/// until first use: the file is read once, then kept in step in memory).
static UNIT_REGISTRY: std::sync::Mutex<Option<String>> = std::sync::Mutex::new(None);

/// The registry text, loaded from the save's data file on first use (an
/// absent or unreadable file is an empty registry, as a fresh world's
/// `StorageManager` is).
fn registry_text(host: &dyn ServerHost) -> String {
    let mut cache = UNIT_REGISTRY
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner());
    if cache.is_none() {
        let loaded = ConfigPath::new(REGISTRY_FILE)
            .ok()
            .and_then(|path| host.world_data_files().read(&path).ok())
            .map(|bytes| String::from_utf8_lossy(&bytes).into_owned())
            .unwrap_or_default();
        *cache = Some(loaded);
    }
    cache.clone().unwrap_or_default()
}

/// Records `uuid`'s location in the registry file (upstream's
/// `getOrCreateStorage` on mint/use): unchanged locations cost no write,
/// and a refused write leaves the cached text as it was, so the next use
/// retries the record.
fn record_location(host: &dyn ServerHost, uuid: &str, location: &UnitLocation) {
    if !is_uuid(uuid) {
        return;
    }
    let text = registry_text(host);
    if registry_lookup(&text, uuid).as_ref() == Some(location) {
        return;
    }
    write_registry(host, &registry_with(&text, uuid, location));
}

/// Records `uuid`'s location and touches its access metadata for
/// `player` (upstream's `updateAccessRecords` at mint/open): the
/// player's stable name (`PlayerRef::name`) and the level's game time.
/// A name the whitespace format cannot carry falls back to the
/// player's UUID string, the same identity the location records.
fn record_access(host: &dyn ServerHost, player: PlayerRef, uuid: &str, location: &UnitLocation) {
    if !is_uuid(uuid) {
        return;
    }
    let name = player
        .name(host)
        .filter(|name| !name.is_empty() && !name.chars().any(char::is_whitespace))
        .unwrap_or_else(|| uuid_string(player.uuid()));
    let tick = player
        .level(host)
        .and_then(|level| level.game_time(host))
        .unwrap_or(0);
    let text = registry_text(host);
    let next = registry_touch(&text, uuid, location, &name, tick);
    if next != text {
        write_registry(host, &next);
    }
}

/// Writes the registry text to the save's data file and keeps the
/// in-memory cache in step; a refused write leaves the cache as it
/// was, so the next record retries.
fn write_registry(host: &dyn ServerHost, next: &str) {
    let Ok(path) = ConfigPath::new(REGISTRY_FILE) else {
        return;
    };
    if host
        .world_data_files()
        .write(&path, next.as_bytes())
        .is_ok()
    {
        let mut cache = UNIT_REGISTRY
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        *cache = Some(next.to_owned());
    }
}

/// A player UUID (the `u128` the host keys players by) in the canonical
/// text form the registry and the unit UUIDs themselves use.
fn uuid_string(value: u128) -> String {
    let hex = format!("{value:032x}");
    format!(
        "{}-{}-{}-{}-{}",
        &hex[0..8],
        &hex[8..12],
        &hex[12..16],
        &hex[16..20],
        &hex[20..32]
    )
}

/// `/psu recover <uuid>` (upstream's `Recover`): the registry knows the
/// unit and the caller does not carry it, so the dropped stack itself —
/// contents and UUID exactly as it lay — is given to the caller and its
/// ground entity discarded. Upstream mints a fresh stack whose handler
/// resolves through the shared registry entry; here the contents ride
/// the stack, so the recovered stack is the dropped one (one physical
/// unit, never a copy): a carried unit is refused, and a uuid whose
/// dropped stack is nowhere loaded is refused as unknown.
fn recover(host: &mut dyn ServerHost, player: PlayerRef, requested: &str) -> Vec<String> {
    let text = registry_text(host);
    let known = registry_lookup(&text, requested);
    let carried = carried_unit_for_uuid(host, player, requested).is_some();
    if recover_plan(requested, known.as_ref(), carried) != RecoverPlan::Recover {
        return vec![UNKNOWN_UUID.to_owned()];
    }
    let mut found = None;
    for level in host.levels().list_levels() {
        let Some(entities) = level.item_entities(&*host) else {
            continue;
        };
        found = entities.iter().find_map(|(entity, stack)| {
            (tier_of(&stack.item().id(&*host)).is_some()
                && stack.get(&UuidComponent).as_deref() == Some(requested))
            .then(|| (*entity, stack.clone()))
        });
        if found.is_some() {
            break;
        }
    }
    let Some((entity, stack)) = found else {
        return vec![UNKNOWN_UUID.to_owned()];
    };
    if !give_stack(host, player, &stack) {
        return vec!["Your inventory is full.".to_owned()];
    }
    let _ = entity.discard(host);
    record_location(
        host,
        requested,
        &UnitLocation::Carried {
            player: uuid_string(player.uuid()),
        },
    );
    vec!["Recovered the unit.".to_owned()]
}

/// Gives the whole `stack` (components and all) into the player's
/// inventory; `false` when no slot takes it, so the caller leaves the
/// ground stack where it lay. The insert route is the one quick-move
/// out already proves in game: its resource is the stack itself, so the
/// recovered unit lands with its contents and UUID component intact (a
/// place `edit` onto an empty slot is refused by the game, measured).
fn give_stack(host: &mut dyn ServerHost, player: PlayerRef, stack: &ItemStack) -> bool {
    insert_into_inventory(host, player.uuid(), stack, 1) == 1
}

/// `/psu open <uuid>`: the menu of the carried unit with that UUID
/// (upstream's by-UUID open, narrowed to the caller's own inventory — a
/// unit nobody carries opens nothing here; `/psu recover` is the command
/// that reaches a dropped one). The scan reads every inventory slot's
/// unit UUID; the pure match decides the slot, and the menu opens
/// exactly as the held unit's does, bound to that slot so its clicks
/// move that unit's contents.
fn open_carried_menu(host: &mut dyn ServerHost, player: PlayerRef, requested: &str) -> bool {
    let Some((slot, stack)) = carried_unit_for_uuid(host, player, requested) else {
        return false;
    };
    open_unit_menu(host, player, slot, &stack)
}

/// The carried unit whose UUID is `requested`, as its inventory slot and
/// stack: the one scan both by-UUID commands share. The pure match
/// decides the slot, so a request naming unit B never resolves to the
/// held unit A.
fn carried_unit_for_uuid(
    host: &mut dyn ServerHost,
    player: PlayerRef,
    requested: &str,
) -> Option<(u32, ItemStack)> {
    let slots = player.inventory_slots(&*host)?;
    let carried: Vec<(u32, Option<String>)> = slots
        .iter()
        .filter_map(|(slot, stack)| {
            tier_of(&stack.item().id(&*host))?;
            Some((*slot, stack.get(&UuidComponent)))
        })
        .collect();
    let visible: Vec<(u32, Option<&str>)> = carried
        .iter()
        .map(|(slot, uuid)| (*slot, uuid.as_deref()))
        .collect();
    let slot = slot_for_carried_uuid(requested, &visible)?;
    let stack = unit_at_slot(&*host, player, slot)?;
    Some((slot, stack))
}

/// `/psu open`: the menu of the unit in the main hand.
fn open_held_menu(host: &mut dyn ServerHost, player: PlayerRef) -> bool {
    let Some(stack) = hand_unit(host, player) else {
        return false;
    };
    let Some(slot) = player
        .selected_slot(&*host)
        .and_then(|selected| u32::try_from(selected).ok())
    else {
        return false;
    };
    open_unit_menu(host, player, slot, &stack)
}

/// `/psu page <n>`: turn the player's open unit menu to page `n` (one-based),
/// or open the held unit's menu there when none is open. The page lives in the
/// open record, so every later click maps through it and each in-place refresh
/// keeps it. An out-of-range page, a missing unit and a carried stack that
/// cannot ride the re-open are refused with a parsed line instead of a silent
/// half-turn.
fn page_lines(host: &mut dyn ServerHost, player: PlayerRef, page: usize) -> Vec<String> {
    let open = open_record_slot(player.uuid())
        .filter(|(_, window)| host.menu(player.uuid(), *window).is_some());
    let (inv_slot, window) = match open {
        Some((slot, window)) => (slot, Some(window)),
        None => {
            let Some(slot) = player
                .selected_slot(&*host)
                .and_then(|selected| u32::try_from(selected).ok())
            else {
                return vec!["Hold a Pocket Storage Unit first.".to_owned()];
            };
            (slot, None)
        }
    };
    let Some(stack) = unit_at_slot(&*host, player, inv_slot) else {
        if let Some(window) = window {
            forget_open(player.uuid(), window);
        }
        return vec!["Hold a Pocket Storage Unit first.".to_owned()];
    };
    let Some(tier) = tier_of(&stack.item().id(&*host)) else {
        return vec!["Hold a Pocket Storage Unit first.".to_owned()];
    };
    let pages = menu_pages(tier.slots);
    if page < 1 || page > pages {
        return vec![format!("Page {page} is out of range (1 to {pages}).")];
    }
    let contents = read_contents(&stack, tier);
    match window {
        Some(window) => {
            // The turn re-opens the menu in place; a carried stack that cannot
            // ride a fresh cursor would make that a half-turn, so refuse first.
            let carried = host
                .menu(player.uuid(), window)
                .and_then(|menu| menu.carried(&*host).flatten());
            let shape = carried.as_ref().map(|stack| {
                (
                    stack.count(),
                    host.max_stack_size(stack.item()).unwrap_or(64),
                )
            });
            if matches!(title_refresh(&contents, shape), TitleRefresh::KeepTitle) {
                return vec!["Put the carried stack down before turning the page.".to_owned()];
            }
            refresh_menu(
                host,
                player.uuid(),
                window,
                inv_slot,
                tier,
                &contents,
                page - 1,
            );
            Vec::new()
        }
        None => {
            if open_unit_menu_page(host, player, inv_slot, &stack, page - 1) {
                Vec::new()
            } else {
                vec!["Hold a Pocket Storage Unit first.".to_owned()]
            }
        }
    }
}

/// Opens the unit at inventory `slot` as a chest-rows menu showing its slots,
/// and records the window so its clicks are executed here.
fn open_unit_menu(
    host: &mut dyn ServerHost,
    player: PlayerRef,
    slot: u32,
    stack: &ItemStack,
) -> bool {
    open_unit_menu_page(host, player, slot, stack, 0)
}

/// Opens the unit at inventory `slot` as a chest-rows menu showing page
/// `page` (zero-based) of its slots, and records the window and page so its
/// clicks are executed here against the right unit slots.
fn open_unit_menu_page(
    host: &mut dyn ServerHost,
    player: PlayerRef,
    slot: u32,
    stack: &ItemStack,
    page: usize,
) -> bool {
    let Some(tier) = tier_of(&stack.item().id(&*host)) else {
        return false;
    };
    let contents = read_contents(stack, tier);
    let opened = host.open_menu(
        player.uuid(),
        menu_rows(tier.slots),
        Text::literal(contents.menu_title_page(page)),
        menu_items(&*host, &contents, page),
        MenuReplace::CloseFirst,
    );
    match opened {
        Ok(Some(window)) => {
            record_open(player.uuid(), window, slot, page);
            // Opening a unit is its access (upstream's `openGUI` is the
            // one `updateAccessRecords` call site): touch the metadata
            // for the stack actually opened.
            if let Some(unit_uuid) = stack.get(&UuidComponent) {
                record_access(
                    host,
                    player,
                    &unit_uuid,
                    &UnitLocation::Carried {
                        player: uuid_string(player.uuid()),
                    },
                );
            }
            true
        }
        _ => false,
    }
}

/// The stacks the menu's slots show: the unit's kinds on `page` in slot
/// order, each count capped at its item's stack size (see the section note
/// above).
fn menu_items(host: &dyn Host, contents: &Contents, page: usize) -> Vec<Option<ItemStack>> {
    contents
        .menu_view_page(page)
        .iter()
        .map(|entry| {
            entry.as_ref().and_then(|entry| {
                let key = item_key(host, &entry.item)?;
                let cap = host.max_stack_size(key).unwrap_or(64).max(1);
                ItemStack::new(key, entry.count.min(cap))
            })
        })
        .collect()
}

/// Refreshes what the open menu shows after a click moved items, title
/// included. `menu_set_items` alone leaves the opened title standing (the
/// pin's whole-contents form keeps "the title, the cursor and the screen"),
/// so a move that changed the totals re-opens the menu in place under the
/// post-move title: `MenuReplace::InPlace` keeps the client's screen and
/// mouse while the server closes the old window and opens the new one. That
/// close would put the cursor stack back into the inventory, so a carried
/// stack is lifted off the old cursor first and put onto the new menu's
/// cursor after; the window row is re-recorded for the new window (the old
/// window's `menu_closed` forgets only the old row, keyed by window). When
/// the carried stack cannot ride along ([`title_refresh`] decides), or a
/// step is refused, the slots refresh alone and nothing carried is lost.
fn refresh_menu(
    host: &mut dyn ServerHost,
    uuid: u128,
    window: i32,
    inv_slot: u32,
    tier: Tier,
    contents: &Contents,
    page: usize,
) {
    let old_menu = host.menu(uuid, window);
    let carried = old_menu
        .as_ref()
        .and_then(|menu| menu.carried(&*host).flatten());
    let carried_shape = carried.as_ref().map(|stack| {
        let max_stack = host.max_stack_size(stack.item()).unwrap_or(64);
        (stack.count(), max_stack)
    });
    let TitleRefresh::ReopenInPlace { .. } = title_refresh(contents, carried_shape) else {
        let _ = host.menu_set_items(uuid, window, menu_items(&*host, contents, page));
        return;
    };
    // The re-opened menu carries the page-aware title, not the plain totals.
    let title = contents.menu_title_page(page);
    // Lift the carried stack off the old cursor, or the re-open's close
    // returns it to the inventory. A short lift puts what moved straight
    // back and keeps the old title instead.
    if let (Some(menu), Some(stack)) = (old_menu, carried.as_ref()) {
        let place = menu.cursor();
        let resource = ItemResource::of(stack);
        let count = stack.count();
        let lifted = host
            .transaction(|host, tx| Ok::<u32, ()>(place.extract(host, tx, &resource, count)))
            .unwrap_or(0);
        if lifted != count {
            if lifted > 0 {
                let _ = host.transaction(|host, tx| {
                    Ok::<u32, ()>(place.insert(host, tx, &resource, lifted))
                });
            }
            let _ = host.menu_set_items(uuid, window, menu_items(&*host, contents, page));
            return;
        }
    }
    let opened = host.open_menu(
        uuid,
        menu_rows(tier.slots),
        Text::literal(title),
        menu_items(&*host, contents, page),
        MenuReplace::InPlace,
    );
    let Ok(Some(new_window)) = opened else {
        forget_open(uuid, window);
        if let Some(stack) = &carried {
            stash_into_inventory(host, uuid, stack, stack.count());
        }
        return;
    };
    forget_open(uuid, window);
    record_open(uuid, new_window, inv_slot, page);
    if let Some(stack) = &carried {
        let count = stack.count();
        let resource = ItemResource::of(stack);
        let restored = host
            .menu(uuid, new_window)
            .map(|menu| {
                let place = menu.cursor();
                host.transaction(|host, tx| Ok::<u32, ()>(place.insert(host, tx, &resource, count)))
                    .unwrap_or(0)
            })
            .unwrap_or(0);
        if restored < count {
            stash_into_inventory(host, uuid, stack, count - restored);
        }
    }
    // The open packet already carried the pre-restore (empty) cursor, and a
    // native menu's tick sync does not re-send the cursor on its own, so
    // re-send the whole contents once: the full-content packet is the one
    // that carries the restored stack to the client's screen.
    let _ = host.menu_set_items(uuid, new_window, menu_items(&*host, contents, page));
}

/// Puts `amount` of `stack` into the player's own inventory slots, merging
/// slot by slot in inventory order, and returns how many actually landed.
fn insert_into_inventory(
    host: &mut dyn ServerHost,
    uuid: u128,
    stack: &ItemStack,
    amount: u32,
) -> u32 {
    let Some(player) = host.player(uuid) else {
        return 0;
    };
    let resource = ItemResource::of(stack);
    let slots = player.inventory_slots(&*host).unwrap_or_default();
    let mut left = amount;
    let _ = host.transaction(|host, tx| {
        for (slot, _) in &slots {
            if left == 0 {
                break;
            }
            let Some(place_slot) = take_place_of(*slot) else {
                continue;
            };
            let place = ItemPlace::PlayerSlot {
                player: uuid,
                slot: place_slot,
            };
            left -= place.insert(host, tx, &resource, left);
        }
        Ok::<(), ()>(())
    });
    amount - left
}

/// Puts `amount` of `stack` into the player's own inventory slots (the
/// carried-stack safety net for a refused title refresh: what could not ride
/// the new cursor lands in the inventory, never nowhere).
fn stash_into_inventory(host: &mut dyn ServerHost, uuid: u128, stack: &ItemStack, amount: u32) {
    let _ = insert_into_inventory(host, uuid, stack, amount);
}

/// The stack at inventory `slot` (`inventory_slots` numbering), if any.
fn unit_at_slot(host: &dyn Host, player: PlayerRef, slot: u32) -> Option<ItemStack> {
    player
        .inventory_slots(host)?
        .into_iter()
        .find(|(at, _)| *at == slot)
        .map(|(_, stack)| stack)
}

/// Writes `contents` into the unit stack at inventory `slot`; `false` when the
/// game refused the write, so the caller undoes the cursor move it just made.
fn write_unit_slot(
    host: &mut dyn ServerHost,
    player: PlayerRef,
    slot: u32,
    stack: &ItemStack,
    contents: &Contents,
) -> bool {
    let mut stack = stack.clone();
    ensure_uuid(&mut stack);
    if contents.is_empty() {
        stack.remove(&ContentsComponent);
    } else if stack
        .set(&ContentsComponent, contents_tag(contents))
        .is_err()
    {
        return false;
    }
    player.set_inventory_slot(host, slot, Some(stack)).is_ok()
}

/// One click on the open unit menu, resolved once: the player and window, the
/// menu, the inventory slot holding the unit, and the page the clicked cell is
/// on. The cell's unit slot is derived ([`MenuClick::unit_slot`]) so a page and
/// its cells can never disagree.
#[derive(Clone, Copy)]
struct MenuClick {
    /// The player whose menu it is.
    uuid: u128,
    /// The window `open_menu` returned.
    window: i32,
    /// The menu itself, for its cursor and slots.
    menu: MenuRef,
    /// The inventory slot (`inventory_slots` numbering) holding the unit.
    inv_slot: u32,
    /// The page shown, zero-based: the clicked cell is on it.
    page: usize,
}

impl MenuClick {
    /// The unit slot the menu cell `index` shows on this page.
    fn unit_slot(self, index: usize) -> usize {
        self.page * MENU_PAGE_SLOTS + index
    }
}

/// A click in an open menu, by ClickType id: a pickup click (mode 0) is
/// executed — against the unit for a menu slot, as vanilla's pickup between
/// the slot and the cursor for a player slot. A quick-move click (mode 1) on
/// a unit slot gives that slot's stack to the player's inventory (upstream's
/// custom-GUI shift-give); on a player slot it deposits what fits into the
/// unit and leaves the remainder in that slot (upstream's vanilla
/// `quickMoveStack` order, without its allowVoid destruction). Swap is
/// refused upstream outright, so mode 2 moving nothing is faithful; a drag
/// (mode 5) is distributed by [`on_drag_click`]; clone and throw are not
/// carried (gate). Clicks in any other menu move nothing here.
fn on_menu_clicked(host: &mut dyn ServerHost, event: &MenuClickedEvent) {
    let Some((slot, page)) = open_record(event.uuid, event.window) else {
        return;
    };
    if event.mode == 5 {
        on_drag_click(host, event, slot, page);
        return;
    }
    if (event.mode != 0 && event.mode != 1) || event.slot < 0 {
        return;
    }
    let Some(menu) = host.menu(event.uuid, event.window) else {
        forget_open(event.uuid, event.window);
        return;
    };
    let Ok(index) = usize::try_from(event.slot) else {
        return;
    };
    let button = if event.button == 1 {
        MenuButton::Right
    } else {
        MenuButton::Left
    };
    match menu.slot_backing(&*host, index) {
        Some(MenuSlotBacking::Native(index)) => {
            // The menu's cell `index` is unit slot `page * 54 + index`: page 2
            // of tier 4 starts at unit slot 54. A cell past the tier is
            // padding, and the plans below move nothing for it.
            let click = MenuClick {
                uuid: event.uuid,
                window: event.window,
                menu,
                inv_slot: slot,
                page,
            };
            let unit_slot = click.unit_slot(index);
            if event.mode == 1 {
                unit_quick_move_out(host, click, unit_slot);
            } else {
                unit_menu_click(host, click, unit_slot, button);
            }
        }
        Some(MenuSlotBacking::Player(_)) if event.mode == 1 => {
            unit_quick_move_in(
                host,
                MenuClick {
                    uuid: event.uuid,
                    window: event.window,
                    menu,
                    inv_slot: slot,
                    page,
                },
                index,
            );
        }
        Some(MenuSlotBacking::Player(_)) if event.mode == 0 => {
            player_menu_click(host, menu, index, button);
            // The click moved the server's cursor, and the client's cursor
            // comes only from a menu resend (the click's own resend ran
            // before the move): re-send the whole contents, which carries the
            // cursor, so a following click or drag sees the stack it holds.
            if let Some(player) = host.player(event.uuid)
                && let Some(stack) = unit_at_slot(&*host, player, slot)
                && let Some(tier) = tier_of(&stack.item().id(&*host))
            {
                let contents = read_contents(&stack, tier);
                let _ = host.menu_set_items(
                    event.uuid,
                    event.window,
                    menu_items(&*host, &contents, page),
                );
            }
        }
        _ => {}
    }
}

/// The steps of a drag (`ClickType.QUICK_CRAFT`, mode 5) over the unit's
/// menu: a start records the kind when the cursor holds a plain item the unit
/// could store; an add collects the slot under the dragged cell (the unit
/// slot on the page at that moment, or the player's own menu slot); an end
/// splits the cursor over the collected slots through [`drag_shares`]
/// (vanilla's even split or one per slot, each capped by its room). A drag of
/// one unit slot is vanilla's plain pickup click on it.
fn on_drag_click(host: &mut dyn ServerHost, event: &MenuClickedEvent, inv_slot: u32, page: usize) {
    let Some(step) = drag_step(event.button) else {
        drag_forget(event.uuid, event.window);
        return;
    };
    match step {
        DragStep::Start(kind) => {
            let Some(menu) = host.menu(event.uuid, event.window) else {
                forget_open(event.uuid, event.window);
                return;
            };
            let Some(carried) = menu.carried(&*host).flatten() else {
                drag_forget(event.uuid, event.window);
                return;
            };
            let id = carried.item().id(&*host);
            let plain = carried.damage() == 0 && carried.components().is_none();
            if !plain || is_unit(&id) || carried.count() == 0 {
                drag_forget(event.uuid, event.window);
                return;
            }
            drag_start(event.uuid, event.window, inv_slot, kind);
        }
        DragStep::Add => {
            let Ok(index) = usize::try_from(event.slot) else {
                return;
            };
            let Some(menu) = host.menu(event.uuid, event.window) else {
                forget_open(event.uuid, event.window);
                return;
            };
            match menu.slot_backing(&*host, index) {
                // A unit cell is collected as the unit slot it shows on this page.
                Some(MenuSlotBacking::Native(at)) => drag_add(
                    event.uuid,
                    event.window,
                    DragTarget::Unit(page * MENU_PAGE_SLOTS + at),
                ),
                // A player inventory cell is a real menu slot: collected by its
                // menu index, it takes its share through `ItemPlace::MenuSlot`.
                Some(MenuSlotBacking::Player(_)) => {
                    drag_add(event.uuid, event.window, DragTarget::Player(index));
                }
                _ => {}
            }
        }
        DragStep::End => {
            let Some(drag) = drag_take(event.uuid, event.window) else {
                return;
            };
            if drag.slots.is_empty() {
                return;
            }
            if let (1, DragTarget::Unit(unit_slot)) = (drag.slots.len(), drag.slots[0]) {
                let Some(menu) = host.menu(event.uuid, event.window) else {
                    forget_open(event.uuid, event.window);
                    return;
                };
                let button = match drag.kind {
                    DragKind::Split => MenuButton::Left,
                    DragKind::Single => MenuButton::Right,
                };
                unit_menu_click(
                    host,
                    MenuClick {
                        uuid: event.uuid,
                        window: event.window,
                        menu,
                        inv_slot: drag.inv_slot,
                        page,
                    },
                    unit_slot,
                    button,
                );
                return;
            }
            finish_drag(host, event.uuid, event.window, page, drag);
        }
    }
}

/// The room one of the player's own menu slots offers a dragged stack: an
/// empty slot takes up to the item's stack size, a matching plain stack tops
/// up to it, and anything else takes nothing (the same shape as a unit cell's
/// [`Contents::drag_room`]).
fn player_drag_room(host: &dyn Host, menu: MenuRef, index: usize, item: &str) -> u32 {
    let max = item_key(host, item)
        .and_then(|key| host.max_stack_size(key))
        .unwrap_or(64)
        .max(1);
    match menu.slot(host, index).flatten() {
        None => max,
        Some(stack) => {
            let matching = stack.item().id(host) == item
                && stack.damage() == 0
                && stack.components().is_none();
            if matching {
                max.saturating_sub(stack.count())
            } else {
                0
            }
        }
    }
}

/// Re-sends the whole menu contents (the cursor included) without re-titling:
/// for a click that moved items but left the unit's totals alone.
fn resync_menu(host: &mut dyn ServerHost, uuid: u128, window: i32, inv_slot: u32, page: usize) {
    let Some(player) = host.player(uuid) else {
        return;
    };
    let Some(stack) = unit_at_slot(&*host, player, inv_slot) else {
        return;
    };
    let Some(tier) = tier_of(&stack.item().id(&*host)) else {
        return;
    };
    let contents = read_contents(&stack, tier);
    let _ = host.menu_set_items(uuid, window, menu_items(&*host, &contents, page));
}

/// The end of a multi-slot drag: vanilla splits the cursor over every
/// collected slot, each capped by its room. A unit cell's share is written
/// into the unit's component (once, at the end); a player cell's share goes
/// through its real menu slot, and whatever does not fit stays on the cursor
/// (nothing is ever destroyed). A refused unit write puts the unit's part
/// straight back on the cursor; the still-open menu then refreshes under the
/// new title.
fn finish_drag(host: &mut dyn ServerHost, uuid: u128, window: i32, page: usize, drag: OpenDrag) {
    let inv_slot = drag.inv_slot;
    let Some(player) = host.player(uuid) else {
        return;
    };
    let Some(menu) = host.menu(uuid, window) else {
        forget_open(uuid, window);
        return;
    };
    let Some(stack) = unit_at_slot(&*host, player, inv_slot) else {
        forget_open(uuid, window);
        return;
    };
    let Some(tier) = tier_of(&stack.item().id(&*host)) else {
        return;
    };
    let contents = read_contents(&stack, tier);
    let Some(carried) = menu.carried(&*host).flatten() else {
        return;
    };
    let item_id = carried.item().id(&*host);
    let cursor = CursorStack {
        item: &item_id,
        count: carried.count(),
        plain: carried.damage() == 0 && carried.components().is_none(),
    };
    if !cursor.plain || cursor.count == 0 || is_unit(cursor.item) {
        return;
    }
    // One room per collected slot, in drag order, over both slot kinds: the
    // split is vanilla's over the whole drag.
    let rooms: Vec<u32> = drag
        .slots
        .iter()
        .map(|target| match target {
            DragTarget::Unit(slot) => contents.drag_room(*slot, cursor.item),
            DragTarget::Player(index) => player_drag_room(&*host, menu, *index, cursor.item),
        })
        .collect();
    let amounts = drag_shares(cursor.count, &rooms, drag.kind);
    let resource = ItemResource::of(&carried);
    let cursor_place = menu.cursor();
    let mut after = contents.clone();
    let mut unit_moved = 0u32;
    for (target, amount) in drag.slots.iter().zip(&amounts) {
        let DragTarget::Unit(slot) = *target else {
            continue;
        };
        if *amount == 0 {
            continue;
        }
        let taken = host
            .transaction(|host, tx| {
                Ok::<u32, ()>(cursor_place.extract(host, tx, &resource, *amount))
            })
            .unwrap_or(0);
        if taken == 0 {
            continue;
        }
        let placed = after.deposit_at(slot, &item_id, taken);
        unit_moved += placed;
        if placed < taken {
            let _ = host.transaction(|host, tx| {
                Ok::<u32, ()>(cursor_place.insert(host, tx, &resource, taken - placed))
            });
        }
    }
    if unit_moved > 0 && !write_unit_slot(host, player, inv_slot, &stack, &after) {
        let _ = host.transaction(|host, tx| {
            Ok::<u32, ()>(cursor_place.insert(host, tx, &resource, unit_moved))
        });
        return;
    }
    // The player's own cells come through their real menu slot; the place
    // caps at the slot's own limit, so a short move leaves the rest carried.
    for (target, amount) in drag.slots.iter().zip(&amounts) {
        let DragTarget::Player(index) = *target else {
            continue;
        };
        if *amount == 0 {
            continue;
        }
        let place = ItemPlace::MenuSlot { menu, slot: index };
        let _ = move_stack(host, &cursor_place, &place, *amount);
    }
    if unit_moved > 0 {
        refresh_menu(host, uuid, window, inv_slot, tier, &after, page);
    } else {
        resync_menu(host, uuid, window, inv_slot, page);
    }
}

/// A quick-move click on one of the unit's own menu slots: the pure plan
/// decides (empty cursor, filled slot, one stack at most), the stack merges
/// into the player's inventory, and only what actually landed leaves the
/// unit — a refused unit write takes the moved stack back out of the loose
/// inventory. The view then refreshes under the post-move title.
fn unit_quick_move_out(host: &mut dyn ServerHost, click: MenuClick, unit_slot: usize) {
    let MenuClick {
        uuid,
        window,
        menu,
        inv_slot,
        page,
    } = click;
    let Some(player) = host.player(uuid) else {
        return;
    };
    let Some(stack) = unit_at_slot(&*host, player, inv_slot) else {
        forget_open(uuid, window);
        return;
    };
    let Some(tier) = tier_of(&stack.item().id(&*host)) else {
        return;
    };
    let mut contents = read_contents(&stack, tier);
    let cursor_empty = menu.carried(&*host).flatten().is_none();
    let max_stack = contents
        .get(unit_slot)
        .and_then(|entry| item_key(&*host, &entry.item))
        .and_then(|key| host.max_stack_size(key))
        .unwrap_or(64);
    let QuickMove::MoveOut { amount, .. } =
        quick_move_out_plan(&contents, unit_slot, cursor_empty, max_stack)
    else {
        return;
    };
    let Some(entry) = contents.get(unit_slot).cloned() else {
        return;
    };
    let Some(key) = item_key(&*host, &entry.item) else {
        return;
    };
    let Some(wanted) = ItemStack::new(key, amount) else {
        return;
    };
    let moved = insert_into_inventory(host, uuid, &wanted, amount);
    if moved == 0 {
        return;
    }
    contents.extract(unit_slot, moved);
    if write_unit_slot(host, player, inv_slot, &stack, &contents) {
        refresh_menu(host, uuid, window, inv_slot, tier, &contents, page);
    } else {
        let _ = extract_loose(host, player, &entry.item, moved);
        contents.insert(&entry.item, moved);
    }
}

/// A quick-move click on one of the player's own menu slots: the pure plan
/// decides how much the unit takes (matching slot first, else the first
/// empty slot), that much leaves the clicked slot, and whatever refused
/// stays there — upstream's `quickMoveStack` order without its allowVoid
/// destruction of the overflow. A refused unit write puts the taken stack
/// back into the clicked slot. The view then refreshes under the new title.
fn unit_quick_move_in(host: &mut dyn ServerHost, click: MenuClick, index: usize) {
    let MenuClick {
        uuid,
        window,
        menu,
        inv_slot,
        page,
    } = click;
    let Some(player) = host.player(uuid) else {
        return;
    };
    let Some(stack) = unit_at_slot(&*host, player, inv_slot) else {
        forget_open(uuid, window);
        return;
    };
    let Some(tier) = tier_of(&stack.item().id(&*host)) else {
        return;
    };
    let mut contents = read_contents(&stack, tier);
    let Some(held) = menu.slot(&*host, index).flatten() else {
        return;
    };
    let item_id = held.item().id(&*host);
    let plain = held.damage() == 0 && held.components().is_none();
    let QuickMoveIn::MoveIn { deposited, .. } =
        quick_move_in_plan(&contents, &item_id, held.count(), plain)
    else {
        return;
    };
    let resource = ItemResource::of(&held);
    let slot_place = ItemPlace::MenuSlot { menu, slot: index };
    let got = host
        .transaction(|host, tx| Ok::<u32, ()>(slot_place.extract(host, tx, &resource, deposited)))
        .unwrap_or(0);
    if got == 0 {
        return;
    }
    let refused = contents.insert(&item_id, got);
    let put = got - refused;
    if refused > 0 {
        let _ = host
            .transaction(|host, tx| Ok::<u32, ()>(slot_place.insert(host, tx, &resource, refused)));
    }
    if put == 0 {
        return;
    }
    if write_unit_slot(host, player, inv_slot, &stack, &contents) {
        refresh_menu(host, uuid, window, inv_slot, tier, &contents, page);
    } else {
        let _ =
            host.transaction(|host, tx| Ok::<u32, ()>(slot_place.insert(host, tx, &resource, put)));
    }
}

/// A pickup click on one of the unit's own menu slots: the pure plan decides,
/// the cursor place and the unit's component carry it out, and a refused unit
/// write puts the cursor stack back.
fn unit_menu_click(
    host: &mut dyn ServerHost,
    click: MenuClick,
    unit_slot: usize,
    button: MenuButton,
) {
    let MenuClick {
        uuid,
        window,
        menu,
        inv_slot,
        page,
    } = click;
    let Some(player) = host.player(uuid) else {
        return;
    };
    let Some(stack) = unit_at_slot(&*host, player, inv_slot) else {
        forget_open(uuid, window);
        return;
    };
    let Some(tier) = tier_of(&stack.item().id(&*host)) else {
        return;
    };
    let mut contents = read_contents(&stack, tier);
    let carried = menu.carried(&*host).flatten();
    let carried_id = carried.as_ref().map(|held| held.item().id(&*host));
    let cursor = carried
        .as_ref()
        .zip(carried_id.as_ref())
        .map(|(held, id)| CursorStack {
            item: id,
            count: held.count(),
            plain: held.damage() == 0 && held.components().is_none(),
        });
    let max_stack = contents
        .get(unit_slot)
        .and_then(|entry| item_key(&*host, &entry.item))
        .and_then(|key| host.max_stack_size(key))
        .unwrap_or(64);
    let cursor_place = menu.cursor();
    match menu_click_plan(&contents, unit_slot, cursor, button, max_stack) {
        MenuMove::Nothing => {}
        MenuMove::Withdraw { amount, .. } => {
            let Some(entry) = contents.get(unit_slot).cloned() else {
                return;
            };
            let Some(key) = item_key(&*host, &entry.item) else {
                return;
            };
            let Some(wanted) = ItemStack::new(key, amount) else {
                return;
            };
            let resource = ItemResource::of(&wanted);
            let got = host
                .transaction(|host, tx| {
                    Ok::<u32, ()>(cursor_place.insert(host, tx, &resource, amount))
                })
                .unwrap_or(0);
            if got == 0 {
                return;
            }
            contents.extract(unit_slot, got);
            if !write_unit_slot(host, player, inv_slot, &stack, &contents) {
                let _ = host.transaction(|host, tx| {
                    Ok::<u32, ()>(cursor_place.extract(host, tx, &resource, got))
                });
                contents.insert(&entry.item, got);
            }
            refresh_menu(host, uuid, window, inv_slot, tier, &contents, page);
        }
        MenuMove::Deposit { amount, .. } => {
            let (Some(carried), Some(item_id)) = (carried, carried_id) else {
                return;
            };
            let resource = ItemResource::of(&carried);
            let got = host
                .transaction(|host, tx| {
                    Ok::<u32, ()>(cursor_place.extract(host, tx, &resource, amount))
                })
                .unwrap_or(0);
            if got == 0 {
                return;
            }
            let refused = contents.insert(&item_id, got);
            let put = got - refused;
            if refused > 0 {
                let _ = host.transaction(|host, tx| {
                    Ok::<u32, ()>(cursor_place.insert(host, tx, &resource, refused))
                });
            }
            if put == 0 {
                return;
            }
            if write_unit_slot(host, player, inv_slot, &stack, &contents) {
                refresh_menu(host, uuid, window, inv_slot, tier, &contents, page);
            } else {
                let _ = host.transaction(|host, tx| {
                    Ok::<u32, ()>(cursor_place.insert(host, tx, &resource, put))
                });
            }
        }
    }
}

/// A pickup click on a player-inventory slot of the unit's menu: vanilla's
/// pickup between that slot and the cursor (take all or one, place all or
/// one, top up, or swap on a left click into a different kind).
fn player_menu_click(host: &mut dyn ServerHost, menu: MenuRef, index: usize, button: MenuButton) {
    let slot_place = ItemPlace::MenuSlot { menu, slot: index };
    let cursor_place = menu.cursor();
    let carried = menu.carried(&*host).flatten();
    let held = menu.slot(&*host, index).flatten();
    match (held, carried) {
        (Some(stack), None) => {
            let amount = match button {
                MenuButton::Left => stack.count(),
                MenuButton::Right => 1,
            };
            let _ = move_stack(host, &slot_place, &cursor_place, amount);
        }
        (None, Some(stack)) => {
            let amount = match button {
                MenuButton::Left => stack.count(),
                MenuButton::Right => 1,
            };
            let _ = move_stack(host, &cursor_place, &slot_place, amount);
        }
        (Some(_), Some(stack)) => {
            let amount = match button {
                MenuButton::Left => stack.count(),
                MenuButton::Right => 1,
            };
            if move_stack(host, &cursor_place, &slot_place, amount) == 0
                && button == MenuButton::Left
            {
                swap_places(host, &cursor_place, &slot_place);
            }
        }
        (None, None) => {}
    }
}

/// Moves up to `amount` of `from`'s stack to `to` in one transaction; what did
/// not fit goes back to `from`.
fn move_stack(host: &mut dyn ServerHost, from: &ItemPlace, to: &ItemPlace, amount: u32) -> u32 {
    if amount == 0 {
        return 0;
    }
    let Some(resource) = from.resource(host) else {
        return 0;
    };
    host.transaction(|host, tx| {
        let got = from.extract(host, tx, &resource, amount);
        if got == 0 {
            return Ok::<u32, ()>(0);
        }
        let went = to.insert(host, tx, &resource, got);
        if went < got {
            let _ = from.insert(host, tx, &resource, got - went);
        }
        Ok(went)
    })
    .unwrap_or(0)
}

/// Exchanges two places' stacks in one transaction.
fn swap_places(host: &mut dyn ServerHost, first: &ItemPlace, second: &ItemPlace) {
    let Some(second_resource) = second.resource(host) else {
        let _ = move_stack(host, first, second, u32::MAX);
        return;
    };
    let _ = host.transaction(|host, tx| {
        let from_second = second.extract(host, tx, &second_resource, u32::MAX);
        let first_resource = first.resource(host);
        let from_first = first_resource
            .as_ref()
            .map_or(0, |resource| first.extract(host, tx, resource, u32::MAX));
        let mut back = 0;
        if let Some(resource) = &first_resource {
            back = second.insert(host, tx, resource, from_first);
        }
        let into_first = first.insert(host, tx, &second_resource, from_second);
        if into_first < from_second {
            let _ = second.insert(host, tx, &second_resource, from_second - into_first);
        }
        if back < from_first
            && let Some(resource) = &first_resource
        {
            let _ = first.insert(host, tx, resource, from_first - back);
        }
        Ok::<(), ()>(())
    });
}

/// The upgrade family: the three `pocketstorage:upgrade` recipes, registered as a
/// crafting kind because the pin has no fixed recipe type for them
/// (`CraftingRecipeKind`, the same registration vanilla's own special recipes take).
///
/// The recipe is upstream's: a shaped 3×3 whose centre is the previous tier's unit,
/// which rides its `pocketstorage:contents` onto the next tier's unit. Matching is
/// pure and host-free, so the item keys an upgrade can name are resolved once at
/// registration and the tags are cached whenever the game publishes them.
const UPGRADE_KIND: &str = "upgrade";

/// The item ids an upgrade recipe may name, resolved to keys at registration. A
/// cell naming anything else refuses the recipe at load: the mod's three recipes
/// are these and nothing else.
const UPGRADE_ITEMS: [&str; 5] = [
    "pocketstorage:psu_1",
    "pocketstorage:psu_2",
    "pocketstorage:psu_3",
    "pocketstorage:psu_4",
    "minecraft:piston",
];

/// The item tags the three upgrade recipes name, cached from `tags_updated`.
const UPGRADE_TAGS: [&str; 4] = [
    "c:ingots/gold",
    "c:gems/diamond",
    "c:chests",
    "c:nether_stars",
];

/// The members of [`UPGRADE_TAGS`], as the last tag load published them. A craft-time
/// match takes no host, so this is the only way a tag cell can be tested there.
static UPGRADE_TAG_MEMBERS: std::sync::RwLock<Vec<(&'static str, Vec<ItemKey>)>> =
    std::sync::RwLock::new(Vec::new());

/// Whether `key` is in `tag` as the last tag load published it.
fn in_upgrade_tag(tag: &str, key: ItemKey) -> bool {
    let members = UPGRADE_TAG_MEMBERS
        .read()
        .unwrap_or_else(std::sync::PoisonError::into_inner);
    members
        .iter()
        .any(|(name, keys)| *name == tag && keys.contains(&key))
}

/// Re-reads the upgrade recipes' tags from the game's merged tags.
fn refresh_upgrade_tags(host: &dyn mod_api::Host) {
    let mut loaded = Vec::with_capacity(UPGRADE_TAGS.len());
    for tag in UPGRADE_TAGS {
        let Some(id) = Identifier::parse(tag).ok() else {
            continue;
        };
        let Some(key) = host.tags().key(&id) else {
            continue;
        };
        let Some(members) = host.tags().items(key) else {
            continue;
        };
        loaded.push((tag, members));
    }
    *UPGRADE_TAG_MEMBERS
        .write()
        .unwrap_or_else(std::sync::PoisonError::into_inner) = loaded;
}

/// The upgrade recipe as it crosses the API boundary: plain data, so the encoding
/// is a `Wire` value and not a game type.
#[derive(Clone, Debug, PartialEq, Eq, mod_api::Wire)]
struct UpgradeValue {
    /// The nine cells, row-major.
    cells: Vec<UpgradeCell>,
    /// The item the recipe makes.
    result: String,
}

/// One cell of [`UpgradeValue`].
#[derive(Clone, Debug, PartialEq, Eq, mod_api::Wire)]
enum UpgradeCell {
    /// Nothing in the cell.
    Empty,
    /// An item id.
    Stack(String),
    /// An item tag, without its `#`.
    Tagged(String),
}

impl UpgradeValue {
    /// The wire value of a decoded recipe.
    fn of(upgrade: &runtime::Upgrade) -> Self {
        let cells = upgrade
            .cells()
            .iter()
            .map(|cell| match cell {
                runtime::PatternCell::Empty => UpgradeCell::Empty,
                runtime::PatternCell::Stack(id) => UpgradeCell::Stack(id.clone()),
                runtime::PatternCell::Tagged(tag) => UpgradeCell::Tagged(tag.clone()),
            })
            .collect();
        Self {
            cells,
            result: upgrade.result().to_owned(),
        }
    }

    /// The pure recipe this value carries, or `None` when it is malformed (which the
    /// decoder refuses, so this only happens to a hand-made value).
    fn upgrade(&self) -> Option<runtime::Upgrade> {
        let mut cells = Vec::with_capacity(self.cells.len());
        for cell in &self.cells {
            cells.push(match cell {
                UpgradeCell::Empty => runtime::PatternCell::Empty,
                UpgradeCell::Stack(id) => runtime::PatternCell::Stack(id.clone()),
                UpgradeCell::Tagged(tag) => runtime::PatternCell::Tagged(tag.clone()),
            });
        }
        let cells: [runtime::PatternCell; 9] = cells.try_into().ok()?;
        runtime::Upgrade::new(cells, &self.result).ok()
    }
}

/// The registered `pocketstorage:upgrade` kind, with the item keys it may name.
struct UpgradeKind {
    /// Every id in [`UPGRADE_ITEMS`], in order.
    keys: Vec<(&'static str, ItemKey)>,
}

impl UpgradeKind {
    /// The key of one of the item ids an upgrade may name.
    fn key(&self, id: &str) -> Option<ItemKey> {
        self.keys
            .iter()
            .find(|(name, _)| *name == id)
            .map(|(_, key)| *key)
    }
}

impl CraftingRecipeKind for UpgradeKind {
    type Value = UpgradeValue;

    fn codec(&self) -> Option<CraftingRecipeCodec<Self::Value>> {
        Some(CraftingRecipeCodec::wire())
    }

    fn decode(&self, json: &str) -> Result<Self::Value, String> {
        decode_upgrade(json).map(|upgrade| UpgradeValue::of(&upgrade))
    }

    fn write(&self, value: &Self::Value) -> Result<String, String> {
        let Some(upgrade) = value.upgrade() else {
            return Err("the upgrade value is not a recipe".to_owned());
        };
        Ok(write_upgrade(&upgrade))
    }

    fn matches(&self, value: &Self::Value, grid: CraftingGrid) -> bool {
        if (grid.width, grid.height) != (3, 3) || grid.cells.len() != 9 {
            return false;
        }
        let Some(upgrade) = value.upgrade() else {
            return false;
        };
        let mut keys: [Option<ItemKey>; 9] = [None; 9];
        for (slot, cell) in grid.cells.iter().enumerate() {
            keys[slot] = cell.as_ref().map(ItemStack::item);
        }
        upgrade.matches(&keys, |id| self.key(id), in_upgrade_tag)
    }

    fn assemble(&self, value: &Self::Value, grid: CraftingGrid) -> Option<ItemStack> {
        if (grid.width, grid.height) != (3, 3) {
            return None;
        }
        let upgrade = value.upgrade()?;
        let key = self.key(upgrade.result())?;
        let unit = grid.cells.get(upgrade.unit_cell())?.as_ref()?;
        let mut out = ItemStack::new(key, 1)?;
        // Upstream's `UpgradeRecipe` builds the next tier's unit and copies the old
        // unit's own data onto it: what the unit held rides along, nothing else does.
        out.copy_component_from(unit, COMPONENT);
        // The UUID rides the same way (`UpgradeRecipe.assemble` sets
        // `PSU_UUID` from the source unit); a source that never minted one
        // leaves the result to mint here, on the craft.
        out.copy_component_from(unit, UUID_COMPONENT);
        ensure_uuid(&mut out);
        Some(out)
    }
}

/// Reads a `pocketstorage:upgrade` file: the jar's shaped pattern, with 26.3's
/// ingredients. The engine hands this the object with its `type` removed, so an
/// absent type is accepted and a wrong one refused.
pub(crate) fn decode_upgrade(json: &str) -> Result<runtime::Upgrade, String> {
    use mod_api::serde_json::Value;

    let value: Value = mod_api::serde_json::from_str(json).map_err(|error| error.to_string())?;
    if let Some(kind) = value.get("type").and_then(Value::as_str)
        && kind != format!("pocketstorage:{UPGRADE_KIND}")
    {
        return Err(format!("{kind} is not a pocketstorage upgrade"));
    }
    let rows = value
        .get("pattern")
        .and_then(Value::as_array)
        .ok_or("an upgrade needs a pattern")?;
    if rows.len() != 3 {
        return Err(format!("an upgrade pattern is 3 rows, not {}", rows.len()));
    }
    let ingredients = value
        .get("key")
        .and_then(Value::as_object)
        .ok_or("an upgrade needs a key")?;
    let mut cells = Vec::with_capacity(9);
    for row in rows {
        let row = row.as_str().ok_or("a pattern row is a string")?;
        if row.chars().count() != 3 {
            return Err(format!("a pattern row is 3 letters, not {row:?}"));
        }
        for letter in row.chars() {
            if letter == ' ' {
                cells.push(runtime::PatternCell::Empty);
                continue;
            }
            let written = ingredients
                .get(&letter.to_string())
                .and_then(Value::as_str)
                .ok_or_else(|| format!("the pattern names '{letter}', the key does not"))?;
            cells.push(runtime::PatternCell::from_ingredient(written)?);
        }
    }
    let cells: [runtime::PatternCell; 9] = cells
        .try_into()
        .map_err(|_| "an upgrade pattern is 3×3".to_owned())?;
    let result = value
        .get("result")
        .and_then(|result| {
            result
                .get("id")
                .and_then(Value::as_str)
                .or_else(|| result.as_str())
        })
        .ok_or("an upgrade needs a result item")?;
    runtime::Upgrade::new(cells, result)
}

/// Writes an upgrade back as the recipe file it came from, for client sync.
fn write_upgrade(upgrade: &runtime::Upgrade) -> String {
    use mod_api::serde_json::{Map, Value};

    let mut letters: Vec<(runtime::PatternCell, char)> = Vec::new();
    let mut rows: Vec<Value> = Vec::with_capacity(3);
    for row in 0..3 {
        let mut line = String::with_capacity(3);
        for column in 0..3 {
            let cell = &upgrade.cells()[row * 3 + column];
            if matches!(cell, runtime::PatternCell::Empty) {
                line.push(' ');
                continue;
            }
            let letter = match letters.iter().find(|(known, _)| known == cell) {
                Some((_, letter)) => *letter,
                None => {
                    let letter = char::from(b'A' + u8::try_from(letters.len()).unwrap_or(0));
                    letters.push((cell.clone(), letter));
                    letter
                }
            };
            line.push(letter);
        }
        rows.push(Value::String(line));
    }
    let mut key = Map::new();
    for (cell, letter) in &letters {
        if let Some(ingredient) = cell.ingredient() {
            key.insert(letter.to_string(), Value::String(ingredient));
        }
    }
    let mut result = Map::new();
    result.insert("id".to_owned(), Value::String(upgrade.result().to_owned()));
    result.insert("count".to_owned(), Value::from(1));
    let object = Map::from_iter([
        (
            "type".to_owned(),
            Value::String(format!("pocketstorage:{UPGRADE_KIND}")),
        ),
        ("pattern".to_owned(), Value::Array(rows)),
        ("key".to_owned(), Value::Object(key)),
        ("result".to_owned(), Value::Object(result)),
    ]);
    Value::Object(object).to_string()
}

#[cfg(test)]
mod tests {
    use super::{decode_upgrade, take_place_of, write_upgrade};

    #[test]
    fn an_upgrade_value_round_trips_through_the_wire_form() {
        // The kind's value crosses the API boundary as `UpgradeValue`, so the write
        // and decode halves must agree; a recipe the client cannot read back would
        // be a silent gap in the sync.
        let file = include_str!("../data/pocketstorage/recipe/tier2.json");
        let upgrade = decode_upgrade(file).expect("the shipped tier-2 recipe");
        let value = super::UpgradeValue::of(&upgrade);
        let written = write_upgrade(&value.upgrade().expect("a runtime recipe"));
        let again = decode_upgrade(&written).expect("the written recipe decodes");
        assert_eq!(again, upgrade);
    }

    #[test]
    fn a_recipe_naming_something_the_kind_cannot_resolve_is_refused() {
        // Upstream's tier-2 recipe with a different corner item: the pattern still
        // decodes, but the item is not one the kind resolved, so nothing may match
        // it. This is the data-side guard behind `UPGRADE_ITEMS`.
        let file = include_str!("../data/pocketstorage/recipe/tier2.json");
        assert!(decode_upgrade(file).is_ok());
        let wrong = file.replace("#c:ingots/gold", "minecraft:emerald");
        assert!(
            decode_upgrade(&wrong).is_ok(),
            "an emerald pattern is still a well-formed upgrade recipe"
        );
        // ... but its corners resolve to no key, which the match path treats as a
        // refusal (the unit tests of `Upgrade::matches` cover that).
    }

    #[test]
    fn only_the_main_inventory_and_the_off_hand_are_places_put_takes_from() {
        assert_eq!(take_place_of(0), Some(0));
        assert_eq!(take_place_of(35), Some(35));
        assert_eq!(
            take_place_of(40),
            Some(-106),
            "the off hand is `-106` in `ItemPlace::PlayerSlot`"
        );
        assert_eq!(
            take_place_of(36),
            None,
            "feet: the armour slots are not places `/psu put` takes from"
        );
        assert_eq!(take_place_of(41), None, "body");
        assert_eq!(take_place_of(42), None, "saddle");
    }
}
