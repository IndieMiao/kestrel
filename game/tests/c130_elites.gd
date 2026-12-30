extends SceneTree
# KES-C-130 elite packs and their six affixes (data/elites.json, src/battle/elites.gd,
# docs/plans/C-130.md):
#  1. Which: every chapter stage has its elites (1-1 one in the last room, 1-2 two, 1-3 two with a
#     boss escort among them, 1-4 three with one of two affixes, 1-5 three of two affixes with an
#     escort); the same map seed, the same elites; the map, its packs and every other enemy are as
#     without elites (HP, hits; the four mobs' and the ogre's numbers untouched); over ten seeds each
#     of the six affixes turns up; elites false: none.
#  2. An elite: HP x4, hits x1.3, a name plate "<affix>的 <name>".
#  3. Each affix in the sim: frenzy (interval /1.5, chase x1.3), armored (front hits x0.6, from behind
#     full), guardian (its pack x0.7 while it lives, lines drawn to them), frost (a red circle on itself
#     for 1 s, then chill 2 s on the heroes in it), fire (patches behind it while chasing, burning a
#     hero standing in one every 0.5 s, gone after 3 s or when it dies), summon (two goblins after a
#     spawn warning, at most four of its own, paying no gold).
#  4. Its death: 15 gold and one drop; the settlement books one item on the normal chest's odds one
#     quality up (no white), on a win and on a loss, once per run.
#  5. A real 0.6.0 save (tests/fixtures/c122_profile_060.sav) settles a run with an elite drop:
#     nothing lost, the item in the bag, the profile check passes.
#  6. The game (battle.tscn): 1-1 with a guardian + fire elite, the autopilot to victory: the plate,
#     the fire and the lines drawn, the result names the elite's item, the bag holds it.
#   godot --headless --path game --script res://tests/c130_elites.gd
const DungeonSim = preload("res://src/battle/dungeon_sim.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Elites = preload("res://src/battle/elites.gd")
const Gear = preload("res://src/meta/gear.gd")
const Profile = preload("res://src/meta/profile.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const HeroPath = preload("res://tests/lib/hero_path.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
const PINE := ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]
const CFG := "user://c130_elites.cfg"
const SAVE := "user://c130_save"
var failures := 0
var checks := 0
var data: Dictionary

func check(ok: bool, what: String):
    checks += 1
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Unlocks.all_open = true
    run.call_deferred()

func run():
    data = Content.load_all()
    which()
    numbers()
    frenzy()
    armored()
    guardian()
    frost()
    fire()
    summon()
    death_and_drop()
    save_060()
    await the_game()
    print("C130_ELITES failures=%d checks=%d" % [failures, checks])
    quit(1 if failures else 0)

func make(stage: String, seed: int, extra := {}) -> DungeonSim:
    var o := {"dungeon_seed": seed, "team": Play.stage_team(stage, data), "heroes": HeroPath.stage_heroes(stage, data), "seed": seed}
    o.merge(extra, true)
    var s := DungeonSim.new(data, stage, o)
    s.step()        # tick 1 spawns the packs (and promotes the elites)
    return s

func elites_of(s) -> Array:
    return s.mobs.filter(func(m): return m.has("elite"))

func elite_of(s) -> Dictionary:
    var e := elites_of(s)
    return e[0] if not e.is_empty() else {}

# ---- 1. which ----

func which():
    var seen := {}
    for id in PINE:
        var plan: Dictionary = data.elites.stages[id]
        for seed in range(1, 11):
            var s := make(id, seed)
            var el := elites_of(s)
            for m in el:
                for a in m.elite.affixes:
                    seen[a] = true
            if seed > 3:
                continue
            check(el.size() == plan.affixes.size(), "%s seed %d: %d elites (%d)" % [id, seed, plan.affixes.size(), el.size()])
            var counts: Array = el.map(func(m): return m.elite.affixes.size())
            var want: Array = plan.affixes.map(func(x): return int(x))
            counts.sort()
            want.sort()
            check(counts == want, "%s seed %d: affixes per elite %s (%s)" % [id, seed, want, counts])
            check(el.all(func(m): return m.elite.affixes.size() == dict_keys(m.elite.affixes).size()), "%s: no affix twice on one elite" % id)
            check(el.all(func(m): return m.id != s.boss_id and data.elites.units.has(str(m.unit))), "%s: elites are rank and file, never the boss" % id)
            var esc: Array = el.filter(func(m): return int(m.pack) == s.map.packs.size())
            check(esc.size() == (1 if int(plan.get("escort", 0)) > 0 else 0), "%s seed %d: %d escort elite" % [id, seed, esc.size()])
            var rooms := {}
            for m in el:
                if int(m.pack) < s.map.packs.size():
                    rooms[int(s.map.packs[int(m.pack)].room)] = true
            check(rooms.size() == el.size() - esc.size(), "%s seed %d: the pack elites in different rooms" % [id, seed])
            # The same map seed: the same elites.
            var again := make(id, seed)
            check(elites_of(again).map(func(m): return [m.id, m.elite.affixes]) == el.map(func(m): return [m.id, m.elite.affixes]), "%s seed %d: the same elites again" % [id, seed])
            # The map and the other enemies are as without elites.
            var off := make(id, seed, {"elites": false})
            check(elites_of(off).is_empty(), "%s: elites false, none" % id)
            check(off.mobs.size() == s.mobs.size() and off.total_mobs == s.total_mobs, "%s seed %d: as many enemies" % [id, seed])
            var same := true
            for i in range(s.mobs.size()):
                var a: Dictionary = s.mobs[i]
                var b: Dictionary = off.mobs[i]
                if a.unit != b.unit or a.p != b.p or a.home != b.home:
                    same = false
                if not a.has("elite") and (a.hp != b.hp or a.max_hp != b.max_hp or a.hit_mult != b.hit_mult or a.basic_mult != b.basic_mult or a.basic_cd != b.basic_cd):
                    same = false
            check(same, "%s seed %d: the map, the packs and every other enemy unchanged" % [id, seed])
    # 1-1: its one elite stands in the room farthest (walk) from the start.
    for seed in range(1, 6):
        var s := make("pine_01", seed)
        var m := elite_of(s)
        var far := -1
        var best := -1
        for pi in range(s.map.packs.size()):
            var t := DungeonGen.tile_of(s.map, s.map.packs[pi].center)
            var d := int(s.map.walk[t.y * int(s.map.cols) + t.x])
            if d > best:
                best = d
                far = int(s.map.packs[pi].room)
        check(not m.is_empty() and int(s.map.packs[int(m.pack)].room) == far, "1-1 seed %d: the elite in the last room" % seed)
    check(seen.size() == 6, "over ten seeds all six affixes turn up (%s)" % [seen.keys()])

func dict_keys(a: Array) -> Array:
    var d := {}
    for x in a:
        d[x] = true
    return d.keys()

# ---- 2. the elite's numbers; the mobs' and the ogre's own ----

func numbers():
    var s := make("pine_02", 1)
    var off := make("pine_02", 1, {"elites": false})
    for m in elites_of(s):
        var b = off.find_mob(int(m.id))
        check(is_equal_approx(float(m.max_hp), float(b.max_hp) * 4.0) and is_equal_approx(float(m.hp), float(m.max_hp)), "%s: HP x4 (%.0f vs %.0f)" % [m.unit, m.max_hp, b.max_hp])
        check(is_equal_approx(float(m.hit_mult), float(b.hit_mult) * 1.3) and is_equal_approx(float(m.basic_mult), float(b.basic_mult) * 1.3), "%s: hits x1.3" % m.unit)
        check(str(m.elite.name).ends_with("的 " + str(data.elites.names[str(m.unit)])), "plate %s" % m.elite.name)
    check(Elites.plate(data, "guard", ["frenzy"]) == "狂暴的 盾兵" and Elites.plate(data, "goblin", ["frost", "guardian"]) == "冰环·护主的 哥布林", "plates: 狂暴的 盾兵, 冰环·护主的 哥布林")
    var u: Dictionary = data.battle.units
    check(int(u.goblin.hp) == 36 and int(u.guard.hp) == 90 and int(u.archer.hp) == 42 and int(u.runner.hp) == 25 and int(u.ogre.hp) == 620, "the four mobs and the ogre keep their HP")
    var b3 := make("pine_03", 1)
    var boss = b3.find_mob(b3.boss_id)
    check(boss != null and float(boss.max_hp) == 3000.0 and not boss.has("elite"), "the 1-3 ogre: 3000 HP, no elite")

# ---- 3. the affixes ----

func forced(ids: Array, unit := "") -> DungeonSim:
    # 1-1 seed 1 with its one elite given ids; unit: a seed whose elite is that unit.
    for seed in range(1, 40):
        var s := make("pine_01", seed, {"elite_affixes": [ids]})
        var m := elite_of(s)
        if unit == "" or str(m.unit) == unit:
            return s
    return make("pine_01", 1, {"elite_affixes": [ids]})

func near_heroes(s, p: Vector2, d := 90.0):
    s.center = p + Vector2(0, d)
    s.goal = s.center
    for h in s.heroes:
        h.p = s.center

func frenzy():
    var s := forced(["frenzy"])
    var p := forced([])
    var m := elite_of(s)
    var b := elite_of(p)
    check(is_equal_approx(s.chase_speed(m), p.chase_speed(b) * 1.3), "frenzy: chase speed x1.3 (%.0f vs %.0f)" % [s.chase_speed(m), p.chase_speed(b)])
    check(absf(float(m.basic_cd) / float(b.basic_cd) - 1.0 / 1.5) < 0.01, "frenzy: normal attack interval / 1.5")
    m.ab = b.ab
    check(absf(float(s._unit_cd(m)) / float(p._unit_cd(b)) - 1.0 / 1.5) < 0.03, "frenzy: attack cycle / 1.5 (%d vs %d ticks)" % [s._unit_cd(m), p._unit_cd(b)])
    var n := int(s.elite_log.affixes.frenzy.triggers)
    var h: Dictionary = s.heroes[0]
    s._start_tell(m, s.slots_of(s.unit(m))[0], h)
    check(int(s.elite_log.affixes.frenzy.triggers) == n + 1, "frenzy: its attacks counted")

func armored():
    var s := forced(["armored"])
    var m := elite_of(s)
    m.facing = Vector2.DOWN
    check(is_equal_approx(Elites.taken(s, m, m.p + Vector2(0, 80)), 0.6), "armored: a hit from the front x0.6")
    check(is_equal_approx(Elites.taken(s, m, m.p + Vector2(0, -80)), 1.0), "armored: from behind, full")
    check(is_equal_approx(Elites.taken(s, m, m.p + Vector2(80, 30)), 1.0), "armored: from the side outside the 120° front, full")
    check(int(s.elite_log.affixes.armored.triggers) == 1, "armored: the softened hits counted")
    if not m.shield:
        check(is_equal_approx(float(s._defense(m, m.p + Vector2(0, 80), false, false)[0]), 0.6), "armored: through the hit's defence")
    # It turns to the hero it fights.
    m.ai = "chase"
    var h: Dictionary = s.heroes[0]
    h.p = m.p + Vector2(100, 0)
    Elites.think(s, m, h)
    check(not m.shield and m.facing.distance_to(Vector2.RIGHT) < 0.01 or m.shield, "armored: faces its foe")

func guardian():
    var s := forced(["guardian"])
    var m := elite_of(s)
    var wards: Array = s.mobs.filter(func(x): return int(x.get("guard_by", -1)) == m.id)
    check(not wards.is_empty() and wards.all(func(x): return int(x.pack) == int(m.pack)), "guardian: its pack are its wards (%d)" % wards.size())
    if wards.is_empty():
        return
    var w: Dictionary = wards[0]
    check(is_equal_approx(Elites.taken(s, w, w.p + Vector2(0, -300)), 0.7), "guardian: a ward takes x0.7 while it lives")
    check(Elites.guard_lines(s).size() == wards.size(), "guardian: a line to each ward")
    check(is_equal_approx(Elites.taken(s, m, m.p), 1.0), "guardian: itself unchanged")
    m.hp = 0.0
    s._cleanup()
    check(is_equal_approx(Elites.taken(s, w, w.p + Vector2(0, -300)), 1.0) and Elites.guard_lines(s).is_empty(), "guardian: dead, its wards take full and the lines go")

func frost():
    var s := forced(["frost"])
    var m := elite_of(s)
    m.ai = "chase"
    near_heroes(s, m.p)
    var h: Dictionary = s.heroes[0]
    check(not Elites.think(s, m, h) and m.tell == null, "frost: not at once (first after 1 s)")
    m.elite.next_frost = s.tick_count
    check(Elites.think(s, m, h) and m.tell != null, "frost: the circle goes up")
    var t: Dictionary = m.tell
    check(t.center == m.p and is_equal_approx(float(t.radius), 150.0) and int(t.end_tick) - int(t.start_tick) == 60, "frost: on itself, radius 150, warned 1 s")
    check(s.warnings().any(func(w): return w.get("elite", "") == "frost" and w.shape == "circle"), "frost: drawn as a warning (red)")
    check(int(m.elite.next_frost) == s.tick_count + 480, "frost: the next one 8 s later")
    var hp0 := int(h.hp)
    s.tick_count = int(t.end_tick)
    s._enemy_attacks()
    check(int(h.hp) < hp0 and Elites.chilled(h), "frost: the hero in it hurt and chilled (%d -> %d)" % [hp0, h.hp])
    check(is_equal_approx(Elites.hero_move(h), 0.8), "frost: chill slows it 20 %% (%.2f)" % Elites.hero_move(h))
    check(int(s.elite_log.affixes.frost.triggers) == 1 and int(s.elite_log.affixes.frost.hits) >= 1, "frost: counted")
    for k in range(121):
        s.tick_count += 1
        Elites.tick(s)
    check(not Elites.chilled(h) and is_equal_approx(Elites.hero_move(h), 1.0), "frost: the chill wears off after 2 s")
    # Out of reach: no circle.
    var s2 := forced(["frost"])
    var m2 := elite_of(s2)
    m2.ai = "chase"
    near_heroes(s2, m2.p, 600.0)
    m2.elite.next_frost = s2.tick_count
    check(not Elites.think(s2, m2, s2.heroes[0]) and m2.tell == null, "frost: no circle while the heroes are far")

func fire():
    var s := forced(["fire"])
    var m := elite_of(s)
    m.ai = "chase"
    near_heroes(s, m.p, 400.0)
    var p0: Vector2 = m.p
    s.tick_count = 300
    Elites.tick(s)
    check(s.elite_fire.is_empty(), "fire: nothing while it stands")
    m.p = p0 + Vector2(30, 0)
    Elites.tick(s)
    check(s.elite_fire.size() == 1 and s.elite_fire[0].p == m.p and int(s.elite_fire[0].end_tick) == 300 + 180, "fire: a patch every 28 units it walks, 3 s")
    m.p = p0 + Vector2(60, 0)
    s.tick_count = 310
    Elites.tick(s)
    check(s.elite_fire.size() == 2, "fire: a trail")
    var h: Dictionary = s.heroes[0]
    h.p = s.elite_fire[0].p
    var hp0 := int(h.hp)
    s.drain_events()
    s.tick_count = 330
    Elites.tick(s)
    var burned := s.drain_events().filter(func(e): return e.type == "team_damage" and e.skill == "elite_fire")
    check(int(h.hp) < hp0 and burned.size() == 1, "fire: a hero standing in it burns (%d -> %d)" % [hp0, h.hp])
    hp0 = int(h.hp)
    s.tick_count = 331
    Elites.tick(s)
    check(int(h.hp) == hp0, "fire: every 0.5 s, not every tick")
    s.tick_count = 300 + 181
    Elites.tick(s)
    check(s.elite_fire.size() == 1, "fire: the first patch out after 3 s")
    m.ai = "idle"
    m.p = p0 + Vector2(200, 0)
    Elites.tick(s)
    check(s.elite_fire.size() == 1, "fire: no trail while it does not chase")
    m.hp = 0.0
    s._cleanup()
    check(s.elite_fire.is_empty(), "fire: its patches go out when it dies")

func summon():
    var s := forced(["summon"])
    var m := elite_of(s)
    m.ai = "chase"
    near_heroes(s, m.p, 120.0)
    var h: Dictionary = s.heroes[0]
    Elites.think(s, m, h)
    check(s.pending.is_empty(), "summon: not at once (first after 1.5 s)")
    m.elite.next_summon = s.tick_count
    Elites.think(s, m, h)
    var mine := s.pending.filter(func(p): return int(p.enemy.get("summoned_by", -1)) == m.id)
    check(mine.size() == 2 and mine.all(func(p): return p.enemy.unit == "goblin" and p.enemy.ai == "chase" and bool(p.enemy.get("summoned", false))), "summon: two goblins climb out, marked summoned")
    check(s.warnings().filter(func(w): return w.shape == "spawn").size() == 2, "summon: a spawn warning first")
    check(int(m.elite.next_summon) == s.tick_count + 600, "summon: the next 10 s later")
    m.elite.next_summon = s.tick_count
    Elites.think(s, m, h)
    m.elite.next_summon = s.tick_count
    Elites.think(s, m, h)
    var all := s.pending.filter(func(p): return int(p.enemy.get("summoned_by", -1)) == m.id)
    check(all.size() == 4, "summon: at most four of its own (%d)" % all.size())
    check(int(s.elite_log.affixes.summon.hits) == 4 and int(s.elite_log.affixes.summon.triggers) == 2, "summon: counted")
    for k in range(40):
        s.tick_count += 1
        s._spawn()
    var out := s.mobs.filter(func(x): return int(x.get("summoned_by", -1)) == m.id)
    check(out.size() == 4 and s.pending.is_empty(), "summon: they come out after the warning")
    var g: Dictionary = out[0]
    g.hp = 0.0
    s._cleanup()
    check(int(s.ledger.get("kill:%d" % g.id, -1)) == 0, "summon: a summoned goblin pays no gold")

# ---- 4. death and the drop ----

func death_and_drop():
    var s := forced(["frenzy"])
    var m := elite_of(s)
    s.drain_events()
    m.hp = 0.0
    s._cleanup()
    var ev := s.drain_events()
    check(int(s.ledger.get("elite:%d" % m.id, 0)) == 15 and int(s.ledger.get("kill:%d" % m.id, 0)) == 2, "its death: 15 gold beside the kill pay")
    check(s.elite_drops.size() == 1 and s.elite_drops[0].odds == "normal" and int(s.elite_drops[0].up) == 1, "its death: one drop")
    check(ev.any(func(e): return e.type == "elite_kill" and int(e.gold) == 15), "an elite_kill event")
    var r: Dictionary = s.result()
    check(int(r.elite_gold) == 15 and r.elite_drops.size() == 1 and r.elites.kills.size() == 1, "the result carries them")
    # The odds: the normal chest's, one quality up.
    var odds: Array = data.gear.chests.normal.odds
    var up := Gear.odds_up(odds, 1)
    check(is_equal_approx(up[0], 0.0) and is_equal_approx(up[1], odds[0]) and is_equal_approx(up[2], odds[1]) and is_equal_approx(up[3], odds[2])
        and is_equal_approx(up[4], odds[3] + odds[4]), "odds one up: %s -> %s" % [odds, up])
    var cfg := SaveStore.load_config()
    var b := Profile.fresh(data, cfg, "p130")
    var drops: Array = []
    for i in range(400):
        drops.append({"key": "elite:%d" % i, "kind": "elite", "odds": "normal", "up": 1})
    var n: Dictionary = b.duplicate(true)
    var got := Gear.book_drops(n, "run-x", "pine_02", drops, ["bruno"], data)
    var qs := {}
    for g in got:
        qs[int(g.q)] = int(qs.get(int(g.q), 0)) + 1
    check(got.size() == 400 and not qs.has(Gear.WHITE), "400 drops, none white (%s)" % [qs])
    check(int(qs.get(Gear.BLUE, 0)) > 170 and int(qs.get(Gear.YELLOW, 0)) > 130, "mostly blue and yellow (%s)" % [qs])
    check(got.all(func(g): return int(g.level) >= 2 and int(g.level) <= 4), "at the stage's drop levels (1-2 cap 4)")
    var n2: Dictionary = b.duplicate(true)
    var again := Gear.book_drops(n2, "run-x", "pine_02", drops.slice(0, 3), ["bruno"], data)
    check(again.map(func(g): return [g.name, g.q, g.level]) == got.slice(0, 3).map(func(g): return [g.name, g.q, g.level]), "the same run and key, the same item")
    # The settlement: on a win (beside the chest) and on a loss, once.
    var run := {"stage": "pine_01", "outcome": "defeat", "gold": 31, "xp": 0, "stars": {}, "team": {"lead": "bruno", "aids": []},
        "elite_drops": [{"key": "elite:7", "kind": "elite", "odds": "normal", "up": 1}], "met": ["goblin"]}
    var st := Profile.settle(b, "run-lose", run, "", cfg, data)
    var e: Dictionary = st.receipt
    check(e.get("finds", []).size() == 1 and e.drops.is_empty() and str(e.get("chest", "")) == "", "a loss: the elite's item, no chest")
    var uid := str(e.finds[0].uid)
    check(Gear.place(st.body, uid) == "bag" and int(st.body.wallet.coins) == 31, "the item in the bag, the coins booked")
    var dup := Profile.settle(st.body, "run-lose", run, "", cfg, data)
    check(dup.duplicate and dup.body.kit.bag.size() == st.body.kit.bag.size(), "booked once per run")
    run.outcome = "victory"
    var sw := Profile.settle(st.body, "run-win", run, "", cfg, data)
    check(sw.receipt.finds.size() == 1 and sw.receipt.drops.size() == 1 and str(sw.receipt.chest) == "normal", "a win: the chest and the elite's item")
    check(Profile.check(sw.body) == "", "the profile check passes")

# ---- 5. a 0.6.0 save ----

func save_060():
    var raw := FileAccess.get_file_as_bytes("res://tests/fixtures/c122_profile_060.sav")
    check(raw.size() > 1000, "the 0.6.0 fixture is there")
    var txt := raw.get_string_from_utf8()
    var old: Dictionary = Profile.normalize(JSON.parse_string(txt.substr(txt.find("\n") + 1)))
    var m := Profile.migrate(old, data, str(old.profile_id))
    check(str(m.code) == "", "0.6.0's save is this build's schema (%s)" % m.code)
    var s := forced(["guardian"])
    var el := elite_of(s)
    el.hp = 0.0
    s._cleanup()
    s._finish("victory", "clear")
    var st := Profile.settle(m.body, "run-060", s.result(), "", SaveStore.load_config(), data)
    var n: Dictionary = st.body
    for k in ["team", "team_slots", "tavern", "gear"]:
        check(n.get(k) == old.get(k), "0.6.0 %s kept" % k)
    # The heroes: the same ones at the same stars, levels never down (the run's XP is booked).
    var hs: Dictionary = n.heroes.owned
    var kept: bool = hs.keys() == old.heroes.owned.keys()
    for id in old.heroes.owned:
        var a: Dictionary = old.heroes.owned[id]
        if kept and (int(hs[id].stars) != int(a.stars) or int(hs[id].get("level", 1)) < int(a.get("level", 1)) or hs[id].get("nodes") != a.get("nodes")):
            kept = false
    check(kept, "0.6.0 heroes kept")
    for sid in old.stages:
        check(n.stages.has(sid) and (n.stages[sid].first or not old.stages[sid].first), "0.6.0 stage %s kept" % sid)
    check(int(n.wallet.coins) == int(old.wallet.coins) + int(s.result().gold) and int(n.wallet.blue) >= int(old.wallet.blue), "coins added, tickets kept")
    var before: Array = old.kit.bag + old.kit.stash
    check(before.all(func(u): return n.kit.items.has(u)), "every 0.6.0 item still there")
    check(st.receipt.finds.size() == 1 and n.kit.items.has(str(st.receipt.finds[0].uid)) or str(st.receipt.finds[0].to) == "sold", "the elite's item booked")
    check(Profile.check(n) == "", "the profile check passes")

# ---- 6. the game ----

func view() -> Node:
    var v = load("res://scenes/battle.tscn").instantiate()
    v.manual = true
    v.save_dir = SAVE
    v.settings_path = CFG
    v.home_at_start = false
    root.add_child(v)
    await process_frame
    return v

func the_game():
    var v = await view()
    var f = v.flow
    f.next_seed = 1
    f.new_run("pine_01")
    f.sim.opts["seed"] = 1
    f.sim.opts["elite_affixes"] = [["guardian", "fire"]]
    f.sim.reset()
    var n := 0
    while f.sim.outcome == "" and n < 60 * 240:
        Pilot.steer(f.sim, Pilot.goal_boss(f))
        v.tick(1.0 / 60.0)
        Pilot.pick(f)
        n += 1
        if n % 30 == 0:
            v.queue_redraw()
            await process_frame
    v.tick(1.0 / 60.0)
    v.queue_redraw()
    await process_frame
    var s = f.sim
    check(s.outcome == "victory" and s.elite_log.kills.size() == 1, "1-1 cleared with its elite (%s)" % s.outcome)
    check(v.elite_plates > 0 and v.elite_last_plate.ends_with("的 " + str(data.elites.names[str(s.elite_log.elites[0].unit)]))
        and v.elite_last_plate.begins_with("护主·火径"), "the name plate drawn (%s)" % v.elite_last_plate)
    check(v.elite_fire_drawn > 0 and v.elite_lines_drawn > 0, "the fire and the guardian lines drawn (%d, %d)" % [v.elite_fire_drawn, v.elite_lines_drawn])
    check(f.overlay == "result", "the result (%s)" % f.overlay)
    var r: Dictionary = f.result_model()
    # KES-C-132: the receipt's finds also hold what was picked up from the ground (and 本局拾取 lists them
    # all); the elite's is the one of kind "elite". The coins picked up and 财富's extra kill coins come on top.
    var ef: Array = r.finds.filter(func(x): return str(x.get("kind", "")) == "elite")
    check(ef.size() == 1 and str(r.finds_line).begins_with("精英掉落："), "the result names the elite's item (%s)" % r.finds_line)
    var picked := int(s.picked.get("gold", 0)) + int(s.picked.get("bonus", 0)) if s.get("props_on") else 0
    check(int(r.gold) == s.kills * 2 + 90 + 15 + picked and int(r.elite_gold) == 15 and int(r.win_gold) == 90, "1-1 pays its kills, the win, the elite's 15 and what was picked up (%d)" % r.gold)
    check(not ef.is_empty() and (f.profile.kit.items.has(str(ef[0].uid)) or str(ef[0].to) == "sold"), "the item is in the profile")
    check(r.get("haul", {}).get("items", []).size() == r.finds.size(), "本局拾取 lists every find, the elite's included")
    v.queue_free()
    await process_frame
