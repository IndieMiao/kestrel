extends SceneTree
# KES-C-90 evidence tool (not in check.py): enemy normal attacks next to a red-warned skill, on a
# (virtual) display, not a physical screen. Each picture is a real battle moment found by
# playing 1-2 (goblins, guards, runners and archers) with the scripted finger:
#   physical_windup  a melee enemy in its attack animation, about to land on a hero
#   physical_hit     orange claw marks and the gold number on the hero it hit
#   magic_charge     an archer holding its violet orb
#   magic_bolt       a violet bolt flying to its hero
#   magic_hit        the violet disc, ring, star and number on the hero hit
#   skill_hit        a red-warned skill landing (the red number and the plain hit burst), for comparison
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c90_shots.gd -- <out dir>
# Prints one C90_SHOTS line per picture and C90_SHOTS failures=0. "-- --dry" walks the same steps
# and saves nothing (no display needed).
const Unlocks = preload("res://src/meta/unlocks.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const Slots = preload("res://tests/lib/slots.gd")
const HZ := 60.0
const WANT := ["physical_windup", "physical_hit", "magic_charge", "magic_bolt", "magic_hit", "skill_hit"]
var out := ""
var view
var f
var failures := 0
var dry := false
var taken := {}

func _initialize():
    Unlocks.all_open = true
    run.call_deferred()

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func shot(name: String, what: String):
    taken[name] = true
    view.queue_redraw()
    await process_frame
    await process_frame
    print("C90_SHOTS %s%s tick=%d %s" % [name, " (dry)" if dry else "", f.sim.tick_count, what])
    if dry:
        return
    var img: Image = root.get_texture().get_image()
    check(img.get_size() == Vector2i(720, 1280), "%s is 720x1280 (got %s)" % [name, img.get_size()])
    img.save_png(out.path_join(name + ".png"))

func run():
    var args := OS.get_cmdline_user_args()
    dry = args.has("--dry")
    if not dry:
        check(args.size() >= 1, "usage: -- <out dir> | --dry")
        if args.is_empty():
            quit(1)
            return
        out = args[0]
        DirAccess.make_dir_recursive_absolute(out)
    view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.home_at_start = false
    view.save_dir = ""
    view.settings_path = "user://c90_shots_settings.cfg"
    root.add_child(view)
    f = view.flow
    f.new_run("pine_02")
    Slots.open_all(f)
    var s = f.sim
    s.up.xp = -1000000000          # no level-up panels over the pictures
    s.goal_cfg.kills = 1000000
    for h in s.heroes:
        h.max_hp = 1000000
        h.hp = 1000000
    for i in range(7200):
        if taken.size() == WANT.size():
            break
        Finger.active(s, false, 1000000)     # never dodges: skills land too
        view.tick(1.0 / HZ)
        var ev: Array = view.last_events
        for m in s.mobs:
            if m.swing == null:
                continue
            var left: int = int(m.swing.end_tick) - s.tick_count
            if m.swing.basic == "physical" and left == 4 and not taken.has("physical_windup"):
                await shot("physical_windup", "%s -> %s" % [m.unit, m.swing.hero.stats.id])
            elif m.swing.basic == "magic" and left == 6 and not taken.has("magic_charge"):
                await shot("magic_charge", "%s -> %s" % [m.unit, m.swing.hero.stats.id])
        for b in s.bolts:
            var k := float(s.tick_count - int(b.start_tick)) / maxf(1.0, float(int(b.end_tick) - int(b.start_tick)))
            if k > 0.4 and k < 0.7 and not taken.has("magic_bolt"):
                await shot("magic_bolt", "bolt -> %s" % b.hero.stats.id)
        for e in ev:
            if str(e.type) != "team_damage":
                continue
            var kind := str(e.get("basic", ""))
            var name := "physical_hit" if kind == "physical" else ("magic_hit" if kind == "magic" else "skill_hit")
            if taken.has(name):
                continue
            # A few frames after the hit, once the marks are fully drawn in (KES-C-90 V-300).
            for k in range(9):
                view.tick(1.0 / HZ)
            await shot(name, "%s %s on %s" % [e.unit, kind if kind != "" else "skill", e.hero])
            break
    for n in WANT:
        check(taken.has(n), "found %s" % n)
    print("C90_SHOTS failures=%d" % failures)
    quit(1 if failures else 0)
