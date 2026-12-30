extends SceneTree
# KES-C-116 the chapter's five stages (松林要塞 1-1 .. 1-5) played the fourth dungeon version's way,
# in the game itself (scenes/battle.tscn, DungeonView over DungeonFlow, not the lab).
#  1. The game: the main scene is battle.tscn with the formal flow (no lab stages, the same two
#     chapter tabs); every chapter stage is a dungeon (a random map, the whole map to clear), in
#     its own art (1-1, 1-2, 1-4 jungle; 1-3, 1-5 dungeon); 0.5.0's field stays in battle.json.
#  2. The team: a run fields the profile's own team, not a trial; levels, skills, talents and
#     gear go into the sim (the profile's loadout) and show in the heroes' numbers.
#  3. Maps: every new run a new seed (settings.cfg [dungeon] next_seed), 重试 the same map.
#  4. 1-1 through battle.tscn, the autopilot to victory: the result books coins (kills x the
#     stage's kill pay + its win pay, no wave pay), the first clear, the stars, saves, and offers
#     下一关 1-2 on a new map.
#  5. A save from the 0.5.0 field (the same content without the dungeon blocks) carries on: its
#     cleared stages and stars stay, 出战 is the next stage, now a dungeon, booked on top.
#  6. The bosses: 1-3 / 1-5 have the field kits' phases and moves plus charge, leap and shift, no
#     walk; the rivets on the arena's rivet tiles, the rocks on the arena's floor; 越战越急 waits
#     for the fight. 1-5 through battle.tscn with a 1-5 team: the ogre falls, the map is cleared,
#     the fog and the minimap drawn.
#   godot --headless --path game --script res://tests/c116_chapter.gd
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const DungeonFlow = preload("res://src/ui/dungeon_flow.gd")
const DungeonSim = preload("res://src/battle/dungeon_sim.gd")
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")
const BattleSim = preload("res://src/battle/battle_sim.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Campaign = preload("res://src/meta/campaign.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const Profile = preload("res://src/meta/profile.gd")
const Progression = preload("res://src/meta/progression.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
const HeroPath = preload("res://tests/lib/hero_path.gd")
const CFG := "user://c116_chapter.cfg"
const SAVE := "user://c116_save"
const PINE := ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]
const THEMES := ["jungle", "jungle", "dungeon", "jungle", "dungeon"]
var failures := 0
var checks := 0
var content := {}

func check(ok: bool, what: String):
    checks += 1
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Unlocks.all_open = true      # KES-C-80: every feature open, no intros
    content = Content.load_all()
    run.call_deferred()

func run():
    wipe()
    the_game()
    the_team()
    maps()
    await first_stage()
    old_save()
    bosses()
    await last_stage()
    wipe()
    print("C116_CHAPTER failures=", failures, " checks=", checks)
    quit(1 if failures else 0)

func wipe():
    DirAccess.remove_absolute(CFG)
    for dir in [SAVE, SAVE + "_old"]:
        var d := DirAccess.open(dir)
        if d != null:
            for f in d.get_files():
                d.remove(f)
            DirAccess.remove_absolute(dir)

func flow(dir := "") -> DungeonFlow:
    return DungeonFlow.new({}, {}, CFG, dir, false)

# ---- 1. the game ----

func the_game():
    var main := str(ProjectSettings.get_setting("application/run/main_scene"))
    check(main == "res://scenes/battle.tscn", "the main scene is battle.tscn (%s)" % main)
    var scene := FileAccess.get_file_as_string(main)
    check(scene.contains("res://src/ui/dungeon_view.gd") and not scene.contains("lab = true"), "battle.tscn is the dungeon view, not the lab")
    var f := flow()
    check(not f.lab and f.stage_order() == PINE, "the formal flow: the chapter's five stages only (%s)" % [f.stage_order()])
    check(not f.data.battle.stages.any(func(st): return str(st.id).begins_with("dungeon_")), "no lab stage in the game")
    check(f.open_home() and f.open_map(), "the map opens")
    var tabs: Array = f.chapter_model()
    check(tabs.size() == 2 and tabs[0].name == "松林要塞" and tabs[1].soon, "the same two chapter tabs (%d)" % tabs.size())
    check(f.home_stage() == "pine_01", "出战 starts on 1-1")
    for i in range(PINE.size()):
        var id: String = PINE[i]
        check(f.is_dungeon(id) and DungeonSim.is_dungeon_stage(content, id), "%s is a dungeon stage" % id)
        var st: Dictionary = Content.find_stage(content.battle, id)
        check(st.has("field") and st.has("goal") and st.dungeon is Dictionary, "%s keeps the 0.5.0 field beside its dungeon block" % id)
        f.new_run(id)
        check(f.dungeon_sim() and f.sim.goal_cfg == {"clear": true} and f.sim.stage.barrels.is_empty(), "%s: a dungeon run, the whole map to clear" % id)
        check(f.theme == THEMES[i], "%s in the %s art (%s)" % [id, THEMES[i], f.theme])
        check(f.sim.star_time() == float(st.dungeon.star_time), "%s: the time star at the block's line (%.0f s)" % [id, f.sim.star_time()])
        check(f.sim.pay("kill", "kill_gold") == int(st.dungeon.pay.kill) and f.sim.pay("win", "win_gold") == int(st.dungeon.pay.win), "%s: the block's pay" % id)
        check(str(f.sim.stage.reward) == str(st.reward), "%s: the first clear reward kept (%s)" % [id, st.reward])
        check(f.sim.field.has("boss") == st.goal.has("boss") and f.is_boss_stage(id) == st.goal.has("boss"), "%s: boss stage as before" % id)
        var units := {}
        for m in f.sim.mobs:
            if m.id != f.sim.boss_id:
                units[str(m.unit)] = true
        check(units.keys().all(func(u): return st.field.order.has(u)), "%s: the stage's own line-up (%s)" % [id, units.keys()])
        var h: Dictionary = f.hud()
        check(h.wave_label == str(f.data.dungeon.text.left) % f.sim.mobs_left(), "%s: the HUD counts the enemies left (%s)" % [id, h.wave_label])
    # The plain sim still plays the 0.5.0 field (the fallback, and the engine tests that run it).
    var b := BattleSim.new(content, "pine_01", {"seed": 1})
    check(b.goal_cfg.has("kills") and b.get("map") == null, "BattleSim on 1-1: the 0.5.0 field (%s)" % [b.goal_cfg])

# ---- 2. the profile's team and loadout ----

func the_team():
    var f := flow()
    for id in ["penny", "nick"]:
        Heroes.grant(f.profile, id, f.data)
    f.profile.team_slots = 3
    f._roster_from_profile()
    check(f.roster.set_team({"lead": "bruno", "aids": ["penny", "nick"]}).ok, "a three hero team")
    f.profile = Profile.with_team(f.profile, f.roster.team)
    f.new_run("pine_02")
    check(not f.trial and f.sim.team == f.roster.team, "the profile's team takes the field, not a trial (%s)" % [f.sim.team])
    var lo: Dictionary = Progression.loadout(f.profile, f.data)
    check(f.sim.opts.heroes == lo.heroes and f.sim.opts.stars == lo.stars and f.sim.opts.get("kit", {}) == lo.get("kit", {}), "the run carries the profile's loadout")
    var hp1 := hero_hp(f.sim, "bruno")
    f.profile.heroes.owned.bruno.level = 8
    f.new_run("pine_02")
    check(hero_hp(f.sim, "bruno") > hp1, "a higher level shows in the dungeon run (%d -> %d)" % [hp1, hero_hp(f.sim, "bruno")])

func hero_hp(s, id: String) -> int:
    for h in s.heroes:
        if str(h.stats.id) == id:
            return int(h.max_hp)
    return -1

# ---- 3. map seeds ----

func maps():
    var f := flow()
    f.new_run("pine_01")
    var s0: int = f.dungeon_seed
    var g0: PackedByteArray = f.sim.map.grid
    f.retry()
    check(f.dungeon_seed == s0 and f.sim.map.grid == g0, "重试 plays the same map (seed %d)" % s0)
    f.new_run("pine_01")
    check(f.dungeon_seed == s0 + 1 and f.sim.map.grid != g0, "a new run takes the next seed (%d)" % f.dungeon_seed)
    var c := ConfigFile.new()
    c.load(CFG)
    check(int(c.get_value("dungeon", "next_seed", -1)) == f.next_seed, "the next seed kept in settings.cfg")
    check(flow().dungeon_seed >= f.next_seed, "a new session goes on from there")

# ---- 4. 1-1 through the game's scene ----

func view() -> Node:
    var v = load("res://scenes/battle.tscn").instantiate()
    v.manual = true
    v.save_dir = SAVE
    v.settings_path = CFG
    v.home_at_start = false
    root.add_child(v)
    await process_frame
    return v

func pilot_run(v, limit_sec: float) -> int:
    var f = v.flow
    var n := 0
    while f.sim.outcome == "" and n < int(60 * limit_sec):
        Pilot.steer(f.sim, Pilot.goal_boss(f))
        v.tick(1.0 / 60.0)
        Pilot.pick(f)
        n += 1
        if n % 240 == 0:
            v.queue_redraw()
            await process_frame
    v.tick(1.0 / 60.0)
    return n

func first_stage():
    var v = await view()
    var f = v.flow
    check(not v.lab and not f.lab, "battle.tscn runs the formal flow")
    f.next_seed = 1
    f.new_run("pine_01")
    f.sim.opts["seed"] = 1      # the run's own random streams fixed for the test
    f.sim.reset()
    var coins0: int = f.coins()
    var n: int = await pilot_run(v, 240)
    var s = f.sim
    check(s.outcome == "victory" and s.mobs.is_empty() and s.kills == s.total_mobs, "1-1 seed 1 cleared (%s after %.0f s, %d/%d)" % [s.outcome, n / 60.0, s.kills, s.total_mobs])
    check(f.overlay == "result", "1-1: the result (%s)" % f.overlay)
    var r: Dictionary = f.result_model()
    var pay: Dictionary = Content.find_stage(content.battle, "pine_01").dungeon.pay
    # KES-C-130: and each elite killed its own 15 (elites.json drop.gold).
    var eg: int = s.elite_log.kills.size() * int(content.elites.drop.gold)
    check(r.gold == s.kills * int(pay.kill) + int(pay.win) + eg and r.wave_gold == 0 and eg > 0, "1-1 pays %d kills x %d + %d + the elites' %d (%d)" % [s.kills, int(pay.kill), int(pay.win), eg, r.gold])
    check(r.total == s.total_mobs and r.kills == s.kills, "the result counts the map's enemies (%d/%d)" % [r.kills, r.total])
    check(f.coins() == coins0 + int(r.gold), "the coins booked (%d -> %d)" % [coins0, f.coins()])
    check(Profile.first_done(f.profile, "pine_01") and Profile.stars(f.profile, "pine_01").clear, "first clear and the clear star booked")
    check(bool(r.stars.time) == (s.fight_ticks() <= s.ticks(s.star_time())), "the time star by the stage's line")
    check(r.next == "pine_02" and f.result_buttons().main_kind == "next", "下一关 1-2 is the main button")
    var seed: int = f.dungeon_seed
    check(f.next_stage() and f.stage_id == "pine_02" and f.dungeon_sim() and f.dungeon_seed == seed + 1, "下一关 1-2 on a new map")
    var again := flow(SAVE)
    check(again.coins() == f.coins() and Profile.first_done(again.profile, "pine_01"), "the result was saved")
    v.queue_free()
    await process_frame

# ---- 5. a 0.5.0 save carries on ----

func field_content() -> Dictionary:
    var c := Content.load_all()
    c.battle = c.battle.duplicate(true)
    for st in c.battle.stages:
        st.erase("dungeon")
    c.erase("dungeon")
    return c

func old_save():
    var dir := SAVE + "_old"
    var old := BattleFlow.new(field_content(), {}, CFG, dir)
    var stars := {"pine_01": [true, true, false], "pine_02": [true, false, true], "pine_03": [true, true, true]}
    for id in ["pine_01", "pine_02", "pine_03"]:
        old.new_run(id)
        check(not old.dungeon_sim() and (old.sim.goal_cfg.has("kills") or old.sim.goal_cfg.has("boss")), "0.5.0 %s: the field" % id)
        old.sim.team_hp = old.sim.max_hp if stars[id][1] else 1
        old.sim.downs = 0 if stars[id][1] else 1
        old.sim.tick_count = 60 if stars[id][2] else 60 * 600
        old.sim._finish("victory", "clear")
        old.step()
    var best := {}
    for id in stars:
        best[id] = Profile.stars(old.profile, id)
    var coins: int = old.coins()
    var f := flow(dir)
    check(f.coins() == coins and f.save_notice == "", "the 0.5.0 save opens as it was (%d coins, notice %s)" % [f.coins(), f.save_notice])
    for id in stars:
        check(Profile.stars(f.profile, id) == best[id] and f.campaign.stars_of(id) == best[id], "%s keeps its stars %s" % [id, best[id]])
    check(f.campaign.unlocked("pine_04") and not f.campaign.unlocked("pine_05") and f.home_stage() == "pine_04", "出战 goes on at 1-4 (%s)" % f.home_stage())
    f.new_run(f.home_stage())
    check(f.dungeon_sim() and f.stage_id == "pine_04", "1-4 is now a dungeon")
    f.sim._finish("victory", "clear")
    f.step()
    check(Profile.first_done(f.profile, "pine_04") and f.campaign.unlocked("pine_05"), "1-4 booked on top, 1-5 open")
    for id in stars:
        check(Profile.stars(f.profile, id) == best[id], "%s stars untouched" % id)
    check(flow(dir).campaign.unlocked("pine_05"), "and saved")

# ---- 6. the bosses ----

func bosses():
    var d: Dictionary = content.dungeon
    for c in [["pine_03", "pine_ogre", "dungeon_pine_ogre"], ["pine_05", "pine_ogre_ii", "dungeon_pine_ogre_ii"]]:
        var s := DungeonSim.new(content, c[0], {"dungeon_seed": 2, "team": {"lead": "bruno", "aids": ["penny", "nick"]}, "seed": 3})
        var old: Dictionary = content.battle.boss_kits[c[1]]
        check(s.kit == d.boss_kits[c[2]] and not s.kit.has("move") and s.boss_path.is_empty(), "%s: the arena kit %s, no walk" % [c[0], c[2]])
        for i in range(old.phases.size()):
            var rot: Array = s.kit.phases[i].rotation
            check(old.phases[i].rotation.all(func(x): return rot.has(x)) and rot.has("charge") and rot.has("leap"), "%s phase %d: the field moves plus charge and leap" % [c[0], i + 1])
        s.step()
        var b = s.find_mob(s.boss_id)
        check(b != null and s.in_arena(b.p), "%s: the ogre in its arena" % c[0])
        var spots: Array = s.trial_spots(s.ab(s.unit(b).trial))
        check(spots.size() == 2 and spots.all(func(p): return s.in_arena(p) and DungeonGen.floor_at(s.map, DungeonGen.tile_of(s.map, p))), "%s: two rivets on the arena floor" % c[0])
        check(spots.map(func(p): return DungeonGen.tile_of(s.map, p)) == s.map.rivets, "%s: on the layout's rivet tiles" % c[0])
        check(not s.covers.is_empty() and s.covers.all(func(r): return s.in_arena(r.p) and DungeonGen.resolve(s.map, r.p, float(r.radius)).distance_to(r.p) < 0.5), "%s: %d rocks on the arena floor" % [c[0], s.covers.size()])
        for i in range(60 * 70):
            s.step()
        check(not s.in_arena(s.center) and int(b.get("woke", -1)) < 0 and s.haste_level() == 0, "%s: 70 s out of the arena, the ogre asleep and not hasted (%d)" % [c[0], s.haste_level()])

func last_stage():
    var v = await view()
    var f = v.flow
    # A 1-5 team: every hero a player has on first reaching 1-5 (tests/lib/hero_path.gd).
    var lv: Dictionary = HeroPath.levels(f.data)["pine_05"]
    for id in lv:
        f.profile.heroes.owned[id] = HeroPath.spend(f.data, str(id), int(lv[id])).heroes.owned[id]
    f.profile.team_slots = 3
    f._roster_from_profile()
    f.roster.set_team({"lead": "bruno", "aids": ["penny", "nick"]})
    f.profile = Profile.with_team(f.profile, f.roster.team)
    # KES-C-132: on the map as this card made it (no props): with props a 疾风 shrine's boon can still be on
    # when the ogre wakes, and it falls before its leap (tests/c132_loot.gd has the props).
    f.data = f.data.duplicate()
    f.data.dungeon = f.data.dungeon.duplicate(true)
    f.data.dungeon.props.on = false
    # KES-C-131: map 3 (the new enemies changed who stands in map 1's packs; on it the ogre fell
    # before it leapt or shifted, a charge only). The checks are as before.
    f.next_seed = 3
    f.new_run("pine_05")
    f.sim.opts["seed"] = 3
    f.sim.reset()
    check(f.theme == "dungeon" and f.fog_on(), "1-5 in the dungeon art, fog on")
    var n: int = await pilot_run(v, 400)
    var s = f.sim
    check(s.outcome == "victory" and s.boss_dead and s.mobs.is_empty(), "1-5 seed 3: the ogre down, the map cleared (%s after %.0f s, %d left)" % [s.outcome, n / 60.0, s.mobs_left()])
    check(int(s.boss_moves.get("charge", 0)) > 0 and int(s.boss_moves.get("leap", 0)) + int(s.boss_moves.get("shift", 0)) > 0, "1-5: the arena moves came (%s)" % [s.boss_moves])
    check(v.fog_drawn > 0 and v.mini_drawn > 0, "1-5: the fog and the minimap drawn")
    check(f.overlay == "result" and Profile.first_done(f.profile, "pine_05"), "1-5: the result, booked")
    v.queue_free()
    await process_frame
