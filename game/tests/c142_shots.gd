extends SceneTree
# engine-tests: skip KES-C-142 evidence screenshots (needs a display; Xvfb on Linux)
# KES-C-142 evidence tool (not in check.py): 噩梦 in the game (scenes/battle.tscn). On Linux run it under Xvfb:
#   xvfb-run -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 --script res://tests/c142_shots.gd -- <out dir>
# Without a display, "-- --dry" walks the same steps headless and saves nothing. The profile lives in memory:
# the tool wins 1-1 .. 1-5 on it (as a player who has just cleared the chapter) and 噩梦 1-1 once.
# Writes (PNG, 720x1280):
#   map_before    选关 before 1-5 is won: no switch
#   map_normal    选关 after 1-5: the 普通 / 噩梦 switch under the chapter tab, the normal rows below it
#   map_nightmare 选关 on 噩梦: dark red rows with Lv 11 .. 15 plates, 噩梦 1-2 open after 1-1, 出战 噩梦 1-2 in red
#   battle        噩梦 1-2 (map seed 3), the 走位 autopilot on the sim until an elite (two affixes) is in the fight
#   pause         the pause panel on 噩梦 1-2 ("噩梦 1-2 突破盾墙" under 暂停)
#   result        噩梦 1-1's result ("噩梦 1-1 冲出营道 · 攻破营道", its chest at level 9 .. 11)
# Each shot prints C142_SHOTS <name> with what the page model says.
const Unlocks = preload("res://src/meta/unlocks.gd")
const Showcase = preload("res://src/meta/showcase.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
const Loot = preload("res://tests/lib/loot_pilot.gd")
var out := ""
var view
var f
var failures := 0
var dry := false

func _initialize():
    run.call_deferred()

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func shot(name: String, note := ""):
    view.queue_redraw()
    await process_frame
    await process_frame
    if not dry:
        var img: Image = root.get_texture().get_image()
        check(img.get_size() == Vector2i(720, 1280), "%s is 720x1280 (got %s; pass --resolution 720x1280)" % [name, img.get_size()])
        img.save_png(out.path_join(name + ".png"))
    print("C142_SHOTS ", name, " (dry)" if dry else "", " overlay=", f.overlay, " ", note)

func win(id: String):
    f.new_run(id)
    f.sim.tick_count = 1200
    f.sim._finish("victory", "clear")
    f.step()
    while f.overlay == "falling":
        f.step()

func run():
    var args := OS.get_cmdline_user_args()
    dry = args.has("--dry")
    if args.is_empty() or (not dry and DisplayServer.get_name() == "headless"):
        printerr("usage (needs a display): -- <out dir>   or   -- --dry")
        quit(2)
        return
    if not dry:
        out = args[0]
        DirAccess.make_dir_recursive_absolute(out)
    Showcase.off = true
    Unlocks.all_open = true
    view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = "user://c142_shots.cfg"
    root.add_child(view)
    f = view.flow
    for id in ["pine_01", "pine_02", "pine_03", "pine_04"]:
        win(id)
    f.open_home()
    f.open_map()
    await shot("map_before", "switch=%s" % [not f.map_page().modes.is_empty()])
    check(f.map_page().modes.is_empty(), "no switch before 1-5")
    win("pine_05")
    f.open_home()
    f.open_map()
    await shot("map_normal", "modes=%s" % [f.map_page().modes.map(func(m): return [m.text, m.on])])
    check(f.map_page().modes.size() == 2, "the switch after 1-5")
    win("pine_01_nm")
    var r: Dictionary = f.result_model()
    await shot("result", "label=%s drops=%s" % [r.stage_label, f.receipt.get("drops", []).map(func(x): return [x.name, x.level, x.q])])
    f.open_home()
    f.open_map()
    var m: Dictionary = f.map_page()
    await shot("map_nightmare", "mode=%s go=%s caps=%s" % [f.map_mode, m.go, m.nodes.map(func(n): return n.cap_text)])
    check(f.map_mode == "nightmare" and m.go == "出战 噩梦 1-2", "the map on 噩梦 with 出战 噩梦 1-2")
    f.next_seed = 3
    view.press(f.layout("map_go").get_center(), 1)
    # The 走位 autopilot steers the squad (straight on the sim, no touch) until a fight with an elite is on screen.
    for k in range(60 * 40):
        Pilot.steer(f.sim, Loot.goal_of(f.sim, 9))
        view.tick(1.0 / 60.0)
        if k > 60 * 8 and f.sim.mobs.any(func(m): return m.has("elite") and m.p.distance_to(f.sim.center) < 260.0):
            break
    await shot("battle", "stage=%s mobs=%d elites=%d" % [f.stage_id, f.sim.mobs.size(), f.sim.elite_log.elites.size()])
    f.pause()
    await shot("pause", "label=%s" % f.stage_label())
    DirAccess.remove_absolute("user://c142_shots.cfg")
    print("C142_SHOTS failures=", failures)
    quit(1 if failures else 0)
