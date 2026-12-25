extends SceneTree
# KES-C-61 stars in battle and team level HP, headless:
#   1. data: progression.json star_damage / star_hp one entry per star (tavern rank_up_cost
#      + 1), starting at 1.0, rising, at most +12% (docs/04); hp_per_level 0.03.
#   2. stars: the same hero at 1 star and at higher stars hits for star_damage x its base and
#      starts with star_hp x its max HP; only that hero changes (a 1-star teammate keeps its
#      numbers); upgrade, talent and barrel hits never take a star; a star above the table
#      clamps to 5.
#   3. level: every hero's max HP is base x (1 + 0.03 x (level - 1)) at levels 1..20, the
#      level and the star multiply, and talents (强健) come on top.
#   4. profile: Progression.loadout carries each owned hero's stars (a loan fights at 1 star);
#      a tavern star-up shows in the next battle; the growth screen's 生命 uses them.
#   5. screens: the formation (编队) card of each hero shows its star and its damage / HP bonus;
#      the result carries the fielded heroes' star bonus and draws it; the growth stats line
#      names the level HP factor.
#   6. five stages, 走位 finger, fresh profile at 1 star vs every hero at 5 stars, plus the
#      C-39 grown profile at 1 and 3 stars: C61_RUN lines. By default one seed and three reaction
#      delays per row (tools/check.py gives each script 90 s); `-- --full` plays the 2 seeds x 3
#      delays of docs/plans/C-61.md, `-- --quick` skips the runs. Stars never
#      make standing still clear. Scripted fingers do not stand for a real hand.
#   godot --headless --path game --script res://tests/c61_stars.gd [-- --full | -- --quick]
const Unlocks = preload("res://src/meta/unlocks.gd")
const BattleSim = preload("res://src/battle/battle_sim.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const BattleView = preload("res://src/ui/battle_view.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Progression = preload("res://src/meta/progression.gd")
const Tavern = preload("res://src/meta/tavern.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const Slots = preload("res://tests/lib/slots.gd")
const NoSkills = preload("res://tests/lib/no_skills.gd")   # KES-C-101: skills off for mechanics checks
const STAGES := ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]
const FULL_SEEDS := [1, 2]
const FULL_DELAYS := [0, 9, 18]
const WIDE_SEEDS := [1, 2, 3, 4, 5, 6]     # KES-C-68: second look when one run says 5 stars are slower
var SEEDS: Array = [1]
var DELAYS: Array = FULL_DELAYS   # KES-C-66: three delays (one run per row was within seed noise once the boss hastes)
const NEVER := 1000000
const ROOT := "user://c61_test"
var failures := 0
var data: Dictionary
var tavern: Dictionary

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Unlocks.all_open = true      # KES-C-80: every feature open, no intros (tests/c80_unlocks.gd checks the opening)
    run.call_deferred()

func run():
    data = Content.load_all()
    tavern = JSON.parse_string(FileAccess.get_file_as_string("res://data/tavern.json"))
    test_data()
    test_star_damage()
    test_star_hp()
    test_level_hp()
    test_profile()
    await test_screens()
    var args := OS.get_cmdline_user_args()
    if args.has("--full"):
        SEEDS = FULL_SEEDS
        DELAYS = FULL_DELAYS
    if not args.has("--quick"):
        test_runs()
    print("C61_STARS failures=", failures)
    quit(1 if failures else 0)

# ---- helpers ----

func hero(s, id: String) -> Dictionary:
    for h in s.heroes:
        if h.stats.id == id:
            return h
    return {}

func steps(s, n: int) -> Array:
    var out: Array = []
    for i in range(n):
        s.step()
        out.append_array(s.drain_events())
    return out

# 1-1 field with nothing on it (no spawns, no level-ups), the team and options given.
func empty_field(opts := {}) -> Object:
    var o: Dictionary = opts.duplicate(true)
    o["upgrades"] = false
    var s = BattleSim.new(data, "pine_01", o)
    s.field.initial = 0
    s.field.cap = 0
    s.barrels = []
    s.mobs.clear()
    NoSkills.legacy(s)
    return s

# A tough goblin right in front of hero id that never attacks; returns the first normal hit.
func first_normal(opts: Dictionary, id: String) -> int:
    var s = empty_field(opts)
    NoSkills.legacy(s)
    for a in s.assists.values():
        a.cd = NEVER
    var h := hero(s, id)
    var g: Dictionary = s._make_enemy("goblin", h.p + Vector2(0, -40), -1)
    g.hp = 99999
    g.max_hp = 99999
    g.cd = NEVER
    s.mobs.append(g)
    for e in steps(s, 180):
        if e.type == "damage" and e.source_id == id and e.tag == "normal":
            return int(e.amount)
    return -1

func duo(stars := {}) -> Dictionary:
    return {"team": {"lead": "bruno", "aids": ["penny", null]}, "stars": stars}

func fresh_dir(name: String) -> String:
    var dir := ROOT.path_join(name)
    DirAccess.make_dir_recursive_absolute(dir)
    for f in DirAccess.get_files_at(dir):
        DirAccess.remove_absolute(dir.path_join(f))
    return dir

# ---- 1. data ----

func test_data():
    var p: Dictionary = data.progression
    var n: int = tavern.rank_up_cost.size() + 1
    for key in ["star_damage", "star_hp"]:
        var t: Array = p[key]
        check(t.size() == n, "%s has one entry per star (%d)" % [key, n])
        check(is_equal_approx(float(t[0]), 1.0), key + " starts at 1.0")
        var rising := true
        for i in range(1, t.size()):
            rising = rising and float(t[i]) > float(t[i - 1])
        check(rising and float(t[-1]) <= 1.12 + 0.000001, key + " rises and stops at +12%")
    check(is_equal_approx(float(p.hp_per_level), 0.03), "team level: +3% max HP per level")
    check(Progression.max_star(data) == 5, "five stars")
    check(Progression.star_bonus(data, 3) == {"star": 3, "damage": 6, "hp": 6}, "3 stars: +6% damage and HP")
    check(Progression.star_bonus(data, 9).star == 5 and Progression.star_bonus(data, 0).star == 1, "stars clamp to 1..5")

# ---- 2. stars ----

func test_star_damage():
    var base: int = int(data.follow.heroes.bruno.damage)
    var one := first_normal(duo(), "bruno")
    check(one == base, "Bruno at 1 star hits for his base %d (%d)" % [base, one])
    var by_star := {}
    for st in [1, 2, 3, 4, 5]:
        by_star[st] = first_normal(duo({"bruno": st}), "bruno")
        var want := roundi(base * float(data.progression.star_damage[st - 1]))
        check(by_star[st] == want, "Bruno at %d stars hits for %d (%d)" % [st, want, by_star[st]])
    check(by_star[5] > by_star[1], "5 stars hit harder than 1 star (%d vs %d)" % [by_star[5], by_star[1]])
    # Only that hero: Penny at 1 star next to a 5-star Bruno keeps her number.
    var penny1 := first_normal(duo(), "penny")
    var penny_next := first_normal(duo({"bruno": 5}), "penny")
    check(penny1 > 0 and penny_next == penny1, "a 5-star Bruno leaves Penny's hits alone (%d / %d)" % [penny1, penny_next])
    check(first_normal(duo({"penny": 5}), "penny") == roundi(penny1 * 1.12), "Penny at 5 stars +12%")
    # Stars and level multiply.
    var lv := first_normal(duo({"bruno": 5}).merged({"level": 6}), "bruno")
    check(lv == roundi(base * 1.10 * 1.12), "level 6 and 5 stars multiply: %d x 1.10 x 1.12 (%d)" % [base, lv])
    # Upgrade, talent and barrel hits: the level only.
    var s = empty_field(duo({"bruno": 5, "penny": 5}).merged({"level": 6}))
    check(is_equal_approx(s._level_coef("bruno"), 1.10 * 1.12), "a hero's own hit: level x star")
    for src in ["up:nova", "talent", "barrel", ""]:
        check(is_equal_approx(s._level_coef(src), 1.10), "'%s' hits take the level only" % src)
    check(empty_field(duo({"bruno": 9})).hero_star("bruno") == 5, "a star above the table clamps to 5")
    check(empty_field(duo()).hero_star("bruno") == 1, "no stars given: 1 star")

func test_star_hp():
    var s1 = empty_field(duo())
    var s5 = empty_field(duo({"bruno": 5}))
    var b1 := int(hero(s1, "bruno").max_hp)
    var b5 := int(hero(s5, "bruno").max_hp)
    check(b1 == 160 and b5 == roundi(160 * 1.12), "Bruno max HP 160 at 1 star, 179 at 5 (%d, %d)" % [b1, b5])
    check(int(hero(s5, "bruno").hp) == b5, "the higher star starts full")
    check(int(hero(s5, "penny").max_hp) == int(hero(s1, "penny").max_hp), "Penny's bar does not grow with Bruno's star")
    for st in [2, 3, 4]:
        var s = empty_field(duo({"bruno": st}))
        check(int(hero(s, "bruno").max_hp) == roundi(160 * float(data.progression.star_hp[st - 1])), "Bruno %d stars max HP" % st)
    # The same hero, 1 star and 5 stars, under the same red area: the 5-star one has more left.
    var hp_left := []
    for st in [1, 5]:
        var s = empty_field(duo({"bruno": st}))
        var h := hero(s, "bruno")
        s._hurt(h, {"id": -1, "unit": "goblin", "hp": 0}, {"attack_id": 1, "damage": 100})
        hp_left.append(int(h.hp))
    check(hp_left[0] == 60 and hp_left[1] == 79, "one 100 hit leaves 60 at 1 star, 79 at 5 stars (%s)" % [hp_left])

# ---- 3. team level ----

func test_level_hp():
    var base := {"bruno": 160, "penny": 100, "nick": 95}
    var trio := {"team": {"lead": "bruno", "aids": ["penny", "nick"]}}
    var all_ok := true
    for lv in range(1, 21):
        var s = empty_field(trio.merged({"level": lv}))
        for id in base:
            var want := roundi(base[id] * (1.0 + 0.03 * (lv - 1)))
            if int(hero(s, id).max_hp) != want:
                all_ok = false
                printerr("level %d %s: %d, want %d" % [lv, id, hero(s, id).max_hp, want])
    check(all_ok, "every hero's max HP rises 3% of its base per team level (1..20)")
    var s11 = empty_field(trio.merged({"level": 11}))
    check(int(hero(s11, "bruno").max_hp) == 208 and int(hero(s11, "penny").max_hp) == 130, "level 11: Bruno 208, Penny 130")
    # Level and star multiply; 强健 (KES-C-77: +5% a rank, 2/3 here) comes on top.
    var s = empty_field(trio.merged({"level": 11, "stars": {"bruno": 5}, "talents": {"vigor": 2}}))
    check(int(hero(s, "bruno").max_hp) == roundi(160 * 1.30 * 1.12 * 1.10), "level 11, 5 stars and 强健 multiply (%d)" % hero(s, "bruno").max_hp)
    var hp := BattleSim.hero_max_hp(data, ["bruno", "penny"], {}, {"level": 11, "stars": {"penny": 3}})
    check(hp == {"bruno": 208, "penny": roundi(100 * 1.30 * 1.06)}, "hero_max_hp takes the loadout's level and stars %s" % [hp])

# ---- 4. profile ----

func test_profile():
    var dir := fresh_dir("profile")
    var f = BattleFlow.new(data, {}, ROOT.path_join("settings.cfg"), dir)
    Slots.open_all(f)
    f.profile.heroes.owned["bruno"] = {"stars": 3, "shards": 0}
    var lo := Progression.loadout(f.profile, data)
    check(lo.stars.get("bruno") == 3 and not lo.stars.has("penny"), "loadout: owned Bruno 3 stars, loaned Penny not listed %s" % [lo.stars])
    check(Progression.hero_star(f.profile, "penny", data) == 1, "a loaned hero fights at 1 star")
    f.new_run("pine_01")
    check(f.sim.hero_star("bruno") == 3 and int(hero(f.sim, "bruno").max_hp) == roundi(160 * 1.06), "the battle takes Bruno's 3 stars (%d)" % hero(f.sim, "bruno").max_hp)
    # A tavern star-up (20 shards on 3 stars needs 60) shows in the next battle.
    f.profile.heroes.owned["bruno"] = {"stars": 3, "shards": 50}
    var g := Tavern.grant(f.profile.heroes.owned.bruno, tavern)
    check(g.kind == "star_up" and g.stars == 4, "a duplicate card takes Bruno to 4 stars")
    f.profile.heroes.owned["bruno"] = {"stars": g.stars, "shards": g.shards}
    f.new_run("pine_01")
    check(f.sim.hero_star("bruno") == 4 and int(hero(f.sim, "bruno").max_hp) == roundi(160 * 1.09), "the next battle is at 4 stars")
    # Growth screen 生命: the team's max HP with stars and level.
    f.profile.level = 5
    var want := 0
    var hp := BattleSim.hero_max_hp(data, team_ids(f), {}, {"level": 5, "stars": {"bruno": 4}})
    for id in hp:
        want += int(hp[id])
    # KES-C-79: the growth screen is gone; the team total is still the flow's, the level popup
    # names the level's HP factor.
    var lo2: Dictionary = Progression.loadout(f.profile, data)
    var mods: Dictionary = Progression.battle_mods(lo2.gear, lo2.talents, f.roster.team, data)
    check(f.team_max_hp(mods) == want, "team 生命 counts stars and level: %d (want %d)" % [f.team_max_hp(mods), want])
    check(str(f.level_model().effect).contains("生命 ×1.12"), "the level popup names the level HP factor: " + str(f.level_model().effect))

func team_ids(f) -> Array:
    var out: Array = []
    for id in [f.roster.team.lead] + f.roster.team.aids:
        if id != null:
            out.append(str(id))
    return out

# ---- 5. screens ----

func texts_on(view) -> Array:
    view.queue_redraw()
    await process_frame
    await process_frame
    return view.ui_boxes.slice(view.ui_overlay_from).filter(func(b): return str(b.get("s", "")) != "").map(func(b): return str(b.s))

func test_screens():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.home_at_start = false
    view.save_dir = ""
    view.settings_path = ROOT.path_join("view_settings.cfg")
    root.add_child(view)
    await process_frame
    view.ui_probe = true
    var f = view.flow
    f.profile.heroes.owned["bruno"] = {"stars": 3, "shards": 0}
    Slots.open_all(f)
    f.quit()
    f.open_home()
    f.open_prepare()
    check(f.overlay == "prepare", "formation screen open")
    var cards: Array = f.prepare_model().cards
    var bruno: Dictionary = cards.filter(func(c): return c.hero == "bruno")[0]
    var penny: Dictionary = cards.filter(func(c): return c.hero == "penny")[0]
    check(bruno.star == 3 and bruno.star_text == "3★" and bruno.star_damage == "伤害+6%" and bruno.star_hp == "生命+6%",
        "formation card: Bruno 3★ 伤害 +6%% 生命 +6%% %s" % [[bruno.star_text, bruno.star_damage, bruno.star_hp]])
    check(penny.star == 1 and penny.star_damage == "伤害+0%", "formation card: loaned Penny at 1★")
    var texts: Array = await texts_on(view)
    check(texts.any(func(t): return t.begins_with("布鲁诺 3★ ")) and texts.has("伤害+6% 生命+6%"),
        "formation shows Bruno 3★ and his bonus %s" % [texts.filter(func(t): return t.contains("★") or t.contains("%"))])
    # Result: the fielded heroes' stars.
    f.back()
    f.new_run("pine_01")
    f.sim.goal_cfg.kills = 1
    var guard := 0
    while f.overlay != "result" and guard < 6000:
        if f.sim.mobs.size() > 0:
            f.sim.set_goal(f.sim.mobs[0].p)
        f.advance(1.0 / 60.0)
        guard += 1
    check(f.overlay == "result", "a 1-kill 1-1 reaches the result")
    var rows: Array = f.result_model().get("star_row", [])
    check(rows.size() == 3 and rows[0].hero == "bruno" and rows[0].star == 3 and rows[0].damage == 6 and rows[0].hp == 6
        and rows[1].star == 1 and rows[1].damage == 0, "result carries each fielded hero's star bonus %s" % [rows])
    # KES-C-79: the result no longer draws the star row (it is on the hero page).
    texts = await texts_on(view)
    check(not texts.has("星级加成") and not texts.has("3★+6%"), "the result leaves the star bonus to the hero page")
    f.open_home()
    f.open_hero("bruno")
    texts = await texts_on(view)
    check(texts.has("3 · 星级加成 伤害+6% · 生命+6%"), "the hero page shows Bruno's 3 stars and his bonus %s" % [texts.filter(func(t): return t.contains("星级"))])
    f.back()
    # Every hero at 5 stars (the longest texts): still 24 px and inside the card / the panel.
    for id in ["bruno", "penny", "nick", "astra"]:
        f.profile.heroes.owned[id] = {"stars": 5, "shards": 0}
        f.profile.heroes.loans.erase(id)
    f._apply_profile()
    f.new_run("pine_01")
    f.quit()
    f.open_home()
    f.open_prepare()
    await texts_on(view)
    var bonus: Array = view.ui_boxes.slice(view.ui_overlay_from).filter(func(b): return str(b.get("s", "")) == "伤害+12% 生命+12%")
    var titles: Array = view.ui_boxes.slice(view.ui_overlay_from).filter(func(b): return str(b.get("s", "")).contains(" 5★ "))
    check(bonus.size() == 4 and bonus.all(func(b): return b.rect.size.y >= 24.0 and b.rect.end.x <= 680.0),
        "5★ formation bonus at 24 px inside the cards %s" % [bonus.map(func(b): return b.rect)])
    check(titles.size() == 4 and range(4).all(func(i): return titles[i].rect.end.x + 8.0 <= bonus[i].rect.position.x),
        "5★ titles never touch the bonus")
    f.back()
    f.new_run("pine_01")
    f.sim.goal_cfg.kills = 1
    guard = 0
    while f.overlay != "result" and guard < 6000:
        if f.sim.mobs.size() > 0:
            f.sim.set_goal(f.sim.mobs[0].p)
        f.advance(1.0 / 60.0)
        guard += 1
    f.open_home()
    for id in f.hero_ids():
        f.open_hero(id)
        await texts_on(view)
        var row: Array = view.ui_boxes.slice(view.ui_overlay_from).filter(func(b): return str(b.get("s", "")) == "5 · 星级加成 伤害+12% · 生命+12%")
        check(row.size() == 1 and row[0].rect.size.y >= 24.0 and row[0].rect.position.x >= 44.0 and row[0].rect.end.x <= 676.0,
            "5★ star row of %s at 24 px inside the overview %s" % [id, row.map(func(b): return b.rect)])
        f.back()
    view.queue_free()

# ---- 6. five stages ----

func mean(rows: Array, key: String) -> float:
    var xs := rows.filter(func(r): return r.outcome == "victory")
    if xs.is_empty():
        return 0.0
    var t := 0.0
    for r in xs:
        t += float(r[key]) if key != "hp_ratio" else float(r.hp) / float(r.max_hp)
    return t / xs.size()

func wins(rows: Array) -> int:
    return rows.filter(func(r): return r.outcome == "victory").size()

func play(stage: String, style: String, opts: Dictionary, seeds: Array, delays: Array) -> Array:
    var out: Array = []
    for sd in seeds:
        for d in delays:
            out.append(Play.play(stage, {"style": style, "seed": sd, "seen": d, "opts": opts}))
    return out

func line(stage: String, what: String, rows: Array):
    var downs := 0
    for r in rows:
        downs += int(r.get("downs", 0))
    print("C61_RUN %s %s wins=%d/%d avg_win_time=%.1fs avg_win_hp=%.0f%% max_hp=%d downs=%d" % [stage, what, wins(rows), rows.size(),
        mean(rows, "time"), mean(rows, "hp_ratio") * 100, int(rows[0].max_hp), downs])

func all_stars(n: int) -> Dictionary:
    var out := {}
    for id in ["bruno", "penny", "nick", "astra"]:
        out[id] = n
    return out

func grown(stars: int) -> Dictionary:
    var b := {"level": 8, "xp": 0, "wallet": {"coins": 0, "scrap": 0}, "talent_refund": 0,
        "gear": {"stock": {"edge": [0, 0, 1, 0, 0], "plate": [0, 0, 1, 0, 0], "coil": [1, 0, 0, 0, 0]},
            "worn": {"bruno": {"weapon": {"id": "edge", "q": 2}, "armor": {"id": "plate", "q": 2}, "badge": {"id": "coil", "q": 0}}}},
        "talents": {"strike": 3, "haste": 2, "cast": 1, "vigor": 1},
        "heroes": {"owned": {}}}
    for id in all_stars(stars):
        b.heroes.owned[id] = {"stars": stars}
    return Progression.loadout(b, data)

func test_runs():
    for id in STAGES:
        var one := play(id, "active", {}, SEEDS, DELAYS)
        var five := play(id, "active", {"stars": all_stars(5)}, SEEDS, DELAYS)
        line(id, "fresh_1star", one)
        line(id, "fresh_5star", five)
        var still := play(id, "still", {"stars": all_stars(5)}, [1], [0])
        line(id, "still_5star", still)
        check(wins(still) == 0, "%s: 5 stars never make standing still clear" % id)
        check(wins(five) >= wins(one), "%s: 5 stars clear at least as often (%d vs %d)" % [id, wins(five), wins(one)])
        check(int(five[0].max_hp) > int(one[0].max_hp), "%s: 5 stars bring more max HP" % id)
        if wins(one) > 0 and wins(five) > 0:
            var t1 := mean(one, "time")
            var t5 := mean(five, "time")
            if t5 > t1 + 0.5:
                # KES-C-68: a single scripted run is noisy; since the 20 s opening wait the
                # level-up picks land at other moments for a stronger team (1-5, seed 1, 0.15 s:
                # 1★ 95.0 s, 5★ 100.9 s). Decide on the wide sample (18 runs: 1-5 1★ 94.5 s,
                # 5★ 88.1 s).
                var one_w := play(id, "active", {}, WIDE_SEEDS, FULL_DELAYS)
                var five_w := play(id, "active", {"stars": all_stars(5)}, WIDE_SEEDS, FULL_DELAYS)
                line(id, "fresh_1star_wide", one_w)
                line(id, "fresh_5star_wide", five_w)
                t1 = mean(one_w, "time")
                t5 = mean(five_w, "time")
            check(t5 <= t1 + 0.5, "%s: 5 stars are not slower (%.1f vs %.1f)" % [id, t5, t1])
        if id in ["pine_03", "pine_05"]:
            line(id, "grown_1star", play(id, "active", grown(1), SEEDS, DELAYS))
            line(id, "grown_3star", play(id, "active", grown(3), SEEDS, DELAYS))
