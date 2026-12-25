extends RefCounted
# KES-C-97: enemy attacks are rows of the skill table (data/abilities.json, Content.load_all()
# "abilities"); a battle.json unit only lists them (slots, basic, trial) and a boss kit maps its
# moves to them (kit.skills). Helpers for tests that read or change those rows on a content copy.

# The row (the table's own Dictionary, so changes stick) of a unit's warned slot i (0: the first
# in priority order, -1: the last).
static func slot(c: Dictionary, uid: String, i := -1) -> Dictionary:
    var slots: Array = c.battle.units[uid].slots
    return row(c, slots[i if i >= 0 else slots.size() + i])

static func basic(c: Dictionary, uid: String) -> Dictionary:
    return row(c, c.battle.units[uid].basic)

static func trial(c: Dictionary, uid: String) -> Dictionary:
    return row(c, c.battle.units[uid].trial)

# A kit move's row (kit.skills[sid]).
static func kit(c: Dictionary, kit_id: String, sid: String) -> Dictionary:
    return row(c, c.battle.boss_kits[kit_id].skills[sid])

static func row(c: Dictionary, ref) -> Dictionary:
    return c.abilities.abilities[str(ref.get("id", "")) if ref is Dictionary else str(ref)]

# Every warned skill (and rivet trial) of uid gets cooldown sec: cd 999 on every unit is "after
# its first attack an enemy never attacks again".
static func set_cd(c: Dictionary, uid: String, sec: float):
    var u: Dictionary = c.battle.units[uid]
    var refs: Array = u.get("slots", []).duplicate()
    if u.has("trial"):
        refs.append(u.trial)
    for r in refs:
        row(c, r).cooldown = sec

# All units: no more attacks after the first (cd 999) and, with basic false, no normal attacks.
static func quiet(c: Dictionary, basic := true):
    for uid in c.battle.units:
        set_cd(c, uid, 999)
        if not basic:
            c.battle.units[uid].erase("basic")
