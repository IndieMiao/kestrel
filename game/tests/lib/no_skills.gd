extends RefCounted
# KES-C-101 test helpers for mechanics tests whose subject is not the hero classes (guards,
# barrels, waves, enemy attacks, the boss, upgrades). They were written against the K02-K04 hero:
# a flat follow.json normal attack (damage, cd, range, instant after the wind-up), no armor, no
# crits, a lead skill they switched off with lead_cd = NEVER.
#   off(s):    every hero's skill slots off, so only normal attacks deal hero damage.
#   legacy(s): off(s), and each hero's normal attack back to its follow.json numbers (an instant
#              hit of exactly that damage every cd seconds, range as before), armor, crit and
#              power 0, so the enemy-side numbers those tests pin hold as they were. The class
#              attacks themselves are covered by tests/k04_skills.gd.
static func off(s):
    for h in s.heroes:
        h.combat.slots = []

static func legacy(s):
    off(s)
    var k := float(s.data.get("classes", {}).get("damage_scale", 1.0))
    for h in s.heroes:
        var f: Dictionary = s.data.follow.heroes[str(h.stats.id)]
        var b: Dictionary = h.basic.duplicate(true)
        b.base = float(f.damage) / k
        b.lm = 1.0
        b.delivery = "melee"
        b.school = "physical"
        b.can_crit = false
        h.basic = b
        h.stats.cd = float(f.cd)
        h.stats.range = float(f.range)
        for st in ["atk", "spell", "armor", "crit", "spell_arcane"]:
            h.combat.stats[st] = 0.0
        h.combat.stats.atk_speed = 1.0
