extends SceneTree
# engine-tests: skip KES-C-112 report tool: timings for docs/plans/C-112.md (sim cost, and frame cost when a display is there)
# KES-C-112 (from c107_perf.gd): the logic also times the map with every enemy idle and strolling (the
# squad standing in the start room); on screen, besides the no-boss map in both themes, the boss stage
# in the dungeon theme with the squad put in the arena (the boss's charge, leap and shift on screen).
# 1. Logic: the sim's step() cost in microseconds (mean, p95, max) on the no-boss and the boss stage:
#    a) the autopilot clearing the map (as played), b) the worst case: every enemy of the map alerted at
#    once and chasing the squad, which stands still.
# 2. With a display (not --headless): the dungeon scene at real speed driven by the autopilot for
#    --sec seconds, once per art theme (KES-C-111: jungle, then dungeon, the same map), wall-clock
#    time per frame (mean, p95, max) and the enemies drawn on screen. On Xvfb this is Mesa llvmpipe
#    (software), not a phone GPU.
#   godot --headless --path game --script res://tests/c112_perf.gd
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 --script res://tests/c112_perf.gd -- --sec 40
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
        var f := DungeonFlow.new({}, {}, "user://c112_perf.cfg", "")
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
        print("C112_PERF sim played stage=%s seed=%d outcome=%s total=%d most_chasing=%d %s" % [st[0], st[1], f.sim.outcome, f.sim.total_mobs, peak, stats(us)])
        # Every enemy idle and strolling: the squad stands in the start room for 20 s.
        var w := DungeonSim.new({}, st[0], {"dungeon_seed": st[1], "team": TEAM, "upgrades": false, "seed": 7})
        w.step()
        us = []
        for k in range(60 * 20):
            var t0 := Time.get_ticks_usec()
            w.step()
            us.append(Time.get_ticks_usec() - t0)
        print("C112_PERF sim idle_strolling stage=%s seed=%d mobs=%d strolls=%d %s" % [st[0], st[1], w.mobs.size(), w.wanders, stats(us)])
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
        print("C112_PERF sim all_chasing stage=%s seed=%d mobs=%d most_within_700=%d %s" % [st[0], st[1], s.total_mobs, near, stats(us)])
    if DisplayServer.get_name() == "headless":
        print("C112_PERF view skipped (headless)")
        quit()
        return
    # KES-C-111: the same map (no-boss stage, seed 3) once per art theme, each run fresh.
    for theme in ["jungle", "dungeon"]:
        await view_run(theme)
    await view_run("dungeon", "dungeon_02", 2, true)
    await view_run("jungle", "dungeon_02", 2, true)
    # Baseline on the same screen: the shipped battle scene on 1-4, the squad standing (the field
    # keeps its enemies at a density), as long.
    var base = load("res://scenes/battle.tscn").instantiate()
    base.save_dir = ""
    base.settings_path = "user://c112_perf_base.cfg"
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
    print("C112_PERF baseline pine_04 battle.tscn frames=%d mobs_max=%d %s" % [frames.size(), mobs, stats(frames)])
    quit()

# One dungeon run on screen in the given art theme for sec seconds of wall-clock time: frame
# times, the enemies drawn on screen and the ground bake time. arena: the squad starts in the boss
# arena (the boss fight on screen).
func view_run(theme: String, stage := "dungeon_01", seed := 3, arena := false):
    var view = load("res://scenes/dungeon.tscn").instantiate()
    view.save_dir = ""
    view.settings_path = "user://c112_perf_view.cfg"
    DirAccess.remove_absolute(view.settings_path)
    view.home_at_start = false
    root.add_child(view)
    var fl = view.flow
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
    print("C112_PERF view theme=%s stage=%s seed=%d arena=%s adapter=%s frames=%d on_screen_mean=%.1f on_screen_max=%d bake_ms=%.0f boss_moves=%s %s" % [theme, stage, seed, arena,
        RenderingServer.get_video_adapter_name(), frames.size(), float(sum) / maxf(1, shown.size()), most, view.bake_ms,
        var_to_str(fl.sim.boss_moves).replace("\n", " "), stats(frames)])
    view.queue_free()
    await process_frame
