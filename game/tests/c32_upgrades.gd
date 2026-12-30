extends SceneTree
# KES-C-32 in-run upgrades on the shipped field stages: kills give run XP, every level-up
# pauses the battle with three upgrades (the panel swallows every other touch), the pool
# has at least 20 upgrades, each with an effect seen in a real battle simulation that grows
# with its level and an evolved form at the top, and different builds finish the same
# stage with clearly different times and HP left.
# Prints C32_EFFECT lines (one per upgrade) and C32_BUILD lines (STATUS.md comparison).
# KES-C-129: the game's 1-1 is a main-line dungeon, where the cards are off (upgrades.json
# main_line false); the panel, flow and view checks here turn main_line on (cards_on()), which is
# the switch bringing them back.
#   godot --headless --path game --script res://tests/c32_upgrades.gd
const BattleSim = preload("res://src/battle/battle_sim.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Upgrades = preload("res://src/battle/upgrades.gd")
const RallyInput = preload("res://src/battle/rally_input.gd")
const Content = preload("res://src/battle/battle_content.gd")
const WaveContent = preload("res://tests/lib/wave_content.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const EnemyRows = preload("res://tests/lib/enemy_rows.gd")
const NoSkills = preload("res://tests/lib/no_skills.gd")   # KES-C-101: skills off for mechanics checks
const MAX_TICKS := 6000
const NO_LEVELS := -1000000000   # banked XP that never reaches a level (effect scenarios)
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

# KES-C-129: the content with the cards on the main line too.
func cards_on() -> Dictionary:
    var c := Content.load_all().duplicate()
    c.upgrades = c.upgrades.duplicate()
    c.upgrades.main_line = true
    return c

func _initialize():
    run.call_deferred()

func run():
    test_data()
    test_levels()
    test_offer_rules()
    test_pick_and_evolve()
    test_queue()
    test_no_wave_choice()
    test_effects()
    test_evolved_extras()
    test_freeze()
    test_flow_panel()
    await test_view()
    test_builds()
    print("C32_UPGRADES failures=", failures)
    quit(1 if failures else 0)

# ---- data ----

func test_data():
    var c := Content.load_all()
    var u: Dictionary = c.upgrades
    var ids := {}
    var names := {}
    var maxl := int(u.max_level)
    check(u.upgrades.size() >= 20, "at least 20 upgrades (%d)" % u.upgrades.size())
    check(maxl >= 3, "upgrades stack at least twice before evolving")
    var s = BattleSim.new(c, "pine_01", {})
    for x in u.upgrades:
        check(not ids.has(x.id), "unique id " + x.id)
        ids[x.id] = true
        check(not names.has(x.name) and not names.has(x.evolve) and x.name != x.evolve, "distinct names " + x.id)
        names[x.name] = true
        names[x.evolve] = true
        check(x.lv.size() == maxl and float(x.weight) > 0, "%s: %d levels, weight > 0" % [x.id, maxl])
        for lv in range(1, maxl + 1):
            var d := Upgrades.describe(s, x.id, lv)
            check(d != "" and not d.contains("{") and not d.contains("}"), "%s Lv%d text filled: %s" % [x.id, lv, d])
    var font := FontFile.new()
    font.load_dynamic_font(str(BattleFlow.load_ui().font_file))
    var missing := ""
    var texts: Array = []
    for x in u.upgrades:
        texts.append_array([x.name, x.evolve, x.desc, x.get("evolve_desc", "")])
    texts.append_array([u.fallback.name, u.fallback.desc])
    var ui := BattleFlow.load_ui()
    for k in ["level", "levelup_title", "levelup_evolve", "levelup_new", "levelup_lv", "levelup_owned"]:
        texts.append(ui.text[k])
    for t in texts:
        for ch in str(t):
            if ch.unicode_at(0) > 0x7E and not font.has_char(ch.unicode_at(0)) and not missing.contains(ch):
                missing += ch
    check(missing == "", "bundled font covers the upgrade texts, missing: " + missing)
    # Sound: the sim's level_up and evolve events have their cues in sfx.json (KES-C-38 slots).
    var sfx = JSON.parse_string(FileAccess.get_file_as_string("res://data/sfx.json"))
    check(sfx.events.get("level_up", "") == "levelup_offer" and sfx.events.get("evolve", "") == "evolve", "level_up and evolve cues mapped")
    var cards: Array = ui.layout.levelup_cards
    check(cards.size() == int(u.offer.count), "one card rect per offered upgrade")
    for i in range(cards.size()):
        var r := BattleFlow.rect(cards[i])
        check(r.size.x >= 96 and r.size.y >= 96 and BattleFlow.rect(ui.layout.levelup_panel).encloses(r), "card %d: 48 dp, inside the panel" % i)
        for j in range(i + 1, cards.size()):
            check(not r.intersects(BattleFlow.rect(cards[j])), "cards %d and %d apart" % [i, j])

# ---- leveling ----

# KES-C-68: content without the opening wait (xp.first_sec), for the curve and queue tests;
# the wait itself is tested in tests/c68_levelup.gd.
func nowait() -> Dictionary:
    var c := Content.load_all()
    c.upgrades.xp["first_sec"] = 0
    return c

func test_levels():
    var s = BattleSim.new(nowait(), "pine_01", {"seed": 3})
    check(Upgrades.enabled(s) and s.up.level == 1 and s.up.xp == 0, "field stage: upgrades on, Lv 1")
    check(Upgrades.need(s, 1) == 2 and Upgrades.need(s, 2) == 3 and Upgrades.need(s, 50) == 12, "XP curve 2, 3, ... capped at 12")
    s.step()
    var goblin = null
    for m in s.mobs:
        if m.unit == "goblin":
            goblin = m
            break
    goblin.hp = 0
    s.step()
    check(s.up.xp == 1 and not s.levelup_pending(), "a goblin gives 1 XP")
    for m in s.mobs:
        if m.unit == "goblin":
            m.hp = 0
            break
    s.step()
    var ev: Array = s.drain_events()
    check(s.levelup_pending() and s.up.level == 2 and s.up.xp == 0, "second kill: Lv 2, offer open")
    var lu := ev.filter(func(e): return e.type == "level_up")
    check(lu.size() == 1 and lu[0].options.size() == 3 and lu[0].level == 2, "level_up event with three options")
    var o: Array = s.up.offer
    check(o.size() == 3 and o[0] != o[1] and o[1] != o[2] and o[0] != o[2], "three different upgrades")
    var t: int = s.tick_count
    for i in range(30):
        s.step()
    check(s.tick_count == t, "the battle waits while the offer is open")
    check(not s.pick("nope") and not s.pick("mend") and s.levelup_pending(), "only an offered card can be taken")
    check(s.pick(o[1]) and not s.levelup_pending() and Upgrades.level_of(s, o[1]) == 1, "pick: Lv 1 of the card")
    s.step()
    check(s.tick_count == t + 1, "battle goes on after the pick")
    var r: Dictionary = s.result()
    check(r.level == 2 and r.upgrades == {o[1]: 1} and r.picks == [o[1]], "result lists level, upgrades and picks")
    # Waves fixture stages keep no upgrades (mechanics tests and the K03 wave choice).
    var w = BattleSim.new(WaveContent.load_all(), "pine_01", {})
    check(not Upgrades.enabled(w), "timed-wave stages: no upgrades")
    var off = BattleSim.new({}, "pine_01", {"upgrades": false})
    check(not Upgrades.enabled(off), "options.upgrades false turns them off")

func test_offer_rules():
    var a = BattleSim.new({}, "pine_02", {"seed": 11})
    var b = BattleSim.new({}, "pine_02", {"seed": 11})
    var c = BattleSim.new({}, "pine_02", {"seed": 12})
    var same := true
    var differ := false
    for lv in range(2, 12):
        same = same and Upgrades.roll(a, lv) == Upgrades.roll(b, lv)
        differ = differ or Upgrades.roll(a, lv) != Upgrades.roll(c, lv)
    check(same and differ, "offers follow the run seed")
    # Owned upgrades come up more often (owned_weight).
    var n_owned := 0
    var n_other := 0
    Upgrades.grant(a, "edge", 1)
    for k in range(400):
        var o := Upgrades.roll(a, 100 + k)
        n_owned += 1 if o.has("edge") else 0
        n_other += 1 if o.has("haste") else 0
    check(n_owned > n_other * 1.3, "owned upgrade offered more often (%d vs %d)" % [n_owned, n_other])
    # Maxed upgrades leave the pool; the fallback fills the offer.
    var all: Array = Upgrades.defs(a).keys()
    for id in all:
        Upgrades.grant(a, id, Upgrades.max_level(a))
    check(Upgrades.roll(a, 5) == ["mend"], "everything evolved: only the heal card")
    Upgrades.grant(a, all[0], 1)
    Upgrades.grant(a, all[1], 2)
    var o2 := Upgrades.roll(a, 6)
    check(o2.size() == 3 and o2.has(all[0]) and o2.has(all[1]) and o2.has("mend"), "two left plus the heal card: %s" % [o2])
    # KES-C-59: every living hero heals 15% of its own max; a downed one comes back with 30%.
    for h in a.heroes:
        h.hp = 50
    a._fall(a.heroes[2], {"unit": "goblin"}, {"attack_id": "c32"})
    a.up.offer = ["mend"]
    a.up.queue = 1
    var want: Array = [50 + roundi(a.heroes[0].max_hp * 0.15), 50 + roundi(a.heroes[1].max_hp * 0.15), roundi(a.heroes[2].max_hp * 0.3)]
    check(a.pick("mend") and a.heroes.map(func(h): return h.hp) == want and a.living().size() == 3,
        "heal card: +15%% on the living, the downed one up with 30%% (%s)" % [want])

func test_pick_and_evolve():
    var s = BattleSim.new({}, "pine_01", {"seed": 5})
    var maxl := Upgrades.max_level(s)
    Upgrades.grant(s, "chain", maxl - 1)
    s.drain_events()
    s.up.offer = ["chain", "edge", "haste"]
    s.up.queue = 1
    var c: Dictionary = Upgrades.card(s, "chain")
    check(c.evolve and c.name == "雷暴" and c.from == maxl - 1, "card shows the evolution")
    check(s.pick("chain"), "pick the evolution")
    var ev: Array = s.drain_events()
    check(ev.any(func(e): return e.type == "evolve" and e.id == "chain"), "evolve event")
    check(Upgrades.evolved(s, "chain") and not Upgrades.can_level(s, "chain"), "evolved and out of the pool")
    var f := BattleFlow.new()
    f.sim = s
    s.up.offer = ["edge", "haste", "wide"]
    var m: Dictionary = f.levelup_model()
    check(m.cards.size() == 3 and m.cards[0].tag == "新" and m.owned_line.contains("雷暴"), "panel model: new tag and owned line")

func test_queue():
    var s = BattleSim.new(nowait(), "pine_01", {"seed": 9})
    s.step()
    s.up.xp = 9            # Lv 1 -> 2 (2), 2 -> 3 (3), 3 -> 4 (4)
    s.step()
    check(s.up.level == 4 and s.up.queue == 3 and s.levelup_pending(), "three level-ups queued at once")
    var picks := LevelUp.sim(s)
    check(picks.size() == 3 and not s.levelup_pending() and s.up.picks.size() == 3, "one offer after the other")

func test_no_wave_choice():
    var s = BattleSim.new({}, "pine_01", {"seed": 1})
    var offers := 0
    while s.outcome == "" and s.tick_count < MAX_TICKS:
        LevelUp.sim(s)
        Finger.active(s)
        s.step()
        for e in s.drain_events():
            if e.type == "choice_offer":
                offers += 1
        check(not s.choice_pending, "no milestone choice")
    check(offers == 0 and s.choice == "" and s.waves.all(func(w): return w.cleared), "milestones pay out, no two-way choice")

# ---- effects: every upgrade on a controlled field, at levels 1, 3 and evolved ----

# Spawning off, no barrels, enemies at fixed spots around the rally point. hp huge
# (dummies) or small with refill (fodder for kill effects). hit: enemy hit damage.
func scene(id: String, level: int, opts := {}) -> Dictionary:
    var s = BattleSim.new({}, "pine_01", {"seed": 4})
    if not opts.get("skills", false):
        NoSkills.legacy(s)     # KES-C-101: the upgrade's own effect on the old flat attack (no skills, no crits)
    s.field.initial = 0
    s.field.cap = 0
    s.barrels = []
    s.up.xp = NO_LEVELS
    var hp := float(opts.get("hp", 1000000))
    var hit := int(opts.get("hit", 0))
    for uid in s.bcfg.units:
        # KES-C-97: the warned skills' rows (a hit is at least 1, so harmless enemies have none).
        if hit > 0:
            for r in s.bcfg.units[uid].slots:
                EnemyRows.row(s.data, r).base = hit
        else:
            s.bcfg.units[uid].slots = []
    s._abs = {}
    var spots: Array = []
    if opts.get("line", false):
        # A column straight up from the squad: what a piercing shot passes through.
        for k in range(8):
            spots.append(s.center + Vector2(0, -110 - 55 * k))
    else:
        for k in range(8):
            spots.append(s.center + Vector2(0, -120).rotated(TAU * k / 8.0))
    for p in spots:
        var m: Dictionary = s._make_enemy(str(opts.get("unit", "goblin")), p, -1)
        m.hp = hp
        m.max_hp = hp
        s.mobs.append(m)
    if opts.has("team_hp"):
        s.team_hp = int(opts.team_hp)
    if level > 0:
        Upgrades.grant(s, id, level)
    var count := {}
    var shield_gain := 0
    var heal := 0
    var frozen_ticks := 0
    var normal := 0
    var front := 0
    var crits := 0
    var before_hp: int = s.team_hp
    for t in range(int(opts.get("ticks", 600))):
        if opts.has("goal"):
            s.set_goal(opts.goal)
        var hp0: int = s.team_hp
        s.step()
        if s.team_hp > hp0:
            heal += s.team_hp - hp0
        for e in s.drain_events():
            count[e.type] = int(count.get(e.type, 0)) + 1
            if e.type == "up_fx" and e.fx == "pulse":
                shield_gain += int(e.amount)
            if e.type == "damage" and e.tag == "normal":
                normal += int(e.amount)
                if is_equal_approx(float(e.coef), float(s.bcfg.guard_factor)):
                    front += 1
                if e.get("crit", false):
                    crits += 1
            if e.type == "kill" and opts.get("refill", false):
                var m: Dictionary = s._make_enemy("goblin", spots[(int(count.kill) * 3) % spots.size()], -1)
                m.hp = hp
                m.max_hp = hp
                s.mobs.append(m)
        for m in s.mobs:
            if m.frozen > 0:
                frozen_ticks += 1
        if s.outcome != "":
            break
    return {"sim": s, "count": count, "dealt": int(s.up.dealt.get(id, 0)), "shield": shield_gain, "heal": heal,
        "frozen": frozen_ticks, "normal": normal, "front": front, "crits": crits, "radius": float(s.cfg.radius),
        "anchor": float(s.cfg.anchor_speed), "max_hp": s.max_hp, "kills": s.kills, "hp_lost": before_hp - s.team_hp,
        "attacks": int(count.get("attack_start", 0)), "casts": int(count.get("skill", 0))}

# What each upgrade is judged by, and the scene it is judged in.
func metric(id: String, lv: int) -> float:
    match id:
        "wide": return scene(id, lv, {"ticks": 30}).radius
        "swift": return scene(id, lv, {"ticks": 30}).anchor
        "vigor": return scene(id, lv, {"ticks": 30}).max_hp
        "haste": return scene(id, lv).attacks
        "edge": return scene(id, lv).normal
        "crit": return scene(id, lv).normal
        "frost": return scene(id, lv, {"hit": 5}).frozen
        "regen": return scene(id, lv, {"team_hp": 50}).heal
        "pulse": return scene(id, lv).shield
        "leech": return scene(id, lv, {"hp": 30, "refill": true, "team_hp": 50}).heal
        "burn": return scene(id, lv, {"hp": 60, "refill": true}).dealt
        "thorns": return scene(id, lv, {"hit": 5, "ticks": 1800}).dealt   # KES-C-45: slower enemies, a longer window
        "horn": return scene(id, lv, {"ticks": 3600, "skills": true}).casts    # KES-C-101: every hero's skill cooldowns
        "pierce": return scene(id, lv, {"line": true}).dealt
    return scene(id, lv).dealt

func test_effects():
    var s = BattleSim.new({}, "pine_01", {})
    var maxl := Upgrades.max_level(s)
    for id in Upgrades.defs(s):
        var base := metric(id, 0)
        var m1 := metric(id, 1)
        var m3 := metric(id, maxl - 1)
        var m4 := metric(id, maxl)
        print("C32_EFFECT %s lv0=%.1f lv1=%.1f lv%d=%.1f evolved=%.1f" % [id, base, m1, maxl - 1, m3, m4])
        check(m1 > base and m3 > m1 and m4 > m3, "%s: an observable effect that grows with level (%.1f < %.1f < %.1f < %.1f)" % [id, base, m1, m3, m4])
    # Crit numbers are tagged for the view.
    check(scene("crit", 1).crits > 0, "crit hits are marked")

func test_evolved_extras():
    var maxl := 4
    # edge evolved: normal hits ignore a raised shield front.
    var g1 := scene("edge", maxl - 1, {"unit": "guard"})
    var g2 := scene("edge", maxl, {"unit": "guard"})
    check(g1.front > 0 and g2.front == 0 and g2.normal > g1.normal, "破军 ignores shield fronts (front-reduced hits %d -> %d; %d vs %d)" % [g1.front, g2.front, g2.normal, g1.normal])
    # vigor evolved heals to full.
    var v := scene("vigor", maxl, {"ticks": 1, "team_hp": 10})
    check(v.sim.team_hp >= v.max_hp - 1, "不灭 heals to full")
    # thorns evolved freezes the attacker.
    check(scene("thorns", maxl, {"hit": 5}).frozen > 0 and scene("thorns", maxl - 1, {"hit": 5}).frozen == 0, "棘甲 freezes attackers")
    # blast evolved: kills blast again.
    var b := scene("blast", maxl, {"hp": 60, "refill": true})
    check(b.count.get("up_fx", 0) > 0 and b.kills > 0, "连环爆破 kills")
    # leech evolved: kills also give shield.
    check(scene("leech", maxl, {"hp": 30, "refill": true}).sim.shield > 0, "噬魂 shields on kills")
    # wide evolved: heroes move faster too.
    var w := scene("wide", maxl, {"ticks": 1})
    check(float(w.sim.heroes[0].stats.speed) > float(w.sim.heroes[0].base_speed), "统御之环 speeds heroes up")

func test_freeze():
    var s = BattleSim.new({}, "pine_01", {"seed": 2})
    s.field.initial = 0
    s.field.cap = 0
    s.barrels = []
    s.up.xp = NO_LEVELS
    for h in s.heroes:
        h.cd = 1000000
    NoSkills.legacy(s)
    var m: Dictionary = s._make_enemy("goblin", s.heroes[0].p + Vector2(0, -30), -1)
    s.mobs.append(m)
    var warned := false
    for i in range(60):
        s.step()
        if m.tell != null:
            warned = true
            break
    check(warned, "goblin telegraphs")
    var hp: int = s.team_hp
    check(Upgrades.freeze(s, m, 1.0) and m.tell == null, "freeze cancels the telegraph")
    for i in range(55):
        s.step()
    check(s.team_hp == hp and m.frozen > 0 and m.tell == null, "frozen: no attack")
    for i in range(80):
        s.step()
    check(m.frozen == 0, "thaws after its time")
    # The boss is not frozen (freeze_boss false).
    var b = BattleSim.new({}, "pine_03", {"seed": 2})
    b.step()
    var boss: Dictionary = b.find_mob(b.boss_id)
    check(not Upgrades.freeze(b, boss, 2.0) and boss.frozen == 0, "boss not frozen")

# ---- flow and view ----

func test_flow_panel():
    var f = BattleFlow.new(cards_on())
    f.press(Vector2(360, 900), 1)
    var n := 0
    while f.overlay != "levelup" and n < MAX_TICKS:
        Finger.active(f.sim)
        f.step()
        n += 1
    check(f.overlay == "levelup" and f.input.pointer == RallyInput.NONE, "a level-up opens the panel and drops the finger")
    var t: int = f.sim.tick_count
    check(f.press(Vector2(360, 1200), 2) == "blocked" and f.input.pointer == RallyInput.NONE, "panel swallows a field press")
    check(f.press(f.layout("pause").get_center(), 3) == "blocked" and f.overlay == "levelup", "pause button waits for a card")
    check(f.back() == "none" and f.overlay == "levelup", "device back waits for a card")
    f.step()
    f.advance(0.5)
    check(f.sim.tick_count == t, "no ticks while the panel is open")
    var m: Dictionary = f.levelup_model()
    check(m.cards.size() == 3 and m.title == "升级 Lv 2 · 三选一", "three cards, title with the level")
    var id: String = f.sim.up.offer[2]
    check(f.press(m.cards[2].rect.get_center(), 4) == "pick:" + id and f.overlay == "", "third card picks it")
    check(Upgrades.level_of(f.sim, id) == 1, "pick applied")
    f.step()
    check(f.sim.tick_count == t + 1, "battle continues")
    var h: Dictionary = f.hud()
    check(h.level_on and h.level == 2 and h.xp_need == 3, "HUD: Lv 2, next at 3 XP")

func test_view():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.home_at_start = false   # KES-C-48: straight into 1-1
    view.save_dir = ""
    view.settings_path = "user://c32_settings.cfg"
    root.add_child(view)
    var f = view.flow
    f.data = cards_on()      # KES-C-129: the switch on, then a new 1-1 run
    f.new_run("pine_01")
    var n := 0
    while f.overlay != "levelup" and n < MAX_TICKS:
        Finger.active(f.sim)
        view.tick(1.0 / 60)
        n += 1
    await process_frame
    check(f.overlay == "levelup" and view.layer_log.size() == view.layers().size(), "level-up panel drawn")
    check(BattleView_ui_action("pick:edge") == "choice", "picking a card plays the choice cue")
    # Everything evolved at once: draws every effect.
    LevelUp.flow(f)
    for id in Upgrades.defs(f.sim):
        Upgrades.grant(f.sim, id, Upgrades.max_level(f.sim))
    f.sim.up.xp = NO_LEVELS
    for i in range(240):
        Finger.active(f.sim)
        view.tick(1.0 / 60)
        if i % 30 == 0:
            await process_frame
    await process_frame
    check(view.layer_log.size() == view.layers().size() and f.overlay in ["", "result"], "all upgrades evolved: drawn")
    root.remove_child(view)
    view.free()

func BattleView_ui_action(what: String) -> String:
    return load("res://src/ui/battle_view.gd").ui_action(what)

# ---- builds: same stage, same finger, different picks ----

func play(stage: String, build: String, seed: int) -> Dictionary:
    var opts := {"seed": seed}
    if build == "none":
        opts["upgrades"] = false
    var s = BattleSim.new({}, stage, opts)
    var taken := {}
    while s.outcome == "" and s.tick_count < MAX_TICKS:
        for id in LevelUp.sim(s, LevelUp.BUILDS.get(build, [])):
            taken[id] = int(taken.get(id, 0)) + 1
        Finger.active(s)
        s.step()
        s.drain_events()
    var r: Dictionary = s.result()
    r["max_hp"] = s.max_hp
    r["dealt"] = s.up.get("dealt", {})
    return r

func test_builds():
    for stage in ["pine_01", "pine_02", "pine_03"]:
        var rows := {}
        for build in ["none", "first", "offense", "defense", "summon", "control"]:
            var r := play(stage, build, 21)
            rows[build] = r
            var ups: Array = []
            for id in r.upgrades:
                ups.append("%s%d" % [id, int(r.upgrades[id])])
            print("C32_BUILD %s %s outcome=%s reason=%s time=%.2fs hp=%d/%d kills=%d level=%d upgrades=%s" % [
                stage, build, r.outcome, r.reason, r.time, r.hp, r.max_hp, r.kills, r.level, ",".join(ups)])
        check(play(stage, "offense", 21) == rows.offense, "%s: same picks, same run" % stage)
        var times: Array = []
        var hps: Array = []
        for b in ["first", "offense", "defense", "summon", "control"]:
            times.append(float(rows[b].time))
            hps.append(int(rows[b].hp))
        var dt: float = times.max() - times.min()
        var dh: int = hps.max() - hps.min()
        # KES-C-68: 1-1 is over a few seconds after the 20 s wait (two picks), so builds only
        # spread out on the longer stages. KES-C-89: on the taller battle map this finger clears
        # 1-2 in 29-31 s (was 32-36 s) and its builds spread 1.7 s and 20 HP there (were 3.5 s and
        # 20 HP): judged on 1-3 (spread 14.6 s and 207 HP), printed on 1-2.
        if stage == "pine_03":
            check(dt >= 3.0 or dh >= 40, "%s: builds differ (time spread %.1f s, HP spread %d)" % [stage, dt, dh])
        check(rows.offense.time < rows.none.time, "%s: an offense build clears faster than no upgrades" % stage)
