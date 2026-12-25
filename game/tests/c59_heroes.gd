extends SceneTree
# KES-C-59 one HP bar per hero, headless:
#   1. data: battle.json hero_hp (Bruno 160, Astra 115, Penny 100, Nick 95) and revive; the
#      fielded heroes' own bars, Bruno alone 160.
#   2. hits: one red area over two heroes hurts both, once each; the hero outside is not
#      hurt; each hero's shield soaks only its own hits.
#   3. down: a hero at 0 HP lies where it fell, neither moves nor attacks, enemies stop aiming
#      at it and red areas stop hurting it; a downed lead stops the lead skill (and what the
#      assists hear of it), a downed aid stops its assist; the others fight on; only every
#      hero down is a defeat, the result says 全队倒下.
#   4. revive: the rally point next to a downed hero for revive.sec raises it with ratio of
#      its max HP, once per hero per run; leaving starts the count over; off in the config,
#      never.
#   5. stars: the "hp" star is 无人倒下 (a revived hero has been down).
#   6. upgrades and talents on each hero (vigor, regen, pulse, leech, the guard shield).
#   7. view: head bars, the revive ring, the bottom row and the hero sprites (down, up again)
#      draw without script errors; the HUD and avatar models carry each hero's HP.
#   8. five stages with the scripted fingers on a fresh profile (KES-C-47 teams: 1-1 and 1-2
#      Bruno alone): standing still never wins (KES-C-66: no time-out), walking clears; downs and revives are printed as
#      C59_RUN lines for docs/plans/C-59.md. Scripted fingers do not stand for a real hand.
#   godot --headless --path game --script res://tests/c59_heroes.gd
const BattleSim = preload("res://src/battle/battle_sim.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Upgrades = preload("res://src/battle/upgrades.gd")
const WaveContent = preload("res://tests/lib/wave_content.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const Slots = preload("res://tests/lib/slots.gd")
const NoSkills = preload("res://tests/lib/no_skills.gd")
const STAGES := ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]
const NEVER := 1000000
var failures := 0
var data: Dictionary

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    run.call_deferred()

func run():
    data = Content.load_all()
    test_data()
    test_hits()
    test_down()
    test_lead_and_aid_down()
    test_wipe()
    test_revive()
    test_stars()
    test_upgrades()
    await test_view()
    test_runs()
    print("C59_HEROES failures=", failures)
    quit(1 if failures else 0)

# ---- helpers ----

func hero(s, id: String) -> Dictionary:
    for h in s.heroes:
        if h.stats.id == id:
            return h
    return {}

func of(events: Array, type: String) -> Array:
    return events.filter(func(e): return e.type == type)

func steps(s, n: int) -> Array:
    var out: Array = []
    for i in range(n):
        s.step()
        out.append_array(s.drain_events())
    return out

# 1-1 field with nothing on it (no spawns, no level-ups): heroes, rally point and the rules only.
func empty_field(opts := {}) -> Object:
    var s = BattleSim.new({}, "pine_01", opts)
    NoSkills.legacy(s)     # KES-C-101: no heals or armor in the bar arithmetic below
    s.field.initial = 0
    s.field.cap = 0
    s.barrels = []
    s.up.on = false
    return s

# An enemy far up the field (it never reaches the squad): a source for hand-made attacks.
func far_enemy(s, uid := "goblin") -> Dictionary:
    var m: Dictionary = s._make_enemy(uid, Vector2(360, 260), -1)
    m.hp = 999999.0
    m.max_hp = m.hp
    m.cd = NEVER
    s.mobs.append(m)
    return m

func lay_down(s, h: Dictionary):
    s._strike(far_enemy(s), {"attack_id": "down:%s:%d" % [h.stats.id, s.tick_count], "damage": 99999}, [h])

# ---- 1. data ----

func test_data():
    var hh: Dictionary = data.battle.hero_hp
    check([int(hh.bruno), int(hh.astra), int(hh.penny), int(hh.nick)] == [160, 115, 100, 95], "hero_hp 160 / 115 / 100 / 95")
    var rv: Dictionary = data.battle.revive
    check(bool(rv.on) and float(rv.sec) == 2.0 and float(rv.ratio) == 0.3 and int(rv.per_hero) == 1, "revive on: 2 s, 30%, once a hero")
    var s = BattleSim.new(data, "pine_01", {"team": {"lead": "bruno", "aids": [null, null]}})
    check(s.heroes.size() == 1 and s.heroes[0].max_hp == 160 and s.heroes[0].hp == 160 and s.max_hp == 160, "Bruno alone: 160")
    s = BattleSim.new(data, "pine_05", {"team": {"lead": "astra", "aids": ["penny", "nick"]}})
    # KES-C-101: UR and SSR heroes +5% HP (Astra 120.75 -> 121, Penny 105, Nick 99.75 -> 100).
    check(s.heroes.map(func(h): return [h.stats.id, h.hp, h.shield, h.down]) == [["astra", 121, 0, false], ["penny", 105, 0, false],
        ["nick", 100, 0, false]] and s.team_hp == 326, "each fielded hero full on its own bar")

# ---- 2. hits ----

func test_hits():
    var s = empty_field()
    steps(s, 30)
    var m := far_enemy(s)
    var b := hero(s, "bruno")
    var p := hero(s, "penny")
    var n := hero(s, "nick")
    # A circle between Bruno and Penny, wide enough for both and not for Nick.
    var c: Vector2 = (b.p + p.p) * 0.5
    var r: float = b.p.distance_to(p.p) * 0.5 + 10
    check(n.p.distance_to(c) > r, "Nick stands outside the circle")
    m.tell = {"attack_id": "two", "shape": "circle", "center": c, "radius": r, "start_tick": s.tick_count,
        "end_tick": s.tick_count + 1, "damage": 20}
    s.release()
    var ev := steps(s, 1)
    var td := of(ev, "team_damage")
    check(td.map(func(e): return e.hero) == ["bruno", "penny"] and td.all(func(e): return e.damage == 20 and e.attack_id == "two"),
        "one circle over two heroes: both take 20, once each")
    check(b.hp == 140 and p.hp == 85 and n.hp == 100 and s.team_hp == 325, "own bars 140 / 85 / 100")
    # The same attack never lands twice on a hero.
    s._strike(m, {"attack_id": "two", "damage": 20}, [b, p])
    check(b.hp == 140 and p.hp == 85, "attack_id once per hero")
    # Each hero's shield soaks its own hits only.
    s.add_shield(p, 15)
    s._strike(m, {"attack_id": "s1", "damage": 10}, [b, p])
    check(p.shield == 5 and p.hp == 85 and b.hp == 130 and b.shield == 0, "Penny's 15 shield soaks her 10; Bruno takes his 10")
    s.shield_all(6, s.ticks(1.0))
    check(b.shield == 6 and p.shield == 11 and n.shield == 6, "a team shield is one on each hero")
    steps(s, 61)
    check(b.shield == 0 and p.shield == 5 and n.shield == 0, "the timed part runs out on each")

# ---- 3. down ----

func test_down():
    var s = empty_field()
    steps(s, 30)
    var p := hero(s, "penny")
    var where: Vector2 = p.p
    p.hp = 5
    var m := far_enemy(s)
    s._strike(m, {"attack_id": "k", "damage": 9}, [p])
    var ev: Array = s.drain_events()
    var down := of(ev, "hero_down")
    check(p.down and p.hp == 0 and down.size() == 1 and down[0].hero == "penny" and down[0].revivable, "Penny at 0 HP is down (can be revived)")
    check(s.living().size() == 2 and s.outcome == "", "the other two fight on")
    # She lies where she fell while the rally point walks away.
    s.set_goal(s.center + Vector2(0, -300))
    ev = steps(s, 120)
    check(p.p == where and hero(s, "bruno").p.distance_to(where) > 150, "a downed hero stays where she fell")
    # Enemies aim at the living; red areas hurt the living only.
    check(s._nearest_hero(where).stats.id != "penny", "enemies no longer aim at her")
    m.tell = {"attack_id": "late", "shape": "circle", "center": where, "radius": 60.0, "start_tick": s.tick_count,
        "end_tick": s.tick_count + 1, "damage": 30}
    ev = steps(s, 1)
    check(of(ev, "team_damage").is_empty() and of(ev, "enemy_miss").size() == 1, "a circle over her alone is a miss")
    # She neither targets nor attacks: an enemy right next to her stays untouched by her.
    var g: Dictionary = s._make_enemy("goblin", where + Vector2(0, -40), -1)
    g.cd = NEVER
    s.mobs.append(g)
    ev = steps(s, 120)
    check(ev.filter(func(e): return e.get("hero", "") == "penny" and e.type in ["target", "attack_start", "skill"]).is_empty(),
        "a downed hero neither targets nor attacks")

func test_lead_and_aid_down():
    # KES-C-101: each hero casts its own skills (no lead skill, no assists listening to it); a
    # downed hero casts nothing, the others fight on.
    for case in ["all up", "aid down", "lead down"]:
        var s = BattleSim.new(WaveContent.load_all(), "pine_01", {"team": {"lead": "bruno", "aids": ["penny", "nick"]}})
        for w in s.waves:
            w.spawned = true
            w.cleared = true
        s.waves.append({"index": s.waves.size(), "at_tick": 0, "units": {}, "pattern": "lanes", "spawned": true,
            "alive": 0, "cleared": false, "has_guard": false})
        s.barrels = []
        s.choice = "test"
        for k in range(4):
            var m: Dictionary = s._make_enemy("goblin", s.center + Vector2(-60 + 40 * k, -110), s.waves.size() - 1)
            m.hp = 999999.0
            m.cd = NEVER
            s.mobs.append(m)
            s.waves[-1].alive += 1
        if case == "aid down":
            lay_down(s, hero(s, "penny"))
        elif case == "lead down":
            lay_down(s, hero(s, "bruno"))
        s.drain_events()
        var ev := steps(s, 600)
        var by := func(t: String, id: String): return ev.filter(func(e): return e.type == t and e.get("hero", "") == id).size()
        var skills: int = by.call("skill", "bruno")
        var penny: int = by.call("skill", "penny") + by.call("attack_start", "penny")
        var nick: int = by.call("skill", "nick") + by.call("attack_start", "nick")
        print("C59_DOWN %s bruno_skills=%d penny=%d nick=%d" % [case, skills, penny, nick])
        match case:
            "all up":
                check(skills > 0 and penny > 0 and nick > 0, "all up: 旋风斩, Penny and Nick attack")
            "aid down":
                check(skills > 0 and penny == 0 and nick > 0, "Penny down: she does nothing, the rest fight on")
            "lead down":
                check(skills == 0 and penny > 0 and nick > 0, "Bruno down: no 旋风斩; Penny and Nick fight on")

func test_wipe():
    var s = empty_field()
    steps(s, 10)
    s.revive = {}
    lay_down(s, hero(s, "bruno"))
    lay_down(s, hero(s, "penny"))
    steps(s, 1)
    check(s.outcome == "", "two of three down: still fighting")
    lay_down(s, hero(s, "nick"))
    var ev := steps(s, 1)
    check(s.outcome == "defeat" and s.end_reason == "hp" and of(ev, "battle_end").size() == 1, "the last hero down: defeat")
    # Same tick as the goal: a victory still (unchanged rule).
    var w = empty_field()
    steps(w, 10)
    w.revive = {}
    w.kills = int(w.goal_cfg.kills) - 1
    var g: Dictionary = w._make_enemy("goblin", Vector2(360, 300), -1)
    g.hp = 0.0
    w.mobs.append(g)
    for h in w.heroes:
        lay_down(w, h)
    steps(w, 1)
    check(w.outcome == "victory", "last kill and the last hero down on one tick: victory")
    # The flow's result names the wipe.
    var f = BattleFlow.new({}, {}, "user://c59_settings.cfg", "")
    Slots.open_all(f)
    f.sim.revive = {}
    for h in f.sim.heroes:
        lay_down(f.sim, h)
    for i in range(400):
        if f.overlay == "result":
            break
        f.step()
        if f.overlay == "falling":
            f.falling_left = 0.0
    var r: Dictionary = f.result_model()
    check(f.overlay == "result" and r.reason == "hp" and r.headline == "全队倒下" and r.reason_text == "全队倒下",
        "result: 全队倒下 (%s / %s)" % [r.get("headline"), r.get("reason_text")])

# ---- 4. revive ----

func hold(s, p: Vector2, n: int) -> Array:
    var ev: Array = []
    for i in range(n):
        s.set_goal(p)
        s.step()
        ev.append_array(s.drain_events())
    return ev

func test_revive():
    var s = empty_field()
    steps(s, 30)
    var p := hero(s, "penny")
    lay_down(s, p)
    s.drain_events()
    var spot: Vector2 = p.p
    # Walk away first so the rally point has to come back.
    hold(s, s.center + Vector2(0, -260), 60)
    check(p.revive_hold == 0 and s.can_revive(p), "away from her: no count")
    # Reach her, stay 1 s, leave: the count starts over.
    var ev := hold(s, spot, 300)
    var start := of(ev, "revive_start")
    check(not start.is_empty(), "the rally point reached her and the count started")
    s.drain_events()
    var first := of(ev, "hero_revive")
    check(first.size() == 1, "she came up after standing there")
    var taken: int = int(first[0].tick) - int(start[0].tick) + 1
    check(taken == s.revive_ticks(), "it takes revive.sec in a row (%d ticks)" % taken)
    check(not p.down and p.hp == 32 and p.revives == 1 and not s.can_revive(p) and first[0].cause == "rally", "up with 30% of 105 (32), once used")
    # Leaving before the end starts over (on a fresh downed Nick).
    var n := hero(s, "nick")
    lay_down(s, n)
    s.drain_events()
    hold(s, n.p, 1)
    hold(s, n.p, 60)
    check(n.revive_hold > 0 and n.down, "count running on Nick")
    ev = hold(s, n.p + Vector2(0, -300), 30)
    check(n.revive_hold == 0 and of(ev, "revive_cancel").size() == 1, "leaving resets the count")
    ev = hold(s, n.p, 300)
    var again := of(ev, "revive_start")
    var up := of(ev, "hero_revive")
    check(again.size() == 1 and up.size() == 1 and int(up[0].tick) - int(again[0].tick) + 1 == s.revive_ticks(),
        "back again: a full revive.sec from the start once more")
    check(not n.down and n.hp == 30, "and then he is up (30% of 100: 30)")
    # Once a run: Penny down again stays down.
    lay_down(s, p)
    ev = hold(s, p.p, 400)
    check(p.down and of(ev, "hero_revive").is_empty() and of(ev, "revive_start").is_empty() and not s.can_revive(p) and p.downs == 2,
        "a second fall cannot be revived")
    check(s.downs == 3, "three falls counted for the run")
    # Off in the config.
    var o = empty_field()
    o.revive = {"on": false, "sec": 2.0, "ratio": 0.3, "per_hero": 1, "radius": 70}
    steps(o, 30)
    var q := hero(o, "nick")
    lay_down(o, q)
    hold(o, q.p, 400)
    check(q.down and not o.can_revive(q), "revive off: a downed hero stays down")
    # A hero lying by the edge, beyond where the rally point can go: revived from the nearest
    # spot the rally point reaches (review finding).
    var e = empty_field()
    steps(e, 10)
    var left := hero(e, "penny")
    left.p = Vector2(40, 100)
    lay_down(e, left)
    # KES-C-89: the battle's rally point goes where hero feet go (hero_margin [side, top, bottom]).
    check(e.revive_spot(left) == Vector2(e.cfg.hero_margin[0], e.cfg.hero_margin[1]), "revive spot pulled in to the rally point's reach")
    var ev2 := hold(e, left.p, 400)
    check(not left.down and of(ev2, "hero_revive").size() == 1, "a hero downed at the edge can be revived")

# ---- 5. stars ----

func test_stars():
    for case in ["nobody", "revived"]:
        var s = empty_field()
        steps(s, 30)
        var p := hero(s, "penny")
        if case == "revived":
            lay_down(s, p)
            hold(s, p.p, 300)
            check(not p.down, "revived before the end")
        s._finish("victory", "clear")
        check(s.stars().hp == (case == "nobody"), "%s down: 无人倒下 star %s" % [case, case == "nobody"])
    var f = BattleFlow.new({}, {}, "user://c59_settings.cfg", "")
    f.sim._finish("victory", "clear")
    f.step()
    check(f.result_model().star_labels.hp == "无人倒下", "the result names the star 无人倒下")

# ---- 6. upgrades and talents ----

func test_upgrades():
    var s = empty_field()
    s.up.on = true
    s.up.xp = -NEVER
    steps(s, 10)
    var b := hero(s, "bruno")
    var p := hero(s, "penny")
    var n := hero(s, "nick")
    b.hp = 100
    Upgrades.grant(s, "vigor", 1)
    check([b.max_hp, p.max_hp, n.max_hp] == [179, 118, 112] and b.hp == 119 and p.hp == 118, "铁壁 1: +12% on each bar, the gain healed")
    lay_down(s, n)
    Upgrades.grant(s, "vigor", Upgrades.max_level(s))
    check([b.max_hp, p.max_hp, n.max_hp] == [256, 168, 160] and s.heroes.all(func(h): return not h.down and h.hp == h.max_hp),
        "不灭: +60%, everyone full and Nick up again")
    # Regen: every living hero heals; a downed one does not.
    var r = empty_field()
    r.up.on = true
    r.up.xp = -NEVER
    steps(r, 10)
    for h in r.heroes:
        h.hp = 40
    lay_down(r, hero(r, "nick"))
    Upgrades.grant(r, "regen", Upgrades.max_level(r))
    steps(r, 120)
    check(hero(r, "bruno").hp >= 47 and hero(r, "penny").hp >= 47 and hero(r, "nick").hp == 0, "生生不息: 4/s on each living hero (%d, %d)" % [hero(r, "bruno").hp, hero(r, "penny").hp])
    # Pulse: a shield on each living hero.
    Upgrades.grant(r, "pulse", 1)
    steps(r, 2)
    check(hero(r, "bruno").shield == 6 and hero(r, "penny").shield == 6 and hero(r, "nick").shield == 0, "护盾脉冲: 6 on each living hero")
    # Leech: the hero that landed the kill heals.
    var l = empty_field()
    l.up.on = true
    l.up.xp = -NEVER
    steps(l, 10)
    for h in l.heroes:
        h.hp = 50
    Upgrades.grant(l, "leech", 3)
    var m: Dictionary = l._make_enemy("goblin", Vector2(360, 300), -1)
    m.hp = 1.0
    l.mobs.append(m)
    l._apply([l._hit(0, "penny", m, "normal", 5.0, m.p)])
    l._cleanup()
    check(hero(l, "penny").hp == 53 and hero(l, "bruno").hp == 50 and hero(l, "nick").hp == 50, "汲取: the killer (Penny) heals 3")
    # KES-C-101: the old team talents are gone; a tree passive is the hero's own (强健 2: +10% on
    # Bruno only; tests/talent_tree.gd covers the tree).
    var lo := {"level": 1, "stars": 1, "nodes": {"w_whirlwind": 1, "w_vigor": 2}, "slots": ["whirlwind", null, null]}
    var t = BattleSim.new(data, "pine_01", {"heroes": {"bruno": lo}})
    check(t.heroes.map(func(h): return h.max_hp) == [176, 105, 100], "强健 2: +10% on Bruno's own bar, nobody else's")

# ---- 7. view ----

func test_view():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.home_at_start = false
    view.save_dir = ""
    view.settings_path = "user://c59_settings.cfg"
    root.add_child(view)
    var f = view.flow
    Slots.open_all(f)
    f.sim.up.on = false
    for i in range(60):
        view.tick(1.0 / 60)
    await frame(view)
    var a: Array = f.hud().avatars
    check(a.map(func(x): return [x.hero, x.hp, x.down]) == [["penny", 105, false], ["bruno", 160, false], ["nick", 100, false]],
        "bottom row: each hero's own HP")
    var p := hero(f.sim, "penny")
    lay_down(f.sim, p)
    view.tick(1.0 / 60)
    await frame(view)
    check(view.sprites.tracks.penny.anim == "down" and view.sprites.tracks.bruno.anim != "down", "only Penny plays down")
    a = f.hud().avatars
    check(a[0].down and a[0].revivable and a[0].hp == 0 and not a[1].down, "bottom row: Penny down, can be revived")
    check(f.hud().hp == 260 and f.hud().max_hp == 365, "top bar: the bars added up (260 / 365)")
    # Half way through a revive: the ring fills; then she is up and idle again.
    for i in range(f.sim.revive_ticks() / 2 + 60):
        f.sim.set_goal(p.p)
        view.tick(1.0 / 60)
        if p.revive_hold > f.sim.revive_ticks() / 2:
            break
    check(p.down and p.revive_hold > 0, "revive under way")
    var drawn: int = view.draw_count
    await frame(view)
    check(view.draw_count > drawn, "the field with a downed hero and the revive ring draws")
    for i in range(f.sim.revive_ticks()):
        f.sim.set_goal(p.p)
        view.tick(1.0 / 60)
    await frame(view)
    check(not p.down and view.sprites.tracks.penny.anim != "down", "Penny up again, out of the down animation")
    view.queue_free()

func frame(view) -> void:
    view.queue_redraw()
    await process_frame
    await process_frame

# ---- 8. five stages ----

func test_runs():
    check(Play.team_size(Play.stage_team("pine_01")) == 1 and Play.team_size(Play.stage_team("pine_02")) == 1,
        "1-1 and 1-2 are played by Bruno alone (KES-C-47)")
    var revives := 0
    var downs_all := 0
    for id in STAGES:
        var still := Play.play(id, {"style": "still", "seed": 1})
        var rows: Array = []
        for sd in [1, 2]:
            for d in [0, 9, 18]:
                rows.append(Play.play(id, {"style": "active", "seed": sd, "seen": d}))
        var wins := rows.filter(func(x): return x.outcome == "victory")
        var downs := 0
        var rv := 0
        for x in rows:
            downs += int(x.downs)
            for h in x.heroes:
                rv += int(h.revives)
        revives += rv
        downs_all += downs
        var t := 0.0
        var hp := 0.0
        for x in wins:
            t += float(x.time)
            hp += float(x.hp) / float(x.max_hp)
        print("C59_RUN %s team=%d still=%s/%s active wins=%d/%d avg_time=%.1fs avg_hp=%.0f%% downs=%d revives=%d no_down_wins=%d" % [
            id, Play.team_size(Play.stage_team(id)), still.outcome, still.reason, wins.size(), rows.size(),
            t / maxf(1, wins.size()), 100.0 * hp / maxf(1, wins.size()), downs, rv,
            wins.filter(func(x): return int(x.downs) == 0).size()])
        # KES-C-66: no time-out; inside Play's judging window standing still never wins.
        check(still.outcome != "victory" and still.reason != "time", "%s: standing still never wins (%s %s)" % [id, still.outcome, still.reason])
        check(wins.size() >= 5, "%s: walking the squad clears (%d/6)" % [id, wins.size()])
    check(revives > 0 or downs_all == 0, "the walking finger revives downed heroes on the hard stages (%d revives, %d downs)" % [revives, downs_all])
