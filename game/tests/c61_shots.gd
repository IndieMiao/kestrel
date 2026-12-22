extends SceneTree
# KES-C-61 evidence tool (not in check.py): screenshots of the star bonus on a (virtual)
# display, not a physical screen. Profile: team level 8, Bruno 5 stars, Penny owned at 3 stars,
# Nick and Astra on loan (1 star), all three slots open.
#   prepare  编队: each hero card with its star after the name and 伤害 / 生命 bonus on the right
#   battle   1-1 under way: Bruno's bar is longer (5 stars and level 8 on 160)
#   result   1-1 won: the 星级加成 row (each fielded hero's star and bonus)
#   grow     成长: 生命 (stars and level) and the level factors 伤害× 生命×
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c61_shots.gd -- <out dir>
# (or any other virtual display, e.g. gamescope --backend headless -W 720 -H 1280 -- ...)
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
    view.queue_redraw()
    await process_frame
    await process_frame
    var img: Image = root.get_texture().get_image()
    check(img.get_size() == Vector2i(720, 1280), "%s is 720x1280 (got %s)" % [name, img.get_size()])
    img.save_png(out.path_join(name + ".png"))
    print("C61_SHOTS %s overlay=%s stars=%s hp=%s" % [name, f.overlay, f.sim.opts.get("stars", {}),
        f.sim.heroes.map(func(h): return "%s %d/%d" % [h.stats.id, h.hp, h.max_hp])])

func fight(n: int):
    for i in range(n):
        Finger.active(f.sim)
        view.tick(1.0 / HZ)
        if f.overlay != "":
            return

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
    view.settings_path = "user://c61_shots_settings.cfg"
    root.add_child(view)
    f = view.flow
    f.profile.level = 8
    f.profile.heroes.owned["bruno"] = {"stars": 5, "shards": 0}
    f.profile.heroes.owned["penny"] = {"stars": 3, "shards": 0}
    f.profile.heroes.loans.erase("penny")
    Slots.open_all(f)
    f.quit()
    f.open_prepare()
    check(f.overlay == "prepare", "formation open")
    await shot("prepare")
    f.back()
    f.new_run("pine_01")
    f.sim.up.on = false
    fight(240)
    check(f.sim.hero_star("bruno") == 5 and f.sim.hero_star("penny") == 3 and f.sim.hero_star("nick") == 1, "stars in battle")
    await shot("battle")
    f.sim.goal_cfg.kills = f.sim.kills + 2
    fight(3000)
    check(f.overlay == "result" and f.result_model().outcome == "victory", "1-1 won")
    await shot("result")
    f.open_home()                       # KES-C-79: the growth screen is gone; the hero page shows the stars
    f.open_hero("bruno")
    check(f.overlay == "hero", "hero page open")
    await shot("grow")
    print("C61_SHOTS failures=", failures)
    quit(1 if failures else 0)
