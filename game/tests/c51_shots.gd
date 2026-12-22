extends SceneTree
# KES-C-51 evidence tool (not in check.py): screenshots of the 1-3 and 1-5 bosses on their
# new mid-field spot (room above them), the walk hint (route and spot), the boss on its way,
# the squad walking above the boss, and red skill warnings (the stage's opening skill and a
# barrage) from the new spot, on a (virtual) display. Not a physical screen: Xvfb + Mesa
# llvmpipe.
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c51_shots.gd -- <out dir>
# Prints one C51_SHOTS line per picture (boss foot point, walk state) and C51_SHOTS failures=0.
const Unlocks = preload("res://src/meta/unlocks.gd")
const Ground = preload("res://src/battle/ground.gd")
const BossRoom = preload("res://tests/lib/boss_room.gd")
const Slots = preload("res://tests/lib/slots.gd")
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
    var b = boss()
    print("C51_SHOTS %s boss=%s screen_y=%d move=%s warning=%s" % [name, b.p, foot_y(b),
        "none" if b.move == null else ("hint" if f.sim.tick_count < int(b.move.go_tick) else "walk"),
        "none" if b.tell == null else str(b.tell.get("skill", "trial"))])

func foot_y(b) -> int:
    return int(Ground.to_screen(f.sim.cfg, b.p).y)

func ticks(n: int):
    for i in range(n):
        view.tick(1.0 / HZ)

# The rally point and the squad straight to c (no walking there first).
func place(c: Vector2):
    var s = f.sim
    s.center = c
    s.goal = c
    for h in s.heroes:
        h.p = c + s.pair(h.stats.offset)

func start(stage_id: String):
    f.new_run(stage_id)
    Slots.open_all(f)          # KES-C-47: three heroes in the pictures (a new profile fields Bruno alone)
    f.sim.up.on = false        # no level-up panel over the pictures
    f.sim.team_hp = 99999      # the squad stands in the warnings on purpose
    ticks(30)

# Steps until the boss warns (sid "" = any skill), at most limit ticks; then lets the red
# area fill for `fill` of its tell.
func wait_warn(sid: String, fill: float) -> bool:
    var b = boss()
    for i in range(900):
        ticks(1)
        if b.tell != null and b.tell.has("skill") and (sid == "" or b.tell.skill == sid):
            ticks(int((int(b.tell.end_tick) - int(b.tell.start_tick)) * fill))
            return true
    return false

func stage_shots(stage_id: String, tag: String):
    start(stage_id)
    var b = boss()
    check(b.p == f.sim.boss_path[0], "%s: boss on its first route point" % tag)
    check(foot_y(b) >= 420.0, "%s: boss foot well under the top bar (%d)" % [tag, foot_y(b)])
    await shot(tag + "_boss_spot")
    # The squad in the room above the boss: the middle of the spots where every hero sprite
    # stays under the boss bar and over the boss (tests/lib/boss_room.gd).
    var spots: Array = BossRoom.spots(view, f.sim)
    check(not spots.is_empty(), "%s: room above the boss" % tag)
    var d: int = spots[spots.size() / 2] if not spots.is_empty() else 300
    place(b.p - Vector2(0, d))
    # V-169: field enemies standing on the hero slots hide the heroes in the picture; clear them.
    f.sim.mobs = f.sim.mobs.filter(func(m): return m.id == f.sim.boss_id or f.sim.heroes.all(func(h): return m.p.distance_to(h.p) > 90.0))
    check(BossRoom.fits(view, f.sim), "%s: squad clear of the bar and the boss" % tag)
    await shot(tag + "_room_above")
    print("C51_SHOTS %s squad %d u above the boss (fits %d..%d)" % [tag, d, spots[0] if not spots.is_empty() else 0, spots[-1] if not spots.is_empty() else 0])
    # Opening skill from the new spot, the squad under the boss.
    place(b.p + Vector2(0, 265))
    check(wait_warn("", 0.6), "%s: opening skill warned" % tag)
    await shot(tag + "_skill_warning")
    # Walk hint: set the boss off as soon as nothing is warned.
    for i in range(300):
        if b.tell == null and b.trial == null:
            break
        ticks(1)
    b.since_move = 99
    ticks(int(float(f.sim.kit.move.tell) * HZ * 0.5))
    check(b.move != null and f.sim.tick_count < int(b.move.go_tick), "%s: walk hint up" % tag)
    await shot(tag + "_move_hint")
    ticks(int(float(f.sim.kit.move.tell) * HZ * 0.5) + 90)
    check(b.move != null and b.p != b.move.from, "%s: boss on its way" % tag)
    await shot(tag + "_walking")
    # A barrage from wherever the boss stands now.
    for i in range(600):
        if b.move == null and b.tell == null:
            break
        ticks(1)
    f.sim.kit = f.sim.kit.duplicate(true)
    for ph in f.sim.kit.phases:
        ph.rotation = ["barrage"]
    b.rot = 0
    b.cd = 0
    b.since_move = 0
    place(b.p + Vector2(0, 265))
    check(wait_warn("barrage", 0.5), "%s: barrage warned" % tag)
    await shot(tag + "_barrage")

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
    view.settings_path = "user://c51_shots_settings.cfg"
    root.add_child(view)
    f = view.flow
    await stage_shots("pine_03", "1-3")
    await stage_shots("pine_05", "1-5")
    print("C51_SHOTS failures=", failures)
    quit(1 if failures else 0)
