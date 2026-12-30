extends SceneTree
# KES-C-122: the hero arrival show and the one-time 编队 guide (data/showcase.json) on
# the real content:
#   - the table: SR < SSR < UR in length, rays, sparks and shake; only UR has the gate; the orb's
#     colours step up to the tier;
#   - the clock: charge, burst, landing, then name, tier, class and stars in turn; it holds on the
#     card until a tap; a tap while it plays jumps to its end (the burst's sound still comes), the
#     next tap goes on; 跳过 ends the queue;
#   - a duplicate: no burst, the 已拥有 stamp, the shard bar from before to after, "碎片 +20", a star up;
#   - first clears: 1-2 (佩妮) and 1-4 (尼克) play the gift's show over the result (booked before,
#     the result unchanged under it; back skips it); a replay does not; the result's main button
#     says 回据点编队;
#   - the guide: 1-2's guide replaces 新功能：编队 on the same button, 1-4's comes before 酒馆's; on home
#     it points at 编队, then on the formation at the hero (in the team: its slot; not in it: the slot
#     to replace, then its card), then 出战; it ends for good (a restart does not bring it back);
#   - the formal tavern: a single new UR plays its show, then the card's 替换主将 / 放入援军 / 稍后; a
#     single duplicate plays the duplicate show and goes back to the main screen; a ten pull shows
#     only its new heroes, then the summary; placing the hero there drops its guide, 稍后 keeps it and
#     home then walks the player through putting it in a full team;
#   - the dev test pool keeps the old timed frame; nothing in the save format is new;
#   - a real 0.6.0 save (tests/fixtures/c122_profile_060.sav, written by 0.6.0 itself with
#     tests/c122_save060_writer.gd) opens as is: heroes, shards, tickets, cleared stages, the tavern
#     record and pity all still there, no guide for heroes it already had, and a pull and a restart
#     on this build keep the rest;
#   - the show changes nothing that is drawn or booked: the same rolls give the same cards, pity,
#     shards and tickets with the show on and off;
#   - the view draws every stage (tests read showcase_view.last).
#   godot --headless --path game --script res://tests/c122_showcase.gd
const Showcase = preload("res://src/meta/showcase.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Profile = preload("res://src/meta/profile.gd")
const TeamRules = preload("res://src/meta/team_rules.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const UiProbe = preload("res://tests/lib/ui_probe.gd")
const ROOT := "user://c122_showcase"
var failures := 0
var checks := 0
var data: Dictionary
var sc: Dictionary
var rc: Dictionary

func check(ok: bool, what: String):
    checks += 1
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    run.call_deferred()

func run():
    data = Content.load_all()
    sc = data.showcase
    rc = JSON.parse_string(FileAccess.get_file_as_string("res://data/recruit.json"))
    wipe(ROOT)
    DirAccess.make_dir_recursive_absolute(ROOT)
    test_table()
    test_clock()
    test_dupe()
    test_gifts()
    test_guide_restart()
    test_tavern()
    test_tavern_guide()
    test_save_060()
    test_rates_same()
    await test_view()
    wipe(ROOT)
    print("C122_SHOWCASE failures=%d checks=%d" % [failures, checks])
    quit(1 if failures else 0)

func wipe(dir: String):
    if not DirAccess.dir_exists_absolute(dir):
        return
    for f in DirAccess.get_files_at(dir):
        DirAccess.remove_absolute(dir.path_join(f))
    for d in DirAccess.get_directories_at(dir):
        wipe(dir.path_join(d))
    DirAccess.remove_absolute(dir)

func fresh_dir(name: String) -> String:
    var d := ROOT.path_join(name)
    wipe(d)
    DirAccess.make_dir_recursive_absolute(d)
    return d

func center(r) -> Vector2:
    return (r if r is Rect2 else BattleFlow.rect(r)).get_center()

func flow(dir: String):
    return BattleFlow.new({}, {}, ROOT.path_join("settings.cfg"), dir)

func win(f, id: String):
    f.new_run(id)
    f.sim.tick_count = 1200
    f.sim._finish("victory", "clear")
    f.step()

# Steps the flow's clock until the show holds (or max seconds).
func play_out(sh, mx := 10.0):
    var t := 0.0
    while sh.active() and not sh.held and t < mx:
        sh.advance(1.0 / 60.0)
        t += 1.0 / 60.0

func scripted(tier_rolls: Array, idx: Array = []) -> Callable:
    var st := {"t": 0, "h": 0}
    return func(mx: int) -> int:
        if mx == 9999:
            var r: int = tier_rolls[mini(st.t, tier_rolls.size() - 1)]
            st.t += 1
            return r
        var k: int = idx[st.h] if st.h < idx.size() else 0
        st.h += 1
        return mini(k, mx)

# ---- the table ----

func test_table():
    check(Showcase.on(data) and not Showcase.off, "the show is on in the game's content")
    var n: Dictionary = sc.new
    for k in ["sec", "rays", "sparks", "flash"]:
        check(float(n.SR[k]) < float(n.SSR[k]) and float(n.SSR[k]) < float(n.UR[k]), "%s grows with the tier: %s %s %s" % [k, n.SR[k], n.SSR[k], n.UR[k]])
    check(float(n.SR.shake) <= float(n.SSR.shake) and float(n.SSR.shake) < float(n.UR.shake), "shake grows with the tier")
    check(not n.SR.gate and not n.SSR.gate and n.UR.gate, "only UR has the gate")
    check([n.SR.colors.size(), n.SSR.colors.size(), n.UR.colors.size()] == [1, 2, 3], "the orb steps up once per tier above SR")
    for t in ["SR", "SSR", "UR"]:
        check(float(n[t].charge) <= float(n[t].burst) and float(n[t].burst) + float(sc.land_sec) + float(sc.text_at.stars) <= float(n[t].sec) + 0.01,
            "%s: charge, burst, landing and the last line inside its %.1f s" % [t, n[t].sec])
    check(float(sc.dupe.sec) < float(n.SR.sec), "a duplicate is shorter than any new hero")
    check(not Showcase.cfg_of({}).has("enabled") and not Showcase.on({}), "content without showcase.json: off")
    var keys: Array = data.roster.map(func(h): return str(h.id))
    for h in data.team.selectable:
        check(keys.has(h), "selectable hero %s in the roster" % h)

# ---- the clock ----

func test_clock():
    var sh = Showcase.new(sc)
    var e := Showcase.entry(data, Content.read("tavern"), "astra", {"kind": "new", "tier": "UR", "stars": 1}, "tavern")
    check(e.name == "阿斯特拉" and e.tier == "UR" and e.cls == "法师" and e.kind == "new", "UR entry: name, tier, class (%s)" % [e])
    sh.start([e])
    var types: Array = sh.drain_events().map(func(x): return x.type)
    check(types == ["charge"], "the charge starts it")
    var m: Dictionary = sh.model()
    check(m.new and m.burst_age < 0 and m.color == "4fb3ff" and not m.show_name and m.title == "传说英雄降临", "charge: blue orb, no text yet")
    sh.advance(float(sc.new.UR.charge) * 0.5)
    check(sh.model().color == "b98cff", "the orb turns purple")
    sh.advance(float(sc.new.UR.charge) * 0.45)
    check(sh.model().color == "ffd166", "then gold (%s)" % sh.model().color)
    check(sh.drain_events().map(func(x): return x.type) == ["step", "step"], "two colour steps")
    sh.advance(float(sc.new.UR.burst) - sh.t + 0.01)
    m = sh.model()
    check(m.burst_age >= 0 and m.land_age < 0 and sh.drain_events().map(func(x): return x.type) == ["burst"], "the burst")
    sh.advance(float(sc.land_sec))
    m = sh.model()
    check(m.land_age >= 0 and sh.drain_events().map(func(x): return x.type) == ["land"], "the hero lands")
    var shown := []
    while not sh.held:
        sh.advance(1.0 / 60.0)
        m = sh.model()
        for k in ["name", "tier", "cls", "stars"]:
            if m["show_" + k] and not shown.has(k):
                shown.append(k)
    check(shown == ["name", "tier", "cls", "stars"], "name, tier, class, stars in turn: %s" % [shown])
    check(sh.held and is_equal_approx(sh.t, sh.total()), "it holds at the end")
    sh.advance(5.0)
    check(sh.held and sh.active(), "and waits for a tap, however long")
    check(sh.tap() == "done" and not sh.active() and sh.model().is_empty(), "a tap ends the last card")
    # Tap while it plays: to the end at once, the burst's sound still comes.
    sh.start([e, Showcase.entry(data, Content.read("tavern"), "penny", {"kind": "new", "tier": "SSR"}, "tavern")])
    sh.drain_events()
    sh.advance(0.2)
    check(sh.tap() == "skip" and sh.held and sh.model().show_stars, "a tap while it plays jumps to its end")
    check(sh.drain_events().map(func(x): return x.type) == ["burst"], "the burst's sound is not lost")
    check(sh.tap() == "next" and sh.index == 1 and not sh.held and sh.model().count_text == "2 / 2", "the next tap goes to the next card")
    check(sh.skip_all() == "done" and not sh.active(), "跳过 ends the queue")

# ---- a duplicate ----

func test_dupe():
    var tc: Dictionary = Content.read("tavern")
    var e := Showcase.entry(data, tc, "bruno", {"kind": "shards", "tier": "SR", "stars": 2, "shards": 20}, "tavern")
    check(e.gain == 20 and e.before == 0 and e.after == 20 and e.need == 40, "2★ duplicate: shards 0 → 20 of 40 (%s)" % [e])
    var up := Showcase.entry(data, tc, "bruno", {"kind": "star_up", "tier": "SR", "stars": 2, "shards": 0}, "tavern")
    check(up.before == 0 and up.after == 20 and up.need == 20, "1★ → 2★: the bar fills 0 → 20 of 20 (%s)" % [up])
    var u := Showcase.entry(data, tc, "bruno", {"kind": "universal", "tier": "SR", "stars": 5, "universal": 5}, "tavern")
    var sh = Showcase.new(sc)
    sh.start([e])
    check(sh.drain_events().map(func(x): return x.type) == ["slide"], "no charge for a duplicate")
    var m: Dictionary = sh.model()
    check(not m.new and not m.stamp and m.bar_n == 0 and not m.has("burst_age"), "no burst, the bar at its old value")
    play_out(sh)
    m = sh.model()
    check(m.stamp and m.fly == 1.0 and m.bar_n == 20 and m.line == "碎片 +20" and sh.held, "stamp, shards flown in, 碎片 +20")
    check(sh.drain_events().map(func(x): return x.type) == ["stamp", "shards"], "stamp and shards sounds")
    check(sh.total() < float(sc.new.SR.sec), "shorter than a new hero")
    sh.start([up])
    play_out(sh)
    check(sh.model().star_up and sh.text("star_up") % [int(up.gain), int(up.stars)] == "碎片 +20 · 升星 2★", "a star up says so")
    sh.start([u])
    check(sh.model().line == "SR 通用碎片 +5", "a full-star hero: universal shards")

# ---- first clear gifts ----

func test_gifts():
    var f = flow(fresh_dir("gifts"))
    win(f, "pine_01")
    check(not f.showing() and str(f.receipt.gift) == "", "1-1 gives no hero, no show")
    f.open_home()
    while f.intro_model().size() > 0 or f.intro_id != "":
        f._intro_end()
    win(f, "pine_02")
    check(f.overlay == "result" and f.receipt.gift == "penny" and f.showing(), "1-2 first clear: 佩妮's show over the result")
    check(f.profile.heroes.owned.has("penny") and TeamRules.slots(f.profile.team).has("penny"), "booked and in the team before the show")
    var m: Dictionary = f.show.model()
    check(m.entry.hero == "penny" and m.entry.tier == "SSR" and m.entry.cls == "祭祀" and m.entry.source == "gift" and m.source_text == "首通奖励",
        "the show: 佩妮, SSR, 祭祀, 首通奖励")
    check(f.profile.intros.has("hero:penny") and f.profile.intros[0] == "hero:penny" and not f.profile.intros.has("team"),
        "the guide is queued first and stands in for 新功能：编队 (%s)" % [f.profile.intros])
    var main: Vector2 = f.result_buttons().main.get_center()
    check(f.press(main, 0) == "show_skip" and f.showing() and f.show.held, "a press while it plays ends the card, not the result")
    for i in range(30):
        f.step()
    check(f.showing() and f.overlay == "result", "the card waits")
    check(f.press(main, 0) == "show_done" and not f.showing() and f.overlay == "result", "the next press closes the show, the result is there")
    check(f.result_buttons().main_kind == "home" and f.result_intro_text() == "回据点编队", "the result's main button: 回据点编队")
    # A replay of 1-2: no gift, no show.
    win(f, "pine_02")
    check(not f.showing() and str(f.receipt.gift) == "", "a 1-2 replay: no show")
    # The guide on home.
    f.open_home()
    var g: Dictionary = f.intro_model()
    check(g.id == "hero:penny" and g.text == "佩妮 加入了，去编队" and g.rect == f.layout("home_team"), "home: the guide points at 编队 (%s)" % [g.get("text", "")])
    check(f.press(center(f.ui.layout.home_team), 0) == "team" and f.overlay == "prepare", "编队 opens the formation")
    g = f.intro_model()
    var at := TeamRules.slots(f.draft).find("penny")
    check(at >= 0 and g.text == "佩妮 已在队伍里" and g.rect == BattleFlow.rect(f.ui.layout.prepare_slots[BattleFlow.SLOT_KEYS[at]]),
        "佩妮 is in the team: the guide shows her slot")
    f.press(g.rect.get_center(), 0)
    g = f.intro_model()
    check(g.text == "带上新英雄出战" and g.rect == f.layout("prepare_start"), "then 出战")
    check(f.press(g.rect.get_center(), 0) == "start" and f.overlay == "", "出战 starts the battle")
    check(f.intro_id == "" and not f.profile.intros.has("hero:penny"), "the guide is over")
    # 1-3, then 1-4: 尼克, his guide before 酒馆's.
    f.quit()
    win(f, "pine_03")
    f.open_home()
    while f.intro_id != "" or not f.intro_model().is_empty():
        f._intro_end()
    win(f, "pine_04")
    check(f.receipt.gift == "nick" and f.showing() and f.show.model().entry.tier == "SSR", "1-4: 尼克's show")
    check(f.profile.intros.find("hero:nick") >= 0 and f.profile.intros.find("hero:nick") < f.profile.intros.find("tavern"),
        "尼克's guide comes before 酒馆's (%s)" % [f.profile.intros])
    check(f.back() == "show_skip" and not f.showing() and f.overlay == "result", "device back skips the show, the result stays")
    check(f.result_intro_text() == "回据点编队", "回据点编队 again")

func test_guide_restart():
    var dir := fresh_dir("restart")
    var f = flow(dir)
    win(f, "pine_01")
    win(f, "pine_02")
    f.press(f.result_buttons().main.get_center(), 0)
    f.press(f.result_buttons().main.get_center(), 0)
    var g = flow(dir)
    g.open_home()
    check(g.intro_model().get("id", "") == "hero:penny", "a restart before the guide ran shows it")
    check(g.press(Vector2(360, 640), 0) == "intro_skip" and not g.profile.intros.has("hero:penny"), "a tap off the target skips it")
    var h = flow(dir)
    h.open_home()
    check(h.intro_model().get("id", "") != "hero:penny" and not h.profile.intros.has("hero:penny"), "never again after that")
    check(Profile.check(h.profile) == "", "the save passes the profile check (intros stays a list of strings)")

# ---- the formal tavern ----

# A flow whose profile has won 1-1 .. 1-4 (酒馆 open, the three gifts' heroes owned), no intros
# left, and tickets.
func tavern_flow(dir: String):
    var f = flow(dir)
    for id in ["pine_01", "pine_02", "pine_03", "pine_04"]:
        win(f, id)
        if f.show != null:
            f.show.skip_all()
    f.profile.intros = []
    f.team_hint = -1          # 1-4's new slot is not picked any more (编队 was opened since)
    f.profile.wallet[str(data.progression.recruit_tickets.ticket)] = 40
    f.save()
    f.open_home()
    check(f.open_tavern() and f.tavern == f.formal_tavern and f.tavern.showcase_on() == not Showcase.off, "the formal tavern, the show on (off under the test seam)")
    return f

func test_tavern():
    var f = tavern_flow(fresh_dir("tavern"))
    var t = f.tavern
    # Ten pull: nine 布鲁诺 and 阿斯特拉: only the new one plays, then the summary.
    t.source = scripted([9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 0])
    check(f.press(center(rc.layout.multi), 1) == "tavern:multi" and t.state == "reveal" and t.show != null, "ten pull: the show")
    check(t.show.queue.size() == 1 and t.show.current().hero == "astra" and t.show.model().tier_cfg.gate, "only the new hero: 阿斯特拉, UR, the gate")
    check(f.profile.intros.has("hero:astra"), "her guide is queued with the booked pull")
    f.advance(1.0)
    check(t.state == "reveal" and not t.show.held, "still playing at 1 s")
    check(f.press(Vector2(360, 640), 1) == "tavern:show_skip" and t.show.held, "a tap: to the end")
    f.advance(10.0)
    check(t.state == "reveal", "it waits for a tap")
    check(f.press(Vector2(360, 640), 1) == "tavern:show_done" and t.state == "summary", "then the summary")
    check(t.order_model().items.filter(func(it): return it.kind != "new").size() == 9, "nine duplicates in the summary")
    # The new card: 替换主将 puts her in, the guide goes.
    f.press(center(rc.layout.slots[9]), 1)
    check(t.state == "detail" and t.order_model().detail.hero == "astra", "her card from the summary")
    check(f.press(center(rc.layout.place.lead), 1) == "tavern:lead" and f.profile.team.lead == "astra", "替换主将")
    check(not f.profile.intros.has("hero:astra"), "placed by the player: no guide")
    f.press(center(rc.layout.ok), 1)
    # A single duplicate: the duplicate show, then back to the main screen.
    t.source = scripted([9999])
    check(f.press(center(rc.layout.single), 1) == "tavern:single" and t.state == "reveal" and not Showcase.is_new(t.show.current()), "a single duplicate: its show")
    var m: Dictionary = t.show.model()
    check(m.entry.hero == "bruno" and m.line == "碎片 +20", "布鲁诺 碎片 +20 (%s)" % [m.line])
    check(int(m.entry.after) == int(f.profile.heroes.owned.bruno.shards) or m.entry.kind == "star_up", "the bar ends where the profile is")
    f.advance(3.0)
    check(t.show.held, "played out")
    check(f.press(Vector2(360, 640), 1) == "tavern:show_done" and t.state == "main", "back to the main screen, no second card")
    var dev := FileAccess.file_exists("res://data/dev_tavern.json")
    if dev:
        var dc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/dev_tavern.json"))
        check(not dc.has("showcase"), "the dev test pool keeps its old timed frame")

func test_tavern_guide():
    var f = tavern_flow(fresh_dir("tavern_guide"))
    var t = f.tavern
    t.source = scripted([0])
    f.press(center(rc.layout.single), 1)
    check(t.show != null and t.show.current().hero == "astra", "single: 阿斯特拉's show")
    check(f.press(t.show.rect("skip").get_center(), 1) == "tavern:skip" and t.state == "detail", "跳过: straight to her card")
    check(f.press(center(rc.layout.place.later), 1) == "tavern:later" and t.state == "main" and f.profile.intros.has("hero:astra"), "稍后 keeps the guide")
    f.press(center(rc.layout.back), 1)
    check(f.overlay == "home", "home")
    var g: Dictionary = f.intro_model()
    check(g.get("text", "") == "阿斯特拉 加入了，去编队", "home: 阿斯特拉 加入了，去编队")
    f.press(g.rect.get_center(), 0)
    check(f.overlay == "prepare" and TeamRules.slots(f.draft).count(null) == 0 and not TeamRules.slots(f.draft).has("astra"), "a full team without her")
    g = f.intro_model()
    var right := BattleFlow.rect(f.ui.layout.prepare_slots.right)
    check(g.text == "先点要换下的位置" and g.rect == right, "first the slot to replace (%s)" % g.get("text", ""))
    check(f.press(g.rect.get_center(), 0) == "slot:2" and f.pick_slot == 2, "the slot is picked")
    g = f.intro_model()
    var k: int = f.selectable().find("astra")
    check(g.text == "再点 阿斯特拉" and g.rect == BattleFlow.rect(f.ui.layout.prepare_cards[k]), "then her card")
    check(f.press(g.rect.get_center(), 0) == "hero:astra" and TeamRules.slots(f.draft)[2] == "astra", "she takes the slot")
    g = f.intro_model()
    check(g.text == "带上新英雄出战", "then 出战")
    check(f.press(g.rect.get_center(), 0) == "start" and TeamRules.slots(f.profile.team).has("astra"), "出战 with her in the team")
    check(f.intro_id == "" and not f.profile.intros.has("hero:astra"), "the guide is over for good")

# ---- an install over 0.6.0 ----

func test_save_060():
    var dir := fresh_dir("save060")
    var raw := FileAccess.get_file_as_bytes("res://tests/fixtures/c122_profile_060.sav")
    check(raw.size() > 1000, "the 0.6.0 fixture is there")
    var w := FileAccess.open(dir.path_join("profile.sav"), FileAccess.WRITE)
    w.store_buffer(raw)
    w.close()
    var txt := raw.get_string_from_utf8()
    var want: Dictionary = Profile.normalize(JSON.parse_string(txt.substr(txt.find("\n") + 1)))
    check(int(want.schema) == Profile.SCHEMA, "0.6.0's schema is this build's (%s): nothing to convert" % want.schema)
    var f = flow(dir)
    check(f.save_notice == "", "opens without a notice (%s)" % f.save_notice)
    var p: Dictionary = f.profile
    for k in ["profile_id", "heroes", "wallet", "stages", "tavern", "team", "team_slots", "gear", "kit", "ledger"]:
        check(p.get(k) == want.get(k), "%s as 0.6.0 left it" % k)
    check(p.heroes.owned.keys().size() == 4 and int(p.wallet.blue) == 19 and p.stages.size() == 5, "four heroes, 19 tickets, five stages")
    check(int(p.heroes.owned.bruno.shards) == 20 and int(p.heroes.owned.penny.stars) == 3, "shards and stars kept")
    check(p.intros == want.intros and not p.intros.any(func(x): return str(x).begins_with("hero:")), "no guide for heroes it already had (%s)" % [p.intros])
    check(Profile.check(p) == "", "the profile check passes")
    # A pull on this build: 阿斯特拉 again is a duplicate (no new-hero show, no guide).
    f.open_home()
    while f.intro_id != "" or not f.intro_model().is_empty():
        f._intro_end()
    check(f.open_tavern(), "the tavern opens")
    var t = f.tavern
    t.source = scripted([0])
    f.press(center(rc.layout.single), 1)
    check(t.show != null and not Showcase.is_new(t.show.current()) and t.show.current().hero == "astra", "阿斯特拉 again: the duplicate show")
    check(not f.profile.intros.any(func(x): return str(x).begins_with("hero:")), "no guide for a duplicate")
    t.show.tap()
    f.press(Vector2(360, 640), 1)
    var g = flow(dir)
    var q: Dictionary = g.profile
    check(g.save_notice == "" and int(q.schema) == Profile.SCHEMA, "after a restart: no notice, same schema")
    check(int(q.wallet.blue) == 18 and int(q.heroes.owned.astra.stars) == 2 and q.stages == want.stages and q.team == want.team,
        "after a restart: one ticket spent, 阿斯特拉 2★, stages and team kept")
    check(q.heroes.owned.bruno == want.heroes.owned.bruno and q.heroes.owned.nick == want.heroes.owned.nick, "the other heroes untouched")
    check((q.tavern.orders as Array).size() == (want.tavern.orders as Array).size() + 1, "the tavern record grew by one order")

# ---- the show books nothing ----

# Same seed, show on and off: the same cards, pity, shards and tickets.
func test_rates_same():
    var bodies := []
    for off in [false, true]:
        Showcase.off = off
        var f = tavern_flow(fresh_dir("rates_%s" % off))
        var t = f.tavern
        var rng := RandomNumberGenerator.new()
        rng.seed = 122
        t.source = func(mx: int) -> int: return rng.randi_range(0, mx)
        var got := []
        for i in range(9):      # 40 tickets: three ten pulls and six single pulls
            t.state = "main"
            var r: String = t.pull(10 if i % 3 == 0 else 1)
            check(r == "pulled", "pull %d (%s, show off %s): %s" % [i, t.notice, off, r])
            t.skip()
            for it in t.order.items:
                got.append("%s:%s:%s" % [it.hero, it.tier, it.kind])
        var b: Dictionary = f.profile.duplicate(true)
        bodies.append({"got": got, "heroes": b.heroes, "wallet": b.wallet, "pity": b.tavern.pity, "universal": b.tavern.universal})
    Showcase.off = false
    check(bodies[0].got.size() == 36 and bodies[0].got == bodies[1].got, "same rolls, same cards with the show on and off (%d)" % bodies[0].got.size())
    for k in ["heroes", "wallet", "pity", "universal"]:
        check(bodies[0][k] == bodies[1][k], "%s the same with the show on and off" % k)

# ---- drawing ----

func test_view():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.save_dir = ""
    view.manual = true
    view.home_at_start = false
    view.settings_path = ROOT.path_join("view_settings.cfg")
    root.add_child(view)
    var f = view.flow
    win(f, "pine_01")
    win(f, "pine_02")
    check(f.showing(), "the view's flow plays the gift's show")
    var sv = view.show_view
    var seen := {}
    var n0: int = sv.drawn
    for i in range(int(float(sc.new.SSR.sec) * 60) + 10):
        view.tick(1.0 / 60.0)
        await process_frame
        for k in ["burst", "hero", "gate"]:
            if sv.last.get(k, false):
                seen[k] = true
        if sv.last.get("rays", 0) > 0:
            seen["rays"] = sv.last.rays
    check(sv.drawn > n0 + 60, "drawn every frame (%d)" % (sv.drawn - n0))
    check(seen.get("burst", false) and seen.get("hero", false) and seen.get("rays", 0) == int(sc.new.SSR.rays) and not seen.has("gate"),
        "SSR: burst, rays, the hero sprite, no gate (%s)" % [seen])
    check(sv.last.held and sv.last.texts.has("佩妮") and sv.last.texts.has("SSR") and sv.last.texts.has("祭祀"), "the end card names her: %s" % [sv.last.texts])
    await probe(view, "gift end card")
    view.press(Vector2(360, 640), 0)
    await process_frame
    check(not f.showing() and f.overlay == "result", "a tap closes it in the view")
    # The tavern through the view: a UR, a duplicate, a star up, a ten pull's summary.
    for id in ["pine_03", "pine_04"]:
        win(f, id)
        if f.show != null:
            f.show.skip_all()
    f.open_home()
    while f.intro_id != "" or not f.intro_model().is_empty():
        f._intro_end()
    f.profile.wallet[str(data.progression.recruit_tickets.ticket)] = 40
    f.open_tavern()
    var t = f.tavern
    t.source = scripted([0])
    view.press(center(rc.layout.single), 1)
    seen = {}
    while not t.show.held:
        view.tick(1.0 / 60.0)
        await process_frame
        if sv.last.get("gate", false):
            seen["gate"] = true
        if sv.last.get("burst", false) and sv.last.source_strip.has_area() and sv.last.texts.has("酒馆招募"):
            seen["strip_at_burst"] = sv.last.source_strip.size.x >= 120.0 and sv.last.source_strip.position.y <= 250.0
        if sv.last.get("rays", 0) > 0:
            seen["rays"] = sv.last.rays
    check(seen.get("gate", false) and seen.get("rays", 0) == int(sc.new.UR.rays), "UR: the gate and %d rays (%s)" % [int(sc.new.UR.rays), seen])
    check(seen.get("strip_at_burst", false), "UR: the source line has its dark strip while the light is behind it")
    check(sv.last.texts.has("阿斯特拉") and sv.last.texts.has("UR") and sv.last.texts.has("传说英雄降临"), "UR end card: %s" % [sv.last.texts])
    await probe(view, "UR end card")
    view.press(Vector2(360, 640), 1)
    view.press(center(rc.layout.place.later), 1)
    for k in [["star up", "碎片 +20 · 升星 2★"], ["shards", "碎片 +20"]]:
        t.source = scripted([9999])
        view.press(center(rc.layout.single), 1)
        while not t.show.held:
            view.tick(1.0 / 60.0)
            await process_frame
        check(not sv.last.new and sv.last.texts.has("已拥有") and sv.last.texts.has(k[1]), "duplicate (%s): 已拥有, %s (%s)" % [k[0], k[1], sv.last.texts])
        await probe(view, "duplicate " + k[0])
        view.press(Vector2(360, 640), 1)
        check(t.state == "main", "then the main screen")
    t.source = scripted([9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 5000], [0, 0, 0, 0, 0, 0, 0, 0, 0, 1])
    view.press(center(rc.layout.multi), 1)
    check(t.state == "summary", "ten duplicates: the summary")
    await probe(view, "ten pull summary")
    view.queue_free()
    await process_frame

# The layout probe over the next frame (texts inside the screen or their frame, none overlapping).
func probe(view, what: String):
    view.ui_probe = true
    await process_frame
    var bad: Array = UiProbe.inside(view, 18)
    check(bad.is_empty(), "%s: layout probe %s" % [what, bad])
    view.ui_probe = false
