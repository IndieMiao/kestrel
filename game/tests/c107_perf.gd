extends SceneTree
# engine-tests: skip KES-C-107 report tool: timings for docs/plans/C-107.md (sim cost, and frame cost when a display is there)
# 1. Logic: the sim's step() cost in microseconds (mean, p95, max) on the no-boss and the boss stage:
#    a) the autopilot clearing the map (as played), b) the worst case: every enemy of the map alerted at
#    once and chasing the squad, which stands still.
# 2. With a display (not --headless): the dungeon scene at real speed driven by the autopilot for
#    --sec seconds, once per art theme (KES-C-111: jungle, then dungeon, the same map), wall-clock
#    time per frame (mean, p95, max) and the enemies drawn on screen. On Xvfb this is Mesa llvmpipe
#    (software), not a phone GPU.
#   godot --headless --path game --script res://tests/c107_perf.gd
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 --script res://tests/c107_perf.gd -- --sec 40
const DungeonSim = preload("res://src/battle/dungeon_sim.gd")
const DungeonFlow = preload("res://src/ui/dungeon_flow.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
const TEAM := {"lead": "bruno", "aids": ["penny", "nick"]}
var sec := 40.0

func _initialize():
    var args := OS.get_cmdline_user_args()
    for k in range(args.size() - 1):
        if args[k] == "--sec":
            sec = float(args[k + 1])
    run.call_deferred()

func stats(us: Array) -> String:
    us.sort()
    var sum := 0.0
    for x in us:
        sum += x
    return "mean=%.0fus p95=%.0fus max=%.0fus n=%d" % [sum / maxf(1, us.size()), us[int(us.size() * 0.95)], us[-1], us.size()]

func run():
    for st in [["dungeon_01", 3], ["dungeon_02", 2]]:
        var f := DungeonFlow.new({}, {}, "user://c107_perf.cfg", "")
        f.next_seed = st[1]
        f.new_run(st[0])
        f.sim.opts["seed"] = 7
        f.sim.reset()
        var us: Array = []
        var peak := 0
        while f.sim.outcome == "" and us.size() < 60 * 300:
            Pilot.drive(f)
            var t0 := Time.get_ticks_usec()
            f.step()
            us.append(Time.get_ticks_usec() - t0)
            Pilot.pick(f)
            peak = maxi(peak, f.sim.mobs.filter(func(m): return str(m.get("ai", "")) == "chase").size())
        print("C107_PERF sim played stage=%s seed=%d outcome=%s total=%d most_chasing=%d %s" % [st[0], st[1], f.sim.outcome, f.sim.total_mobs, peak, stats(us)])
        # Worst case: everything chases a squad that stands still (and fights).
        var s := DungeonSim.new({}, st[0], {"dungeon_seed": st[1], "team": TEAM, "upgrades": false, "seed": 7})
        s.step()
        s.ai = s.ai.duplicate()
        s.ai.leash_radius = 1e9      # nobody gives up
        s.ai.field_tiles = 1000      # the walk field covers the whole map
        s._center_tile = Vector2i(-1, -1)
        for m in s.mobs:
            if m.id != s.boss_id:
                m.ai = "chase"
        us = []
        var near := 0
        for k in range(60 * 20):
            var t0 := Time.get_ticks_usec()
            s.step()
            us.append(Time.get_ticks_usec() - t0)
            near = maxi(near, s.mobs.filter(func(m): return m.p.distance_to(s.center) < 700.0).size())
            if s.outcome != "":
                break
        print("C107_PERF sim all_chasing stage=%s seed=%d mobs=%d most_within_700=%d %s" % [st[0], st[1], s.total_mobs, near, stats(us)])
    if DisplayServer.get_name() == "headless":
        print("C107_PERF view skipped (headless)")
        quit()
        return
    # KES-C-111: the same map (no-boss stage, seed 3) once per art theme, each run fresh.
    for theme in ["jungle", "dungeon"]:
        await view_run(theme)
    # Baseline on the same screen: the shipped battle scene on 1-4, the squad standing (the field
    # keeps its enemies at a density), as long.
    var base = load("res://scenes/battle.tscn").instantiate()
    base.save_dir = ""
    base.settings_path = "user://c107_perf_base.cfg"
    base.home_at_start = false
    root.add_child(base)
    base.flow.new_run("pine_04")
    var frames: Array = []
    var mobs := 0
    var last := Time.get_ticks_usec()
    var start := last
    while (Time.get_ticks_usec() - start) / 1e6 < sec * 0.5 and base.flow.sim.outcome == "":
        if base.flow.overlay == "levelup":
            Pilot.pick(base.flow)
        await process_frame
        var now := Time.get_ticks_usec()
        frames.append(now - last)
        mobs = maxi(mobs, base.flow.sim.mobs.size())
        last = now
    print("C107_PERF baseline pine_04 battle.tscn frames=%d mobs_max=%d %s" % [frames.size(), mobs, stats(frames)])
    quit()

# One dungeon run on screen in the given art theme for sec seconds of wall-clock time: frame
# times, the enemies drawn on screen and the ground bake time.
func view_run(theme: String):
    var view = load("res://scenes/dungeon.tscn").instantiate()
    view.save_dir = ""
    view.settings_path = "user://c107_perf_view.cfg"
    DirAccess.remove_absolute(view.settings_path)
    view.home_at_start = false
    root.add_child(view)
    var fl = view.flow
    fl.next_seed = 3
    fl.new_run("dungeon_01")
    while fl.theme != theme:
        fl.toggle_theme()
    var frames: Array = []
    var shown: Array = []
    var last := Time.get_ticks_usec()
    var start := last
    while (Time.get_ticks_usec() - start) / 1e6 < sec and fl.sim.outcome == "":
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
    print("C107_PERF view theme=%s stage=dungeon_01 seed=3 adapter=%s frames=%d on_screen_mean=%.1f on_screen_max=%d bake_ms=%.0f %s" % [theme,
        RenderingServer.get_video_adapter_name(), frames.size(), float(sum) / maxf(1, shown.size()), most, view.bake_ms, stats(frames)])
    view.queue_free()
    await process_frame
