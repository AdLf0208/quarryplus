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

    /// Target `index` in dig order: top layer first, then z, then x. `None`
    /// past the end, which is how the mining tick knows the work is done.
    pub fn target(&self, index: usize) -> Option<Pos> {
        if index >= self.len() {
            return None;
        }
        let dx = (self.max[0] - self.min[0] + 1) as usize;
        let dz = (self.max[2] - self.min[2] + 1) as usize;
        let per_layer = dx * dz;
        let layer = index / per_layer;
        let within = index % per_layer;
        Some([
            self.min[0] + (within / dz) as i32,
            self.max[1] - layer as i32,
            self.min[2] + (within % dz) as i32,
        ])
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

/// The frame perimeter cells for a dig area: the frame bounds are the dig
/// box expanded by one on X and Z and by one at the top (the dig top is the
/// frame top minus one, from [`marker_bounds`]' assumeY). The bottom and
/// top layers are full rectangle perimeters; layers between them carry
/// only the four corners — upstream `Area.quarryFramePosIterator`'s set.
pub fn frame_cells(dig: &Area) -> Vec<Pos> {
    let min = [dig.min[0] - 1, dig.min[1], dig.min[2] - 1];
    let max = [dig.max[0] + 1, dig.max[1] + 1, dig.max[2] + 1];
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
/// column over the frame's lower four layers.
///
/// Deviation, recorded with the slice: upstream digs from `minY-1` down to
/// `DigMinY` (the level's lowest buildable Y + 1, readable here via
/// `level.dimension_type().min_y`); this port keeps its bounded-depth dig
/// (frame height − 1 layers, the same choice marker digs make), so the
/// interior total is 9×9×4. Vertical facings have no placement area.
pub fn placement_bounds(quarry: Pos, facing: Facing) -> Option<(Area, Area)> {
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
    let dig = Area::new(
        [frame_min[0] + 1, frame_min[1], frame_min[2] + 1],
        [frame_max[0] - 1, frame_max[1] - 1, frame_max[2] - 1],
    )
    .ok()?;
    Some((dig, frame))
}

/// The FE a plain break costs: upstream's no-enchantment formula
/// `hardness * breakBlockBase`, truncated to whole FE. `None` for an
/// unbreakable block (negative or infinite hardness). Zero hardness and NaN
/// cost nothing, as upstream's `getBreakEnergy` returns 0 for them.
pub fn break_cost(hardness: f32) -> Option<i32> {
    if hardness.is_nan() {
        return Some(0);
    }
    if hardness < 0.0 || hardness.is_infinite() {
        return None;
    }
    Some((f64::from(hardness) * f64::from(BREAK_BLOCK_BASE)) as i32)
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
        let dig = Area::new([47, 100, -1], [49, 103, 1]).expect("a valid dig area");
        let cells = frame_cells(&dig);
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
        let dig = Area::new([47, 100, -1], [49, 103, 1]).expect("a valid dig area");
        let cells = frame_cells(&dig);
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
        let (dig, frame) =
            placement_bounds([60, 100, 0], Facing::North).expect("a north quarry bounds an area");
        assert_eq!(frame.min, [55, 100, 1]);
        assert_eq!(frame.max, [65, 104, 11]);
        assert_eq!(dig.min, [56, 100, 2]);
        assert_eq!(dig.max, [64, 103, 10]);
        assert_eq!(dig.len(), 9 * 4 * 9);
        assert_eq!(frame_cells(&dig).len(), 92);
    }

    #[test]
    fn placement_bounds_rotate_with_facing() {
        let (dig, frame) =
            placement_bounds([60, 100, 0], Facing::South).expect("a south quarry bounds an area");
        assert_eq!(frame.min, [55, 100, -11]);
        assert_eq!(frame.max, [65, 104, -1]);
        assert_eq!(dig.len(), 324);
        let (dig, frame) =
            placement_bounds([60, 100, 0], Facing::East).expect("an east quarry bounds an area");
        assert_eq!(frame.min, [49, 100, -5]);
        assert_eq!(frame.max, [59, 104, 5]);
        assert_eq!(dig.len(), 324);
        let (dig, frame) =
            placement_bounds([60, 100, 0], Facing::West).expect("a west quarry bounds an area");
        assert_eq!(frame.min, [61, 100, -5]);
        assert_eq!(frame.max, [71, 104, 5]);
        assert_eq!(dig.len(), 324);
        assert_eq!(placement_bounds([60, 100, 0], Facing::Up), None);
        assert_eq!(placement_bounds([60, 100, 0], Facing::Down), None);
    }

    #[test]
    fn an_area_rejects_inverted_bounds() {
        assert!(Area::new([1, 0, 0], [0, 0, 0]).is_err());
        assert!(Area::new([0, 1, 0], [0, 0, 0]).is_err());
        assert!(Area::new([0, 0, 1], [0, 0, 0]).is_err());
        assert!(Area::new([0, 0, 0], [0, 0, 0]).is_ok());
    }

    #[test]
    fn targets_are_top_down_then_z_then_x() {
        let area = Area::new([0, 0, 0], [1, 1, 1]).expect("a valid area");
        let got: Vec<[i32; 3]> = (0..area.len()).filter_map(|i| area.target(i)).collect();
        assert_eq!(
            got,
            vec![
                [0, 1, 0],
                [0, 1, 1],
                [1, 1, 0],
                [1, 1, 1],
                [0, 0, 0],
                [0, 0, 1],
                [1, 0, 0],
                [1, 0, 1],
            ]
        );
        assert_eq!(area.target(area.len()), None);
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
        assert_eq!(break_cost(1.5), Some(37));
        assert_eq!(break_cost(3.0), Some(75));
        assert_eq!(break_cost(0.0), Some(0));
        assert_eq!(break_cost(f32::NAN), Some(0));
        assert_eq!(break_cost(-1.0), None);
        assert_eq!(break_cost(f32::INFINITY), None);
        assert_eq!(break_cost(f32::NEG_INFINITY), None);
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
}
