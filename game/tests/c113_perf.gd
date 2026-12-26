extends SceneTree
# engine-tests: skip KES-C-113 report tool: timings for docs/plans/C-113.md (fog cost, frame cost with the ambience all on / all off)
# KES-C-113 (from c112_perf.gd):
# 1. Logic (headless too): the fog's reveal per tick (microseconds) while the autopilot clears the map.
# 2. With a display (not --headless): the dungeon scene at real speed for --sec seconds per run, each
#    stage and theme twice: every ambience switch and the fog on, then all off (C-112's look); with
#    --each also once per switch alone on top of all off. Wall-clock time per frame (mean, p95, max),
#    the enemies on screen. On Xvfb this is Mesa llvmpipe (software), not a phone GPU.
#   godot --headless --path game --script res://tests/c113_perf.gd
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 --script res://tests/c113_perf.gd -- --sec 30 [--each]
const DungeonSim = preload("res://src/battle/dungeon_sim.gd")
const DungeonFlow = preload("res://src/ui/dungeon_flow.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
var sec := 30.0
var each := false
var only := ""

func _initialize():
    var args := OS.get_cmdline_user_args()
    for k in range(args.size()):
        if args[k] == "--sec" and k + 1 < args.size():
            sec = float(args[k + 1])
        if args[k] == "--each":
            each = true
        if args[k] == "--only" and k + 1 < args.size():
            only = args[k + 1]
    run.call_deferred()

func stats(us: Array) -> String:
    us.sort()
    var sum := 0.0
    for x in us:
        sum += x
    if us.is_empty():
        return "n=0"
    return "mean=%.2fms p95=%.2fms max=%.2fms n=%d" % [sum / us.size() / 1000.0, us[int(us.size() * 0.95)] / 1000.0, us[-1] / 1000.0, us.size()]

func run():
    if only == "":
        for st in [["dungeon_01", 3], ["dungeon_02", 2]]:
            var f := DungeonFlow.new({}, {}, "user://c113_perf.cfg", "")
            f.next_seed = st[1]
            f.new_run(st[0])
            f.sim.opts["seed"] = 7
            f.sim.reset()
            var us: Array = []
            var fog_us: Array = []
            while f.sim.outcome == "" and us.size() < 60 * 300:
                Pilot.drive(f)
                var t0 := Time.get_ticks_usec()
                f.sim.step()
                var t1 := Time.get_ticks_usec()
                f._after_step()
                fog_us.append(Time.get_ticks_usec() - t1)
                us.append(t1 - t0)
                Pilot.pick(f)
            print("C113_PERF logic stage=%s seed=%d outcome=%s sim %s | fog+flow %s | fog reveals=%d explored_floor=%.0f%%" % [st[0], st[1], f.sim.outcome, stats(us), stats(fog_us),
                f.fog.reveals, 100.0 * f.fog.floor_share(f.sim.map, func(m, t): return DungeonSim.DungeonGen.floor_at(m, t))])
    if DisplayServer.get_name() == "headless":
        print("C113_PERF view skipped (headless)")
        quit()
        return
    var runs: Array = [["jungle", "dungeon_01", 3, false], ["dungeon", "dungeon_01", 3, false], ["dungeon", "dungeon_02", 2, true]]
    for r in runs:
        if only != "":
            await view_run(r[0], r[1], r[2], r[3], only)
            continue
        await view_run(r[0], r[1], r[2], r[3], "all_on")
        await view_run(r[0], r[1], r[2], r[3], "all_off")
        if each:
            for it in DungeonFlow.new({}, {}, "user://c113_perf.cfg", "").data.dungeon.ambience.items:
                if not it.has("modes") and str(it.id) != "canopy":
                    await view_run(r[0], r[1], r[2], r[3], "only:" + str(it.id))
    quit()

# One dungeon run on screen for sec seconds of wall-clock time. mode: all_on, all_off or only:<id>.
func view_run(theme: String, stage: String, seed: int, arena: bool, mode: String):
    var view = load("res://scenes/dungeon.tscn").instantiate()
    view.save_dir = ""
    view.settings_path = "user://c113_perf_view.cfg"
    DirAccess.remove_absolute(view.settings_path)
    view.home_at_start = false
    root.add_child(view)
    var fl = view.flow
    fl.set_all_amb(mode == "all_on")
    if mode.begins_with("only:"):
        fl.set_amb(mode.substr(5), true)
    fl.set_amb("canopy", true)
    fl.next_seed = seed
    fl.new_run(stage)
    while fl.theme != theme:
        fl.toggle_theme()
    if arena:
        var s = fl.sim
        var r: Rect2i = s.arena_rect()
        var p: Vector2 = (Vector2(r.position) + Vector2(13.5, 26.5)) * s.map.tile
        s.center = p
        s.goal = p
        for h in s.heroes:
            h.p = s._clamp_hero(s.slot_of(h))
        view._cam_run = -1
    var frames: Array = []
    var shown: Array = []
    for k in range(10):
        await process_frame          # the bake and the first fog texture out of the way
    var last := Time.get_ticks_usec()
    var start := last
    while (Time.get_ticks_usec() - start) / 1e6 < sec and fl.sim.outcome == "":
        if arena:
            var g = Pilot.dodge(fl.sim)
            fl.sim.set_drive(Vector2.ZERO if g == null else (g - fl.sim.center).normalized())
        else:
            Pilot.drive(fl)
        Pilot.pick(fl)
        await process_frame
        var now := Time.get_ticks_usec()
        frames.append(now - last)
        shown.append(view.on_screen)
        last = now
    var most := 0
    var sum := 0
    for x in shown:
        most = maxi(most, x)
        sum += x
    var lu: Array = []
    for k in view.layer_us:
        if int(view.layer_us[k]) / maxf(1, frames.size()) >= 50:
            lu.append("%s=%.2f" % [k, int(view.layer_us[k]) / 1000.0 / maxf(1, frames.size() + 10)])
    print("C113_PERF cpu mode=%s theme=%s stage=%s ms/frame: amb_update=%.2f %s" % [mode, theme, stage, view.amb_us / 1000.0 / maxf(1, frames.size() + 10), " ".join(lu)])
    print("C113_PERF view mode=%s theme=%s stage=%s seed=%d arena=%s frames=%d on_screen_mean=%.1f on_screen_max=%d bake_ms=%.0f %s" % [mode, theme, stage, seed, arena,
        frames.size(), float(sum) / maxf(1, shown.size()), most, view.bake_ms, stats(frames)])
    view.queue_free()
    await process_frame
