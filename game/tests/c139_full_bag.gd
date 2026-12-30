extends SceneTree
# KES-C-139 满包优化 (design KES-C-134 v2 section 4, plan F-A; the owner picked it in Q-193), on the real
# content with the new gear on:
#   - 一键卖出 保留更好的 (ticked on every open): white, blue and yellow items better for any owned hero
#     (KES-C-137 更好, a benched hero too) are not sold; unticked it sells as before; green, orange and
#     locked never; the row counts the kept ones of the ticked qualities;
#   - 设置 结算时自动卖 (关 / 白装 / 白蓝装, default 关, settings.cfg [gear] auto_sell, kept over a restart,
#     never in the save): at the settlement this run's new whites (and blues) that are better for nobody
#     are sold for their price, their receipts read sold (auto) and 本局拾取 shows them struck through
#     with its own line; the chest's items the same; yellow and up never;
#   - a full bag: what the bag and stash held before is never sold (only new whites and blues, as before);
#   - a real 0.6.0 save settles with auto sell on: no notice, nothing old lost, the check passes;
#   - the 设置 and 一键卖出 panels drawn through the layout probe.
#   godot --headless --path game --script res://tests/c139_full_bag.gd
const Showcase = preload("res://src/meta/showcase.gd")
const Content = preload("res://src/battle/battle_content.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Gear = preload("res://src/meta/gear.gd")
const GearScore = preload("res://src/meta/gear_score.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const Profile = preload("res://src/meta/profile.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const Slots = preload("res://tests/lib/slots.gd")
const UiProbe = preload("res://tests/lib/ui_probe.gd")
const ROOT := "user://c139_full_bag"
const SETTINGS := "user://c139_full_bag/settings.cfg"
var failures := 0
var checks := 0
var data: Dictionary

func check(ok: bool, what: String):
    checks += 1
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Showcase.off = true
    run.call_deferred()

func run():
    data = Content.load_all()
    data.gear.enabled = true
    wipe(ROOT)
    DirAccess.make_dir_recursive_absolute(ROOT)
    test_quick_list()
    test_quick_panel()
    test_modes()
    test_settings()
    test_settle()
    test_full_bag()
    test_flow_result()
    test_save_060()
    await test_screens()
    Unlocks.all_open = false
    wipe(ROOT)
    print("C139_FULL_BAG failures=%d checks=%d" % [failures, checks])
    quit(1 if failures > 0 else 0)

func wipe(dir: String):
    var d := DirAccess.open(dir)
    if d == null:
        return
    for sub in d.get_directories():
        wipe(dir.path_join(sub))
    for fn in d.get_files():
        d.remove(fn)
    DirAccess.remove_absolute(dir)

# A profile with Bruno (warrior), Penny (priest) and Nick (mage) owned at level 9, Bruno and Penny fielded.
func body() -> Dictionary:
    var b := Profile.fresh(data, SaveStore.load_config(), "p-c139")
    b["kit"] = Gear.fresh_gear()
    for h in ["bruno", "penny", "nick"]:
        var e := Heroes.fresh_entry(data, h)
        e.level = 9
        b.heroes.owned[h] = e
    b.team = {"lead": "bruno", "aids": ["penny", null]}
    return b

func make(t: String, level: int, q := 0, affixes: Array = [], base := {}, extra := {}) -> Dictionary:
    var td: Dictionary = data.gear.types[t]
    var it := {"type": t, "slot": str(td.slot), "level": level, "q": q, "lean": str(td.get("lean", "phys")), "base": base,
        "affixes": affixes, "fixed": [], "name": str(td.name), "lock": false, "new": true}
    it.merge(extra, true)
    return it

func give(b: Dictionary, it: Dictionary) -> String:
    return str(Gear.give(b, it, data).uid)

func wear(b: Dictionary, hero: String, uid: String) -> Dictionary:
    var r := Gear.equip(b, hero, uid, data)
    check(r.ok, "wear %s on %s" % [uid, hero])
    return r.body if r.ok else b

# The kit of the tests: Bruno wears a Lv9 white sword (攻击 16); in the bag
#   junk_w  a Lv1 white sword (攻击 3): better for nobody (Penny and Nick cannot use attack);
#   good_w  a Lv9 white sword (攻击 30): better for Bruno;
#   ring_w  a Lv9 white ring (暴击): better for Nick (and Penny), whose ring slots are empty;
#   junk_b  a Lv1 blue sword: better for nobody;
#   good_b  a Lv9 blue helm: better for Bruno (his head is empty);
#   junk_y  a Lv1 yellow sword: better for nobody;   good_y  a Lv9 yellow sword (攻击 40): better for Bruno;
#   green   a frost set piece;   lock_w  a locked Lv1 white sword.
func kit() -> Dictionary:
    var b := body()
    var u := {}
    b = wear(b, "bruno", give(b, make("sword", 9, Gear.WHITE, [], {"atk": 16})))
    u.junk_w = give(b, make("sword", 1, Gear.WHITE, [], {"atk": 3}))
    u.good_w = give(b, make("sword", 9, Gear.WHITE, [], {"atk": 30}))
    u.ring_w = give(b, make("ring", 9, Gear.WHITE, [], {"crit": 0.03}))
    u.junk_b = give(b, make("sword", 1, Gear.BLUE, [["atk", 1]], {"atk": 3}))
    u.good_b = give(b, make("helm", 9, Gear.BLUE, [["hp", 10]], {"armor": 10, "hp": 15}))
    u.junk_y = give(b, make("sword", 1, Gear.YELLOW, [["atk", 1], ["hp", 2], ["crit", 0.001]], {"atk": 3}))
    u.good_y = give(b, make("sword", 9, Gear.YELLOW, [["atk", 6], ["hp", 10], ["crit", 0.01]], {"atk": 40}))
    var pt: Dictionary = data.gear.sets.frost_rite.parts[0]
    u.green = give(b, make(str(pt.type), 1, Gear.GREEN, [], {}, {"set": "frost_rite", "part": 0, "name": str(pt.name), "fixed": [[str(pt.fixed), 1.0]]}))
    u.lock_w = give(b, make("sword", 1, Gear.WHITE, [], {"atk": 2}))
    b = Gear.set_lock(b, u.lock_w, true)
    return {"b": b, "u": u}

# ---- 一键卖出 保留更好的 (logic) ----

func test_quick_list():
    var k := kit()
    var b: Dictionary = k.b
    var u: Dictionary = k.u
    var loose := GearScore.loose(b)
    var keep := GearScore.better_any(b, data, loose)
    check(keep.has(u.good_w) and keep.has(u.ring_w) and keep.has(u.good_b) and keep.has(u.good_y), "better for someone: the strong sword, the ring (Nick), the helm, the yellow sword: %s" % [keep])
    check(not keep.has(u.junk_w) and not keep.has(u.junk_b) and not keep.has(u.junk_y), "the weak ones are better for nobody")
    check(GearScore.better_any(b, data, [u.junk_w, u.good_w], ["nick"]).is_empty(), "the swords are better for nobody but Bruno")
    check(GearScore.better_any(b, data, [u.ring_w], ["nick"]) == [u.ring_w], "the ring is better for Nick (a benched hero counts)")
    var all3 := Gear.quick_list(b, [0, 1, 2], data)
    check(all3 == [u.junk_w, u.good_w, u.ring_w, u.junk_b, u.good_b, u.junk_y, u.good_y], "old rule: every unlocked white, blue, yellow: %s" % [all3])
    var kept3 := Gear.quick_list(b, [0, 1, 2], data, keep)
    check(kept3 == [u.junk_w, u.junk_b, u.junk_y], "保留更好的: only the ones better for nobody: %s" % [kept3])
    check(not Gear.quick_list(b, [0, 1, 2, 3, 4], data, []).has(u.green) and not all3.has(u.lock_w), "green and locked never")
    var r := Gear.quick_sell(b, "req-k", [0, 1], data, keep)
    check(r.ok and r.receipt.items == [u.junk_w, u.junk_b], "一键卖出 白蓝 with 保留更好的 sells the two weak ones: %s" % [r.get("receipt", {}).get("items", [])])
    var n: Dictionary = r.body
    check(not Gear.item(n, u.good_w).is_empty() and not Gear.item(n, u.ring_w).is_empty() and not Gear.item(n, u.good_b).is_empty(), "the better ones stay")
    check(int(n.wallet.coins) == int(b.wallet.coins) + Gear.sell_price(data, Gear.item(b, u.junk_w)) + Gear.sell_price(data, Gear.item(b, u.junk_b)), "their price")
    check(Profile.check(n) == "", "the profile check passes")
    var old := Gear.quick_sell(b, "req-o", [0, 1], data)
    check(old.ok and old.receipt.items.size() == 5, "without keep: all five whites and blues (the old rule)")

# ---- 一键卖出 panel ----

func flow():
    var f = BattleFlow.new(Content.load_all(), {}, SETTINGS, "")
    f.data.gear.enabled = true
    f.quit()
    f.open_home()
    return f

func grown(k: Dictionary):
    var f = flow()
    Slots.open_all(f, {"lead": "bruno", "aids": ["penny", "nick"]})
    var b: Dictionary = k.b
    f.profile.heroes = b.heroes.duplicate(true)
    f.profile.kit = b.kit.duplicate(true)
    for s in ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]:
        f.profile.stages[s] = {"stars": {"clear": true, "hp": true, "time": false}, "first": true}
    f.profile.wallet.coins = 5000
    f.save()
    f.open_home()
    return f

func tap(f, r: Rect2) -> String:
    return f.press(r.get_center(), 0)

func test_quick_panel():
    var k := kit()
    var u: Dictionary = k.u
    var f = grown(k)
    f.open_hero("bruno")
    f.hero_segment("gear")
    check(tap(f, f.layout("hero_talent")) == "bag", "背包")
    check(tap(f, f.layout("kit_quick_btn")) == "quick" and f.kit.quick == [0, 1], "一键卖出 opens with 白 蓝")
    var m: Dictionary = f.kit.quick_model()
    check(m.has("keep") and m.keep.on, "保留更好的 ticked by default")
    check(int(m.keep.n) == 3 and m.keep.text == "保留更好的 3 件", "it keeps 3 (two whites and the helm): %s" % m.keep.text)
    check(int(m.n) == 2 and m.sell_text == "卖出 2 件", "sells the two weak ones: %s" % m.sell_text)
    check(m.rows.map(func(r): return int(r.n)) == [1, 1, 1], "each row counts what it would sell: %s" % [m.rows.map(func(r): return r.n)])
    tap(f, f.rect(f.ui.layout.kit_quick.rows[2]))       # 黄 on
    check(int(f.kit.quick_model().keep.n) == 4 and int(f.kit.quick_model().n) == 3, "黄 ticked: keeps the better yellow too")
    tap(f, f.rect(f.ui.layout.kit_quick.rows[2]))       # 黄 off
    check(tap(f, f.rect(f.ui.layout.kit_quick.keep)) == "keep" and not f.kit.keep_better, "untick 保留更好的")
    m = f.kit.quick_model()
    check(int(m.n) == 5 and int(m.keep.n) == 3 and not m.keep.on, "unticked: all five whites and blues (the row still says how many are better)")
    check(tap(f, f.rect(f.ui.layout.kit_quick.keep)) == "keep" and f.kit.keep_better, "tick it again")
    var coins: int = f.coins()
    check(tap(f, f.rect(f.ui.layout.kit_quick.yes)) == "quick_sell", "卖出")
    check(Gear.item(f.profile, u.junk_w).is_empty() and Gear.item(f.profile, u.junk_b).is_empty(), "the weak ones sold")
    for key in ["good_w", "ring_w", "good_b", "junk_y", "good_y", "green", "lock_w"]:
        check(not Gear.item(f.profile, u[key]).is_empty(), "%s stays" % key)
    check(f.coins() > coins, "coins up")
    # The yellow confirm counts only what is sold.
    f.kit.keep_better = true
    check(tap(f, f.layout("kit_quick_btn")) == "quick" and f.kit.keep_better, "opens ticked again")
    tap(f, f.rect(f.ui.layout.kit_quick.rows[0]))
    tap(f, f.rect(f.ui.layout.kit_quick.rows[1]))
    tap(f, f.rect(f.ui.layout.kit_quick.rows[2]))       # 黄 only
    check(tap(f, f.rect(f.ui.layout.kit_quick.yes)) == "ask" and f.kit.confirm_model().title == "卖出 1 件黄装？", "黄: asks about the one weak yellow: %s" % f.kit.confirm_model().get("title", ""))
    check(tap(f, f.rect(f.ui.layout.kit_confirm.yes)) == "quick_sell" and Gear.item(f.profile, u.junk_y).is_empty() and not Gear.item(f.profile, u.good_y).is_empty(),
        "the weak yellow sold, the better yellow kept")
    f.quit()

# ---- 结算时自动卖: modes and settings ----

func test_modes():
    check(Gear.auto_sell_ids(data) == ["off", "white", "white_blue"] and Gear.auto_sell_default(data) == "off", "关 / 白装 / 白蓝装, default 关")
    check(Gear.auto_sell_q(data, "off") == [] and Gear.auto_sell_q(data, "white") == [0] and Gear.auto_sell_q(data, "white_blue") == [0, 1], "their qualities")
    check(Gear.auto_sell_q(data, "nope") == [], "an unknown mode sells nothing")
    var d := data.duplicate(true)
    d.gear.bag.auto_sell.modes.append({"id": "all", "q": [0, 1, 2, 3]})
    check(Gear.auto_sell_q(d, "all") == [0, 1], "never yellow and up, whatever the table says")

func test_settings():
    DirAccess.remove_absolute(SETTINGS)
    var f = flow()
    check(f.auto_sell == "off" and f.auto_sell_shown() and f.auto_sell_text() == "结算自动卖：关", "a fresh install: 关 (%s)" % f.auto_sell_text())
    f.overlay = "settings"
    var b: Dictionary = f.ui.layout.settings_buttons
    check(tap(f, f.rect(b.auto_sell)) == "auto_sell" and f.auto_sell == "white" and f.auto_sell_text() == "结算自动卖：白装", "a tap: 白装")
    var c := ConfigFile.new()
    check(c.load(SETTINGS) == OK and str(c.get_value("gear", "auto_sell", "")) == "white", "kept in settings.cfg [gear] auto_sell")
    var g = flow()
    check(g.auto_sell == "white", "a restart reads it back")
    f.overlay = "settings"
    check(tap(f, f.rect(b.auto_sell)) == "auto_sell" and f.auto_sell == "white_blue" and f.auto_sell_text() == "结算自动卖：白蓝装", "again: 白蓝装")
    check(tap(f, f.rect(b.auto_sell)) == "auto_sell" and f.auto_sell == "off", "again: 关")
    check(not JSON.stringify(f.profile).contains("auto_sell"), "not in the profile (the save)")
    c.set_value("gear", "auto_sell", "everything")
    c.save(SETTINGS)
    check(flow().auto_sell == "off", "an unknown value in settings.cfg falls back to 关")
    var off := Content.load_all()
    off.gear.enabled = false
    var h = BattleFlow.new(off, {}, SETTINGS, "")
    check(not h.auto_sell_shown(), "with the new gear off the row is not shown")
    DirAccess.remove_absolute(SETTINGS)
    f.quit()
    g.quit()
    h.quit()

# ---- 结算时自动卖: the settlement ----

func run_of(outcome: String, items: Array, stage := "pine_01") -> Dictionary:
    return {"stage": stage, "outcome": outcome, "reason": "clear" if outcome == "victory" else "hp", "gold": 40, "xp": 10,
        "stars": {"clear": outcome == "victory"}, "drops": [], "team": {"lead": "bruno", "aids": ["penny", null]}, "met": ["goblin"],
        "haul": {"gold": 0, "items": items}}

# The run's own finds: a weak white, a strong white (Bruno), a white ring (Nick), a weak blue, a weak yellow.
func finds() -> Array:
    return [make("sword", 1, Gear.WHITE, [], {"atk": 3}), make("sword", 9, Gear.WHITE, [], {"atk": 30}), make("ring", 9, Gear.WHITE, [], {"crit": 0.03}),
        make("sword", 1, Gear.BLUE, [["atk", 1]], {"atk": 3}), make("sword", 1, Gear.YELLOW, [["atk", 1], ["hp", 2], ["crit", 0.001]], {"atk": 3})]

func receipts(r: Dictionary) -> Array:
    return r.receipt.get("drops", []) + r.receipt.get("finds", [])

func test_settle():
    var cfg := SaveStore.load_config()
    var b := body()
    b = wear(b, "bruno", give(b, make("sword", 9, Gear.WHITE, [], {"atk": 16})))
    var before: Dictionary = b.kit.items.duplicate(true)
    var plain := Profile.settle(b, "run-a", run_of("victory", finds()), "", cfg, data)
    check(receipts(plain).all(func(x): return x.to != "sold"), "关 (no opts): nothing sold, as before")
    var plain2 := Profile.settle(b, "run-a", run_of("victory", finds()), "", cfg, data, {"auto_sell": []})
    check(plain2.body.kit == plain.body.kit, "关 ([]) is the same")
    for mode in ["white", "white_blue"]:
        var qs := Gear.auto_sell_q(data, mode)
        var r := Profile.settle(b, "run-a", run_of("victory", finds()), "", cfg, data, {"auto_sell": qs})
        # What should go: the same run booked without auto sell, items of the mode's qualities better for nobody.
        var uids: Array = receipts(plain).map(func(x): return str(x.uid))
        var keep := GearScore.better_any(plain.body, data, uids)
        var want: Array = []
        var worth := 0
        for x in receipts(plain):
            if qs.has(int(x.q)) and not keep.has(str(x.uid)):
                want.append(str(x.uid))
                worth += Gear.sell_price(data, Gear.item(plain.body, str(x.uid)))
        var got: Array = receipts(r).filter(func(x): return x.to == "sold").map(func(x): return str(x.uid))
        check(got == want and not want.is_empty(), "%s: sells exactly the new ones of its qualities better for nobody: %s vs %s" % [mode, got, want])
        check(receipts(r).filter(func(x): return x.to == "sold").all(func(x): return bool(x.get("auto", false)) and int(x.coins) > 0), "%s: sold receipts read auto with their price" % mode)
        check(int(r.body.wallet.coins) == int(plain.body.wallet.coins) + worth, "%s: the price in the wallet (+%d)" % [mode, worth])
        check(got.all(func(x): return Gear.item(r.body, x).is_empty()) and keep.all(func(x): return not Gear.item(r.body, x).is_empty()), "%s: sold ones gone, better ones kept" % mode)
        check(r.receipt.finds.filter(func(x): return int(x.q) == Gear.YELLOW).all(func(x): return x.to != "sold"), "%s: yellow never" % mode)
        check(before.keys().all(func(x): return r.body.kit.items.has(x)), "%s: what was there before stays" % mode)
        check(Profile.check(r.body) == "", "%s: the profile check passes (%s)" % [mode, Profile.check(r.body)])
        var dup := Profile.settle(r.body, "run-a", run_of("victory", finds()), "", cfg, data, {"auto_sell": qs})
        check(dup.duplicate and dup.body.wallet.coins == r.body.wallet.coins, "%s: booked once" % mode)
    # The find receipts themselves: white mode sells the weak white only; white_blue the weak blue as well.
    var w := Profile.settle(b, "run-a", run_of("victory", finds()), "", cfg, data, {"auto_sell": [0]})
    check(w.receipt.finds.map(func(x): return x.to) == ["sold", "bag", "bag", "bag", "bag"], "白装: the weak white sold, the strong white (Bruno) and the ring (Nick) kept: %s" % [w.receipt.finds.map(func(x): return x.to)])
    var wb := Profile.settle(b, "run-a", run_of("victory", finds()), "", cfg, data, {"auto_sell": [0, 1]})
    check(wb.receipt.finds.map(func(x): return x.to) == ["sold", "bag", "bag", "sold", "bag"], "白蓝装: and the weak blue: %s" % [wb.receipt.finds.map(func(x): return x.to)])
    # A loss sells its finds the same way (there is no chest).
    var lo := Profile.settle(b, "run-l", run_of("defeat", finds()), "", cfg, data, {"auto_sell": [0, 1]})
    check(lo.receipt.finds.map(func(x): return x.to) == ["sold", "bag", "bag", "sold", "bag"] and lo.receipt.drops.is_empty(), "a loss: the same")
    # A locked item already in the bag is never in the receipts, so never sold.
    var lb := body()
    var lk := give(lb, make("sword", 1, Gear.WHITE, [], {"atk": 2}))
    lb = Gear.set_lock(lb, lk, true)
    var other := give(lb, make("sword", 1, Gear.WHITE, [], {"atk": 2}))
    var lr := Profile.settle(lb, "run-k", run_of("victory", []), "", cfg, data, {"auto_sell": [0, 1]})
    check(not Gear.item(lr.body, lk).is_empty() and not Gear.item(lr.body, other).is_empty(), "old whites in the bag (locked or not) untouched")

func test_full_bag():
    var cfg := SaveStore.load_config()
    var b := body()
    b = wear(b, "bruno", give(b, make("sword", 9, Gear.WHITE, [], {"atk": 16})))
    for i in range(Gear.bag_size(data) + Gear.stash_size(data)):
        give(b, make("sword", 1, Gear.WHITE, [], {"atk": 1 + i % 3}))
    var old_bag: Array = b.kit.bag.duplicate()
    var old_stash: Array = b.kit.stash.duplicate()
    for opts in [{}, {"auto_sell": [0]}, {"auto_sell": [0, 1]}]:
        var r := Profile.settle(b, "run-f", run_of("victory", finds()), "", cfg, data, opts)
        var n: Dictionary = r.body
        check(n.kit.bag == old_bag and n.kit.stash.slice(0, old_stash.size()) == old_stash, "full bag %s: the bag and stash held before untouched" % [opts])
        check(old_bag.all(func(x): return n.kit.items.has(x)) and old_stash.all(func(x): return n.kit.items.has(x)), "full bag %s: every old item still there" % [opts])
        var tos: Array = r.receipt.finds.map(func(x): return x.to)
        check(tos == ["sold", "sold", "sold", "sold", "stash"], "full bag %s: the new whites and blues sold (as before), the yellow over the stash: %s" % [opts, tos])
        check(Profile.check(n) == "", "full bag %s: the profile check passes" % [opts])
    var plain := Profile.settle(b, "run-f", run_of("victory", finds()), "", cfg, data)
    check(plain.receipt.finds.all(func(x): return not x.has("auto")), "sold over a full bag: not marked auto")

# ---- the result (BattleFlow: settings.cfg into Profile.settle, 本局拾取) ----

func test_flow_result():
    DirAccess.remove_absolute(SETTINGS)
    var k := kit()
    var f = grown(k)
    f.set_auto_sell("white_blue")
    f.profile.team = {"lead": "bruno", "aids": ["penny", null]}
    f.roster.team = {"lead": "bruno", "aids": ["penny", null]}
    f.quit()
    f.new_run("pine_02")
    check(f.dungeon_sim() and f.sim.props_on, "1-2 has props")
    for it in finds():
        f.sim.picked.items.append(it)
    f.sim.tick_count = 1800
    f.sim._finish("victory", "clear")
    f.step()
    var fs: Array = f.receipt.get("finds", [])
    check(fs.size() >= 5, "the five finds booked (%d)" % fs.size())
    var mine: Array = fs.filter(func(x): return str(x.get("kind", "")) == "ground")
    check(mine.map(func(x): return x.to) == ["sold", "bag", "bag", "sold", "bag"], "白蓝装 from settings.cfg: the weak white and blue sold: %s" % [mine.map(func(x): return x.to)])
    var hm: Dictionary = f.haul_model({"outcome": "victory", "haul": {}})
    var auto: int = fs.filter(func(x): return bool(x.get("auto", false))).size()
    var coins := 0
    for x in fs:
        if x.to == "sold":
            coins += int(x.coins)
    check(not hm.is_empty() and int(hm.auto_sold) == auto and hm.sold_line == "结算自动卖出 %d 件，得 %d 金币" % [auto, coins], "本局拾取: its own line (%s)" % hm.get("sold_line", ""))
    check(hm.items.filter(func(x): return x.to == "sold").size() == int(hm.sold) and hm.items.filter(func(x): return x.to == "sold").all(func(x): return not x.better), "sold cells struck through, never marked")
    var ch: Dictionary = f.kit.chest_model(f.result_lift())
    for c in ch.get("cards", []):
        var d: Array = f.receipt.drops.filter(func(x): return str(x.uid) == str(c.uid))
        if not d.is_empty() and str(d[0].to) == "sold":
            check(c.sub == "已换金币 +%d" % int(d[0].coins) and not c.exists, "a chest item sold: its card says so")
    # The line when both kinds are sold, and the old one.
    check(f.sold_line(3, 1, 50) == "自动卖 1 件、满包卖 2 件，得 50 金币" and f.sold_line(2, 0, 9) == "背包已满：自动卖出 2 件，得 9 金币" and f.sold_line(0, 0, 0) == "", "sold lines")
    f.set_auto_sell("off")
    DirAccess.remove_absolute(SETTINGS)
    f.quit()

# ---- a 0.6.0 save ----

func test_save_060():
    var raw := FileAccess.get_file_as_bytes("res://tests/fixtures/c122_profile_060.sav")
    check(raw.size() > 1000, "the 0.6.0 fixture is there")
    var txt := raw.get_string_from_utf8()
    var old: Dictionary = Profile.normalize(JSON.parse_string(txt.substr(txt.find("\n") + 1)))
    var m := Profile.migrate(old, data, str(old.profile_id))
    check(str(m.code) == "", "0.6.0's save is this build's schema, no reset (%s)" % m.code)
    var st := Profile.settle(m.body, "run-060", run_of("victory", finds()), "", SaveStore.load_config(), data, {"auto_sell": [0, 1]})
    var n: Dictionary = st.body
    var before: Array = old.kit.bag + old.kit.stash
    check(before.all(func(u): return n.kit.items.has(u)), "every 0.6.0 item still there")
    for h in old.kit.get("worn", {}):
        check(n.kit.worn.has(h) and n.kit.worn[h] == old.kit.worn[h], "0.6.0 %s's kit still worn" % h)
    check(Profile.check(n) == "", "the profile check passes (%s)" % Profile.check(n))
    check(not JSON.stringify(n).contains("auto_sell"), "nothing of the setting in the save")
    check(n.get("schema") == old.get("schema"), "the schema number unchanged")

# ---- the panels ----

func test_screens():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = SETTINGS
    root.add_child(view)
    view.ui_probe = true
    var f = view.flow
    f.data.gear.enabled = true
    Unlocks.all_open = true
    var k := kit()
    Slots.open_all(f, {"lead": "bruno", "aids": ["penny", "nick"]})
    f.profile.heroes = k.b.heroes.duplicate(true)
    f.profile.kit = k.b.kit.duplicate(true)
    f.open_home()
    f.overlay = "settings"
    for mode in ["off", "white", "white_blue"]:
        f.set_auto_sell(mode)
        await probe(view, "设置 with 结算自动卖 %s" % mode, true)
    f.set_auto_sell("off")
    f.open_home()
    f.open_hero("bruno")
    f.hero_segment("gear")
    tap(f, f.layout("hero_talent"))
    tap(f, f.layout("kit_quick_btn"))
    await probe(view, "一键卖出 with 保留更好的", true)
    f.kit.close()
    root.remove_child(view)
    view.queue_free()
    DirAccess.remove_absolute(SETTINGS)

func probe(view, what: String, popup := false):
    view.queue_redraw()
    await process_frame
    await process_frame
    var bad: Array = UiProbe.inside(view, 24, view.ui_popup_from if popup else view.ui_overlay_from, 4)
    check(bad.is_empty(), "%s: %s" % [what, bad.slice(0, 4)])
