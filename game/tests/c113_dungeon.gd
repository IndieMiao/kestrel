extends SceneTree
# KES-C-113 dungeon experiment, fourth version: fog of war, the smaller minimap with red dots, tree
# occlusion without flicker, the jungle border as layered canopies, the ambience switches. Headless
# (the view is instantiated and drawn on the dummy renderer).
#   godot --headless --path game --script res://tests/c113_dungeon.gd
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")
const DungeonSim = preload("res://src/battle/dungeon_sim.gd")
const DungeonFog = preload("res://src/battle/dungeon_fog.gd")
const DungeonGround = preload("res://src/ui/dungeon_ground.gd")
const DungeonFlow = preload("res://src/ui/dungeon_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const C112_MINIMAP := [514, 268, 194, 252]
const CFG := "user://c113_dungeon.cfg"
var failures := 0
var dcfg: Dictionary

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Unlocks.all_open = true
    run.call_deferred()

func run():
    dcfg = Content.read("dungeon")
    fog_logic()
    fog_radius_setting()
    await fog_view()
    minimap_size()
    occlusion_no_flicker()
    await occlusion_view()
    canopy_border()
    await ambience_switches()
    await ambience_draws()
    DirAccess.remove_absolute(CFG)
    print("C113_DUNGEON failures=", failures)
    quit(1 if failures else 0)

func flow() -> DungeonFlow:
    DirAccess.remove_absolute(CFG)
    var f := DungeonFlow.new({}, {}, CFG, "")
    return f

func start(f, stage := "dungeon_01", seed := 3):
    f.next_seed = seed
    f.new_run(stage)
    f.sim.opts["seed"] = 7
    f.sim.reset()
    f.step()

# ---- fog ----

func fog_logic():
    var f := flow()
    start(f)
    var fog = f.fog
    var s = f.sim
    var m: Dictionary = s.map
    var R: float = fog.radius
    check(fog != null and fog.explored(s.center), "fog: the squad's spot is explored at the start")
    check(fog.explored(s.center + Vector2(R * 0.95, 0)) and not fog.explored(s.center + Vector2(R + fog.feather + fog.cell_size() * 2, 0)),
        "fog: open inside the radius, closed outside it")
    var share0: float = fog.floor_share(m, DungeonGen.floor_at)
    check(share0 > 0.0 and share0 < 0.15, "fog: at the start only a small share of the floor is open (%.3f)" % share0)
    # enemies far away are on closed cells
    var far: Array = s.mobs.filter(func(x): return x.p.distance_to(s.center) > R + 200.0)
    check(far.size() > 10 and far.all(func(x): return not fog.explored(x.p)), "fog: the far enemies are under the fog (%d)" % far.size())
    # walk across the start room and on: the trail stays open, out of sight
    var r: Rect2i = m.rooms[m.start]
    var a: Vector2 = DungeonGen.centre_of(m, Vector2i(r.position.x + 2, r.position.y + 2))
    var b: Vector2 = DungeonGen.centre_of(m, Vector2i(r.end.x - 3, r.end.y - 3))
    var trail: Array = []
    for k in range(121):
        var p := a.lerp(b, k / 120.0)
        s.center = p
        s.goal = p
        f.step()
        if k % 20 == 0:
            trail.append(p)
    check(trail.all(func(p): return fog.explored(p)), "fog: every point walked stays explored")
    check(not fog.in_sight(trail[0]) and fog.in_sight(trail[-1]), "fog: the start of the trail is out of sight now, the end in sight")
    var share1: float = fog.floor_share(m, DungeonGen.floor_at)
    check(share1 > share0 * 1.5, "fog: walking opens more floor (%.3f -> %.3f)" % [share0, share1])
    # never closes again; reveal is skipped for small moves
    var n0: int = fog.reveals
    f.step()
    check(fog.reveals == n0, "fog: standing still does not reveal again")
    # the minimap's dots: only enemies inside the window on explored cells
    var win := Rect2(s.center - Vector2(1500, 2000), Vector2(3000, 4000))
    var dots: Array = fog.dots(s.mobs, win)
    check(dots.all(func(x): return fog.explored(x.p) and win.has_point(x.p)), "fog: dots only on explored cells in the window")
    check(dots.size() < s.mobs.filter(func(x): return win.has_point(x.p)).size(), "fog: enemies under the fog get no dot")
    print("C113 fog radius=%.0f start_share=%.3f walked_share=%.3f far_hidden=%d dots=%d/%d" % [R, share0, share1, far.size(), dots.size(),
        s.mobs.filter(func(x): return win.has_point(x.p)).size()])

func fog_radius_setting():
    var m := DungeonGen.generate(dcfg, 3, false)
    var p := (Vector2(m.rooms[m.start].get_center()) + Vector2(0.5, 0.5)) * float(m.tile)
    var small := DungeonFog.new(m, {"radius": 240, "feather": 20, "sub": 4})
    var big := DungeonFog.new(m, {"radius": 600, "feather": 20, "sub": 4})
    small.reveal(p, true)
    big.reveal(p, true)
    check(big.opened > small.opened * 4, "fog: the radius is a setting (240 -> %d cells, 600 -> %d)" % [small.opened, big.opened])
    check(small.explored(p + Vector2(200, 0)) and not small.explored(p + Vector2(300, 0)), "fog: radius 240 opens 200 away, not 300")

func view():
    var v = load("res://scenes/dungeon.tscn").instantiate()
    v.save_dir = ""
    v.settings_path = CFG
    DirAccess.remove_absolute(CFG)
    v.manual = true
    v.home_at_start = false
    root.add_child(v)
    return v

func frames(v, n: int, drive := false):
    for k in range(n):
        if drive:
            Pilot.drive(v.flow)
        v.tick(1.0 / 60.0)
        Pilot.pick(v.flow)
        await process_frame

func fog_view():
    var v = view()
    var f = v.flow
    start(f)
    await frames(v, 4)
    check(v.fog_drawn > 0, "fog view: the fog layer is drawn")
    check(v.layer_log.has("fog") and v.layer_log.find("fog") > v.layer_log.find("units") and v.layer_log.find("fog") < v.layer_log.find("hud"),
        "fog view: drawn over the units, under the HUD")
    # an enemy on a closed cell in the screen is not drawn; on an open one it is
    var s = f.sim
    var x = s.mobs.filter(func(m): return not f.fog.explored(m.p))[0]
    var keep: Vector2 = x.p
    x.p = s.center + Vector2(0, -f.fog.radius - 120)
    var hidden: bool = not f.fog.explored(x.p)
    var before: int = v.fogged
    await frames(v, 2)
    check(hidden and v.fogged > before, "fog view: an enemy on screen under the fog is not drawn")
    # fog off: every enemy on screen is drawn again
    f.set_amb("fog", false)
    before = v.fogged
    await frames(v, 2)
    check(v.fogged == before, "fog view: with the fog off nothing is hidden")
    f.set_amb("fog", true)
    x.p = keep
    # minimap dots follow the fog
    await frames(v, 2)
    var w: Rect2 = v.minimap_window()
    var gw := Rect2(w.position * s.map.tile, w.size * s.map.tile)
    check(v.mini_dots == f.fog.dots(s.mobs, gw).size(), "fog view: the minimap's red dots = enemies in its window on explored cells (%d)" % v.mini_dots)
    f.set_amb("fog", false)
    await frames(v, 2)
    check(v.mini_dots == s.mobs.filter(func(m): return gw.has_point(m.p)).size(), "fog view: fog off, every enemy in the window gets a dot")
    f.set_amb("fog", true)
    # playing on: the fog texture follows the reveals
    await frames(v, 240, true)
    check(f.fog.reveals > 5 and v._fog_img != null, "fog view: the fog opens while playing (%d reveals)" % f.fog.reveals)
    var c: Vector2i = f.fog.cell_of(s.center)
    await frames(v, 8)
    check(v._fog_img.get_pixel(c.x, c.y).a < 0.05, "fog view: the texture is clear under the squad")
    v.queue_free()
    await process_frame

func minimap_size():
    var a: Array = dcfg.view.minimap
    var kx := float(a[2]) / float(C112_MINIMAP[2])
    var ky := float(a[3]) / float(C112_MINIMAP[3])
    check(absf(kx - 2.0 / 3.0) < 0.02 and absf(ky - 2.0 / 3.0) < 0.02, "minimap: two thirds of C-112's (%.3f x %.3f)" % [kx, ky])
    var tb: Array = dcfg.view.theme_button
    var ab: Array = dcfg.view.ambience_button
    check(float(tb[1]) >= float(a[1]) + float(a[3]) + 30 and float(ab[1]) >= float(tb[1]) + float(tb[3]), "minimap: the theme and 氛围 buttons sit under it")

# ---- tree occlusion ----

# A hero walking along a tree's edge with the formation's jitter: C-112's on/off alpha flips many
# times, the smoothed one changes by at most fade rate x dt per frame and turns round only a few times.
func occlusion_no_flicker():
    var v = view()
    var f = v.flow
    start(f)
    v._cfg = f.sim.cfg
    v._fdt = 1.0 / 60.0
    var pf: Dictionary = f.data.dungeon.art.prop_fade
    var r := Rect2(300, 300, 150, 330)              # a tall tree's sprite on screen
    var foot := Ground.to_ground(v._cfg, Vector2(375, 630), 0.0)
    var prop := {"foot": foot, "id": "edge_tree"}
    var rng := RandomNumberGenerator.new()
    rng.seed = 113
    var old_flips := 0
    var old_prev := 1.0
    var prev := 1.0
    var max_step := 0.0
    var turns := 0
    var dir := 0
    for k in range(600):
        # the body walks to the sprite's left edge, lingers along it, walks off: jitter +-10 px
        var x := 250.0 + 70.0 * sin(k / 600.0 * PI) + rng.randf_range(-10, 10)
        var y := 520.0 + rng.randf_range(-8, 8)
        var p := Ground.to_ground(v._cfg, Vector2(x, y + 30), 0.0)
        var pts := [p]
        # C-112: on / off by the inset sprite
        var oa := 1.0
        if p.y < foot.y and r.grow(-6).has_point(Vector2(x, y)):
            oa = float(pf.alpha)
        if oa != old_prev:
            old_flips += 1
        old_prev = oa
        var a: float = v._smooth_alpha(prop, r, pts)
        max_step = maxf(max_step, absf(a - prev))
        var d := signi(int(round((a - prev) * 1000.0)))
        if d != 0 and d != dir:
            if dir != 0:
                turns += 1
            dir = d
        prev = a
    var rate := (1.0 - float(pf.alpha)) / float(pf.fade_sec) / 60.0
    check(old_flips > 20, "occlusion: C-112's rule flips the tree on and off along the edge (%d flips)" % old_flips)
    check(max_step <= rate + 0.0001, "occlusion: no jump bigger than one fade step (%.3f <= %.3f)" % [max_step, rate])
    check(turns <= 2, "occlusion: the fade turns round at most twice on the walk (%d)" % turns)
    print("C113 occlusion c112_flips=%d smooth_turns=%d max_step=%.3f" % [old_flips, turns, max_step])
    v.queue_free()

const Ground = preload("res://src/battle/ground.gd")

func occlusion_view():
    var v = view()
    var f = v.flow
    start(f, "dungeon_01", 3)
    var s = f.sim
    var m: Dictionary = s.map
    var r: Rect2i = m.rooms[m.start]
    var p: Vector2 = DungeonGen.centre_of(m, Vector2i(r.position.x + r.size.x / 2, r.position.y))
    s.center = p
    s.goal = p
    for h in s.heroes:
        h.p = s._clamp_hero(s.slot_of(h))
    v._cam_run = -1
    f.set_amb("occlude", "fade")
    var f0: int = v.props_faded
    await frames(v, 30)
    check(v.props_faded > f0, "occlusion view: a hero under the top wall's trees fades a tree")
    f.set_amb("occlude", "outline")
    var o0: int = v.outlines_drawn
    await frames(v, 6)
    check(v.outlines_drawn > o0, "occlusion view: outline mode draws the heroes behind the trees (%d)" % (v.outlines_drawn - o0))
    f.set_amb("occlude", "fade")
    v.queue_free()
    await process_frame

# ---- jungle border ----

func canopy_border():
    var m := DungeonGen.generate(dcfg, 3, false)
    var grid0: PackedByteArray = m.grid.duplicate()
    var t0 := Time.get_ticks_msec()
    var neu := DungeonGround.bake(dcfg, m, "jungle", true)
    var ms := Time.get_ticks_msec() - t0
    var old := DungeonGround.bake(dcfg, m, "jungle", false)
    check(m.grid == grid0, "border: the walls (collision) are the same grid")
    var cw := int(dcfg.art.cell_px[0])
    var ch := int(dcfg.art.cell_px[1])
    # wall tiles next to the floor: how many different looks (tile-sized pixel blocks)
    var looks_new := {}
    var looks_old := {}
    var n := 0
    for y in range(1, m.rows - 1):
        for x in range(1, m.cols - 1):
            if m.grid[y * m.cols + x] != DungeonGen.WALL:
                continue
            var near := false
            for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
                if DungeonGen.floor_at(m, Vector2i(x, y) + d):
                    near = true
            if not near or DungeonGen.floor_at(m, Vector2i(x, y + 1)):
                continue        # side and back walls (the face row keeps its trunks texture under the bushes)
            n += 1
            looks_new[hash(neu.get_region(Rect2i(x * cw, y * ch, cw, ch)).get_data())] = true
            looks_old[hash(old.get_region(Rect2i(x * cw, y * ch, cw, ch)).get_data())] = true
    var share_new := float(looks_new.size()) / n
    var share_old := float(looks_old.size()) / n
    check(share_old < 0.6 and share_new > 0.95, "border: the leaf wall repeated (%.2f distinct) is now drawn all different (%.2f distinct of %d tiles)" % [share_old, share_new, n])
    # the floor away from the walls is untouched (canopies overhang at most a few art pixels)
    var same := true
    var checked := 0
    for y in range(2, m.rows - 2, 3):
        for x in range(2, m.cols - 2, 3):
            var ok := true
            for dy in range(-1, 2):
                for dx in range(-1, 2):
                    if not DungeonGen.floor_at(m, Vector2i(x + dx, y + dy)):
                        ok = false
            if ok:
                checked += 1
                var a := Rect2i(x * cw, y * ch, cw, ch)
                if neu.get_region(a).get_data() != old.get_region(a).get_data():
                    same = false
    check(same and checked > 50, "border: floor tiles inside the rooms look the same as before (%d checked)" % checked)
    var lib := DungeonGround.clump_library(dcfg.art.themes.jungle.canopy)
    var sizes := {}
    for c in lib:
        sizes["%dx%d" % [c.w, c.h]] = true
    check(lib.size() >= 20 and sizes.size() >= 15 and lib.any(func(c): return c.bush) and lib.any(func(c): return not c.bush),
        "border: canopies and bushes of many sizes (%d clumps, %d sizes)" % [lib.size(), sizes.size()])
    # walls still stop the squad: walking straight into the top wall of the start room stops at it
    var s := DungeonSim.new({}, "dungeon_01", {"dungeon_seed": 3, "team": {"lead": "bruno", "aids": ["penny", "nick"]}, "upgrades": false, "seed": 7})
    s.step()
    var room: Rect2i = s.map.rooms[s.map.start]
    for k in range(240):
        s.set_drive(Vector2.UP)
        s.step()
    check(s.center.y >= room.position.y * float(s.map.tile) - 1.0, "border: the squad stops at the top wall (y %.0f, wall %.0f)" % [s.center.y, room.position.y * float(s.map.tile)])
    print("C113 border distinct_new=%.2f distinct_old=%.2f tiles=%d bake_ms=%d clumps=%d" % [share_new, share_old, n, ms, lib.size()])

# ---- ambience switches ----

func ambience_switches():
    var f := flow()
    var items: Array = f.data.dungeon.ambience.items
    check(items.size() >= 20, "ambience: %d switches" % items.size())
    var per := {"all": 0, "jungle": 0, "dungeon": 0, "boss": 0}
    for it in items:
        if per.has(str(it.group)):
            per[it.group] += 1
        if not it.has("modes"):
            check(f.amb_on(str(it.id)), "ambience: %s on by default" % it.id)
    check(per.all + per.jungle >= 4 and per.all + per.dungeon >= 4, "ambience: at least 4 per theme (%s)" % per)
    check(f.amb_mode("occlude") == "fade", "ambience: trees fade by default")
    f.set_amb("leaves", false)
    f.toggle_amb("occlude")
    var g := DungeonFlow.new({}, {}, CFG, "")
    check(not g.amb_on("leaves") and g.amb_on("mist") and g.amb_mode("occlude") == "outline", "ambience: the switches are kept in settings.cfg")
    g.set_all_amb(false)
    check(items.all(func(it): return it.has("modes") or not g.amb_on(str(it.id))), "ambience: 全关 turns every switch off")
    g.set_all_amb(true)
    g.set_amb("occlude", "fade")
    # the panel from the HUD button and the pause panel; the run does not go on while it is open
    var v = view()
    f = v.flow
    start(f)
    await frames(v, 2)
    check(f.press(f.ambience_rect().get_center(), 0) == "ambience" and f.overlay == "ambience", "ambience: 氛围 under the minimap opens the switches")
    var tick0: int = f.sim.tick_count
    await frames(v, 10)
    check(f.sim.tick_count == tick0, "ambience: the run waits while the switches are open")
    var l: Dictionary = f.ambience_layout()
    check(f.press(l.items["fireflies"].get_center(), 0) == "amb:fireflies" and not f.amb_on("fireflies"), "ambience: a tap turns a switch off")
    check(f.press(l.items["fireflies"].get_center(), 0) == "amb:fireflies" and f.amb_on("fireflies"), "ambience: and on again")
    var boxes: Array = l.items.values()
    var inside := true
    for i in range(boxes.size()):
        inside = inside and l.panel.encloses(boxes[i])
        for j in range(i + 1, boxes.size()):
            if boxes[i].intersects(boxes[j]):
                inside = false
    check(inside and l.all_on.end.y <= l.panel.end.y and l.panel.encloses(l.close), "ambience: the switches fit in the panel, none overlap")
    check(f.press(l.close.get_center(), 0) == "amb_close" and f.overlay == "", "ambience: 关闭 goes back to the run")
    f.pause()
    check(f.press(f.pause_ambience_rect().get_center(), 0) == "ambience" and f.overlay == "ambience", "ambience: the pause panel opens the switches")
    f.back()
    check(f.overlay == "pause", "ambience: back returns to the pause panel")
    f.resume()
    v.queue_free()
    await process_frame

# Every switch draws something when on (in its theme) and nothing when off.
func ambience_draws():
    var v = view()
    var f = v.flow
    for theme in ["jungle", "dungeon"]:
        f.set_all_amb(true)
        start(f, "dungeon_02", 2)
        if f.theme != theme:
            f.toggle_theme()
        var s = f.sim
        # in the arena, by the rune, the boss warning
        var spot: Vector2i = s.map.boss_spot
        s.center = DungeonGen.centre_of(s.map, spot + Vector2i(0, 4))
        s.goal = s.center
        for h in s.heroes:
            h.p = s._clamp_hero(s.slot_of(h))
        v._cam_run = -1
        if v.amb != null:
            v.amb.counts.clear()
        await frames(v, 90, false)
        var ids: Array = ["glow", "vignette", "shadows", "grade"]
        ids += ["sun_spots", "leaves", "fireflies", "mist", "grass"] if theme == "jungle" else ["torches", "dust", "puddles", "corners", "cold_mist", "rune"]
        var missing := ids.filter(func(id): return int(v.amb.counts.get(id, 0)) == 0)
        check(missing.is_empty(), "ambience %s: every switch draws (missing %s)" % [theme, missing])
        f.set_all_amb(false)
        f.set_amb("canopy", true)
        v.amb.counts.clear()
        await frames(v, 10)
        check(v.amb.counts.is_empty(), "ambience %s: all off draws none (%s)" % [theme, v.amb.counts])
    # the boss's warning dims the field red; a leap landing shakes and rings
    f.set_all_amb(true)
    start(f, "dungeon_02", 2)
    var s = f.sim
    var b = s.find_mob(s.boss_id)
    s.center = b.p + Vector2(0, 300)
    s.goal = s.center
    for h in s.heroes:
        h.p = s._clamp_hero(s.slot_of(h))
    b.cd = 0
    b.then = "leap"
    var dimmed := 0.0
    var rung := false
    var shook := false
    for k in range(400):
        v.tick(1.0 / 60.0)
        dimmed = maxf(dimmed, v.amb.ult)
        rung = rung or not v.amb.rings.is_empty()
        shook = shook or v.amb.quake_offset() != Vector2.ZERO
        if k % 4 == 0:
            await process_frame
    check(dimmed > 0.9, "ambience: the boss warning dims the field (%.2f)" % dimmed)
    check(rung and shook, "ambience: the leap's landing rings and shakes the ground")
    # sound: the loop plays with the switch and the game's sound on, stops when either is off
    f.sfx_on = true
    await frames(v, 2)
    check(v.amb_playing, "ambience: the ambient loop plays")
    f.set_amb("sound", false)
    await frames(v, 2)
    check(not v.amb_playing, "ambience: switched off, it stops")
    # KES-C-120: one loop per sound key (the dungeon; the jungle's sparse pick, none by default)
    for th in f.data.dungeon.ambience.fx.sound.keys().filter(func(k): return not k in ["db", "bus"]):
        var w := AudioStreamWAV.load_from_buffer(FileAccess.get_file_as_bytes(str(f.data.dungeon.ambience.fx.sound[th])))
        check(w != null and w.get_length() > 10.0, "ambience: the %s loop loads (%.1f s)" % [th, w.get_length() if w != null else 0.0])
    v.queue_free()
    await process_frame
