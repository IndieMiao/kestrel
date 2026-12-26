extends SceneTree
# KES-C-112 evidence tool (not in check.py): screenshots of the third dungeon experiment on a (virtual)
# display. Not a physical screen: Xvfb + Mesa llvmpipe. The jungle shots are taken twice with the same
# runs: as now, and (with the C-111 tree sprite given) with C-111's tree on the pillars and no edge
# trees, for the old / new comparison. The boss shots put the squad in the arena and have the boss
# open a charge or a leap (as its rotation would), then save the frame at the warning, the rush or
# the flight.
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c112_shots.gd -- <out dir> [<C-111 pillar.png>]
const Unlocks = preload("res://src/meta/unlocks.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")
const DungeonGround = preload("res://src/ui/dungeon_ground.gd")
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
    print("C112_SHOTS ", name, " overlay=", f.overlay, " left=", f.sim.mobs_left() if f.dungeon_sim() else -1)

func play(sec: float):
    for k in range(roundi(sec * HZ)):
        Pilot.drive(f)
        view.tick(1.0 / HZ)
        Pilot.pick(f)
        if k % 2 == 0:
            await process_frame

func start(stage: String, seed: int):
    f.next_seed = seed
    f.new_run(stage)
    f.sim.opts["seed"] = 7      # the run's own random streams fixed: the old / new runs play the same
    f.sim.reset()
    view.tick(1.0 / HZ)

func run():
    var args := OS.get_cmdline_user_args()
    out = args[0] if args.size() > 0 else OS.get_user_data_dir()
    var old_tree: String = args[1] if args.size() > 1 else ""
    DirAccess.make_dir_recursive_absolute(out)
    view = load("res://scenes/dungeon.tscn").instantiate()
    view.save_dir = ""
    view.settings_path = "user://c112_shots_settings.cfg"
    DirAccess.remove_absolute(view.settings_path)
    view.manual = true
    view.home_at_start = false
    root.add_child(view)
    f = view.flow
    for age in (["new", "old"] if old_tree != "" else ["new"]):
        if age == "old":
            # C-111's look: its one tree sprite on every jungle pillar, no edge trees.
            var th: Dictionary = f.data.dungeon.art.themes.jungle
            th.erase("variants")
            th.erase("edge_trees")
            var img := Image.new()
            check(img.load_png_from_buffer(FileAccess.get_file_as_bytes(old_tree)) == OK, "the C-111 tree loads")
            view._art_tex[DungeonGround.art_path(f.data.dungeon, "jungle", "pillar")] = ImageTexture.create_from_image(img)
            view._ground_key = ""
        start("dungeon_01", 1)
        await shot("c112_trees_start_seed1_" + age)
        await play(6.0)
        await shot("c112_trees_fight_seed1_" + age)
        await play(14.0)
        await shot("c112_trees_explore_seed1_" + age)
    # A room's top wall in the jungle with its edge trees, the squad below it.
    start("dungeon_01", 3)
    var m: Dictionary = f.sim.map
    var r: Rect2i = m.rooms[m.start]
    put(DungeonGen.centre_of(m, Vector2i(r.position.x + r.size.x / 2, r.position.y + 3)))
    await play(0.3)
    await shot("c112_jungle_edge_seed3")
    # The boss stage, the squad in the arena: charge (warned lane, the rush, the daze), leap (the
    # crouch and its circle, the flight), shift then sweep.
    start("dungeon_02", 2)
    m = f.sim.map
    var s = f.sim
    var b = s.find_mob(s.boss_id)
    s.mobs = s.mobs.filter(func(x): return x == b)
    var ar: Rect2i = m.rooms[m.boss_room]
    put(DungeonGen.centre_of(m, ar.position + Vector2i(13, 18)))
    await play_still(0.5)
    b.cd = 0
    b.then = "charge"
    await play_still(0.6)
    await shot("c112_boss_charge_warn")
    while b.dash != null and s.tick_count < int(b.dash.go_tick) + 12:
        await play_still(1.0 / HZ)
    await shot("c112_boss_charge_rush")
    await play_still(1.5)
    # The squad above the rubble steps aside once the lane is warned: the boss runs into the rubble.
    put(DungeonGen.centre_of(m, ar.position + Vector2i(13, 25)))
    var waited := 0
    while (b.tell != null or b.dash != null or b.stun > 0) and waited < 300:
        await play_still(1.0 / HZ)
        waited += 1
    b.p = DungeonGen.room_centre(m, m.boss_room)     # back on its spot: the lane runs down onto the rubble
    b.cd = 0
    b.then = "charge"
    await play_still(0.3)
    put(DungeonGen.centre_of(m, ar.position + Vector2i(17, 25)))
    var w := 0
    while b.stun == 0 and w < 180:
        await play_still(1.0 / HZ)
        w += 1
    await play_still(0.3)
    await shot("c112_boss_charge_daze" if b.stun > 0 else "c112_boss_charge_end")
    check(s.dazes >= 1, "the boss ran into the rubble")
    put(DungeonGen.centre_of(m, ar.position + Vector2i(8, 28)))
    await play_still(2.2)
    b.cd = 0
    b.then = "leap"
    await play_still(0.7)
    await shot("c112_boss_leap_warn")
    while b.dash != null and s.tick_count < int(b.dash.go_tick) + int((int(b.dash.end_tick) - int(b.dash.go_tick)) / 2):
        await play_still(1.0 / HZ)
    await shot("c112_boss_leap_air")
    await play_still(1.4)
    b.cd = 0
    b.then = "shift"
    await play_still(0.5)
    await shot("c112_boss_shift_warn")
    var n := 0
    while (b.tell == null or str(b.tell.get("skill", "")) != "sweep") and n < 200:
        await play_still(1.0 / HZ)
        n += 1
    await play_still(0.3)
    await shot("c112_boss_shift_sweep")
    check(int(s.boss_moves.get("charge", 0)) >= 1 and int(s.boss_moves.get("leap", 0)) >= 1 and int(s.boss_moves.get("shift", 0)) >= 1, "charge, leap and shift shot")
    DirAccess.remove_absolute(view.settings_path)
    print("C112_SHOTS failures=", failures)
    quit(1 if failures else 0)

# Battle time with the squad holding still (no autopilot), the heroes fighting what is in reach.
func play_still(sec: float):
    for k in range(maxi(1, roundi(sec * HZ))):
        f.sim.set_drive(Vector2.ZERO)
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

func R(a: Array) -> Rect2:
    return Rect2(a[0], a[1], a[2], a[3])
