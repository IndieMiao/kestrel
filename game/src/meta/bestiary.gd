extends RefCounted
# KES-C-71 monster bestiary: which enemies the profile has met, and what the bestiary page
# lists. Pure logic on plain Dictionaries (data: Content.load_all() with "bestiary"), no Node
# or file access.
#
# data/bestiary.json entries [{id, kind: "mob" | "boss", desc}] in page order; the id is a
# battle.json unit (name from ui.json unit_names, tip from ui.json hints). The profile keeps
# the units it has met in bestiary {unit: 1} (schema 8): every unit that appeared on the field
# during a booked run (BattleSim.result() "met", the boss and its summons included) is added by
# Profile.settle; nothing is ever taken out. Migrating schema 7 fills it from the stages the
# save has already won (stage_units of each), so an old save does not start with an empty book.
const Content = preload("res://src/battle/battle_content.gd")

static func entries(data: Dictionary) -> Array:
    return data.get("bestiary", {}).get("entries", [])

static func ids(data: Dictionary) -> Array:
    return entries(data).map(func(e): return str(e.id))

# Units a stage puts on the field: its field order and waves, the field boss and the units
# its kit summons (KES-C-97: the summon of each kit skill row, abilities = abilities.json; read
# from game/data when not given), in first-seen order. KES-C-131: with dungeon (the default), a
# chapter stage's dungeon block adds its pack units (weights, late weights) and the boss escort, as
# the game plays it now; from_stages leaves them out (a schema 7 save never met the new enemies).
static func stage_units(stage: Dictionary, battle: Dictionary, abilities := {}, dungeon := true) -> Array:
    var out: Array = []
    var add := func(u):
        if u is String and u != "" and not out.has(u):
            out.append(u)
    var field: Dictionary = stage.get("field", {})
    var boss: Dictionary = field.get("boss", {})
    if not boss.is_empty():
        add.call(str(boss.get("unit", "")))
    for u in field.get("order", []):
        add.call(u)
    var kit: Dictionary = battle.get("boss_kits", {}).get(str(boss.get("kit", "")), {})
    if not kit.is_empty() and abilities.is_empty():
        abilities = Content.read("abilities")
    for s in kit.get("skills", {}).values():
        var row: Dictionary = abilities.get("abilities", {}).get(str(s.get("id", "")) if s is Dictionary else str(s), {})
        if row.has("summon"):
            add.call(str(row.summon.unit))
    for w in stage.get("waves", []):
        if w is Dictionary and w.has("units") and w.has("pattern"):
            for u in Content.wave_units(w):
                add.call(str(u))
    var db = stage.get("dungeon", {})
    if dungeon and db is Dictionary:
        var pk: Dictionary = db.get("packs", {})
        for src in [pk.get("weights", {}), pk.get("late", {}).get("weights", {}), db.get("boss", {}).get("escort", {})]:
            var names: Array = src.keys()
            names.sort()
            for u in names:
                add.call(str(u))
    return out

# Stage IDs (battle.json order) where unit appears.
static func stages_of(unit: String, data: Dictionary) -> Array:
    var out: Array = []
    for s in data.battle.stages:
        if s.has("nightmare_of"):
            continue        # KES-C-142: a nightmare stage is its stage again (the codex lists the normal ones)
        if stage_units(s, data.battle, data.get("abilities", {})).has(unit):
            out.append(str(s.id))
    return out

# The units of every stage won(stage_id) says is won, as a {unit: 1} table.
static func from_stages(data: Dictionary, won: Callable) -> Dictionary:
    var out := {}
    for s in data.battle.stages:
        if won.call(str(s.id)):
            for u in stage_units(s, data.battle, data.get("abilities", {}), false):
                out[u] = 1
    return out

static func met(b: Dictionary) -> Dictionary:
    var m = b.get("bestiary", {})
    return m if m is Dictionary else {}

static func has_met(b: Dictionary, unit: String) -> bool:
    return met(b).has(unit)

# Adds units to n.bestiary in place; returns the ones that were new, in the order given.
static func record(n: Dictionary, units: Array) -> Array:
    if not (n.get("bestiary") is Dictionary):
        n.bestiary = {}
    var fresh: Array = []
    for u in units:
        if u is String and u != "" and not n.bestiary.has(u):
            n.bestiary[u] = 1
            fresh.append(u)
    return fresh

# How many listed entries the profile has met, and how many there are.
static func count(b: Dictionary, data: Dictionary) -> Vector2i:
    var all := ids(data)
    return Vector2i(all.filter(func(u): return has_met(b, u)).size(), all.size())
