extends SceneTree
# KES-C-137 装备分, 更好 hints, 一键换装 and 全队换装 (design KES-C-134 v2 sections 2 and 3, plan G-A; the
# owner picked it in Q-193), on the real content with the new gear on:
#   - the score: a stat turns into the hero's 输出 / 生存 / 治疗 percent by its class (gear.json score);
#     what the hero cannot use is worth 0 (a warrior's spell power, a school it has no skill of, a
#     legend's rule of another school); the design's worked case (Lv9 white sword against a blue wand);
#   - 一键换装 never puts the blue wand, a spell necklace or a spell hood on Bruno (the old coarse score
#     did); it weighs a two-hander against a one-hander with an off hand both ways; a set piece that
#     makes the 2-piece bonus wins over a slightly stronger plain piece, and a plain piece does not
#     break a set unless it is better by more than the bonus; a locked item never moves;
#   - 全队换装: the team only (a benched hero keeps its kit), nothing taken off a teammate, locked items
#     stay, the most raised hero first;
#   - the table is data: weights, the threshold and a row changed in the data change the result;
#   - the screens: the green triangle on the doll slot, the hero cards (apart from the talent dot), 据点's
#     team cards, bag and slot list cells (class glyph, 排序 更好), the result's chest cards and
#     本局拾取 cells (team only); 综合 +x % in the detail; 一键换装 ▲n grey with nothing, 全队换装;
#   - drawn through the layout probe.
#   godot --headless --path game --script res://tests/c137_gear_score.gd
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
const ROOT := "user://c137_gear_score"
const SETTINGS := "user://c137_gear_score/settings.cfg"
var failures := 0
var checks := 0
var data: Dictionary

func check(ok: bool, what: String):
    checks += 1
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func near(a: float, b: float, eps := 0.0001) -> bool:
    return absf(a - b) <= eps

func _initialize():
    Showcase.off = true
    run.call_deferred()

func run():
    data = Content.load_all()
    data.gear.enabled = true
    wipe(ROOT)
    DirAccess.make_dir_recursive_absolute(ROOT)
    test_value()
    test_wand()
    test_jewel_and_hood()
    test_weapons()
    test_sets()
    test_lock_and_bag()
    test_team()
    test_data()
    test_pages()
    test_result()
    await test_screens()
    Unlocks.all_open = false
    wipe(ROOT)
    print("C137_SCORE failures=%d checks=%d" % [failures, checks])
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

# A profile with Bruno (warrior), Penny (priest) and Nick (mage) owned at level lv.
func body(lv := 9, d := data) -> Dictionary:
    var b := Profile.fresh(d, SaveStore.load_config(), "p-c137")
    for h in ["bruno", "penny", "nick"]:
        var e := Heroes.fresh_entry(d, h)
        e.level = lv
        b.heroes.owned[h] = e
    b.team = {"lead": "bruno", "aids": ["penny", null]}
    return b

func make(t: String, level: int, q := 0, affixes: Array = [], base := {}, extra := {}) -> Dictionary:
    var td: Dictionary = data.gear.types[t]
    var it := {"type": t, "slot": str(td.slot), "level": level, "q": q, "lean": str(td.get("lean", "phys")), "base": base,
        "affixes": affixes, "fixed": [], "name": str(td.name), "lock": false, "new": true}
    it.merge(extra, true)
    return it

func set_piece(sid: String, part: int, level: int, fixed: float, base := {}) -> Dictionary:
    var pt: Dictionary = data.gear.sets[sid].parts[part]
    return make(str(pt.type), level, Gear.GREEN, [], base, {"set": sid, "part": part, "name": str(pt.name), "fixed": [[str(pt.fixed), fixed]]})

func give(b: Dictionary, it: Dictionary, d := data) -> String:
    return str(Gear.give(b, it, d).uid)

func wear(b: Dictionary, hero: String, uid: String, d := data) -> Dictionary:
    var r := Gear.equip(b, hero, uid, d)
    check(r.ok, "wear %s on %s (%s)" % [uid, hero, r.get("code", "")])
    return r.body if r.ok else b

func gain(b: Dictionary, hero: String, uid: String, d := data) -> Dictionary:
    return GearScore.gain(d, GearScore.who(b, d, hero), GearScore.worn_map(b, hero), Gear.item(b, uid))

# ---- the score ----

func test_value():
    var b := body()
    var w := GearScore.who(b, data, "bruno")
    var st: Dictionary = w.st
    check(str(w.lean) == "phys" and w.schools.has("physical") and not w.schools.has("fire"), "Bruno: physical, no fire skill: %s" % [w.schools])
    # 攻击 +16 on Bruno's own attack (no gear), 0.5 for 输出.
    var v := GearScore.value(data, w, {"stats": {"atk": 16.0}, "tags": {}, "rules": {}})
    check(near(float(v.dps), 16.0 / float(st.atk)) and near(float(v.total), 0.5 * 16.0 / float(st.atk)), "atk on Bruno: %s (atk %s)" % [v, st.atk])
    # Spell power and the fire school are worth nothing to a warrior; armor on (armor + 100); resist x 0.15.
    v = GearScore.value(data, w, {"stats": {"spell": 16.0, "spell_fire": 10.0, "armor": 10.0, "res_fire": 10.0}, "tags": {}, "rules": {"ember": {}}})
    var waste := float(data.gear.score.rules.ember.v) * float(data.gear.score.rule_waste)
    check(near(float(v.dps), -waste) and near(float(v.tough), 10.0 / (float(st.armor) + 100.0) + 10.0 / (float(st.res_fire) + 100.0) * 0.15),
        "spell and fire worth 0 to Bruno, 余烬's rule wasted (counts against); armor and resist count: %s" % [v])
    # The same for Nick (mage): spell on his spell, fire at half, 余烬's rule +8 %, 0.75 for 输出.
    var n := GearScore.who(b, data, "nick")
    v = GearScore.value(data, n, {"stats": {"spell": 16.0, "spell_fire": 10.0, "atk": 20.0}, "tags": {}, "rules": {"ember": {}}})
    var sp := float(n.st.spell)
    check(near(float(v.dps), 16.0 / sp + 10.0 / sp * 0.5 + 0.08) and near(float(v.total), 0.75 * float(v.dps)), "Nick: spell, fire, 余烬 (no atk): %s" % [v])
    # Penny (priest): spell counts to 输出 and 治疗, crit to both; heal weights 0.5 / 0.2 / 0.3.
    var p := GearScore.who(b, data, "penny")
    v = GearScore.value(data, p, {"stats": {"spell": 10.0, "crit": 0.04, "hp": 20.0}, "tags": {}, "rules": {}})
    var ps := float(p.st.spell)
    var crit := 0.04 * (float(p.st.crit_mult) - 1.0)
    check(near(float(v.dps), 10.0 / ps + crit) and near(float(v.heal), 10.0 / ps + crit) and near(float(v.tough), 20.0 / float(p.hp)),
        "Penny: spell and crit to 输出 and 治疗, hp to 生存: %s" % [v])
    check(near(float(v.total), 0.5 * float(v.heal) + 0.2 * float(v.dps) + 0.3 * float(v.tough)), "Penny's weights")
    # Less is better: 受到伤害降低 and 出招更快.
    v = GearScore.value(data, w, {"stats": {"dmg_taken": -0.04, "cd_mult": -0.05}, "tags": {"aoe": 0.1}, "rules": {}})
    check(near(float(v.tough), 0.04) and near(float(v.dps), 0.05 * 0.6 + 0.1 * 0.3), "受伤 -4 %% and 出招 -5 %%, 范围 +10 %%: %s" % [v])

# The design's worked case (KES-C-134 section 1.4): Bruno in a Lv9 white sword (攻击 16), a Lv9 blue wand
# (法强 16, 伤害 +5.1 %) in the bag: the old 一键换装 put the wand on (attack 0).
func test_wand():
    var b := body()
    b = wear(b, "bruno", give(b, make("sword", 9, Gear.WHITE, [], {"atk": 16})))
    var wand := give(b, make("wand", 9, Gear.BLUE, [["dmg", 0.051]], {"spell": 16}, {"lean": "spell"}))
    var g := gain(b, "bruno", wand)
    check(g.ok and float(g.gain) < 0.0 and not g.better, "the wand is worse for Bruno: %s" % [g])
    var r := Gear.auto_equip(b, "bruno", data)
    check(not r.ok and r.code == "nothing_better" and Gear.item(b, str(Gear.worn_of(b, "bruno").main)).type == "sword", "一键换装 keeps the sword: %s" % [r.get("code", "")])
    # For Nick (no main hand yet) the wand is better and 一键换装 puts it on.
    check(gain(b, "nick", wand).better, "the wand is better for Nick")
    var rn := Gear.auto_equip(b, "nick", data)
    check(rn.ok and str(Gear.worn_of(rn.body, "nick").get("main", "")) == wand, "一键换装 gives Nick the wand")
    # With nothing in the main hand Bruno still gains a little from the wand (伤害 +5.1 %): an empty slot
    # takes anything of use (fill_empty), but a sword is better still.
    var e := body()
    var w2 := give(e, make("wand", 9, Gear.BLUE, [["dmg", 0.051]], {"spell": 16}, {"lean": "spell"}))
    var sw := give(e, make("sword", 9, Gear.WHITE, [], {"atk": 16}))
    var re := Gear.auto_equip(e, "bruno", data)
    check(re.ok and str(Gear.worn_of(re.body, "bruno").main) == sw and Gear.place(re.body, w2) == "bag", "an empty main hand: the sword, not the wand")
    # Review V-397: with no sword at all, a wand with a crit affix (of use to a warrior) still does not
    # fill Bruno's empty main hand: an empty slot takes any gain only from an item of his lean or none.
    var z := body()
    var cw := give(z, make("wand", 9, Gear.BLUE, [["crit", 0.03]], {"spell": 16}, {"lean": "spell"}))
    var gz := gain(z, "bruno", cw)
    check(float(gz.gain) > 0.0 and float(gz.gain) < 0.01 and not gz.better and not Gear.auto_equip(z, "bruno", data).ok,
        "an empty main hand: a crit wand gains a little but is not 更好 for Bruno (%s)" % [gz])
    check(gain(z, "nick", cw).better, "(and is for Nick)")

func test_jewel_and_hood():
    var b := body()
    var res := {"res_frost": 10, "res_fire": 10, "res_arcane": 10, "res_nature": 10}
    b = wear(b, "bruno", give(b, make("necklace", 9, Gear.WHITE, [], res)))
    b = wear(b, "bruno", give(b, make("helm", 9, Gear.WHITE, [], {"armor": 10, "hp": 15})))
    var neck := give(b, make("necklace", 9, Gear.BLUE, [["spell", 6]], res, {"lean": "spell"}))
    var hood := give(b, make("hood", 9, Gear.BLUE, [["spell", 6]], {"armor": 10, "hp": 15}, {"lean": "spell"}))
    check(not gain(b, "bruno", neck).better and near(float(gain(b, "bruno", neck).gain), 0.0), "a spell necklace: nothing for Bruno")
    check(not gain(b, "bruno", hood).better, "a spell hood over the same helm: nothing for Bruno")
    var r := Gear.auto_equip(b, "bruno", data)
    check(not r.ok and Gear.place(b, neck) == "bag" and Gear.place(b, hood) == "bag", "一键换装 leaves both in the bag")
    # The old score put them on (blue beats white): the case the card is about.
    check(Gear.score(Gear.item(b, neck)) > Gear.score(Gear.item(b, str(Gear.worn_of(b, "bruno").neck))), "(the old score ranked the blue one higher)")
    # 余烬之心 (fire legend) on Bruno: its rule counts 0 (no fire skill); against a necklace with 攻击 it loses.
    var c := body()
    c = wear(c, "bruno", give(c, make("necklace", 9, Gear.BLUE, [["atk", 6]], res)))
    var em := give(c, make("necklace", 9, Gear.ORANGE, [], {"res_frost": 11, "res_fire": 11, "res_arcane": 11, "res_nature": 11},
        {"legend": "ember_heart", "name": "余烬之心", "lean": "spell", "fixed": [["spell_fire", 12], ["crit", 0.03]]}))
    check(not gain(c, "bruno", em).better and gain(c, "nick", em).better, "余烬之心: not for Bruno (攻击 necklace on), better for Nick")
    check(not Gear.auto_equip(c, "bruno", data).ok, "一键换装 keeps Bruno's necklace")
    # Not even over a plain white necklace: its crit and the x1.15 resistances are of use, but the fire rule
    # is wasted on a warrior (rule_waste), so it is not 更好 for Bruno.
    var e := body()
    e = wear(e, "bruno", give(e, make("necklace", 9, Gear.WHITE, [], res)))
    var em2 := give(e, Gear.item(c, em).duplicate(true))
    check(not gain(e, "bruno", em2).better and not Gear.auto_equip(e, "bruno", data).ok, "余烬之心 over a white necklace: not for Bruno (%s)" % [gain(e, "bruno", em2)])
    var nw = data.gear.score.rule_waste
    data.gear.score.rule_waste = 0.0
    check(gain(e, "bruno", em2).better, "(with rule_waste 0 its plain stats would make it 更好 by a hair)")
    data.gear.score.rule_waste = nw

func test_weapons():
    # A two-hander against a one-hander and an off hand, both ways.
    var b := body()
    var ham := give(b, make("hammer", 9, Gear.WHITE, [], {"atk": 40}))
    var sw := give(b, make("sword", 9, Gear.WHITE, [], {"atk": 16}))
    var sh := give(b, make("shield", 9, Gear.WHITE, [], {"armor": 15, "hp": 20}))
    var r := Gear.auto_equip(b, "bruno", data)
    var w := Gear.worn_of(r.body, "bruno")
    check(r.ok and str(w.get("main", "")) == ham and not w.has("off"), "a strong two-hander wins over sword and shield: %s" % [w])
    var c := body()
    var ham2 := give(c, make("hammer", 9, Gear.WHITE, [], {"atk": 18}))
    var sw2 := give(c, make("sword", 9, Gear.WHITE, [], {"atk": 16}))
    var sh2 := give(c, make("shield", 9, Gear.WHITE, [], {"armor": 15, "hp": 20}))
    var r2 := Gear.auto_equip(c, "bruno", data)
    var w2 := Gear.worn_of(r2.body, "bruno")
    check(r2.ok and str(w2.get("main", "")) == sw2 and str(w2.get("off", "")) == sh2 and Gear.place(r2.body, ham2) == "bag", "a weak two-hander loses to sword and shield: %s" % [w2])
    # From sword and shield to the strong two-hander: both come off into the bag.
    var d: Dictionary = r2.body
    var big := give(d, make("hammer", 9, Gear.WHITE, [], {"atk": 60}))
    check(gain(d, "bruno", big).better, "the strong hammer over sword and shield: better")
    var r3 := Gear.auto_equip(d, "bruno", data)
    check(r3.ok and str(Gear.worn_of(r3.body, "bruno").main) == big and not Gear.worn_of(r3.body, "bruno").has("off")
        and Gear.place(r3.body, sw2) == "bag" and Gear.place(r3.body, sh2) == "bag", "一键换装 to the hammer: sword and shield back in the bag")
    # Under a two-hander a shield alone is worse (it pushes the hammer out), a better hammer is better.
    var e: Dictionary = r3.body
    var sh3 := give(e, make("shield", 9, Gear.BLUE, [["hp", 20]], {"armor": 20, "hp": 30}))
    check(not gain(e, "bruno", sh3).better and float(gain(e, "bruno", sh3).gain) < 0.0, "a shield under a hammer: worse")
    check(sw != "" and sh != "", "(the first sword and shield stay loose)")
    # An empty main hand next to a worn shield: a weak sword pushes nothing out, so it is better and
    # 一键换装 puts it on too (the hint and the button agree).
    var g := body()
    g = wear(g, "bruno", give(g, make("shield", 9, Gear.WHITE, [], {"armor": 15, "hp": 20})))
    var tiny := give(g, make("sword", 1, Gear.WHITE, [], {"atk": 1}))
    check(gain(g, "bruno", tiny).better and GearScore.plan(g, data, "bruno").puts == [tiny], "a weak sword into an empty main hand: better, and in the plan")

func test_sets():
    # Bruno in 松林战盔 (1 of 4); a plain mail with a little more 生命 against 松林胸甲 (2 of 4: 受伤 -8 %).
    var b := body()
    b = wear(b, "bruno", give(b, set_piece("pine_watch", 0, 9, 5, {"armor": 10, "hp": 15})))
    var plain := give(b, make("mail", 9, Gear.YELLOW, [["hp", 14], ["armor", 6]], {"armor": 15, "hp": 25}))
    var setm := give(b, set_piece("pine_watch", 1, 9, 10, {"armor": 15, "hp": 25}))
    var gp := gain(b, "bruno", plain)
    var gs := gain(b, "bruno", setm)
    check(float(gs.gain) > float(gp.gain) and gs.better, "the set mail (2 pieces) beats the stronger plain one: %s %s" % [gs, gp])
    var r := Gear.auto_equip(b, "bruno", data)
    check(r.ok and str(Gear.worn_of(r.body, "bruno").chest) == setm, "一键换装 makes the 2-piece bonus")
    # Breaking it: a plain mail a little stronger than the set one is not better (the bonus would go).
    var c: Dictionary = r.body
    var plain2 := give(c, make("mail", 9, Gear.YELLOW, [["hp", 15], ["armor", 4]], {"armor": 15, "hp": 25}))
    var g2 := gain(c, "bruno", plain2)
    check(not g2.better and float(g2.gain) < 0.0, "a slightly stronger plain mail would break the set: worse (%s)" % [g2])
    check(not Gear.auto_equip(c, "bruno", data).ok, "一键换装 keeps the set")
    # The set's 2-piece bonus is counted in the score (受伤 -8 % = 8 % 生存).
    var w := GearScore.who(c, data, "bruno")
    var worn := GearScore.worn_map(c, "bruno")
    var with_set := GearScore.score(data, w, worn)
    var parts := {"head": worn.head, "chest": Gear.item(c, plain)}
    check(GearScore.score(data, w, parts) < with_set, "two pieces score above one with a plain mail")
    # Penny's legend (晨祷念珠) counts its rule for a priest and not for Bruno.
    var dawn := make("focus", 9, Gear.ORANGE, [], {"spell": 9}, {"legend": "dawn_beads", "name": "晨祷念珠", "lean": "spell",
        "fixed": [["spell_heal", 8], ["mana_regen", 1]]})
    var pv := GearScore.value(data, GearScore.who(c, data, "penny"), Gear.hero_bonus(data, [dawn]))
    var bv := GearScore.value(data, w, Gear.hero_bonus(data, [dawn]))
    check(float(pv.heal) > 0.08 and float(bv.heal) <= 0.0 and float(bv.total) < float(pv.total), "晨祷念珠: Penny's, not Bruno's (its rule wasted on him): %s / %s" % [pv, bv])

func test_lock_and_bag():
    # A locked loose item is never put on by 一键换装; a locked worn one never comes off.
    var b := body()
    var sw := give(b, make("sword", 9, Gear.WHITE, [], {"atk": 16}))
    b = Gear.set_lock(b, sw, true)
    check(gain(b, "bruno", sw).better and not Gear.auto_equip(b, "bruno", data).ok, "a locked sword: better, but 一键换装 leaves it")
    b = Gear.set_lock(b, sw, false)
    b = wear(b, "bruno", sw)
    b = Gear.set_lock(b, sw, true)
    var big := give(b, make("sword", 9, Gear.YELLOW, [["atk", 6], ["crit", 0.03], ["dmg", 0.05]], {"atk": 18}))
    check(gain(b, "bruno", big).better and not Gear.auto_equip(b, "bruno", data).ok, "the worn sword locked: it stays")
    var ham := give(b, make("hammer", 9, Gear.WHITE, [], {"atk": 60}))
    check(not Gear.auto_equip(b, "bruno", data).ok and Gear.place(b, ham) == "bag", "not even a two-hander pushes a locked main hand out")
    # A full bag: what 一键换装 would push out has nowhere to go, so that one change is refused.
    var f := body()
    f = wear(f, "bruno", give(f, make("sword", 9, Gear.WHITE, [], {"atk": 16})))
    f = wear(f, "bruno", give(f, make("shield", 9, Gear.WHITE, [], {"armor": 15, "hp": 20})))
    while f.kit.bag.size() < Gear.bag_size(data):
        give(f, make("ring", 1, Gear.WHITE, [], {}))
    var st := give(f, make("hammer", 9, Gear.WHITE, [], {"atk": 80}))
    check(f.kit.stash.has(st), "the two-hander waits in the stash")
    var r := Gear.auto_equip(f, "bruno", data)
    check(not r.ok and r.code == "bag_full" and is_same(r.body, f), "a full bag: refused, nothing changes")
    # A hammer worn, a sword waiting in the stash and a shield in the full bag: the sword is refused (the
    # hammer has no cell to go to), so the shield chosen with it is not put on either (it would push the
    # hammer out and leave the main hand empty).
    var h := body()
    var hm := give(h, make("hammer", 9, Gear.WHITE, [], {"atk": 18}))
    h = wear(h, "bruno", hm)
    give(h, make("shield", 9, Gear.BLUE, [["hp", 20]], {"armor": 20, "hp": 30}))
    while h.kit.bag.size() < Gear.bag_size(data):
        give(h, make("ring", 1, Gear.WHITE, [], {}))
    var sw2 := give(h, make("sword", 9, Gear.WHITE, [], {"atk": 17}))
    var p := GearScore.plan(h, data, "bruno")
    check(h.kit.stash.has(sw2) and p.puts.size() == 2, "the plan: sword and shield over the hammer (%s)" % [p.puts])
    var rh := Gear.auto_equip(h, "bruno", data)
    check(not rh.ok and rh.code == "bag_full" and str(Gear.worn_of(rh.body, "bruno").get("main", "")) == hm, "the sword refused: the shield skipped, the hammer kept")

func test_team():
    # Bruno and Penny on the team, Nick on the bench. Penny wears a hood Bruno could use; the bag has a
    # sword (Bruno), a wand (Penny / Nick), a locked helm (Bruno) and a helm for whoever.
    var b := body()
    var hood := give(b, make("hood", 9, Gear.WHITE, [], {"armor": 10, "hp": 15}, {"lean": "spell"}))
    b = wear(b, "penny", hood)
    var nwand := give(b, make("wand", 3, Gear.WHITE, [], {"spell": 6}, {"lean": "spell"}))
    b = wear(b, "nick", nwand)
    var sw := give(b, make("sword", 9, Gear.WHITE, [], {"atk": 16}))
    var wand := give(b, make("wand", 9, Gear.BLUE, [["spell", 5]], {"spell": 16}, {"lean": "spell"}))
    var locked := give(b, make("helm", 9, Gear.YELLOW, [["hp", 20], ["armor", 8], ["dmg_taken", -0.03]], {"armor": 10, "hp": 15}))
    b = Gear.set_lock(b, locked, true)
    var ids: Array = [b.team.lead] + b.team.aids
    var r := GearScore.team_equip(b, ids, data)
    var n: Dictionary = r.body
    check(r.ok and str(Gear.worn_of(n, "bruno").get("main", "")) == sw and str(Gear.worn_of(n, "penny").get("main", "")) == wand,
        "全队换装: the sword for Bruno, the wand for Penny: %s" % [r.changes])
    check(Gear.wearer(n, hood) == "penny" and not Gear.worn_of(n, "bruno").has("head"), "nothing taken off a teammate (Penny keeps the hood)")
    check(Gear.place(n, locked) == "bag", "the locked helm stays in the bag")
    check(Gear.worn_of(n, "nick") == Gear.worn_of(b, "nick"), "Nick (bench) keeps his kit")
    check(r.changes.all(func(c): return c.hero in ["bruno", "penny"]), "changes only for the team")
    # The most raised first: Bruno gains more from the sword (attack from nothing) than Penny from the wand?
    var gb = GearScore.plan(b, data, "bruno").gain
    var gp = GearScore.plan(b, data, "penny").gain
    check(str(r.changes[0].hero) == ("bruno" if float(gb) >= float(gp) else "penny"), "the most raised hero first (%s %s)" % [gb, gp])
    # Again: nothing better left.
    check(not GearScore.team_equip(n, ids, data).ok, "again: nothing better")
    # One wand, two heroes who want it: the one it raises most takes it, the other gets nothing taken.
    var c := body()
    c.team = {"lead": "nick", "aids": ["penny", null]}
    var w1 := give(c, make("wand", 9, Gear.BLUE, [["spell", 5]], {"spell": 16}, {"lean": "spell"}))
    var rc := GearScore.team_equip(c, ["nick", "penny"], data)
    var gn := float(GearScore.plan(c, data, "nick").gain)
    var gq := float(GearScore.plan(c, data, "penny").gain)
    check(rc.ok and rc.changes.size() == 1 and Gear.wearer(rc.body, w1) == ("nick" if gn >= gq else "penny"), "one wand: the most raised hero takes it (%s %s)" % [gn, gq])

func test_data():
    # The table is data: the threshold, the weights and a row change the result.
    var d: Dictionary = Content.load_all()
    d.gear.enabled = true
    var b := body(9, d)
    b = wear(b, "bruno", give(b, make("helm", 9, Gear.WHITE, [], {"armor": 10, "hp": 15}), d), d)
    var h2 := give(b, make("helm", 9, Gear.BLUE, [["hp", 4]], {"armor": 10, "hp": 15}), d)
    var g := gain(b, "bruno", h2, d)
    check(float(g.gain) > 0.005 and float(g.gain) < 0.02, "a helm with 生命 +4: a small gain (%s)" % [g])
    d.gear.score.better = 0.005
    check(gain(b, "bruno", h2, d).better, "threshold 0.5 point: better")
    d.gear.score.better = 0.05
    check(not gain(b, "bruno", h2, d).better and not Gear.auto_equip(b, "bruno", d).ok, "threshold 5 points: not better, nothing to change")
    d.gear.score.better = 0.01
    d.gear.score.weights.warrior = {"dps": 1.0}
    check(near(float(gain(b, "bruno", h2, d).gain), 0.0), "a warrior weighed on 输出 only: 生命 worth nothing")
    d.gear.score.weights.warrior = {"dps": 0.5, "tough": 0.5}
    d.gear.score.stats.spell = [{"to": "dps", "how": "per", "of": "atk"}]
    var wand := give(b, make("wand", 9, Gear.WHITE, [], {"spell": 40}, {"lean": "spell"}), d)
    check(gain(b, "bruno", wand, d).better, "a spell row without the lean gate: the wand counts for Bruno")

# ---- the screens ----

func flow():
    var f = BattleFlow.new(Content.load_all(), {}, SETTINGS, "")
    f.quit()
    f.open_home()
    return f

func grown():
    var f = flow()
    Slots.open_all(f, {"lead": "bruno", "aids": ["penny", "nick"]})
    for s in ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]:
        f.profile.stages[s] = {"stars": {"clear": true, "hp": true, "time": false}, "first": true}
    f.profile.wallet.coins = 5000
    f.save()
    f.open_home()
    return f

func fgive(f, it: Dictionary) -> String:
    return str(Gear.give(f.profile, it, f.data).uid)

func fwear(f, hero: String, uid: String):
    f.profile = wear(f.profile, hero, uid, f.data)

func tap(f, r: Rect2) -> String:
    return f.press(r.get_center(), 0)

func test_pages():
    var f = grown()
    for h in ["bruno", "penny", "nick"]:
        for k in ["head", "neck", "main", "off"]:
            var w := Gear.worn_of(f.profile, h)
            if w.has(k):
                f.profile = Gear.unequip(f.profile, h, k, f.data).body
    var sword := fgive(f, make("sword", 9, Gear.WHITE, [], {"atk": 16}))
    fwear(f, "bruno", sword)
    fwear(f, "bruno", fgive(f, make("helm", 9, Gear.WHITE, [], {"armor": 8, "hp": 12})))
    var wand := fgive(f, make("wand", 9, Gear.BLUE, [["dmg", 0.051]], {"spell": 16}, {"lean": "spell"}))
    f.open_hero("bruno")
    f.hero_segment("gear")
    var m: Dictionary = f.hero_model()
    var slot_of := func(mm, s): return mm.kit.slots.filter(func(x): return x.slot == s)[0]
    check(not slot_of.call(m, "main").better, "Bruno's main hand: no triangle for the wand")
    check(m.tabs.filter(func(t): return t.hero == "nick")[0].better and not m.tabs.filter(func(t): return t.hero == "bruno")[0].better,
        "the wand: Nick's card has the triangle, Bruno's not")
    check(int(m.kit.auto_n) == 0 and tap(f, f.layout("kit_auto")) == "off", "一键换装 grey for Bruno (nothing to change)")
    check(m.kit.team_can, "全队换装 lit (Nick... is on the team and wants the wand)")
    # A better helm for Bruno: the head slot, his card, 一键换装 ▲1.
    var helm := fgive(f, make("helm", 9, Gear.BLUE, [["hp", 10]], {"armor": 10, "hp": 15}))
    m = f.hero_model()
    check(slot_of.call(m, "head").better and m.tabs.filter(func(t): return t.hero == "bruno")[0].better and int(m.kit.auto_n) == 1, "a helm: the head slot, Bruno's card, 一键换装 ▲1")
    # The bag: the helm marked 战, the wand 法; 排序 更好 puts them first.
    check(tap(f, f.layout("hero_talent")) == "bag", "背包")
    var cells: Array = f.kit.bag_model().cells
    var by := {}
    for c in cells:
        by[c.uid] = c
    check(by[helm].better and by[helm].cls == "战" and by[wand].better and by[wand].cls == "法", "bag cells: 战 on the helm, 法 on the wand: %s" % [cells.map(func(c): return [c.uid, c.better, c.cls])])
    for i in range(6):
        fgive(f, make("ring", 1, Gear.WHITE, [], {"crit": 0.0}))
    tap(f, f.layout("kit_sort_btn"))
    check(tap(f, f.layout("kit_sort_btn")) == "sort:better" and f.kit.bag_model().sort_text == "排序：更好", "排序: 品质 → 等级 → 更好")
    var top: Array = f.kit.bag_uids().slice(0, 2)
    check(top.has(helm) and top.has(wand), "更好 first: %s" % [top])
    check(tap(f, f.layout("kit_sort_btn")) == "sort:q", "and back to 品质")
    # The detail: 综合 for the shown hero (Bruno): the helm better, the wand worse.
    f.kit.open_item(helm, "bag")
    var cm: Dictionary = f.kit.item_model().compare
    check(cm.total.better and str(cm.total.text).begins_with("综合 +"), "the helm's detail: %s" % [cm.total])
    f.kit.close()
    f.kit.open_item(wand, "bag")
    cm = f.kit.item_model().compare
    check(cm.total.worse and str(cm.total.text).begins_with("综合 -"), "the wand's detail for Bruno: %s" % [cm.total])
    f.kit.close()
    f.back()
    # The slot list: the better one first and marked.
    var helm2 := fgive(f, make("helm", 9, Gear.WHITE, [], {"armor": 4, "hp": 6}))
    check(tap(f, f.rect(f.ui.layout.kit_doll.head)) == "pick", "the head list")
    var lc: Array = f.kit.open_list("head").cells
    check(lc[0].uid == helm and lc[0].better and lc[0].cls == "战" and lc.size() == 2 and not f.kit.gain_of(lc[1].uid, "bruno").better and lc[1].cls != "战",
        "the list: the better helm first, marked 战; the weaker one only for a hero with an empty head: %s" % [lc.map(func(c): return [c.uid, c.better])])
    check(helm2 != "", "(a weaker helm too)")
    f.kit.close()
    # 一键换装 puts the helm on (the grey sword case untouched), then 全队换装 gives Nick the wand.
    check(tap(f, f.layout("kit_auto")) == "auto" and str(Gear.worn_of(f.profile, "bruno").head) == helm and str(Gear.worn_of(f.profile, "bruno").main) == sword,
        "一键换装: the helm on, the sword kept")
    check(tap(f, f.layout("kit_team")) == "team" and Gear.wearer(f.profile, wand) == "nick" and f.grow_notice.begins_with("全队换装："), "全队换装: %s" % f.grow_notice)
    m = f.hero_model()
    check(not m.kit.team_can and tap(f, f.layout("kit_team")) == "off", "nothing left: 全队换装 grey")
    # 据点's team cards.
    var lone := fgive(f, make("ring", 9, Gear.YELLOW, [["atk", 5], ["crit", 0.03], ["dmg", 0.05]], {"crit": 0.026}))
    f.open_home()
    var home: Array = f.home_model().team
    check(home.filter(func(h): return h.hero == "bruno")[0].better, "据点: Bruno's card has the triangle (a ring): %s" % [home.map(func(h): return [h.hero, h.get("better", false)])])
    f.profile = wear(f.profile, "bruno", lone, f.data)
    check(not f.home_model().team.filter(func(h): return h.hero == "bruno")[0].better, "worn: the triangle goes")
    f.quit()

func test_result():
    # A won run: a chest item better for a hero of the team is marked; one only better for a benched hero
    # is not; 本局拾取 the same.
    var f = grown()
    f.profile.team = {"lead": "bruno", "aids": [null, null]}
    f.roster.team = {"lead": "bruno", "aids": [null, null]}
    f.quit()
    f.new_run("pine_02")
    f.sim.tick_count = 1800
    f.sim._finish("victory", "clear")
    f.step()
    var ch: Dictionary = f.kit.chest_model(f.result_lift())
    check(not ch.is_empty(), "the result has a chest")
    for c in ch.cards:
        var bruno: bool = bool(f.kit.gain_of(str(c.uid), "bruno").get("better", false))
        check(bool(c.better) == bruno, "a chest card marked only when better for Bruno (the team): %s %s" % [c.better, bruno])
    # 本局拾取: a find better for Bruno marked, one for Nick (bench) not, a sold one never.
    var sw := fgive(f, make("sword", 9, Gear.YELLOW, [["atk", 6]], {"atk": 30}))
    var wd := fgive(f, make("staff", 9, Gear.BLUE, [["spell", 6]], {"spell": 40}, {"lean": "spell"}))
    f.receipt["finds"] = [{"uid": sw, "name": "长剑", "q": 2, "slot": "main", "to": "bag", "coins": 0, "key": "a", "kind": "prop"},
        {"uid": wd, "name": "法杖", "q": 1, "slot": "main", "to": "bag", "coins": 0, "key": "b", "kind": "prop"},
        {"uid": "g999", "name": "长剑", "q": 0, "slot": "main", "to": "sold", "coins": 5, "key": "c", "kind": "prop"}]
    var hm: Dictionary = f.haul_model({"outcome": "victory", "haul": {}})
    if hm.is_empty():
        check(false, "the haul shows")
    else:
        var marks: Array = hm.items.map(func(x): return x.better)
        check(marks == [true, false, false], "本局拾取: the sword marked, the staff (Nick, benched) and the sold one not: %s" % [marks])
    f.quit()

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
    Slots.open_all(f, {"lead": "bruno", "aids": ["penny", "nick"]})
    for s in ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]:
        f.profile.stages[s] = {"stars": {"clear": true, "hp": true, "time": false}, "first": true}
    fwear(f, "bruno", fgive(f, make("sword", 9, Gear.WHITE, [], {"atk": 16})))
    fgive(f, make("helm", 9, Gear.BLUE, [["hp", 10]], {"armor": 10, "hp": 15}))
    var lk := fgive(f, make("ring", 9, Gear.BLUE, [["atk", 5]], {"crit": 0.026}))
    f.profile = Gear.set_lock(f.profile, lk, true)
    fgive(f, make("wand", 9, Gear.BLUE, [["dmg", 0.051]], {"spell": 16}, {"lean": "spell"}))
    f.open_home()
    await probe(view, "据点 with the team cards' triangles")
    f.open_hero("bruno")
    f.hero_segment("gear")
    await probe(view, "doll: slot and card triangles, 一键换装 ▲n, 全队换装")
    tap(f, f.layout("hero_talent"))
    await probe(view, "背包 with marks and class glyphs")
    f.kit.open_item(str(f.kit.bag_model().cells[0].uid), "bag")
    await probe(view, "detail with 综合", true)
    f.kit.close()
    root.remove_child(view)
    view.queue_free()

func probe(view, what: String, popup := false):
    view.queue_redraw()
    await process_frame
    await process_frame
    var bad: Array = UiProbe.inside(view, 24, view.ui_popup_from if popup else view.ui_overlay_from, 4)
    check(bad.is_empty(), "%s: %s" % [what, bad.slice(0, 4)])
