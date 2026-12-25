extends SceneTree
# KES-C-101 skill talent trees (design KES-C-94 v2.1 sections 3, 5, 7.1; the KES-C-77 三翼星盘 is
# gone): the three class trees in data/talent_trees.json, the rules (hub thresholds 0 / 5 / 10 /
# 15, prerequisites, one of a group, exclusives for their hero only, points = level + stars - 1
# with the starter's first level free, the free reset), the six builds of design section 5
# point by point, the skill slots, what nodes do in battle, the interim tree page and a kill
# test of the save while points go in and out.
#   godot --headless --path game --script res://tests/talent_tree.gd
const Content = preload("res://src/battle/battle_content.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const HeroSkills = preload("res://src/battle/hero_skills.gd")
const Combat = preload("res://src/battle/combat.gd")
const BattleSim = preload("res://src/battle/battle_sim.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Profile = preload("res://src/meta/profile.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const WaveContent = preload("res://tests/lib/wave_content.gd")
const ROOT := "user://talent_tree_test"
var failures := 0
var checks := 0
var data: Dictionary
var cfg: Dictionary
var kills_mid_commit := 0

# Design section 5 (20 级, 20 点), node by node, and the slot order.
const BUILDS := {
    "冲锋旋风": {"hero": "bruno", "nodes": {"w_whirlwind": 5, "w_whirlwind_up": 1, "w_whirlwind_storm": 1, "w_charge": 5,
        "w_charge_up": 1, "w_charge_shock": 1, "w_war_cry": 3, "w_rage": 1, "w_hone": 1, "w_sweep": 1, "w_wargod": 1},
        "slots": ["charge", "whirlwind", "war_cry"], "hubs": [13, 3, 3, 1]},
    "铁壁守护": {"hero": "bruno", "nodes": {"w_whirlwind": 3, "w_whirlwind_up": 1, "w_whirlwind_blood": 1, "w_vigor": 3,
        "w_shield_wall": 5, "w_shield_wall_up": 1, "w_shield_wall_guard": 1, "w_war_cry": 1, "w_war_cry_up": 1, "w_war_cry_awe": 1,
        "w_precise": 1, "w_hone": 1, "w_undying": 1}, "slots": ["shield_wall", "whirlwind", "war_cry"], "hubs": [7, 10, 2, 1]},
    "冰火控场": {"hero": "astra", "nodes": {"m_fireball": 5, "m_fireball_up": 1, "m_fireball_volley": 1, "m_frost_nova": 3,
        "m_frost_nova_up": 1, "m_frost_nova_freeze": 1, "m_meteor": 3, "m_meteor_up": 1, "m_meteor_rain": 1, "m_fireice": 1,
        "m_insight": 2, "m_star_chain": 1}, "slots": ["meteor", "frost_nova", "fireball"], "hubs": [11, 5, 3, 1]},
    "奥术狙击": {"hero": "nick", "nodes": {"m_fireball": 4, "m_fireball_up": 1, "m_fireball_pyro": 1, "m_meditate": 2,
        "m_arcane_missiles": 5, "m_arcane_missiles_up": 1, "m_arcane_missiles_focus": 1, "m_meteor": 1, "m_mastery": 1,
        "m_insight": 2, "m_quick": 1, "m_arcane_echo": 1}, "slots": ["meteor", "arcane_missiles", "fireball"], "hubs": [7, 8, 4, 1]},
    "圣疗": {"hero": "penny", "nodes": {"p_heal": 5, "p_heal_up": 1, "p_heal_shield": 1, "p_piety": 2, "p_mercy": 1,
        "p_healing_ring": 3, "p_healing_ring_up": 1, "p_healing_ring_sanctuary": 1, "p_blessing": 1, "p_grace": 1, "p_aura": 3,
        "p_revival": 1}, "slots": ["heal", "healing_ring", "blessing"], "hubs": [9, 6, 4, 1]},
    "荆棘战祭": {"hero": "penny", "nodes": {"p_heal": 3, "p_heal_up": 1, "p_heal_quick": 1, "p_thorns": 4, "p_thorns_up": 1,
        "p_thorns_plague": 1, "p_blessing": 3, "p_blessing_up": 1, "p_blessing_song": 1, "p_nature": 1, "p_aura": 3,
        "p_bounce_flask": 1}, "slots": ["heal", "thorns", "blessing"], "hubs": [10, 5, 4, 1]},
}

func check(ok: bool, what: String):
    checks += 1
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Unlocks.all_open = true
    data = Content.load_all()
    cfg = SaveStore.load_config()
    test_tables()
    test_points()
    test_rules()
    test_switch_and_reset()
    test_builds()
    test_slots()
    test_battle_effects()
    test_page()
    test_kill()
    wipe(ProjectSettings.globalize_path(ROOT))
    print("TALENT_TREE failures=%d checks=%d" % [failures, checks])
    quit(1 if failures else 0)

# ---- helpers ----

func body_with(hero: String, lvl: int, stars := 1) -> Dictionary:
    var b := Profile.fresh(data, cfg, "p-test")
    if not b.heroes.owned.has(hero):
        b.heroes.owned[hero] = Heroes.fresh_entry(data, hero, stars)
    b.heroes.owned[hero].level = lvl
    b.heroes.owned[hero].stars = stars
    return b

func entry(b: Dictionary, hero: String) -> Dictionary:
    return Heroes.entry(b, hero, data)

# Puts the wanted points in, in whatever order the rules allow; returns the body (rejections
# leave it as it was).
func spend(b: Dictionary, hero: String, want: Dictionary) -> Dictionary:
    var k := 0
    var moved := true
    while moved:
        moved = false
        for id in want:
            if Heroes.rank(entry(b, hero), id) >= int(want[id]):
                continue
            var r := Heroes.invest(b, "b%d" % k, hero, str(id), data)
            k += 1
            if r.ok:
                b = r.body
                moved = true
    return b

func wipe(dir: String):
    if not DirAccess.dir_exists_absolute(dir):
        return
    for f in DirAccess.get_files_at(dir):
        DirAccess.remove_absolute(dir.path_join(f))
    for d in DirAccess.get_directories_at(dir):
        wipe(dir.path_join(d))
    DirAccess.remove_absolute(dir)

func fresh_dir(name: String) -> String:
    var d := ProjectSettings.globalize_path(ROOT).path_join(name)
    wipe(d)
    DirAccess.make_dir_recursive_absolute(d)
    return d

# The node needs exactly 1 point in id.
func needs(n: Dictionary, id: String) -> bool:
    return n.req.size() == 1 and str(n.req[0][0]) == id and int(n.req[0][1]) == 1

# ---- the tables ----

func test_tables():
    var t: Dictionary = data.talent_trees
    check(t.hubs.map(func(h): return int(h.need)) == [0, 5, 10, 15], "4 hubs, thresholds 0 / 5 / 10 / 15")
    check(t.trees.keys() == ["warrior", "mage", "priest"], "one tree per class")
    for c in t.trees:
        var nodes: Array = t.trees[c].nodes
        var by := {}
        for n in nodes:
            by[n.id] = n
        var skills: Array = nodes.filter(func(n): return n.kind == "skill")
        check(skills.map(func(n): return n.skill) == data.classes.classes[c].skills, "%s: a skill node for each class skill" % c)
        check(skills.all(func(n): return int(n.max) == 5 and n.req.is_empty()), "%s: skills 1-5, hanging on their hub" % c)
        for sk in skills:
            var up: Array = nodes.filter(func(n): return n.kind == "enhance" and needs(n, sk.id))
            check(up.size() == 1 and int(up[0].max) == 1, "%s: one enhance needs the skill" % sk.id)
            var vars: Array = nodes.filter(func(n): return n.kind == "variant" and up.size() == 1 and needs(n, up[0].id))
            check(vars.size() == 2 and vars[0].group == vars[1].group and vars.all(func(n): return int(n.max) == 1),
                "%s: two variants, one of a group, need the enhance" % sk.id)
        var roots: Array = nodes.filter(func(n): return n.kind == "passive" and n.req.is_empty())
        check(roots.size() == 3 and roots.map(func(n): return int(n.hub)) == [1, 2, 3], "%s: a root passive on hubs 1-3" % c)
        for r in roots:
            var kids: Array = nodes.filter(func(n): return n.kind == "passive" and needs(n, r.id))
            check(kids.size() == 2 and kids.all(func(n): return int(n.max) == 3 and int(n.hub) == int(r.hub)), "%s: two child passives (1-3) need it" % r.id)
        var keys: Array = nodes.filter(func(n): return n.kind == "key")
        check(keys.size() == 2 and keys.all(func(n): return int(n.hub) == 3 and n.group == keys[0].group), "%s: key passives, one of two, hub 3" % c)
        var legends: Array = nodes.filter(func(n): return n.kind == "legend")
        check(legends.all(func(n): return int(n.hub) == 4 and n.group == legends[0].group), "%s: legends, one of a group, hub 4" % c)
        var full := 0
        for n in nodes:
            if n.kind in ["skill", "enhance", "passive"]:
                full += int(n.max)
        full += 4 + 1 + 1 - 1      # a variant a skill, a key, a legend; the starter's first level is free
        check(full == 56, "%s: 56 points to fill the tree (design 3): %d" % [c, full])
        check(nodes.all(func(n): return n.has("pos") and n.pos.size() == 2), "%s: big tree coordinates for every node" % c)
        check(nodes.all(func(n): return n.kind == "skill" or not n.get("fx", []).is_empty()), "%s: every node but a skill does something" % c)
    var ex: Array = []
    for c in t.trees:
        for n in t.trees[c].nodes:
            if n.has("hero"):
                ex.append([n.id, n.hero, n.needs_skill])
    check(ex == [["m_arcane_echo", "nick", "arcane_missiles"], ["m_star_chain", "astra", "fireball"], ["p_bounce_flask", "penny", "heal"]],
        "exclusives (design 7.1): 奥术回响 尼克/飞弹, 星链 阿斯特拉/火球, 弹跳药瓶 佩妮/治疗术: %s" % [ex])

# ---- points ----

func test_points():
    var b := body_with("bruno", 1)
    var e := entry(b, "bruno")
    check(e.nodes == {"w_whirlwind": 1} and e.slots == ["whirlwind", null, null], "new Bruno: 旋风斩 learned and slotted")
    check(Heroes.points_total(e) == 1 and Heroes.points_spent(e, data, "bruno") == 0 and Heroes.points_free(e, data, "bruno") == 1,
        "level 1: 1 point, the starter's level is free")
    b = body_with("bruno", 12, 3)
    check(Heroes.points_total(entry(b, "bruno")) == 14, "12 级 3 星: 12 + 2 = 14 points (1 a star above the first)")
    var r := Heroes.invest(b, "a", "bruno", "w_whirlwind", data)
    check(r.ok and Heroes.rank(entry(r.body, "bruno"), "w_whirlwind") == 2 and Heroes.points_spent(entry(r.body, "bruno"), data, "bruno") == 1,
        "旋风斩 2 级 costs one point")
    check(r.receipt.op == "invest" and r.body.ops.size() == 1 and Heroes.invest(r.body, "a", "bruno", "w_whirlwind", data).duplicate,
        "a receipt per request; the same request again changes nothing")

func test_rules():
    var b := body_with("bruno", 30, 5)
    var e := entry(b, "bruno")
    var hub2 := Heroes.block(e, data, "bruno", "w_war_cry")
    check(hub2.code == "hub" and hub2.args == [5, 0], "hub 2 needs 5 points in hub 1: %s" % [hub2])
    check(Heroes.block(e, data, "bruno", "w_whirlwind_up").code == "", "旋风斩·强化: the skill is learned")
    check(Heroes.block(e, data, "bruno", "w_charge_up").code == "req", "冲锋·强化 needs 冲锋")
    check(Heroes.block(e, data, "bruno", "w_bloodlust").code == "req", "血性 needs 强健 >= 1")
    check(Heroes.block(e, data, "bruno", "m_fireball").code == "unknown", "another class's node is not in Bruno's tree")
    b = spend(b, "bruno", {"w_whirlwind": 5, "w_vigor": 1})
    check(Heroes.block(entry(b, "bruno"), data, "bruno", "w_war_cry").code == "", "4 + 1 = 5 in hub 1: hub 2 open")
    check(Heroes.block(entry(b, "bruno"), data, "bruno", "w_whirlwind").code == "maxed", "旋风斩 5 级: maxed")
    check(Heroes.block(entry(b, "bruno"), data, "bruno", "w_rage").code == "hub", "hub 3 needs 10")
    var n := body_with("nick", 30, 5)
    check(Heroes.block(entry(spend(n, "nick", {"m_fireball": 5, "m_frost_nova": 5, "m_meditate": 3, "m_arcane_missiles": 2}), "nick"),
        data, "nick", "m_star_chain").code in ["hub", "hero"], "星链 is not Nick's")
    var full := spend(n, "nick", {"m_fireball": 5, "m_frost_nova": 5, "m_meditate": 3, "m_scorch": 3, "m_chill": 3})
    check(Heroes.block(entry(full, "nick"), data, "nick", "m_star_chain").code == "hero" and Heroes.block(entry(full, "nick"), data, "nick", "m_arcane_echo").code == "",
        "hub 4 lit: 星链 阿斯特拉 only (hero), 奥术回响 Nick's")
    var poor := body_with("penny", 1)
    var pr := Heroes.invest(poor, "x", "penny", "p_heal", data)
    check(pr.ok, "Penny 1 级: her one point")
    var no := Heroes.invest(pr.body, "y", "penny", "p_thorns", data)
    check(not no.ok and no.code == "points" and no.body == pr.body, "no point left: refused, nothing changes")

func test_switch_and_reset():
    var b := spend(body_with("bruno", 10), "bruno", {"w_whirlwind": 2, "w_whirlwind_up": 1, "w_whirlwind_blood": 1})
    var e := entry(b, "bruno")
    var before := Heroes.points_free(e, data, "bruno")
    check(Heroes.block(e, data, "bruno", "w_whirlwind_storm").code == "" and Heroes.sibling_lit(e, data, "w_whirlwind_storm") == "w_whirlwind_blood",
        "风暴 can be picked instead of 血旋")
    var r := Heroes.invest(b, "sw", "bruno", "w_whirlwind_storm", data)
    var e2 := entry(r.body, "bruno")
    check(r.ok and r.receipt.switched == "w_whirlwind_blood" and Heroes.rank(e2, "w_whirlwind_storm") == 1 and Heroes.rank(e2, "w_whirlwind_blood") == 0
        and Heroes.points_free(e2, data, "bruno") == before, "改选: the point moves over, no cost, only one of the two lit")
    b = spend(r.body, "bruno", {"w_charge": 2})
    var spent := Heroes.points_spent(entry(b, "bruno"), data, "bruno")
    var rs := Heroes.reset(b, "reset", "bruno", data)
    var e3 := entry(rs.body, "bruno")
    check(rs.ok and int(rs.receipt.refund) == spent and e3.nodes == {"w_whirlwind": 1} and Heroes.points_free(e3, data, "bruno") == 10
        and int(rs.body.wallet.coins) == int(b.wallet.coins), "重置: free, every point back, the starter stays at 1")
    check(e3.slots == ["whirlwind", null, null], "the slots keep only what is still learned")
    var again := Heroes.reset(rs.body, "reset2", "bruno", data)
    check(not again.ok and again.code == "nothing", "nothing to give back: refused")

func test_builds():
    for name in BUILDS:
        var bd: Dictionary = BUILDS[name]
        var hero: String = bd.hero
        var b := spend(body_with(hero, 20), hero, bd.nodes)
        var e := entry(b, hero)
        var miss: Array = []
        for id in bd.nodes:
            if Heroes.rank(e, id) != int(bd.nodes[id]):
                miss.append("%s %d/%d" % [id, Heroes.rank(e, id), int(bd.nodes[id])])
        check(miss.is_empty(), "%s (%s): every node point in (design 5): %s" % [name, hero, miss])
        check(Heroes.points_spent(e, data, hero) == 20 and Heroes.points_free(e, data, hero) == 0, "%s: 20 points at 20 级" % name)
        var per := []
        for hub in [1, 2, 3, 4]:
            per.append(Heroes.points_in(e, data, hero, hub) - Heroes.points_in(e, data, hero, hub - 1))
        check(per == bd.hubs, "%s: points per hub %s (design %s)" % [name, per, bd.hubs])
        for i in range(3):
            b = Heroes.set_slot(b, hero, i, bd.slots[i], data).body
        check(Heroes.clean_slots(entry(b, hero), data, hero) == bd.slots, "%s: slots %s" % [name, bd.slots])
        # The build fights: its rows in slot order, its rules on.
        var lo := Heroes.loadout_of(b, hero, data)
        var rows := Heroes.slot_rows(data, hero, lo)
        check(rows.map(func(r): return r.id) == bd.slots, "%s: casts in slot order" % name)
        var ex := ""
        for id in bd.nodes:
            if Heroes.node(data, id).has("hero"):
                ex = id
        if ex != "":
            check(Heroes.active_nodes(data, hero, lo).has(ex), "%s: %s works for %s" % [name, ex, hero])
    # 星链 is Astra's only: Nick cannot take the 冰火控场 legend.
    var nb := spend(body_with("nick", 20), "nick", BUILDS["冰火控场"].nodes)
    check(Heroes.rank(entry(nb, "nick"), "m_star_chain") == 0 and Heroes.points_free(entry(nb, "nick"), data, "nick") == 1, "星链 refused for Nick (专属只给本人)")

func test_slots():
    var b := spend(body_with("bruno", 10), "bruno", {"w_charge": 1})
    check(entry(b, "bruno").slots == ["whirlwind", "charge", null], "a newly learned skill takes the first empty slot")
    b = spend(b, "bruno", {"w_whirlwind": 5, "w_vigor": 1, "w_shield_wall": 1, "w_war_cry": 1})
    check(entry(b, "bruno").slots == ["whirlwind", "charge", "shield_wall"] and Heroes.learned(entry(b, "bruno"), data, "bruno").size() == 4,
        "slots full: the fourth skill is learned but not slotted")
    var r := Heroes.set_slot(b, "bruno", 0, "war_cry", data)
    check(r.ok and entry(r.body, "bruno").slots == ["war_cry", "charge", "shield_wall"], "war cry into slot 1, whirlwind off")
    r = Heroes.set_slot(r.body, "bruno", 2, "war_cry", data)
    check(entry(r.body, "bruno").slots == ["shield_wall", "charge", "war_cry"], "moving a slotted skill swaps the two slots")
    var bad := Heroes.set_slot(body_with("bruno", 1), "bruno", 1, "charge", data)
    check(not bad.ok and bad.code == "not_learned", "only learned skills go into a slot")

func sim_with(heroes: Dictionary, t: Dictionary):
    var s = BattleSim.new(WaveContent.load_all(), "pine_01", {"team": t, "heroes": heroes, "seed": 3})
    return s

func test_battle_effects():
    # Stat nodes: 强健 3 +15% HP, 坚甲 2 +30 armor, 磨砺 1 +3 attack.
    var lo := {"level": 20, "stars": 1, "nodes": {"w_whirlwind": 1, "w_vigor": 3, "w_plate": 2, "w_hone": 1}, "slots": ["whirlwind", null, null]}
    var st := Heroes.stats(data, "bruno", lo)
    check(absf(float(st.hp_pct) - 0.15) < 0.001 and absf(float(st.armor) - (20 + 38 + 30)) < 0.001 and absf(float(st.atk) - (10 + 19 + 3)) < 0.001,
        "stat nodes add their points: HP +15%, armor 88, attack 32")
    var s = sim_with({"bruno": lo}, {"lead": "bruno", "aids": [null, null]})
    check(s.heroes[0].max_hp == roundi(160 * (1 + 0.04 * 19) * 1.15), "max HP in battle with 强健: %d" % s.heroes[0].max_hp)
    # Ability nodes: 旋风斩·强化 cooldown 6 -> 5, 横扫 2 radius x1.1, 风暴 a 2 s channel x1.3.
    var lo2 := {"level": 20, "stars": 1, "nodes": {"w_whirlwind": 1, "w_whirlwind_up": 1, "w_whirlwind_storm": 1, "w_hone": 1, "w_sweep": 2},
        "slots": ["whirlwind", null, null]}
    var w := Heroes.skill_row(data, "bruno", "whirlwind", lo2)
    check(absf(float(w.cooldown) - 5.0) < 0.001 and absf(float(w.radius) - 99.0) < 0.001 and absf(float(w.channel) - 2.0) < 0.001
        and absf(float(w.base) - 18 * 1.3) < 0.001 and Combat.parts(data, w) == 4, "强化 -1 s, 横扫 +10% radius, 风暴 2 s in 4 parts, base x1.3")
    # Rules: the build's rule effects reach the battle.
    var r := Heroes.rules(data, "bruno", {"level": 20, "nodes": {"w_whirlwind": 1, "w_wargod": 1, "w_recoil": 2, "w_plate": 1}, "slots": []})
    check(r.has("war_god") and r.has("recoil") and absf(float(r.recoil.ratio) - 0.06) < 0.001, "rules: 战神, 反震 2 = 6%%: %s" % [r])
    # Exclusive needs its skill slotted: 星链 off without 火球.
    var a := {"level": 20, "stars": 1, "nodes": {"m_fireball": 1, "m_star_chain": 1}, "slots": [null, null, null]}
    check(not Heroes.active_nodes(data, "astra", a).has("m_star_chain"), "星链 off while 火球 is not slotted (需要装备火球)")
    a.slots = ["fireball", null, null]
    check(Heroes.active_nodes(data, "astra", a).has("m_star_chain") and not Heroes.active_nodes(data, "nick", a).has("m_star_chain"),
        "on for Astra with 火球, never for Nick")
    # 战神 in battle: the charge ends in a free whirlwind.
    var wg := {"level": 20, "stars": 1, "nodes": {"w_whirlwind": 1, "w_charge": 1, "w_wargod": 1}, "slots": ["charge", null, null]}
    var s2 = sim_with({"bruno": wg}, {"lead": "bruno", "aids": [null, null]})
    for x in s2.waves:
        x.spawned = true
        x.cleared = true
    s2.center = Vector2(360, 700)
    s2.goal = s2.center
    s2.heroes[0].p = s2.center
    s2.heroes[0].stats.offset = [0, 0]
    s2.heroes[0].stats.range = 9999.0
    s2.heroes[0].cd = 1000000
    for p in [Vector2(360, 850), Vector2(320, 860)]:
        var m: Dictionary = s2._make_enemy("goblin", p, 0)
        m.hp = 99999.0
        m.cd = 1000000
        m.bcd = 1000000
        s2.mobs.append(m)
    var ev: Array = []
    for i in range(90):
        s2.step()
        ev.append_array(s2.drain_events())
    var casts: Array = ev.filter(func(e): return e.type == "skill").map(func(e): return [e.skill, bool(e.get("war_god", false))])
    check(casts.size() >= 2 and casts[0] == ["charge", false] and casts[1] == ["whirlwind", true], "战神: 冲锋 then a free 旋风斩: %s" % [casts])
    check(roundi(float(s2.heroes[0].combat.mana)) > 100 - 15 - 20, "the free whirlwind costs no mana")

func flow_at(b: Dictionary):
    var f = BattleFlow.new()
    f.profile = Profile.normalize(b)
    f.quit()
    f.open_home()
    return f

func test_page():
    var b := body_with("bruno", 3)
    var f = flow_at(b)
    var L: Dictionary = f.ui.layout
    check(f.press(BattleFlow.rect(L.home_tabs.talent).get_center(), 0) == "tree" and f.overlay == "tree" and f.tree_hero == "bruno",
        "天赋 tab: Bruno's tree")
    var m: Dictionary = f.tree_model()
    check(m.free == 3 and m.points_line == "已投 0 / 3 点" and m.hero_line == "布鲁诺 · 战士", "header: 3 free points, 布鲁诺 · 战士")
    # KES-C-102: one canvas for the whole tree (no page tabs); it opens on hub 1, the only lit one.
    var ids: Array = m.nodes.map(func(n): return n.id)
    var hub1: Array = Heroes.tree_ids(data, "bruno").filter(func(id): return int(Heroes.node(data, id).hub) == 1)
    check(m.hubs.size() == 4 and not m.has("tabs") and hub1.all(func(id): return ids.has(id)), "hub 1's %d nodes on the canvas" % hub1.size())
    check(ids.has("w_charge") and m.nodes.filter(func(n): return n.id == "w_whirlwind")[0].state == "more", "旋风斩 lit (more), 冲锋 on the canvas")
    var cr: Rect2 = f.tree_node_rect("w_charge")
    check(f.press(cr.get_center(), 0) == "focus" and f.tree_focus == "w_charge" and f.tree_model().detail.button == "学会 ◆1", "tap 冲锋: 学会 ◆1")
    f.release(0)
    check(f.press(f.layout("tree_act").get_center(), 0) == "unlock" and Heroes.rank(entry(f.profile, "bruno"), "w_charge") == 1
        and entry(f.profile, "bruno").slots == ["whirlwind", "charge", null], "学会: 冲锋 learned, into slot 2")
    check(f.tree_model().detail.extra == "第 2 格", "the detail names its slot")
    f.tree_tap("w_war_cry")
    check(f.tree_model().detail.button == "未开放" and f.press(f.layout("tree_act").get_center(), 0) == "rejected"
        and f.grow_notice == "要前面合计投 5 点（已投 1）", "hub 2 shut: refused with the reason")
    check(f.press(f.layout("page_side").get_center(), 0) == "confirm" and f.tree_model().confirm and f.tree_model().confirm_note == "布鲁诺 · 返还 ◆1",
        "重置 asks first")
    check(f.press(BattleFlow.rect(L.tree_confirm.yes).get_center(), 0) == "reset" and entry(f.profile, "bruno").nodes == {"w_whirlwind": 1},
        "重置: back to the starter")
    # Two heroes: the header's hero switches.
    var b2 := body_with("penny", 2)
    var f2 = flow_at(b2)
    f2.open_tree()
    check(f2.tree_heroes() == ["bruno", "penny"] and f2.press(f2.layout("tree_hero").get_center(), 0) == "hero" and f2.tree_hero == "penny"
        and f2.tree_model().hero_line == "佩妮 · 祭祀", "a tap on the header's hero shows the next hero")
    check(f2.dots().talent, "free points: red dot on 天赋")

func test_kill():
    var dir := fresh_dir("kill")
    var exe := OS.get_executable_path()
    var proj := ProjectSettings.globalize_path("res://")
    var rng := RandomNumberGenerator.new()
    rng.seed = 77
    var seen := {"none": 0, "seeded": 0, "lit": 0, "reset": 0}
    for i in range(6):
        var sub := dir.path_join("k%d" % i)
        DirAccess.make_dir_recursive_absolute(sub)
        var pid := OS.create_process(exe, ["--headless", "--path", proj, "--script", "res://tests/talent_writer.gd", "--", sub, "15"])
        check(pid > 0, "writer started")
        var t0 := Time.get_ticks_msec()
        while Time.get_ticks_msec() - t0 < 15000 and DirAccess.get_directories_at(sub).size() < 2:
            OS.delay_msec(5)
        OS.delay_msec(rng.randi_range(0, 30))
        check(OS.kill(pid) == OK, "writer %d killed" % i)
        OS.delay_msec(50)
        for d in DirAccess.get_directories_at(sub):
            var p := sub.path_join(d)
            if FileAccess.file_exists(p.path_join("profile.tmp")):
                kills_mid_commit += 1
            var o := SaveStore.new(p).open_profile(data, BattleFlow.new_id.bind("p"))
            var b: Dictionary = o.body
            check(o.notice == "" and Profile.check(b) == "", "kill %d/%s: complete profile (%s)" % [i, d, o.notice])
            var e := entry(b, "bruno")
            var state := "none"
            match int(b.rev):
                0:
                    check(int(e.level) == 1, "kill %d/%s: nothing committed yet" % [i, d])
                1:
                    state = "seeded"
                    check(int(e.level) == 3 and e.nodes == {"w_whirlwind": 1} and b.ops.is_empty(), "kill %d/%s: seeded" % [i, d])
                2:
                    state = "lit"
                    check(e.nodes == {"w_whirlwind": 1, "w_charge": 1} and b.ops.size() == 1 and Heroes.points_free(e, data, "bruno") == 2,
                        "kill %d/%s: 冲锋 learned, 1 point spent" % [i, d])
                3:
                    state = "reset"
                    check(e.nodes == {"w_whirlwind": 1} and b.ops.size() == 2 and Heroes.points_free(e, data, "bruno") == 3,
                        "kill %d/%s: reset, every point back" % [i, d])
                _:
                    check(false, "kill %d/%s: unexpected rev %d" % [i, d, b.rev])
            seen[state] += 1
    check(seen.reset >= 6, "every writer reset at least once: %s" % [seen])
    print("TALENT_KILL kills=6 folders=%s tmp_left_at_kill=%d" % [seen, kills_mid_commit])
