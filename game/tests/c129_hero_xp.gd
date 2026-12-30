extends SceneTree
# KES-C-129 (KES-C-119 plan A, A1): the main line without the in-run 三选一, the kills level the heroes.
#  1. The switch: on the chapter's five dungeon stages no upgrade offer and no run XP bar
#     (upgrades.json main_line false); main_line true brings the cards back there; the 0.5.0 field
#     and the lab's dungeon stages keep them.
#  2. 1-1 through the game (battle.tscn, the autopilot to victory, a new profile): no 三选一 panel
#     at any tick, no XP bar; the kills take 布鲁诺 to level 2 on the way, a line at the top says so
#     ("布鲁诺 升到 2 级 · 天赋点 +1", drawn clear of the minimap) and the battle never stops for it;
#     the result books 1-1's 80 XP (0.6.0's amount), 布鲁诺 is level 3 and his new points go into
#     the tree back home.
#  3. The numbers: every stage, first clear and replay, a victory books 0.6.0's stage XP whatever
#     the kills gave; the kills give kill_share of it in step with the map's enemies; a defeat books
#     0.6.0's share of the progress but never less than the kills gave; a hero under the top level
#     levels at the catch-up rate, as the settlement books it; a tavern trial gives none.
#  4. With main_line true through the game: the panel and the XP bar are back on 1-1.
#  5. An install over 0.6.0 (tests/fixtures/c122_profile_060.sav, written by 0.6.0): heroes, their
#     levels, talents and slots, the gear and the cleared stages all there; a 1-5 replay on this
#     build books the 0.6.0 amount on top and the points can be spent.
#   godot --headless --path game --script res://tests/c129_hero_xp.gd
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const DungeonFlow = preload("res://src/ui/dungeon_flow.gd")
const BattleSim = preload("res://src/battle/battle_sim.gd")
const DungeonSim = preload("res://src/battle/dungeon_sim.gd")
const HeroXp = preload("res://src/battle/hero_xp.gd")
const Upgrades = preload("res://src/battle/upgrades.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const Profile = preload("res://src/meta/profile.gd")
const Progression = preload("res://src/meta/progression.gd")
const TeamRules = preload("res://src/meta/team_rules.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
const HeroPath = preload("res://tests/lib/hero_path.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const CFG := "user://c129.cfg"
const SAVE := "user://c129_save"
const PINE := ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]
var failures := 0
var checks := 0
var data := {}

func check(ok: bool, what: String):
    checks += 1
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Unlocks.all_open = true
    data = Content.load_all()
    run.call_deferred()

func run():
    the_switch()
    await first_stage()
    numbers()
    summons()
    cards_back()
    save_060()
    print("C129_HERO_XP checks=%d" % checks)
    print("C129_HERO_XP failures=", failures)
    quit(1 if failures else 0)

func fresh_dir(name: String) -> String:
    var dir := SAVE + "_" + name
    var d := DirAccess.open(dir)
    if d != null:
        for f in d.get_files():
            d.remove(f)
    DirAccess.make_dir_recursive_absolute(dir)
    return dir

func with_cards() -> Dictionary:
    var c := data.duplicate()
    c.upgrades = data.upgrades.duplicate()
    c.upgrades.main_line = true
    return c

func dsim(c: Dictionary, id: String, extra := {}) -> DungeonSim:
    var o := {"dungeon_seed": 1, "seed": 1, "team": Play.stage_team(id, c), "heroes": HeroPath.stage_heroes(id, c)}
    o.merge(extra, true)
    return DungeonSim.new(c, id, o)

# ---- 1. the switch ----

func the_switch():
    check(data.upgrades.get("main_line") == false and float(data.progression.hero_levels.kill_share) > 0.0,
        "the data: main_line false, kill_share %s" % data.progression.hero_levels.get("kill_share"))
    check(data.upgrades.upgrades.size() == 21, "the 21 cards stay in the data")
    for id in PINE:
        var s := dsim(data, id)
        check(s.main_line() and not Upgrades.enabled(s) and HeroXp.enabled(s), "%s: no cards, the kills give hero XP" % id)
        var on := dsim(with_cards(), id)
        check(Upgrades.enabled(on), "%s with main_line true: the cards are back" % id)
        var field := BattleSim.new(data, id, {"team": Play.stage_team(id, data)})
        check(not field.main_line() and Upgrades.enabled(field) and not HeroXp.enabled(field), "%s on 0.5.0's field keeps the cards" % id)
    var lab := DungeonSim.new(data, "dungeon_01", {"dungeon_seed": 1})
    check(not lab.main_line() and Upgrades.enabled(lab) and not HeroXp.enabled(lab), "the lab's dungeon keeps the cards")

# ---- 2. 1-1 through the game ----

func view(dir: String, c := {}) -> Node:
    var v = load("res://scenes/battle.tscn").instantiate()
    v.manual = true
    v.save_dir = dir
    v.settings_path = CFG
    v.home_at_start = false
    root.add_child(v)
    await process_frame
    if not c.is_empty():
        v.flow.data = c
    return v

func first_stage():
    DirAccess.remove_absolute(CFG)
    var v = await view(fresh_dir("first"))
    var f = v.flow
    v.ui_probe = true
    f.next_seed = 1
    f.new_run("pine_01")
    f.sim.opts["seed"] = 1
    f.sim.reset()
    var level0: int = Heroes.level(f.profile, "bruno", f.data)
    var points0 := Heroes.points_free(Heroes.entry(f.profile, "bruno", f.data), f.data, "bruno")
    check(level0 == 1 and f.sim.hx.heroes.has("bruno"), "a new profile: 布鲁诺 level 1 is followed (%s)" % [f.sim.hx.heroes.keys()])
    var panel := false
    var bar := false
    var stopped := false
    var toast := {}
    var drawn := false
    var n := 0
    while f.sim.outcome == "" and n < 60 * 240:
        Pilot.steer(f.sim, Pilot.goal_boss(f))
        v.tick(1.0 / 60.0)
        n += 1
        panel = panel or f.overlay == "levelup" or f.sim.levelup_pending()
        var h: Dictionary = f.hud()
        bar = bar or bool(h.level_on)
        if f.sim.outcome == "" and f.overlay != "":
            stopped = true
        if toast.is_empty() and not h.hero_toasts.is_empty():
            toast = h.hero_toasts[0]
            check(f.overlay == "", "the level up opens no panel (%s)" % f.overlay)
            v.queue_redraw()
            await process_frame
            for b in v.ui_boxes:
                if b.kind == "text" and str(b.s) == str(toast.text):
                    drawn = true
                    var mm: Array = f.data.dungeon.view.minimap
                    check(not b.rect.intersects(Rect2(mm[0], mm[1], mm[2], mm[3])), "the line keeps off the minimap (%s)" % b.rect)
    v.tick(1.0 / 60.0)
    var s = f.sim
    check(s.outcome == "victory", "1-1 cleared by the autopilot (%s, %.0f s)" % [s.outcome, n / 60.0])
    check(not panel and not bar, "no 三选一 panel and no run XP bar all the way (panel %s, bar %s)" % [panel, bar])
    check(not stopped and s.tick_count >= n - 2, "the battle never stopped (%d ticks in %d frames)" % [s.tick_count, n])
    check(str(toast.get("text", "")) == "布鲁诺 升到 2 级 · 天赋点 +1", "the line at the top: %s" % toast.get("text", "none"))
    check(drawn, "the view draws the line")
    check(s.result().hero_ups.size() == 1 and int(s.hx.got) == floori(0.6 * 80), "the kills gave %d XP, one level (%s)" % [s.hx.got, s.result().hero_ups])
    check(f.overlay == "result", "the result opens (%s)" % f.overlay)
    var e: Dictionary = f.profile.ledger[-1]
    check(int(e.xp) == 80 and int(e.heroes_xp.bruno.xp) == 80 and int(e.heroes_xp.bruno.to) == 3,
        "the settlement books 1-1's 80 XP, as 0.6.0 (%s)" % [e.heroes_xp])
    check(Heroes.level(f.profile, "bruno", f.data) == 3, "布鲁诺 is level 3")
    var free0 := Heroes.points_free(Heroes.entry(f.profile, "bruno", f.data), f.data, "bruno")
    check(free0 == points0 + 2, "two new talent points (%d -> %d)" % [points0, free0])
    f.open_home()
    f.open_tree("bruno")
    var lit := ""
    for id in Heroes.tree_ids(f.data, "bruno"):
        if Heroes.block(Heroes.entry(f.profile, "bruno", f.data), f.data, "bruno", str(id)).code == "":
            lit = str(id)
            break
    f.tree_light(lit)
    var free1 := Heroes.points_free(Heroes.entry(f.profile, "bruno", f.data), f.data, "bruno")
    check(lit != "" and free1 == free0 - 1, "a point goes into the tree back home (%s: %d -> %d)" % [lit, free0, free1])
    var again := DungeonFlow.new({}, {}, CFG, SAVE + "_first", false)
    check(Heroes.level(again.profile, "bruno", again.data) == 3 and Heroes.rank(Heroes.entry(again.profile, "bruno", again.data), lit) >= 1,
        "level and the spent point saved")
    v.queue_free()
    await process_frame

# ---- 3. the numbers ----

# n kills of the map's own enemies, as BattleSim._cleanup books them.
func kill_n(s, n: int):
    for k in range(n):
        s.kills += 1
        HeroXp.on_kill(s, {"unit": "goblin"})

# The boss's summons on 1-3 (the autopilot to victory): marked summoned, no hero XP for them.
func summons():
    var s := dsim(data, "pine_03", {"first_clear": true})
    var seen := 0
    var marked := true
    while s.outcome == "" and s.tick_count < 60 * 400:
        Pilot.steer(s, Pilot.boss_goal_of(s, 9))
        s.step()
        for e in s.drain_events():
            if e.type == "spawn" and bool(e.get("summoned", false)):
                seen += 1
                var m = s.find_mob(int(e.target))
                marked = marked and m != null and bool(m.get("summoned", false))
    check(s.outcome == "victory" and seen > 0 and marked, "1-3: the ogre's summons are marked (%s, %d summoned)" % [s.outcome, seen])
    check(s.kills == s.total_mobs + seen and int(s.hx.kills) == s.total_mobs, "1-3: %d kills, %d of them the map's own count for XP" % [s.kills, s.hx.kills])
    check(int(s.hx.got) == floori(float(data.progression.hero_levels.kill_share) * pool("pine_03", true) + 0.0001), "1-3: the share, no more (%d)" % s.hx.got)

func pool(id: String, first: bool) -> int:
    return Heroes.stage_xp(data, id, true, first)

func numbers():
    var share := float(data.progression.hero_levels.kill_share)
    for id in PINE:
        for first in [true, false]:
            var s := dsim(data, id, {"first_clear": first})
            s.step()
            var got := []
            for k in range(1, s.total_mobs + 1):
                s.kills = k
                HeroXp.on_kill(s, {"unit": "goblin"})
                got.append(int(s.hx.got))
            check(got[-1] == floori(share * pool(id, first) + 0.0001), "%s first=%s: the map's kills give %s of %d (%d)" % [id, first, share, pool(id, first), got[-1]])
            var mono := true
            for k in range(1, got.size()):
                mono = mono and got[k] >= got[k - 1]
            check(mono and got[0] < got[-1], "%s: in step with the kills" % id)
            for k in range(3):      # summoned enemies (the boss's, a summoning elite's): nothing
                s.kills += 1
                HeroXp.on_kill(s, {"unit": "goblin", "summoned": true})
            check(int(s.hx.got) == got[-1] and int(s.hx.kills) == s.total_mobs, "%s: summons give nothing" % id)
            s._finish("victory", "clear")
            check(int(s.result().xp) == pool(id, first), "%s first=%s: a victory books 0.6.0's %d (%d)" % [id, first, pool(id, first), s.result().xp])
            # A defeat half way: 0.6.0's share of the progress, at least what the kills gave.
            var d := dsim(data, id, {"first_clear": first})
            d.step()
            kill_n(d, d.total_mobs / 2)
            var old := Heroes.stage_xp(data, id, false, first, d.progress())
            d._finish("defeat", "hp")
            check(int(d.result().xp) == maxi(old, int(d.hx.got)) and int(d.result().xp) >= int(d.hx.got),
                "%s first=%s: a defeat books %d (0.6.0 %d, kills %d)" % [id, first, d.result().xp, old, d.hx.got])
    # The catch-up: 尼克 under the top level levels at twice the rate, as Heroes.book_xp books it.
    var heroes := HeroPath.stage_heroes("pine_05", data)
    var s := DungeonSim.new(data, "pine_05", {"dungeon_seed": 1, "seed": 1, "team": Play.stage_team("pine_05", data), "heroes": heroes,
        "first_clear": true})
    var top := 1
    for h in heroes:
        top = maxi(top, int(heroes[h].level))
    for h in s.hx.heroes:
        check(float(s.hx.heroes[h].mult) == (2.0 if int(heroes[h].level) < top else 1.0), "%s: catch-up x%s" % [h, s.hx.heroes[h].mult])
    s.step()
    kill_n(s, s.total_mobs)
    s._finish("victory", "clear")
    var b := {"heroes": {"owned": {}, "loans": {}}}
    for h in heroes:
        b.heroes.owned[h] = Heroes.fresh_entry(data, h)
        b.heroes.owned[h].level = int(heroes[h].level)
    var booked := Heroes.book_xp(b, TeamRules.slots(s.team), int(s.result().xp), data)
    for h in s.hx.heroes:
        var e := {"level": int(heroes[h].level), "xp": 0}
        Heroes.add_xp(e, roundi(int(s.hx.got) * float(s.hx.heroes[h].mult)), data)
        check(int(s.hx.heroes[h].now) == int(e.level) and int(e.level) <= int(booked[h].to),
            "%s: level %d on the way, %d booked (from %d)" % [h, s.hx.heroes[h].now, booked[h].to, heroes[h].level])
    # A tavern trial books nothing: its kills give nothing either.
    var t := dsim(data, "pine_01", {"hero_xp": false})
    check(not HeroXp.enabled(t), "a trial: no hero XP from kills")
    var f := DungeonFlow.new({}, {}, CFG, "", false)
    f.new_run("pine_01", {"lead": "bruno", "aids": []})
    check(f.trial and not HeroXp.enabled(f.sim), "the flow's trial run passes hero_xp false")
    f.new_run("pine_01")
    check(not f.trial and HeroXp.enabled(f.sim), "a normal run follows the heroes")

# ---- 4. the cards back through the game ----

func cards_back():
    var f := DungeonFlow.new(with_cards(), {}, CFG, "", false)
    f.new_run("pine_01")
    f.sim.opts["seed"] = 1
    f.sim.reset()
    var panel := false
    var bar := false
    var n := 0
    while f.sim.outcome == "" and n < 60 * 120 and not panel:
        Pilot.steer(f.sim, Pilot.goal_boss(f))
        f.step()
        n += 1
        bar = bar or bool(f.hud().level_on)
        panel = f.overlay == "levelup"
    check(bar and panel and f.levelup_model().cards.size() >= 3, "main_line true: the XP bar and the 三选一 panel on 1-1 (bar %s, panel %s)" % [bar, panel])

# ---- 5. an install over 0.6.0 ----

func save_060():
    var dir := fresh_dir("060")
    var raw := FileAccess.get_file_as_bytes("res://tests/fixtures/c122_profile_060.sav")
    var w := FileAccess.open(dir.path_join("profile.sav"), FileAccess.WRITE)
    w.store_buffer(raw)
    w.close()
    var txt := raw.get_string_from_utf8()
    var want: Dictionary = Profile.normalize(JSON.parse_string(txt.substr(txt.find("\n") + 1)))
    var f := DungeonFlow.new({}, {}, CFG, dir, false)
    check(f.save_notice == "", "0.6.0's save opens without a notice (%s)" % f.save_notice)
    var p: Dictionary = f.profile
    for k in ["heroes", "wallet", "stages", "team", "team_slots", "gear", "kit", "ledger"]:
        check(p.get(k) == want.get(k), "%s as 0.6.0 left it" % k)
    check(p.heroes.owned.size() == 4 and p.stages.size() == 5 and PINE.all(func(id): return Profile.first_done(p, id)),
        "four heroes, the five stages cleared")
    var before := {}
    for h in p.heroes.owned:
        before[h] = Heroes.entry(p, str(h), f.data)
    # A 1-5 replay on this build: 0.6.0's replay XP on top, the points free to spend.
    f.new_run("pine_05")
    check(not Upgrades.enabled(f.sim) and HeroXp.enabled(f.sim), "1-5 on this build: no cards, hero XP from kills")
    var b := p.duplicate(true)
    var expect := Heroes.book_xp(b, TeamRules.slots(f.sim.team), Heroes.stage_xp(f.data, "pine_05", true, false), f.data)
    f.sim.step()
    kill_n(f.sim, f.sim.total_mobs)
    f.sim.tick_count = 1200
    f.sim._finish("victory", "clear")
    f.step()
    var e: Dictionary = f.profile.ledger[-1]
    check(str(e.stage) == "pine_05" and e.heroes_xp == expect, "the replay books 0.6.0's XP (%s vs %s)" % [e.heroes_xp, expect])
    for h in before:
        var now := Heroes.entry(f.profile, str(h), f.data)
        check(now.nodes == before[h].nodes and now.slots == before[h].slots and int(now.stars) == int(before[h].stars), "%s keeps its talents, slots and stars" % h)
        check(int(now.level) > int(before[h].level) or int(now.xp) > int(before[h].xp) or not expect.has(h), "%s: the XP on top" % h)
    var g := DungeonFlow.new({}, {}, CFG, dir, false)
    check(g.profile.kit == f.profile.kit and g.profile.heroes == f.profile.heroes, "the gear and heroes saved after the run")
