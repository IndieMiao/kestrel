extends RefCounted
# KES-C-107 / C-111 experiment: seeded dungeon of big rooms joined by narrow corridors on a tile
# grid, scenery obstacles in the rooms, a hand-made boss arena. Pure logic, no Node.
#
# generate(cfg, seed, boss) with dungeon.json "map", "obstacles", "packs" and "boss_room":
# - With boss, the arena (boss_room.layout, one character a tile, see boss_room.legend) is put
#   along the top edge of the map first, at a random column.
# - Rooms of room_w x room_h tiles (each at least one and a half screens wide) are dropped at
#   random spots (room_gap tiles apart from each other and from the arena), joined by a minimum
#   spanning tree over their centres plus a few extra corridors (loop_chance for pairs closer
#   than loop_tiles); corridors are L shaped and `corridor` tiles wide. The arena is stamped over
#   the corridors (its walls win) and joined from its door ('D') straight down, then across, to
#   the nearest room below it. KES-C-116: legend "rivet" tiles are floor whose spots the map keeps
#   (map.rivets, tiles): the rivet trial of the chapter's ogre kits stands its rivets there.
# - The map is cropped to the carved area plus a wall margin.
# - The start room is the room nearest the map centre; a map needs a room at least reach_tiles
#   away left, right, above and below the start, every room (and the arena) reachable from it and
#   no doorway wider than two corridors (a corridor running along a room's side), else it is made
#   again from the same random stream (at most tries times).
# - Obstacles (obstacles.kinds: footprint in tiles, weight, whether they block sight) are dropped
#   in every room, about one per per_tiles floor tiles, wall_margin tiles inside the room's edge,
#   `spacing` floor tiles from each other (so a path of at least that width always goes round
#   them), door_clear tiles from any doorway and start_clear tiles from the start room's centre.
#   The arena's obstacles are its layout's.
# - Every room but the start gets enemy packs (one per packs.per_tiles floor tiles, between
#   packs.min and packs.max; at least packs.gap tiles apart), each size[0]..size[1] units picked
#   by weights, laid out round the pack's spot spacing apart, on free floor (each enemy's circle clear
#   of walls and obstacles, so it can stand on its spot again when it comes home).
# The same seed (and boss flag) always gives the same map.
#
# grid: PackedByteArray cols x rows (row-major): 0 wall, 1 floor, 2 obstacle that blocks sight,
# 3 obstacle that does not (water, rubble). Only floor is walkable. Positions are ground units
# (tile units x tile); a tile's centre is (x + 0.5, y + 0.5) x tile.

const WALL := 0
const FLOOR := 1
const BLOCK := 2
const LOW := 3
const DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

static func generate(cfg: Dictionary, seed: int, boss := false) -> Dictionary:
    var mc: Dictionary = cfg.map
    var rng := RandomNumberGenerator.new()
    rng.seed = hash("dungeon/%d%s" % [seed, "/boss" if boss else ""])
    var out := {}
    for k in range(maxi(1, int(mc.get("tries", 1)))):
        out = _one(cfg, rng, boss)
        out.tries = k + 1
        _doors(out)
        # A doorway wider than two corridors is a corridor running along a room's side: again.
        out.wide_doors = out.doors.filter(func(d): return d.room != out.boss_room and d.cells.size() > 2 * int(mc.corridor)).size()
        if out.four_ways and out.connected and out.wide_doors == 0:
            break
    out.seed = seed
    out.boss = boss
    _place_obstacles(cfg, out, rng)
    out.walk = bfs(out.grid, out.cols, out.rows, _mid(out.rooms[out.start]), -1)
    _place_packs(cfg, out, rng)
    _first_units(cfg, out, seed)
    _ensure_units(cfg, out, seed)
    return out

static func _one(cfg: Dictionary, rng: RandomNumberGenerator, boss: bool) -> Dictionary:
    var mc: Dictionary = cfg.map
    var cols := int(mc.cols)
    var rows := int(mc.rows)
    var grid := PackedByteArray()
    grid.resize(cols * rows)
    grid.fill(WALL)
    var gap := int(mc.room_gap)
    var arena := Rect2i()
    var layout: Array = cfg.boss_room.layout if boss else []
    if boss:
        var aw: int = str(layout[0]).length()
        var ah: int = layout.size()
        arena = Rect2i(rng.randi_range(2, cols - aw - 2), 2, aw, ah)
    var rooms: Array = []
    for a in range(int(mc.attempts)):
        if rooms.size() >= int(mc.rooms):
            break
        var w := rng.randi_range(int(mc.room_w[0]), int(mc.room_w[1]))
        var h := rng.randi_range(int(mc.room_h[0]), int(mc.room_h[1]))
        var r := Rect2i(rng.randi_range(2, cols - w - 2), rng.randi_range(2, rows - h - 2), w, h)
        var free := not (boss and r.grow(gap).intersects(arena))
        for o in rooms:
            if r.grow(gap).intersects(o):
                free = false
                break
        if free:
            rooms.append(r)
    for r in rooms:
        _carve(grid, cols, rows, r)
    # Minimum spanning tree (Prim) over room centres, Manhattan distance; then loops.
    var edges: Array = []
    var inside := {0: true}
    while inside.size() < rooms.size():
        var best := []
        var bd := INF
        for i in inside:
            for j in range(rooms.size()):
                if inside.has(j):
                    continue
                var d := _mdist(rooms[i], rooms[j])
                if d < bd:
                    bd = d
                    best = [i, j]
        inside[best[1]] = true
        edges.append(best)
    var tree := edges.size()
    for i in range(rooms.size()):
        for j in range(i + 1, rooms.size()):
            if edges.has([i, j]) or edges.has([j, i]):
                continue
            if _mdist(rooms[i], rooms[j]) <= float(mc.loop_tiles) and rng.randf() < float(mc.loop_chance):
                edges.append([i, j])
    var cw := int(mc.corridor)
    for e in edges:
        # Of the two L shapes, the one that runs less along the outside of a room (so a corridor
        # does not merge with a room's side into a wide opening); a coin on a tie.
        var a := _mid(rooms[e[0]])
        var b := _mid(rooms[e[1]])
        var coin := rng.randf() < 0.5
        var hx := _hug(rooms, _legs(a, b, cw, true))
        var hy := _hug(rooms, _legs(a, b, cw, false))
        _corridor(grid, cols, rows, a, b, cw, hx < hy or (hx == hy and coin))
    var arena_obs: Array = []
    var rivet_tiles: Array = []
    var boss_spot := Vector2i(-1, -1)
    if boss:
        var st := _stamp(cfg, grid, cols, arena, layout)
        arena_obs = st.obstacles
        boss_spot = st.boss
        rivet_tiles = st.rivets
        # Door: straight down from its middle, then across to the nearest room below.
        var door: Vector2i = st.door
        var target := -1
        for i in range(rooms.size()):
            var c := _mid(rooms[i])
            if c.y <= arena.end.y + 2:
                continue
            if target < 0 or Vector2(c).distance_to(Vector2(door)) < Vector2(_mid(rooms[target])).distance_to(Vector2(door)):
                target = i
        if target >= 0:
            _corridor(grid, cols, rows, door, _mid(rooms[target]), cw, false)
            _stamp(cfg, grid, cols, arena, layout)
        rooms.append(arena)
    # Crop to the carved tiles plus a margin of wall.
    var lo := Vector2i(cols, rows)
    var hi := Vector2i(-1, -1)
    for y in range(rows):
        for x in range(cols):
            if grid[y * cols + x] != WALL:
                lo = Vector2i(mini(lo.x, x), mini(lo.y, y))
                hi = Vector2i(maxi(hi.x, x), maxi(hi.y, y))
    var margin := int(mc.get("margin", 3))
    var off := lo - Vector2i(margin, margin)
    var ncols := hi.x - lo.x + 1 + 2 * margin
    var nrows := hi.y - lo.y + 1 + 2 * margin
    var g2 := PackedByteArray()
    g2.resize(ncols * nrows)
    g2.fill(WALL)
    for y in range(nrows):
        for x in range(ncols):
            var sx := x + off.x
            var sy := y + off.y
            if sx >= 0 and sy >= 0 and sx < cols and sy < rows:
                g2[y * ncols + x] = grid[sy * cols + sx]
    for i in range(rooms.size()):
        rooms[i] = Rect2i(rooms[i].position - off, rooms[i].size)
    for o in arena_obs:
        o.rect = Rect2i(o.rect.position - off, o.rect.size)
    if boss:
        boss_spot -= off
    for i in range(rivet_tiles.size()):
        rivet_tiles[i] = rivet_tiles[i] - off
    cols = ncols
    rows = nrows
    grid = g2
    var n_rooms := rooms.size() - (1 if boss else 0)
    # Start: the normal room nearest the map centre.
    var centre := Vector2(cols, rows) * 0.5
    var start := 0
    for i in range(n_rooms):
        if Vector2(_mid(rooms[i])).distance_to(centre) < Vector2(_mid(rooms[start])).distance_to(centre):
            start = i
    var dist := bfs(grid, cols, rows, _mid(rooms[start]), -1)
    var connected := true
    for i in range(rooms.size()):
        var c: Vector2i = boss_spot if (boss and i == n_rooms) else _mid(rooms[i])
        connected = connected and dist[_idx(cols, c)] >= 0
    var s := _mid(rooms[start])
    var reach := int(mc.reach_tiles)
    var ways := {"left": false, "right": false, "up": false, "down": false}
    for r in rooms:
        var c := _mid(r)
        ways.left = ways.left or c.x <= s.x - reach
        ways.right = ways.right or c.x >= s.x + reach
        ways.up = ways.up or c.y <= s.y - reach
        ways.down = ways.down or c.y >= s.y + reach
    return {"cols": cols, "rows": rows, "tile": float(mc.tile), "grid": grid, "rooms": rooms, "start": start,
        "boss_room": n_rooms if boss else -1, "boss_spot": boss_spot, "edges": edges, "tree_edges": tree, "ways": ways,
        "four_ways": ways.values().all(func(v): return v), "connected": connected, "packs": [],
        "obstacles": arena_obs, "doors": [], "rivets": rivet_tiles}

# The arena's layout written onto the grid at rect r. Returns its obstacles (same-letter blocks),
# the boss spot and the door's middle tile (on the bottom edge).
static func _stamp(cfg: Dictionary, grid: PackedByteArray, cols: int, r: Rect2i, layout: Array) -> Dictionary:
    var legend: Dictionary = cfg.boss_room.legend
    var kinds: Dictionary = cfg.obstacles.kinds
    var seen := {}
    var obs: Array = []
    var boss := r.position
    var door_cells: Array = []
    var rivets: Array = []
    for y in range(layout.size()):
        var row: String = layout[y]
        for x in range(row.length()):
            var ch := row[x]
            var t := r.position + Vector2i(x, y)
            var what: String = str(legend.get(ch, "wall"))
            match what:
                "wall":
                    grid[t.y * cols + t.x] = WALL
                "floor":
                    grid[t.y * cols + t.x] = FLOOR
                "boss":
                    grid[t.y * cols + t.x] = FLOOR
                    boss = t
                "door":
                    grid[t.y * cols + t.x] = FLOOR
                    door_cells.append(t)
                "rivet":
                    grid[t.y * cols + t.x] = FLOOR      # KES-C-116: a rivet trial spot (floor)
                    rivets.append(t)
                _:
                    grid[t.y * cols + t.x] = BLOCK if bool(kinds[what].blocks_sight) else LOW
                    if not seen.has(t):
                        # The block of this letter starting here (extends right, then down).
                        var w := 0
                        while x + w < row.length() and row[x + w] == ch:
                            w += 1
                        var h := 0
                        while y + h < layout.size() and str(layout[y + h]).length() > x and str(layout[y + h])[x] == ch:
                            h += 1
                        for yy in range(h):
                            for xx in range(w):
                                seen[t + Vector2i(xx, yy)] = true
                        obs.append({"kind": what, "rect": Rect2i(t, Vector2i(w, h))})
    var door := r.position + Vector2i(r.size.x / 2, r.size.y - 1)
    if not door_cells.is_empty():
        var sum := Vector2i.ZERO
        for c in door_cells:
            sum += c
        door = Vector2i(sum.x / door_cells.size(), door_cells[0].y)
    return {"obstacles": obs, "boss": boss, "door": door, "rivets": rivets}

static func _carve(grid: PackedByteArray, cols: int, rows: int, r: Rect2i):
    for y in range(maxi(1, r.position.y), mini(rows - 1, r.end.y)):
        for x in range(maxi(1, r.position.x), mini(cols - 1, r.end.x)):
            grid[y * cols + x] = FLOOR

static func _corridor(grid: PackedByteArray, cols: int, rows: int, a: Vector2i, b: Vector2i, w: int, x_first: bool):
    for r in _legs(a, b, w, x_first):
        _carve(grid, cols, rows, r)

# The two rects of an L corridor w wide from a to b.
static func _legs(a: Vector2i, b: Vector2i, w: int, x_first: bool) -> Array:
    var lo := -int(floor((w - 1) / 2.0))
    var corner := Vector2i(b.x, a.y) if x_first else Vector2i(a.x, b.y)
    var out: Array = []
    for leg in [[a, corner], [corner, b]]:
        var p: Vector2i = leg[0]
        var q: Vector2i = leg[1]
        var r := Rect2i(Vector2i(mini(p.x, q.x), mini(p.y, q.y)), Vector2i(absi(p.x - q.x) + 1, absi(p.y - q.y) + 1))
        out.append(Rect2i(r.position + Vector2i(lo, lo), r.size + Vector2i(w - 1, w - 1)))
    return out

# Corridor tiles just outside a room (in its one-tile ring): how much the corridor hugs rooms.
static func _hug(rooms: Array, legs: Array) -> int:
    var n := 0
    for r in legs:
        for y in range(r.position.y, r.end.y):
            for x in range(r.position.x, r.end.x):
                var t := Vector2i(x, y)
                for o in rooms:
                    if o.grow(1).has_point(t) and not o.has_point(t):
                        n += 1
                        break
    return n

static func _mid(r: Rect2i) -> Vector2i:
    return r.position + r.size / 2

static func _mdist(a: Rect2i, b: Rect2i) -> float:
    var p := _mid(a) - _mid(b)
    return float(absi(p.x) + absi(p.y))

static func _idx(cols: int, t: Vector2i) -> int:
    return t.y * cols + t.x

# Walk distance in tiles from t over the floor (4 neighbours); -1 where it does not reach.
# limit >= 0 stops the search that many steps out.
static func bfs(grid: PackedByteArray, cols: int, rows: int, t: Vector2i, limit: int) -> PackedInt32Array:
    var d := PackedInt32Array()
    d.resize(cols * rows)
    d.fill(-1)
    if t.x < 0 or t.y < 0 or t.x >= cols or t.y >= rows or grid[t.y * cols + t.x] != FLOOR:
        return d
    var q := PackedInt32Array([t.y * cols + t.x])
    d[q[0]] = 0
    var head := 0
    while head < q.size():
        var i: int = q[head]
        head += 1
        var di: int = d[i]
        if limit >= 0 and di >= limit:
            continue
        var x := i % cols
        var y := i / cols
        if x + 1 < cols and grid[i + 1] == FLOOR and d[i + 1] < 0:
            d[i + 1] = di + 1
            q.append(i + 1)
        if x > 0 and grid[i - 1] == FLOOR and d[i - 1] < 0:
            d[i - 1] = di + 1
            q.append(i - 1)
        if y + 1 < rows and grid[i + cols] == FLOOR and d[i + cols] < 0:
            d[i + cols] = di + 1
            q.append(i + cols)
        if y > 0 and grid[i - cols] == FLOOR and d[i - cols] < 0:
            d[i - cols] = di + 1
            q.append(i - cols)
    return d

# ---- doorways: runs of floor just outside a room's edge (where a corridor comes in) ----

static func _doors(m: Dictionary):
    var doors: Array = []
    for ri in range(m.rooms.size()):
        var r: Rect2i = m.rooms[ri]
        if ri == m.boss_room:
            # The arena's own walls are irregular: its door is the floor run on its bottom edge.
            var y: int = r.end.y - 1
            var cells: Array = []
            for x in range(r.position.x, r.end.x):
                if floor_at(m, Vector2i(x, y)):
                    cells.append(Vector2i(x, y))
            if not cells.is_empty():
                doors.append({"room": ri, "side": "down", "cells": cells,
                    "posts": [cells[0] + Vector2i(-1, 0), cells[-1] + Vector2i(1, 0)]})
            continue
        for side in ["up", "down", "left", "right"]:
            var ring: Array = []
            match side:
                "up": for x in range(r.position.x, r.end.x): ring.append(Vector2i(x, r.position.y - 1))
                "down": for x in range(r.position.x, r.end.x): ring.append(Vector2i(x, r.end.y))
                "left": for y in range(r.position.y, r.end.y): ring.append(Vector2i(r.position.x - 1, y))
                "right": for y in range(r.position.y, r.end.y): ring.append(Vector2i(r.end.x, y))
            var run: Array = []
            for i in range(ring.size() + 1):
                var open: bool = i < ring.size() and floor_at(m, ring[i])
                if open:
                    run.append(ring[i])
                    continue
                if not run.is_empty():
                    var step: Vector2i = (Vector2i(1, 0) if side in ["up", "down"] else Vector2i(0, 1))
                    var posts: Array = []
                    for p in [run[0] - step, run[-1] + step]:
                        if in_map(m, p) and m.grid[p.y * m.cols + p.x] == WALL:
                            posts.append(p)
                    doors.append({"room": ri, "side": side, "cells": run, "posts": posts})
                    run = []
    m.doors = doors

# ---- obstacles ----

static func _place_obstacles(cfg: Dictionary, m: Dictionary, rng: RandomNumberGenerator):
    var oc: Dictionary = cfg.obstacles
    var kinds: Dictionary = oc.kinds
    var names: Array = kinds.keys()
    names.sort()
    var total := 0.0
    for n in names:
        total += float(kinds[n].weight)
    var margin := int(oc.wall_margin)
    var spacing := int(oc.spacing)
    var door_clear := float(oc.door_clear)
    var s := _mid(m.rooms[m.start])
    for ri in range(m.rooms.size()):
        if ri == m.boss_room:
            continue
        var r: Rect2i = m.rooms[ri]
        var want := int(r.get_area() / float(oc.per_tiles))
        var placed := 0
        for a in range(want * int(oc.get("attempts_per", 12))):
            if placed >= want:
                break
            var x := rng.randf() * total
            var kind: String = names[-1]
            for nm in names:
                x -= float(kinds[nm].weight)
                if x < 0.0:
                    kind = nm
                    break
            var size := Vector2i(int(kinds[kind].size[0]), int(kinds[kind].size[1]))
            if rng.randf() < 0.5 and bool(kinds[kind].get("turn", false)):
                size = Vector2i(size.y, size.x)
            var lo := r.position + Vector2i(margin, margin)
            var hi := r.end - Vector2i(margin, margin) - size
            if hi.x < lo.x or hi.y < lo.y:
                continue
            var f := Rect2i(Vector2i(rng.randi_range(lo.x, hi.x), rng.randi_range(lo.y, hi.y)), size)
            if ri == m.start and Vector2(f.get_center()).distance_to(Vector2(s)) < float(oc.start_clear):
                continue
            var ok := true
            var g := f.grow(spacing)
            for yy in range(g.position.y, g.end.y):
                for xx in range(g.position.x, g.end.x):
                    if not floor_at(m, Vector2i(xx, yy)):
                        ok = false
            if ok:
                for d in m.doors:
                    for c in d.cells:
                        if _rect_dist(f, c) < door_clear:
                            ok = false
            if not ok:
                continue
            var code := BLOCK if bool(kinds[kind].blocks_sight) else LOW
            for yy in range(f.position.y, f.end.y):
                for xx in range(f.position.x, f.end.x):
                    m.grid[yy * m.cols + xx] = code
            m.obstacles.append({"kind": kind, "rect": f, "room": ri})
            placed += 1

static func _rect_dist(f: Rect2i, c: Vector2i) -> float:
    var dx := maxi(0, maxi(f.position.x - c.x, c.x - (f.end.x - 1)))
    var dy := maxi(0, maxi(f.position.y - c.y, c.y - (f.end.y - 1)))
    return Vector2(dx, dy).length()

# ---- packs ----

static func _place_packs(cfg: Dictionary, m: Dictionary, rng: RandomNumberGenerator):
    var pc: Dictionary = cfg.packs
    var late := room_late(cfg, m)
    for ri in range(m.rooms.size()):
        if ri == m.start or ri == m.boss_room:
            continue
        # KES-C-131: a farther room (late) adds packs.late.weights to the stage's own; the picks
        # take one draw per unit either way, so where packs stand does not change.
        var wt := room_weights(pc, late.has(ri))
        var names: Array = wt.keys()
        names.sort()
        var total := 0.0
        for nm in names:
            total += float(wt[nm])
        var r: Rect2i = m.rooms[ri]
        var n := clampi(int(round(r.get_area() / float(pc.per_tiles))), int(pc.min), int(pc.max))
        var spots: Array = []
        for a in range(80):
            if spots.size() >= n:
                break
            var t := Vector2i(rng.randi_range(r.position.x + 2, r.end.x - 3), rng.randi_range(r.position.y + 2, r.end.y - 3))
            if not _free_round(m, t, 1):
                continue
            var far := true
            for o in spots:
                if Vector2(o).distance_to(Vector2(t)) < float(pc.gap):
                    far = false
            if far:
                spots.append(t)
        for t in spots:
            var centre := centre_of(m, t)
            var size := rng.randi_range(int(pc.size[0]), int(pc.size[1]))
            var units: Array = []
            for u in range(size):
                var x := rng.randf() * total
                var pick: String = names[-1]
                for nm in names:
                    x -= float(wt[nm])
                    if x < 0.0:
                        pick = nm
                        break
                units.append([pick, resolve(m, _spot(m, r, centre, u, float(pc.spacing), rng), float(cfg.ai.mob_radius) + 2.0)])
            m.packs.append({"room": ri, "center": centre, "units": units})

# KES-C-131: the unit weights of a room: packs.weights, plus packs.late.weights in a late room.
static func room_weights(pc: Dictionary, late: bool) -> Dictionary:
    var wt: Dictionary = pc.weights.duplicate()
    if late:
        var lw: Dictionary = pc.get("late", {}).get("weights", {})
        for k in lw:
            wt[k] = float(wt.get(k, 0.0)) + float(lw[k])
    return wt

# KES-C-131: the pack rooms whose walk from the start is in the farthest share (packs.late.from:
# 0.5 = the farther half; rooms ranked by walk distance, the nearest 0, the farthest 1); {} without
# packs.late.
static func room_late(cfg: Dictionary, m: Dictionary) -> Dictionary:
    var lt: Dictionary = cfg.packs.get("late", {})
    if lt.is_empty():
        return {}
    var depth := room_depths(m)
    var out := {}
    for i in range(depth.size()):
        var k := float(i) / float(maxi(1, depth.size() - 1)) if depth.size() > 1 else 1.0
        if k >= float(lt.get("from", 0.5)) - 0.0001:
            out[depth[i][1]] = true
    return out

# The pack rooms (not the start, not the arena) nearest first: [[walk from the start, room], ...].
static func room_depths(m: Dictionary) -> Array:
    var depth := []
    for ri in range(m.rooms.size()):
        if ri == m.start or ri == m.boss_room:
            continue
        var r: Rect2i = m.rooms[ri]
        var best := 1 << 30
        for y in range(r.position.y, r.end.y):
            for x in range(r.position.x, r.end.x):
                var d: int = m.walk[y * m.cols + x]
                if d >= 0 and d < best:
                    best = d
        depth.append([best, ri])
    depth.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
    return depth

# KES-C-133 packs.first {rooms: k, units: {unit: n}}: each of the k pack rooms nearest the start (by
# walk; default 1) holds at least n of each unit: other units of its packs turn into them (never one
# first asks for), one a pack in turn from the pack nearest the start, picked on their own random
# stream; packs.ensure leaves the units it set alone (m.first_set). Where packs stand and how many
# units each has does not change.
static func _first_units(cfg: Dictionary, m: Dictionary, seed: int):
    var fc: Dictionary = cfg.packs.get("first", {})
    var want: Dictionary = fc.get("units", {})
    if want.is_empty():
        return
    m.first_set = []
    var rng := RandomNumberGenerator.new()
    rng.seed = hash("dungeon-first/%d%s" % [seed, "/boss" if m.boss else ""])
    var names: Array = want.keys()
    names.sort()
    var depth := room_depths(m)
    for k in range(mini(int(fc.get("rooms", 1)), depth.size())):
        var room: int = depth[k][1]
        var order: Array = []
        for pi in range(m.packs.size()):
            if int(m.packs[pi].room) == room:
                var t := tile_of(m, m.packs[pi].center)
                order.append([int(m.walk[t.y * m.cols + t.x]), pi])
        order.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
        var turn := 0
        for u in names:
            var have := 0
            for o in order:
                for x in m.packs[o[1]].units:
                    if str(x[0]) == u:
                        have += 1
            while have < int(want[u]):
                var slot = null
                for i in range(order.size()):
                    var pi: int = order[(turn + i) % order.size()][1]
                    var cands: Array = []
                    for ui in range(m.packs[pi].units.size()):
                        if not want.has(str(m.packs[pi].units[ui][0])):
                            cands.append(ui)
                    if not cands.is_empty():
                        slot = [pi, cands[rng.randi() % cands.size()]]
                        turn += i + 1
                        break
                if slot == null:
                    break
                m.packs[slot[0]].units[slot[1]][0] = u
                m.first_set.append(slot)
                have += 1

# KES-C-131 packs.ensure {unit: n}: a map with fewer than n of that unit turns other units of its
# packs into it (in rooms whose weights have it, never a unit ensure asks for), picked on their own
# random stream, so the rest of the map stays as it was. Each new enemy is on every default map.
static func _ensure_units(cfg: Dictionary, m: Dictionary, seed: int):
    var pc: Dictionary = cfg.packs
    var want: Dictionary = pc.get("ensure", {})
    if want.is_empty():
        return
    var rng := RandomNumberGenerator.new()
    rng.seed = hash("dungeon-ensure/%d%s" % [seed, "/boss" if m.boss else ""])
    var late := room_late(cfg, m)
    var names: Array = want.keys()
    names.sort()
    for u in names:
        var have := 0
        for p in m.packs:
            for x in p.units:
                if str(x[0]) == u:
                    have += 1
        while have < int(want[u]):
            var cands: Array = []
            for pi in range(m.packs.size()):
                var p: Dictionary = m.packs[pi]
                if not room_weights(pc, late.has(int(p.room))).has(u):
                    continue
                for ui in range(p.units.size()):
                    if not want.has(str(p.units[ui][0])) and not m.get("first_set", []).has([pi, ui]):
                        cands.append([pi, ui])
            if cands.is_empty():
                break
            var c: Array = cands[rng.randi() % cands.size()]
            m.packs[c[0]].units[c[1]][0] = u
            have += 1

static func _free_round(m: Dictionary, t: Vector2i, r: int) -> bool:
    for dy in range(-r, r + 1):
        for dx in range(-r, r + 1):
            if not floor_at(m, t + Vector2i(dx, dy)):
                return false
    return true

# Unit u of a pack: the centre, then rings of 6, 12 ... spacing apart, a little jitter, kept
# one tile inside the room and on free floor.
static func _spot(m: Dictionary, r: Rect2i, centre: Vector2, u: int, spacing: float, rng: RandomNumberGenerator) -> Vector2:
    var tile: float = m.tile
    var p := centre
    if u > 0:
        var ring := 1
        var k := u - 1
        while k >= 6 * ring:
            k -= 6 * ring
            ring += 1
        var a := TAU * k / (6.0 * ring) + rng.randf_range(-0.2, 0.2)
        p = centre + Vector2(cos(a), sin(a)) * spacing * ring
    var lo := (Vector2(r.position) + Vector2.ONE) * tile
    var hi := (Vector2(r.end) - Vector2.ONE) * tile
    p = p.clamp(lo, hi)
    if not floor_at(m, tile_of(m, p)):
        p = nearest_floor(m, p)
    return p

# ---- queries ----

static func tile_of(m: Dictionary, p: Vector2) -> Vector2i:
    return Vector2i(floori(p.x / m.tile), floori(p.y / m.tile))

static func in_map(m: Dictionary, t: Vector2i) -> bool:
    return t.x >= 0 and t.y >= 0 and t.x < m.cols and t.y < m.rows

static func floor_at(m: Dictionary, t: Vector2i) -> bool:
    return t.x >= 0 and t.y >= 0 and t.x < m.cols and t.y < m.rows and m.grid[t.y * m.cols + t.x] == FLOOR

# Sight passes over floor and low obstacles (water, rubble).
static func sight_at(m: Dictionary, t: Vector2i) -> bool:
    if t.x < 0 or t.y < 0 or t.x >= m.cols or t.y >= m.rows:
        return false
    var v: int = m.grid[t.y * m.cols + t.x]
    return v == FLOOR or v == LOW

static func centre_of(m: Dictionary, t: Vector2i) -> Vector2:
    return (Vector2(t) + Vector2(0.5, 0.5)) * m.tile

static func room_centre(m: Dictionary, i: int) -> Vector2:
    if i == m.get("boss_room", -1):
        return centre_of(m, m.boss_spot)
    return centre_of(m, _mid(m.rooms[i]))

# Clear line of sight from a to b (samples a third of a tile apart).
static func los(m: Dictionary, a: Vector2, b: Vector2) -> bool:
    var d := a.distance_to(b)
    var n := maxi(1, ceili(d / (m.tile / 3.0)))
    for k in range(n + 1):
        if not sight_at(m, tile_of(m, a.lerp(b, float(k) / n))):
            return false
    return true

# A circle of radius r can go straight from a to b over the floor: the centre line and the two
# lines r to each side are all on walkable tiles.
static func clear_path(m: Dictionary, a: Vector2, b: Vector2, r: float) -> bool:
    var d := b - a
    var l := d.length()
    if l < 0.001:
        return floor_at(m, tile_of(m, a))
    var side := Vector2(-d.y, d.x) / l * r * 0.9
    var n := maxi(1, ceili(l / (m.tile / 3.0)))
    for k in range(n + 1):
        var p := a.lerp(b, float(k) / n)
        for q in [p, p + side, p - side]:
            if not floor_at(m, tile_of(m, q)):
                return false
    return true

# p pushed out of the walls round it (a circle of radius r; outside the map counts as wall).
static func resolve(m: Dictionary, p: Vector2, r: float) -> Vector2:
    var tile: float = m.tile
    for it in range(3):
        var moved := false
        var t0 := tile_of(m, p - Vector2(r, r))
        var t1 := tile_of(m, p + Vector2(r, r))
        for ty in range(t0.y, t1.y + 1):
            for tx in range(t0.x, t1.x + 1):
                if floor_at(m, Vector2i(tx, ty)):
                    continue
                var box := Rect2(Vector2(tx, ty) * tile, Vector2(tile, tile))
                var q := Vector2(clampf(p.x, box.position.x, box.end.x), clampf(p.y, box.position.y, box.end.y))
                var d := p - q
                var l := d.length()
                if l >= r:
                    continue
                if l > 0.0001:
                    p = q + d / l * r
                else:
                    # Centre inside the wall tile: out through the nearest side that has floor.
                    p = _out_of(m, Vector2i(tx, ty), p, r)
                moved = true
        if not moved:
            break
    if not floor_at(m, tile_of(m, p)):
        p = nearest_floor(m, p)
    return p

# KES-C-111: move a circle of radius r from p by step (a vector), sliding along walls and
# obstacles. The straight move is pushed out of the walls; when that keeps less than `keep` of
# the step's progress:
# - corner nudge: if the circle shifted sideways (either side, at most nudge x r, probed at up
#   to six offsets) could then go on, it moves that way at full speed (a circle that is mostly
#   over a corridor's mouth or past a corner slips round it instead of stopping dead);
# - else the step is tried turned by each of `turns` degrees both ways (shortened by the cosine)
#   and the one that gets furthest along wins (sliding along a wall at an angle).
static func slide(m: Dictionary, p: Vector2, step: Vector2, r: float, turns: Array = [25.0, 45.0, 65.0], keep := 0.6, nudge := 1.6) -> Vector2:
    var l := step.length()
    if l < 0.0001:
        return resolve(m, p, r)
    var dir := step / l
    var best := resolve(m, p + step, r)
    var best_gain := (best - p).dot(dir)
    if best_gain >= keep * l:
        return best
    if l < 0.5:
        return best             # a creep to the edge of reach: nothing to slide round
    if not turns.is_empty() and nudge > 0.0:
        var side := Vector2(-dir.y, dir.x)
        var probe := maxf(l, nudge * r / 6.0)      # at most 6 side offsets each way
        var n := ceili(nudge * r / probe)
        for k in range(1, n + 1):
            var off := minf(k * probe, nudge * r)
            for sgn in [1.0, -1.0]:
                var q := resolve(m, p + side * off * sgn, r)
                if q.distance_to(p + side * off * sgn) > 0.5:
                    continue        # that side is walled at this offset
                var f := resolve(m, q + step, r)
                if (f - q).dot(dir) >= keep * l:
                    return resolve(m, p + side * sgn * minf(l, off), r)
    for deg in turns:
        for sgn in [1.0, -1.0]:
            var a: float = deg_to_rad(float(deg)) * sgn
            var q := resolve(m, p + step.rotated(a) * cos(a), r)
            var gain := (q - p).dot(dir)
            if gain > best_gain + 0.01:
                best_gain = gain
                best = q
    return best

static func _out_of(m: Dictionary, t: Vector2i, p: Vector2, r: float) -> Vector2:
    var tile: float = m.tile
    var box := Rect2(Vector2(t) * tile, Vector2(tile, tile))
    var best := p
    var bd := INF
    for d in DIRS:
        if not floor_at(m, t + d):
            continue
        var q := p
        if d.x > 0: q.x = box.end.x + r
        if d.x < 0: q.x = box.position.x - r
        if d.y > 0: q.y = box.end.y + r
        if d.y < 0: q.y = box.position.y - r
        if q.distance_to(p) < bd:
            bd = q.distance_to(p)
            best = q
    return best

# Centre of the nearest floor tile (rings outward).
static func nearest_floor(m: Dictionary, p: Vector2) -> Vector2:
    var t := tile_of(m, p)
    for ring in range(0, maxi(m.cols, m.rows)):
        var best := Vector2.INF
        for dy in range(-ring, ring + 1):
            for dx in range(-ring, ring + 1):
                if maxi(absi(dx), absi(dy)) != ring:
                    continue
                var q := t + Vector2i(dx, dy)
                if floor_at(m, q) and centre_of(m, q).distance_to(p) < best.distance_to(p):
                    best = centre_of(m, q)
        if best != Vector2.INF:
            return best
    return p

# Next point to walk to from p down the distance field (bfs to the goal): the farthest of the
# next `ahead` tiles on the way that a circle of radius r can reach straight, else the next tile.
# Vector2.INF when p's tile is not on the field.
static func descend(m: Dictionary, field: PackedInt32Array, p: Vector2, ahead: int, r := 0.0) -> Vector2:
    var t := tile_of(m, p)
    if not floor_at(m, t) or field[t.y * m.cols + t.x] < 0:
        return Vector2.INF
    var path: Array = []
    var cur := t
    for k in range(ahead):
        var here: int = field[cur.y * m.cols + cur.x]
        if here == 0:
            break
        var best := cur
        var bv := here
        for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
            var q: Vector2i = cur + d
            if not floor_at(m, q):
                continue
            if d.x != 0 and d.y != 0 and not (floor_at(m, cur + Vector2i(d.x, 0)) and floor_at(m, cur + Vector2i(0, d.y))):
                continue    # no corner cutting
            var v: int = field[q.y * m.cols + q.x]
            if v >= 0 and v < bv:
                bv = v
                best = q
        if best == cur:
            break
        path.append(best)
        cur = best
    if path.is_empty():
        return centre_of(m, t)
    for k in range(path.size() - 1, 0, -1):
        var c := centre_of(m, path[k])
        if (clear_path(m, p, c, r) if r > 0.0 else los(m, p, c)):
            return c
    return centre_of(m, path[0])
