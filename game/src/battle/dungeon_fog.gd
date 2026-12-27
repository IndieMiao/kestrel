extends RefCounted
# KES-C-113 (KES-C-116: the chapter's dungeons, formerly the experiment): fog of war over a dungeon map (data/dungeon.json fog).
#
# The map is cut into sub cells (fog.sub per tile side, 4: one sub cell 15 x 15 ground units).
# Every tick the flow calls reveal(center) with the rally point: each sub cell whose centre lies
# within fog.radius (ground units) of it is explored for good (seen = 255), and a fog.feather
# wide band outside the radius half way (seen = 128, raised later, never lowered). What lies
# within the radius right now is in sight (in_sight); explored cells outside it stay open but
# the view draws them darker (fog.dim). Cells never explored hide the ground, the props and the
# enemies (the view does not draw enemies there); the minimap shows only explored tiles and red
# dots only for enemies on explored cells inside its window (dots). It only reveals when the
# centre has moved fog.step ground units since the last reveal (cheap), and returns the sub
# cells it changed so the view can patch its texture instead of rebuilding it.
# Pure logic (no nodes): headless tests drive it with a sim.

var cfg: Dictionary = {}
var tile := 60.0
var sub := 4
var cols := 0          # sub cells across
var rows := 0
var seen := PackedByteArray()
var radius := 460.0
var feather := 30.0
var step := 12.0
var last := Vector2(INF, INF)
var center := Vector2.ZERO
var reveals := 0       # reveals that ran (tests, report)
var opened := 0        # sub cells explored so far (seen 255)

func _init(map: Dictionary = {}, c: Dictionary = {}):
    if not map.is_empty():
        setup(map, c)

func setup(map: Dictionary, c: Dictionary):
    cfg = c
    tile = float(map.tile)
    sub = maxi(1, int(c.get("sub", 4)))
    cols = int(map.cols) * sub
    rows = int(map.rows) * sub
    seen = PackedByteArray()
    seen.resize(cols * rows)
    radius = float(c.get("radius", 460.0))
    feather = float(c.get("feather", 30.0))
    step = float(c.get("step", 12.0))
    last = Vector2(INF, INF)
    reveals = 0
    opened = 0

func cell_size() -> float:
    return tile / float(sub)

func cell_of(p: Vector2) -> Vector2i:
    var s := cell_size()
    return Vector2i(floori(p.x / s), floori(p.y / s))

func seen_at(p: Vector2) -> int:
    var c := cell_of(p)
    if c.x < 0 or c.y < 0 or c.x >= cols or c.y >= rows:
        return 0
    return seen[c.y * cols + c.x]

# Explored for good (the ground shows, the enemies are drawn).
func explored(p: Vector2) -> bool:
    return seen_at(p) >= 255

func in_sight(p: Vector2) -> bool:
    return p.distance_to(center) <= radius

# A tile counts as explored once its middle sub cell is.
func tile_explored(t: Vector2i) -> bool:
    return explored((Vector2(t) + Vector2(0.5, 0.5)) * tile)

# Opens the cells round p; returns the changed sub cells (Vector2i) or [] when it did not run.
func reveal(p: Vector2, force := false) -> Array:
    center = p
    if not force and p.distance_to(last) < step:
        return []
    last = p
    reveals += 1
    var s := cell_size()
    var outer := radius + feather
    var c0 := cell_of(p - Vector2(outer, outer))
    var c1 := cell_of(p + Vector2(outer, outer))
    var changed: Array = []
    for y in range(maxi(0, c0.y), mini(rows - 1, c1.y) + 1):
        var cy := (y + 0.5) * s - p.y
        for x in range(maxi(0, c0.x), mini(cols - 1, c1.x) + 1):
            var i := y * cols + x
            var old: int = seen[i]
            if old >= 255:
                continue
            var cx := (x + 0.5) * s - p.x
            var d := sqrt(cx * cx + cy * cy)
            var v := 255 if d <= radius else (128 if d <= outer else 0)
            if v > old:
                seen[i] = v
                if v >= 255:
                    opened += 1
                changed.append(Vector2i(x, y))
    return changed

# Share of the map's floor sub cells explored (0..1; report).
func floor_share(map: Dictionary, floor_at: Callable) -> float:
    var n := 0
    var k := 0
    for y in range(int(map.rows)):
        for x in range(int(map.cols)):
            if floor_at.call(map, Vector2i(x, y)):
                n += 1
                if tile_explored(Vector2i(x, y)):
                    k += 1
    return float(k) / maxf(1.0, float(n))

# The enemies the minimap marks: inside the window (ground rect) and on explored cells.
func dots(mobs: Array, window: Rect2) -> Array:
    var out: Array = []
    for m in mobs:
        if window.has_point(m.p) and explored(m.p):
            out.append(m)
    return out
