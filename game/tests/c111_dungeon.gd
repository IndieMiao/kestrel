extends SceneTree
# KES-C-111 dungeon experiment, second version: big rooms with obstacles, the fixed boss arena,
# sliding along walls / obstacles / corners at full speed, the minimap window. Headless.
#   godot --headless --path game --script res://tests/c111_dungeon.gd
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")
const DungeonSim = preload("res://src/battle/dungeon_sim.gd")
const DungeonGround = preload("res://src/ui/dungeon_ground.gd")
const Content = preload("res://src/battle/battle_content.gd")
const TEAM := {"lead": "bruno", "aids": ["penny", "nick"]}
const SETTINGS := "user://c111_dungeon_settings.cfg"
var failures := 0
var dcfg: Dictionary
var content: Dictionary
var screen := Vector2(720.0, 1065.0 / 0.7)      # ground units of one battle screen

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    run.call_deferred()

func run():
    content = Content.load_all()
    dcfg = Content.read("dungeon")
    rooms_and_obstacles()
    arena()
    corner_head_on()
    corridor_run()
    generated_runs()
    bake_and_minimap()
    DirAccess.remove_absolute(SETTINGS)
    print("C111_DUNGEON failures=", failures)
    quit(1 if failures else 0)

# ---- generator ----

func rooms_and_obstacles():
    var a := DungeonGen.generate(dcfg, 4, true)
    var b := DungeonGen.generate(dcfg, 4, true)
    check(a.grid == b.grid and var_to_str(a.obstacles) == var_to_str(b.obstacles) and var_to_str(a.packs) == var_to_str(b.packs), "same seed, same rooms, obstacles and packs")
    var t: float = dcfg.map.tile
    for boss in [false, true]:
        for seed in range(1, 11):
            var m := DungeonGen.generate(dcfg, seed, boss)
            var tag := "%s seed %d" % ["boss" if boss else "noboss", seed]
            var normal: int = m.rooms.size() - (1 if boss else 0)
            check(normal >= 6 and normal <= 8, "%s: %d normal rooms (fewer than C-107's 12-15)" % [tag, normal])
            for i in range(normal):
                var r: Rect2i = m.rooms[i]
                check(r.size.x * t >= 1.5 * screen.x or r.size.y * t >= 1.5 * screen.y, "%s: room %d is %dx%d tiles, at least 1.5 screens one way" % [tag, i, r.size.x, r.size.y])
                var n: int = m.obstacles.filter(func(o): return int(o.get("room", -1)) == i).size()
                check(n >= 3, "%s: room %d has %d random obstacles" % [tag, i, n])
            # Every walkable tile is reachable from the start: obstacles never wall anything off.
            var floor := 0
            for v in m.grid:
                floor += 1 if v == DungeonGen.FLOOR else 0
            var reached := 0
            for v in m.walk:
                reached += 1 if v >= 0 else 0
            check(reached == floor and m.connected and m.four_ways, "%s: every floor tile reachable (%d / %d), four ways" % [tag, reached, floor])
            # Obstacles are solid and keep the configured gap from each other and the walls.
            var sp := int(dcfg.obstacles.spacing)
            var bad := 0
            for o in m.obstacles:
                var r: Rect2i = o.rect
                for y in range(r.position.y, r.end.y):
                    for x in range(r.position.x, r.end.x):
                        bad += 1 if m.grid[y * m.cols + x] == DungeonGen.FLOOR else 0
                if int(o.get("room", -1)) < 0:
                    continue
                var g := r.grow(sp)
                for y in range(g.position.y, g.end.y):
                    for x in range(g.position.x, g.end.x):
                        if not r.has_point(Vector2i(x, y)) and m.grid[y * m.cols + x] != DungeonGen.FLOOR:
                            bad += 1
            check(bad == 0, "%s: obstacles solid, %d free tiles round each (%d bad)" % [tag, sp, bad])
            # Corridors are narrow: a doorway is at most corridor (+1 where two corridors meet) wide.
            var wide := 0
            for d in m.doors:
                if d.cells.size() > int(dcfg.map.corridor) * 2 and d.room != m.boss_room:
                    wide += 1
            check(wide == 0, "%s: doorways are narrow corridors (%d wide ones)" % [tag, wide])
            var n_units := 0
            for p in m.packs:
                for u in p.units:
                    n_units += 1
                    check(DungeonGen.floor_at(m, DungeonGen.tile_of(m, u[1])), "%s: unit on free floor" % tag)
            # KES-C-112: smaller packs spread out, about 40 a map (C-111: 30 at least, 47-68).
            check(n_units >= 25, "%s: %d enemies" % [tag, n_units])

func arena():
    var layout: Array = dcfg.boss_room.layout
    var legend: Dictionary = dcfg.boss_room.legend
    var t: float = dcfg.map.tile
    var area := 0
    for row in layout:
        for ch in str(row):
            area += 0 if str(legend.get(ch, "wall")) == "wall" else 1
    check(area * t * t >= 2.0 * screen.x * screen.y, "the arena is at least two screens (%.2f)" % (area * t * t / (screen.x * screen.y)))
    for seed in range(1, 8):
        var m := DungeonGen.generate(dcfg, seed, true)
        var r: Rect2i = m.rooms[m.boss_room]
        check(r.size == Vector2i(str(layout[0]).length(), layout.size()), "seed %d: the arena is the layout's size" % seed)
        # Fixed: every tile as the layout says.
        var same := true
        for y in range(layout.size()):
            for x in range(str(layout[y]).length()):
                var what: String = str(legend.get(str(layout[y])[x], "wall"))
                var v: int = m.grid[(r.position.y + y) * m.cols + r.position.x + x]
                var want := DungeonGen.WALL if what == "wall" else (DungeonGen.FLOOR if what in ["floor", "boss", "door", "rivet"] else (DungeonGen.BLOCK if bool(dcfg.obstacles.kinds[what].blocks_sight) else DungeonGen.LOW))
                same = same and v == want
        check(same, "seed %d: the arena is the hand-made layout, tile for tile" % seed)
        check(m.walk[m.boss_spot.y * m.cols + m.boss_spot.x] >= 0, "seed %d: the boss spot is reachable from the start" % seed)
        check(m.packs.all(func(p): return p.room != m.boss_room), "seed %d: no random packs in the arena" % seed)
    var nb := DungeonGen.generate(dcfg, 1, false)
    check(nb.boss_room == -1, "a no-boss map has no arena")
    var s := DungeonSim.new(content, "dungeon_02", {"dungeon_seed": 2, "team": TEAM, "upgrades": false, "seed": 7})
    s.step()
    var boss = s.find_mob(s.boss_id)
    check(boss != null and boss.p.distance_to(DungeonGen.room_centre(s.map, s.map.boss_room)) < 1.0, "the boss stands on the arena's boss spot")

# ---- sliding ----

# A test map from text: # wall, . floor, P obstacle (blocks sight), W low obstacle, S start
# (floor), G a lone goblin's pocket (floor, walled in: it keeps the run going and never wakes).
func ascii_map(rows: Array) -> Dictionary:
    var cols: int = str(rows[0]).length()
    var g := PackedByteArray()
    g.resize(cols * rows.size())
    var start := Vector2i.ONE
    var pocket := Vector2i.ONE
    for y in range(rows.size()):
        for x in range(cols):
            var ch: String = str(rows[y])[x]
            var v := DungeonGen.WALL
            match ch:
                ".", "S", "G": v = DungeonGen.FLOOR
                "P": v = DungeonGen.BLOCK
                "W": v = DungeonGen.LOW
            g[y * cols + x] = v
            if ch == "S":
                start = Vector2i(x, y)
            if ch == "G":
                pocket = Vector2i(x, y)
    var t: float = dcfg.map.tile
    var m := {"cols": cols, "rows": rows.size(), "tile": t, "grid": g, "rooms": [Rect2i(start - Vector2i.ONE, Vector2i(3, 3))],
        "start": 0, "boss_room": -1, "boss_spot": Vector2i(-1, -1), "edges": [], "tree_edges": 0, "obstacles": [], "doors": [],
        "seed": 0, "packs": [{"room": 0, "center": (Vector2(pocket) + Vector2(0.5, 0.5)) * t, "units": [["goblin", (Vector2(pocket) + Vector2(0.5, 0.5)) * t]]}]}
    m.walk = DungeonGen.bfs(g, cols, rows.size(), start, -1)
    return m

const MAP_A := [
    "##############################",
    "#..........###################",
    "#..........###################",
    "#...PP.....###################",
    "#...PP..S..###################",
    "#..........###################",
    "#..........###################",
    "#..........###################",
    "######..######################",
    "######..######################",
    "######..######################",
    "######..######################",
    "######......................##",
    "######......................##",
    "##########################..##",
    "##########################..##",
    "####################.........#",
    "####################.........#",
    "####################...PP....#",
    "####################...PP....#",
    "####################.........#",
    "##############################",
    "#G############################",
    "##############################"]

func map_sim(m: Dictionary, slide_on := true) -> DungeonSim:
    var c := content.duplicate()
    var d: Dictionary = dcfg.duplicate(true)
    if not slide_on:
        d.slide.turns = []      # C-107's behaviour: pushed straight out of the wall, no side-step
    c.dungeon = d
    var s := DungeonSim.new(c, "dungeon_01", {"dungeon_seed": 1, "dungeon_map": m, "team": TEAM, "upgrades": false, "seed": 7})
    s.step()
    return s

func put(s: DungeonSim, p: Vector2):
    s.center = p
    s.goal = p
    s.set_drive(Vector2.ZERO)
    for h in s.heroes:
        h.p = s._clamp_hero(s.slot_of(h))
        h.target = s.NO_TARGET
        h.returning = false

# The rally circle beside a corridor's mouth, its edge over the opening by a third of its
# radius, the stick held straight down into the wall: C-107 stopped dead; now it slips in.
func corner_head_on():
    var t: float = dcfg.map.tile
    var r := float(dcfg.squad.center_radius)
    var at := Vector2(6 * t - r * 0.66, 8 * t - r - 1.0)
    var ys := {}
    for on in [false, true]:
        var s := map_sim(ascii_map(MAP_A), on)
        put(s, at)
        s.set_drive(Vector2(0, 1))
        for k in range(60):
            s.step()
        ys[on] = s.center.y
    check(ys[false] < at.y + 5.0, "without sliding the circle stays stuck on the corner (C-107: y %.0f -> %.0f)" % [at.y, ys[false]])
    check(ys[true] > 9 * t, "with sliding it slips into the corridor within a second (y %.0f -> %.0f)" % [at.y, ys[true]])

# Full stick through the room past a pillar, down the narrow corridor, round both corners into
# the next room, aiming straight at each corner's far side (a player cutting corners): the rally
# point never stalls, the heroes keep up and none sticks on a wall.
func corridor_run():
    var t: float = dcfg.map.tile
    var route := [Vector2(2.5, 2.5), Vector2(7, 10), Vector2(7, 13), Vector2(27, 13), Vector2(27, 17), Vector2(26, 19.5)]
    for on in [true, false]:
        var s := map_sim(ascii_map(MAP_A), on)
        put(s, DungeonGen.centre_of(s.map, Vector2i(8, 4)))
        var res := drive_route(s, route.map(func(p): return p * t), 60 * 20)
        if on:
            check(res.reached == route.size(), "full speed round the corners: all %d turns reached (%d) in %.1f s" % [route.size(), res.reached, res.ticks / 60.0])
            check(res.stall == 0, "the rally point never stalled with the stick held (%d ticks)" % res.stall)
            check(res.hero_stuck <= 20, "no hero stuck on a wall or corner (longest %d ticks)" % res.hero_stuck)
            check(res.in_wall == 0, "nobody inside a wall or obstacle (%d)" % res.in_wall)
            var lag := 0.0
            for k in range(90):
                s.step()
            for h in s.heroes:
                lag = maxf(lag, h.p.distance_to(s.center))
            check(lag < 160.0, "1.5 s after the stop the heroes are round the rally point (farthest %.0f)" % lag)
            print("C111 corridor_run slide: %d turns in %.2f s, stall %d, longest hero stuck %d, wall-rule moves %d" % [res.reached, res.ticks / 60.0, res.stall, res.hero_stuck, s.unsticks])
        else:
            print("C111 corridor_run no-slide (C-107 rules): %d turns in %.2f s, stall %d, longest hero stuck %d" % [res.reached, res.ticks / 60.0, res.stall, res.hero_stuck])

# Holds the stick toward each point in turn (next one when within 30). stall: ticks the rally
# point moved under a fifth of its speed; hero_stuck: the longest run of ticks a hero more than
# 90 from its place (not attacking) moved under half a unit; in_wall: hero or rally samples off
# the floor.
func drive_route(s: DungeonSim, pts: Array, limit: int) -> Dictionary:
    var i := 0
    var stall := 0
    var still := {}
    var worst := 0
    var in_wall := 0
    var n := 0
    var prev := {}
    for h in s.heroes:
        prev[h.stats.id] = h.p
        still[h.stats.id] = 0
    while i < pts.size() and n < limit:
        if s.center.distance_to(pts[i]) < 30.0:
            i += 1
            continue
        var c0 := s.center
        s.set_drive((pts[i] - s.center).normalized())
        s.step()
        n += 1
        var want: float = float(s.cfg.anchor_speed) * s.dt
        if s.center.distance_to(c0) < 0.2 * want and s.center.distance_to(pts[i]) > want:
            stall += 1
        in_wall += 0 if DungeonGen.floor_at(s.map, DungeonGen.tile_of(s.map, s.center)) else 1
        for h in s.heroes:
            in_wall += 0 if DungeonGen.floor_at(s.map, DungeonGen.tile_of(s.map, h.p)) else 1
            var id: String = h.stats.id
            if h.p.distance_to(prev[id]) < 0.5 and h.p.distance_to(s.slot_of(h)) > 90.0 and str(h.intent) != "ATTACK":
                still[id] += 1
                worst = maxi(worst, still[id])
            else:
                still[id] = 0
            prev[id] = h.p
    s.set_drive(Vector2.ZERO)
    return {"reached": i, "ticks": n, "stall": stall, "hero_stuck": worst, "in_wall": in_wall}

# On generated maps: from the start to the three rooms farthest away and into the boss arena,
# full stick toward the next point down the walk field (so the squad hugs corners and passes
# obstacles); the enemies are taken off (one is left inside a wall so the run goes on).
func generated_runs():
    var t: float = dcfg.map.tile
    var total_stall := 0
    var worst := 0
    var walls := 0
    var secs := 0.0
    for stage in ["dungeon_01", "dungeon_02"]:
        for seed in [1, 2, 3]:
            var s := DungeonSim.new(content, stage, {"dungeon_seed": seed, "team": TEAM, "upgrades": false, "seed": 7})
            s.step()
            var keep: Dictionary = s.mobs[0]
            keep.p = Vector2(t * 0.5, t * 0.5)
            keep.home = keep.p
            s.mobs = [keep]
            s.boss_id = -999
            var m: Dictionary = s.map
            var goals: Array = []
            var order: Array = range(m.rooms.size())
            order.sort_custom(func(a, b): return m.walk[DungeonGen._mid(m.rooms[a]).y * m.cols + DungeonGen._mid(m.rooms[a]).x] > m.walk[DungeonGen._mid(m.rooms[b]).y * m.cols + DungeonGen._mid(m.rooms[b]).x])
            for k in range(3):
                goals.append(DungeonGen.nearest_floor(m, DungeonGen.room_centre(m, order[k])))
            if m.boss_room >= 0:
                goals.append(DungeonGen.room_centre(m, m.boss_room) + Vector2(0, 3 * t))
            for g in goals:
                var field := DungeonGen.bfs(m.grid, m.cols, m.rows, DungeonGen.tile_of(m, g), -1)
                var n := 0
                var stall := 0
                var still := {}
                var prev := {}
                for h in s.heroes:
                    prev[h.stats.id] = h.p
                    still[h.stats.id] = 0
                while s.center.distance_to(g) > 40.0 and n < 60 * 60:
                    var q := DungeonGen.descend(m, field, s.center, 5, float(dcfg.squad.center_radius))
                    if q == Vector2.INF:
                        break
                    var aim: Vector2 = g if q.distance_to(g) < t else q
                    var c0 := s.center
                    s.set_drive((aim - s.center).normalized())
                    s.step()
                    n += 1
                    if s.center.distance_to(c0) < 0.2 * float(s.cfg.anchor_speed) * s.dt:
                        stall += 1
                    walls += 0 if DungeonGen.floor_at(m, DungeonGen.tile_of(m, s.center)) else 1
                    for h in s.heroes:
                        walls += 0 if DungeonGen.floor_at(m, DungeonGen.tile_of(m, h.p)) else 1
                        var id: String = h.stats.id
                        if h.p.distance_to(prev[id]) < 0.5 and h.p.distance_to(s.slot_of(h)) > 90.0:
                            still[id] += 1
                            worst = maxi(worst, still[id])
                        else:
                            still[id] = 0
                        prev[id] = h.p
                check(s.center.distance_to(g) <= 40.0, "%s seed %d: reached %s (%.0f left after %.0f s)" % [stage, seed, g, s.center.distance_to(g), n / 60.0])
                total_stall += stall
                secs += n / 60.0
    check(total_stall <= 6, "generated maps: the rally point hardly ever stalls (%d ticks in %.0f s)" % [total_stall, secs])
    check(worst <= 30, "generated maps: no hero stuck on a wall, corner or obstacle (longest %d ticks)" % worst)
    check(walls == 0, "generated maps: nobody inside a wall or obstacle (%d samples)" % walls)
    print("C111 generated_runs: %.0f s of full-stick runs, stall %d ticks, longest hero stuck %d ticks" % [secs, total_stall, worst])

# ---- view ----

func bake_and_minimap():
    var m := DungeonGen.generate(dcfg, 2, true)
    var t0 := Time.get_ticks_usec()
    var img := DungeonGround.bake(dcfg, m, "dungeon")
    var ms := (Time.get_ticks_usec() - t0) / 1000.0
    check(img.get_width() == m.cols * int(dcfg.art.cell_px[0]) and img.get_height() == m.rows * int(dcfg.art.cell_px[1]), "the bake is one art cell a tile")
    check(img.get_width() <= 4096 and img.get_height() <= 4096, "the ground fits a mobile texture (%dx%d)" % [img.get_width(), img.get_height()])
    for th in dcfg.art.themes:
        for id in ["floor", "wall_top", "wall_face", "pillar", "crates", "rubble", "puddle", "door_post", "bones", "rune"]:
            check(DungeonGround.art_img(dcfg, id, th) != null, "%s art %s loads" % [th, id])
    var jimg := DungeonGround.bake(dcfg, m, "jungle")
    check(jimg.get_size() == img.get_size() and jimg.get_data() != img.get_data(), "the jungle theme bakes the same map with other art")
    # A floor tile shows the floor texture (not C-107's colour block).
    var st := DungeonGen._mid(m.rooms[m.start])
    var px := img.get_pixel(st.x * 20 + 5, st.y * 14 + 7)
    check(px != Color(str(dcfg.view.colors.floor)) and px != Color(str(dcfg.view.colors.floor2)), "floor is pixel art, not the colour block")
    print("C111 bake %dx%d in %.0f ms" % [img.get_width(), img.get_height(), ms])
    var props := DungeonGround.standing_props(m)
    check(props.filter(func(p): return p[2].id == "door_post").size() >= 4, "torch posts at the doorways")
    check(props.filter(func(p): return p[2].id in ["pillar", "crates"]).size() >= 10, "pillars and crates stand as sprites")
    # The minimap window: about two screens wide, no enemies drawn on it.
    var view = load("res://scenes/dungeon.tscn").instantiate()
    view.save_dir = ""
    view.settings_path = SETTINGS
    view.manual = true
    view.home_at_start = false
    root.add_child(view)
    view.flow.next_seed = 2
    view.flow.new_run("dungeon_01")
    view.tick(1.0 / 60.0)
    var w: Rect2 = view.minimap_window()
    var sw := w.size.x * t_of() / screen.x
    var sh := w.size.y * t_of() / screen.y
    check(sw >= 1.0 and sw <= 2.0 and sh >= 1.0 and sh <= 2.0, "the minimap shows 1-2 screens round the squad (%.2f x %.2f)" % [sw, sh])
    check(w.get_center().distance_to(view.flow.sim.center / t_of()) < 0.01, "centred on the squad")
    var src: String = FileAccess.get_file_as_string("res://src/ui/dungeon_view.gd")
    var body := src.substr(src.find("func _minimap():"), src.find("# With no enemy on screen") - src.find("func _minimap():"))
    # KES-C-113 turned this round: the owner asked for red dots for the enemies in the window on explored
    # cells (KES-C-106#32); c113_dungeon.gd checks the dots. Here only: the dots come from the fog's filter.
    check(body.find("dots(") >= 0, "the minimap's enemies go through the fog's dots filter")
    check(not bool(dcfg.view.arrow), "no off-screen enemy arrow; enemies left are the 剩余 count")
    # Themes: the no-boss stage starts in the jungle; the button switches the art, not the map.
    var f = view.flow
    check(f.theme == "jungle", "dungeon_01 starts in the jungle theme (%s)" % f.theme)
    var grid: PackedByteArray = f.sim.map.grid
    var tex1 = view.ground_texture()
    check(f.press(f.theme_rect().get_center(), -1) == "theme" and f.theme == "dungeon", "the theme button switches to the dungeon theme")
    view.tick(1.0 / 60.0)
    check(view.ground_texture() != tex1 and f.sim.map.grid == grid and f.sim.outcome == "", "same map and run, ground baked again")
    f.retry()
    check(f.theme == "dungeon", "the choice is kept for the stage (%s)" % f.theme)
    f.press(f.theme_rect().get_center(), -1)
    f.new_run("dungeon_02")
    check(f.theme == "dungeon", "dungeon_02 starts in the dungeon theme (%s)" % f.theme)
    view.queue_free()

func t_of() -> float:
    return float(dcfg.map.tile)
