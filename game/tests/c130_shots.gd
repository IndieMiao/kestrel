extends SceneTree
# KES-C-130 evidence tool (not in check.py; needs a display): the elites through scenes/battle.tscn
# (the game). One screenshot per affix (1-1 map seed 1, its one elite given that affix, the 1-1
# team), taken once the elite chases near the squad and its affix shows (frost: its red circle up;
# fire: patches behind it; summon: goblins climbing out; guardian: its lines); then 1-5 with its
# three two-affix elites (the 1-5 team), and 1-1 played to its result (精英掉落). While waiting for
# a shot the elite is kept at full HP (the shot's own rule, so it lives until its affix shows; the
# game never does this). Not a physical screen: Xvfb + Mesa llvmpipe.
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c130_shots.gd -- <out dir>
const Content = preload("res://src/battle/battle_content.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const Profile = preload("res://src/meta/profile.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
const HeroPath = preload("res://tests/lib/hero_path.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const HZ := 60
var out := ""
var view
var f
var failures := 0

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
    view.settings_path = "user://c130_shots_settings.cfg"
    DirAccess.remove_absolute(view.settings_path)
    view.manual = true
    root.add_child(view)
    f = view.flow
    await process_frame
    for a in ["frenzy", "armored", "fire", "frost", "summon", "guardian"]:
        await affix_shot("pine_01", [[a]], a)
    await affix_shot("pine_05", [], "pine_05")
    await result_shot()
    DirAccess.remove_absolute(view.settings_path)
    print("C130_SHOTS failures=", failures)
    quit(1 if failures else 0)

func shot(name: String):
    view.queue_redraw()
    await process_frame
    await process_frame
    var img: Image = root.get_texture().get_image()
    img.save_png(out.path_join(name + ".png"))
    print("C130_SHOTS ", name, " plate=", view.elite_last_plate, " fire=", view.elite_fire_drawn, " lines=", view.elite_lines_drawn)

func team_for(id: String):
    var lv: Dictionary = HeroPath.levels(f.data)[id]
    for h in lv:
        f.profile.heroes.owned[h] = HeroPath.spend(f.data, str(h), int(lv[h])).heroes.owned[h]
    var team: Dictionary = Play.stage_team(id, f.data)
    f.profile.team_slots = 1 + team.aids.filter(func(x): return x != null).size()
    f._roster_from_profile()
    f.roster.set_team(team)
    f.profile = Profile.with_team(f.profile, f.roster.team)

func start(id: String, forced: Array):
    team_for(id)
    f.next_seed = 1
    f.new_run(id)
    f.sim.opts["seed"] = 1
    if not forced.is_empty():
        f.sim.opts["elite_affixes"] = forced
    f.sim.reset()

# The affix showing on screen near the squad.
func showing(s, m: Dictionary, a: String) -> bool:
    if str(m.get("ai", "")) != "chase" or m.p.distance_to(s.center) > 300.0:
        return false
    match a:
        "frost":
            return m.tell != null and str(m.tell.get("elite", "")) == "frost" and s.tick_count - int(m.tell.start_tick) >= 30
        "fire":
            return s.elite_fire.size() >= 4
        "summon":
            return s.mobs.any(func(x): return int(x.get("summoned_by", -1)) == m.id) or s.pending.any(func(p): return int(p.enemy.get("summoned_by", -1)) == m.id)
        "guardian":
            return s.mobs.any(func(x): return int(x.get("guard_by", -1)) == m.id and x.p.distance_to(s.center) < 400.0)
    return int(m.elite.engaged) >= 0 and s.tick_count - int(m.elite.engaged) >= HZ

func affix_shot(id: String, forced: Array, name: String):
    start(id, forced)
    var s = f.sim
    var n := 0
    var got := false
    while s.outcome == "" and n < 60 * 300:
        Pilot.steer(s, Pilot.goal_boss(f))
        view.tick(1.0 / HZ)
        Pilot.pick(f)
        n += 1
        if n % 2 == 0:
            await process_frame
        var near: Array = s.mobs.filter(func(m): return m.has("elite") and str(m.get("ai", "")) == "chase")
        for m in near:
            m.hp = m.max_hp          # the shot's rule: it lives until its affix shows
        if not near.is_empty() and (name == "pine_05" and near[0].p.distance_to(s.center) < 300.0 and s.tick_count - int(near[0].elite.engaged) >= HZ
                or name != "pine_05" and showing(s, near[0], name)):
            got = true
            break
    check(got, "%s: the elite and its affix on screen" % name)
    await shot("c130-%s" % name)

func result_shot():
    start("pine_01", [["guardian", "fire"]])
    var s = f.sim
    var n := 0
    while s.outcome == "" and n < 60 * 300:
        Pilot.steer(s, Pilot.goal_boss(f))
        view.tick(1.0 / HZ)
        Pilot.pick(f)
        n += 1
    view.tick(1.0 / HZ)
    check(f.overlay == "result" and str(f.result_model().finds_line) != "", "1-1: the result names the elite's item")
    await shot("c130-result-pine_01")
