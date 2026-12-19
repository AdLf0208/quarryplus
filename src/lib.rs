//! QuarryPlus for Horizon — the Quarry machine and its carried content.
//!
//! [`runtime`] is the port's pure logic (the dig area and its order, the FE cost of a
//! break, the mining tick and the drop plan) and carries its own tests; this file is
//! only the game glue.
//!
//! Upstream keeps a quarry's work as an `Area` (frame bounds), a `targetPos` iterator and
//! a `PowerEntity` energy buffer. A plain quarry mines one layer at a time from the top
//! down, one block per action, and each break costs `hardness * 25 FE` (no enchantments)
//! with a 10,000 FE buffer. The buffer is the game's default energy domain for a mod block
//! (`Registrar::block_energy`), saved in the block entity's `energy` int; the nine-slot
//! inventory is its default item domain (`Registrar::block_container`); the blocks come
//! from the `assets/` and `data/` this package carries.
mod runtime;

use std::sync::OnceLock;

use mod_api::{
    self, BlockDropsEvent, BlockEntityPart, BlockEntityRef, BlockEntityTickEvent,
    BlockEntityTickReply, BlockEntityTicksEvent, BlockPart, BlockState, BlockUpdateFlags, Command,
    CommandArgumentValue, CommandSource, Compound, Direction, Dist, ENTITY_ITEMS, FLUIDS, Flow,
    FluidResource, FluidStack, Hand, Hooks, HostBlockStates, HostSide, HostTransaction, Identifier,
    InteractionResult, ItemKey, ItemPart, ItemResource, ItemStack, LevelHost, LevelRef,
    MinecartKind, ModContainer, ModEnergyBuffer, ModFluidTanks, OnBlockPlacedByEvent,
    RegisterCommandsEvent, Registrar, RegistrationContext, RightClickBlockEvent,
    RunModCommandEvent, STORAGE, Screen, ScreenEvent, ServerHost, Tag, Text,
};

use runtime::{
    Area, DEFAULT_DEPTH, DEFAULT_RADIUS, Enchantments, Examined, Facing, Filter, INSPECT_RANGE,
    LEVEL_ADMINS, MARKER_RANGE, MAX_ENERGY, MINE_TICKS, Mining, PumpPlan, Repeats, Rights,
    Stack as DropStack, Tank, Tick, adoptable_link, bedrock_cost, bedrock_removable,
    break_cost_enchanted, capacity_for, drain_tank, drop_plan, fill_tank, frame_bounds_of,
    frame_cells, frame_charge, frame_place_list, mark_started, marker_bounds, may_inspect,
    may_mine, placement_bounds, pump_chain, pump_edges, remove_bedrock, repeat_count,
    spawn_protection_from,
};

/// The block and its item.
const QUARRY: &str = "quarryplus:quarry";
/// The block entity type this mod declares for the block, in its own namespace.
const QUARRY_TYPE: &str = "quarry";
/// The block entity type's registry id, which the item's
/// `minecraft:block_entity_data` payload is tagged with: vanilla's
/// `TypedEntityData.loadInto` applies only data whose `id` names the block
/// entity the item is placed as.
const QUARRY_TYPE_ID: &str = "quarryplus:quarry";
/// The vanilla component that carries a block entity's saved data on its item
/// (`BlockItem.updateCustomBlockEntityTag` applies it on placement).
const BLOCK_ENTITY_DATA: &str = "minecraft:block_entity_data";
/// The quarry item, resolved in `register` because `block_drops` runs with a
/// read-only level host that has no item registry.
static QUARRY_ITEM: OnceLock<ItemKey> = OnceLock::new();
/// The normal marker block: linked markers bound a quarry's dig area.
const MARKER: &str = "quarryplus:marker";
/// The frame block the quarry builds around a marker-adopted dig area.
const FRAME: &str = "quarryplus:frame";
/// The creative generator block: upstream's storage push skips it (with the
/// frame) as a target (`MachineStorage.cantBeStorage`); this port does not
/// declare it, but the skip stays faithful if content carries it.
const GENERATOR: &str = "quarryplus:creative_generator";
/// The unbreakable block the bedrock module may remove.
const BEDROCK: &str = "minecraft:bedrock";
/// The pickaxe drops are rolled with (upstream uses a netherite pickaxe).
const TOOL: &str = "minecraft:netherite_pickaxe";
/// The internal inventory's slot count (shown by the quarry's own menu).
const INVENTORY_SLOTS: usize = 9;
/// The quarry's own menu, a content menu type declared in
/// `data/quarryplus/horizon/menu/quarry_menu.json` (nine slots) and laid out
/// by the mod's screen - upstream's `GeneralScreenHandler` over its module
/// container, not a vanilla stand-in.
const MENU: &str = "quarryplus:quarry_menu";
/// Fallback when the item registry does not answer (vanilla stacks to 64).
const FALLBACK_MAX_STACK: u32 = 64;
/// The pump's tank: 16 buckets of one fluid (upstream storage is unbounded and
/// pushes to neighbours; this port keeps a bounded tank - recorded deviation).
const TANK_CAPACITY: i32 = 16_000;

/// One integer of the saved compound, by its Java key. `Compound` is a map keyed by Java's
/// lossless UTF-16 strings (`JavaString`), which the SDK does not export by name, so the lookup
/// spells the key the way Java does and compares the stored units.
fn int(nbt: &Compound, name: &str) -> Option<i32> {
    let units: Vec<u16> = name.encode_utf16().collect();
    match nbt.iter().find(|(key, _)| key.0 == units) {
        Some((_, Tag::Int(value))) => Some(*value),
        _ => None,
    }
}

fn put(nbt: &mut Compound, name: &str, value: i32) {
    nbt.insert(name.into(), Tag::Int(value));
}

/// The saved shaft bounds, or `None` when the compound has none (a fresh block).
fn read_area(nbt: &Compound) -> Option<Area> {
    let min = [int(nbt, "minX")?, int(nbt, "minY")?, int(nbt, "minZ")?];
    let max = [int(nbt, "maxX")?, int(nbt, "maxY")?, int(nbt, "maxZ")?];
    Area::new(min, max).ok()
}

fn write_area(nbt: &mut Compound, area: &Area) {
    put(nbt, "minX", area.min[0]);
    put(nbt, "minY", area.min[1]);
    put(nbt, "minZ", area.min[2]);
    put(nbt, "maxX", area.max[0]);
    put(nbt, "maxY", area.max[1]);
    put(nbt, "maxZ", area.max[2]);
}

/// The saved mining state. The FE amount is the engine's `energy` int, the same field the
/// block's energy domain keeps its charge in.
fn read_mining(nbt: &Compound) -> Mining {
    let efficiency = int(nbt, "enchEff").unwrap_or(0);
    Mining {
        energy: runtime::restored_energy(int(nbt, "energy").unwrap_or(0), efficiency),
        progress: int(nbt, "progress").unwrap_or(0).clamp(0, MINE_TICKS - 1),
        cursor: int(nbt, "cursor").unwrap_or(0).max(0) as usize,
        mined: int(nbt, "mined").unwrap_or(0).max(0) as u32,
        skipped: int(nbt, "skipped").unwrap_or(0).max(0) as u32,
        pumped: int(nbt, "pumped").unwrap_or(0).max(0) as u32,
        finished: int(nbt, "finished").unwrap_or(0) != 0,
        started: int(nbt, "started").unwrap_or(0) != 0,
    }
}

fn write_mining(nbt: &mut Compound, mining: &Mining) {
    put(nbt, "energy", mining.energy);
    put(nbt, "progress", mining.progress);
    put(nbt, "cursor", mining.cursor as i32);
    put(nbt, "mined", mining.mined as i32);
    put(nbt, "skipped", mining.skipped as i32);
    put(nbt, "pumped", mining.pumped as i32);
    put(nbt, "finished", i32::from(mining.finished));
    put(nbt, "started", i32::from(mining.started));
}

/// Whether the pump module is installed (`/quarryplus pump`; upstream keeps a
/// module item in a module inventory - recorded deviation).
fn pump_enabled(nbt: &Compound) -> bool {
    int(nbt, "pump").unwrap_or(0) != 0
}

/// Whether the bedrock module is installed (`/quarryplus bedrock`; upstream
/// keeps the module item in its module inventory - recorded deviation).
fn bedrock_enabled(nbt: &Compound) -> bool {
    int(nbt, "bedrock").unwrap_or(0) != 0
}

/// The repeat-tick module's stack size (`/quarryplus repeat`; upstream keeps
/// the module item in its module inventory - recorded deviation). 0 is no
/// module, the plain one action per tick.
fn repeat_stack(nbt: &Compound) -> i32 {
    int(nbt, "repeat")
        .unwrap_or(0)
        .clamp(0, runtime::MAX_REPEAT_STACK)
}

/// Whether the experience module is installed (`/quarryplus exp`; upstream
/// keeps the module item in its module inventory - recorded deviation).
fn exp_enabled(nbt: &Compound) -> bool {
    int(nbt, "exp").unwrap_or(0) != 0
}

/// Whether chest minecarts are swept (`/quarryplus minecart`; upstream's
/// `removeMinecartWithChest` config defaults to true, so an absent key is on).
fn minecart_enabled(nbt: &Compound) -> bool {
    int(nbt, "minecart").unwrap_or(1) != 0
}

/// The points the experience module holds: upstream's
/// `HOLDING_EXP_COMPONENT` on the module item, here an int in the saved
/// compound (the pump tank's pattern).
fn stored_exp(nbt: &Compound) -> i32 {
    int(nbt, "expPoints").unwrap_or(0).max(0)
}

/// Write the held points, dropping the key at zero (an emptied component).
fn write_exp(nbt: &mut Compound, points: i32) {
    if points == 0 {
        nbt.remove(&"expPoints".into());
        return;
    }
    put(nbt, "expPoints", points);
}

/// The filter module's saved item list (`/quarryplus filter`). Upstream keeps
/// it on the module item's component and installs the item through its module
/// inventory - recorded deviation.
fn read_filter(nbt: &Compound) -> Filter {
    let key = |name: &str| -> Vec<u16> { name.encode_utf16().collect() };
    let Some(Tag::List(list)) = nbt
        .iter()
        .find(|(stored, _)| stored.0 == key("filter"))
        .map(|(_, tag)| tag)
    else {
        return Filter::default();
    };
    Filter::new(list.iter().filter_map(|tag| match tag {
        Tag::String(id) => Some(id.to_string_lossy()),
        _ => None,
    }))
}

/// Write the filter list back, dropping the key when the list is empty (as an
/// emptied upstream component is removed).
fn write_filter(nbt: &mut Compound, filter: &Filter) {
    if filter.is_empty() {
        nbt.remove(&"filter".into());
        return;
    }
    nbt.insert(
        "filter".into(),
        Tag::List(
            filter
                .ids()
                .iter()
                .map(|id| Tag::String(id.as_str().into()))
                .collect(),
        ),
    );
}

/// The pump tank's saved contents, from the engine's `fluids` list (the first
/// tank this block declares).
fn read_tank(nbt: &Compound) -> Tank {
    let key = |name: &str| -> Vec<u16> { name.encode_utf16().collect() };
    let Some(Tag::List(list)) = nbt
        .iter()
        .find(|(stored, _)| stored.0 == key("fluids"))
        .map(|(_, tag)| tag)
    else {
        return Tank::default();
    };
    let Some(Tag::Compound(map)) = list.first() else {
        return Tank::default();
    };
    let field = |name: &str| {
        map.iter()
            .find(|(stored, _)| stored.0 == key(name))
            .map(|(_, tag)| tag)
    };
    let fluid = match field("Fluid") {
        Some(Tag::String(id)) if id.to_string_lossy() != "minecraft:empty" => {
            Some(id.to_string_lossy())
        }
        _ => None,
    };
    let amount = match field("Amount") {
        Some(Tag::Int(amount)) => (*amount).clamp(0, TANK_CAPACITY),
        _ => 0,
    };
    Tank { fluid, amount }
}

/// Write the pump tank back as the engine's `fluids` list (one tank).
fn write_tank(nbt: &mut Compound, tank: &Tank) {
    let mut map = Compound::new();
    map.insert(
        "Fluid".into(),
        Tag::String(tank.fluid.as_deref().unwrap_or("minecraft:empty").into()),
    );
    map.insert("Amount".into(), Tag::Int(tank.amount));
    nbt.insert("fluids".into(), Tag::List(vec![Tag::Compound(map)]));
}

/// Add the source fluid at `pos` (one bucket) to the pump tank before the cell is
/// drained: upstream's `storage.addFluid(f.getType(), ONE_BUCKET)` for a source.
fn add_fluid(host: &dyn mod_api::Host, level: LevelRef, pos: runtime::Pos, tank: &mut Tank) {
    if let Some(state) = level.fluid_state(host, pos)
        && state.is_source()
    {
        let id = state.fluid.id(host);
        fill_tank(tank, &id, 1000, TANK_CAPACITY);
    }
}

/// Upstream `removeFluidAt`: what the pump does to one fluid-bearing cell. A
/// liquid source stores one bucket of its own fluid and takes `replacement`; a
/// `BucketPickup` (a waterlogged block) is picked up with a bucket - the block
/// stays, un-waterlogged - and `replacement` is never written; any other cell
/// takes `replacement`. The tank gains what the cell gave.
fn remove_fluid_at(
    host: &mut dyn ServerHost,
    level: LevelRef,
    pos: runtime::Pos,
    replacement: BlockState,
    tank: &mut Tank,
) {
    let state_text = level
        .block_state(&*host, pos)
        .and_then(|state| host.block_state_string(state))
        .unwrap_or_default();
    let source = level
        .fluid_state(&*host, pos)
        .is_some_and(|fluid| fluid.is_source());
    match runtime::fluid_removal(&state_text, source) {
        runtime::FluidRemoval::Bucket => {
            // The pin's own `BucketPickup.pickupBlock` route; no player, so a
            // barrier refuses as it does for upstream's non-creative fake one.
            let picked = host
                .transaction(|h, tx| Ok::<_, ()>(level.pickup_fluid(h, pos, None, tx)))
                .ok()
                .flatten();
            if let Some(stack) = picked
                && let Some(key) = stack.key()
            {
                let id = key.id(&*host);
                let amount = i32::try_from(stack.amount).unwrap_or(i32::MAX);
                let _ = fill_tank(tank, &id, amount, TANK_CAPACITY);
            }
        }
        runtime::FluidRemoval::Liquid => {
            add_fluid(&*host, level, pos, tank);
            let _ = level.set_block(&mut *host, pos, replacement, BlockUpdateFlags::CLIENTS);
        }
        runtime::FluidRemoval::Other => {
            let _ = level.set_block(&mut *host, pos, replacement, BlockUpdateFlags::CLIENTS);
        }
    }
}

/// The three vanilla blocks a quarry treats as nothing to mine (the engine's `isAir`,
/// which the SDK does not publish).
fn is_air(id: &str) -> bool {
    matches!(
        id,
        "minecraft:air" | "minecraft:cave_air" | "minecraft:void_air"
    )
}

/// The energy domain: 10,000 FE, every face accepts a fill, none gives (upstream's quarry
/// only consumes FE). The amount lives in the entity's `energy` int.
fn buffer() -> ModEnergyBuffer {
    ModEnergyBuffer {
        capacity: MAX_ENERGY,
        max_insert: MAX_ENERGY,
        max_extract: 0,
        insert_faces: [true; 6],
        extract_faces: [false; 6],
    }
}

/// The item domain: nine slots, shown as the quarry's own menu and reachable
/// from every face. Upstream's storage is one side-agnostic `IItemHandler`
/// (`MachineStorageHandler`: `insertItem` ignores the slot, `extractItem`
/// takes any index) that the quarry pushes to all six neighbours
/// (`MachineStorage.passItems` walks every direction), so every face reaches
/// every slot and a hopper may both fill and drain each one.
fn container() -> ModContainer {
    let all: Vec<usize> = (0..INVENTORY_SLOTS).collect();
    ModContainer {
        slots: INVENTORY_SLOTS,
        faces: std::array::from_fn(|_| all.clone()),
        inputs: all.clone(),
        outputs: all,
        menu: Some(MENU.to_owned()),
    }
}

/// The quarry menu's screen layout (upstream's `ModuleScreen`): the nine
/// machine slots on the module grid, the player inventory at upstream's
/// (8, 84) in a 176 x 166 panel.
fn screen_layout() -> Screen {
    Screen {
        width: runtime::SCREEN_WIDTH,
        height: runtime::SCREEN_HEIGHT,
        slots: (0..INVENTORY_SLOTS).map(runtime::screen_slot).collect(),
        inventory_x: runtime::SCREEN_INVENTORY_X,
        inventory_y: runtime::SCREEN_INVENTORY_Y,
        ..Screen::default()
    }
}

/// The enchantment levels stored on a quarry (0.2.8: NBT ints written by
/// `/quarryplus enchant`; upstream carries them as a component on the block
/// entity — recorded deviation, same debit-time read dynamics).
fn ench_of(nbt: &Compound) -> Enchantments {
    Enchantments {
        efficiency: int(nbt, "enchEff").unwrap_or(0),
        unbreaking: int(nbt, "enchUnb").unwrap_or(0),
        fortune: int(nbt, "enchFort").unwrap_or(0),
        silk_touch: int(nbt, "enchSilk").unwrap_or(0) > 0,
    }
}

/// The netherite pickaxe drops are rolled with, carrying the quarry's
/// enchantment levels as its `minecraft:enchantments` component (upstream
/// also marks it with its custom pickaxe enchantment; the engine's vanilla
/// loot reads the standard component here — recorded deviation).
fn enchanted_tool(host: &dyn mod_api::Host, ench: &Enchantments) -> Option<ItemStack> {
    let mut stack = ItemStack::of(item_key(host, TOOL)?);
    let mut map = Compound::new();
    let mut any = false;
    for (id, level) in [
        ("minecraft:efficiency", ench.efficiency),
        ("minecraft:unbreaking", ench.unbreaking),
        ("minecraft:fortune", ench.fortune),
    ] {
        if level > 0 {
            map.insert(id.into(), Tag::Int(level.min(255)));
            any = true;
        }
    }
    if ench.silk_touch {
        map.insert("minecraft:silk_touch".into(), Tag::Int(1));
        any = true;
    }
    if any {
        let mut patch = Compound::new();
        patch.insert("minecraft:enchantments".into(), Tag::Compound(map));
        stack.set_components(patch).ok()?;
    }
    Some(stack)
}

/// `/quarryplus info`'s one-line summary of a quarry. The pump and filter
/// parts are appended only when they are installed, so every earlier
/// assertion's line is unchanged.
fn info_line(
    area: &Area,
    mining: &Mining,
    capacity: i32,
    inventory: &str,
    pump: Option<&Tank>,
    filter: usize,
    exp: Option<i32>,
) -> String {
    let state = if mining.finished { "done" } else { "working" };
    let mut line = format!(
        "Quarry: {}/{} FE, mined {} of {}, {state}, inventory {inventory}",
        mining.energy,
        capacity,
        mining.mined,
        area.len()
    );
    if let Some(tank) = pump {
        let held = match (&tank.fluid, tank.amount) {
            (Some(fluid), amount) => format!("{amount} mB {fluid}"),
            (None, _) => "empty".to_owned(),
        };
        line.push_str(&format!(", pump {} cells, tank {held}", mining.pumped));
    }
    if filter > 0 {
        line.push_str(&format!(", filter {filter}"));
    }
    if let Some(points) = exp {
        line.push_str(&format!(", exp {points}"));
    }
    line
}

/// The inventory as `item xN` pairs, in slot order; `empty` when it holds nothing.
fn inventory_summary(items: &[Option<ItemStack>], host: &dyn mod_api::Host) -> String {
    let stacks: Vec<String> = items
        .iter()
        .flatten()
        .filter(|stack| stack.count() > 0)
        .map(|stack| format!("{} x{}", stack.item().id(host), stack.count()))
        .collect();
    if stacks.is_empty() {
        "empty".to_owned()
    } else {
        stacks.join(", ")
    }
}

/// The server's `spawn-protection`, read beside the world directory. A file the server
/// does not carry falls back to vanilla's 16, the value it uses then.
fn spawn_protection_radius(host: &dyn ServerHost) -> i32 {
    let Some(root) = host
        .world_dir()
        .and_then(|dir| dir.parent().map(std::path::Path::to_path_buf))
    else {
        return runtime::VANILLA_SPAWN_PROTECTION;
    };
    match std::fs::read_to_string(root.join("server.properties")) {
        Ok(text) => spawn_protection_from(&text),
        Err(_) => runtime::VANILLA_SPAWN_PROTECTION,
    }
}

/// Whether `pos` is inside the level's border; no border answer means no refusal.
fn inside_border(border: Option<[f64; 4]>, pos: runtime::Pos) -> bool {
    border.is_none_or(|[min_x, min_z, max_x, max_z]| {
        let x = f64::from(pos[0]);
        let z = f64::from(pos[2]);
        x >= min_x && x <= max_x && z >= min_z && z <= max_z
    })
}

/// The protection facts for this level. A quarry has no owner, so it never claims an
/// operator's exemption; on an integrated server spawn protection does not apply.
fn mining_rights(host: &dyn ServerHost, level: LevelRef) -> Rights {
    let dedicated = host.dist() == Dist::DedicatedServer;
    Rights {
        op: false,
        may_build: true,
        inside_border: true,
        dedicated,
        spawn_protection: if dedicated {
            spawn_protection_radius(host)
        } else {
            0
        },
        spawn: level.respawn_data(host).map(|data| data.pos),
        in_overworld: level
            .dimension()
            .id(host)
            .is_some_and(|id| id == "minecraft:overworld"),
    }
}

/// Whether this command source may read the quarry at `pos`: an operator, or a player
/// in the same level within [`INSPECT_RANGE`] of the block.
fn may_read(
    host: &dyn ServerHost,
    source: &CommandSource,
    level: LevelRef,
    pos: runtime::Pos,
) -> bool {
    let op = source.permission().level() >= LEVEL_ADMINS;
    match source {
        CommandSource::Player { player, .. } => {
            let same_level = player.level(host) == Some(level);
            let distance = player
                .entity()
                .position(host)
                .map(|position| {
                    let at = [
                        f64::from(pos[0]) + 0.5,
                        f64::from(pos[1]) + 0.5,
                        f64::from(pos[2]) + 0.5,
                    ];
                    (0..3)
                        .map(|axis| (position[axis] - at[axis]).powi(2))
                        .sum::<f64>()
                        .sqrt()
                })
                .unwrap_or(f64::MAX);
            may_inspect(op, same_level, distance)
        }
        // The console, a command block and a function carry a permission of their own;
        // none has a body to be near the machine.
        _ => op,
    }
}

/// The block entity's nine slots, read one by one (the SDK publishes no whole-inventory
/// read for a saved handle).
fn slots_of(host: &dyn mod_api::Host, entity: BlockEntityRef) -> Vec<Option<ItemStack>> {
    (0..INVENTORY_SLOTS as u32)
        .map(|slot| entity.item_slot(host, slot).ok().flatten())
        .collect()
}

/// An item id as the registry key the game answers for it.
fn item_key(host: &dyn mod_api::Host, id: &str) -> Option<ItemKey> {
    host.item_key(&Identifier::parse(id).ok()?)
}

/// The authoritative level the server ticks now: the one a block entity's tick belongs to (a
/// parked level's block entities are not ticked, and a client of a server ticks no level).
fn in_place_level(host: &mut dyn ServerHost) -> Option<LevelRef> {
    host.levels()
        .list_levels()
        .into_iter()
        .find(|level| level.in_place(host))
}

/// The block id at `pos`, or `None` when the level cannot answer.
fn block_id(host: &dyn mod_api::Host, level: LevelRef, pos: runtime::Pos) -> Option<String> {
    level.block(host, pos).map(|block| block.id(host))
}

/// The nearest marker along `axis` from `from`, either direction, within
/// [`MARKER_RANGE`]: upstream's `NormalMarkerEntity.getMarker` search,
/// without the connected-status filter (markers here carry no entity state).
fn scan_marker(
    host: &dyn mod_api::Host,
    level: LevelRef,
    from: runtime::Pos,
    axis: usize,
) -> Option<runtime::Pos> {
    for distance in 1..=MARKER_RANGE {
        for sign in [1, -1] {
            let mut pos = from;
            pos[axis] += sign * distance;
            if block_id(host, level, pos).as_deref() == Some(MARKER) {
                return Some(pos);
            }
        }
    }
    None
}

/// The facing the state at `pos` serializes to (`[facing=north,…]`), read
/// through the block-state string the SDK publishes.
fn facing_of(host: &dyn mod_api::Host, level: LevelRef, pos: runtime::Pos) -> Option<Facing> {
    let state = level.block_state(host, pos)?;
    let text = host.block_state_string(state)?;
    Facing::from_name(runtime::state_property(&text, "facing")?)
}

/// First-tick marker adoption, upstream's placement-time rule moved to the
/// first tick (the port never reads placed facing at placement time, and a
/// tick has the mutable inventory the refund needs): a linked marker set
/// touching this quarry's facing cells bounds its dig area, the linked
/// marker blocks are consumed, and one marker item per consumed marker is
/// refunded into the nine slots. `None` leaves the default area in place.
fn try_adopt_markers(
    host: &mut dyn ServerHost,
    level: LevelRef,
    quarry: runtime::Pos,
    items: &mut [Option<ItemStack>],
) -> Option<Area> {
    let facing = facing_of(&*host, level, quarry)?;
    let offsets = facing.adoption_offsets()?;
    let mut master = None;
    for offset in offsets {
        let cell = [
            quarry[0] + offset[0],
            quarry[1] + offset[1],
            quarry[2] + offset[2],
        ];
        if block_id(&*host, level, cell).as_deref() == Some(MARKER) {
            master = Some(cell);
            break;
        }
    }
    let master = master?;
    let x_marker = scan_marker(&*host, level, master, 0)?;
    let z_marker = scan_marker(&*host, level, master, 2)?;
    let corner =
        scan_marker(&*host, level, x_marker, 2).or_else(|| scan_marker(&*host, level, z_marker, 0));
    let mut link = vec![master, x_marker, z_marker];
    if let Some(corner) = corner {
        link.push(corner);
    }
    if !adoptable_link(quarry, facing, &link) {
        return None;
    }
    let area = marker_bounds(&link)?;
    let mut consumed = 0u32;
    for marker in &link {
        if level
            .destroy_block(&mut *host, *marker, false, None, false)
            .is_ok()
        {
            consumed += 1;
        }
    }
    if consumed > 0
        && let Some(key) = item_key(&*host, MARKER)
    {
        let mut stack = ItemStack::of(key);
        let _ = stack.set_count(consumed);
        let _ = store_drop(&*host, items, stack);
    }
    Some(area)
}

/// The frame bounds a marker/placement adoption computed, saved beside the
/// dig area (the dig can extend below the frame to the floor, so the frame
/// cannot be re-derived from it afterwards).
fn store_frame_bounds(nbt: &mut Compound, frame: &Area) {
    put(nbt, "frameMinX", frame.min[0]);
    put(nbt, "frameMinY", frame.min[1]);
    put(nbt, "frameMinZ", frame.min[2]);
    put(nbt, "frameMaxX", frame.max[0]);
    put(nbt, "frameMaxY", frame.max[1]);
    put(nbt, "frameMaxZ", frame.max[2]);
}

fn read_frame_bounds(nbt: &Compound) -> Option<Area> {
    Area::new(
        [
            int(nbt, "frameMinX")?,
            int(nbt, "frameMinY")?,
            int(nbt, "frameMinZ")?,
        ],
        [
            int(nbt, "frameMaxX")?,
            int(nbt, "frameMaxY")?,
            int(nbt, "frameMaxZ")?,
        ],
    )
    .ok()
}

/// The quarry block entity at `pos`, if the block there is ours.
fn quarry_at(
    host: &dyn mod_api::Host,
    level: LevelRef,
    pos: runtime::Pos,
) -> Option<BlockEntityRef> {
    let block = level.block(host, pos)?;
    (block.id(host) == QUARRY).then(|| host.block_entity(level, pos))?
}

/// What one target asks of the runtime: `None` when the level cannot answer (the quarry
/// waits), `Some(cost)` otherwise, where `cost` is `None` for air, a fluid, a waterlogged
/// block or an unbreakable one.
fn target_cost(
    host: &dyn mod_api::Host,
    level: LevelRef,
    pos: runtime::Pos,
    ench: &Enchantments,
) -> Option<Option<i32>> {
    let block = level.block(host, pos)?;
    if is_air(&block.id(host)) {
        return Some(None);
    }
    if level
        .fluid_state(host, pos)
        .is_some_and(|fluid| !fluid.is_empty())
    {
        return Some(None);
    }
    let hardness = level
        .block_state(host, pos)
        .and_then(|state| host.block_states().destroy_speed(state));
    Some(hardness.and_then(|h| break_cost_enchanted(h, ench)))
}

/// Write the quarry's own `working` block property: upstream keeps
/// `QpBlockProperty.WORKING` equal to `QuarryState.isWorking` with
/// `Level.setBlock(..., UPDATE_ALL)`. `ServerHost::set_block_property` is the
/// pin's documented property write ("as a furnace's tick sets its `lit` … The
/// block entity stays"): it changes only `working` on the live state (so
/// `facing` is kept), writes with `UPDATE_ALL`, and answers false when the
/// property already has the value. True when the block state changed.
fn sync_working(host: &mut dyn ServerHost, pos: runtime::Pos, machine: &Mining) -> bool {
    let value = if runtime::working_state(machine) {
        "true"
    } else {
        "false"
    };
    host.set_block_property(pos, "working", value)
}

/// The game direction a runtime facing names.
fn direction_of(face: Facing) -> Direction {
    match face {
        Facing::North => Direction::North,
        Facing::South => Direction::South,
        Facing::East => Direction::East,
        Facing::West => Direction::West,
        Facing::Up => Direction::Up,
        Facing::Down => Direction::Down,
    }
}

/// Upstream `MachineStorage.passItems`, run by the push ticker after the machine
/// ticker every tick whatever the machine's state: walk the six neighbours in
/// upstream's order (S, W, N, E, DOWN, UP), skip air, the frame and the creative
/// generator, and offer each stored slot to the neighbour's item handler,
/// spending at most [`runtime::MAX_TRANSFER`] successful transfers. The port's
/// storage is its nine slots, not upstream's unbounded keyed map, so one slot is
/// one entry (recorded deviation). True when anything moved.
fn push_items(host: &mut dyn ServerHost, event: &mut BlockEntityTickEvent<'_>) -> bool {
    if event.entity.items.iter().all(Option::is_none) {
        return false;
    }
    let pos = event.pos;
    let Some(level) = in_place_level(host) else {
        return false;
    };
    let mut transfers = runtime::Transfers::new();
    'faces: for face in runtime::PUSH_FACES {
        let offset = face.offset();
        let target = [pos[0] + offset[0], pos[1] + offset[1], pos[2] + offset[2]];
        let neighbour = block_id(&*host, level, target);
        if runtime::push_skips(neighbour.as_deref(), FRAME, GENERATOR)
            || neighbour.as_deref().is_some_and(is_air)
        {
            continue;
        }
        // The neighbour is reached through the face toward the quarry, as a
        // hopper above a chest reaches its UP side.
        let side = direction_of(face).opposite();
        let Some(storage) = level.capability(&mut *host, &STORAGE, target, Some(side)) else {
            continue;
        };
        for slot in event.entity.items.iter_mut() {
            let Some(stack) = slot.clone() else {
                continue;
            };
            let resource = ItemResource::of(&stack);
            let amount = stack.count();
            let moved = host
                .transaction(|h, tx| {
                    Ok::<u64, ()>(storage.insert(h, tx, &resource, u64::from(amount)))
                })
                .unwrap_or(0) as u32;
            if moved == 0 {
                continue;
            }
            let keep = amount - moved;
            if keep == 0 {
                *slot = None;
            } else if let Some(stack) = slot.as_mut() {
                let _ = stack.set_count(keep);
            }
            transfers.record();
            if !transfers.open() {
                break 'faces;
            }
        }
    }
    transfers.done() > 0
}

/// Upstream `MachineStorage.passFluids`, run by the fluid push ticker after the
/// item push every tick: walk the six neighbours in upstream's order (S, W, N,
/// E, DOWN, UP), skip air, the frame and the creative generator, and offer the
/// tank's fluid to the neighbour's fluid handler, spending at most
/// [`runtime::MAX_TRANSFER`] successful transfers. The port's tank is one
/// bounded tank, not upstream's unbounded keyed fluid map, so it is one entry
/// (recorded deviation); an unresolved stored fluid id is not pushed. True when
/// anything moved.
fn push_fluids(host: &mut dyn ServerHost, event: &mut BlockEntityTickEvent<'_>) -> bool {
    let mut tank = read_tank(&event.entity.nbt);
    let Some(id) = tank.fluid.clone() else {
        return false;
    };
    if tank.amount <= 0 {
        return false;
    }
    let Some(key) = host.fluid_key(&id) else {
        return false;
    };
    let pos = event.pos;
    let Some(level) = in_place_level(host) else {
        return false;
    };
    let resource = FluidResource::of(&FluidStack::new(key, 1));
    let mut transfers = runtime::Transfers::new();
    for face in runtime::PUSH_FACES {
        let offset = face.offset();
        let target = [pos[0] + offset[0], pos[1] + offset[1], pos[2] + offset[2]];
        let neighbour = block_id(&*host, level, target);
        if runtime::push_skips(neighbour.as_deref(), FRAME, GENERATOR)
            || neighbour.as_deref().is_some_and(is_air)
        {
            continue;
        }
        let side = direction_of(face).opposite();
        let Some(storage) = level.capability(&mut *host, &FLUIDS, target, Some(side)) else {
            continue;
        };
        let offered = u32::try_from(tank.amount).unwrap_or(0);
        let moved = host
            .transaction(|h, tx| Ok::<u32, ()>(storage.insert_any(h, tx, &resource, offered)))
            .unwrap_or(0);
        if moved == 0 {
            continue;
        }
        drain_tank(&mut tank, i32::try_from(moved).unwrap_or(i32::MAX));
        transfers.record();
        if !transfers.open() || tank.amount == 0 {
            break;
        }
    }
    let changed = transfers.done() > 0;
    if changed {
        write_tank(&mut event.entity.nbt, &tank);
    }
    changed
}

/// One server tick of a quarry: the machine tick, then upstream's storage
/// push tickers (items, then fluids).
fn quarry_tick(host: &mut dyn ServerHost, event: &mut BlockEntityTickEvent<'_>) {
    quarry_machine_tick(host, event);
    // Upstream registers `MachineStorage.pushItemTicker` and
    // `MachineStorage.pushFluidTicker` after `QuarryEntity::serverTick`; their
    // writes belong to this tick too, so a reply of Unchanged from the machine
    // tick is overridden when either moved.
    let items = push_items(host, event);
    let fluids = push_fluids(host, event);
    if items || fluids {
        *event.reply = BlockEntityTickReply::Changed;
    }
}

/// The machine half of a quarry tick: inspect the next unvisited target, skip air/fluids
/// and unbreakable blocks, advance the four-tick break budget, and destroy a block once
/// with collected drops.
fn quarry_machine_tick(host: &mut dyn ServerHost, event: &mut BlockEntityTickEvent<'_>) {
    let pos = event.pos;
    let Some(level) = in_place_level(host) else {
        return;
    };
    let mut changed = false;
    if event.entity.items.len() < INVENTORY_SLOTS {
        event.entity.items.resize(INVENTORY_SLOTS, None);
        changed = true;
    }
    let area = match read_area(&event.entity.nbt) {
        Some(area) => area,
        None => {
            // Fresh block entity: adopt a linked marker set touching this
            // quarry's facing cells (consuming the markers and refunding
            // them into the slots), upstream's placement-time rule at first
            // tick. The one-shot `adopted` flag is written either way, so
            // markers placed later never adopt — upstream adopts only at
            // placement; `/quarryplus link` remains the fallback route.
            let adopted = if int(&event.entity.nbt, "adopted").unwrap_or(0) == 0 {
                try_adopt_markers(host, level, pos, &mut event.entity.items)
            } else {
                None
            };
            let (area, frame_owed, frame) = match adopted {
                Some(area) => {
                    let frame = frame_bounds_of(&area);
                    (area, true, frame)
                }
                None => {
                    // Upstream's placement-derived static area (11x11x5
                    // frame, 9x9 interior dug to the DigMinY floor) owes a
                    // frame like an adopted one; command-set areas clear it
                    // below and stay frame-free. The floor is the level's
                    // lowest buildable Y + 1, read live from its dimension
                    // type; without that read the legacy centred default
                    // stands and owes no frame.
                    let placed = facing_of(&*host, level, pos).and_then(|facing| {
                        level
                            .dimension_type(&*host)
                            .and_then(|dim| placement_bounds(pos, facing, dim.min_y + 1))
                    });
                    match placed {
                        Some((dig, frame)) => (dig, true, frame),
                        None => {
                            let area = Area::default_at(pos, DEFAULT_RADIUS, DEFAULT_DEPTH);
                            let frame = frame_bounds_of(&area);
                            (area, false, frame)
                        }
                    }
                }
            };
            write_area(&mut event.entity.nbt, &area);
            put(&mut event.entity.nbt, "adopted", 1);
            if frame_owed {
                put(&mut event.entity.nbt, "frame_pending", 1);
                store_frame_bounds(&mut event.entity.nbt, &frame);
            }
            changed = true;
            area
        }
    };
    let before = read_mining(&event.entity.nbt);
    let mut machine = before;
    // Upstream's state machine leaves WAITING only above 0.5 % of the
    // capacity (`QuarryEntity.waiting`) and then keeps its active state - and
    // its working flag - while it waits for FE. `started` is saved with the
    // machine.
    let ench = ench_of(&event.entity.nbt);
    mark_started(&mut machine, capacity_for(ench.efficiency));
    // Frame construction (upstream MAKE_FRAME, before any digging): owed
    // only for marker-adopted areas. All-or-nothing behind the FE gate -
    // upstream places one cell per tick at 15 FE, breaking non-air cells
    // first; this port places every pending cell in one tick and starts
    // digging the next (recorded deviation; total FE identical).
    if int(&event.entity.nbt, "frame_pending").unwrap_or(0) != 0
        && int(&event.entity.nbt, "framed").unwrap_or(0) == 0
    {
        let frame = read_frame_bounds(&event.entity.nbt).unwrap_or_else(|| frame_bounds_of(&area));
        let cells = frame_cells(&frame);
        let existing: Vec<runtime::Pos> = cells
            .iter()
            .copied()
            .filter(|cell| block_id(&*host, level, *cell).as_deref() == Some(FRAME))
            .collect();
        let pending = frame_place_list(&cells, pos, &existing);
        if let Some(cost) = frame_charge(machine.energy, &pending) {
            let _ = cost;
            let mut placed = 0u32;
            if let Some(state) = host.block_state_id(FRAME) {
                for cell in &pending {
                    if level
                        .set_block(&mut *host, *cell, state, BlockUpdateFlags::CLIENTS)
                        .is_ok_and(|ok| ok)
                    {
                        placed += 1;
                    }
                }
            }
            machine.energy -= runtime::FRAME_COST_PER_BLOCK * placed as i32;
            if placed as usize == pending.len() {
                put(&mut event.entity.nbt, "framed", 1);
                put(&mut event.entity.nbt, "frame_pending", 0);
            }
            if machine != before {
                write_mining(&mut event.entity.nbt, &machine);
                changed = true;
            }
        }
        // The block state follows the machine even when the frame cannot be
        // paid: a waiting quarry is upstream's WAITING (not working), a
        // started one is working until the area finishes.
        if sync_working(host, pos, &machine) {
            changed = true;
        }
        if !changed {
            *event.reply = BlockEntityTickReply::Unchanged;
        }
        return;
    }
    if area.is_empty() || machine.cursor > area.len() {
        machine.cursor = area.len();
        machine.finished = true;
    }
    let border = level.world_border(&*host);
    let rights = mining_rights(host, level);
    let pump_on = pump_enabled(&event.entity.nbt);
    let bedrock_on = bedrock_enabled(&event.entity.nbt);
    // The chest-minecart sweep (upstream `shouldRemoveMinecarts`, the
    // `removeMinecartWithChest` config, default on).
    let minecart_on = minecart_enabled(&event.entity.nbt);
    // The filter module (upstream `ItemConverter.ToEmptyConverter`): drops whose
    // item id is listed are voided after the break, never the break itself.
    let filter = read_filter(&event.entity.nbt);
    // The repeat-tick module: the number of state-machine actions this tick may
    // run (upstream's serverTick loop). Spent only on productive actions, so a
    // tick without the module is unchanged, and never past the area's end.
    let mut repeats = Repeats::new(repeat_stack(&event.entity.nbt));
    // The experience module (upstream `shouldCollectExp`): at x/z multiples of
    // 3 the orbs in five blocks are stored in the block entity and killed. The
    // break path spawns a broken block's experience as orbs, so block XP
    // arrives here too. Upstream holds the points on the module item's
    // component; this port keeps them in the saved compound - recorded
    // deviation.
    let exp_on = exp_enabled(&event.entity.nbt);
    let exp_before = stored_exp(&event.entity.nbt);
    let mut exp_points = exp_before;
    // The level's height bounds the pump chain (`getMaxBuildHeight`) and the
    // bedrock module's bottom window (`getMinBuildHeight`).
    let dimension = level.dimension_type(&*host);
    let max_y = dimension
        .as_ref()
        .map(|dim| dim.min_y.saturating_add(dim.height))
        .unwrap_or(area.max[1] + 1);
    let min_y = dimension
        .as_ref()
        .map(|dim| dim.min_y)
        .unwrap_or(area.min[1]);
    let dimension_id = dimension.as_ref().map(|dim| dim.id.as_str()).unwrap_or("");
    let mut examined = Examined::new();
    loop {
        if machine.finished {
            break;
        }
        let Some(target) = area.target(machine.cursor) else {
            machine.finished = true;
            break;
        };
        // The per-tick budget: a large area full of skipped targets resumes next tick
        // instead of walking all of it on the server thread.
        if !examined.try_one() {
            break;
        }
        // Wait for a chunk that is not loaded rather than skipping a block the quarry will
        // be able to mine when the chunk comes back.
        if !level.is_loaded(&*host, target) {
            break;
        }
        // The write below is actor-free (`Level.destroyBlock` never asks who is acting),
        // so the gate a player's own break would pass is applied per target: the world
        // border and a dedicated server's spawn protection. A protected target stops the
        // quarry at that block instead of mining around it.
        let target_rights = Rights {
            inside_border: inside_border(border, target),
            ..rights
        };
        if !may_mine(target, &target_rights) {
            break;
        }
        // Upstream's gather-drops branch (`breakBlock`, at x/z multiples of 3,
        // reached only while the quarry has FE - `hasEnoughEnergy` returns
        // first otherwise): dropped item entities within five blocks are
        // converted and stored, then killed; experience orbs are summed into
        // the exp module.
        if runtime::sweeps(machine.energy, target) {
            let min = [
                f64::from(target[0]) - 5.0,
                f64::from(target[1]) - 5.0,
                f64::from(target[2]) - 5.0,
            ];
            let max = [
                f64::from(target[0]) + 6.0,
                f64::from(target[1]) + 6.0,
                f64::from(target[2]) + 6.0,
            ];
            // The item converter: the identity without the filter module, the
            // filter's `ToEmptyConverter` with it (upstream applies it here too).
            // Upstream's storage is unbounded; a stack these nine slots cannot
            // hold whole stays in the world instead of losing its overflow -
            // recorded deviation.
            if let Some(entities) = level.entities_in(&*host, min, max) {
                for entity in entities {
                    let Some(item) = host.item_entity(entity) else {
                        continue;
                    };
                    let Some(stack) = item.stack(&*host) else {
                        continue;
                    };
                    if stack.count() == 0 {
                        continue;
                    }
                    if !filter.keeps(&stack.item().id(&*host)) {
                        // Converted to nothing: the stack is voided, the entity
                        // still removed, as upstream kills it after converting.
                        let _ = entity.discard(&mut *host);
                        continue;
                    }
                    let max_stack = host
                        .max_stack_size(stack.item())
                        .unwrap_or(FALLBACK_MAX_STACK)
                        .max(1);
                    let existing: Vec<Option<DropStack>> = event
                        .entity
                        .items
                        .iter()
                        .map(|slot| {
                            slot.as_ref().map(|held| {
                                DropStack::new(&held.item().id(&*host), held.count(), held.damage())
                            })
                        })
                        .collect();
                    let key =
                        DropStack::new(&stack.item().id(&*host), stack.count(), stack.damage());
                    if !runtime::stores_whole(&existing, &key, max_stack) {
                        continue;
                    }
                    let _ = store_drop(&*host, &mut event.entity.items, stack);
                    let _ = entity.discard(&mut *host);
                    changed = true;
                }
            }
            if exp_on && let Some(dimension) = level.dimension().id(&*host) {
                let orbs = host.experience_orbs(&dimension, min, max);
                if !orbs.is_empty() {
                    let worth: Vec<runtime::Orb> = orbs
                        .iter()
                        .map(|orb| runtime::Orb {
                            value: orb.value,
                            count: orb.count,
                        })
                        .collect();
                    exp_points = runtime::add_exp(exp_points, runtime::sweep_points(&worth));
                    for orb in &orbs {
                        // The removal is queued for the level's departure sweep,
                        // so a later sweep in this tick would read the orb again:
                        // make it worthless first (this write is immediate), then
                        // discard it.
                        let _ = host.set_experience_orb(&dimension, orb.id, Some(0), Some(1), None);
                        if let Some(entity) = host.entity(orb.id) {
                            let _ = entity.discard(&mut *host);
                        }
                    }
                }
            }
            // The chest-minecart sweep (upstream `shouldRemoveMinecarts`): every
            // chest minecart in the same five-block box has its whole container
            // converted into the storage, then is emptied and killed. Emptied
            // first: a discarded chest minecart still drops what it holds, and
            // those drops would outlive the sweep. A cart these nine slots cannot
            // hold whole stays in the world (upstream's storage is unbounded -
            // recorded deviation).
            if runtime::removes_minecarts(machine.energy, target, minecart_on)
                && let Some(entities) = level.entities_in(&*host, min, max)
            {
                for entity in entities {
                    let Some(cart) = host.minecart(entity) else {
                        continue;
                    };
                    if cart.kind(&*host) != Some(MinecartKind::Chest) {
                        continue;
                    }
                    let Some(handler) = entity.capability(host, &ENTITY_ITEMS, ()) else {
                        continue;
                    };
                    // Every non-empty slot, and the part of it the converter keeps.
                    let mut contents = Vec::new();
                    let mut kept = Vec::new();
                    let mut stored = Vec::new();
                    for index in 0..handler.size(host) {
                        let Some(resource) = handler.resource(host, index) else {
                            continue;
                        };
                        let amount = handler.amount(host, index);
                        if amount == 0 {
                            continue;
                        }
                        if filter.keeps(&resource.item().id(&*host)) {
                            let max_stack = host
                                .max_stack_size(resource.item())
                                .unwrap_or(FALLBACK_MAX_STACK)
                                .max(1);
                            kept.push(runtime::SweepDrop {
                                stack: DropStack::new(
                                    &resource.item().id(&*host),
                                    amount,
                                    resource.as_stack().damage(),
                                ),
                                max_stack,
                            });
                            stored.push((resource.clone(), amount));
                        }
                        contents.push((index, resource, amount));
                    }
                    let existing: Vec<Option<DropStack>> = event
                        .entity
                        .items
                        .iter()
                        .map(|slot| {
                            slot.as_ref().map(|held| {
                                DropStack::new(&held.item().id(&*host), held.count(), held.damage())
                            })
                        })
                        .collect();
                    if runtime::minecart_plan(&existing, &kept).is_none() {
                        continue;
                    }
                    for (resource, amount) in &stored {
                        if let Some(stack) = resource.to_stack(*amount) {
                            let _ = store_drop(&*host, &mut event.entity.items, stack);
                        }
                    }
                    if !stored.is_empty() {
                        changed = true;
                    }
                    let cleared = host
                        .transaction(|host, tx| {
                            let mut cleared = true;
                            for (index, resource, amount) in &contents {
                                cleared &=
                                    handler.extract(host, tx, *index, resource, *amount) == *amount;
                            }
                            Ok::<bool, ()>(cleared)
                        })
                        .unwrap_or(false);
                    if cleared {
                        let _ = entity.discard(&mut *host);
                        changed = true;
                    }
                }
            }
        }
        // The pump module (upstream REMOVE_FLUID): a fluid target is drained with
        // its connected chain, the frame edges it touches are dammed, and every
        // drained or dammed cell costs 125 FE. An edge the chain drains is not
        // charged again (PumpPlan::new; upstream's HashSet order is the defect).
        // All-or-nothing: without the FE the quarry waits on the target
        // (upstream force-charges into the negative - recorded deviation).
        if pump_on
            && let Some(fluid) = level.fluid_state(&*host, target)
            && !fluid.is_empty()
        {
            let frame =
                read_frame_bounds(&event.entity.nbt).unwrap_or_else(|| frame_bounds_of(&area));
            let chain = pump_chain(&frame, target, max_y, |cell| {
                level
                    .fluid_state(&*host, cell)
                    .is_some_and(|state| !state.is_empty())
            });
            let mut edge_candidates: Vec<runtime::Pos> = Vec::new();
            for cell in &chain {
                for edge in pump_edges(&frame, *cell) {
                    if level
                        .fluid_state(&*host, edge)
                        .is_some_and(|state| !state.is_empty())
                    {
                        edge_candidates.push(edge);
                    }
                }
            }
            let plan = PumpPlan::new(chain, edge_candidates);
            if let Some(_cost) = runtime::pump(&mut machine, &area, &plan) {
                let Some(air) = host.block_state_id("minecraft:air") else {
                    break;
                };
                let Some(damming) = host.block_state_id("quarryplus:frame[damming=true]") else {
                    break;
                };
                let mut tank = read_tank(&event.entity.nbt);
                for cell in &plan.chain {
                    remove_fluid_at(host, level, *cell, air, &mut tank);
                }
                for edge in &plan.edges {
                    remove_fluid_at(host, level, *edge, damming, &mut tank);
                }
                write_tank(&mut event.entity.nbt, &tank);
                changed = true;
                if repeats.take(&area, machine.cursor) {
                    continue;
                }
                break;
            }
            break;
        }
        // The bedrock module (upstream `breakBlockModuleOverride`): bedrock in
        // the bottom window is charged the unbreakable formula and set to air -
        // upstream writes air itself, never the destroy path, so there are no
        // drops. All-or-nothing FE (upstream force-charges; this port waits -
        // the pump's deviation).
        if bedrock_on
            && block_id(&*host, level, target).as_deref() == Some(BEDROCK)
            && bedrock_removable(target[1], min_y, dimension_id)
        {
            let cost = bedrock_cost(ench.efficiency);
            if remove_bedrock(&mut machine, &area, cost).is_some() {
                if let Some(air) = host.block_state_id("minecraft:air") {
                    let flags = BlockUpdateFlags::NEIGHBORS | BlockUpdateFlags::CLIENTS;
                    let _ = level.set_block(&mut *host, target, air, flags);
                }
                changed = true;
                if repeats.take(&area, machine.cursor) {
                    continue;
                }
            }
            break;
        }
        let Some(cost) = target_cost(&*host, level, target, &ench) else {
            break;
        };
        match runtime::tick(&mut machine, &area, cost) {
            Tick::Working => {
                if repeats.take(&area, machine.cursor) {
                    continue;
                }
                break;
            }
            Tick::NoEnergy | Tick::Done => break,
            Tick::Skipped => continue,
            Tick::Broke { pos: at, .. } => {
                let tool = enchanted_tool(&*host, &ench);
                let drops = level
                    .destroy_block(&mut *host, at, true, tool.as_ref(), true)
                    .ok()
                    .flatten()
                    .unwrap_or_default();
                for drop in drops {
                    if !filter.keeps(&drop.item().id(&*host)) {
                        continue;
                    }
                    let _ = store_drop(&*host, &mut event.entity.items, drop);
                }
                changed = true;
                if repeats.take(&area, machine.cursor) {
                    continue;
                }
                break;
            }
        }
    }
    if machine != before {
        write_mining(&mut event.entity.nbt, &machine);
        changed = true;
    }
    if exp_points != exp_before {
        write_exp(&mut event.entity.nbt, exp_points);
        changed = true;
    }
    // The carried `working` property, kept equal to the machine state as
    // upstream keeps `QpBlockProperty.WORKING` equal to `QuarryState.isWorking`.
    if sync_working(host, pos, &machine) {
        changed = true;
    }
    // Ticking alone must not dirty the chunk: the tick is `Changed` only when it did.
    if !changed {
        *event.reply = BlockEntityTickReply::Unchanged;
    }
}

/// Merge one rolled drop into the quarry's slots: same item and damage into partial stacks
/// first, then empty slots, at most the item's stack size. A full inventory keeps the
/// leftover out (slice 1 has no overflow buffer).
fn store_drop(host: &dyn mod_api::Host, items: &mut [Option<ItemStack>], drop: ItemStack) -> u32 {
    let max_stack = host
        .max_stack_size(drop.item())
        .unwrap_or(FALLBACK_MAX_STACK)
        .max(1);
    let existing: Vec<Option<DropStack>> = items
        .iter()
        .map(|slot| {
            slot.as_ref()
                .map(|stack| DropStack::new(&stack.item().id(host), stack.count(), stack.damage()))
        })
        .collect();
    let plan = drop_plan(
        &existing,
        &DropStack::new(&drop.item().id(host), drop.count(), drop.damage()),
        max_stack,
    );
    let mut placed = 0;
    for (slot, amount) in plan {
        let Some(current) = items.get_mut(slot) else {
            continue;
        };
        match current {
            Some(stack) => {
                let grown = stack.count().saturating_add(amount);
                let _ = stack.set_count(grown);
            }
            None => {
                let mut copy = drop.clone();
                let _ = copy.set_count(amount);
                *current = Some(copy);
            }
        }
        placed += amount;
    }
    drop.count().saturating_sub(placed)
}

/// The command's success feedback, routed to its originating source (the player who typed
/// it, the console, a command block) as the command service does.
fn feedback(host: &mut dyn ServerHost, line: &str) {
    let _ = host.commands().feedback(Text::literal(line));
}

/// The `minecraft:block_entity_data` payload a broken quarry's item carries:
/// the block entity's saved compound tagged with its type id. Vanilla's
/// `TypedEntityData.loadInto` loads a payload only when its `id` names the
/// block entity it is placed as, so the tag is what makes the restore apply.
fn carried_payload(saved: &Compound) -> Compound {
    let mut payload = saved.clone();
    payload.insert("id".into(), Tag::String(QUARRY_TYPE_ID.into()));
    payload
}

/// The component patch that saves a broken quarry's block entity onto its item.
fn save_to_item_patch(saved: &Compound) -> Compound {
    let mut patch = Compound::new();
    patch.insert(
        BLOCK_ENTITY_DATA.into(),
        Tag::Compound(carried_payload(saved)),
    );
    patch
}

/// The quarry: its block entity (ticking, nine slots) and its commands.
struct Quarry;

// A block entity Part is also the block's Part (the same type answers both),
// so the trait bound needs an implementation; the block's own hooks come from
// the block-part table, where [`QuarryBlockPart`] is registered separately
// (block_entity_part only feeds the block entity dispatch).
#[mod_api::horizon_part]
impl BlockPart for Quarry {}

/// The quarry block's own Part: the placement facing. Block hooks dispatch from
/// the block-part table (`Registrar::block_part`), a different table from the
/// block entity one the ticking [`Quarry`] Part lives in.
struct QuarryBlockPart;

#[mod_api::horizon_part]
impl BlockPart for QuarryBlockPart {
    /// Upstream `QuarryBlock.getStateForPlacement`: the placed quarry faces the
    /// placer (the opposite of their horizontal view direction), north for a
    /// placer without one (a dispenser's context). `/setblock` names the state
    /// itself and never asks this hook.
    fn state_for_placement(
        &self,
        level: &dyn mod_api::LevelHost,
        event: &mut mod_api::StateForPlacementEvent<'_>,
    ) -> Option<Option<mod_api::BlockState>> {
        if level.state_block(event.state) != Some(QUARRY) {
            return None;
        }
        let facing = runtime::placement_facing(event.context.yaw).name();
        Some(Some(level.state_with_property(
            event.state,
            "facing",
            facing,
        )?))
    }
}

/// The quarry item's placement notice: vanilla has already merged the carried
/// `minecraft:block_entity_data` into the new block entity, so this writes the
/// restored state back through this build's clamps (the energy to the capacity
/// the restored enchantment levels allow, the tick fields into their ranges) -
/// the same clamps a running machine's reads apply.
struct QuarryItemPart;

#[mod_api::horizon_part]
impl ItemPart for QuarryItemPart {
    fn on_block_placed_by(&self, host: &mut dyn ServerHost, event: &mut OnBlockPlacedByEvent<'_>) {
        let Some(level) = in_place_level(host) else {
            return;
        };
        let Some(entity) = quarry_at(&*host, level, event.pos) else {
            return;
        };
        let Some(mut data) = entity.data(&*host) else {
            return;
        };
        // The merged payload can hold values this build never writes (another
        // version's save, or a hand-written /data merge): write the state back
        // through the same clamps a fresh read applies (the energy to the
        // capacity the restored enchantments allow, the tick fields into their
        // ranges).
        let mining = read_mining(&data);
        write_mining(&mut data, &mining);
        let _ = entity.replace_data(host, data);
    }
}

#[mod_api::horizon_part]
impl BlockEntityPart for Quarry {
    /// The quarry ticks on the server (`EntityBlock.getTicker`).
    fn block_entity_ticks(&self, _host: &dyn mod_api::Host, event: &mut BlockEntityTicksEvent<'_>) {
        event.ticks = true;
    }

    fn block_entity_tick(&self, host: &mut dyn ServerHost, event: &mut BlockEntityTickEvent<'_>) {
        quarry_tick(host, event);
    }

    /// The quarry menu's screen, for this block's menu only: upstream's
    /// module-screen geometry laid over the nine slots.
    fn screen(&self, _host: &dyn mod_api::Host, event: &mut ScreenEvent<'_>) -> Option<Screen> {
        (event.block == QUARRY).then(screen_layout)
    }
}

#[derive(Default)]
struct Mod;

#[mod_api::horizon_mod]
impl Hooks for Mod {
    /// Declare the quarry's block entity, held by its block, with the FE buffer and the nine
    /// slots the game's default capabilities give it.
    fn register(&self, r: &mut dyn Registrar, _: &RegistrationContext) {
        let block = r.block_key(QUARRY);
        let kind = r.block_entity_type(QUARRY_TYPE).blocks(&[QUARRY]).build();
        let _ = r.block_entity_part(&kind, Quarry);
        // The block's own hooks (placement facing) come from the block-part
        // table; block_entity_part only feeds the block entity dispatch.
        r.block_part(block, QuarryBlockPart);
        // The quarry item hears its own placement (the carried-data clamp),
        // and its key is kept for `block_drops`, which has no item registry.
        let item = r.item_key(QUARRY);
        let _ = QUARRY_ITEM.set(item);
        r.item_part(item, QuarryItemPart);
        r.block_energy(&block, buffer());
        r.block_container(&block, container());
        // A broken quarry keeps its nine slots: upstream moves the storage onto
        // the item (collectImplicitComponents) instead of scattering it, so the
        // engine must not spill the container beside the payload that carries it.
        r.block_container_keeps_contents(&block);
        // The pump's tank: one 16-bucket tank, reached from every face.
        let mut tanks = ModFluidTanks::default();
        tanks.tanks = vec![TANK_CAPACITY];
        tanks.faces = std::array::from_fn(|_| vec![0]);
        tanks.inputs = vec![0];
        tanks.outputs = vec![0];
        r.block_fluids(&block, tanks);
    }

    /// A broken quarry's item carries its block entity: the quarry drop gets
    /// the saved compound as vanilla's `minecraft:block_entity_data` (what
    /// upstream's `collectImplicitComponents` moves onto the item), so placing
    /// it back restores the FE, the inventory, the area and the mining state.
    /// The hook runs inside the level's write with a read-only level host: the
    /// saved data is read here, and the item it goes on was resolved in
    /// `register`.
    fn block_drops(&self, level: &dyn LevelHost, event: &mut BlockDropsEvent<'_>) -> Flow {
        if level.state_block(event.state) != Some(QUARRY) {
            return Flow::Continue;
        }
        let Some(item) = QUARRY_ITEM.get() else {
            return Flow::Continue;
        };
        let Some(entity) = event.block_entity else {
            return Flow::Continue;
        };
        let Some(saved) = level.block_entity_data(entity) else {
            return Flow::Continue;
        };
        let patch = save_to_item_patch(&saved);
        for drop in event.drops.iter_mut() {
            if drop.stack.item() == *item {
                let _ = drop.stack.apply_components(&patch);
            }
        }
        Flow::Continue
    }

    /// A right click on the quarry opens its menu. The engine's own plain-click
    /// path does not open a mod block's content menu at this pin (measured on
    /// bibliocraft; the cookingforblockheads precedent), so the mod asks for its
    /// own menu through the player handle, as a block's `getMenuProvider` would.
    /// Both sides consume the click on the quarry so a held item is not used
    /// behind the menu; only the server opens it, and a refused open leaves the
    /// click to the game.
    fn right_click_block(&self, host: HostSide<'_>, event: &mut RightClickBlockEvent<'_>) -> Flow {
        if event.cancelled {
            return Flow::Continue;
        }
        let click = event.click;
        if click.hand != Hand::Main {
            return Flow::Continue;
        }
        let open = match host {
            HostSide::Server(server) => {
                let Some(level) = server.level(server.dimension()) else {
                    return Flow::Continue;
                };
                let Some(block) = level.block(&*server, click.pos) else {
                    return Flow::Continue;
                };
                if block.id(&*server) != QUARRY {
                    return Flow::Continue;
                }
                let Some(entity) = server.block_entity(level, click.pos) else {
                    return Flow::Continue;
                };
                let Some(player) = server.player(click.player) else {
                    return Flow::Continue;
                };
                player.open_menu(server, entity).unwrap_or(false)
            }
            HostSide::Client(client) => {
                let Some(level) = client.level(client.dimension()) else {
                    return Flow::Continue;
                };
                let Some(block) = level.block(&*client, click.pos) else {
                    return Flow::Continue;
                };
                block.id(&*client) == QUARRY
            }
        };
        if !open {
            return Flow::Continue;
        }
        *event.cancellation_result = InteractionResult::Success;
        Flow::Cancel
    }

    /// `/quarryplus info|energy|area`.
    fn register_commands(&self, _host: &mut dyn ServerHost, event: &mut RegisterCommandsEvent<'_>) {
        event
            .commands
            .push(Command::new("quarryplus info <pos:block_pos>"));
        event.commands.push(Command::op(
            "quarryplus energy <amount:integer> <pos:block_pos>",
            2,
        ));
        event.commands.push(Command::op(
            "quarryplus area <pos:block_pos> <radius:integer> <depth:integer>",
            2,
        ));
        event
            .commands
            .push(Command::op("quarryplus link <pos:block_pos>", 2));
        event.commands.push(Command::op(
            "quarryplus enchant <eff:integer> <unb:integer> <fort:integer> <silk:integer> <pos:block_pos>",
            2,
        ));
        event.commands.push(Command::op(
            "quarryplus pump <enabled:integer> <pos:block_pos>",
            2,
        ));
        event.commands.push(Command::op(
            "quarryplus bedrock <enabled:integer> <pos:block_pos>",
            2,
        ));
        event.commands.push(Command::op(
            "quarryplus repeat <stack:integer> <pos:block_pos>",
            2,
        ));
        event.commands.push(Command::op(
            "quarryplus filter <pos:block_pos> <id:text>",
            2,
        ));
        event.commands.push(Command::op(
            "quarryplus exp <enabled:integer> <pos:block_pos>",
            2,
        ));
        event.commands.push(Command::op(
            "quarryplus minecart <enabled:integer> <pos:block_pos>",
            2,
        ));
    }

    /// Run the `/quarryplus` commands a player types.
    fn run_mod_command(
        &self,
        host: &mut dyn ServerHost,
        event: &mut RunModCommandEvent<'_>,
    ) -> Flow {
        let invocation = event.command;
        let literals: Vec<&str> = invocation.literals.iter().map(String::as_str).collect();
        let Some(CommandArgumentValue::BlockPos(pos)) = invocation.argument("pos") else {
            return Flow::Continue;
        };
        let pos = *pos;
        let Some(level) = host
            .levels()
            .list_levels()
            .into_iter()
            .find(|level| level.dimension() == invocation.dimension)
        else {
            return Flow::Continue;
        };
        match literals.as_slice() {
            ["quarryplus", "info"] => {
                if !may_read(&*host, event.source, level, pos) {
                    feedback(
                        host,
                        &format!(
                            "You must be an operator or within {INSPECT_RANGE:.0} blocks of the quarry."
                        ),
                    );
                    return Flow::Cancel;
                }
                let Some(entity) = quarry_at(&*host, level, pos) else {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                };
                let Some(data) = entity.data(&*host) else {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                };
                let area = read_area(&data)
                    .unwrap_or_else(|| Area::default_at(pos, DEFAULT_RADIUS, DEFAULT_DEPTH));
                let mining = read_mining(&data);
                let inventory = inventory_summary(&slots_of(&*host, entity), &*host);
                let pump = pump_enabled(&data).then(|| read_tank(&data));
                feedback(
                    host,
                    &info_line(
                        &area,
                        &mining,
                        capacity_for(ench_of(&data).efficiency),
                        &inventory,
                        pump.as_ref(),
                        read_filter(&data).len(),
                        exp_enabled(&data).then(|| stored_exp(&data)),
                    ),
                );
            }
            ["quarryplus", "energy"] => {
                let Some(CommandArgumentValue::Integer(amount)) = invocation.argument("amount")
                else {
                    feedback(host, "The energy must be a whole number.");
                    return Flow::Cancel;
                };
                let Some(entity) = quarry_at(&*host, level, pos) else {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                };
                let Some(mut data) = entity.data(&*host) else {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                };
                let capacity = capacity_for(int(&data, "enchEff").unwrap_or(0));
                let energy = (*amount).clamp(0, capacity);
                put(&mut data, "energy", energy);
                if entity.replace_data(host, data).is_err() {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                }
                feedback(
                    host,
                    &format!("Quarry energy set to {energy}/{capacity} FE."),
                );
            }
            ["quarryplus", "area"] => {
                let (
                    Some(CommandArgumentValue::Integer(radius)),
                    Some(CommandArgumentValue::Integer(depth)),
                ) = (invocation.argument("radius"), invocation.argument("depth"))
                else {
                    feedback(host, "The radius and depth must be whole numbers.");
                    return Flow::Cancel;
                };
                let Some(entity) = quarry_at(&*host, level, pos) else {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                };
                let Some(mut data) = entity.data(&*host) else {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                };
                let area = Area::default_at(pos, *radius, *depth);
                let mining = read_mining(&data);
                write_area(&mut data, &area);
                put(&mut data, "adopted", 1);
                // Command-set areas owe no frame construction this slice, and the
                // pump derives the frame from the dig box itself (a stale
                // placement/adoption frame would misplace the chain's XZ bounds).
                put(&mut data, "frame_pending", 0);
                put(&mut data, "framed", 1);
                store_frame_bounds(&mut data, &frame_bounds_of(&area));
                write_mining(
                    &mut data,
                    &Mining {
                        energy: mining.energy,
                        ..Mining::default()
                    },
                );
                if entity.replace_data(host, data).is_err() {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                }
                feedback(host, &format!("Quarry area set to {} blocks.", area.len()));
            }
            ["quarryplus", "link"] => {
                // `pos` names the master marker. The link set mirrors upstream's
                // tryConnect (nearest marker on each axis, then the far corner);
                // the quarry adopted is a horizontal neighbour of a linked
                // marker. Recorded deviations from upstream: markers carry no
                // entity/link state and are not consumed, because this port has
                // no placement-time adoption (the quarry's facing is never read).
                if block_id(&*host, level, pos).as_deref() != Some(MARKER) {
                    feedback(host, "No Marker there.");
                    return Flow::Cancel;
                }
                let x_marker = scan_marker(&*host, level, pos, 0);
                let z_marker = scan_marker(&*host, level, pos, 2);
                let corner = x_marker
                    .and_then(|x| scan_marker(&*host, level, x, 2))
                    .or_else(|| z_marker.and_then(|z| scan_marker(&*host, level, z, 0)));
                let (Some(x_marker), Some(z_marker)) = (x_marker, z_marker) else {
                    feedback(host, "Marker link failed: markers are needed on both axes.");
                    return Flow::Cancel;
                };
                let mut link = vec![pos, x_marker, z_marker];
                if let Some(corner) = corner {
                    link.push(corner);
                }
                let Some(area) = marker_bounds(&link) else {
                    feedback(host, "The markers bound no dig area.");
                    return Flow::Cancel;
                };
                let found = link.iter().find_map(|marker| {
                    [[1, 0, 0], [-1, 0, 0], [0, 0, 1], [0, 0, -1]]
                        .iter()
                        .filter_map(|d| {
                            let at = [marker[0] + d[0], marker[1] + d[1], marker[2] + d[2]];
                            quarry_at(&*host, level, at).map(|entity| (at, entity))
                        })
                        .next()
                });
                let Some((_, entity)) = found else {
                    feedback(host, "No Quarry next to the markers.");
                    return Flow::Cancel;
                };
                let Some(mut data) = entity.data(&*host) else {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                };
                let mining = read_mining(&data);
                write_area(&mut data, &area);
                put(&mut data, "adopted", 1);
                // Command-set areas owe no frame construction this slice; the
                // pump derives the frame from the dig box itself.
                put(&mut data, "frame_pending", 0);
                put(&mut data, "framed", 1);
                store_frame_bounds(&mut data, &frame_bounds_of(&area));
                write_mining(
                    &mut data,
                    &Mining {
                        energy: mining.energy,
                        ..Mining::default()
                    },
                );
                if entity.replace_data(host, data).is_err() {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                }
                feedback(
                    host,
                    &format!(
                        "Quarry linked to {} markers: {} blocks.",
                        link.len(),
                        area.len()
                    ),
                );
            }
            ["quarryplus", "enchant"] => {
                let (
                    Some(CommandArgumentValue::Integer(eff)),
                    Some(CommandArgumentValue::Integer(unb)),
                    Some(CommandArgumentValue::Integer(fort)),
                    Some(CommandArgumentValue::Integer(silk)),
                ) = (
                    invocation.argument("eff"),
                    invocation.argument("unb"),
                    invocation.argument("fort"),
                    invocation.argument("silk"),
                )
                else {
                    feedback(host, "The enchantment levels must be whole numbers.");
                    return Flow::Cancel;
                };
                let Some(entity) = quarry_at(&*host, level, pos) else {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                };
                let Some(mut data) = entity.data(&*host) else {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                };
                let eff = (*eff).clamp(0, 255);
                let unb = (*unb).clamp(0, 255);
                let fort = (*fort).clamp(0, 255);
                let silk = (*silk).clamp(0, 255);
                put(&mut data, "enchEff", eff);
                put(&mut data, "enchUnb", unb);
                put(&mut data, "enchFort", fort);
                put(&mut data, "enchSilk", silk);
                let energy = int(&data, "energy")
                    .unwrap_or(0)
                    .clamp(0, capacity_for(eff));
                put(&mut data, "energy", energy);
                if entity.replace_data(host, data).is_err() {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                }
                feedback(
                    host,
                    &format!(
                        "Quarry enchanted: efficiency {eff}, unbreaking {unb}, fortune {fort}, silk touch {silk}."
                    ),
                );
            }
            ["quarryplus", "pump"] => {
                let Some(CommandArgumentValue::Integer(enabled)) = invocation.argument("enabled")
                else {
                    feedback(host, "The pump switch must be a whole number.");
                    return Flow::Cancel;
                };
                let Some(entity) = quarry_at(&*host, level, pos) else {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                };
                let Some(mut data) = entity.data(&*host) else {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                };
                let on = *enabled != 0;
                put(&mut data, "pump", i32::from(on));
                if entity.replace_data(host, data).is_err() {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                }
                feedback(
                    host,
                    if on {
                        "Quarry pump module: on."
                    } else {
                        "Quarry pump module: off."
                    },
                );
            }
            ["quarryplus", "bedrock"] => {
                let Some(CommandArgumentValue::Integer(enabled)) = invocation.argument("enabled")
                else {
                    feedback(host, "The bedrock switch must be a whole number.");
                    return Flow::Cancel;
                };
                let Some(entity) = quarry_at(&*host, level, pos) else {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                };
                let Some(mut data) = entity.data(&*host) else {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                };
                let on = *enabled != 0;
                put(&mut data, "bedrock", i32::from(on));
                if entity.replace_data(host, data).is_err() {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                }
                feedback(
                    host,
                    if on {
                        "Quarry bedrock module: on."
                    } else {
                        "Quarry bedrock module: off."
                    },
                );
            }
            ["quarryplus", "repeat"] => {
                let Some(CommandArgumentValue::Integer(stack)) = invocation.argument("stack")
                else {
                    feedback(host, "The repeat stack must be a whole number.");
                    return Flow::Cancel;
                };
                let Some(entity) = quarry_at(&*host, level, pos) else {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                };
                let Some(mut data) = entity.data(&*host) else {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                };
                let stack = (*stack).clamp(0, runtime::MAX_REPEAT_STACK);
                put(&mut data, "repeat", stack);
                if entity.replace_data(host, data).is_err() {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                }
                feedback(
                    host,
                    &format!(
                        "Quarry repeat module: stack {stack}, {} actions per tick.",
                        repeat_count(stack)
                    ),
                );
            }
            ["quarryplus", "filter"] => {
                let Some(CommandArgumentValue::String(id)) = invocation.argument("id") else {
                    feedback(host, "The filter entry must be an item id.");
                    return Flow::Cancel;
                };
                let Ok(identifier) = Identifier::parse(id) else {
                    feedback(host, &format!("Unknown item '{id}'."));
                    return Flow::Cancel;
                };
                let canonical = identifier.to_string();
                if host.item_key(&identifier).is_none() {
                    feedback(host, &format!("Unknown item '{id}'."));
                    return Flow::Cancel;
                }
                let Some(entity) = quarry_at(&*host, level, pos) else {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                };
                let Some(mut data) = entity.data(&*host) else {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                };
                let mut filter = read_filter(&data);
                let held = filter.contains(&canonical);
                let now = filter.toggle(&canonical);
                if !held && !now {
                    feedback(
                        host,
                        &format!("The filter holds {} items already.", filter.len()),
                    );
                    return Flow::Cancel;
                }
                write_filter(&mut data, &filter);
                if entity.replace_data(host, data).is_err() {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                }
                feedback(
                    host,
                    &format!(
                        "Quarry filter module: {canonical} {}, {} item(s).",
                        if now { "added" } else { "removed" },
                        filter.len()
                    ),
                );
            }
            ["quarryplus", "exp"] => {
                let Some(CommandArgumentValue::Integer(enabled)) = invocation.argument("enabled")
                else {
                    feedback(host, "The experience switch must be a whole number.");
                    return Flow::Cancel;
                };
                let Some(entity) = quarry_at(&*host, level, pos) else {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                };
                let Some(mut data) = entity.data(&*host) else {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                };
                let on = *enabled != 0;
                put(&mut data, "exp", i32::from(on));
                if entity.replace_data(host, data).is_err() {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                }
                feedback(
                    host,
                    if on {
                        "Quarry experience module: on."
                    } else {
                        "Quarry experience module: off."
                    },
                );
            }
            ["quarryplus", "minecart"] => {
                let Some(CommandArgumentValue::Integer(enabled)) = invocation.argument("enabled")
                else {
                    feedback(host, "The minecart switch must be a whole number.");
                    return Flow::Cancel;
                };
                let Some(entity) = quarry_at(&*host, level, pos) else {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                };
                let Some(mut data) = entity.data(&*host) else {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                };
                let on = *enabled != 0;
                put(&mut data, "minecart", i32::from(on));
                if entity.replace_data(host, data).is_err() {
                    feedback(host, "No Quarry there.");
                    return Flow::Cancel;
                }
                feedback(
                    host,
                    if on {
                        "Quarry minecart sweep: on."
                    } else {
                        "Quarry minecart sweep: off."
                    },
                );
            }
            _ => return Flow::Continue,
        }
        Flow::Cancel
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample_mining() -> Mining {
        Mining {
            energy: 3_210,
            progress: 2,
            cursor: 19,
            mined: 5,
            skipped: 1,
            pumped: 3,
            finished: false,
            started: true,
        }
    }

    #[test]
    fn the_mining_state_round_trips_through_the_saved_compound() {
        let mining = sample_mining();
        let mut nbt = Compound::new();
        write_mining(&mut nbt, &mining);
        assert_eq!(read_mining(&nbt), mining);
    }

    #[test]
    fn the_started_flag_round_trips_through_the_saved_compound() {
        let mut nbt = Compound::new();
        assert!(
            !read_mining(&nbt).started,
            "a fresh quarry has not left WAITING"
        );
        let mining = Mining {
            started: true,
            ..sample_mining()
        };
        write_mining(&mut nbt, &mining);
        assert_eq!(read_mining(&nbt), mining);
    }

    #[test]
    fn a_hand_written_compound_is_clamped_to_the_slice() {
        let mut nbt = Compound::new();
        put(&mut nbt, "energy", MAX_ENERGY + 1);
        put(&mut nbt, "progress", MINE_TICKS + 3);
        put(&mut nbt, "cursor", -4);
        let mining = read_mining(&nbt);
        assert_eq!(mining.energy, MAX_ENERGY);
        assert_eq!(mining.progress, MINE_TICKS - 1);
        assert_eq!(mining.cursor, 0);
    }

    #[test]
    fn the_area_round_trips_through_the_saved_compound() {
        let area = Area::default_at([4, 70, -9], 2, 5);
        let mut nbt = Compound::new();
        write_area(&mut nbt, &area);
        assert_eq!(read_area(&nbt), Some(area));
        assert_eq!(read_area(&Compound::new()), None);
    }

    #[test]
    fn the_three_vanilla_air_blocks_are_the_only_air() {
        assert!(is_air("minecraft:air"));
        assert!(is_air("minecraft:cave_air"));
        assert!(is_air("minecraft:void_air"));
        assert!(!is_air("minecraft:stone"));
        assert!(!is_air("quarryplus:quarry"));
    }

    #[test]
    fn the_buffer_takes_energy_on_every_face_and_gives_none() {
        let energy = buffer();
        assert_eq!(energy.capacity, MAX_ENERGY);
        assert_eq!(energy.max_extract, 0);
        assert_eq!(energy.insert_faces, [true; 6]);
        assert_eq!(energy.extract_faces, [false; 6]);
    }

    #[test]
    fn the_inventory_is_nine_slots_shown_as_the_quarrys_own_menu() {
        let container = container();
        assert_eq!(container.slots, INVENTORY_SLOTS);
        // The mod's own content menu, not a vanilla stand-in.
        assert_eq!(container.menu.as_deref(), Some("quarryplus:quarry_menu"));
    }

    #[test]
    fn the_container_exposes_every_face_and_slot_to_automation() {
        let container = container();
        let all: Vec<usize> = (0..INVENTORY_SLOTS).collect();
        // Upstream's storage is one IItemHandler with no per-slot or per-side
        // restriction (`insertItem` ignores the slot, `extractItem` takes any
        // index) and the quarry pushes it to every neighbour
        // (`MachineStorage.passItems` walks all six directions), so every face
        // reaches every slot and a hopper may both put into and take from each.
        let every_face: [Vec<usize>; 6] = std::array::from_fn(|_| all.clone());
        assert_eq!(container.faces, every_face);
        assert_eq!(container.inputs, all, "a hopper may put into every slot");
        assert_eq!(container.outputs, all, "a hopper may take from every slot");
    }

    #[test]
    fn the_screen_shows_all_nine_slots_of_the_quarrys_menu() {
        let screen = screen_layout();
        assert_eq!(screen.slots.len(), INVENTORY_SLOTS);
        assert!(screen.slots.iter().all(Option::is_some));
        assert_eq!((screen.width, screen.height), (176.0, 166.0));
        assert_eq!((screen.inventory_x, screen.inventory_y), (8.0, 84.0));
    }

    #[test]
    fn the_info_line_reports_energy_progress_state_and_inventory() {
        let area = Area::default_at([0, 100, 0], 1, 3);
        let done = Mining {
            energy: 1,
            mined: 27,
            finished: true,
            ..Mining::default()
        };
        assert_eq!(
            info_line(
                &area,
                &done,
                10_000,
                "minecraft:cobblestone x27",
                None,
                0,
                None
            ),
            "Quarry: 1/10000 FE, mined 27 of 27, done, inventory minecraft:cobblestone x27"
        );
        let working = Mining::default();
        assert!(
            info_line(&area, &working, 10_000, "empty", None, 0, None)
                .ends_with("mined 0 of 27, working, inventory empty")
        );
    }

    #[test]
    fn the_info_line_appends_the_pump_only_when_it_is_installed() {
        let area = Area::default_at([0, 100, 0], 1, 3);
        let mining = Mining {
            pumped: 4,
            ..Mining::default()
        };
        let tank = Tank {
            fluid: Some("minecraft:water".to_owned()),
            amount: 4000,
        };
        assert_eq!(
            info_line(&area, &mining, 10_000, "empty", Some(&tank), 0, None),
            "Quarry: 0/10000 FE, mined 0 of 27, working, inventory empty, pump 4 cells, tank 4000 mB minecraft:water"
        );
        assert_eq!(
            info_line(
                &area,
                &mining,
                10_000,
                "empty",
                Some(&Tank::default()),
                0,
                None
            ),
            "Quarry: 0/10000 FE, mined 0 of 27, working, inventory empty, pump 4 cells, tank empty"
        );
        assert!(!info_line(&area, &mining, 10_000, "empty", None, 0, None).contains("pump"));
    }

    #[test]
    fn the_pump_tank_round_trips_through_the_saved_compound() {
        let mut nbt = Compound::new();
        assert_eq!(
            read_tank(&nbt),
            Tank::default(),
            "a fresh entity has no tank"
        );
        let tank = Tank {
            fluid: Some("minecraft:lava".to_owned()),
            amount: 2500,
        };
        write_tank(&mut nbt, &tank);
        assert_eq!(read_tank(&nbt), tank);
        nbt.insert("fluids".into(), Tag::List(Vec::new()));
        assert_eq!(
            read_tank(&nbt),
            Tank::default(),
            "an empty list is an empty tank"
        );
    }

    #[test]
    fn the_bedrock_switch_reads_the_saved_compound() {
        let mut nbt = Compound::new();
        assert!(
            !bedrock_enabled(&nbt),
            "a fresh entity has no bedrock module"
        );
        put(&mut nbt, "bedrock", 1);
        assert!(bedrock_enabled(&nbt));
        put(&mut nbt, "bedrock", 0);
        assert!(!bedrock_enabled(&nbt));
    }

    #[test]
    fn the_repeat_module_reads_its_stack_from_the_saved_compound() {
        let mut nbt = Compound::new();
        assert_eq!(repeat_stack(&nbt), 0, "a fresh entity has no repeat module");
        put(&mut nbt, "repeat", 2);
        assert_eq!(repeat_stack(&nbt), 2);
        put(&mut nbt, "repeat", -1);
        assert_eq!(repeat_stack(&nbt), 0, "a negative stack is no module");
        put(&mut nbt, "repeat", 500);
        assert_eq!(
            repeat_stack(&nbt),
            runtime::MAX_REPEAT_STACK,
            "a stack clamps to 64"
        );
    }

    #[test]
    fn the_filter_list_round_trips_through_the_saved_compound() {
        let mut nbt = Compound::new();
        assert!(read_filter(&nbt).is_empty(), "a fresh entity has no filter");
        let mut filter = runtime::Filter::default();
        filter.toggle("minecraft:cobblestone");
        filter.toggle("minecraft:dirt");
        write_filter(&mut nbt, &filter);
        assert_eq!(read_filter(&nbt), filter);
        let one = runtime::Filter::new(["minecraft:cobblestone".to_owned()]);
        write_filter(&mut nbt, &one);
        assert_eq!(read_filter(&nbt), one);
        write_filter(&mut nbt, &runtime::Filter::default());
        assert!(
            read_filter(&nbt).is_empty(),
            "an emptied filter drops the key"
        );
        nbt.insert("filter".into(), Tag::List(vec![Tag::Int(3)]));
        assert!(
            read_filter(&nbt).is_empty(),
            "a non-string entry is ignored"
        );
    }

    #[test]
    fn the_exp_module_reads_its_flag_and_stored_points() {
        let mut nbt = Compound::new();
        assert!(!exp_enabled(&nbt), "a fresh entity has no exp module");
        assert_eq!(stored_exp(&nbt), 0);
        put(&mut nbt, "exp", 1);
        assert!(exp_enabled(&nbt));
        put(&mut nbt, "expPoints", 12);
        assert_eq!(stored_exp(&nbt), 12);
        write_exp(&mut nbt, 0);
        assert_eq!(stored_exp(&nbt), 0, "an emptied store reads as none");
        assert!(
            !nbt.iter()
                .any(|(key, _)| key.0 == "expPoints".encode_utf16().collect::<Vec<_>>()),
            "an emptied store drops the key"
        );
    }

    #[test]
    fn the_info_line_appends_experience_only_when_installed() {
        let area = Area::default_at([0, 100, 0], 1, 3);
        let mining = Mining::default();
        assert_eq!(
            info_line(&area, &mining, 10_000, "empty", None, 0, Some(5)),
            "Quarry: 0/10000 FE, mined 0 of 27, working, inventory empty, exp 5"
        );
        assert!(!info_line(&area, &mining, 10_000, "empty", None, 0, None).contains("exp"));
    }

    #[test]
    fn a_fresh_quarry_removes_chest_minecarts() {
        let mut nbt = Compound::new();
        assert!(
            minecart_enabled(&nbt),
            "the removeMinecartWithChest config defaults to on"
        );
        put(&mut nbt, "minecart", 0);
        assert!(!minecart_enabled(&nbt));
        put(&mut nbt, "minecart", 1);
        assert!(minecart_enabled(&nbt));
    }

    #[test]
    fn the_carried_payload_is_the_saved_data_tagged_with_the_quarry_type() {
        let mut saved = Compound::new();
        put(&mut saved, "energy", 926);
        let payload = carried_payload(&saved);
        assert_eq!(int(&payload, "energy"), Some(926));
        let id = payload.get(&"id".into());
        assert_eq!(id, Some(&Tag::String("quarryplus:quarry".into())));
        assert_eq!(int(&saved, "id"), None, "the saved data is not mutated");
        let patch = save_to_item_patch(&saved);
        let Some(Tag::Compound(data)) = patch.get(&BLOCK_ENTITY_DATA.into()) else {
            panic!("the patch holds the block entity data component");
        };
        assert_eq!(int(data, "energy"), Some(926));
    }
}
