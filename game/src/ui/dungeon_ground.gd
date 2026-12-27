extends RefCounted
# KES-C-111 (KES-C-116: the chapter's dungeons, formerly the experiment): the dungeon map baked into one pixel-art image. Used by the
# view (src/ui/dungeon_view.gd) and the map sheets (tests/c111_map_sheet.gd).
#
# dungeon.json art: textures and sprites from art.dir/<theme> (tools/dungeon_art.py, PixelLab,
# snapped to kestrel32; themes "jungle" and "dungeon", the same file names in each). One tile is cell_px art pixels (20 x 14: 60 ground units at the view's y_scale 0.7),
# shown at art.scale (3, like every other sprite), so the art stays on whole pixels. Floor tiles
# (and the floor under obstacles) take the seamless floor texture at their place in the world; a
# wall tile with floor in front of it (south) is a wall face (wall_face texture under a
# face_rim_px rim of wall top), other wall tiles next to floor are wall top, the rest is void (or
# wall top too, with the theme's fill_walls: the jungle's canopy).
# Wall tops get a dark outline toward the floor, the floor a soft shadow under the walls. Flat
# things (puddles, rubble, bones, the boss arena's rune seal) are baked in; standing ones
# (pillars, crates, the torch posts at doorways) are sprites the view sorts with the units by
# their foot (standing_props). Without the art files it falls back to C-107's colour blocks.
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")

static var _imgs := {}

static func art_path(d: Dictionary, theme: String, id: String) -> String:
    return "%s/%s/%s.png" % [str(d.art.dir), theme, id]

static func art_img(d: Dictionary, id: String, theme: String) -> Image:
    var path := art_path(d, theme, id)
    if not _imgs.has(path):
        # Kept as plain PNG files (importer "keep", like every pixel pack), read straight from disk.
        var img: Image = null
        if FileAccess.file_exists(path):
            img = Image.new()
            if img.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) != OK:
                img = null
            else:
                img.convert(Image.FORMAT_RGBA8)
        _imgs[path] = img
    return _imgs[path]

# An image tiled so that any cell-sized rectangle at (x mod w, y mod h) lies inside it.
static func _tiled(src: Image, cw: int, ch: int) -> Image:
    var w := src.get_width()
    var h := src.get_height()
    var big := Image.create(w + cw, h + ch, false, Image.FORMAT_RGBA8)
    for oy in [0, h]:
        for ox in [0, w]:
            big.blit_rect(src, Rect2i(0, 0, w, h), Vector2i(ox, oy))
    return big

static func _col(d: Dictionary, k: String, theme := "") -> Color:
    var th: Dictionary = d.art.themes.get(theme, {})
    if k == "void" and th.has("void"):
        return Color(str(th.void))
    if k == "wall_edge" and th.has("edge"):
        return Color(str(th.edge))
    return Color(str(d.view.colors[k]))

static func bake(d: Dictionary, m: Dictionary, theme: String, canopy := true) -> Image:
    var a: Dictionary = d.art
    var cw := int(a.cell_px[0])
    var ch := int(a.cell_px[1])
    var cols: int = m.cols
    var rows: int = m.rows
    var img := Image.create(cols * cw, rows * ch, false, Image.FORMAT_RGBA8)
    img.fill(_col(d, "void", theme))
    var fl := art_img(d, "floor", theme)
    var top := art_img(d, "wall_top", theme)
    var face := art_img(d, "wall_face", theme)
    if fl == null or top == null or face == null:
        return _plain(d, m, img, cw, ch)
    var flt := _tiled(fl, cw, ch)
    var topt := _tiled(top, cw, ch)
    var facet := _tiled(face, cw, ch)
    var rim := int(a.face_rim_px)
    var fill := bool(a.themes.get(theme, {}).get("fill_walls", false))   # the jungle: canopy all over
    # KES-C-113: the jungle's walls as layered canopies and bushes instead of the repeated wall_top.
    var cano: Dictionary = a.themes.get(theme, {}).get("canopy", {})
    var layered := canopy and not cano.is_empty() and bool(cano.get("on", true))
    if layered:
        fill = false
    var ink := _col(d, "wall_edge", theme)
    var g: PackedByteArray = m.grid
    var solid := func(x: int, y: int) -> bool:
        return x < 0 or y < 0 or x >= cols or y >= rows or g[y * cols + x] == DungeonGen.WALL
    for y in range(rows):
        for x in range(cols):
            var at := Vector2i(x * cw, y * ch)
            if not solid.call(x, y):
                img.blit_rect(flt, Rect2i(at.x % fl.get_width(), at.y % fl.get_height(), cw, ch), at)
                continue
            var near := false
            for dd in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
                if not solid.call(x + dd.x, y + dd.y):
                    near = true
                    break
            if not near:
                if fill:
                    img.blit_rect(topt, Rect2i(at.x % top.get_width(), at.y % top.get_height(), cw, ch), at)
                elif layered:
                    img.fill_rect(Rect2i(at, Vector2i(cw, ch)), Color(str(cano.ground)))
                continue
            if layered and solid.call(x, y + 1):
                img.fill_rect(Rect2i(at, Vector2i(cw, ch)), Color(str(cano.ground)))
                continue
            if not solid.call(x, y + 1):
                img.blit_rect(topt, Rect2i(at.x % top.get_width(), at.y % top.get_height(), cw, rim), at)
                img.blit_rect(facet, Rect2i(at.x % face.get_width(), (at.y + rim) % face.get_height(), cw, ch - rim), at + Vector2i(0, rim))
                img.fill_rect(Rect2i(at.x, at.y + rim, cw, 1), ink)
            else:
                img.blit_rect(topt, Rect2i(at.x % top.get_width(), at.y % top.get_height(), cw, ch), at)
                if not solid.call(x, y - 1):
                    img.fill_rect(Rect2i(at.x, at.y, cw, 1), ink)
            if not solid.call(x - 1, y):
                img.fill_rect(Rect2i(at.x, at.y, 1, ch), ink)
            if not solid.call(x + 1, y):
                img.fill_rect(Rect2i(at.x + cw - 1, at.y, 1, ch), ink)
    # Soft shadows on the floor under and beside the walls.
    var shade := Color(0, 0, 0, 0.32)
    for y in range(rows):
        for x in range(cols):
            if solid.call(x, y):
                continue
            var at := Vector2i(x * cw, y * ch)
            if solid.call(x, y - 1):
                _shade(img, Rect2i(at.x, at.y, cw, 3), shade)
            if solid.call(x - 1, y):
                _shade(img, Rect2i(at.x, at.y, 2, ch), shade)
            if solid.call(x + 1, y):
                _shade(img, Rect2i(at.x + cw - 2, at.y, 2, ch), shade)
    if layered:
        canopy_walls(img, d, m, cano, cw, ch)
    # Flat scenery baked in: the rune seal under the boss, puddles, rubble, bones.
    var cell := Vector2(cw, ch)
    if int(m.get("boss_room", -1)) >= 0:
        _blend_at(img, art_img(d, "rune", theme), (Vector2(m.boss_spot) + Vector2(0.5, 0.5)) * cell, false)
    for o in m.obstacles:
        if str(o.kind) in ["puddle", "rubble"]:
            var r: Rect2i = o.rect
            _blend_at(img, art_img(d, str(o.kind), theme), (Vector2(r.position) + Vector2(r.size) * 0.5) * cell, false)
    var rng := RandomNumberGenerator.new()
    rng.seed = hash("dungeon-decor/%d" % int(m.seed))
    for ri in range(m.rooms.size()):
        var r: Rect2i = m.rooms[ri]
        for k in range(int(r.get_area() / float(a.decor_per_tiles))):
            var t := Vector2i(rng.randi_range(r.position.x + 1, r.end.x - 2), rng.randi_range(r.position.y + 1, r.end.y - 2))
            var id: String = a.decor[rng.randi() % a.decor.size()]
            if DungeonGen.floor_at(m, t):
                _blend_at(img, art_img(d, id, theme), (Vector2(t) + Vector2(0.5, 0.5)) * cell, false)
    return img

static func _shade(img: Image, r: Rect2i, c: Color):
    for y in range(r.position.y, r.end.y):
        for x in range(r.position.x, r.end.x):
            img.set_pixel(x, y, img.get_pixel(x, y).blend(c))

# src blended into img centred on at (or with its bottom centre on at).
static func _blend_at(img: Image, src: Image, at: Vector2, bottom: bool):
    if src == null:
        return
    var w := src.get_width()
    var h := src.get_height()
    var p := Vector2i(roundi(at.x - w * 0.5), roundi(at.y - (h if bottom else h * 0.5)))
    img.blend_rect(src, Rect2i(0, 0, w, h), p)

static func _plain(d: Dictionary, m: Dictionary, img: Image, cw: int, ch: int) -> Image:
    for y in range(m.rows):
        for x in range(m.cols):
            var v: int = m.grid[y * m.cols + x]
            var c := _col(d, "void")
            if v == DungeonGen.FLOOR:
                c = _col(d, "floor") if (x + y) % 2 == 0 else _col(d, "floor2")
            elif v != DungeonGen.WALL:
                c = _col(d, "wall_face")
            img.fill_rect(Rect2i(x * cw, y * ch, cw, ch), c)
    return img

# Standing scenery as [foot y, "prop", {id, foot}] (ground units): pillars and crates on their
# footprint's bottom edge, a torch post on each wall tile beside a doorway.
# KES-C-112: with the art theme's "variants" {kind: [ids]} an obstacle takes one of the ids (by its
# tile, so the same map always looks the same), and with "edge_trees" {ids, every: [min, max],
# door_clear} tall trees stand along the rooms' top walls (wall faces with a room's floor south of
# them), every..every tiles apart, not within door_clear tiles of a doorway's post.
static func standing_props(m: Dictionary, d: Dictionary = {}, theme := "") -> Array:
    var out: Array = []
    var t: float = m.tile
    var th: Dictionary = d.get("art", {}).get("themes", {}).get(theme, {}) if not d.is_empty() else {}
    var variants: Dictionary = th.get("variants", {})
    for o in m.obstacles:
        if str(o.kind) in ["pillar", "crates"]:
            var r: Rect2i = o.rect
            var foot := Vector2((r.position.x + r.size.x * 0.5) * t, r.end.y * t - 4.0)
            var id := str(o.kind)
            if variants.has(id):
                var ids: Array = variants[id]
                id = str(ids[posmod(r.position.x * 7 + r.position.y * 13, ids.size())])
            out.append([foot.y, "prop", {"id": id, "foot": foot}])
    var posts: Array = []
    for dr in m.doors:
        for p in dr.posts:
            posts.append(p)
            var foot := Vector2((p.x + 0.5) * t, (p.y + 1) * t - 6.0)
            out.append([foot.y, "prop", {"id": "door_post", "foot": foot}])
    var et: Dictionary = th.get("edge_trees", {})
    if not et.is_empty():
        out.append_array(edge_trees(m, et, posts))
    return out

static func edge_trees(m: Dictionary, et: Dictionary, posts: Array) -> Array:
    var out: Array = []
    var t: float = m.tile
    var rng := RandomNumberGenerator.new()
    rng.seed = hash("dungeon-trees/%d" % int(m.seed))
    var ids: Array = et.ids
    var every: Array = et.every
    var clear := int(et.get("door_clear", 2))
    for r in m.rooms:
        var y: int = r.position.y - 1          # the wall row above the room
        var x: int = r.position.x + rng.randi_range(0, int(every[1]) - 1)
        while x < r.end.x:
            var wall := Vector2i(x, y)
            var ok: bool = DungeonGen.in_map(m, wall) and m.grid[y * m.cols + x] == DungeonGen.WALL \
                and DungeonGen.floor_at(m, Vector2i(x, y + 1))
            for p in posts:
                if absi(int(p.x) - x) <= clear and absi(int(p.y) - y) <= clear:
                    ok = false
            if ok:
                var foot := Vector2((x + 0.5) * t, (y + 1) * t - 2.0)
                out.append([foot.y, "prop", {"id": str(ids[rng.randi() % ids.size()]), "foot": foot, "edge": true}])
                x += rng.randi_range(int(every[0]), int(every[1]))
            else:
                x += 1
    return out

# The standing props drawn onto a baked image (map sheets; the game draws them as sprites).
static func stamp_props(d: Dictionary, m: Dictionary, img: Image, theme: String):
    var cell := Vector2(float(d.art.cell_px[0]), float(d.art.cell_px[1])) / float(m.tile)
    var props := standing_props(m, d, theme)
    props.sort_custom(func(x, y): return x[0] < y[0])
    for it in props:
        _blend_at(img, art_img(d, str(it[2].id), theme), it[2].foot * cell, true)

# ---- KES-C-113 jungle border: layered canopies and bushes over the wall tiles ----
# A library of clumps is drawn once (seeded): each a cluster of 3..7 round blobs of its own size
# and spread, shaded per pixel from a dark rim and lower side to a light top-left (kestrel32
# greens), with a leafy dither; bushes are low and wide, canopies tall and round, a few with a
# trunk stub. Every clump comes in three depths (the back ones darker) and mirrored. The bake
# scatters anchors over the wall tiles (canopy.density per tile, fewer deep inside the walls),
# gives each the biggest clump that stays on wall tiles (it may overhang the floor by a few art
# pixels), the rows nearest the floor bushes and front depth, and draws them back to front (by
# their foot), so no two stretches of the border look alike. Collision is the wall grid as before.

static var _clumps := {}

static func clump_library(cano: Dictionary) -> Array:
    var key := JSON.stringify(cano)
    if _clumps.has(key):
        return _clumps[key]
    var rng := RandomNumberGenerator.new()
    rng.seed = 113
    var base: Array = cano.greens.map(func(c): return Color(str(c)))
    var tints: Array = cano.get("tints", [[0.0, 1.0]])
    var out: Array = []
    for i in range(30):
        # each clump its own hue shift and saturation (yellow-green .. blue-green)
        var tint: Array = tints[i % tints.size()]
        var greens: Array = base.map(func(c: Color): return Color.from_hsv(fposmod(c.h + float(tint[0]), 1.0), clampf(c.s * float(tint[1]), 0.0, 1.0), c.v))
        var bush := i < int(30 * float(cano.bush_share))
        var mr: Array = cano.min_r if bush else cano.max_r
        var r := rng.randf_range(float(mr[0]), float(mr[1]))
        var blobs: Array = []
        var n := rng.randi_range(3, 5) if bush else rng.randi_range(4, 7)
        for k in range(n):
            var ang := rng.randf_range(-PI, 0.0) if k > 0 else 0.0
            var dist := 0.0 if k == 0 else rng.randf_range(0.35, 0.8) * r
            var br := r * rng.randf_range(0.5, 0.8) if k > 0 else r * 0.75
            var c := Vector2(cos(ang) * dist * (1.6 if bush else 1.0), sin(ang) * dist * (0.55 if bush else 0.9))
            blobs.append([c, br])
        var trunk := not bush and rng.randf() < 0.4
        var depths: Array = []
        for dpt in range(3):
            var img := _draw_clump(blobs, r, greens, dpt, trunk, Color(str(cano.trunk)), Color(str(cano.edge)), rng.randi())
            var flip := img.duplicate()
            flip.flip_x()
            depths.append([img, flip])
        out.append({"bush": bush, "r": r, "depths": depths, "w": depths[0][0].get_width(), "h": depths[0][0].get_height()})
    _clumps[key] = out
    return out

static func _draw_clump(blobs: Array, r: float, greens: Array, depth: int, trunk: bool, trunk_c: Color, edge: Color, seed: int) -> Image:
    var minp := Vector2(INF, INF)
    var maxp := Vector2(-INF, -INF)
    for b in blobs:
        minp = minp.min(b[0] - Vector2(b[1], b[1]))
        maxp = maxp.max(b[0] + Vector2(b[1], b[1]))
    var pad := 2
    var w := int(ceil(maxp.x - minp.x)) + pad * 2
    var h := int(ceil(maxp.y - minp.y)) + pad * 2 + (int(r * 0.6) if trunk else 0)
    var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
    img.fill(Color(0, 0, 0, 0))
    var o := -minp + Vector2(pad, pad)
    var hs := seed
    if trunk:
        var tx := int(o.x)
        var top := int(o.y + blobs[0][1] * 0.3)
        img.fill_rect(Rect2i(tx - 2, top, 5, h - top), trunk_c)
        img.fill_rect(Rect2i(tx + 2, top, 1, h - top), trunk_c.darkened(0.4))
    var top_n := greens.size() - 1
    for y in range(h):
        for x in range(w):
            var p := Vector2(x + 0.5, y + 0.5) - o
            var best := -1.0
            var lit := 0.0
            for b in blobs:
                var q: Vector2 = (p - b[0]) / float(b[1])
                var dd := q.length_squared()
                if dd <= 1.0:
                    # the blob nearest the viewer (lowest centre) wins; shade by the point on it
                    var z: float = b[0].y + float(b[1]) * sqrt(1.0 - dd)
                    if z > best:
                        best = z
                        var nz := sqrt(maxf(0.0, 1.0 - dd))
                        lit = clampf(-q.x * 0.45 - q.y * 0.65 + nz * 0.55, -1.0, 1.0)
                        if dd > 0.78:
                            lit = -1.2       # the blob's dark rim
            if best < -0.5:
                continue
            hs = (hs * 1103515245 + 12345) & 0x7fffffff
            var dither := ((hs >> 8) % 7 - 3) * 0.06
            var leaf := 0.18 if ((x * 3 + y * 5 + (x * y) % 4) % 7 == 0) else 0.0
            var v := pow((lit + 1.0) * 0.5, 1.35) + dither + leaf
            var idx := clampi(int(round(v * (top_n - 1))) + 1 - depth, 0, top_n)
            if lit <= -1.1:
                idx = maxi(0, 1 - depth) if depth < 2 else 0
            var col: Color = greens[idx] if not (lit <= -1.1 and depth == 2) else edge
            img.set_pixel(x, y, col)
    return img

static func canopy_walls(img: Image, d: Dictionary, m: Dictionary, cano: Dictionary, cw: int, ch: int):
    var lib := clump_library(cano)
    var cols: int = m.cols
    var rows: int = m.rows
    var g: PackedByteArray = m.grid
    # distance (tiles) from every wall tile to the nearest floor (BFS), capped
    var dist := PackedInt32Array()
    dist.resize(cols * rows)
    dist.fill(99)
    var q: Array = []
    for i in range(cols * rows):
        if g[i] != DungeonGen.WALL:
            dist[i] = 0
            q.append(i)
    var qi := 0
    while qi < q.size():
        var i: int = q[qi]
        qi += 1
        var x := i % cols
        var y := i / cols
        if dist[i] >= 8:
            continue
        for dd in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
            var nx: int = x + dd.x
            var ny: int = y + dd.y
            if nx < 0 or ny < 0 or nx >= cols or ny >= rows:
                continue
            var j := ny * cols + nx
            if dist[j] > dist[i] + 1:
                dist[j] = dist[i] + 1
                q.append(j)
    var wall_at := func(px: int, py: int) -> bool:
        var tx := floori(px / float(cw))
        var ty := floori(py / float(ch))
        return tx < 0 or ty < 0 or tx >= cols or ty >= rows or g[ty * cols + tx] == DungeonGen.WALL
    var rng := RandomNumberGenerator.new()
    rng.seed = hash("dungeon-canopy/%d" % int(m.seed))
    var over := 4
    var placed: Array = []
    var by_size: Array = range(lib.size())
    by_size.sort_custom(func(u, v): return lib[u].r > lib[v].r)
    var by_size_bush: Array = by_size.filter(func(u): return lib[u].bush)
    for y in range(rows):
        for x in range(cols):
            var i := y * cols + x
            if g[i] != DungeonGen.WALL or dist[i] > 7:
                continue
            var dens := float(cano.density) * (1.0 if dist[i] <= 3 else 0.5)
            var tries := 1 if rng.randf() < dens else 0
            if dist[i] == 1:
                tries += 1           # the row on the floor: thicker
            for k in range(tries):
                var a := Vector2(x * cw + rng.randf_range(0, cw), y * ch + rng.randf_range(0, ch))
                var near := dist[i] <= int(cano.front_rows)
                var order: Array = by_size_bush if near else by_size
                var pick := -1
                for u in order:
                    var c: Dictionary = lib[u]
                    if rng.randf() < 0.35:
                        continue
                    var p0 := Vector2i(roundi(a.x - c.w * 0.5), roundi(a.y - c.h * 0.85))
                    var fits := true
                    for sy in [p0.y + over, p0.y + c.h / 2, p0.y + c.h - 1 - over]:
                        for sx in [p0.x + over, p0.x + c.w / 2, p0.x + c.w - 1 - over]:
                            if not wall_at.call(sx, sy):
                                fits = false
                    if fits:
                        pick = u
                        break
                if pick < 0:
                    continue
                var depth := 0 if dist[i] <= 1 else (1 if dist[i] <= 3 else 2)
                placed.append([a.y, pick, a, depth, rng.randf() < 0.5])
    placed.sort_custom(func(u, v): return u[0] < v[0])
    for it in placed:
        var c: Dictionary = lib[it[1]]
        var src: Image = c.depths[it[3]][1 if it[4] else 0]
        var p0 := Vector2i(roundi(it[2].x - c.w * 0.5), roundi(it[2].y - c.h * 0.85))
        img.blend_rect(src, Rect2i(0, 0, c.w, c.h), p0)
    return placed.size()
