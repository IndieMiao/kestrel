extends SceneTree
# KES-C-67 evidence tool (not in check.py): screenshots of the 1-3 boss stage's rocks on a
# display: the gold hints, the rocks standing, a barrage with the shelters behind the rocks
# cut out of the red (squad behind a rock), the same in low effects mode, and the rocks
# crumbling. Needs a display (a desktop session, or Xvfb + Mesa llvmpipe on Linux):
#   godot --path game --resolution 720x1280 --script res://tests/c67_shots.gd -- <out dir>
# Prints one C67_SHOTS line per picture and C67_SHOTS failures=0.
const Unlocks = preload("res://src/meta/unlocks.gd")
const HZ := 60.0
var out := ""
var view
var f
var failures := 0

func _initialize():
    Unlocks.all_open = true      # KES-C-80: every feature open, no intros (c80_shots.gd shows the opening)
    run.call_deferred()

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func boss():
    return f.sim.find_mob(f.sim.boss_id)

func shot(name: String):
    await process_frame
    await process_frame
    var img: Image = root.get_texture().get_image()
    check(img.get_size() == Vector2i(720, 1280), "%s is 720x1280 (got %s)" % [name, img.get_size()])
    img.save_png(out.path_join(name + ".png"))
    print("C67_SHOTS %s rocks=%s warning=%s" % [name, f.sim.covers.map(func(c): return [c.p.round(), c.state]),
        "none" if boss().tell == null else str(boss().tell.get("skill", "trial"))])

func ticks(n: int):
    for i in range(n):
        view.tick(1.0 / HZ)

func place(c: Vector2):
    var s = f.sim
    s.center = c
    s.goal = c
    for h in s.heroes:
        h.p = c + s.pair(h.stats.offset)
        h.target = s.NO_TARGET

func run():
    var args := OS.get_cmdline_user_args()
    if args.is_empty() or DisplayServer.get_name() == "headless":
        printerr("usage (needs a display): -- <out dir>")
        quit(2)
        return
    out = args[0]
    DirAccess.make_dir_recursive_absolute(out)
    view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = "user://c67_shots_settings.cfg"
    root.add_child(view)
    f = view.flow
    f.new_run("pine_03")
    var s = f.sim
    s.up.on = false            # no level-up panel over the pictures
    s.team_hp = 99999          # the squad stands in the warnings on purpose
    s.kit = s.kit.duplicate(true)
    for ph in s.kit.phases:
        ph.rotation = ["barrage"]
    ticks(int(float(s.cover_cfg().hint_sec) * HZ * 0.5))
    check(s.covers.all(func(c): return c.state == "hint"), "rocks announced")
    await shot("1-3_rock_hints")
    ticks(int(float(s.cover_cfg().hint_sec) * HZ * 0.5) + 30)
    check(s.covers_ready(), "rocks up")
    await shot("1-3_rocks")
    # The squad walks into reach; hide it behind the first rock once the barrage is warned.
    place(boss().p + Vector2(0, 265))
    var b = boss()
    for i in range(600):
        ticks(1)
        if b.tell != null and b.tell.get("skill", "") == "barrage":
            break
    check(b.tell != null, "barrage warned")
    if b.tell != null:
        var c: Dictionary = b.tell.covers[0]
        var u: Vector2 = (c.center - b.tell.cover_from).normalized()
        place(c.center + u * (float(c.radius) + 120.0))
        ticks(int((int(b.tell.end_tick) - int(b.tell.start_tick)) * 0.5))
        await shot("1-3_barrage_shelter")
        f.low_fx = true
        await shot("1-3_barrage_shelter_low_fx")
        f.low_fx = false
        for i in range(200):
            ticks(1)
            if b.tell == null:
                break
        ticks(4)
        await shot("1-3_rocks_crumble")
    print("C67_SHOTS failures=", failures)
    quit(1 if failures else 0)
