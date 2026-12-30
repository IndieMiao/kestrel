extends SceneTree
# KES-C-132 evidence tool (not in check.py): props, shrines, ground loot and the result's 本局拾取 in the
# game (scenes/battle.tscn) with the team a player has on reaching each stage (tests/lib/hero_path.gd),
# driven by the looting autopilot (tests/lib/loot_pilot.gd). Shots: each kind of prop standing and
# being opened, a shrine and its boon on the HUD, loot glowing on the ground, the 1-1 and 1-3 results
# (a victory), a defeat that kept its haul and a full bag sold for coins. Not a physical screen:
# Xvfb + Mesa llvmpipe.
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c132_shots.gd -- <out dir> [fullbag | shrines | crowded]   (only the full bag's result / the four shrines / the crowded first clear)
const Content = preload("res://src/battle/battle_content.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const Profile = preload("res://src/meta/profile.gd")
const Gear = preload("res://src/meta/gear.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
const Loot = preload("res://tests/lib/loot_pilot.gd")
const HeroPath = preload("res://tests/lib/hero_path.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const HZ := 60
var out := ""
var view
var f
var failures := 0
var taken := {}

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Unlocks.all_open = true
    run.call_deferred()

func run():
    var args := OS.get_cmdline_user_args()
    out = args[0] if args.size() > 0 else OS.get_user_data_dir()
    DirAccess.make_dir_recursive_absolute(out)
    view = load("res://scenes/battle.tscn").instantiate()
    view.save_dir = ""
    view.settings_path = "user://c132_shots_settings.cfg"
    DirAccess.remove_absolute(view.settings_path)
    view.manual = true
    root.add_child(view)
    f = view.flow
    var only: String = args[1] if args.size() > 1 else ""
    if only == "":
        await stage_run("pine_01", 3, true)
        await stage_run("pine_03", 2, true)
        await stage_run("pine_02", 2, false)
    if only in ["", "shrines"]:
        await shrine_kinds()
    if only in ["", "fullbag"]:
        await full_bag("pine_04", 1)
    if only in ["", "crowded"]:
        await crowded()
    if only == "":
        for k in ["leaves", "trash", "crate", "bones", "chest", "shrine", "boon", "loot", "rage", "wind", "ward", "wealth"]:
            check(taken.has(k), "a shot of " + k)
    DirAccess.remove_absolute(view.settings_path)
    print("C132_SHOTS failures=", failures)
    quit(1 if failures else 0)

func shot(name: String):
    view.queue_redraw()
    await process_frame
    await process_frame
    var img: Image = root.get_texture().get_image()
    img.save_png(out.path_join(name + ".png"))
    print("C132_SHOT ", name, " overlay=", f.overlay, " stage=", f.stage_id, " theme=", f.theme,
        " left=", f.sim.mobs_left() if f.dungeon_sim() else -1)

func team_for(id: String):
    var lv: Dictionary = HeroPath.levels(f.data)[id]
    for h in lv:
        f.profile.heroes.owned[h] = HeroPath.spend(f.data, str(h), int(lv[h])).heroes.owned[h]
    var team: Dictionary = Play.stage_team(id, f.data)
    f.profile.team_slots = 1 + team.aids.filter(func(x): return x != null).size()
    f._roster_from_profile()
    f.roster.set_team(team)
    f.profile = Profile.with_team(f.profile, f.roster.team)

func start(id: String, seed: int):
    team_for(id)
    f.next_seed = seed
    f.new_run(id)
    f.sim.opts["seed"] = seed
    f.sim.reset()

# One looting run of stage id; shots of what comes on screen first (a prop of each kind when a hero
# swings at it, a shrine just used with its boon, loot on the ground), then the result. win false:
# the pilot stops once something was picked up and the run is quit (a loss that keeps its haul).
func stage_run(id: String, seed: int, win: bool):
    start(id, seed)
    var s = f.sim
    var n := 0
    while s.outcome == "" and n < 60 * 400:
        Pilot.steer(s, Loot.goal_of(s, 9))
        view.tick(1.0 / HZ)
        Pilot.pick(f)
        n += 1
        if n % 3 == 0:
            await process_frame
        for e in view.last_events:
            await _maybe_shot(id, e)
        if not win and s.picked.items.size() + int(s.picked.gold > 0) >= 2 and n > 60 * 20:
            break
    if not win:
        f.quit()
    while s.outcome == "" and n < 60 * 400:
        view.tick(1.0 / HZ)
        n += 1
    for k in range(int(HZ * 1.5)):
        view.tick(1.0 / HZ)
    await shot("c132-result-%s-%s" % [id, "win" if win else "quit"])
    if f.kit_on() and win:
        f.kit.chest_open = true
        await shot("c132-result-%s-chest" % id)

func _maybe_shot(id: String, e: Dictionary):
    match str(e.type):
        "prop_hit":
            var k := str(e.kind)
            if not taken.has(k):
                taken[k] = true
                await shot("c132-prop-%s-%s" % [k, id])
        "prop_open":
            if str(e.kind) == "chest" and not taken.has("chest"):
                taken["chest"] = true
                for i in range(8):
                    view.tick(1.0 / HZ)
                await shot("c132-prop-chest-%s" % id)
        "shrine":
            if not taken.has("shrine"):
                taken["shrine"] = true
                taken["boon"] = true
                for i in range(20):
                    view.tick(1.0 / HZ)
                await shot("c132-shrine-%s-%s" % [str(e.kind), id])
        "loot_drop":
            if int(e.get("q", -1)) >= 0 and not taken.has("loot"):
                taken["loot"] = true
                for i in range(12):
                    view.tick(1.0 / HZ)
                await shot("c132-loot-%s" % id)

# Each shrine kind once (review V-376): 1-1 seed 3's first shrine made that kind, the squad put on it, a
# moment later its glow gone and its boon chip on the HUD.
func shrine_kinds():
    for k in ["rage", "wind", "ward", "wealth"]:
        start("pine_01", 3)
        view.fx.clear()
        var s = f.sim
        var sh = s.shrines[0]
        sh.kind = k
        s.center = sh.p + Vector2(0, 90)
        s.goal = s.center
        for h in s.heroes:
            h.p = s.center + Vector2(0, 20)
        for i in range(30):
            view.tick(1.0 / HZ)
        s.center = sh.p
        s.goal = sh.p
        for i in range(40):
            view.tick(1.0 / HZ)
        var b: Array = f.hud().boons
        check(b.size() == 1 and str(b[0].kind) == k, "%s: its boon chip on the HUD" % k)
        taken[k] = true
        await shot("c132-shrine-kind-%s" % k)

# A run with the bag and the stash full: the items picked up over them are sold on the result. A
# replay of the stage (its first clear already booked: no hero show, no slot line over the result).
func full_bag(id: String, seed: int):
    f.profile.stages[id] = {"stars": {"clear": true, "hp": false, "time": false}, "first": true}
    start(id, seed)
    var b: Dictionary = f.profile
    if not b.has("kit"):
        b["kit"] = Gear.fresh_gear()
    var rng := RandomNumberGenerator.new()
    rng.seed = 132
    while b.kit.bag.size() < Gear.bag_size(f.data) or b.kit.stash.size() < Gear.stash_size(f.data):
        Gear.give(b, Gear.roll_item(rng, f.data, {"level": 2, "q": 0}), f.data)
    var s = f.sim
    var n := 0
    while s.outcome == "" and n < 60 * 400:
        Pilot.steer(s, Loot.goal_of(s, 9))
        view.tick(1.0 / HZ)
        Pilot.pick(f)
        n += 1
        if n % 6 == 0:
            await process_frame
    for k in range(int(HZ * 1.5)):
        view.tick(1.0 / HZ)
    var hm: Dictionary = f.result_model().get("haul", {})
    check(f.overlay == "result" and int(hm.get("sold", 0)) > 0 and not f.showing(), "the full bag's result: items sold (%s)" % hm.get("sold_line", ""))
    await shot("c132-result-%s-fullbag" % id)

# 1-4's first clear (the 新功能 strip and the slot line fill the panel) with a full bag: 本局拾取 is the
# chip "×n 卖k +m" (review V-376). Test set-up: three items picked up are put on the run.
func crowded():
    var v2 = load("res://scenes/battle.tscn").instantiate()
    v2.save_dir = ""
    v2.settings_path = "user://c132_shots_crowded.cfg"
    v2.manual = true
    root.remove_child(view)
    root.add_child(v2)
    var g = v2.flow
    for st in ["pine_01", "pine_02", "pine_03"]:
        g.profile.stages[st] = {"stars": {"clear": true, "hp": true, "time": false}, "first": true}
    g.profile.team_slots = 2
    g._apply_profile()
    var rng := RandomNumberGenerator.new()
    rng.seed = 132
    while Gear.g(g.profile).bag.size() < Gear.bag_size(g.data) or Gear.g(g.profile).stash.size() < Gear.stash_size(g.data):
        Gear.give(g.profile, Gear.roll_item(rng, g.data, {"level": 2, "q": 0}), g.data)
    g.new_run("pine_04")
    for i in range(3):
        g.sim.picked.items.append(Gear.roll_item(rng, g.data, {"level": 8, "q": i % 2}))
    g.sim.tick_count = 1800
    g.sim._finish("victory", "clear")
    g.step()
    if g.showing():
        g.show.skip_all()
    for i in range(10):
        v2.tick(1.0 / HZ)
    var m: Dictionary = g.result_model().haul
    check(bool(m.chip) and str(m.chip_text).contains("卖"), "the crowded first clear: the chip (%s)" % m.chip_text)
    var keep = f
    f = g
    view = v2
    await shot("c132-result-pine_04-first-crowded")
    f = keep
