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
    /// The FE the action costs: [`PUMP_FLUID_COST`] per drained or dammed
    /// cell, or `None` when the count cannot be a cost.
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
        assert!(none.take(&area, 0), "the first action always runs");
        assert!(!none.take(&area, 1), "no module is one action per tick");
        let mut one = Repeats::new(1);
        assert!(one.take(&area, 0));
        assert!(one.take(&area, 1));
        assert!(!one.take(&area, 2), "a stack of one is two actions");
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
}
