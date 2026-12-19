// Pure Quarry logic for the QuarryPlus slice 1 (standalone crate lib, injected
// as `crate::game::quarryplus`). No game access lives here: the dig area, its
// top-down order, the FE cost of a break, the mining tick and the drop plan.
//
// Upstream keeps a quarry's work as an `Area` (frame bounds), a `targetPos`
// iterator and a `PowerEntity` energy buffer. A plain quarry mines one layer
// at a time from the top down, one block per action, and each break costs
// `hardness * 25 FE` (no enchantments) with a 10,000 FE buffer. This slice
// keeps the arithmetic and drops pure; the block entity and the world calls
// live in `support.rs`.

pub type Pos = [i32; 3];

/// Upstream `PowerMap.Default.QUARRY.maxEnergy`: the plain quarry's buffer.
pub const MAX_ENERGY: i32 = 10_000;
/// Upstream `PowerMap.Default.QUARRY.breakBlockBase`, in FE per hardness.
pub const BREAK_BLOCK_BASE: i32 = 25;
/// Ticks one block takes in this slice: the head's travel plus the break.
pub const MINE_TICKS: i32 = 4;
/// The default horizontal radius: a 3 x 3 shaft.
pub const DEFAULT_RADIUS: i32 = 1;
/// The default depth: a bounded shaft for slice 1.
pub const DEFAULT_DEPTH: i32 = 8;
/// The largest playable radius (the harness command clamps to it).
pub const MAX_RADIUS: i32 = 64;
/// The largest playable depth (the harness command clamps to it).
pub const MAX_DEPTH: i32 = 256;
/// How many targets one tick may inspect. A large area full of air or fluid would
/// otherwise be walked in a single tick; the quarry resumes at the cursor next tick.
pub const MAX_EXAMINED_PER_TICK: usize = 64;
/// How far a player without operator permission may be from a quarry to read it.
pub const INSPECT_RANGE: f64 = 8.0;
/// `Commands.LEVEL_ADMINS`: a permission level that bypasses the reach check (and,
/// in vanilla, a dedicated server's spawn protection).
pub const LEVEL_ADMINS: u8 = 2;
/// Vanilla's `server.properties` default for `spawn-protection`.
pub const VANILLA_SPAWN_PROTECTION: i32 = 16;

/// What the game answers about where the quarry may break a block.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Rights {
    /// The operator whose exemption applies; a quarry has no owner, so false.
    pub op: bool,
    /// The acting player may build; a machine's own break does not ask a spectator's.
    pub may_build: bool,
    /// The target is inside the level's world border.
    pub inside_border: bool,
    /// A dedicated server process; an integrated server has no spawn protection.
    pub dedicated: bool,
    /// The server's `spawn-protection` radius, 0 when off.
    pub spawn_protection: i32,
    /// The world's shared spawn (Overworld coordinates, as vanilla keeps one).
    pub spawn: Option<Pos>,
    /// The target is in the Overworld, the only dimension spawn protection covers.
    pub in_overworld: bool,
}

/// Whether a target may be broken: the build permission, the world border and a
/// dedicated server's spawn protection.
pub fn may_mine(pos: Pos, rights: &Rights) -> bool {
    rights.may_build && rights.inside_border && !spawn_protected(pos, rights)
}

/// `DedicatedServer.isSpawnProtected(pos, player)`: a non-operator inside a positive
/// `spawn-protection` radius of the Overworld's shared spawn.
pub fn spawn_protected(pos: Pos, rights: &Rights) -> bool {
    if !rights.dedicated || rights.op || rights.spawn_protection <= 0 || !rights.in_overworld {
        return false;
    }
    let Some(spawn) = rights.spawn else {
        return false;
    };
    let radius = rights.spawn_protection.max(1);
    (pos[0] - spawn[0]).abs() <= radius && (pos[2] - spawn[2]).abs() <= radius
}

/// `server.properties`'s `spawn-protection`, or vanilla's default.
pub fn spawn_protection_from(properties: &str) -> i32 {
    properties
        .lines()
        .filter_map(|line| line.trim().split_once('='))
        .find(|(key, _)| key.trim() == "spawn-protection")
        .and_then(|(_, value)| value.trim().parse::<i32>().ok())
        .unwrap_or(VANILLA_SPAWN_PROTECTION)
}

/// Whether a caller may read a quarry's contents: an operator, or a player in the
/// same level within [`INSPECT_RANGE`] of the block.
pub fn may_inspect(op: bool, same_level: bool, distance: f64) -> bool {
    op || (same_level && distance <= INSPECT_RANGE)
}

/// The per-tick target budget: [`Examined::try_one`] is true while fewer than
/// [`MAX_EXAMINED_PER_TICK`] targets have been inspected this tick.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct Examined(usize);

impl Examined {
    /// No target inspected yet.
    pub const fn new() -> Self {
        Self(0)
    }

    /// Count one target and allow it, or refuse once the budget is spent.
    pub fn try_one(&mut self) -> bool {
        if self.0 >= MAX_EXAMINED_PER_TICK {
            return false;
        }
        self.0 += 1;
        true
    }
}

/// The inclusive box of blocks a quarry mines. Upstream's `Area` bounds the
/// frame and the iterator digs its interior; this slice keeps the dig volume
/// itself, so the box is the exact set of targets.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Area {
    pub min: Pos,
    pub max: Pos,
}

/// An area whose minimum bound is above its maximum on one axis.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct AreaError {
    pub min: Pos,
    pub max: Pos,
}

impl std::fmt::Display for AreaError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(
            f,
            "area min {:?} is not at or below max {:?}",
            self.min, self.max
        )
    }
}

impl std::error::Error for AreaError {}

impl Area {
    /// A box from `min` to `max`, both included. Fails when any axis is
    /// inverted (upstream's `Area` constructor does the same).
    pub fn new(min: Pos, max: Pos) -> Result<Self, AreaError> {
        if (0..3).all(|axis| min[axis] <= max[axis]) {
            Ok(Self { min, max })
        } else {
            Err(AreaError { min, max })
        }
    }

    /// The slice's default shaft: a `2 * radius + 1` square below `origin`,
    /// `depth` blocks tall, ending one block under the quarry. Radius and
    /// depth are clamped to `0..=MAX_RADIUS` and `1..=MAX_DEPTH` so the box is
    /// valid and its length cannot overflow.
    pub fn default_at(origin: Pos, radius: i32, depth: i32) -> Self {
        let radius = radius.clamp(0, MAX_RADIUS);
        let depth = depth.clamp(1, MAX_DEPTH);
        Self {
            min: [origin[0] - radius, origin[1] - depth, origin[2] - radius],
            max: [origin[0] + radius, origin[1] - 1, origin[2] + radius],
        }
    }

    /// The number of blocks in the box.
    pub fn len(&self) -> usize {
        let span = |axis: usize| (self.max[axis] - self.min[axis] + 1) as usize;
        span(0) * span(1) * span(2)
    }

    /// A valid [`Area`] always holds at least one block; the method exists so
    /// `len` follows the collection convention and handles a hand-made box.
    pub fn is_empty(&self) -> bool {
        self.len() == 0
    }

    #[allow(dead_code, reason = "pure area API; exercised by the runtime tests")]
    pub fn contains(&self, pos: Pos) -> bool {
        (0..3).all(|axis| self.min[axis] <= pos[axis] && pos[axis] <= self.max[axis])
    }

    /// Whether `pos` is inside the box on X and Z, at any height: upstream
    /// `Area.inAreaXZ` (the pump chain's horizontal bound).
    pub fn contains_xz(&self, pos: Pos) -> bool {
        (self.min[0] <= pos[0] && pos[0] <= self.max[0])
            && (self.min[2] <= pos[2] && pos[2] <= self.max[2])
    }

    /// Whether `pos` lies on the box's XZ perimeter: upstream `Area.isEdge`.
    pub fn is_edge(&self, pos: Pos) -> bool {
        let on_x = pos[0] == self.min[0] || pos[0] == self.max[0];
        let on_z = pos[2] == self.min[2] || pos[2] == self.max[2];
        (on_x && on_z)
            || (on_x && (self.min[2]..=self.max[2]).contains(&pos[2]))
            || (on_z && (self.min[0]..=self.max[0]).contains(&pos[0]))
    }

    /// Target `index` in upstream's serpentine dig order
    /// (`Area.QuarryDigPosIterator`): layers from the top down; within a
    /// layer, columns run from one X edge (chosen by the layer's parity)
    /// to the other, each column walking Z in the direction its column
    /// parity dictates. `None` past the end, which is how the mining tick
    /// knows the work is done.
    pub fn target(&self, index: usize) -> Option<Pos> {
        if index >= self.len() {
            return None;
        }
        let dx = (self.max[0] - self.min[0] + 1) as usize;
        let dz = (self.max[2] - self.min[2] + 1) as usize;
        let per_layer = dx * dz;
        let layer = index / per_layer;
        let within = index % per_layer;
        let y = self.max[1] - layer as i32;
        let even_y = y.rem_euclid(2) == 0;
        let x_start = if even_y { self.min[0] } else { self.max[0] };
        let x_step: i32 = if even_y { 1 } else { -1 };
        let col = (within / dz) as i32;
        let row = (within % dz) as i32;
        let x = x_start + col * x_step;
        let up = (x.rem_euclid(2) == 0) ^ even_y;
        let z = if up {
            self.min[2] + row
        } else {
            self.max[2] - row
        };
        Some([x, y, z])
    }
}

/// Upstream's `markerPlusRange` config default: how far along an axis a
/// marker's link search looks for the next marker.
pub const MARKER_RANGE: i32 = 256;
/// Upstream `Area.assumeY`: a frame shorter than this in Y is extended to it.
pub const FRAME_MIN_Y_DISTANCE: i32 = 4;

/// The dig area inside a marker frame: upstream `Link.area()` (the min/max
/// over the linked marker positions) shrunk by one on X and Z (the dig
/// iterator's interior), with `assumeY` applied to the frame height. A frame
/// narrower than two blocks on X or Z has no interior and yields `None`, as
/// upstream's dig iterator is empty there. Fewer than three distinct corners
/// cannot bound a frame.
///
/// Deviation, recorded with the slice: upstream digs down to the `DigMinY`
/// floor; this port's dig volume is bounded by the frame, the same bounded
/// choice slice 1 makes with its shaft depth, so the dig bottom is the
/// frame's lowest marker layer.
pub fn marker_bounds(corners: &[Pos]) -> Option<Area> {
    let mut distinct: Vec<Pos> = Vec::new();
    for corner in corners {
        if !distinct.contains(corner) {
            distinct.push(*corner);
        }
    }
    if distinct.len() < 3 {
        return None;
    }
    let mut min = distinct[0];
    let mut max = distinct[0];
    for corner in &distinct {
        for axis in 0..3 {
            min[axis] = min[axis].min(corner[axis]);
            max[axis] = max[axis].max(corner[axis]);
        }
    }
    if i64::from(max[0]) - i64::from(min[0]) < 2 || i64::from(max[2]) - i64::from(min[2]) < 2 {
        return None;
    }
    let frame_top = if max[1] - min[1] < FRAME_MIN_Y_DISTANCE {
        min[1] + FRAME_MIN_Y_DISTANCE
    } else {
        max[1]
    };
    Area::new(
        [min[0] + 1, min[1], min[2] + 1],
        [max[0] - 1, frame_top - 1, max[2] - 1],
    )
    .ok()
}

/// Upstream `PowerMap.Default.QUARRY.makeFrame`: FE per frame block placed.
pub const FRAME_COST_PER_BLOCK: i32 = 15;

/// The frame bounds a bounded dig area came from: the dig box expanded by
/// one on X and Z and by one at the top (the dig top is the frame top minus
/// one, from [`marker_bounds`]' assumeY). Marker digs use this; placement
/// digs carry their own frame bounds from [`placement_bounds`] because the
/// dig extends below the frame to the floor.
pub fn frame_bounds_of(dig: &Area) -> Area {
    Area {
        min: [dig.min[0] - 1, dig.min[1], dig.min[2] - 1],
        max: [dig.max[0] + 1, dig.max[1] + 1, dig.max[2] + 1],
    }
}

/// The frame perimeter cells for a frame box: the bottom and top layers are
/// full rectangle perimeters; layers between them carry only the four
/// corners — upstream `Area.quarryFramePosIterator`'s set.
pub fn frame_cells(frame: &Area) -> Vec<Pos> {
    let min = frame.min;
    let max = frame.max;
    let mut cells = Vec::new();
    for y in min[1]..=max[1] {
        if y == min[1] || y == max[1] {
            for x in min[0]..=max[0] {
                cells.push([x, y, min[2]]);
            }
            for z in (min[2] + 1)..=max[2] {
                cells.push([max[0], y, z]);
            }
            for x in (min[0]..max[0]).rev() {
                cells.push([x, y, max[2]]);
            }
            for z in ((min[2] + 1)..max[2]).rev() {
                cells.push([min[0], y, z]);
            }
        } else {
            cells.push([min[0], y, min[2]]);
            cells.push([max[0], y, min[2]]);
            cells.push([max[0], y, max[2]]);
            cells.push([min[0], y, max[2]]);
        }
    }
    cells
}

/// The frame cells still to place: everything except the quarry's own cell
/// and cells already holding frame.
pub fn frame_place_list(cells: &[Pos], quarry: Pos, existing: &[Pos]) -> Vec<Pos> {
    cells
        .iter()
        .copied()
        .filter(|cell| *cell != quarry && !existing.contains(cell))
        .collect()
}

/// The FE a frame build charges: `15` per pending cell, all-or-nothing —
/// `None` (build nothing this tick) when the buffer cannot pay in full.
pub fn frame_charge(energy: i32, pending: &[Pos]) -> Option<i32> {
    let cost = FRAME_COST_PER_BLOCK.checked_mul(pending.len() as i32)?;
    (energy >= cost).then_some(cost)
}

/// A block facing, as the serialized block state names it. Only the four
/// horizontal facings can adopt a marker link.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Facing {
    North,
    South,
    East,
    West,
    Up,
    Down,
}

impl Facing {
    /// The facing a serialized state name (`facing=north`) denotes.
    pub fn from_name(name: &str) -> Option<Self> {
        match name {
            "north" => Some(Self::North),
            "south" => Some(Self::South),
            "east" => Some(Self::East),
            "west" => Some(Self::West),
            "up" => Some(Self::Up),
            "down" => Some(Self::Down),
            _ => None,
        }
    }

    /// The serialized property value this facing is stored as
    /// (`facing=north`), the inverse of [`Facing::from_name`].
    pub const fn name(self) -> &'static str {
        match self {
            Self::North => "north",
            Self::South => "south",
            Self::East => "east",
            Self::West => "west",
            Self::Up => "up",
            Self::Down => "down",
        }
    }

    /// The unit offset to the neighbour this facing names, as the game's
    /// `Direction.normal()`: north is -Z, south +Z, west -X, east +X, down -Y,
    /// up +Y.
    pub const fn offset(self) -> Pos {
        match self {
            Self::North => [0, 0, -1],
            Self::South => [0, 0, 1],
            Self::East => [1, 0, 0],
            Self::West => [-1, 0, 0],
            Self::Up => [0, 1, 0],
            Self::Down => [0, -1, 0],
        }
    }

    /// The neighbour offsets upstream checks at placement, in upstream's
    /// order: opposite, counter-clockwise, clockwise
    /// (`QuarryBlock.setPlacedBy`). `None` for the vertical facings.
    pub const fn adoption_offsets(self) -> Option<[Pos; 3]> {
        Some(match self {
            Self::North => [[0, 0, 1], [-1, 0, 0], [1, 0, 0]],
            Self::South => [[0, 0, -1], [1, 0, 0], [-1, 0, 0]],
            Self::East => [[-1, 0, 0], [0, 0, 1], [0, 0, -1]],
            Self::West => [[1, 0, 0], [0, 0, -1], [0, 0, 1]],
            Self::Up | Self::Down => return None,
        })
    }
}

/// The facing a block takes when a placer places it: upstream
/// `QuarryBlock.getStateForPlacement` sets `facing` to the placer's horizontal
/// direction (`Direction.fromYRot(yaw)`) reversed, so the quarry faces the
/// player; a placer without a direction (a dispenser's context, yaw 0) reads
/// north. Horizontal only: no yaw yields a vertical facing.
pub fn placement_facing(yaw: f32) -> Facing {
    // `Direction.fromYRot` is [south, west, north, east][floor(yaw/90 + 0.5) & 3];
    // the quarry takes its opposite.
    let index = (yaw / 90.0 + 0.5).floor() as i64 & 3;
    match index {
        0 => Facing::North,
        1 => Facing::East,
        2 => Facing::South,
        _ => Facing::West,
    }
}

/// Whether any linked marker sits in one of `quarry`'s adoption cells for
/// `facing`: upstream adopts only from the facing's opposite and side
/// neighbours, never from the cell the quarry faces.
pub fn adoptable_link(quarry: Pos, facing: Facing, link: &[Pos]) -> bool {
    let Some(offsets) = facing.adoption_offsets() else {
        return false;
    };
    offsets
        .iter()
        .any(|o| link.contains(&[quarry[0] + o[0], quarry[1] + o[1], quarry[2] + o[2]]))
}

/// The placement-derived default bounds for a quarry at `pos` facing
/// `facing`: upstream's static area (`QuarryBlock.setPlacedBy` else-branch:
/// base behind the quarry, corners ±5 across and +10 behind, up 4), as
/// `(dig, frame)`. The frame is 11×5×11; the dig interior is its 9×9
/// column from one layer below the frame (`frame.min.y - 1`, upstream's
/// `digFromY` at the default `digFromMaxY=false`) down to `floor_y`
/// (upstream's `DigMinY`: the level's lowest buildable Y + 1, read by the
/// glue from `level.dimension_type().min_y`). A floor above the first dig
/// layer leaves nothing to dig and yields `None`, as do vertical facings.
pub fn placement_bounds(quarry: Pos, facing: Facing, floor_y: i32) -> Option<(Area, Area)> {
    let [opposite, counter_clockwise, clockwise] = facing.adoption_offsets()?;
    let base = [
        quarry[0] + opposite[0],
        quarry[1] + opposite[1],
        quarry[2] + opposite[2],
    ];
    let corner1 = [
        base[0] + clockwise[0] * 5,
        base[1] + 4,
        base[2] + clockwise[2] * 5,
    ];
    let corner2 = [
        base[0] + counter_clockwise[0] * 5 + opposite[0] * 10,
        base[1],
        base[2] + counter_clockwise[2] * 5 + opposite[2] * 10,
    ];
    let frame_min = [
        corner1[0].min(corner2[0]),
        corner1[1].min(corner2[1]),
        corner1[2].min(corner2[2]),
    ];
    let frame_max = [
        corner1[0].max(corner2[0]),
        corner1[1].max(corner2[1]),
        corner1[2].max(corner2[2]),
    ];
    let frame = Area::new(frame_min, frame_max).ok()?;
    let dig_top = frame_min[1] - 1;
    if floor_y > dig_top {
        return None;
    }
    let dig = Area::new(
        [frame_min[0] + 1, floor_y, frame_min[2] + 1],
        [frame_max[0] - 1, dig_top, frame_max[2] - 1],
    )
    .ok()?;
    Some((dig, frame))
}

/// The enchantment levels a quarry breaks with (upstream: the
/// `enchantments` component on the quarry block entity; here: four ints in
/// its saved compound, set by `/quarryplus enchant`).
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct Enchantments {
    pub efficiency: i32,
    pub unbreaking: i32,
    pub fortune: i32,
    pub silk_touch: bool,
}

/// Upstream `PowerMap.Default.QUARRY.breakEfficiencyCoefficient`.
pub const EFFICIENCY_COEFF: f64 = 1.379729661461215;
/// Upstream `PowerMap.Default.QUARRY.breakFortuneCoefficient`.
pub const FORTUNE_COEFF: f64 = 1.5874010519681996;
/// Upstream `PowerMap.Default.QUARRY.breakSilktouchCoefficient`.
pub const SILK_COEFF: f64 = 4.0;

/// The FE a break costs with enchantments: upstream `getBreakEnergy`
/// (`hardness * effCoeff^efficiency / (1 + unbreaking)` times
/// `25 * fortuneCoeff^fortune * silkCoeff^silk`), truncated to whole FE.
/// Levels clamp at zero; the result saturates at `i32::MAX`. `None` for an
/// unbreakable block (negative or infinite hardness); zero hardness and
/// NaN cost nothing, as upstream returns 0 for them.
pub fn break_cost_enchanted(hardness: f32, ench: &Enchantments) -> Option<i32> {
    if hardness.is_nan() || hardness == 0.0 {
        return Some(0);
    }
    if hardness < 0.0 || hardness.is_infinite() {
        return None;
    }
    let base = f64::from(BREAK_BLOCK_BASE)
        * FORTUNE_COEFF.powi(ench.fortune.max(0))
        * if ench.silk_touch { SILK_COEFF } else { 1.0 };
    let coefficient = f64::from(hardness) * EFFICIENCY_COEFF.powi(ench.efficiency.max(0))
        / f64::from(1 + ench.unbreaking.max(0));
    let cost = coefficient * base;
    if cost >= f64::from(i32::MAX) {
        Some(i32::MAX)
    } else {
        Some(cost as i32)
    }
}

/// The energy capacity at an efficiency level: upstream
/// `updateMaxEnergyWithEnchantment` multiplies the plain buffer by
/// `1 + efficiency`.
pub fn capacity_for(efficiency: i32) -> i32 {
    MAX_ENERGY.saturating_mul(efficiency.max(0).saturating_add(1))
}

/// The energy a restored quarry resumes with: the carried amount clamped to
/// the buffer its enchantment levels allow, and never negative. Upstream's
/// capacity is `maxEnergy * (1 + efficiency)`
/// (`QuarryEntity.updateMaxEnergyWithEnchantment`), and a carried save cannot
/// put the machine outside the range a running one keeps.
pub fn restored_energy(carried: i32, efficiency: i32) -> i32 {
    carried.clamp(0, capacity_for(efficiency))
}

/// Upstream `PowerMap.Default.QUARRY.breakBlockFluid`: FE per fluid block the
/// pump removes (or dams at a frame edge).
pub const PUMP_FLUID_COST: i32 = 125;
/// The most fluid cells one pump action drains. Upstream drains the whole
/// connected chain in one action; this cap keeps one tick's work bounded and
/// the rest drains on the next action.
pub const MAX_PUMP_CHAIN: usize = 1024;

/// The fluid cells a pump action would drain and the frame cells it would dam.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct PumpPlan {
    pub chain: Vec<Pos>,
    pub edges: Vec<Pos>,
}

impl PumpPlan {
    /// Build a plan from the chain a pump action drains and the fluid frame
    /// edges found around it: each edge outside the chain, once.
    ///
    /// Upstream drains the chain cell by cell and checks that cell's edges
    /// right after, charging an edge only while it still carries fluid
    /// (`QuarryEntity.removeFluid`). Its `Area.getChainBlocks` returns a
    /// `HashSet`, so an edge that is itself a chain cell is charged once or
    /// twice depending on hash order; the port adopts the deterministic
    /// meaning instead - the chain drains first, so an edge it drains is
    /// never charged or written again. This assumes a chain cell's removal
    /// clears its fluid state, which holds for every `removeFluidAt` branch
    /// at this pin (a replacement to air, or a bucket pickup that
    /// un-waterlogs the block).
    pub fn new(chain: Vec<Pos>, edge_candidates: Vec<Pos>) -> Self {
        let drained: std::collections::HashSet<Pos> = chain.iter().copied().collect();
        let mut seen: std::collections::HashSet<Pos> = std::collections::HashSet::new();
        let mut edges: Vec<Pos> = Vec::new();
        for edge in edge_candidates {
            if !drained.contains(&edge) && seen.insert(edge) {
                edges.push(edge);
            }
        }
        Self { chain, edges }
    }

    /// The FE the action costs: [`PUMP_FLUID_COST`] per drained or dammed
    /// cell, or `None` when the count cannot be a cost. `edges` is the
    /// normalised edge set from [`PumpPlan::new`], so a chain cell is never
    /// counted twice.
    pub fn cost(&self) -> Option<i32> {
        let cells = self.chain.len().checked_add(self.edges.len())?;
        i32::try_from(cells).ok()?.checked_mul(PUMP_FLUID_COST)
    }
}

/// The connected fluid cells from `start`, as upstream `Area.getChainBlocks`:
/// a breadth-first search through fluid cells in the four horizontal
/// directions and up (never down), bounded to `frame`'s XZ and to `max_y`
/// (the level's build top), and capped at [`MAX_PUMP_CHAIN`] cells.
pub fn pump_chain(
    frame: &Area,
    start: Pos,
    max_y: i32,
    is_fluid: impl Fn(Pos) -> bool,
) -> Vec<Pos> {
    const DIRECTIONS: [Pos; 5] = [[0, 0, 1], [0, 0, -1], [1, 0, 0], [-1, 0, 0], [0, 1, 0]];
    let mut counted: Vec<Pos> = Vec::new();
    let mut checked: std::collections::HashSet<Pos> = std::collections::HashSet::new();
    let mut search = vec![start];
    while !search.is_empty() && counted.len() < MAX_PUMP_CHAIN {
        let mut next = Vec::new();
        for pos in search {
            if !checked.insert(pos) {
                continue;
            }
            if !is_fluid(pos) {
                continue;
            }
            counted.push(pos);
            if counted.len() >= MAX_PUMP_CHAIN {
                break;
            }
            for offset in DIRECTIONS {
                let neighbour = [pos[0] + offset[0], pos[1] + offset[1], pos[2] + offset[2]];
                if frame.contains_xz(neighbour)
                    && neighbour[1] <= max_y
                    && !checked.contains(&neighbour)
                {
                    next.push(neighbour);
                }
            }
        }
        search = next;
    }
    counted
}

/// The frame cells around `pos` that upstream `Area.getEdgeForPos` returns:
/// the eight horizontal neighbours of a dig-border cell that lie on
/// `frame`'s XZ perimeter. `frame` is the frame box (the dig box grown by one).
pub fn pump_edges(frame: &Area, pos: Pos) -> Vec<Pos> {
    let on_x = pos[0] == frame.min[0] + 1 || pos[0] == frame.max[0] - 1;
    let on_z = pos[2] == frame.min[2] + 1 || pos[2] == frame.max[2] - 1;
    if !on_x && !on_z {
        return Vec::new();
    }
    [
        [1, 0, 0],
        [-1, 0, 0],
        [0, 0, 1],
        [0, 0, -1],
        [1, 0, 1],
        [-1, 0, 1],
        [-1, 0, -1],
        [1, 0, -1],
    ]
    .iter()
    .map(|offset| [pos[0] + offset[0], pos[1] + offset[1], pos[2] + offset[2]])
    .filter(|neighbour| frame.is_edge(*neighbour))
    .collect()
}

/// The value of one property in a serialized block state
/// (`minecraft:oak_slab[waterlogged=true,type=bottom]`), or `None` when the
/// state carries no such property. The name is matched exactly, so `facing`
/// never matches `horizontal_facing`.
pub fn state_property<'a>(state: &'a str, name: &str) -> Option<&'a str> {
    let properties = state.split_once('[')?.1.strip_suffix(']')?;
    properties.split(',').find_map(|pair| {
        let (key, value) = pair.split_once('=')?;
        (key == name).then_some(value)
    })
}

/// What the pump does to one fluid-bearing cell (upstream `removeFluidAt`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FluidRemoval {
    /// A liquid block: store one bucket of its source fluid, then write the
    /// replacement state (air in the chain, the damming frame at an edge).
    Liquid,
    /// A `BucketPickup` block (a waterlogged one): pick the fluid up with a
    /// bucket; the block stays, un-waterlogged, and no replacement is written.
    Bucket,
    /// Any other fluid-bearing block: write the replacement state.
    Other,
}

/// Classify a fluid-bearing cell from what the port can read of it: a state
/// carrying a `waterlogged` property is a `BucketPickup` (upstream branches on
/// the block class, and a `SimpleWaterloggedBlock` stays one when dry - its
/// pickup then answers nothing and writes nothing), a source fluid elsewhere is
/// a liquid, and anything else only takes the replacement state.
pub fn fluid_removal(state: &str, source: bool) -> FluidRemoval {
    if state_property(state, "waterlogged").is_some() {
        FluidRemoval::Bucket
    } else if source {
        FluidRemoval::Liquid
    } else {
        FluidRemoval::Other
    }
}

/// A mod fluid tank's saved contents: one fluid and its amount in millibuckets
/// (the engine's `fluids` list entry).
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Tank {
    pub fluid: Option<String>,
    pub amount: i32,
}

/// Fill `tank` with `amount` of `fluid` up to `capacity`, answering the
/// millibuckets accepted. A tank holds one fluid at a time, so another fluid
/// is refused.
pub fn fill_tank(tank: &mut Tank, fluid: &str, amount: i32, capacity: i32) -> i32 {
    if amount <= 0 || capacity <= 0 {
        return 0;
    }
    if let Some(held) = &tank.fluid
        && held != fluid
    {
        return 0;
    }
    let accepted = amount.min((capacity - tank.amount).max(0));
    if accepted > 0 {
        tank.fluid = Some(fluid.to_owned());
        tank.amount += accepted;
    }
    accepted
}

/// Take up to `amount` millibuckets out of `tank`, answering what left. A tank
/// never gives more than it holds, and an emptied tank forgets its fluid so
/// another one can fill it.
pub fn drain_tank(tank: &mut Tank, amount: i32) -> i32 {
    let taken = amount.clamp(0, tank.amount.max(0));
    tank.amount -= taken;
    if tank.amount == 0 {
        tank.fluid = None;
    }
    taken
}

// ---- the storage push-out (upstream `MachineStorage.passItems`) ----

/// Upstream `MachineStorage.MAX_TRANSFER`: the most successful pushes one
/// tick intends to make. Upstream's check is `if (count++ > MAX_TRANSFER)`,
/// which applies a sixth transfer before it breaks; the port applies the
/// constant's stated cap of four (the off-by-one is recorded in notes.md).
pub const MAX_TRANSFER: usize = 4;

/// The neighbours upstream tries, in its order
/// (`MachineStorage.passItems`: `{SOUTH, WEST, NORTH, EAST, DOWN, UP}`).
pub const PUSH_FACES: [Facing; 6] = [
    Facing::South,
    Facing::West,
    Facing::North,
    Facing::East,
    Facing::Down,
    Facing::Up,
];

/// One tick's push budget: every successful transfer spends one, and the
/// fourth spends the budget (upstream's `count` against `MAX_TRANSFER`).
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct Transfers {
    done: usize,
}

impl Transfers {
    /// A fresh budget.
    pub const fn new() -> Self {
        Self { done: 0 }
    }

    /// Records one successful push (the caller checks [`Transfers::open`]).
    pub fn record(&mut self) {
        self.done += 1;
    }

    /// The pushes recorded so far.
    pub const fn done(&self) -> usize {
        self.done
    }

    /// Whether the budget still has room for another push.
    pub const fn open(&self) -> bool {
        self.done < MAX_TRANSFER
    }
}

/// Upstream `MachineStorage.cantBeStorage`, for the blocks it names by id:
/// the quarry's frame and the creative generator are never push targets.
/// Air is skipped by the caller's `isAir`; an unreadable neighbour is
/// skipped too.
pub fn push_skips(block: Option<&str>, frame: &str, generator: &str) -> bool {
    block.is_none_or(|id| id == frame || id == generator)
}

/// The saved progress of one quarry: its FE buffer, its position in the dig
/// order, the ticks spent on the current block, and the counters the readout
/// prints. The area itself is kept by the caller (it is a placement fact).
/// A machine placed in the world starts with no FE and at the first target.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct Mining {
    pub energy: i32,
    pub progress: i32,
    pub cursor: usize,
    pub mined: u32,
    pub skipped: u32,
    /// Fluid cells the pump has drained (0 while no pump module is installed).
    pub pumped: u32,
    pub finished: bool,
    /// Left upstream's `WAITING` state (the buffer passed 0.5 % of the
    /// capacity at least once): the block's `working` property mirrors
    /// `started && !finished`, as `QuarryState.isWorking` does.
    pub started: bool,
}

/// What one mining tick did.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Tick {
    /// The progress advanced; nothing was broken.
    Working,
    /// The block at `pos` should be destroyed and its drops stored.
    Broke { pos: Pos, cost: i32 },
    /// The target cannot be broken (air, a fluid, unbreakable): skip it.
    Skipped,
    /// The buffer is below the break cost; wait without losing progress.
    NoEnergy,
    /// Every target has been visited.
    Done,
}

/// Upstream `QuarryEntity.waiting()`'s start threshold: the buffer must exceed
/// `getMaxEnergy() / 200` (0.5 % of the capacity) before `WAITING` ends.
pub fn start_threshold(capacity: i32) -> i32 {
    capacity.max(0) / 200
}

/// Whether the quarry's block state should read `working`: upstream
/// `QuarryState.isWorking` - the machine has left `WAITING` and the area is not
/// finished. An active dig keeps working while it waits for FE, because
/// `serverTick` returns before changing the state when `hasEnoughEnergy` is
/// false; `FINISHED` (and the placement `WAITING`) are the non-working states.
pub fn working_state(machine: &Mining) -> bool {
    machine.started && !machine.finished
}

/// Leave upstream's `WAITING` state once the buffer passes [`start_threshold`]
/// (`QuarryEntity.waiting`); the flag is kept for the rest of the dig and
/// saved with it.
pub fn mark_started(machine: &mut Mining, capacity: i32) {
    if !machine.finished && machine.energy > start_threshold(capacity) {
        machine.started = true;
    }
}

/// One tick: advance a target by one tick of progress, spend the FE and
/// report the block to break. `cost` is the target's [`break_cost`], or
/// `None` when the caller wants it skipped.
pub fn tick(machine: &mut Mining, area: &Area, cost: Option<i32>) -> Tick {
    if machine.finished {
        return Tick::Done;
    }
    let Some(pos) = area.target(machine.cursor) else {
        machine.finished = true;
        return Tick::Done;
    };
    let Some(cost) = cost else {
        machine.cursor += 1;
        machine.progress = 0;
        machine.skipped += 1;
        if machine.cursor >= area.len() {
            machine.finished = true;
        }
        return Tick::Skipped;
    };
    if machine.progress + 1 < MINE_TICKS {
        machine.progress += 1;
        return Tick::Working;
    }
    if machine.energy < cost {
        return Tick::NoEnergy;
    }
    machine.energy -= cost;
    machine.progress = 0;
    machine.cursor += 1;
    machine.mined += 1;
    if machine.cursor >= area.len() {
        machine.finished = true;
    }
    Tick::Broke { pos, cost }
}

/// One pump action: pay the plan's FE, advance past the target and count the
/// drained cells. `None` when the buffer cannot pay (upstream force-charges
/// into the negative; this port waits), leaving the machine untouched.
pub fn pump(machine: &mut Mining, area: &Area, plan: &PumpPlan) -> Option<i32> {
    if machine.finished {
        return None;
    }
    let cost = plan.cost()?;
    if machine.energy < cost {
        return None;
    }
    machine.energy -= cost;
    machine.progress = 0;
    machine.cursor += 1;
    machine.pumped = machine
        .pumped
        .saturating_add(u32::try_from(plan.chain.len()).unwrap_or(u32::MAX));
    if machine.cursor >= area.len() {
        machine.finished = true;
    }
    Some(cost)
}

/// Upstream `PowerMap.getBreakEnergy`'s unbreakable branch multiplies the base
/// break cost by this factor: `200 * breakBlockBase * (efficiency + 1)`.
pub const BEDROCK_BREAK_FACTOR: i32 = 200;

/// The FE one bedrock removal costs with the bedrock module: upstream's
/// unbreakable branch, `200 * breakBlockBase * (efficiency + 1)`. Unbreaking,
/// fortune and silk touch do not enter it.
pub fn bedrock_cost(efficiency: i32) -> i32 {
    BEDROCK_BREAK_FACTOR
        .saturating_mul(BREAK_BLOCK_BASE)
        .saturating_mul(efficiency.max(0).saturating_add(1))
}

/// Whether the bedrock module may remove bedrock at `y` (upstream
/// `QuarryEntity.breakBlockModuleOverride`): only the five layers above the
/// world bottom, and in the Nether (the default config removes no top bedrock)
/// only between Y 122 and 127.
pub fn bedrock_removable(y: i32, min_y: i32, dimension_id: &str) -> bool {
    if y <= min_y || y >= min_y.saturating_add(5) {
        return false;
    }
    if dimension_id == "minecraft:the_nether" {
        return y > 122 && y < 127;
    }
    true
}

/// One bedrock-removal action: pay the module's FE, advance past the target and
/// count it mined. `None` when the buffer cannot pay (upstream force-charges
/// into the negative; this port waits), leaving the machine untouched.
pub fn remove_bedrock(machine: &mut Mining, area: &Area, cost: i32) -> Option<i32> {
    if machine.finished {
        return None;
    }
    if machine.energy < cost {
        return None;
    }
    machine.energy -= cost;
    machine.progress = 0;
    machine.cursor += 1;
    machine.mined = machine.mined.saturating_add(1);
    if machine.cursor >= area.len() {
        machine.finished = true;
    }
    Some(cost)
}

/// The largest stack a module item can have (vanilla's 64): the repeat command
/// clamps to it, so one tick runs at most 65 actions.
pub const MAX_REPEAT_STACK: i32 = 64;

/// Upstream `QuarryEntity.repeatCount()`:
/// `RepeatTickModuleItem.stackSize() + 1` state-machine actions per tick. No
/// module (stack 0) is the plain single action.
pub fn repeat_count(stack_size: i32) -> i32 {
    stack_size.clamp(0, MAX_REPEAT_STACK).saturating_add(1)
}

/// The repeat-tick module's action budget for one tick, spent one per
/// productive action (break, pump, bedrock removal) and never past the dig's
/// end: upstream loops its whole state machine `repeatCount()` times, and
/// `Area::target` is `None` once the cursor passes `area.len()`, so a repeat
/// cannot overrun a finished area.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Repeats {
    left: i32,
}

impl Repeats {
    /// The extra actions after the first one: `repeatCount - 1` (0 is the
    /// plain one-action tick).
    pub fn new(stack_size: i32) -> Self {
        Self {
            left: repeat_count(stack_size) - 1,
        }
    }

    /// Take one action when the budget allows and `area` still has a target at
    /// `cursor`; `false` ends the tick's repeat loop.
    pub fn take(&mut self, area: &Area, cursor: usize) -> bool {
        if self.left <= 0 || area.target(cursor).is_none() {
            return false;
        }
        self.left -= 1;
        true
    }
}

/// The filter module's item list: drops whose item id is listed are voided
/// after the break (upstream `FilterModuleItem`'s item-key set, converted by
/// `ItemConverter.ToEmptyConverter`). Upstream's module item holds the list in
/// a component and installs it through the module inventory; this port has
/// neither, so `/quarryplus filter` writes it into the block entity's saved
/// compound - recorded deviation.
pub const MAX_FILTER_ITEMS: usize = 18;

/// One filter module's state: at most [`MAX_FILTER_ITEMS`] distinct item ids,
/// in insertion order.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Filter {
    ids: Vec<String>,
}

impl Filter {
    /// A filter from item ids: duplicates collapse and entries past the cap
    /// are dropped.
    pub fn new<I, S>(ids: I) -> Self
    where
        I: IntoIterator<Item = S>,
        S: Into<String>,
    {
        let mut filter = Self::default();
        for id in ids {
            let id = id.into();
            filter.push(&id);
        }
        filter
    }

    /// Add `id` when it is absent and there is room; `false` when refused.
    fn push(&mut self, id: &str) -> bool {
        if self.contains(id) || self.ids.len() >= MAX_FILTER_ITEMS {
            return false;
        }
        self.ids.push(id.to_owned());
        true
    }

    /// The ids the filter holds, in insertion order.
    pub fn ids(&self) -> &[String] {
        &self.ids
    }

    pub fn len(&self) -> usize {
        self.ids.len()
    }

    pub fn is_empty(&self) -> bool {
        self.ids.is_empty()
    }

    pub fn contains(&self, id: &str) -> bool {
        self.ids.iter().any(|held| held == id)
    }

    /// Upstream's GUI adds an item to the set and refuses a duplicate. The
    /// command surface toggles instead: add when absent (unless the filter is
    /// full), remove when present. Returns whether `id` is held afterwards.
    pub fn toggle(&mut self, id: &str) -> bool {
        if let Some(index) = self.ids.iter().position(|held| held == id) {
            self.ids.remove(index);
            return false;
        }
        self.push(id);
        self.contains(id)
    }

    /// Whether a drop with this item id is kept: upstream's
    /// `ToEmptyConverter` voids exactly the listed items.
    pub fn keeps(&self, id: &str) -> bool {
        !self.contains(id)
    }
}

/// One experience orb as the sweep counts it: the SDK `ExperienceOrb`'s value
/// and count (a merged orb holds `count` orbs each worth `value`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Orb {
    pub value: i32,
    pub count: u32,
}

/// Whether a target is one of upstream's orb-sweep positions: `QuarryEntity`
/// sweeps experience only when `x % 3 == 0 && z % 3 == 0`.
pub fn sweep_position(pos: Pos) -> bool {
    pos[0].rem_euclid(3) == 0 && pos[2].rem_euclid(3) == 0
}

/// Whether the gather-drops branch runs at a target: upstream's
/// `hasEnoughEnergy` gate (`enabled && energy > 0`; the port has no redstone
/// control, so enabled is always true) sits before the state machine, and the
/// branch itself checks the x/z multiples of 3.
pub fn sweeps(energy: i32, pos: Pos) -> bool {
    energy > 0 && sweep_position(pos)
}

/// The points one orb is worth: `value` once per merged orb (`count`), which
/// is what picking it up gives. Upstream sums `getValue()` only.
pub fn orb_points(orb: Orb) -> i64 {
    i64::from(orb.value) * i64::from(orb.count)
}

/// The points a sweep collects: every orb's worth, summed.
pub fn sweep_points(orbs: &[Orb]) -> i64 {
    orbs.iter().copied().map(orb_points).sum()
}

/// Add swept points to a quarry's stored experience: saturating at
/// `i32::MAX`, never negative.
pub fn add_exp(stored: i32, points: i64) -> i32 {
    i64::from(stored)
        .saturating_add(points)
        .clamp(0, i64::from(i32::MAX)) as i32
}

/// One item stack as the drop plan counts it (no components: the support
/// copies the original `ItemStack` into an empty slot and only merges equal
/// ids, damage and components).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Stack {
    pub item: String,
    pub count: u32,
    pub damage: u32,
}

impl Stack {
    pub fn new(item: &str, count: u32, damage: u32) -> Self {
        Self {
            item: item.to_owned(),
            count,
            damage,
        }
    }
}

/// Where a drop goes: `(slot, amount)` pairs in order, merging into equal
/// partial stacks first and then filling empty slots, at most `max_stack` in
/// each. What the plan does not place is the overflow (the inventory is
/// full); the caller keeps it out of the slots.
pub fn drop_plan(slots: &[Option<Stack>], drop: &Stack, max_stack: u32) -> Vec<(usize, u32)> {
    if drop.count == 0 || max_stack == 0 {
        return Vec::new();
    }
    let mut remaining = drop.count;
    let mut plan = Vec::new();
    for (slot, existing) in slots.iter().enumerate() {
        if remaining == 0 {
            break;
        }
        if let Some(existing) = existing
            && existing.item == drop.item
            && existing.damage == drop.damage
            && existing.count < max_stack
        {
            let put = (max_stack - existing.count).min(remaining);
            if put > 0 {
                plan.push((slot, put));
                remaining -= put;
            }
        }
    }
    for (slot, existing) in slots.iter().enumerate() {
        if remaining == 0 {
            break;
        }
        if existing.is_none() {
            let put = max_stack.min(remaining);
            plan.push((slot, put));
            remaining -= put;
        }
    }
    plan
}

/// Whether the whole drop fits the slots: the drop plan places every item, so
/// a sweep may store it and then remove its source. A partial plan means a full
/// inventory; the source stays in the world instead of losing the overflow
/// (upstream's `MachineStorage` is unbounded - recorded deviation).
pub fn stores_whole(slots: &[Option<Stack>], drop: &Stack, max_stack: u32) -> bool {
    drop.count > 0
        && drop_plan(slots, drop, max_stack)
            .iter()
            .map(|&(_, amount)| amount)
            .sum::<u32>()
            == drop.count
}

/// One stack a chest-minecart sweep would move, with the item's own stack
/// limit (the limit is per item, so a cart of mixed items cannot share one).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SweepDrop {
    pub stack: Stack,
    pub max_stack: u32,
}

/// Whether the chest-minecart sweep runs at a target: upstream's gather-drops
/// branch (x/z multiples of 3, while the quarry has FE) and the
/// `removeMinecartWithChest` config it checks (`shouldRemoveMinecarts`, default
/// true; this port has no config file, so `/quarryplus minecart` sets the flag).
pub fn removes_minecarts(energy: i32, pos: Pos, enabled: bool) -> bool {
    enabled && sweeps(energy, pos)
}

/// The slots after storing one cart's whole contents, or `None` when any stack
/// does not fit whole: a cart moves wholly or stays wholly. Upstream's storage
/// is unbounded, so it always stores and kills; these nine slots are not, and
/// leaving the cart keeps its contents instead of losing the overflow
/// (recorded deviation, the item-entity sweep's rule). Stacks the filter voids
/// are not passed here: they take no room.
pub fn minecart_plan(slots: &[Option<Stack>], drops: &[SweepDrop]) -> Option<Vec<Option<Stack>>> {
    let mut current = slots.to_vec();
    for drop in drops {
        if !stores_whole(&current, &drop.stack, drop.max_stack) {
            return None;
        }
        for (slot, amount) in drop_plan(&current, &drop.stack, drop.max_stack) {
            let Some(entry) = current.get_mut(slot) else {
                continue;
            };
            match entry {
                Some(existing) => existing.count = existing.count.saturating_add(amount),
                None => {
                    *entry = Some(Stack {
                        count: amount,
                        ..drop.stack.clone()
                    });
                }
            }
        }
    }
    Some(current)
}

// ---- the quarry's own menu screen (upstream's GeneralScreenHandler) ----

/// The screen panel's width: upstream `ModuleScreen` draws
/// `textures/gui/quarry_module.png`, a vanilla-shaped container panel 176
/// wide.
pub const SCREEN_WIDTH: f32 = 176.0;
/// The panel's height: the player inventory at y 84 (three rows 18 apart)
/// and the hotbar 58 below it, as every 166-tall container screen.
pub const SCREEN_HEIGHT: f32 = 166.0;
/// The player inventory's left column and first row on the screen
/// (upstream `ModuleContainer`: `8 + v * 18`, `84 + h * 18`).
pub const SCREEN_INVENTORY_X: f32 = 8.0;
pub const SCREEN_INVENTORY_Y: f32 = 84.0;
/// The machine slots' grid width: upstream `ModuleContainer` lays slot `i`
/// at `44 + (i % 5) * 18, 27 + (i / 5) * 18`.
pub const SCREEN_SLOT_COLUMNS: usize = 5;
/// The machine slots the screen places (this port's nine-slot container).
pub const SCREEN_SLOTS: usize = 9;

/// Where the quarry's own screen shows machine slot `index`, or `None` past
/// the nine slots: upstream `ModuleContainer`'s slot grid, applied to this
/// port's nine storage slots.
pub fn screen_slot(index: usize) -> Option<[f32; 2]> {
    if index >= SCREEN_SLOTS {
        return None;
    }
    Some([
        44.0 + (index % SCREEN_SLOT_COLUMNS) as f32 * 18.0,
        27.0 + (index / SCREEN_SLOT_COLUMNS) as f32 * 18.0,
    ])
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_default_area_is_three_by_three_by_depth() {
        let area = Area::default_at([10, 100, -4], DEFAULT_RADIUS, DEFAULT_DEPTH);
        assert_eq!(area.len(), 3 * 3 * DEFAULT_DEPTH as usize);
        assert_eq!(area.min, [9, 100 - DEFAULT_DEPTH, -5]);
        assert_eq!(area.max, [11, 99, -3]);
        assert!(area.contains([9, 92, -5]));
        assert!(
            !area.contains([10, 100, -4]),
            "the quarry itself is not dug"
        );
        assert!(!area.contains([12, 99, -4]), "outside the radius");
    }

    #[test]
    fn the_default_area_clamps_its_size() {
        let area = Area::default_at([0, 100, 0], i32::MAX, i32::MAX);
        assert_eq!(area.max[0] - area.min[0] + 1, 2 * MAX_RADIUS + 1);
        assert_eq!(area.max[2] - area.min[2] + 1, 2 * MAX_RADIUS + 1);
        assert_eq!(area.max[1] - area.min[1] + 1, MAX_DEPTH);
    }

    #[test]
    fn marker_bounds_derives_the_dig_interior_of_the_frame() {
        let corners = [[0, 10, 0], [4, 10, 0], [0, 10, 4], [4, 10, 4]];
        let area = marker_bounds(&corners).expect("a four-corner frame has an interior");
        assert_eq!(area.min, [1, 10, 1]);
        // assumeY extends the one-layer frame to minY+4, so the dig top is 13.
        assert_eq!(area.max, [3, 13, 3]);
        assert_eq!(area.len(), 3 * 4 * 3);
        assert!(area.contains([1, 13, 1]));
        assert!(
            !area.contains([0, 10, 0]),
            "the marker corner itself is not dug"
        );
        assert!(!area.contains([4, 12, 4]), "the frame shell is not dug");
    }

    #[test]
    fn marker_bounds_needs_three_corners_and_an_interior_span() {
        assert_eq!(marker_bounds(&[]), None);
        assert_eq!(marker_bounds(&[[0, 10, 0], [4, 10, 4]]), None);
        // Span of one in X leaves no interior column.
        assert_eq!(marker_bounds(&[[0, 10, 0], [1, 10, 0], [0, 10, 3]]), None);
        // Span of one in Z leaves no interior row.
        assert_eq!(marker_bounds(&[[0, 10, 0], [3, 10, 0], [0, 10, 1]]), None);
        // Duplicates do not count as corners.
        let dup = [[0, 10, 0], [0, 10, 0], [3, 10, 0], [0, 10, 3]];
        let area = marker_bounds(&dup).expect("three distinct corners suffice");
        assert_eq!(area.min, [1, 10, 1]);
        assert_eq!(area.max, [2, 13, 2]);
    }

    #[test]
    fn marker_bounds_extends_short_frames_in_y_and_keeps_tall_ones() {
        let short = [[0, 10, 0], [3, 12, 0], [0, 10, 3]];
        let area = marker_bounds(&short).expect("a short frame still bounds a dig area");
        assert_eq!(area.min[1], 10);
        assert_eq!(
            area.max[1], 13,
            "distanceY 2 is extended to 4, dig top is one below"
        );
        let tall = [[0, 10, 0], [3, 20, 0], [0, 10, 3]];
        let area = marker_bounds(&tall).expect("a tall frame keeps its height");
        assert_eq!(area.max[1], 19);
    }

    #[test]
    fn north_facing_adoption_cells_are_opposite_counter_clockwise_clockwise() {
        assert_eq!(
            Facing::North.adoption_offsets(),
            Some([[0, 0, 1], [-1, 0, 0], [1, 0, 0]])
        );
        assert_eq!(
            Facing::South.adoption_offsets(),
            Some([[0, 0, -1], [1, 0, 0], [-1, 0, 0]])
        );
        assert_eq!(
            Facing::East.adoption_offsets(),
            Some([[-1, 0, 0], [0, 0, 1], [0, 0, -1]])
        );
        assert_eq!(
            Facing::West.adoption_offsets(),
            Some([[1, 0, 0], [0, 0, -1], [0, 0, 1]])
        );
        assert_eq!(Facing::Up.adoption_offsets(), None);
        assert_eq!(Facing::Down.adoption_offsets(), None);
    }

    #[test]
    fn adoption_needs_a_linked_marker_in_a_facing_cell() {
        let quarry = [29, 100, -2];
        // East cell: the clockwise neighbour for a north-facing quarry.
        assert!(adoptable_link(quarry, Facing::North, &[[30, 100, -2]]));
        // South (opposite) and West (counter-clockwise) cells adopt too.
        assert!(adoptable_link(quarry, Facing::North, &[[29, 100, -1]]));
        assert!(adoptable_link(quarry, Facing::North, &[[28, 100, -2]]));
        // The north cell is the quarry's own facing side: upstream never
        // adopts from there, and an empty or far link never adopts.
        assert!(!adoptable_link(quarry, Facing::North, &[[29, 100, -3]]));
        assert!(!adoptable_link(quarry, Facing::North, &[[40, 100, -2]]));
        assert!(!adoptable_link(quarry, Facing::North, &[]));
        assert!(!adoptable_link(
            quarry,
            Facing::Up,
            &[[30, 100, -2], [29, 101, -2]]
        ));
    }

    #[test]
    fn facing_names_parse_and_unknown_names_do_not() {
        assert_eq!(Facing::from_name("north"), Some(Facing::North));
        assert_eq!(Facing::from_name("south"), Some(Facing::South));
        assert_eq!(Facing::from_name("east"), Some(Facing::East));
        assert_eq!(Facing::from_name("west"), Some(Facing::West));
        assert_eq!(Facing::from_name("up"), Some(Facing::Up));
        assert_eq!(Facing::from_name("down"), Some(Facing::Down));
        assert_eq!(Facing::from_name("sideways"), None);
        for facing in [
            Facing::North,
            Facing::South,
            Facing::East,
            Facing::West,
            Facing::Up,
            Facing::Down,
        ] {
            assert_eq!(
                Facing::from_name(facing.name()),
                Some(facing),
                "every facing serializes to a name it parses back"
            );
        }
    }

    #[test]
    fn a_placed_quarry_faces_the_placer() {
        // Upstream `QuarryBlock.getStateForPlacement`: the quarry faces the
        // placer, the opposite of `Direction.fromYRot(yaw)` - looking south
        // faces north, west east, north south, east west.
        assert_eq!(placement_facing(0.0), Facing::North);
        assert_eq!(placement_facing(90.0), Facing::East);
        assert_eq!(placement_facing(180.0), Facing::South);
        assert_eq!(placement_facing(270.0), Facing::West);
        // Quadrants round at vanilla's +45 degree edges and wrap below zero
        // (`floor(yaw / 90 + 0.5) & 3` over [south, west, north, east]).
        assert_eq!(placement_facing(44.9), Facing::North);
        assert_eq!(placement_facing(45.0), Facing::East);
        assert_eq!(placement_facing(134.9), Facing::East);
        assert_eq!(placement_facing(135.0), Facing::South);
        assert_eq!(placement_facing(-90.0), Facing::West);
        assert_eq!(placement_facing(359.0), Facing::North);
        // A quarry is always placed flat: no yaw yields a vertical facing.
        for yaw in [0.0, 90.0, 180.0, 270.0, -450.0, 720.0] {
            assert!(matches!(
                placement_facing(yaw),
                Facing::North | Facing::South | Facing::East | Facing::West
            ));
        }
    }

    #[test]
    fn the_marker_refund_merges_like_any_drop() {
        let slots = vec![Some(Stack::new("quarryplus:marker", 60, 0)), None];
        let refund = Stack::new("quarryplus:marker", 4, 0);
        assert_eq!(drop_plan(&slots, &refund, 64), vec![(0, 4)]);
        let full = vec![Some(Stack::new("quarryplus:marker", 64, 0))];
        assert_eq!(drop_plan(&full, &refund, 64), Vec::new());
    }

    #[test]
    fn frame_cells_are_the_perimeter_layers_and_corner_columns() {
        let frame = Area::new([46, 100, -2], [50, 104, 2]).expect("a valid frame area");
        let cells = frame_cells(&frame);
        // Frame [46,100,-2]..[50,104,2]: two full perimeters of 16 plus
        // three corner-only layers of 4.
        assert_eq!(cells.len(), 44);
        let unique: std::collections::HashSet<Pos> = cells.iter().copied().collect();
        assert_eq!(unique.len(), 44, "no cell twice");
        assert!(unique.contains(&[46, 100, -2]), "bottom corner");
        assert!(unique.contains(&[50, 104, 2]), "top corner");
        assert!(unique.contains(&[48, 100, -2]), "bottom edge midpoint");
        assert!(unique.contains(&[46, 102, -2]), "middle corner column");
        assert!(
            !unique.contains(&[48, 102, 0]),
            "the dig interior is not frame"
        );
        assert!(!unique.contains(&[45, 100, -2]), "outside the frame");
        assert_eq!(cells[0], [46, 100, -2]);
        assert_eq!(*cells.last().expect("cells"), [46, 104, -1]);
    }

    #[test]
    fn frame_place_list_skips_the_quarry_and_existing_frame() {
        let frame = Area::new([46, 100, -2], [50, 104, 2]).expect("a valid frame area");
        let cells = frame_cells(&frame);
        let quarry = [46, 100, -2];
        let existing = [[48, 100, -2]];
        let pending = frame_place_list(&cells, quarry, &existing);
        assert_eq!(pending.len(), 42);
        assert!(!pending.contains(&quarry));
        assert!(!pending.contains(&[48, 100, -2]));
    }

    #[test]
    fn frame_charges_all_or_nothing_at_fifteen_fe_per_cell() {
        assert_eq!(FRAME_COST_PER_BLOCK, 15);
        let pending: Vec<Pos> = (0..44).map(|i| [i, 100, 0]).collect();
        assert_eq!(frame_charge(0, &pending), None, "no FE builds none");
        assert_eq!(frame_charge(659, &pending), None);
        assert_eq!(frame_charge(660, &pending), Some(660));
        assert_eq!(frame_charge(0, &[]), Some(0));
    }

    #[test]
    fn placement_bounds_north_is_the_11x5x11_frame_with_9x9_interior() {
        let (dig, frame) = placement_bounds([60, 100, 0], Facing::North, -63)
            .expect("a north quarry bounds an area");
        assert_eq!(frame.min, [55, 100, 1]);
        assert_eq!(frame.max, [65, 104, 11]);
        assert_eq!(dig.min, [56, -63, 2]);
        assert_eq!(dig.max, [64, 99, 10]);
        assert_eq!(dig.len(), 9 * 163 * 9);
        assert!(dig.contains([60, -63, 6]), "the floor layer is dug");
        assert!(!dig.contains([60, -64, 6]), "below the floor is not dug");
        assert!(!dig.contains([60, 100, 6]), "the frame layer is not dug");
        assert_eq!(frame_cells(&frame).len(), 92);
    }

    #[test]
    fn placement_bounds_rotate_with_facing() {
        let (dig, frame) = placement_bounds([60, 100, 0], Facing::South, -63)
            .expect("a south quarry bounds an area");
        assert_eq!(frame.min, [55, 100, -11]);
        assert_eq!(frame.max, [65, 104, -1]);
        assert_eq!(dig.len(), 9 * 163 * 9);
        let (dig, frame) = placement_bounds([60, 100, 0], Facing::East, -63)
            .expect("an east quarry bounds an area");
        assert_eq!(frame.min, [49, 100, -5]);
        assert_eq!(frame.max, [59, 104, 5]);
        assert_eq!(dig.len(), 9 * 163 * 9);
        let (dig, frame) = placement_bounds([60, 100, 0], Facing::West, -63)
            .expect("a west quarry bounds an area");
        assert_eq!(frame.min, [61, 100, -5]);
        assert_eq!(frame.max, [71, 104, 5]);
        assert_eq!(dig.len(), 9 * 163 * 9);
        assert_eq!(placement_bounds([60, 100, 0], Facing::Up, -63), None);
        assert_eq!(placement_bounds([60, 100, 0], Facing::Down, -63), None);
    }

    #[test]
    fn an_area_rejects_inverted_bounds() {
        assert!(Area::new([1, 0, 0], [0, 0, 0]).is_err());
        assert!(Area::new([0, 1, 0], [0, 0, 0]).is_err());
        assert!(Area::new([0, 0, 1], [0, 0, 0]).is_err());
        assert!(Area::new([0, 0, 0], [0, 0, 0]).is_ok());
    }

    #[test]
    fn targets_serpentine_per_layer_from_the_top() {
        let area = Area::new([0, 0, 0], [1, 1, 1]).expect("a valid area");
        let got: Vec<[i32; 3]> = (0..area.len()).filter_map(|i| area.target(i)).collect();
        assert_eq!(
            got,
            vec![
                [1, 1, 1],
                [1, 1, 0],
                [0, 1, 0],
                [0, 1, 1],
                [0, 0, 1],
                [0, 0, 0],
                [1, 0, 0],
                [1, 0, 1],
            ]
        );
        assert_eq!(area.target(area.len()), None);
    }

    #[test]
    fn serpentine_starts_at_the_far_corner_on_odd_negative_layers() {
        let area = Area::new([56, -63, 2], [64, -63, 10]).expect("a valid area");
        assert_eq!(area.target(0), Some([64, -63, 2]));
        assert_eq!(area.target(1), Some([64, -63, 3]));
        assert_eq!(area.target(80), Some([56, -63, 10]));
    }

    #[test]
    fn every_target_is_unique_and_inside_the_area() {
        let area = Area::default_at([3, 64, 3], 1, 3);
        let mut seen = std::collections::HashSet::new();
        for index in 0..area.len() {
            let pos = area.target(index).expect("a target for every index");
            assert!(area.contains(pos), "{pos:?} is not inside the area");
            assert!(seen.insert(pos), "{pos:?} is visited twice");
        }
        assert_eq!(seen.len(), area.len());
    }

    #[test]
    fn break_costs_follow_the_no_enchantment_formula() {
        let plain = Enchantments::default();
        assert_eq!(break_cost_enchanted(1.5, &plain), Some(37));
        assert_eq!(break_cost_enchanted(3.0, &plain), Some(75));
        assert_eq!(break_cost_enchanted(0.0, &plain), Some(0));
        assert_eq!(break_cost_enchanted(f32::NAN, &plain), Some(0));
        assert_eq!(break_cost_enchanted(-1.0, &plain), None);
        assert_eq!(break_cost_enchanted(f32::INFINITY, &plain), None);
        assert_eq!(break_cost_enchanted(f32::NEG_INFINITY, &plain), None);
    }

    #[test]
    fn enchanted_costs_match_the_upstream_coefficients() {
        let stone = 1.5;
        let plain = Enchantments::default();
        assert_eq!(break_cost_enchanted(stone, &plain), Some(37));
        let eff5 = Enchantments {
            efficiency: 5,
            ..plain
        };
        assert_eq!(break_cost_enchanted(stone, &eff5), Some(187));
        let unb3 = Enchantments {
            unbreaking: 3,
            ..plain
        };
        assert_eq!(break_cost_enchanted(stone, &unb3), Some(9));
        let fort3 = Enchantments {
            fortune: 3,
            ..plain
        };
        assert_eq!(break_cost_enchanted(stone, &fort3), Some(150));
        let silk = Enchantments {
            silk_touch: true,
            ..plain
        };
        assert_eq!(break_cost_enchanted(stone, &silk), Some(150));
        let combined = Enchantments {
            efficiency: 5,
            unbreaking: 3,
            fortune: 3,
            silk_touch: false,
        };
        assert_eq!(break_cost_enchanted(stone, &combined), Some(187));
    }

    #[test]
    fn enchanted_cost_edges_clamp_and_saturate() {
        let plain = Enchantments::default();
        assert_eq!(break_cost_enchanted(f32::NAN, &plain), Some(0));
        assert_eq!(break_cost_enchanted(0.0, &plain), Some(0));
        assert_eq!(break_cost_enchanted(-1.0, &plain), None);
        assert_eq!(break_cost_enchanted(f32::INFINITY, &plain), None);
        let negative = Enchantments {
            efficiency: -2,
            unbreaking: -1,
            fortune: -1,
            silk_touch: false,
        };
        assert_eq!(break_cost_enchanted(1.5, &negative), Some(37));
        let huge = Enchantments {
            efficiency: 1000,
            ..plain
        };
        assert_eq!(break_cost_enchanted(1.5, &huge), Some(i32::MAX));
    }

    #[test]
    fn a_restored_buffer_is_clamped_to_what_its_enchantments_allow() {
        // The plain buffer is 10,000 FE; efficiency 5 multiplies it to 60,000
        // (upstream updateMaxEnergyWithEnchantment), so a carried amount over
        // either capacity is cut and a negative one reads as none.
        assert_eq!(restored_energy(5_000, 0), 5_000);
        assert_eq!(restored_energy(12_000, 0), MAX_ENERGY);
        assert_eq!(restored_energy(-3, 0), 0);
        assert_eq!(restored_energy(50_000, 5), 50_000);
        assert_eq!(restored_energy(70_000, 5), 60_000);
        assert_eq!(restored_energy(60_001, 5), 60_000);
    }

    #[test]
    fn capacity_multiplies_by_one_plus_efficiency() {
        assert_eq!(capacity_for(0), 10_000);
        assert_eq!(capacity_for(5), 60_000);
        assert_eq!(capacity_for(-3), 10_000);
        assert_eq!(capacity_for(i32::MAX), i32::MAX);
    }

    #[test]
    fn mining_takes_four_ticks_and_charges_the_break() {
        let area = Area::new([0, 0, 0], [0, 0, 0]).expect("a valid area");
        let mut machine = Mining {
            energy: MAX_ENERGY,
            ..Mining::default()
        };
        assert_eq!(tick(&mut machine, &area, Some(37)), Tick::Working);
        assert_eq!(tick(&mut machine, &area, Some(37)), Tick::Working);
        assert_eq!(tick(&mut machine, &area, Some(37)), Tick::Working);
        assert_eq!(machine.progress, MINE_TICKS - 1);
        assert_eq!(machine.energy, MAX_ENERGY);
        assert_eq!(
            tick(&mut machine, &area, Some(37)),
            Tick::Broke {
                pos: [0, 0, 0],
                cost: 37
            }
        );
        assert_eq!(machine.energy, MAX_ENERGY - 37);
        assert_eq!(machine.mined, 1);
        assert!(machine.finished);
        assert_eq!(tick(&mut machine, &area, Some(37)), Tick::Done);
    }

    #[test]
    fn mining_waits_without_energy_then_breaks_when_fed() {
        let area = Area::new([0, 0, 0], [0, 0, 0]).expect("a valid area");
        let mut machine = Mining {
            energy: 10,
            ..Mining::default()
        };
        for _ in 0..MINE_TICKS - 1 {
            assert_eq!(tick(&mut machine, &area, Some(37)), Tick::Working);
        }
        assert_eq!(tick(&mut machine, &area, Some(37)), Tick::NoEnergy);
        assert_eq!(machine.progress, MINE_TICKS - 1);
        assert_eq!(machine.energy, 10);
        machine.energy = 50;
        assert_eq!(
            tick(&mut machine, &area, Some(37)),
            Tick::Broke {
                pos: [0, 0, 0],
                cost: 37
            }
        );
        assert_eq!(machine.energy, 13);
    }

    #[test]
    fn unbreakable_or_empty_targets_are_skipped() {
        let area = Area::new([0, 0, 0], [1, 0, 0]).expect("a valid area");
        let mut machine = Mining::default();
        assert_eq!(tick(&mut machine, &area, None), Tick::Skipped);
        assert_eq!(machine.skipped, 1);
        assert_eq!(machine.cursor, 1);
        assert_eq!(machine.progress, 0);
        assert_eq!(
            tick(&mut machine, &area, Some(37)),
            Tick::Working,
            "the next target starts its own four ticks"
        );
    }

    #[test]
    fn the_machine_finishes_after_the_last_target() {
        let area = Area::new([0, 0, 0], [0, 0, 0]).expect("a valid area");
        let mut machine = Mining::default();
        for _ in 0..MINE_TICKS {
            tick(&mut machine, &area, Some(0));
        }
        assert!(machine.finished);
        assert_eq!(machine.cursor, 1);
        assert_eq!(tick(&mut machine, &area, Some(0)), Tick::Done);
        assert_eq!(machine.mined, 1);
    }

    #[test]
    fn the_working_flag_follows_upstreams_waiting_threshold() {
        // Upstream `waiting()`: WAITING -> BREAK_INSIDE_FRAME only when
        // getEnergy() > getMaxEnergy()/200 (0.5 %), strictly greater.
        assert_eq!(start_threshold(MAX_ENERGY), 50);
        assert_eq!(start_threshold(60_000), 300);
        let mut machine = Mining::default();
        assert!(
            !working_state(&machine),
            "a fresh quarry waits, like upstream's WAITING state"
        );
        machine.energy = 50;
        mark_started(&mut machine, MAX_ENERGY);
        assert!(
            !working_state(&machine),
            "exactly 0.5 % does not leave WAITING"
        );
        machine.energy = 51;
        mark_started(&mut machine, MAX_ENERGY);
        assert!(working_state(&machine));
    }

    #[test]
    fn a_started_quarry_keeps_working_without_energy_until_it_finishes() {
        let mut machine = Mining {
            energy: 74,
            ..Mining::default()
        };
        mark_started(&mut machine, MAX_ENERGY);
        assert!(working_state(&machine));
        machine.energy = 0;
        assert!(
            working_state(&machine),
            "an active dig waiting for FE stays working upstream"
        );
        machine.finished = true;
        assert!(!working_state(&machine), "FINISHED is not working");
    }

    #[test]
    fn drop_plan_merges_then_uses_empty_slots() {
        let slots = vec![
            Some(Stack::new("minecraft:cobblestone", 60, 0)),
            None,
            Some(Stack::new("minecraft:dirt", 1, 0)),
        ];
        let drop = Stack::new("minecraft:cobblestone", 10, 0);
        assert_eq!(drop_plan(&slots, &drop, 64), vec![(0, 4), (1, 6)]);
    }

    #[test]
    fn drop_plan_leaves_overflow_out_of_a_full_inventory() {
        let slots = vec![Some(Stack::new("minecraft:cobblestone", 64, 0))];
        let drop = Stack::new("minecraft:cobblestone", 3, 0);
        assert_eq!(drop_plan(&slots, &drop, 64), Vec::new());
    }

    #[test]
    fn drop_plan_does_not_merge_stacks_with_other_damage() {
        let slots = vec![Some(Stack::new("minecraft:iron_pickaxe", 1, 1)), None];
        let drop = Stack::new("minecraft:iron_pickaxe", 1, 2);
        assert_eq!(drop_plan(&slots, &drop, 1), vec![(1, 1)]);
    }

    fn rights() -> Rights {
        Rights {
            op: false,
            may_build: true,
            inside_border: true,
            dedicated: false,
            spawn_protection: 0,
            spawn: Some([0, 64, 0]),
            in_overworld: true,
        }
    }

    #[test]
    fn an_unprotected_target_may_be_mined() {
        assert!(may_mine([1000, 64, 1000], &rights()));
    }

    #[test]
    fn a_dedicated_servers_spawn_protection_refuses_a_target() {
        let mut server = rights();
        server.dedicated = true;
        server.spawn_protection = 16;
        assert!(!may_mine([4, 60, 4], &server), "inside the radius");
        assert!(may_mine([17, 60, 17], &server), "one block outside");
        let mut op = server;
        op.op = true;
        assert!(may_mine([4, 60, 4], &op), "an operator is exempt");
        let mut off = server;
        off.spawn_protection = 0;
        assert!(may_mine([4, 60, 4], &off), "protection off");
        let mut nether = server;
        nether.in_overworld = false;
        assert!(may_mine([4, 60, 4], &nether), "another dimension");
        let mut border = server;
        border.inside_border = false;
        assert!(!may_mine([100, 60, 100], &border), "outside the border");
    }

    #[test]
    fn the_spawn_protection_radius_is_the_servers_own() {
        assert_eq!(spawn_protection_from("spawn-protection=8\n"), 8);
        assert_eq!(spawn_protection_from("spawn-protection=0\n"), 0);
        assert_eq!(
            spawn_protection_from("spawn-protection=abc\n"),
            VANILLA_SPAWN_PROTECTION
        );
        assert_eq!(
            spawn_protection_from("max-players=20\n"),
            VANILLA_SPAWN_PROTECTION
        );
    }

    #[test]
    fn an_inspection_needs_an_operator_reach_or_the_same_block() {
        assert!(may_inspect(true, false, f64::MAX), "an operator");
        assert!(may_inspect(false, true, 7.0), "a player in reach");
        assert!(!may_inspect(false, true, 8.5), "out of reach");
        assert!(!may_inspect(false, false, 1.0), "another level");
    }

    #[test]
    fn one_tick_examines_at_most_the_budget() {
        let mut examined = Examined::new();
        let mut allowed = 0;
        while examined.try_one() {
            allowed += 1;
        }
        assert_eq!(allowed, MAX_EXAMINED_PER_TICK);
        assert!(!examined.try_one(), "the budget never grows");
    }

    fn fluid_set(cells: &[Pos]) -> impl Fn(Pos) -> bool + '_ {
        move |pos| cells.contains(&pos)
    }

    #[test]
    fn pump_chain_floods_connected_fluid_without_going_down() {
        // The frame around a 3x3 dig: the chain's XZ bounds are the frame's.
        let frame = Area::new([0, 10, 0], [4, 14, 4]).expect("a valid frame");
        let fluid = [
            [2, 10, 2], // start
            [2, 10, 3], // +Z
            [2, 10, 1], // -Z
            [2, 11, 3], // +Y from a fluid cell
            [2, 9, 2],  // below the start: the chain never expands DOWN
            [6, 10, 2], // outside the frame's XZ bounds
            [2, 12, 3], // above max_y
        ];
        let chain = pump_chain(&frame, [2, 10, 2], 11, fluid_set(&fluid));
        assert_eq!(chain.len(), 4, "chain: {chain:?}");
        assert!(chain.contains(&[2, 10, 2]));
        assert!(chain.contains(&[2, 10, 3]));
        assert!(chain.contains(&[2, 10, 1]));
        assert!(chain.contains(&[2, 11, 3]));
        assert!(!chain.contains(&[2, 9, 2]), "no DOWN direction");
        assert!(!chain.contains(&[6, 10, 2]), "outside the area's XZ");
        assert!(!chain.contains(&[2, 12, 3]), "above max_y");
    }

    #[test]
    fn pump_chain_is_bounded_by_the_action_cap() {
        let frame = Area::new([0, 0, 0], [100, 0, 10]).expect("a wide frame");
        let chain = pump_chain(&frame, [50, 0, 5], 0, |p| {
            (0..=100).contains(&p[0]) && (0..=10).contains(&p[2]) && p[1] == 0
        });
        assert_eq!(chain.len(), MAX_PUMP_CHAIN);
    }

    #[test]
    fn pump_edges_are_the_frame_perimeter_neighbours() {
        let frame = Area::new([0, 10, 0], [4, 14, 4]).expect("a valid frame");
        let edges = pump_edges(&frame, [1, 10, 1]);
        assert_eq!(edges.len(), 5, "edges: {edges:?}");
        for expected in [[0, 10, 0], [0, 10, 1], [0, 10, 2], [1, 10, 0], [2, 10, 0]] {
            assert!(
                edges.contains(&expected),
                "missing {expected:?} in {edges:?}"
            );
        }
        assert!(pump_edges(&frame, [2, 10, 2]).is_empty(), "interior cell");
    }

    #[test]
    fn pump_plan_costs_125_fe_a_cell() {
        let plan = PumpPlan {
            chain: vec![[0, 0, 0]; 10],
            edges: vec![[1, 0, 0]],
        };
        assert_eq!(plan.cost(), Some(1375));
        assert_eq!(PumpPlan::default().cost(), Some(0));
    }

    #[test]
    fn a_chain_drained_edge_is_charged_once() {
        // Upstream drains a chain cell before it checks that cell's edges, so
        // an edge that is itself a chain cell is never charged again; its
        // HashSet order can still charge it twice. The plan keeps it out.
        let plan = PumpPlan::new(vec![[340, 99, 0], [341, 99, 0]], vec![[341, 99, 0]]);
        assert_eq!(plan.chain, vec![[340, 99, 0], [341, 99, 0]]);
        assert!(plan.edges.is_empty(), "edges: {:?}", plan.edges);
        assert_eq!(plan.cost(), Some(250), "2 charged cells");
    }

    #[test]
    fn an_edge_outside_the_chain_is_kept_once() {
        let plan = PumpPlan::new(vec![[0, 0, 0]], vec![[1, 0, 0], [1, 0, 0], [0, 0, 1]]);
        assert_eq!(plan.edges, vec![[1, 0, 0], [0, 0, 1]], "deduped, in order");
        assert_eq!(plan.cost(), Some(375), "1 chain + 2 edges");
    }

    #[test]
    fn pumping_charges_advances_and_counts() {
        let area = Area::new([0, 0, 0], [2, 0, 0]).expect("a valid area");
        let plan = PumpPlan {
            chain: vec![[0, 0, 0], [1, 0, 0]],
            edges: vec![[0, 0, 1]],
        };
        let mut machine = Mining {
            energy: 1000,
            ..Mining::default()
        };
        assert_eq!(pump(&mut machine, &area, &plan), Some(375));
        assert_eq!(machine.energy, 625);
        assert_eq!(machine.cursor, 1);
        assert_eq!(machine.pumped, 2);
        let mut poor = Mining {
            energy: 100,
            ..Mining::default()
        };
        assert_eq!(pump(&mut poor, &area, &plan), None);
        assert_eq!(
            poor,
            Mining {
                energy: 100,
                ..Mining::default()
            },
            "nothing changes without the FE"
        );
    }

    #[test]
    fn a_tank_keeps_one_fluid_and_clamps_to_its_capacity() {
        let mut tank = Tank::default();
        assert_eq!(fill_tank(&mut tank, "minecraft:water", 1000, 16000), 1000);
        assert_eq!(tank.amount, 1000);
        assert_eq!(fill_tank(&mut tank, "minecraft:water", 500, 16000), 500);
        assert_eq!(tank.amount, 1500);
        assert_eq!(
            fill_tank(&mut tank, "minecraft:lava", 1000, 16000),
            0,
            "one fluid per tank"
        );
        assert_eq!(tank.fluid.as_deref(), Some("minecraft:water"));
        assert_eq!(fill_tank(&mut tank, "minecraft:water", 20000, 16000), 14500);
        assert_eq!(tank.amount, 16000);
    }

    #[test]
    fn a_tank_drains_no_more_than_it_holds() {
        // The cauldron leg: an empty water cauldron takes exactly 1000 mB
        // (its three thirds), so a 2000 mB tank keeps 1000 mB of water; a
        // full cauldron takes nothing and the tank is untouched; an emptied
        // tank forgets its fluid so another one can fill it.
        let mut tank = Tank {
            fluid: Some("minecraft:water".to_owned()),
            amount: 2000,
        };
        assert_eq!(drain_tank(&mut tank, 1000), 1000);
        assert_eq!(
            tank,
            Tank {
                fluid: Some("minecraft:water".to_owned()),
                amount: 1000,
            }
        );
        assert_eq!(
            drain_tank(&mut tank, 5000),
            1000,
            "never more than it holds"
        );
        assert_eq!(tank, Tank::default(), "an emptied tank forgets its fluid");
        assert_eq!(drain_tank(&mut tank, 1000), 0);
        assert_eq!(drain_tank(&mut tank, -5), 0, "a negative ask takes nothing");
    }

    #[test]
    fn the_bedrock_module_costs_upstreams_unbreakable_formula() {
        // 200 x breakBlockBase(25) x (efficiency + 1).
        assert_eq!(bedrock_cost(0), 5000);
        assert_eq!(bedrock_cost(1), 10000);
        assert_eq!(bedrock_cost(5), 30000);
        assert_eq!(
            bedrock_cost(-3),
            5000,
            "a negative level clamps like the other formulas"
        );
    }

    #[test]
    fn bedrock_is_removable_only_in_upstreams_windows() {
        // Overworld, min_y -64: only the five layers above the bottom window.
        assert!(!bedrock_removable(-64, -64, "minecraft:overworld"));
        assert!(bedrock_removable(-63, -64, "minecraft:overworld"));
        assert!(bedrock_removable(-60, -64, "minecraft:overworld"));
        assert!(!bedrock_removable(-59, -64, "minecraft:overworld"));
        // Nether, min_y 0: the default config also needs 122 < y < 127, so the
        // bottom window (1..4) is excluded and nothing is removable by default.
        for y in [1, 2, 4, 123, 126, 127, 128] {
            assert!(
                !bedrock_removable(y, 0, "minecraft:the_nether"),
                "y {y} in the nether"
            );
        }
        // A dimension whose bottom sits just below the top window shows both
        // conditions applying together.
        assert!(bedrock_removable(124, 120, "minecraft:the_nether"));
    }

    #[test]
    fn removing_bedrock_charges_all_or_nothing_and_counts_it() {
        let area = Area::new([0, -61, 0], [0, -61, 0]).expect("a one-block area");
        let mut machine = Mining {
            energy: 4999,
            ..Mining::default()
        };
        assert_eq!(remove_bedrock(&mut machine, &area, 5000), None);
        assert_eq!(
            machine,
            Mining {
                energy: 4999,
                ..Mining::default()
            },
            "nothing changes without the FE"
        );
        machine.energy = 5000;
        assert_eq!(remove_bedrock(&mut machine, &area, 5000), Some(5000));
        assert_eq!(machine.energy, 0);
        assert_eq!(machine.mined, 1);
        assert!(machine.finished);
    }

    #[test]
    fn repeat_count_is_one_plus_the_module_stack() {
        assert_eq!(repeat_count(0), 1, "no module is the plain single action");
        assert_eq!(repeat_count(1), 2);
        assert_eq!(repeat_count(5), 6);
        assert_eq!(repeat_count(-3), 1, "a negative stack clamps to none");
        assert_eq!(repeat_count(i32::MAX), MAX_REPEAT_STACK + 1);
    }

    #[test]
    fn repeats_allow_one_extra_action_per_stack_within_the_area() {
        let area = Area::new([0, 0, 0], [9, 0, 0]).expect("a ten-block area");
        let mut none = Repeats::new(0);
        assert!(!none.take(&area, 0), "no module grants no extra action");
        let mut one = Repeats::new(1);
        assert!(one.take(&area, 1), "a stack of one is one extra action");
        assert!(!one.take(&area, 2), "and only one");
        let mut many = Repeats::new(5);
        let mut extra = 0;
        while many.take(&area, 3) {
            extra += 1;
        }
        assert_eq!(extra, 5, "a stack of five is five extra actions");
    }

    #[test]
    fn a_repeat_never_passes_a_finished_area() {
        let area = Area::new([0, 0, 0], [0, 0, 0]).expect("a one-block area");
        let mut repeats = Repeats::new(5);
        assert!(repeats.take(&area, 0));
        assert!(
            !repeats.take(&area, area.len()),
            "past the end, even with budget left"
        );
    }

    #[test]
    fn a_filter_matches_only_its_listed_items() {
        let filter = Filter::new(["minecraft:cobblestone", "minecraft:dirt"]);
        assert!(filter.contains("minecraft:cobblestone"));
        assert!(filter.contains("minecraft:dirt"));
        assert!(!filter.contains("minecraft:stone"));
        assert!(filter.keeps("minecraft:stone"), "an unlisted drop is kept");
        assert!(
            !filter.keeps("minecraft:cobblestone"),
            "a listed drop is voided"
        );
        assert_eq!(filter.len(), 2);
    }

    #[test]
    fn toggling_an_item_adds_then_removes_it() {
        let mut filter = Filter::default();
        assert!(filter.toggle("minecraft:cobblestone"), "first toggle adds");
        assert!(filter.contains("minecraft:cobblestone"));
        assert!(
            !filter.toggle("minecraft:cobblestone"),
            "second toggle removes"
        );
        assert!(filter.is_empty());
        assert!(filter.toggle("minecraft:dirt"));
        assert!(filter.toggle("minecraft:cobblestone"));
        assert_eq!(filter.len(), 2, "one entry per id");
        assert_eq!(
            filter.ids().join(","),
            "minecraft:dirt,minecraft:cobblestone"
        );
    }

    #[test]
    fn the_filter_holds_at_most_the_upstream_gui_rows() {
        let mut filter = Filter::default();
        for i in 0..MAX_FILTER_ITEMS {
            assert!(filter.toggle(&format!("minecraft:test_{i}")), "{i}");
        }
        assert_eq!(filter.len(), MAX_FILTER_ITEMS);
        assert!(
            !filter.toggle("minecraft:one_too_many"),
            "an absent id is refused at the cap"
        );
        assert_eq!(filter.len(), MAX_FILTER_ITEMS);
        assert!(
            !filter.toggle("minecraft:test_0"),
            "a present id still toggles off at the cap"
        );
        assert_eq!(filter.len(), MAX_FILTER_ITEMS - 1);
    }

    #[test]
    fn a_filtered_drop_is_voided_and_others_kept() {
        let mut filter = Filter::default();
        filter.toggle("minecraft:cobblestone");
        let drops = [
            "minecraft:cobblestone",
            "minecraft:dirt",
            "minecraft:cobblestone",
        ];
        let kept: Vec<&str> = drops.into_iter().filter(|id| filter.keeps(id)).collect();
        assert_eq!(
            kept,
            ["minecraft:dirt"],
            "the two cobblestone drops are voided"
        );
    }

    #[test]
    fn sweep_positions_are_the_multiples_of_three() {
        assert!(sweep_position([0, 0, 0]));
        assert!(sweep_position([102, 99, 0]));
        assert!(sweep_position([-3, 5, 9]));
        assert!(!sweep_position([1, 0, 0]));
        assert!(!sweep_position([0, 0, 2]));
        assert!(!sweep_position([-1, 0, 0]));
    }

    #[test]
    fn the_sweep_needs_energy_and_a_multiple_of_three() {
        assert!(sweeps(1, [0, 0, 0]));
        assert!(sweeps(10_000, [102, 99, 0]));
        assert!(
            !sweeps(0, [0, 0, 0]),
            "no FE, no action: upstream returns first"
        );
        assert!(!sweeps(-37, [0, 0, 0]));
        assert!(!sweeps(1000, [1, 0, 0]));
    }

    #[test]
    fn a_merged_orb_is_worth_its_value_per_count() {
        assert_eq!(orb_points(Orb { value: 5, count: 1 }), 5);
        assert_eq!(orb_points(Orb { value: 3, count: 4 }), 12);
        assert_eq!(
            orb_points(Orb {
                value: -2,
                count: 3
            }),
            -6
        );
    }

    #[test]
    fn a_sweep_adds_up_every_orb() {
        assert_eq!(sweep_points(&[]), 0);
        let orbs = [Orb { value: 3, count: 1 }, Orb { value: 1, count: 2 }];
        assert_eq!(sweep_points(&orbs), 5);
    }

    #[test]
    fn stored_experience_saturates_and_never_goes_negative() {
        assert_eq!(add_exp(0, 5), 5);
        assert_eq!(add_exp(5, 7), 12);
        assert_eq!(add_exp(i32::MAX, 5), i32::MAX);
        assert_eq!(add_exp(5, -10), 0);
    }

    #[test]
    fn a_drop_that_fits_is_stored_whole() {
        let empty = [None, None];
        assert!(stores_whole(
            &empty,
            &Stack::new("minecraft:diamond", 3, 0),
            64
        ));
        // a merge into an existing partial stack plus a fresh slot
        let slots = [
            Some(Stack::new("minecraft:diamond", 60, 0)),
            None,
            Some(Stack::new("minecraft:dirt", 64, 0)),
        ];
        assert!(stores_whole(
            &slots,
            &Stack::new("minecraft:diamond", 9, 0),
            64
        ));
    }

    #[test]
    fn a_drop_a_full_inventory_cannot_hold_is_not_stored_whole() {
        let full = [
            Some(Stack::new("minecraft:cobblestone", 64, 0)),
            Some(Stack::new("minecraft:dirt", 64, 0)),
        ];
        assert!(!stores_whole(
            &full,
            &Stack::new("minecraft:diamond", 1, 0),
            64
        ));
        // a partial merge is not whole either
        let partial = [
            Some(Stack::new("minecraft:diamond", 62, 0)),
            Some(Stack::new("minecraft:dirt", 64, 0)),
        ];
        assert!(!stores_whole(
            &partial,
            &Stack::new("minecraft:diamond", 3, 0),
            64
        ));
        assert!(stores_whole(
            &partial,
            &Stack::new("minecraft:diamond", 2, 0),
            64
        ));
    }

    #[test]
    fn an_empty_drop_is_never_stored_whole() {
        assert!(!stores_whole(
            &[None],
            &Stack::new("minecraft:diamond", 0, 0),
            64
        ));
    }

    #[test]
    fn a_cart_moves_only_when_its_whole_contents_fit() {
        let diamonds = SweepDrop {
            stack: Stack::new("minecraft:diamond", 3, 0),
            max_stack: 64,
        };
        // One stack lands in the first empty slot.
        assert_eq!(
            minecart_plan(&[None, None], std::slice::from_ref(&diamonds)),
            Some(vec![Some(Stack::new("minecraft:diamond", 3, 0)), None])
        );
        // An empty cart always moves, even with a full inventory.
        let full = [
            Some(Stack::new("minecraft:iron_ingot", 64, 0)),
            Some(Stack::new("minecraft:iron_ingot", 64, 0)),
        ];
        assert_eq!(minecart_plan(&full, &[]), Some(full.to_vec()));
        // A full inventory refuses a cart carrying anything.
        assert_eq!(minecart_plan(&full, std::slice::from_ref(&diamonds)), None);
        // Two drops: the second one leaving no room refuses the whole cart.
        let two = [
            SweepDrop {
                stack: Stack::new("minecraft:diamond", 32, 0),
                max_stack: 64,
            },
            SweepDrop {
                stack: Stack::new("minecraft:emerald", 32, 0),
                max_stack: 64,
            },
        ];
        assert_eq!(minecart_plan(&[None], &two), None);
        // ... while two empty slots hold both.
        assert_eq!(
            minecart_plan(&[None, None], &two),
            Some(vec![
                Some(Stack::new("minecraft:diamond", 32, 0)),
                Some(Stack::new("minecraft:emerald", 32, 0))
            ])
        );
        // A damaged stack never merges with an undamaged one.
        let damaged = SweepDrop {
            stack: Stack::new("minecraft:diamond_sword", 1, 7),
            max_stack: 1,
        };
        assert_eq!(
            minecart_plan(
                &[Some(Stack::new("minecraft:diamond_sword", 1, 0))],
                &[damaged]
            ),
            None
        );
        // A merge into a partial stack plus a fresh slot fits.
        assert_eq!(
            minecart_plan(
                &[Some(Stack::new("minecraft:diamond", 60, 0)), None],
                &[SweepDrop {
                    stack: Stack::new("minecraft:diamond", 9, 0),
                    max_stack: 64,
                }]
            ),
            Some(vec![
                Some(Stack::new("minecraft:diamond", 64, 0)),
                Some(Stack::new("minecraft:diamond", 5, 0))
            ])
        );
    }

    #[test]
    fn the_minecart_sweep_needs_the_flag_energy_and_a_multiple_of_three() {
        assert!(removes_minecarts(1, [0, 0, 0], true));
        assert!(removes_minecarts(10_000, [102, 99, 0], true));
        assert!(!removes_minecarts(1, [0, 0, 0], false));
        assert!(!removes_minecarts(0, [0, 0, 0], true));
        assert!(!removes_minecarts(-37, [0, 0, 0], true));
        assert!(!removes_minecarts(1000, [1, 0, 0], true));
        assert!(!removes_minecarts(1000, [0, 0, 2], true));
    }

    #[test]
    fn the_screen_places_the_nine_slots_on_upstreams_module_grid() {
        // Upstream ModuleContainer: x = 44 + (i % 5) * 18, y = 27 + (i / 5) * 18.
        assert_eq!(screen_slot(0), Some([44.0, 27.0]));
        assert_eq!(screen_slot(4), Some([116.0, 27.0]));
        assert_eq!(screen_slot(5), Some([44.0, 45.0]));
        assert_eq!(screen_slot(8), Some([98.0, 45.0]));
        assert_eq!(screen_slot(9), None);
    }

    #[test]
    fn the_push_budget_stops_after_four_transfers() {
        // Upstream MachineStorage.MAX_TRANSFER = 4. Its own check is
        // `if (count++ > MAX_TRANSFER)`, which lets a sixth transfer through;
        // the port applies the constant's stated cap and records the
        // off-by-one (notes.md).
        let mut transfers = Transfers::new();
        assert_eq!(transfers.done(), 0);
        assert!(transfers.open());
        transfers.record();
        assert!(transfers.open(), "the first push leaves room");
        transfers.record();
        assert!(transfers.open(), "the second push leaves room");
        transfers.record();
        assert!(transfers.open(), "the third push leaves room");
        transfers.record();
        assert!(!transfers.open(), "the fourth push spends the budget");
        assert_eq!(transfers.done(), MAX_TRANSFER);
    }

    #[test]
    fn the_push_faces_follow_upstreams_direction_order() {
        // MachineStorage.passItems: {SOUTH, WEST, NORTH, EAST, DOWN, UP}.
        assert_eq!(
            PUSH_FACES,
            [
                Facing::South,
                Facing::West,
                Facing::North,
                Facing::East,
                Facing::Down,
                Facing::Up,
            ]
        );
        assert_eq!(Facing::South.offset(), [0, 0, 1]);
        assert_eq!(Facing::West.offset(), [-1, 0, 0]);
        assert_eq!(Facing::North.offset(), [0, 0, -1]);
        assert_eq!(Facing::East.offset(), [1, 0, 0]);
        assert_eq!(Facing::Down.offset(), [0, -1, 0]);
        assert_eq!(Facing::Up.offset(), [0, 1, 0]);
    }

    #[test]
    fn a_serialized_state_exposes_exactly_its_properties() {
        // `/setblock`'s own spelling: block, then each property in name order.
        let slab = "minecraft:oak_slab[waterlogged=true,type=bottom]";
        assert_eq!(state_property(slab, "waterlogged"), Some("true"));
        assert_eq!(state_property(slab, "type"), Some("bottom"));
        assert_eq!(
            state_property(slab, "facing"),
            None,
            "a property the state does not carry is none"
        );
        assert_eq!(
            state_property("minecraft:stone", "waterlogged"),
            None,
            "a state with no properties carries none"
        );
        assert_eq!(
            state_property("[waterlogged=false]", "waterlogged"),
            Some("false")
        );
        // The name is matched exactly, never as a suffix of another property.
        assert_eq!(state_property("[horizontal_facing=east]", "facing"), None);
        assert_eq!(state_property("[facing=east]", "facing"), Some("east"));
    }

    #[test]
    fn a_waterlogged_cell_is_picked_up_and_other_fluids_take_the_replacement() {
        // Upstream `removeFluidAt`: a BucketPickup (a waterlogged block) is picked
        // up with a bucket and the block stays; a liquid source stores its fluid
        // and takes the replacement state; anything else takes the replacement.
        assert_eq!(
            fluid_removal("[waterlogged=true]", false),
            FluidRemoval::Bucket,
            "a waterlogged block is a BucketPickup whatever its fluid's source flag"
        );
        assert_eq!(
            fluid_removal("[waterlogged=true]", true),
            FluidRemoval::Bucket
        );
        assert_eq!(
            fluid_removal("[waterlogged=false]", true),
            FluidRemoval::Bucket,
            "upstream checks LiquidBlock by class first, and a waterlogged block is never one: \
             the BucketPickup branch wins even beside a source flag"
        );
        assert_eq!(fluid_removal("[level=0]", true), FluidRemoval::Liquid);
        assert_eq!(
            fluid_removal("[level=7]", false),
            FluidRemoval::Other,
            "a flowing fluid is set to the replacement without storing"
        );
        assert_eq!(fluid_removal("", false), FluidRemoval::Other);
    }

    #[test]
    fn a_dry_waterlogged_block_is_still_a_bucket_pickup() {
        // Upstream `removeFluidAt` branches on the block class, not on the
        // property value: a SimpleWaterloggedBlock is a BucketPickup even once
        // its water is gone, and `pickupBlock` then answers nothing without
        // writing any replacement state. The pump's frame-edge pass runs after
        // the chain already un-waterlogged the cell, so writing the damming
        // state there would replace a block upstream leaves alone.
        assert_eq!(
            fluid_removal("[waterlogged=false]", false),
            FluidRemoval::Bucket,
            "a dry waterlogged block is still a BucketPickup"
        );
        assert_eq!(
            fluid_removal("[waterlogged=false,type=bottom]", false),
            FluidRemoval::Bucket
        );
    }

    #[test]
    fn the_frame_and_the_generator_are_skipped_as_push_targets() {
        // Upstream MachineStorage.cantBeStorage names the frame and the
        // generator block; air is skipped by the caller's isAir.
        assert!(push_skips(
            Some("quarryplus:frame"),
            "quarryplus:frame",
            "quarryplus:creative_generator"
        ));
        assert!(push_skips(
            Some("quarryplus:creative_generator"),
            "quarryplus:frame",
            "quarryplus:creative_generator"
        ));
        assert!(push_skips(
            None,
            "quarryplus:frame",
            "quarryplus:creative_generator"
        ));
        assert!(!push_skips(
            Some("minecraft:chest"),
            "quarryplus:frame",
            "quarryplus:creative_generator"
        ));
        assert!(!push_skips(
            Some("minecraft:hopper"),
            "quarryplus:frame",
            "quarryplus:creative_generator"
        ));
    }
}
