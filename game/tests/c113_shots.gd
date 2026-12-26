extends SceneTree
# KES-C-113 evidence tool (not in check.py): screenshots of the fourth dungeon experiment on a (virtual)
# display. Not a physical screen: Xvfb + Mesa llvmpipe.
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c113_shots.gd -- <out dir> [all|fog|amb|border|occlude|boss|panel]
# fog      the jungle stage at the start (only the circle seen), after a walk (the path stays open,
#          dimmer), the minimap with its red dots
# border   the jungle border, new (layered canopies) and old (C-112's repeated leaf wall), same spot
# amb      for every ambience switch of the theme: the same frame with all on, then that switch off
# occlude  a hero behind a tree: fade and outline
# boss     the boss arena: the rune and braziers, the leap warning with the red dim, the landing
# panel    the ambience switches panel
const Unlocks = preload("res://src/meta/unlocks.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")
const HZ := 60
var out := ""
var view
var f
var failures := 0

func _initialize():
    Unlocks.all_open = true
    run.call_deferred()

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func shot(name: String):
    await process_frame
    await process_frame
    var img: Image = root.get_texture().get_image()
    img.save_png(out.path_join(name + ".png"))
    print("C113_SHOTS ", name, " overlay=", f.overlay, " dots=", view.mini_dots, " fogged=", view.fogged)

func play(sec: float):
    for k in range(roundi(sec * HZ)):
        Pilot.drive(f)
        view.tick(1.0 / HZ)
        Pilot.pick(f)
        if k % 2 == 0:
            await process_frame

func play_still(sec: float):
    for k in range(maxi(1, roundi(sec * HZ))):
        f.sim.set_drive(Vector2.ZERO)
        view.tick(1.0 / HZ)
        Pilot.pick(f)
        if k % 2 == 0:
            await process_frame

# Walk the rally point to p (ground) in a straight line at speed (ground units per second).
func walk_to(p: Vector2, speed := 420.0):
    var s = f.sim
    var n := maxi(1, roundi(s.center.distance_to(p) / speed * HZ))
    var a: Vector2 = s.center
    for k in range(n):
        var q := a.lerp(p, float(k + 1) / n)
        s.goal = q
        s.center = q
        s.set_drive(Vector2.ZERO)
        for h in s.heroes:
            h.p = s._clamp_hero(s.slot_of(h))
        view.tick(1.0 / HZ)
        Pilot.pick(f)
        if k % 2 == 0:
            await process_frame

func put(p: Vector2):
    var s = f.sim
    s.center = p
    s.goal = p
    s.set_drive(Vector2.ZERO)
    for h in s.heroes:
        h.p = s._clamp_hero(s.slot_of(h))
    view.update_camera(10.0)
    view._cam_run = -1

func start(stage: String, seed: int, theme := ""):
    f.next_seed = seed
    f.new_run(stage)
    if theme != "" and f.theme != theme:
        f.toggle_theme()
    f.sim.opts["seed"] = 7
    f.sim.reset()
    view.tick(1.0 / HZ)

func all_amb(on: bool):
    f.set_all_amb(on)
    f.set_amb("occlude", "fade")

func run():
    var args := OS.get_cmdline_user_args()
    out = args[0] if args.size() > 0 else OS.get_user_data_dir()
    var what: String = args[1] if args.size() > 1 else "all"
    DirAccess.make_dir_recursive_absolute(out)
    view = load("res://scenes/dungeon.tscn").instantiate()
    view.save_dir = ""
    view.settings_path = "user://c113_shots_settings.cfg"
    DirAccess.remove_absolute(view.settings_path)
    view.manual = true
    view.home_at_start = false
    root.add_child(view)
    f = view.flow
    if what in ["all", "fog"]:
        await fog_shots()
    if what in ["all", "border"]:
        await border_shots()
    if what in ["all", "amb"]:
        await amb_shots()
    if what in ["all", "occlude"]:
        await occlude_shots()
    if what in ["all", "boss"]:
        await boss_shots()
    if what in ["all", "panel"]:
        await panel_shots()
    DirAccess.remove_absolute(view.settings_path)
    print("C113_SHOTS failures=", failures)
    quit(1 if failures else 0)

func fog_shots():
    all_amb(true)
    start("dungeon_01", 3, "jungle")
    await play_still(0.2)
    await shot("c113_fog_start_jungle_seed3")
    var m: Dictionary = f.sim.map
    var r: Rect2i = m.rooms[m.start]
    # round the start room: the trail stays open (dim), the circle moves on
    await walk_to(DungeonGen.centre_of(m, Vector2i(r.position.x + 3, r.position.y + 3)))
    await walk_to(DungeonGen.centre_of(m, Vector2i(r.end.x - 4, r.position.y + 3)))
    await walk_to(DungeonGen.centre_of(m, Vector2i(r.end.x - 4, r.end.y - 4)))
    await play_still(0.3)
    await shot("c113_fog_walked_jungle_seed3")
    await play(12.0)
    await shot("c113_fog_later_jungle_seed3")
    f.set_amb("fog", false)
    await play_still(0.1)
    await shot("c113_fog_off_jungle_seed3")
    f.set_amb("fog", true)

func border_shots():
    all_amb(false)
    f.set_amb("fog", false)
    for age in ["new", "old"]:
        f.set_amb("canopy", age == "new")
        start("dungeon_01", 3, "jungle")
        var m: Dictionary = f.sim.map
        var r: Rect2i = m.rooms[m.start]
        put(DungeonGen.centre_of(m, Vector2i(r.position.x + 4, r.position.y + 5)))
        await play_still(0.2)
        await shot("c113_border_%s_seed3" % age)
    f.set_amb("canopy", true)

func amb_shots():
    for theme in ["jungle", "dungeon"]:
        all_amb(true)
        f.set_amb("fog", false)
        start("dungeon_01", 3, theme)
        var m: Dictionary = f.sim.map
        var r: Rect2i = m.rooms[m.start]
        put(DungeonGen.centre_of(m, Vector2i(r.position.x + r.size.x / 2, r.position.y + 6)))
        await play_still(1.0)
        await shot("c113_amb_%s_all_on" % theme)
        var ids: Array = ["glow", "vignette", "shadows", "grade"]
        ids += ["sun_spots", "leaves", "fireflies", "mist", "grass"] if theme == "jungle" else ["torches", "dust", "puddles", "corners", "cold_mist"]
        for id in ids:
            f.set_amb(id, false)
            await play_still(0.05)
            await shot("c113_amb_%s_%s_off" % [theme, id])
            f.set_amb(id, true)
        all_amb(false)
        f.set_amb("canopy", true)
        await play_still(0.05)
        await shot("c113_amb_%s_all_off" % theme)

func occlude_shots():
    all_amb(true)
    f.set_amb("fog", false)
    start("dungeon_01", 3, "jungle")
    var m: Dictionary = f.sim.map
    var r: Rect2i = m.rooms[m.start]
    # just under the top wall's trees
    put(DungeonGen.centre_of(m, Vector2i(r.position.x + r.size.x / 2, r.position.y)))
    for mode in ["fade", "outline"]:
        f.set_amb("occlude", mode)
        await play_still(0.6)
        await shot("c113_occlude_%s" % mode)
    f.set_amb("occlude", "fade")

func boss_shots():
    all_amb(true)
    f.set_amb("fog", false)
    start("dungeon_02", 2, "dungeon")
    var m: Dictionary = f.sim.map
    var s = f.sim
    var b = s.find_mob(s.boss_id)
    s.mobs = s.mobs.filter(func(x): return x == b)
    var ar: Rect2i = m.rooms[m.boss_room]
    var spot: Vector2i = m.boss_spot
    b.p = DungeonGen.centre_of(m, spot + Vector2i(0, -6))
    put(DungeonGen.centre_of(m, spot + Vector2i(0, 5)))
    b.cd = 600
    await play_still(0.5)
    await shot("c113_boss_arena_light")
    f.set_amb("rune", false)
    f.set_amb("torches", false)
    await play_still(0.02)
    await shot("c113_boss_arena_light_off")
    f.set_amb("rune", true)
    f.set_amb("torches", true)
    b.cd = 0
    b.then = "leap"
    await play_still(0.7)
    await shot("c113_boss_leap_warn_dim")
    f.set_amb("ult_dim", false)
    await play_still(0.02)
    await shot("c113_boss_leap_warn_nodim")
    f.set_amb("ult_dim", true)
    var n := 0
    while view.amb.rings.is_empty() and n < 200:
        await play_still(1.0 / HZ)
        n += 1
    await play_still(0.08)
    await shot("c113_boss_leap_land")

func panel_shots():
    all_amb(true)
    start("dungeon_01", 3, "jungle")
    await play_still(0.1)
    f.open_ambience()
    await play_still(0.05)
    await shot("c113_panel")
    f.press(f.ambience_layout().close.get_center(), 0)
    f.pause()
    await play_still(0.05)
    await shot("c113_pause_panel")
    f.resume()
