extends SceneTree
# KES-C-59 evidence tool (not in check.py): screenshots of one HP bar per hero on a (virtual)
# display, not a physical screen. 1-1 with all three slots open, the scripted finger fighting:
#   full     everyone up: a bar over each head, each avatar's own bar in the bottom row
#   down     Penny down where she fell (down animation, the gold revive ring), her avatar dark
#   revive   the rally point on her, the ring half filled
#   up       Penny back with 30% of her bar
#   wipe     everyone down, the result panel (全队倒下)
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c59_shots.gd -- <out dir>
const Unlocks = preload("res://src/meta/unlocks.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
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

func shot(name: String):
    await process_frame
    await process_frame
    var img: Image = root.get_texture().get_image()
    check(img.get_size() == Vector2i(720, 1280), "%s is 720x1280 (got %s)" % [name, img.get_size()])
    img.save_png(out.path_join(name + ".png"))
    print("C59_SHOTS %s overlay=%s hp=%s" % [name, f.overlay, f.sim.heroes.map(func(h): return "%s %d/%d%s" % [h.stats.id,
        h.hp, h.max_hp, " down" if h.down else ""])])

func fight(n: int):
    for i in range(n):
        Finger.active(f.sim)
        view.tick(1.0 / HZ)

func hero(id: String) -> Dictionary:
    for h in f.sim.heroes:
        if h.stats.id == id:
            return h
    return {}

# A hit from the nearest enemy that empties the hero's bar (the sim's own damage path).
func fell(h: Dictionary):
    var m: Dictionary = f.sim.mobs[0]
    f.sim._strike(m, {"attack_id": "c59:%s:%d" % [h.stats.id, f.sim.tick_count], "damage": 99999}, [h])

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
    view.home_at_start = false
    view.save_dir = ""
    view.settings_path = "user://c59_shots_settings.cfg"
    root.add_child(view)
    f = view.flow
    Slots.open_all(f)
    f.sim.up.on = false
    f.sim.opts["seed"] = 3
    fight(150)
    check(f.sim.living().size() == 3, "three heroes up")
    await shot("full")
    var p := hero("penny")
    fell(p)
    f.sim.set_goal(f.sim.center + Vector2(0, -170))    # the squad walks on, Penny stays
    for i in range(70):
        view.tick(1.0 / HZ)
    check(p.down and f.sim.can_revive(p), "Penny down, revivable")
    await shot("down")
    for i in range(400):
        f.sim.set_goal(p.p)
        view.tick(1.0 / HZ)
        if p.revive_hold >= f.sim.revive_ticks() / 2:
            break
    check(p.down and p.revive_hold > 0, "revive half way")
    await shot("revive")
    for i in range(f.sim.revive_ticks()):
        f.sim.set_goal(p.p)
        view.tick(1.0 / HZ)
    for i in range(20):
        view.tick(1.0 / HZ)
    check(not p.down and p.hp == 30, "Penny up with 30")
    await shot("up")
    f.sim.revive = {}
    for h in f.sim.living():
        fell(h)
    for i in range(400):
        view.tick(1.0 / HZ)
        if f.overlay == "result":
            break
    check(f.overlay == "result" and f.result_model().reason_text == "全队倒下", "the wipe result")
    await shot("wipe")
    print("C59_SHOTS failures=", failures)
    quit(1 if failures else 0)
