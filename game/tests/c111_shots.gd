extends SceneTree
# KES-C-111 evidence tool (not in check.py): screenshots of the second dungeon experiment on a (virtual)
# display. Not a physical screen: Xvfb + Mesa llvmpipe. Each shot: a fresh run of the stage on the
# seed, played by the autopilot for the given seconds of battle time (or the squad put at a doorway
# or in the boss arena and played a moment), then the frame is saved.
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c111_shots.gd -- <out dir>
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
    print("C111_SHOTS ", name, " overlay=", f.overlay, " left=", f.sim.mobs_left() if f.dungeon_sim() else -1)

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
    view.tick(1.0 / HZ)

func run():
    var args := OS.get_cmdline_user_args()
    out = args[0] if args.size() > 0 else OS.get_user_data_dir()
    DirAccess.make_dir_recursive_absolute(out)
    view = load("res://scenes/dungeon.tscn").instantiate()
    view.save_dir = ""
    view.settings_path = "user://c111_shots_settings.cfg"
    DirAccess.remove_absolute(view.settings_path)
    view.manual = true
    view.home_at_start = false
    root.add_child(view)
    f = view.flow
    start("dungeon_01", 1)
    await shot("c111_start_seed1_jungle")
    await play(6.0)
    await shot("c111_fight_seed1_jungle")
    await play(14.0)
    await shot("c111_explore_seed1_jungle")
    f.toggle_theme()
    view.tick(1.0 / HZ)
    await shot("c111_explore_seed1_dungeon")
    start("dungeon_02", 2)
    var m: Dictionary = f.sim.map
    # A doorway: the squad just inside a room by a corridor's mouth.
    var d: Dictionary = m.doors.filter(func(x): return x.room != m.boss_room and x.side == "up")[0]
    put(DungeonGen.centre_of(m, d.cells[0] + Vector2i(0, 3)))
    await play(0.5)
    await shot("c111_doorway_seed2")
    # The boss arena: the squad a few tiles below the boss, the fight on.
    put(DungeonGen.room_centre(m, m.boss_room) + Vector2(0, 9 * m.tile))
    await play(3.0)
    await shot("c111_boss_arena_seed2")
    await play(5.0)
    await shot("c111_boss_fight_seed2")
    DirAccess.remove_absolute(view.settings_path)
    print("C111_SHOTS failures=", failures)
    quit(1 if failures else 0)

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
