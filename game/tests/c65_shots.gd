extends SceneTree
# KES-C-65 evidence tool (not in check.py): the same battle moments before and after the
# change, on a (virtual) display, not a physical screen. Uses only what the view had before
# KES-C-65, so the same file also runs in a checkout of the base commit (the "before" set):
#   slam_30 / slam_70   1-3 boss slam over the squad, 30% and 70% into its warning
#   slam_low_70         the same with low effects on
#   barrage_50          1-3 whole-field barrage (KES-C-67: rocks to hide behind), half way
#   sweep_50            1-3 sweep lines, half way
#   mob_60              1-1 goblin circle on the squad, 60% in
#   hero_hit            two frames after a slam lands on the squad (the hit flash)
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c65_shots.gd -- <out dir>
# Prints one C65_SHOTS line per picture (warning, its progress, the heroes: id@foot-damage taken) and
# C65_SHOTS failures=0. Without a display, "-- --dry" walks the same steps and saves nothing.
const Unlocks = preload("res://src/meta/unlocks.gd")
const Slots = preload("res://tests/lib/slots.gd")
const HZ := 60.0
var out := ""
var view
var f
var failures := 0
var dry := false

func _initialize():
    Unlocks.all_open = true      # KES-C-80: every feature open, no intros (c80_shots.gd shows the opening)
    run.call_deferred()

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func boss():
    return f.sim.find_mob(f.sim.boss_id)

func ticks(n: int):
    for i in range(n):
        view.tick(1.0 / HZ)

func tells() -> Array:
    return f.sim.warnings().filter(func(w): return w.shape != "spawn")

func shot(name: String):
    view.queue_redraw()
    await process_frame
    await process_frame
    var ws := tells()
    var desc := "none"
    if not ws.is_empty():
        var w: Dictionary = ws[0]
        desc = "%s %s p=%.2f" % [w.get("skill", w.get("unit", "")), w.shape, view.warn_progress(w)]
    var hs: Array = f.sim.heroes.map(func(h): return "%s@%d,%d-%d" % [h.stats.id, roundi(h.p.x), roundi(h.p.y), 1000000 - int(h.hp)])
    print("C65_SHOTS %s%s low_fx=%s warning=%s heroes=%s" % [name, " (dry)" if dry else "", f.low_fx, desc, " ".join(hs)])
    if dry:
        return
    var img: Image = root.get_texture().get_image()
    check(img.get_size() == Vector2i(720, 1280), "%s is 720x1280 (got %s)" % [name, img.get_size()])
    img.save_png(out.path_join(name + ".png"))

# The rally point and the squad straight to c.
func place(c: Vector2):
    var s = f.sim
    s.center = c
    s.goal = c
    for h in s.heroes:
        h.p = c + s.pair(h.stats.offset)

func start(stage_id: String, low: bool):
    f.set_low_fx(low)
    f.new_run(stage_id)
    Slots.open_all(f)
    var s = f.sim
    s.up.on = false
    s.goal_cfg.kills = 1000000
    for h in s.heroes:
        h.max_hp = 1000000
        h.hp = 1000000

# The boss only casts sid from now on; the squad stands 230 u under it.
func boss_only(sid: String):
    var s = f.sim
    s.kit = s.kit.duplicate(true)
    for ph in s.kit.phases:
        ph.rotation = [sid]
    var b = boss()
    b.rot = 0
    b.cd = 0
    b.since_move = 0
    place(b.p + Vector2(0, 230))

# Steps until a warning of the boss skill sid is up, then until `fill` of it has gone by.
func wait_boss(sid: String, fill: float) -> bool:
    var b = boss()
    for i in range(900):
        ticks(1)
        if b.tell != null and str(b.tell.get("skill", "")) == sid:
            var span := int(b.tell.end_tick) - int(b.tell.start_tick)
            ticks(maxi(0, int(span * fill) - 1))
            return true
    return false

func boss_shots(low: bool, names: Dictionary):
    start("pine_03", low)
    ticks(30)
    boss_only("slam")
    check(wait_boss("slam", 0.3), "slam warned")
    if names.has("slam_30"):
        await shot(names.slam_30)
    var b = boss()
    var tell: Dictionary = b.tell
    ticks(int((int(tell.end_tick) - int(tell.start_tick)) * 0.4))
    await shot(names.slam_70)
    if not names.has("hero_hit"):
        return
    for i in range(300):
        if f.sim.tick_count >= int(tell.end_tick):
            break
        ticks(1)
    ticks(2)
    await shot(names.hero_hit)

func run():
    var args := OS.get_cmdline_user_args()
    dry = args.has("--dry")
    if not dry and (args.is_empty() or DisplayServer.get_name() == "headless"):
        printerr("usage (needs a display): -- <out dir>")
        quit(2)
        return
    if not dry:
        out = args[0]
        DirAccess.make_dir_recursive_absolute(out)
    view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.home_at_start = false
    view.save_dir = ""
    view.settings_path = "user://c65_shots_settings.cfg"
    root.add_child(view)
    f = view.flow
    await boss_shots(false, {"slam_30": "slam_30", "slam_70": "slam_70", "hero_hit": "hero_hit"})
    await boss_shots(true, {"slam_70": "slam_low_70"})
    for sid in ["barrage", "sweep"]:
        start("pine_03", false)
        ticks(30)
        boss_only(sid)
        check(wait_boss(sid, 0.5), "%s warned" % sid)
        await shot(sid + "_50")
    # 1-1: walk the squad onto the nearest goblin and wait for its circle.
    start("pine_01", false)
    ticks(30)
    var s = f.sim
    var got := false
    for i in range(1800):
        var m = null
        for x in s.mobs:
            if x.unit == "goblin" and (m == null or x.p.distance_to(s.center) < m.p.distance_to(s.center)):
                m = x
        if m != null:
            s.set_goal(m.p + Vector2(0, 60))
        ticks(1)
        var ws := tells().filter(func(w): return w.shape == "circle" and str(w.get("unit", "")) == "goblin")
        if not ws.is_empty() and view.warn_progress(ws[0]) >= 0.6:
            got = true
            break
    check(got, "goblin circle warned")
    await shot("mob_60")
    print("C65_SHOTS failures=", failures)
    quit(1 if failures else 0)
