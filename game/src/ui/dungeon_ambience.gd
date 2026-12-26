extends RefCounted
# KES-C-113 (KES-C-116: the chapter's dungeons, formerly the experiment): light and atmosphere over the dungeon view, each effect on its
# own switch (dungeon.json ambience; DungeonFlow.amb_on). View only: nothing here touches the sim.
#
# The view calls update(dt, ...) once per frame (real seconds; 0 while a panel is open) and three
# draw passes inside its _draw:
#   draw_ground  on the floor, under the units: canopy light spots, ground mist (jungle), cold mist
#                and dark corners (dungeon), torch and brazier light pools and their flames, the
#                boss arena's rune glow, puddle shine and drip rings, swaying grass tufts, the
#                squad's soft light, soft shadows under the standing props
#   draw_air     over the units, under the fog: falling leaves, fireflies, dust motes, skill hit
#                flashes, the leap's landing ring
#   draw_screen  screen space, over the fog: colour grade, the red dim while the boss warns, the
#                vignette
# Field coordinates are the view's scr(ground) (the camera and the shake are the canvas transform).
# Soft shapes are vertex-coloured triangle fans sent in batches (RenderingServer triangle arrays).
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")

var v                      # the dungeon view (draws, scr, flow)
var cfg: Dictionary = {}   # dungeon.json ambience.fx
var t := 0.0               # effect clock (real seconds while the run is live)
var rng := RandomNumberGenerator.new()
var key := ""              # map/theme the per-map lists were built for
var theme := ""
var grass: Array = []      # [base (ground), blades [[dx, h, col]], phase]
var bend := {}             # grass index -> [bend, target] while pushed
var torches: Array = []    # [ground p, phase, kind "torch" / "brazier"]
var puddles: Array = []    # [ground centre, half size (ground), next drip t, drip t0]
var spots: Array = []      # [ground p, r, phase]
var leaves: Array = []     # [field p, phase, col, speed]
var flies: Array = []
var motes: Array = []
var mist: Array = []       # [ground p, r, phase]
var flashes: Array = []    # [field p, t0]
var rings: Array = []      # [field p, t0]
var quake_t0 := -100.0
var ult := 0.0             # 0..1 red dim
var corner_mesh: ArrayMesh = null
var rune_at := Vector2.INF # ground
var counts := {}           # effect -> times drawn (tests, report)

# batch of triangles (one RenderingServer call per flush)
var _pts := PackedVector2Array()
var _cols := PackedColorArray()
var _idx := PackedInt32Array()

func _init(view, c: Dictionary):
    v = view
    cfg = c
    rng.seed = 113

func on(id: String) -> bool:
    return v.flow.amb_on(id)

func _count(id: String):
    counts[id] = int(counts.get(id, 0)) + 1

func fx(id: String) -> Dictionary:
    return cfg.get(id, {})

static func col(s, a := 1.0) -> Color:
    var c := Color(str(s))
    c.a = a
    return c

# ---- batches ----

func fan(c: Vector2, rx: float, ry: float, ci: Color, co: Color, n := 20):
    var b := _pts.size()
    _pts.append(c)
    _cols.append(ci)
    for i in range(n):
        var a := TAU * i / n
        _pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
        _cols.append(co)
    for i in range(n):
        _idx.append(b)
        _idx.append(b + 1 + i)
        _idx.append(b + 1 + (i + 1) % n)

# Ring between two ellipses (same centre): inner colour ci at (rx0, ry0), outer co at (rx1, ry1).
func ring(c: Vector2, rx0: float, ry0: float, rx1: float, ry1: float, ci: Color, co: Color, n := 40):
    var b := _pts.size()
    for i in range(n):
        var a := TAU * i / n
        var d := Vector2(cos(a), sin(a))
        _pts.append(c + d * Vector2(rx0, ry0))
        _cols.append(ci)
        _pts.append(c + d * Vector2(rx1, ry1))
        _cols.append(co)
    for i in range(n):
        var j := (i + 1) % n
        _idx.append_array([b + i * 2, b + i * 2 + 1, b + j * 2 + 1, b + i * 2, b + j * 2 + 1, b + j * 2])

func quad(a: Vector2, b: Vector2, c: Vector2, d: Vector2, ca: Color, cb: Color, cc: Color, cd: Color):
    var s := _pts.size()
    _pts.append_array([a, b, c, d])
    _cols.append_array([ca, cb, cc, cd])
    _idx.append_array([s, s + 1, s + 2, s, s + 2, s + 3])

func flush():
    if _idx.size() > 0:
        RenderingServer.canvas_item_add_triangle_array(v.get_canvas_item(), _idx, _pts, _cols)
    _pts = PackedVector2Array()
    _cols = PackedColorArray()
    _idx = PackedInt32Array()

# ---- per map ----

func setup(sim, th: String):
    var m: Dictionary = sim.map
    var k := "%d/%d/%s" % [int(m.seed), m.grid.size(), th]
    if k == key:
        return
    key = k
    theme = th
    var tile: float = m.tile
    var r := RandomNumberGenerator.new()
    r.seed = hash("ambience/%d" % int(m.seed))
    # grass tufts on jungle floor (not under obstacles)
    grass.clear()
    bend.clear()
    var gc: Dictionary = fx("grass")
    var every := int(gc.get("every", 2))
    for y in range(0, m.rows, every):
        for x in range(0, m.cols, every):
            if not DungeonGen.floor_at(m, Vector2i(x, y)) or r.randf() > float(gc.chance):
                continue
            var base := (Vector2(x, y) + Vector2(r.randf_range(0.1, 0.9), r.randf_range(0.3, 0.9))) * tile
            var blades: Array = []
            for b in range(r.randi_range(int(gc.blades[0]), int(gc.blades[1]))):
                blades.append([r.randf_range(-9, 9), r.randf_range(float(gc.h[0]), float(gc.h[1])), col(gc.colors[r.randi() % gc.colors.size()])])
            grass.append([base, blades, r.randf() * TAU])
    grass.sort_custom(func(a, b): return a[0].y < b[0].y)
    # torches along the rooms' top walls and braziers round the boss arena's rune (dungeon)
    torches.clear()
    var tc: Dictionary = fx("torches")
    var posts: Array = []
    for dr in m.doors:
        for p in dr.posts:
            posts.append(Vector2i(p))
            torches.append([(Vector2(p) + Vector2(0.5, 0.3)) * tile, r.randf() * TAU, "post"])
    for room in m.rooms:
        var y: int = room.position.y - 1
        var x: int = room.position.x + r.randi_range(1, 3)
        while x < room.end.x - 1:
            var ok: bool = DungeonGen.in_map(m, Vector2i(x, y)) and m.grid[y * m.cols + x] == DungeonGen.WALL \
                and DungeonGen.floor_at(m, Vector2i(x, y + 1))
            for p in posts:
                if absi(p.x - x) <= 1 and absi(p.y - y) <= 1:
                    ok = false
            if ok:
                torches.append([(Vector2(x, y) + Vector2(0.5, 0.55)) * tile, r.randf() * TAU, "torch"])
                x += r.randi_range(int(tc.every[0]), int(tc.every[1]))
            else:
                x += 1
    rune_at = Vector2.INF
    if int(m.get("boss_room", -1)) >= 0:
        rune_at = (Vector2(m.boss_spot) + Vector2(0.5, 0.5)) * tile
        var nb := int(tc.get("braziers", 4))
        for i in range(nb):
            var a := TAU * (i + 0.5) / nb
            var p: Vector2 = rune_at + Vector2(cos(a), sin(a)) * float(tc.brazier_ring)
            if DungeonGen.floor_at(m, Vector2i(p / tile)):
                torches.append([p, r.randf() * TAU, "brazier"])
    puddles.clear()
    for o in m.obstacles:
        if str(o.kind) == "puddle":
            var rr: Rect2i = o.rect
            puddles.append([(Vector2(rr.position) + Vector2(rr.size) * 0.5) * tile, Vector2(rr.size) * tile * 0.5, r.randf_range(0.2, 2.0), -100.0])
    spots.clear()
    var sc: Dictionary = fx("sun_spots")
    var se := int(sc.get("every", 3))
    for y in range(0, m.rows, se):
        for x in range(0, m.cols, se):
            if DungeonGen.floor_at(m, Vector2i(x, y)) and r.randf() < float(sc.chance):
                spots.append([(Vector2(x, y) + Vector2(r.randf(), r.randf())) * tile, r.randf_range(float(sc.r[0]), float(sc.r[1])), r.randf() * TAU])
    corner_mesh = _corner_mesh(m)
    leaves.clear()
    flies.clear()
    motes.clear()
    mist.clear()
    flashes.clear()
    rings.clear()

# Dark corners: every floor tile's corners shaded by their distance (tiles) to the nearest wall,
# as one vertex-coloured mesh in field coordinates (built once per map).
func _corner_mesh(m: Dictionary) -> ArrayMesh:
    var cc: Dictionary = fx("corners")
    var depth := float(cc.get("depth", 1.6))
    var alpha := float(cc.get("alpha", 0.5))
    var cols: int = m.cols
    var rows: int = m.rows
    var dist := PackedFloat32Array()
    dist.resize(cols * rows)
    dist.fill(99.0)
    var q: Array = []
    for i in range(cols * rows):
        if m.grid[i] == DungeonGen.WALL:
            dist[i] = 0.0
            q.append(i)
    var qi := 0
    while qi < q.size():
        var i: int = q[qi]
        qi += 1
        if dist[i] >= depth + 1.0:
            continue
        var x := i % cols
        var y := i / cols
        for dd in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
            var nx: int = x + dd.x
            var ny: int = y + dd.y
            if nx < 0 or ny < 0 or nx >= cols or ny >= rows:
                continue
            var j := ny * cols + nx
            if dist[j] > dist[i] + 1.0:
                dist[j] = dist[i] + 1.0
                q.append(j)
    var dk := func(x: int, y: int) -> float:
        # a corner: the mean of the four tiles round it, 0 at a wall
        var s := 0.0
        for o in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(0, 0)]:
            var tx: int = clampi(x + o.x, 0, cols - 1)
            var ty: int = clampi(y + o.y, 0, rows - 1)
            s += minf(dist[ty * cols + tx], depth + 1.0)
        s = s / 4.0 - 0.5
        return alpha * clampf(1.0 - s / depth, 0.0, 1.0)
    var pts := PackedVector2Array()
    var cl := PackedColorArray()
    var tile: float = m.tile
    for y in range(rows):
        for x in range(cols):
            if m.grid[y * cols + x] == DungeonGen.WALL or dist[y * cols + x] > depth + 0.5:
                continue
            var a: float = dk.call(x, y)
            var b: float = dk.call(x + 1, y)
            var c: float = dk.call(x + 1, y + 1)
            var d: float = dk.call(x, y + 1)
            if a + b + c + d <= 0.001:
                continue
            var pa: Vector2 = v.scr(Vector2(x, y) * tile)
            var pb: Vector2 = v.scr(Vector2(x + 1, y) * tile)
            var pc: Vector2 = v.scr(Vector2(x + 1, y + 1) * tile)
            var pd: Vector2 = v.scr(Vector2(x, y + 1) * tile)
            pts.append_array([pa, pb, pc, pa, pc, pd])
            cl.append_array([Color(0, 0, 0.02, a), Color(0, 0, 0.02, b), Color(0, 0, 0.02, c), Color(0, 0, 0.02, a), Color(0, 0, 0.02, c), Color(0, 0, 0.02, d)])
    if pts.is_empty():
        return null
    var arr := []
    arr.resize(Mesh.ARRAY_MAX)
    arr[Mesh.ARRAY_VERTEX] = pts
    arr[Mesh.ARRAY_COLOR] = cl
    var mesh := ArrayMesh.new()
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
    return mesh

# ---- per frame ----

func update(dt: float, sim, events: Array, vis: Rect2):
    t += dt
    var boss = sim.find_mob(sim.boss_id) if sim.boss_id >= 0 else null
    var warn: bool = boss != null and (boss.get("tell") != null or boss.get("dash") != null)
    var uc: Dictionary = fx("ult_dim")
    if warn:
        ult = minf(1.0, ult + dt / maxf(0.01, float(uc.rise_sec)))
    else:
        ult = maxf(0.0, ult - dt / maxf(0.01, float(uc.fall_sec)))
    for e in events:
        var ty := str(e.type)
        if ty == "damage" and on("hit_flash") and v.impact.is_heavy(e, v.impact.cfg.heavy_tags):
            if flashes.size() < int(fx("hit_flash").max):
                flashes.append([v.scr(e.impact), t])
        elif ty in ["boss_leap", "boss_shift"] and on("land_quake"):
            quake_t0 = t
            for part in e.get("parts", []):
                if part.shape == "circle":
                    rings.append([v.scr(part.center), t])
    flashes = flashes.filter(func(f): return t - float(f[1]) < float(fx("hit_flash").sec))
    rings = rings.filter(func(r): return t - float(r[1]) < float(fx("land_quake").ring_sec))
    _particles(dt, vis)
    _grass_push(dt, sim)

func quake_offset() -> Vector2:
    var qc: Dictionary = fx("land_quake")
    var k := 1.0 - (t - quake_t0) / float(qc.sec)
    if k <= 0.0 or not on("land_quake"):
        return Vector2.ZERO
    var y := float(qc.px) * k * sin((t - quake_t0) * 55.0)
    return Vector2(0, roundf(y / 3.0) * 3.0)

func _wrap(p: Vector2, r: Rect2) -> Vector2:
    return Vector2(r.position.x + fposmod(p.x - r.position.x, r.size.x), r.position.y + fposmod(p.y - r.position.y, r.size.y))

func _particles(dt: float, vis: Rect2):
    var jungle := theme == "jungle"
    var area := vis.grow(40)
    if jungle and on("leaves"):
        var lc: Dictionary = fx("leaves")
        while leaves.size() < int(lc.count):
            leaves.append([Vector2(rng.randf_range(area.position.x, area.end.x), rng.randf_range(area.position.y, area.end.y)),
                rng.randf() * TAU, col(lc.colors[rng.randi() % lc.colors.size()]), rng.randf_range(float(lc.fall[0]), float(lc.fall[1]))])
        for l in leaves:
            l[0] = _wrap(l[0] + Vector2(sin(t * 1.4 + l[1]) * float(lc.sway) * dt + 8.0 * dt, float(l[3]) * dt), area)
    if jungle and on("fireflies"):
        var fc: Dictionary = fx("fireflies")
        while flies.size() < int(fc.count):
            flies.append([Vector2(rng.randf_range(area.position.x, area.end.x), rng.randf_range(area.position.y, area.end.y)), rng.randf() * TAU])
        for f in flies:
            var a: float = f[1] + sin(t * 0.7 + f[1] * 3.0) * 1.5
            f[0] = _wrap(f[0] + Vector2(cos(a), sin(a)) * float(fc.speed) * dt, area)
    if theme == "dungeon" and on("dust"):
        var dc: Dictionary = fx("dust")
        while motes.size() < int(dc.count):
            motes.append([Vector2(rng.randf_range(area.position.x, area.end.x), rng.randf_range(area.position.y, area.end.y)), rng.randf() * TAU])
        for d in motes:
            d[0] = _wrap(d[0] + Vector2(sin(t * 0.3 + d[1]) * float(dc.speed), cos(t * 0.23 + d[1]) * float(dc.speed) * 0.6 - 2.0) * dt, area)
    for p in puddles:
        if t >= float(p[2]):
            p[3] = t
            var pc: Dictionary = fx("puddles")
            p[2] = t + rng.randf_range(float(pc.drip_every[0]), float(pc.drip_every[1]))

func _grass_push(dt: float, sim):
    if theme != "jungle" or not on("grass"):
        return
    var gc: Dictionary = fx("grass")
    var pr := float(gc.push_r)
    var pts: Array = []
    for h in sim.heroes:
        if not h.down:
            pts.append(h.p)
    for k in bend.keys():
        var b: Array = bend[k]
        b[1] = 0.0
    if not pts.is_empty():
        var lo := _first_grass(pts.map(func(p): return p.y).min() - pr)
        var hi_y: float = pts.map(func(p): return p.y).max() + pr
        for i in range(lo, grass.size()):
            var g: Array = grass[i]
            if g[0].y > hi_y:
                break
            for p in pts:
                var d: Vector2 = g[0] - p
                if absf(d.x) < pr and absf(d.y) < pr * 0.6:
                    var push := float(gc.push) * signf(d.x if absf(d.x) > 1.0 else 1.0) * (1.0 - absf(d.x) / pr)
                    if not bend.has(i):
                        bend[i] = [0.0, 0.0]
                    if absf(push) > absf(float(bend[i][1])):
                        bend[i][1] = push
    var rec := float(gc.recover_sec)
    for k in bend.keys():
        var b: Array = bend[k]
        var target := float(b[1])
        if absf(target) > absf(float(b[0])):
            b[0] = lerpf(float(b[0]), target, minf(1.0, dt * 18.0))
        else:
            b[0] = move_toward(float(b[0]), target, float(gc.push) * dt / rec)
        if absf(float(b[0])) < 0.05 and target == 0.0:
            bend.erase(k)

func _first_grass(y: float) -> int:
    var lo := 0
    var hi := grass.size()
    while lo < hi:
        var mid := (lo + hi) / 2
        if grass[mid][0].y < y:
            lo = mid + 1
        else:
            hi = mid
    return lo

# ---- draw passes ----

# vis: the field rect on screen (field coordinates); gvis: the same in ground units.
func draw_ground(sim, vis: Rect2, gvis: Rect2, props: Array):
    var ys: float = sim.cfg.y_scale
    var jungle := theme == "jungle"
    var dungeon := theme == "dungeon"
    if dungeon and on("corners") and corner_mesh != null:
        v.draw_mesh(corner_mesh, null)
        _count("corners")
    if jungle and on("sun_spots"):
        var sc: Dictionary = fx("sun_spots")
        var ci := col(sc.color, float(sc.alpha))
        var co := col(sc.color, 0.0)
        for s in spots:
            if gvis.grow(100).has_point(s[0]):
                var sway := Vector2(sin(t * TAU * float(sc.sway_hz) + s[2]) * float(sc.sway), cos(t * 1.1 + s[2]) * float(sc.sway) * 0.4)
                var k: float = 0.75 + 0.25 * sin(t * 0.9 + s[2] * 2.0)
                fan(v.scr(s[0]) + sway, s[1] * k, s[1] * ys * k, ci, co, 16)
        flush()
        _count("sun_spots")
    if (jungle and on("mist")) or (dungeon and on("cold_mist")):
        var mc: Dictionary = fx("mist" if jungle else "cold_mist")
        while mist.size() < int(mc.count):
            mist.append([Vector2(rng.randf(), rng.randf()), rng.randf_range(float(mc.r[0]), float(mc.r[1])), rng.randf() * TAU])
        var drift := Vector2(float(mc.drift[0]), float(mc.drift[1])) * t
        var span := gvis.grow(320)
        var ci := col(mc.color, float(mc.alpha))
        var co := col(mc.color, 0.0)
        for b in mist:
            # each blob wanders over the visible span (wrapped), so the mist never runs out
            var p: Vector2 = span.position + Vector2(fposmod(b[0].x * span.size.x + drift.x + sin(t * 0.13 + b[2]) * 40.0, span.size.x),
                fposmod(b[0].y * span.size.y + drift.y, span.size.y))
            var k: float = 0.7 + 0.3 * sin(t * 0.21 + b[2])
            fan(v.scr(p), b[1], b[1] * ys * 0.8, Color(ci, ci.a * k), co, 20)
        flush()
        _count("mist" if jungle else "cold_mist")
    if dungeon and on("torches"):
        var tc: Dictionary = fx("torches")
        for tr in torches:
            if gvis.grow(80).has_point(tr[0]):
                _flame(v.scr(tr[0]), str(tr[2]), _flicker(float(tr[1]), float(tc.flicker)))
        _count("torches")
    if rune_at != Vector2.INF and on("rune") and gvis.grow(300).has_point(rune_at):
        var rc: Dictionary = fx("rune")
        var k := 0.6 + 0.4 * sin(t * TAU * float(rc.hz))
        var c: Vector2 = v.scr(rune_at)
        var tex = v._art_texture("rune")
        if tex != null:
            var size := Vector2(tex.get_width(), tex.get_height()) * float(v.dart().scale)
            v.draw_texture_rect(tex, Rect2((c - size * 0.5).round(), size), false, Color(0.6 + k, 1.2 + k, 2.0 + k, 0.35 + 0.35 * k))
        _count("rune")
    if on("puddles"):
        var pc: Dictionary = fx("puddles")
        var shine := col(pc.shine)
        for p in puddles:
            if not gvis.grow(80).has_point(p[0]):
                continue
            var c: Vector2 = v.scr(p[0])
            var hw: float = p[1].x * 0.6
            var gx := sin(t * 0.8 + p[0].x) * hw * 0.5
            v.draw_line(c + Vector2(gx - 12, -6), c + Vector2(gx + 12, -6), Color(shine, 0.55 + 0.25 * sin(t * 2.3 + p[0].y)), 3)
            v.draw_line(c + Vector2(gx + 18, 3), c + Vector2(gx + 27, 3), Color(shine, 0.4), 3)
            var age: float = t - float(p[3])
            if age >= 0.0 and age < 0.25:
                var dy := (1.0 - age / 0.25) * 90.0
                v.draw_rect(Rect2(c + Vector2(-gx * 0.3 - 1, -dy - 6), Vector2(3, 6)), Color(shine, 0.8))
            elif age >= 0.25 and age < 0.25 + float(pc.ring_sec):
                var k := (age - 0.25) / float(pc.ring_sec)
                _ellipse(c + Vector2(-gx * 0.3, 0), 6.0 + 34.0 * k, (6.0 + 34.0 * k) * 0.45, Color(shine, 0.7 * (1.0 - k)), 2.0)
        _count("puddles")
    if jungle and on("grass"):
        _draw_grass(gvis)
    if on("shadows"):
        var sh: Dictionary = fx("shadows")
        for it in props:
            var tex = v._art_texture(str(it[2].id))
            if tex == null:
                continue
            var w: float = tex.get_width() * float(v.dart().scale)
            var f: Vector2 = v.scr(it[2].foot) + Vector2(float(sh.offset[0]), float(sh.offset[1]))
            soft_shadow(f, w * float(sh.prop_w), w * float(sh.prop_h), float(sh.alpha))
        flush()
        _count("shadows")

func soft_shadow(f: Vector2, rx: float, ry: float, a: float):
    fan(f, rx, ry, Color(0, 0, 0, a), Color(0, 0, 0, 0.0), 18)
    fan(f, rx * 0.55, ry * 0.55, Color(0, 0, 0, a * 0.6), Color(0, 0, 0, 0.0), 14)

func _ellipse(c: Vector2, rx: float, ry: float, colr: Color, w: float):
    var pts := PackedVector2Array()
    for i in range(25):
        var a := TAU * i / 24.0
        pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
    v.draw_polyline(pts, colr, w)

func _flicker(phase: float, amount: float) -> float:
    # 0..1, a few incommensurate sines: no visible period
    var s := sin(t * 11.0 + phase) * 0.5 + sin(t * 17.3 + phase * 2.1) * 0.3 + sin(t * 5.1 + phase * 0.7) * 0.2
    return clampf(0.5 + 0.5 * s * (amount / 0.3), 0.0, 1.0)

func _flame(p: Vector2, kind: String, fl: float):
    var px := 3.0
    if kind == "torch":
        # an iron bracket on the wall face and a small flame
        v.draw_rect(Rect2(p + Vector2(-px, 6), Vector2(px * 2, px * 4)), Color("3a2a22"))
        v.draw_rect(Rect2(p + Vector2(-px * 2, 3), Vector2(px * 4, px)), Color("5c4a3c"))
    elif kind == "brazier":
        v.draw_rect(Rect2(p + Vector2(-px * 6, 0), Vector2(px * 12, px * 4)), Color("2a2233"))
        v.draw_rect(Rect2(p + Vector2(-px * 5, px * 4), Vector2(px * 10, px * 3)), Color("3e3346"))
        v.draw_rect(Rect2(p + Vector2(-px * 2, px * 7), Vector2(px * 4, px * 4)), Color("2a2233"))
    var big := 2.0 if kind == "brazier" else 1.0
    var h := (4.0 + 2.0 * fl) * big
    var base := p + Vector2(0, 2)
    v.draw_rect(Rect2((base + Vector2(-px * 2 * big, -px * h * 0.5)).round(), Vector2(px * 4 * big, px * h * 0.5)), Color("e8562a"))
    v.draw_rect(Rect2((base + Vector2(-px * big, -px * h * 0.85)).round(), Vector2(px * 2 * big, px * h * 0.7)), Color("ffb03a"))
    v.draw_rect(Rect2((base + Vector2(-px * 0.5 * big, -px * h * 0.55)).round(), Vector2(px * big, px * h * 0.35)), Color("fff2a8"))

func _draw_grass(gvis: Rect2):
    var gc: Dictionary = fx("grass")
    var segs := PackedVector2Array()
    var cl := PackedColorArray()
    var lo := _first_grass(gvis.position.y - 40)
    var wind := deg_to_rad(float(gc.wind))
    for i in range(lo, grass.size()):
        var g: Array = grass[i]
        if g[0].y > gvis.end.y + 40:
            break
        if g[0].x < gvis.position.x - 40 or g[0].x > gvis.end.x + 40:
            continue
        var b: Vector2 = v.scr(g[0])
        var push := float(bend[i][0]) if bend.has(i) else 0.0
        for bl in g[1]:
            var sway := sin(t * 1.6 + float(g[2]) + b.x * 0.013) * wind * float(bl[1]) + push * float(bl[1]) / 20.0
            var root: Vector2 = b + Vector2(float(bl[0]), 0)
            var tip: Vector2 = root + Vector2(sway, -float(bl[1]))
            var mid: Vector2 = root + Vector2(sway * 0.35, -float(bl[1]) * 0.55)
            segs.append_array([root.round(), mid.round(), mid.round(), tip.round()])
            cl.append(bl[2])
            cl.append(bl[2].lightened(0.15))
    if segs.size() > 0:
        v.draw_multiline_colors(segs, cl, 3.0)
    _count("grass")

func draw_air(sim, vis: Rect2):
    var jungle := theme == "jungle"
    if jungle and on("leaves"):
        for l in leaves:
            var flip := sin(t * 3.0 + l[1])
            var w := 6.0 if absf(flip) > 0.4 else 3.0
            v.draw_rect(Rect2(l[0].round(), Vector2(w, 3)), l[2])
        _count("leaves")
    if jungle and on("fireflies"):
        var fc: Dictionary = fx("fireflies")
        for f in flies:
            var k := 0.5 + 0.5 * sin(t * 2.2 + f[1] * 5.0)
            if k < 0.15:
                continue
            fan(f[0], 14.0, 14.0, col(fc.glow, 0.35 * k), col(fc.glow, 0.0), 10)
        flush()
        for f in flies:
            var k := 0.5 + 0.5 * sin(t * 2.2 + f[1] * 5.0)
            if k >= 0.15:
                v.draw_rect(Rect2(f[0].round() - Vector2(1.5, 1.5), Vector2(3, 3)), col(fc.color, k))
        _count("fireflies")
    if theme == "dungeon" and on("dust"):
        var dc: Dictionary = fx("dust")
        for d in motes:
            var k := 0.5 + 0.5 * sin(t * 1.3 + d[1] * 4.0)
            v.draw_rect(Rect2(d[0].round(), Vector2(3, 3)), col(dc.color, float(dc.alpha) * k))
        _count("dust")
    if on("hit_flash"):
        var hc: Dictionary = fx("hit_flash")
        for f in flashes:
            var k := 1.0 - (t - float(f[1])) / float(hc.sec)
            var r := float(hc.r) * (0.6 + 0.4 * (1.0 - k))
            fan(f[0], r, r * 0.8, col(hc.color, 0.85 * k), col(hc.color, 0.0), 16)
        flush()
        if not flashes.is_empty():
            _count("hit_flash")
    if on("land_quake"):
        var qc: Dictionary = fx("land_quake")
        for r in rings:
            var k := (t - float(r[1])) / float(qc.ring_sec)
            var rr := float(qc.ring_r) * (0.3 + 0.7 * k)
            _ellipse(r[0], rr, rr * float(sim.cfg.y_scale), Color(0.85, 0.75, 0.6, 0.7 * (1.0 - k)), 6.0)
        if not rings.is_empty():
            _count("land_quake")

# Light over the grade (so the colour grade does not wash it out): the squad's glow, the torch and
# brazier pools, the rune's glow; only where the fog lets the squad see (explored).
func draw_light(sim, gvis: Rect2, seen: Callable):
    var ys: float = sim.cfg.y_scale
    if on("glow"):
        var gc: Dictionary = fx("glow")
        var c: Vector2 = v.scr(sim.center)
        fan(c, float(gc.radius), float(gc.radius) * ys, col(gc.color, float(gc.alpha)), col(gc.color, 0.0), 28)
        _count("glow")
    if theme == "dungeon" and on("torches"):
        var tc: Dictionary = fx("torches")
        for tr in torches:
            if not gvis.grow(300).has_point(tr[0]) or not seen.call(tr[0]):
                continue
            var fl := _flicker(float(tr[1]), float(tc.flicker))
            var r: float = float(tc.r) * (1.35 if tr[2] == "brazier" else 1.0) * (0.92 + 0.08 * fl)
            var f: Vector2 = v.scr(tr[0]) + Vector2(0, 30)
            fan(f, r, r * 0.62, col(tc.color, float(tc.alpha) * (0.75 + 0.25 * fl)), col(tc.color, 0.0), 24)
            fan(f + Vector2(0, -24), r * 0.3, r * 0.25, col("fff0b0", 0.35 * (0.6 + 0.4 * fl)), col("fff0b0", 0.0), 14)
    if rune_at != Vector2.INF and on("rune") and gvis.grow(300).has_point(rune_at) and seen.call(rune_at):
        var rc: Dictionary = fx("rune")
        var k := 0.6 + 0.4 * sin(t * TAU * float(rc.hz))
        var c: Vector2 = v.scr(rune_at)
        fan(c, float(rc.r) * (0.9 + 0.1 * k), float(rc.r) * ys * (0.9 + 0.1 * k), col(rc.color, float(rc.alpha) * k), col(rc.color, 0.0), 32)
    flush()

func draw_grade(field: Rect2):
    var gr: Dictionary = fx("grade")
    if on("grade") and gr.has(theme):
        var g: Array = gr[theme]
        v.draw_rect(field, col(g[0], float(g[1])))
        _count("grade")
    if on("ult_dim") and ult > 0.001:
        var uc: Dictionary = fx("ult_dim")
        v.draw_rect(field, col(uc.color, float(uc.alpha) * ult))
        _count("ult_dim")

func draw_vignette(field: Rect2):
    if on("vignette"):
        var vc: Dictionary = fx("vignette")
        var c := field.get_center()
        var h := field.size * 0.5
        var inner := float(vc.inner)
        ring(c, h.x * inner * 1.2, h.y * inner * 1.2, h.x * 1.5, h.y * 1.5, col(vc.color, 0.0), col(vc.color, float(vc.alpha)), 48)
        flush()
        _count("vignette")
