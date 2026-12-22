extends SceneTree
# K07 headless tests for the dev tavern (docs/04, docs/08 REC-01..04):
#  - reference: every pick, batch and duplicate case that tools/verify.py writes to
#    tests/fixtures/rec_reference.json comes out the same from src/meta/tavern.gd, both as
#    one multi pull and as single pulls;
#  - REC-01 pity order, REC-02 batch counters and ten singles = one ten pull, REC-03 pools
#    and families, version change, gifts, skipped reveal, too few tickets, REC-04 twelve
#    copies of one hero;
#  - the dev tavern screens driven by screen presses: pool tabs, single / ten pull, reveal
#    timing and skip, slots, records, 替换主将 / 放入援军 / 稍后, reset with confirm, trial run;
#  - the test profile is its own file: the formal profile.sav keeps its bytes through
#    reset, pulls, placement and a trial run; nothing offers real money; without the dev
#    script (formal build) the map has no 测试池 entry (the formal 酒馆 stays, K07b:
#    tests/k07b_recruit.gd).
#   godot --headless --path game --script res://tests/k07_tavern.gd
const Unlocks = preload("res://src/meta/unlocks.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Tavern = preload("res://src/meta/tavern.gd")
const Profile = preload("res://src/meta/profile.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const DevTavern = preload("res://src/dev/dev_tavern.gd")
const ROOT := "user://k07_test"
const FIXTURE := "res://tests/fixtures/rec_reference.json"
var failures := 0
var data: Dictionary
var t: Dictionary          # tavern.json
var dev: Dictionary        # dev_tavern.json
var save_cfg: Dictionary

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Unlocks.all_open = true      # KES-C-80: every feature open, no intros (tests/c80_unlocks.gd checks the opening)
    run.call_deferred()

func run():
    data = Content.load_all()
    t = Content.read("tavern")
    dev = DevTavern.dev_config()
    save_cfg = SaveStore.load_config()
    test_reference()
    test_rec01()
    test_rec02()
    test_rec03_pools()
    test_rec03_gift()
    test_rec03_tickets()
    test_rec03_skip()
    test_rec04()
    test_place()
    test_screens()
    test_records()
    test_reset()
    test_damaged_test_profile()
    test_isolated_and_trial()
    test_no_money()
    test_stripped()
    await test_view()
    wipe(ROOT)
    print("K07_TAVERN failures=%d" % failures)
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

# source for Tavern.pull: tier rolls (max 9999) from tier_rolls, in-tier indices from idx
# (0 once idx runs out).
func scripted(tier_rolls: Array, idx: Array = []) -> Callable:
    var st := {"t": 0, "h": 0}
    return func(mx: int) -> int:
        if mx == 9999:
            var r: int = tier_rolls[st.t]
            st.t += 1
            return r
        var k: int = idx[st.h] if st.h < idx.size() else 0
        st.h += 1
        return mini(k, mx)

func pool(i := 0) -> Dictionary:
    return dev.pools[i]

# A dev test body with tickets and a pity state for pool family fam.
func body(blue := 100, gold := 100, fam := "", c: Array = [0, 0]) -> Dictionary:
    var b := Tavern.with_state(Profile.fresh(data, save_cfg, "p-test"))
    b.wallet.blue = blue
    b.wallet.gold = gold
    if fam != "":
        b.tavern.pity[fam] = {"miss_high": c[0], "miss_ur": c[1]}
    return b

func cnt(a: Array) -> Dictionary:
    return {"miss_high": a[0], "miss_ur": a[1]}

func pair(c: Dictionary) -> Array:
    return [int(c.miss_high), int(c.miss_ur)]

func tiers_of(o: Dictionary) -> Array:
    return o.items.map(func(x): return x.tier)

func new_dev(dir: String):
    return DevTavern.new(data, dir, t, save_cfg)

# ---- reference (tools/verify.py) ----

func test_reference():
    var ref = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
    check(ref is Dictionary and ref.picks.size() >= 300 and ref.batches.size() >= 10, "reference fixture loads")
    if not ref is Dictionary:
        return
    var bad := 0
    for c in ref.picks:
        var p := Tavern.pick(cnt(c.state), int(c.roll), t)
        if p.tier != c.tier or [p.miss_high, p.miss_ur] != [int(c.after[0]), int(c.after[1])]:
            bad += 1
            if bad <= 3:
                printerr("pick ", c, " -> ", p)
    check(bad == 0, "pick matches verify.py on %d cases" % ref.picks.size())
    var bad_multi := 0
    var bad_single := 0
    var draws := 0
    for c in ref.batches:
        var rolls: Array = c.rolls
        draws += rolls.size()
        var want: Array = c.tiers
        var after := [int(c.after[0]), int(c.after[1])]
        var b := body(rolls.size(), 0, "dev_blue", c.state)
        var r := Tavern.pull(b, pool(), rolls.size(), "o", scripted(rolls), t, {"orders": 500, "placed": 500})
        if not r.ok or tiers_of(r.order) != want or pair(Tavern.counts(r.body, "dev_blue")) != after:
            bad_multi += 1
        # The same rolls as single pulls.
        var s := b
        var got: Array = []
        var src := scripted(rolls)
        for i in range(rolls.size()):
            var one := Tavern.pull(s, pool(), 1, "s%d" % i, src, t, {"orders": 500, "placed": 500})
            s = one.body
            got.append(one.order.items[0].tier)
        if got != want or pair(Tavern.counts(s, "dev_blue")) != after:
            bad_single += 1
    check(bad_multi == 0, "multi pull matches verify.py multi() on %d batches" % ref.batches.size())
    check(bad_single == 0, "single pulls match verify.py multi() on the same rolls")
    var h := {}
    var univ := 0
    var gbad := 0
    for g in ref.grants:
        var x := Tavern.grant(h, t)
        univ += int(x.universal)
        h = {"stars": x.stars, "shards": x.shards}
        if [x.stars, x.shards, univ] != [int(g[0]), int(g[1]), int(g[2])]:
            gbad += 1
    check(gbad == 0, "grant matches verify.py grant() over %d copies" % ref.grants.size())
    print("K07_REFERENCE picks=%d batches=%d draws=%d grants=%d" % [ref.picks.size(), ref.batches.size(), draws, ref.grants.size()])

# ---- REC-01 ----

func test_rec01():
    check(Tavern.pick(cnt([9, 3]), 9999, t).tier == "SSR", "REC-01: nine SR in a row, roll 9999 -> SSR")
    check(Tavern.pick(cnt([2, 49]), 9999, t).tier == "UR", "REC-01: 49 without UR, roll 9999 -> UR")
    check(Tavern.pick(cnt([9, 49]), 9999, t).tier == "UR", "REC-01: both pities at once -> UR first")
    check(Tavern.pick(cnt([9, 3]), 199, t).tier == "UR", "SSR pity still lets a UR roll win")
    check(pair(Tavern.pick(cnt([9, 3]), 9999, t)) == [0, 4] and pair(Tavern.pick(cnt([2, 49]), 9999, t)) == [0, 0],
        "counters after SSR and UR")
    check(pair(Tavern.pick(cnt([2, 3]), 9999, t)) == [3, 4], "SR adds one to both")
    # Whole roll range: base rates, the SSR pity row and the UR pity row of docs/04.
    for row in [[[0, 0], {"SR": 8000, "SSR": 1800, "UR": 200}], [[9, 9], {"SR": 0, "SSR": 9800, "UR": 200}],
            [[0, 49], {"SR": 0, "SSR": 0, "UR": 10000}]]:
        var n := {"SR": 0, "SSR": 0, "UR": 0}
        for roll in range(10000):
            n[Tavern.pick(cnt(row[0]), roll, t).tier] += 1
        check(n == row[1], "rates over all rolls at %s" % [row[0]])
        check(Tavern.next_odds(cnt(row[0]), t) == row[1], "shown next draw rates at %s" % [row[0]])
    var per := Tavern.hero_odds(pool(), cnt([0, 0]), t)
    check(per == {"bruno": 8000.0, "penny": 900.0, "nick": 900.0, "astra": 200.0}, "per hero chance splits a tier evenly")
    check(Tavern.worst_case(cnt([0, 0]), t) == {"UR": 50, "SSR_plus": 10}, "worst case from zero: 50 / 10")
    check(Tavern.worst_case(cnt([9, 49]), t) == {"UR": 1, "SSR_plus": 1}, "worst case at both pities: next draw")
    check(Tavern.worst_case(cnt([3, 45]), t) == {"UR": 5, "SSR_plus": 5}, "UR pity caps the SSR worst case")

# ---- REC-02 ----

func test_rec02():
    var rolls: Array = []
    rolls.resize(10)
    rolls.fill(9999)
    var b := body(100, 0, "dev_blue", [8, 48])
    var r := Tavern.pull(b, pool(), 10, "ten", scripted(rolls), t)
    check(r.ok and r.order.items[1].tier == "UR", "REC-02: second draw of the ten is the UR")
    check(tiers_of(r.order) == ["SR", "UR", "SR", "SR", "SR", "SR", "SR", "SR", "SR", "SR"], "REC-02: tiers in draw order")
    check(pair(Tavern.counts(r.body, "dev_blue")) == [8, 8] and pair(r.order.after) == [8, 8], "REC-02: counters end at (8,8)")
    check(r.body.wallet.blue == 90 and b.wallet.blue == 100, "ten tickets taken from the copy, input untouched")
    # The same input as ten singles: same cards, same counters, same heroes and shards.
    var s := b
    var src := scripted(rolls)
    var got: Array = []
    for i in range(10):
        var one := Tavern.pull(s, pool(), 1, "one%d" % i, src, t)
        s = one.body
        got.append([one.order.items[0].tier, one.order.items[0].hero, one.order.items[0].kind])
    var ten: Array = r.order.items.map(func(x): return [x.tier, x.hero, x.kind])
    check(got == ten, "REC-02: ten singles give the ten pull's cards")
    check(s.heroes == r.body.heroes and s.wallet == r.body.wallet and s.tavern.pity == r.body.tavern.pity
        and s.tavern.universal == r.body.tavern.universal, "REC-02: ten singles end in the same state")
    # A pity reached in the middle of a batch keeps counting (verify.py test_pity).
    var fifty: Array = []
    fifty.resize(50)
    fifty.fill(9999)
    var f := Tavern.pull(body(50), pool(), 50, "fifty", scripted(fifty), t)
    var want: Array = []
    for k in range(4):
        want.append_array(["SR", "SR", "SR", "SR", "SR", "SR", "SR", "SR", "SR", "SSR"])
    want.append_array(["SR", "SR", "SR", "SR", "SR", "SR", "SR", "SR", "SR", "UR"])
    check(tiers_of(f.order) == want, "50 draws of 9999: SSR every tenth, UR on the fiftieth")

# ---- REC-03 ----

func test_rec03_pools():
    var b := body()
    var r := Tavern.pull(b, pool(0), 10, "blue", scripted([9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 2500]), t)
    check(pair(Tavern.counts(r.body, "dev_blue")) == [0, 10] and pair(Tavern.counts(r.body, "dev_gold")) == [0, 0],
        "blue pulls leave the gold counters at zero")
    var g := Tavern.pull(r.body, pool(1), 1, "gold", scripted([9999]), t)
    check(pair(Tavern.counts(g.body, "dev_gold")) == [1, 1] and pair(Tavern.counts(g.body, "dev_blue")) == [0, 10],
        "gold pull counts on its own family only")
    check(g.body.wallet.gold == 99 and g.body.wallet.blue == 90, "each pool takes its own ticket")
    # Next period of the same family carries the counters; the record keeps the version.
    var next: Dictionary = pool(0).duplicate(true)
    next.version = 2
    var v := Tavern.pull(g.body, next, 1, "v2", scripted([9999]), t)
    check(pair(v.order.before) == [0, 10] and pair(v.order.after) == [1, 11], "REC-03: new version inherits the family counters")
    check(v.order.version == 2 and v.body.tavern.orders[0].version == 1, "records keep each order's pool version")
    # Another family starts from zero.
    var other: Dictionary = pool(0).duplicate(true)
    other.family = "dev_other"
    check(pair(Tavern.pull(v.body, other, 1, "o", scripted([9999]), t).order.before) == [0, 0], "a new family counts from zero")

func test_rec03_gift():
    var b := body(100, 100, "dev_blue", [4, 20])
    var x := Tavern.gift(b, "astra", "UR", t)
    check(x.grant.kind == "new" and x.body.heroes.owned.astra.stars == 1 and not x.body.heroes.loans.has("astra"),
        "gift books a new hero and clears its loan")
    check(x.body.tavern.pity == b.tavern.pity and x.body.wallet == b.wallet, "REC-03: a gift changes neither counters nor tickets")
    var y := Tavern.gift(x.body, "astra", "UR", t)
    check(y.grant.kind == "star_up" and y.body.heroes.owned.astra.stars == 2 and y.body.tavern.pity == b.tavern.pity,
        "a duplicate gift converts to shards, counters unchanged")

func test_rec03_tickets():
    var b := body(9, 0)
    var r := Tavern.pull(b, pool(0), 10, "ten", scripted([0]), t)
    check(not r.ok and r.code == "tickets" and r.body == b and r.need == 10 and r.have == 9, "REC-03: nine tickets refuse a ten pull")
    check(Tavern.pull(body(100, 0), pool(1), 1, "g", scripted([0]), t).code == "tickets", "no gold ticket refuses a gold single")
    # Through the screen, with the file: nothing deducted, nothing drawn, nothing written.
    var dir := fresh_dir("tickets")
    var d = new_dev(dir)
    d.body.wallet.blue = 9
    d.store.commit(d.body)
    d.open()
    var rev := int(d.body.rev)
    var bytes := FileAccess.get_file_as_bytes(d.store.main_path())
    check(d.press(center(dev.layout.multi)) == "tickets", "ten pull press refused")
    check(d.body.wallet.blue == 9 and d.body.tavern.orders.is_empty() and int(d.body.rev) == rev, "zero tickets taken, no order")
    check(FileAccess.get_file_as_bytes(d.store.main_path()) == bytes, "the test profile file is not rewritten")
    check(d.notice == "蓝券不足 10 张，未扣券" and d.main_model().notice == d.notice and not d.main_model().can_multi,
        "the reason is shown and the ten pull is greyed out")
    check(d.state == "main" and d.main_model().can_single, "a single pull is still possible")

func test_rec03_skip():
    var dir := fresh_dir("skip")
    var d = new_dev(dir)
    d.source = scripted([9999, 0, 9999, 9999, 2000, 9999, 9999, 9999, 9999, 9999], [0, 0, 0, 0, 1])
    check(d.press(center(dev.layout.multi)) == "multi" and d.state == "reveal", "ten pull opens the reveal")
    check(d.order_model().highlight.hero == "astra", "the best new card plays first")
    var booked: Dictionary = d.body.duplicate(true)
    check(booked.tavern.orders.size() == 1 and booked.wallet.blue == 90, "cards are booked before the reveal plays")
    check(d.press(center(dev.layout.single)) == "blocked", "no pull while the reveal plays")
    check(d.press(center(dev.layout.skip)) == "skip" and d.state == "summary", "skip goes straight to all ten")
    check(d.order_model().items.size() == 10 and d.body == booked, "REC-03: skipping keeps every card, nothing redrawn")
    # Leaving and opening the test profile again: the same ten cards, no extra draw.
    var again = new_dev(dir)
    check(again.body.tavern.orders == booked.tavern.orders and again.body.heroes == booked.heroes
        and again.body.wallet == booked.wallet, "reopened test profile holds the same order")
    var replay := Tavern.pull(again.body, pool(), 10, str(booked.tavern.orders[0].order), scripted([0]), t)
    check(replay.duplicate and replay.body == again.body and replay.order == booked.tavern.orders[0], "replaying the order ID draws nothing")
    check(again.record_count() == 10, "ten recruitment lines recorded")
    # Device back during a reveal skips it, also without losing the card.
    var e = new_dev(fresh_dir("skip_back"))
    e.source = scripted([0])
    e.press(center(dev.layout.single))
    check(e.state == "reveal" and e.back() == "skip" and e.state == "detail" and e.body.heroes.owned.astra.stars == 1,
        "back skips a single UR reveal to its card")

# ---- REC-04 ----

func test_rec04():
    var b := body(12)
    var stars: Array = []
    var kinds: Array = []
    for i in range(12):
        var r := Tavern.pull(b, pool(), 1, "a%d" % i, scripted([0]), t)   # roll 0: UR, astra
        b = r.body
        stars.append(int(b.heroes.owned.astra.stars))
        kinds.append(r.order.items[0].kind)
    check(stars == [1, 2, 2, 3, 3, 3, 4, 4, 4, 4, 5, 5], "REC-04: stars after each copy, five at the 11th")
    check(kinds[0] == "new" and kinds[10] == "star_up" and kinds[11] == "universal", "REC-04: new, ..., star up, universal")
    check(int(b.heroes.owned.astra.shards) == 0 and int(b.tavern.universal.UR) == 5 and int(b.tavern.universal.SR) == 0,
        "REC-04: 12th copy gives 5 UR universal shards, no shards left over")
    check(kinds.count("star_up") == 4 and kinds.count("shards") == 6, "four rank ups use 200 shards from ten copies")

# ---- placement ----

func test_place():
    var team := {"lead": "bruno", "aids": ["penny", "nick"]}
    check(Tavern.place(team, "astra", "lead") == {"lead": "astra", "aids": ["penny", "nick"]}, "new lead replaces the lead")
    check(Tavern.place(team, "nick", "lead") == {"lead": "nick", "aids": ["penny", "bruno"]}, "an aid made lead swaps places")
    check(Tavern.place(team, "astra", "aid") == {"lead": "bruno", "aids": ["penny", "astra"]}, "aid replaces the right aid")
    check(Tavern.place({"lead": "bruno", "aids": [null, "nick"]}, "astra", "aid") == {"lead": "bruno", "aids": ["astra", "nick"]},
        "aid fills an empty slot first")
    check(Tavern.place(team, "penny", "aid") == team and Tavern.place(team, "bruno", "lead") == team, "already there: unchanged")
    var d = new_dev(fresh_dir("place"))
    d.source = scripted([0])
    d.press(center(dev.layout.single))
    d.skip()
    check(d.state == "detail" and d.order_model().detail.kind == "new", "a new card offers placement")
    check(d.press(center(dev.layout.place.lead)) == "lead" and d.body.team.lead == "astra" and d.state == "main",
        "替换主将 puts astra in the lead")
    check(d.store.open_profile(data, func(): return "x").body.team.lead == "astra", "the test team is saved")
    d.source = scripted([200, 9999], [1])
    d.press(center(dev.layout.single))       # SSR nick (index 1), new
    d.skip()
    check(d.order_model().detail.hero == "nick", "second card: nick")
    check(d.press(center(dev.layout.place.aid)) == "same" and d.body.team.aids == ["penny", "nick"], "nick already an aid: unchanged")
    check(d.press(center(dev.layout.place.later)) == "later" and d.state == "main", "稍后 closes the card")
    d.source = scripted([0])
    d.press(center(dev.layout.single))       # astra again: duplicate, no placement buttons
    check(d.state == "detail" and d.order_model().detail.kind == "star_up", "a duplicate opens its result without a reveal")
    check(d.press(center(dev.layout.place.lead)) == "blocked" and d.press(center(dev.layout.ok)) == "ok", "duplicates only close")

# ---- screens ----

func test_screens():
    var d = new_dev("")
    var m: Dictionary = d.main_model()
    check(m.label == "开发测试池" and m.tickets == "蓝券 100 · 金券 100", "dev label and tickets on the main screen")
    check(m.heroes.map(func(h): return h.hero) == ["astra", "penny", "nick", "bruno"], "pool heroes, UR first")
    check(m.heroes.map(func(h): return h.chance) == ["2%", "9%", "9%", "80%"], "per hero chance shown")
    check(m.odds == "下一抽　SR 80% · SSR 18% · UR 2%" and m.worst == "最多 50 抽必出 UR · 10 抽必出 SSR 以上",
        "next draw rates and the worst case")
    check(m.heroes[3].line == "1★ 碎片 0/20" and m.heroes[0].line == "未拥有", "owned stars and shard progress")
    check(d.press(center(dev.layout.pool_tabs[1])) == "pool:dev_gold" and d.pool().ticket == "gold", "gold tab")
    # Gold ten pull: nine bruno copies, then penny by the SSR pity; penny plays first.
    var rolls: Array = []
    rolls.resize(10)
    rolls.fill(9999)
    rolls[9] = 5000
    d.source = scripted(rolls)
    check(d.press(center(dev.layout.multi)) == "multi" and d.state == "reveal" and d.order_model().highlight.hero == "penny",
        "the only new card plays first")
    check(d.press(center(dev.layout.skip)) == "skip" and d.state == "summary", "then the ten slots")
    check(d.body.wallet.gold == 90 and d.body.wallet.blue == 100, "gold ten pull takes ten gold tickets")
    var items: Array = d.order_model().items
    check(items[0].kind_text == "升星 2★" and items[0].line == "2★ 碎片 0/40", "first copy: star up, progress at that card")
    check(items[1].kind_text == "碎片 +20" and items[1].line == "2★ 碎片 20/40", "second copy: shards")
    check(items[8].line == "4★ 碎片 60/80" and d.main_model().heroes[3].line == "4★ 碎片 60/80", "nine copies: 4★ 60/80")
    check(d.press(center(dev.layout.slots[9])) == "slot:9" and d.state == "detail", "tap a slot to look again")
    check(d.order_model().detail.hero == "penny" and d.order_model().detail.kind == "new", "tenth slot: penny, new")
    check(d.press(center(dev.layout.place.later)) == "later" and d.state == "summary", "稍后 back to the slots")
    check(d.press(center(dev.layout.ok)) == "ok" and d.state == "main", "确定 back to the tavern")
    m = d.main_model()
    check(m.odds == "下一抽　SR 80% · SSR 18% · UR 2%" and pair(m.counts) == [0, 10], "gold counters after the pull")
    # A gold SSR pity view: nine SR in a row.
    d.body.tavern.pity.dev_gold = {"miss_high": 9, "miss_ur": 30}
    check(d.main_model().odds == "下一抽　SR 0% · SSR 98% · UR 2%" and d.main_model().worst == "最多 20 抽必出 UR · 1 抽必出 SSR 以上",
        "pity shown in the next draw rates")
    check(d.main_model().heroes.map(func(h): return h.chance) == ["2%", "49%", "49%", "0%"], "per hero chance with the SSR pity")
    # Reveal timing per tier.
    d.press(center(dev.layout.pool_tabs[0]))
    d.source = scripted([0])
    d.press(center(dev.layout.single))
    check(d.state == "reveal" and is_equal_approx(d.reveal_left, 2.5), "UR reveal lasts 2.5 s")
    d.advance(2.4)
    check(d.state == "reveal", "still revealing at 2.4 s")
    d.advance(0.2)
    check(d.state == "detail", "UR reveal ends by itself")
    d.state = "main"
    d.source = scripted([200], [1])
    d.press(center(dev.layout.single))
    check(d.state == "reveal" and is_equal_approx(d.reveal_left, 1.2), "SSR reveal lasts 1.2 s")
    check(d.press(Vector2(10, 10)) == "blocked", "presses off the skip button are swallowed")
    check(d.back() == "skip" and d.back() == "back" and d.state == "main" and d.back() == "close", "device back one layer at a time")
    check(d.press(center(dev.layout.back)) == "close", "返回 on the main screen leaves the tavern")
    var e = new_dev("")
    e.body.heroes.owned.erase("bruno")
    e.source = scripted([9999], [0])
    e.press(center(dev.layout.single))
    check(e.state == "reveal" and is_equal_approx(e.reveal_left, 0.6), "SR reveal lasts 0.6 s")

func test_records():
    var d = new_dev("")
    check(d.press(center(dev.layout.records)) == "records" and d.records().is_empty(), "records open empty")
    check(d.press(center(dev.layout.back)) == "back" and d.state == "main", "records back")
    d.source = scripted([0, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 200])
    d.press(center(dev.layout.multi))
    d.skip()
    d.state = "main"
    d.press(center(dev.layout.pool_tabs[1]))
    d.press(center(dev.layout.single))
    d.skip()
    var rows: Array = d.records()
    check(rows.size() == 11 and d.record_count() == 11, "eleven lines after a ten and a single")
    check(rows[0].pool == "dev_gold" and rows[0].tier == "SSR" and rows[1].pool == "dev_blue" and rows[1].n == 10
        and rows[10].n == 1 and rows[10].hero == "astra", "newest first, draw numbers kept")
    check(rows[10].line == "蓝券池 第 1 期 · 十连第 1 抽 · 阿斯特拉 UR · 新卡" and rows[0].line.contains("单抽第 1 抽"), "record line text")
    check(d.records(5).size() == 5 and d.records(5)[4].n == 7, "a row limit keeps the newest lines")

func test_reset():
    var dir := fresh_dir("reset")
    var d = new_dev(dir)
    d.source = scripted([0])
    d.press(center(dev.layout.single))
    d.state = "main"
    check(d.press(center(dev.layout.reset)) == "reset" and d.state == "confirm", "reset asks first")
    check(d.press(center(dev.layout.confirm.no)) == "cancel" and d.body.heroes.owned.has("astra"), "cancel keeps the test profile")
    d.press(center(dev.layout.reset))
    var rev := int(d.body.rev)
    check(d.press(center(dev.layout.confirm.yes)) == "confirm_reset" and d.state == "main", "confirmed reset")
    check(d.body.wallet.blue == 100 and d.body.wallet.gold == 100 and d.body.tavern.orders.is_empty()
        and d.body.tavern.pity.is_empty() and not d.body.heroes.owned.has("astra") and int(d.body.rev) > rev,
        "reset: fresh heroes, no records, 100 blue and 100 gold")
    var back = new_dev(dir)
    check(back.body.wallet == d.body.wallet and back.body.tavern == d.body.tavern, "reset is saved")

func test_damaged_test_profile():
    var dir := fresh_dir("damaged")
    var d = new_dev(dir)
    var path: String = d.store.main_path()
    var f := FileAccess.open(path, FileAccess.WRITE)
    f.store_string("garbage")
    f.close()
    var e = new_dev(dir)
    check(e.notice == "测试档无法读取，已重新开始" and e.body.wallet.blue == 100, "damaged test profile: notice and a fresh one")
    check(FileAccess.file_exists(path + ".bad-1"), "the damaged test file is kept aside")
    check(new_dev(fresh_dir("first")).notice == "", "a first open has no notice")

# ---- isolation from the formal profile, trial run ----

func profile_files(dir: String) -> Dictionary:
    var out := {}
    for f in DirAccess.get_files_at(dir):
        if f.begins_with(str(save_cfg.file) + "."):
            out[f] = FileAccess.get_file_as_bytes(dir.path_join(f))
    return out

func test_isolated_and_trial():
    var dir := fresh_dir("formal")
    var f = BattleFlow.new({}, {}, "user://k07_test/settings.cfg", dir)
    f.quit()                 # formal run booked as a defeat -> profile.sav
    check(f.overlay == "result" and FileAccess.file_exists(dir.path_join("profile.sav")), "formal profile written")
    var coins: int = f.coins()
    var formal := profile_files(dir)
    var team: Dictionary = f.roster.team.duplicate(true)
    check(f.press(f.result_buttons().home.get_center(), 1) == "home" and f.press(center(f.ui.layout.home_settings), 1) == "settings"
        and f.dev_tavern_available(), "设置, dev pool offered in this build (KES-C-79)")
    check(f.press(center(f.ui.layout.settings_buttons.dev), 1) == "dev_tavern" and f.overlay == "tavern" and f.tavern == f.dev_tavern,
        "设置 测试池 opens the dev pool")
    var d = f.tavern
    check(d.store.main_path() == dir.path_join("dev_tavern.sav") and FileAccess.file_exists(d.store.main_path()),
        "test profile is its own file in the save folder")
    d.source = scripted([0])
    check(f.press(center(dev.layout.single), 1) == "tavern:single", "pull through the battle flow")
    f.advance(3.0)
    check(d.state == "detail", "the flow's clock plays the reveal")
    check(f.press(center(dev.layout.place.lead), 1) == "tavern:lead" and d.body.team.lead == "astra", "astra leads the test team")
    d.press(center(dev.layout.reset))
    d.press(center(dev.layout.confirm.yes))
    d.source = scripted([0])
    d.press(center(dev.layout.single))
    d.skip()
    d.press(center(dev.layout.place.lead))
    check(profile_files(dir) == formal, "formal profile files unchanged by reset, pulls and placement")
    check(f.roster.team == team and not f.roster.is_owned("astra") and f.coins() == coins, "formal roster and coins unchanged")
    # 试玩: the test team in a trial run of the trial stage, nothing booked.
    check(f.press(center(dev.layout.trial), 1) == "tavern:trial" and f.overlay == "" and f.trial, "试玩 starts a trial run")
    check(f.sim.team.lead == "astra" and f.sim.stage.id == str(dev.trial_stage), "trial fields the test team")
    check(f.avatars().all(func(a): return a.empty or a.loan), "trial heroes show the 试用 tag")
    for i in range(240):
        f.step()
    f.quit()
    var r: Dictionary = f.result_model()
    check(r.trial and r.gold == 0 and r.xp == 0 and r.first_clear == "" and r.next == "", "trial result: nothing booked, no next stage")
    check(profile_files(dir) == formal and f.coins() == coins, "trial run leaves the formal profile alone")
    f.retry()
    check(f.trial and f.sim.team.lead == "astra", "retry keeps the trial")
    f.quit()
    f.press(f.result_buttons().home.get_center(), 1)
    f.press(center(f.ui.layout.home_chapter), 1)
    f.press(center(f.ui.layout.map_nodes.pine_01), 1)
    check(f.press(center(f.ui.layout.map_go), 1) == "stage:pine_01" and not f.trial
        and f.sim.team == f.roster.team, "a stage from the map is a normal run again")
    check(f.campaign.stars_of("pine_01") == Profile.stars(f.profile, "pine_01"), "trial runs record no stars")
    var files := Array(DirAccess.get_files_at(dir)).filter(func(x): return not x.ends_with(".cfg"))
    check(files.all(func(x): return x.begins_with("profile.") or x.begins_with("dev_tavern.")), "only the two profiles in the folder: %s" % [files])
    check(f.back() == "pause", "back in the new run pauses")

# ---- no real money ----

func test_no_money():
    var money := ["¥", "￥", "元", "充值", "购买", "付费", "支付", "价格", "人民币"]
    var hits: Array = []
    for src in [BattleFlow.load_ui().text, dev.text]:
        for k in src:
            for m in money:
                if str(src[k]).contains(m):
                    hits.append(k)
    check(hits.is_empty(), "no money words in any game text: %s" % [hits])
    var d = new_dev("")
    check(d.main_model().buttons == ["single", "multi", "records", "trial", "reset", "back"], "tavern buttons: no store or purchase")
    for k in dev.layout:
        check(not (k.contains("buy") or k.contains("shop") or k.contains("pay") or k.contains("price")), "no purchase layout " + k)
    # Tickets only change through pulls and the reset grant.
    check(int(d.cfg.grant.blue) == 100 and int(d.cfg.grant.gold) == 100 and d.cfg.grant.size() == 2, "reset grants only the virtual blue and gold tickets")

# ---- formal build: no dev entry ----

func test_stripped():
    var f = BattleFlow.new()
    f.dev_tavern_path = ""
    f.quit()
    f.open_home()
    f.press(center(f.ui.layout.home_settings), 1)
    check(not f.dev_tavern_available(), "without the dev script there is no dev pool")
    check(f.press(center(f.ui.layout.settings_buttons.dev), 1) == "blocked" and f.overlay == "settings" and f.dev_tavern == null,
        "设置 has no 测试池 entry")
    f.press(center(f.ui.layout.settings_buttons.back), 1)
    check(f.press(center(f.ui.layout.home_tabs.tavern), 1) == "tavern" and f.tavern == f.formal_tavern and f.tavern.label() == "",
        "the formal 酒馆 is still there, without the dev label")
    check(f.tavern.press(center(dev.layout.trial)) != "trial" and f.tavern.press(center(dev.layout.reset)) != "reset",
        "the formal tavern has no trial or reset")
    var g = BattleFlow.new()
    g.dev_tavern_path = "res://src/dev/missing.gd"
    check(not g.dev_tavern_available(), "a missing dev script hides the entry")

# ---- drawing ----

func test_view():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.save_dir = ""
    view.manual = true
    view.settings_path = "user://k07_test/view_settings.cfg"
    root.add_child(view)
    var f = view.flow
    f.quit()
    view.press(f.result_buttons().home.get_center(), 1)
    view.press(center(f.ui.layout.home_settings), 1)
    view.press(center(f.ui.layout.settings_buttons.dev), 1)
    check(f.overlay == "tavern" and f.tavern == f.dev_tavern, "view opens the dev pool")
    var d = f.tavern
    d.source = scripted([0, 0, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 200])
    var steps := [
        func(): pass,
        func(): view.press(center(dev.layout.reset), 1),
        func(): view.press(center(dev.layout.confirm.no), 1),
        func(): view.press(center(dev.layout.single), 1),
        func(): view.tick(1.0),
        func(): view.press(center(dev.layout.skip), 1),
        func(): view.press(center(dev.layout.place.later), 1),
        func(): view.press(center(dev.layout.multi), 1),
        func(): view.press(center(dev.layout.skip), 1),
        func(): view.press(center(dev.layout.slots[0]), 1),
        func(): view.press(center(dev.layout.ok), 1),
        func(): view.press(center(dev.layout.ok), 1),
        func(): view.press(center(dev.layout.records), 1),
    ]
    var states: Array = []
    for s in steps:
        s.call()
        var n: int = view.draw_count
        await process_frame
        check(view.draw_count > n and view.layer_log.has("overlay"), "tavern frame drawn in state " + d.state)
        states.append(d.state)
    check(states.has("reveal") and states.has("summary") and states.has("detail") and states.has("records")
        and states.has("confirm"), "every tavern screen drawn: %s" % [states])
    view.press(center(dev.layout.back), 1)
    view.press(center(dev.layout.back), 1)
    check(f.overlay == "home", "tavern back returns home")
    await process_frame
    view.free()
