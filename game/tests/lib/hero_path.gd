extends RefCounted
# KES-C-101 test helper: the hero loadouts a player has on first reaching each chapter 1 stage
# (first clears only, in order; design KES-C-94 v2.1 section 6 levels and gifts) and a plain
# way to spend talent points (PATH: the first node of the class list that takes a point, again
# and again; the first slots fill as skills are learned). It stands for no real player: the
# scripted balance runs (tests/c39_*.gd, docs/plans/C-101.md) use it so every class fights with
# the levels and skills the design expects there.
const Heroes = preload("res://src/meta/heroes.gd")
const Content = preload("res://src/battle/battle_content.gd")

# Points in order, per class: learn the second skill, level both, the first passive, the
# enhancements, then the hub 2 skills.
const PATH := {
    "warrior": ["w_charge", "w_whirlwind", "w_whirlwind", "w_charge", "w_vigor", "w_whirlwind_up", "w_charge_up",
        "w_whirlwind_blood", "w_charge_shock", "w_shield_wall", "w_whirlwind", "w_charge", "w_shield_wall_up",
        "w_war_cry", "w_vigor", "w_plate", "w_shield_wall", "w_plate", "w_shield_wall", "w_vigor"],
    "mage": ["m_frost_nova", "m_fireball", "m_fireball", "m_frost_nova", "m_meditate", "m_fireball_up", "m_frost_nova_up",
        "m_fireball_volley", "m_frost_nova_freeze", "m_meteor", "m_fireball", "m_meteor", "m_arcana", "m_meteor_up",
        "m_arcane_missiles", "m_fireball", "m_meteor", "m_arcana", "m_frost_nova", "m_meteor_rain"],
    "priest": ["p_thorns", "p_heal", "p_heal", "p_thorns", "p_piety", "p_heal_up", "p_thorns_up", "p_heal_shield",
        "p_thorns_plague", "p_healing_ring", "p_heal", "p_blessing", "p_healing_ring", "p_healing_ring_up", "p_fortitude",
        "p_heal", "p_healing_ring", "p_blessing", "p_thorns", "p_piety"],
}
const STAGES := ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]

static var _data := {}

static func data() -> Dictionary:
    if _data.is_empty():
        _data = Content.load_all()
    return _data

# A body holding hero at level and stars with the PATH points spent (as many as it has).
static func spend(d: Dictionary, hero: String, lvl: int, stars := 1) -> Dictionary:
    var e := Heroes.fresh_entry(d, hero, stars)
    e.level = lvl
    var b := {"heroes": {"owned": {hero: e}, "loans": {}}, "ops": []}
    var k := 0
    for id in PATH[Heroes.class_id(d, hero)]:
        if Heroes.points_free(Heroes.entry(b, hero, d), d, hero) <= 0:
            break
        var r := Heroes.invest(b, "path:%d" % k, hero, str(id), d)
        k += 1
        if r.ok:
            b = r.body
    return b

static func loadout(d: Dictionary, hero: String, lvl: int, stars := 1) -> Dictionary:
    return Heroes.loadout_of(spend(d, hero, lvl, stars), hero, d)

# {stage: {hero: level}} on first reaching each stage, first clears only: every fielded hero
# gets the stage XP (catch-up x2 when under the top level), gifts join at level 1.
static func levels(d: Dictionary = {}) -> Dictionary:
    if d.is_empty():
        d = data()
    var b := {"heroes": {"owned": {"bruno": Heroes.fresh_entry(d, "bruno")}, "loans": {}}}
    var team: Array = ["bruno"]
    var out := {}
    for st in STAGES:
        var lv := {}
        for id in team:
            lv[id] = Heroes.level(b, id, d)
        out[st] = lv
        Heroes.book_xp(b, team, Heroes.stage_xp(d, st, true, true), d)
        var g := str(d.team.get("gifts", {}).get(st, ""))
        if g != "" and Heroes.grant(b, g, d):
            team.append(g)
    return out

# BattleSim options.heroes for stage (the team's levels on first reaching it).
static func stage_heroes(stage: String, d: Dictionary = {}) -> Dictionary:
    if d.is_empty():
        d = data()
    var lv: Dictionary = levels(d)[stage]
    var out := {}
    for id in lv:
        out[id] = loadout(d, id, int(lv[id]))
    return out
