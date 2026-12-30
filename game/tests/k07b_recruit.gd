extends SceneTree
# K07b (KES-C-35) headless tests for the formal tavern on the formal profile:
#  - tickets: Profile.settle books recruit_tickets (victory, first clear once per stage,
#    each stage star item held for the first time) into wallet.blue and the receipt;
#    defeats without a new star, replays of a run_id and trial runs book none;
#  - home's 酒馆 tab (KES-C-79; the map's 酒馆 before) opens the formal tavern (no dev label, no trial, no reset) on the live
#    profile; single and ten pulls spend the profile's tickets, too few refuse the whole
#    pull; pity (ten SR -> SSR, fifty without UR -> UR) and shards run on the formal
#    family; records; a failed write draws nothing;
#  - every booked pull is in profile.sav: a restarted game has the same tickets, heroes,
#    pity and records;
#  - a drawn hero is owned (no 试用 tag), 替换主将 puts it in the saved team, and the team
#    screen fields it in the next battle;
#  - no real money anywhere, no dev test file written by the formal tavern.
#   godot --headless --path game --script res://tests/k07b_recruit.gd
const Showcase = preload("res://src/meta/showcase.gd")   # KES-C-122 test seam
const Unlocks = preload("res://src/meta/unlocks.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Tavern = preload("res://src/meta/tavern.gd")
const TavernFlow = preload("res://src/meta/tavern_flow.gd")
const Profile = preload("res://src/meta/profile.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const TeamRules = preload("res://src/meta/team_rules.gd")
const ROOT := "user://k07b_test"
var failures := 0
var data: Dictionary
var rc: Dictionary         # recruit.json
var tk: Dictionary         # progression.json recruit_tickets
var save_cfg: Dictionary

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Showcase.off = true     # KES-C-122: the hero show and its 编队 guide are tests/c122_showcase.gd's subject
    Unlocks.all_open = true      # KES-C-80: every feature open, no intros (tests/c80_unlocks.gd checks the opening)
    run.call_deferred()

func run():
    data = Content.load_all()
    rc = TavernFlow.load_config()
    tk = data.progression.recruit_tickets
    save_cfg = SaveStore.load_config()
    test_earn()
    test_earn_flow()
    test_entry()
    test_pulls()
    test_pity_and_records()
    test_save_failed()
    test_field_drawn_hero()
    test_check()
    test_no_money()
    await test_view()
    wipe(ROOT)
    print("K07B_RECRUIT failures=%d" % failures)
    quit(1 if failures else 0)

# ---- helpers ----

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

func center(a: Array) -> Vector2:
    return Vector2(a[0] + a[2] * 0.5, a[1] + a[3] * 0.5)

# source for pulls: tier rolls (max 9999) from tier_rolls (the last one repeats), in-tier
# indices from idx (0 once idx runs out).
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

func flow(dir: String):
    return BattleFlow.new({}, {}, ROOT.path_join("settings.cfg"), dir)

# Shortcut win (as k06a_save.gd): hp and time decide the hp / time stars.
func win(f, hp := 300, ticks := 1500):   # 25 s: inside the 1-1 time star (30 s since KES-C-39)
    f.sim.team_hp = hp
    f.sim.tick_count = ticks
    f.sim._finish("victory", "clear")
    f.step()

# From any finished run to the formal tavern through the screens (KES-C-79: 回据点, the 酒馆 tab).
func to_tavern(f) -> String:
    if f.overlay != "result":
        f.quit()
    f.press(f.result_buttons().home.get_center(), 1)
    return f.press(center(f.ui.layout.home_tabs.tavern), 1)

func run_dict(stage: String, outcome: String, stars: Dictionary) -> Dictionary:
    return {"stage": stage, "outcome": outcome, "gold": 0, "xp": 0, "stars": stars, "drops": []}

# ---- tickets ----

func test_earn():
    var all3 := {"clear": true, "hp": true, "time": true}
    var b := Profile.fresh(data, save_cfg, "p-earn")
    var s := Profile.settle(b, "r1", run_dict("pine_01", "victory", all3), "twin", save_cfg, data)
    var first := int(tk.victory) + int(tk.first_clear) + 3 * int(tk.star)
    check(s.receipt.tickets == first and int(s.body.wallet.blue) == first, "first clear with three stars: %d tickets" % first)
    b = s.body
    s = Profile.settle(b, "r2", run_dict("pine_01", "victory", all3), "twin", save_cfg, data)
    check(s.receipt.tickets == int(tk.victory) and int(s.body.wallet.blue) == first + int(tk.victory), "replayed stage: victory tickets only")
    b = s.body
    var again := Profile.settle(b, "r2", run_dict("pine_01", "victory", all3), "twin", save_cfg, data)
    check(again.duplicate and again.body == b, "same run_id: no second payment")
    s = Profile.settle(b, "r3", run_dict("pine_02", "defeat", {"clear": false, "hp": false, "time": false}), "fuse", save_cfg, data)
    check(s.receipt.tickets == 0 and int(s.body.wallet.blue) == int(b.wallet.blue), "defeat without a new star: no tickets")
    b = s.body
    s = Profile.settle(b, "r4", run_dict("pine_02", "victory", {"clear": true, "hp": false, "time": false}), "fuse", save_cfg, data)
    check(s.receipt.tickets == int(tk.victory) + int(tk.first_clear) + int(tk.star), "1-2 first clear, one star")
    b = s.body
    s = Profile.settle(b, "r5", run_dict("pine_02", "victory", {"clear": true, "hp": true, "time": false}), "fuse", save_cfg, data)
    check(s.receipt.tickets == int(tk.victory) + int(tk.star), "a new hp star later pays its star tickets")
    check(s.receipt.first == "" and Profile.first_done(s.body, "pine_02"), "first clear paid once")
    var no_data := Profile.settle(Profile.fresh(data, save_cfg, "p-k06a"), "r6", run_dict("pine_01", "victory", all3), "twin", save_cfg)
    check(no_data.receipt.tickets == 0 and not no_data.body.wallet.has("blue"), "settle without content data books no tickets (K06a callers)")
    var no_reward := Profile.settle(Profile.fresh(data, save_cfg, "p-nr"), "r7", run_dict("pine_01", "victory", {}), "", save_cfg, data)
    var nr2 := Profile.settle(no_reward.body, "r8", run_dict("pine_01", "victory", {}), "", save_cfg, data)
    check(no_reward.receipt.tickets == int(tk.victory) + int(tk.first_clear) and nr2.receipt.tickets == int(tk.victory),
        "a stage without a badge still pays its first clear once")
    check(Profile.check(s.body) == "", "a body with tickets passes the profile check")

func test_earn_flow():
    var dir := fresh_dir("earn")
    var f = flow(dir)
    win(f)
    var m: Dictionary = f.result_model()
    var want := int(tk.victory) + int(tk.first_clear) + 3 * int(tk.star)
    check(m.outcome == "victory" and m.tickets == want and f.tickets() == want, "1-1 win: result shows %d tickets, profile holds them (%d)" % [want, m.tickets])
    check(f.text("tickets_gain") % m.tickets == "招募券 +%d" % want, "result line text")
    f.retry()
    f.quit()
    check(f.result_model().tickets == 0 and f.tickets() == want, "quitting a run books no tickets")
    var g = flow(dir)
    check(g.tickets() == want and g.save_notice == "", "tickets survive a restart")
    # A dev trial run books nothing, tickets included.
    g.quit()
    g.press(g.result_buttons().home.get_center(), 1)
    if g.dev_tavern_available():
        g.press(center(g.ui.layout.home_settings), 1)
        g.press(center(g.ui.layout.settings_buttons.dev), 1)
        g.press(center(g.dev_tavern.cfg.layout.trial), 1)
        check(g.trial, "dev trial started")
        win(g)
        check(g.result_model().tickets == 0 and g.tickets() == want, "trial win books no tickets")

# ---- entry ----

func test_entry():
    var f = flow(fresh_dir("entry"))
    check(to_tavern(f) == "tavern" and f.overlay == "tavern" and f.tavern == f.formal_tavern, "酒馆 opens the formal tavern")
    var t = f.tavern
    var m: Dictionary = t.main_model()
    check(m.label == "" and m.buttons == ["single", "multi", "records", "back"], "no dev label, no trial or reset")
    check(m.tabs.size() == 1 and m.tabs[0].name == "常驻招募 · 第 1 期" and m.tickets == "招募券 0", "one standing pool, the profile's tickets")
    check(m.heroes.map(func(h): return h.hero) == ["astra", "penny", "nick", "bruno"] and m.heroes[3].line == "1★ 碎片 0/20"
        and m.heroes[0].line == "未拥有", "pool heroes with the profile's stars")
    check(m.odds == "下一抽　SR 80% · SSR 18% · UR 2%" and m.worst == "最多 50 抽必出 UR · 10 抽必出 SSR 以上", "rates and worst case")
    check(not m.can_single and t.press(center(rc.layout.single)) == "tickets" and t.notice == "招募券不足 1 张，未扣券",
        "no tickets: refused, nothing deducted")
    check(m.pity.map(func(p): return [p.n, p.max]) == [[0, 50], [0, 10]] and m.heroes[3].stars == 1 and m.heroes[3].shard_text == "0/20",
        "pity counters as progress, stars and shards per hero (KES-C-79)")
    f.press(center(rc.layout.back), 1)
    check(f.overlay == "home", "返回 goes back home")
    f.press(center(f.ui.layout.home_tabs.tavern), 1)
    check(f.back() == "back" and f.overlay == "home", "device back leaves the tavern")
    check(not FileAccess.file_exists(ROOT.path_join("entry/dev_tavern.sav")), "the formal tavern writes no test profile")

# ---- pulls ----

func test_pulls():
    var dir := fresh_dir("pulls")
    var f = flow(dir)
    win(f)                                   # 17 tickets
    var have: int = f.tickets()
    check(to_tavern(f) == "tavern" and f.tavern.main_model().tickets == "招募券 %d" % have, "tickets from the battle are in the tavern")
    var t = f.tavern
    t.source = scripted([0])                 # UR astra
    check(f.press(center(rc.layout.single), 1) == "tavern:single" and t.state == "reveal", "single pull plays the reveal")
    check(f.profile.heroes.owned.has("astra") and f.tickets() == have - 1 and f.profile.tavern.orders.size() == 1,
        "booked into the formal profile before the reveal")
    check(not f.profile.heroes.loans.has("astra") and f.roster.status("astra") == "owned", "astra owned, trial loan gone")
    f.advance(3.0)
    check(t.state == "detail" and t.order_model().detail.kind == "new", "the flow's clock ends the reveal")
    check(f.press(center(rc.layout.place.later), 1) == "tavern:later" and t.state == "main", "稍后")
    # Ten pull: nine bruno copies (shards, star ups), then nick by the SSR pity.
    t.source = scripted([9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 5000], [0, 0, 0, 0, 0, 0, 0, 0, 0, 1])
    check(f.press(center(rc.layout.multi), 1) == "tavern:multi" and f.tickets() == have - 11, "ten pull takes ten tickets")
    check(t.order_model().highlight.hero == "nick", "the new card plays first")
    t.skip()
    var items: Array = t.order_model().items
    check(t.state == "summary" and items.size() == 10, "ten slots")
    check(items[0].kind_text == "升星 2★" and items[1].kind_text == "碎片 +20" and items[8].line == "4★ 碎片 60/80"
        and items[9].tier == "SSR" and items[9].hero == "nick", "shards and star ups, SSR on the tenth by pity")
    check(int(f.profile.heroes.owned.bruno.stars) == 4 and int(f.profile.heroes.owned.bruno.shards) == 60, "bruno 4★ 60/80 in the profile")
    t.press(center(rc.layout.ok))
    check(f.tickets() == have - 11 and f.tickets() < 10 and t.press(center(rc.layout.multi)) == "tickets"
        and t.notice == "招募券不足 10 张，未扣券" and f.tickets() == have - 11, "too few for ten: whole pull refused")
    var booked: Dictionary = f.profile.duplicate(true)
    # Restart: the formal profile on disk holds every pull.
    var g = flow(dir)
    check(g.tickets() == have - 11 and g.profile.heroes.owned == booked.heroes.owned and g.profile.tavern == booked.tavern,
        "restart: tickets, heroes, pity and records from profile.sav")
    check(g.save_notice == "" and Profile.check(g.profile) == "", "the saved profile with the tavern section is valid")
    check(to_tavern(g) == "tavern" and g.tavern.record_count() == 11 and g.tavern.records()[0].line == "常驻招募 第 1 期 · 十连第 10 抽 · 尼克 SSR · 新卡",
        "records after a restart")
    check(pair(Tavern.counts(g.profile, "standard")) == [0, 10], "pity counters kept: ten draws since the UR")
    check(not FileAccess.file_exists(dir.path_join("dev_tavern.sav")), "no test profile written")

func pair(c: Dictionary) -> Array:
    return [int(c.miss_high), int(c.miss_ur)]

func test_pity_and_records():
    var f = flow("")
    f.profile.wallet.blue = 60
    to_tavern(f)
    var t = f.tavern
    t.source = scripted([9999])              # never lucky: only the pity gives SSR and UR
    for i in range(5):
        check(t.press(center(rc.layout.multi)) == "multi", "ten pull %d" % (i + 1))
        t.skip()
        t.state = "main"
    var last: Dictionary = t.order.items[9]
    check(last.tier == "UR" and last.hero == "astra" and last.kind == "new", "50th draw is the UR pity")
    var ssr := 0
    for o in f.profile.tavern.orders:
        ssr += o.items.filter(func(x): return x.tier == "SSR").size()
    check(ssr == 4, "SSR on draws 10, 20, 30, 40 (%d)" % ssr)
    check(pair(Tavern.counts(f.profile, "standard")) == [0, 0] and f.tickets() == 10, "counters reset by the UR")
    check(t.record_count() == 50 and t.records(12).size() == 12 and t.records(12)[0].hero == "astra", "records newest first")
    check(t.press(center(rc.layout.records)) == "records" and t.state == "records" and t.press(center(rc.layout.back)) == "back",
        "records screen opens and closes")
    var u = f.tavern.main_model()
    check(u.worst == "最多 50 抽必出 UR · 10 抽必出 SSR 以上", "worst case restarts after the UR")

func test_save_failed():
    var dir := fresh_dir("fail")
    var f = flow(dir)
    win(f)
    to_tavern(f)
    var before: Dictionary = f.profile.duplicate(true)
    f.store.fault = "write_fail"
    f.tavern.source = scripted([0])
    check(f.tavern.press(center(rc.layout.single)) == "save_failed" and f.tavern.notice == "保存失败，未抽取", "a failed write: no pull")
    check(f.profile == before and f.tavern.body.tavern.orders.is_empty() and f.tavern.state == "main", "profile and tavern unchanged")
    f.store.fault = ""
    check(f.tavern.press(center(rc.layout.single)) == "single" and f.profile.heroes.owned.has("astra"), "works again once writing works")

# ---- drawn heroes join the team ----

func test_field_drawn_hero():
    var dir := fresh_dir("field")
    var f = flow(dir)
    win(f)
    to_tavern(f)
    var t = f.tavern
    t.source = scripted([0])
    t.press(center(rc.layout.single))
    t.skip()
    check(f.press(center(rc.layout.place.lead), 1) == "tavern:lead" and f.roster.team.lead == "astra"
        and f.profile.team.lead == "astra", "替换主将: astra leads the formal team")
    check(flow(dir).profile.team.lead == "astra", "the new team is saved")
    f.press(center(rc.layout.back), 1)
    f.press(center(f.ui.layout.home_chapter), 1)
    f.press(f.map_model()[0].rect.get_center(), 1)
    check(f.press(center(f.ui.layout.map_go), 1) == "stage:pine_01" and f.sim.team.lead == "astra" and not f.trial,
        "the next battle fields astra")
    var lead: Dictionary = f.avatars().filter(func(a): return a.hero == "astra")[0]
    check(not lead.loan, "astra shows no 试用 tag: owned")
    for i in range(300):
        f.step()
    check(f.sim.outcome == "" and f.sim.heroes.any(func(h): return h.stats.id == "astra"), "astra fights in the battle")
    # Team screen: on a fresh profile astra is not in the team. Draw her, 稍后, then put her
    # in through 换队.
    var g = flow(fresh_dir("field_team"))
    win(g)
    to_tavern(g)
    g.tavern.source = scripted([0])
    g.tavern.press(center(rc.layout.single))
    g.tavern.skip()
    check(g.press(center(rc.layout.place.later), 1) == "tavern:later" and g.roster.team.lead == "bruno"
        and not TeamRules.slots(g.roster.team).has("astra"), "astra drawn, 稍后: team unchanged")
    g.press(center(rc.layout.back), 1)
    check(g.overlay == "home" and g.press(center(g.ui.layout.home_team), 1) == "team", "编队 opens")
    var card: Dictionary = g.prepare_model().cards.filter(func(c): return c.hero == "astra")[0]
    check(not card.loan, "astra's card shows no 试用 tag")
    g.tap_slot(0)
    check(g.tap_hero("astra") == "hero:astra", "astra into the lead slot")
    check(g.start_team() == "start" and g.sim.team.lead == "astra" and g.profile.team.lead == "astra", "the team screen fields the drawn hero")
    win(g)
    check(g.result_model().outcome == "victory" and g.receipt.stage == "pine_02", "the run with astra is booked (编队's 出战: home's next stage, 1-2)")

# ---- checks ----

func test_check():
    var b := Tavern.with_state(Profile.fresh(data, save_cfg, "p-c"))
    check(Profile.check(b) == "", "empty tavern section is valid")
    var bad: Dictionary = b.duplicate(true)
    bad.tavern.pity = {"standard": {"miss_high": -1, "miss_ur": 0}}
    check(Profile.check(bad) == "tavern.pity.standard", "bad pity is a damaged profile")
    bad = b.duplicate(true)
    bad.tavern = "x"
    check(Profile.check(bad) == "tavern", "bad tavern section is a damaged profile")
    var plain := Profile.fresh(data, save_cfg, "p-d")
    check(not plain.has("tavern") and Profile.check(plain) == "", "a profile that never pulled has no tavern section")

func test_no_money():
    var money := ["¥", "￥", "元", "充值", "购买", "付费", "支付", "价格", "人民币", "商城", "商店"]
    var hits: Array = []
    for src in [BattleFlow.load_ui().text, rc.text]:
        for k in src:
            for m in money:
                if str(src[k]).contains(m):
                    hits.append(k)
    check(hits.is_empty(), "no money words in the game or tavern text: %s" % [hits])
    for k in rc.layout:
        check(not (k.contains("buy") or k.contains("shop") or k.contains("pay") or k.contains("price") or k.contains("store")),
            "no purchase layout " + k)
    for k in BattleFlow.load_ui().layout:
        check(not (k.contains("buy") or k.contains("shop") or k.contains("pay") or k.contains("price") or k.contains("store")),
            "no purchase layout in ui.json " + k)

# ---- drawing ----

func test_view():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.save_dir = ""
    view.manual = true
    view.home_at_start = false   # KES-C-48: straight into 1-1
    view.settings_path = ROOT.path_join("view_settings.cfg")
    root.add_child(view)
    var f = view.flow
    win(f)
    var n: int = view.draw_count
    await process_frame
    check(view.draw_count > n, "result with tickets drawn")
    view.press(f.result_buttons().home.get_center(), 1)
    view.press(center(f.ui.layout.home_tabs.tavern), 1)
    check(f.overlay == "tavern" and f.tavern == f.formal_tavern, "view opens the formal tavern")
    var t = f.tavern
    t.source = scripted([0, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 200])
    var steps := [
        func(): pass,
        func(): view.press(center(rc.layout.single), 1),
        func(): view.tick(1.0),
        func(): view.press(center(rc.layout.skip), 1),
        func(): view.press(center(rc.layout.place.later), 1),
        func(): view.press(center(rc.layout.multi), 1),
        func(): view.press(center(rc.layout.skip), 1),
        func(): view.press(center(rc.layout.slots[0]), 1),
        func(): view.press(center(rc.layout.ok), 1),
        func(): view.press(center(rc.layout.ok), 1),
        func(): view.press(center(rc.layout.records), 1),
    ]
    var states: Array = []
    for s in steps:
        s.call()
        n = view.draw_count
        await process_frame
        check(view.draw_count > n and view.layer_log.has("overlay"), "formal tavern frame drawn in state " + t.state)
        states.append(t.state)
    check(states.has("reveal") and states.has("summary") and states.has("detail") and states.has("records"),
        "every formal tavern screen drawn: %s" % [states])
    view.press(center(rc.layout.back), 1)
    view.press(center(rc.layout.back), 1)
    check(f.overlay == "home", "tavern back returns home")
    await process_frame
    view.free()
