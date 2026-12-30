extends RefCounted
# K03 battle content: loads game/data JSON and expands stage waves into spawn lists.
# Pure functions; no Node access. Layouts follow docs/02 "波次与结束".
const Nightmare = preload("res://src/battle/nightmare.gd")

static func read(name: String) -> Dictionary:
    var parsed = read_any(name)
    assert(parsed is Dictionary, "cannot parse res://data/%s.json" % name)
    return parsed

static func read_any(name: String):
    var path := "res://data/%s.json" % name
    var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
    assert(parsed != null, "cannot parse " + path)
    return parsed

# Everything a battle needs, keyed by file name. roster is the roster.json array. KES-C-80:
# unlocks (which stage's first clear opens which feature) is read by the profile and the menus.
# KES-C-142: the chapter stages' nightmare twins join battle.stages (Nightmare.expand).
static func load_all() -> Dictionary:
    var c := {
        "follow": read("follow"),
        "battle": read("battle"),
        "progression": read("progression"),
        "team": read("team"),
        "roster": read_any("roster"),
        "upgrades": read("upgrades"),
        "unlocks": read("unlocks"),
        "bestiary": read("bestiary"),     # KES-C-71
        "combat": read("combat"),         # KES-C-97 stat table, schools, rules, mana plans
        "abilities": read("abilities"),   # ... the skill table
        "buffs": read("buffs"),           # ... the buff table
        "classes": read("classes"),       # KES-C-101 three classes and the heroes' class
        "talent_trees": read("talent_trees"),   # ... the skill talent trees
        "gear": read("gear"),             # KES-C-99 new gear (behind gear.json enabled): slots, affixes, sets, chests, market
        "dungeon": read("dungeon"),       # KES-C-116 the chapter's dungeon stages (battle.json stages[].dungeon on top)
        "showcase": read("showcase"),     # KES-C-122: hero arrival show and the 编队 guide
        "elites": read("elites"),         # KES-C-130: elite packs and their affixes
    }
    Nightmare.expand(c)
    return c

# KES-C-116: content whose chapter stages are 0.5.0's field again (each stage's dungeon block
# taken out; copies). The fallback, and the tests that check the field itself.
static func field_stages(base: Dictionary) -> Dictionary:
    var c := base.duplicate()
    c.battle = base.battle.duplicate()
    c.battle.stages = base.battle.stages.map(func(s):
        var x: Dictionary = s.duplicate()
        x.erase("dungeon")
        return x)
    return c

static func find_stage(battle: Dictionary, stage_id: String) -> Dictionary:
    for s in battle.stages:
        if s.id == stage_id:
            return s
    assert(false, "unknown stage " + stage_id)
    return {}

# Unit IDs of one wave expanded in the fixed spawn order (guard, goblin, archer, runner, ogre).
static func expand(battle: Dictionary, units: Dictionary) -> Array:
    var out: Array = []
    for id in battle.spawn_order:
        for k in range(int(units.get(id, 0))):
            out.append(id)
    for id in units:
        assert(id in battle.spawn_order, "unit %s missing from spawn_order" % id)
    return out

# Spawn position of the i-th unit (i from zero over the expanded wave).
static func position(pattern: String, i: int, unit: String) -> Vector2:
    match pattern:
        "lanes":
            return Vector2(324 if i % 2 == 0 else 396, 820 - 82 * floori(i / 2.0))
        "flanks":
            return Vector2(75 if i % 2 == 0 else 645, 340 + 120 * floori(i / 2.0))
        "gate":
            var p := Vector2(120 + 120 * (i % 5), 520 - 105 * floori(i / 5.0))
            if unit == "archer":
                p.y -= 80
            return p
        "boss":
            # The boss sits at the gate; minions (expanded before the ogre) take the row.
            if unit == "ogre":
                return Vector2(360, 205)
            return Vector2([150, 290, 430, 570][i % 4], 410)
    assert(false, "unknown pattern " + pattern)
    return Vector2.ZERO

# Groups of one wave: the main {pattern, units} first, then each "extra" group (K05a, e.g.
# flank archers next to a gate shield wall). Each group expands and indexes on its own.
static func groups(wave: Dictionary) -> Array:
    var out: Array = [{"pattern": wave.pattern, "units": wave.units}]
    for g in wave.get("extra", []):
        out.append(g)
    return out

# Unit counts of a whole wave, extra groups included.
static func wave_units(wave: Dictionary) -> Dictionary:
    var out := {}
    for g in groups(wave):
        for id in g.units:
            out[id] = int(out.get(id, 0)) + int(g.units[id])
    return out

# [[unit_id, Vector2], ...] for one wave (all groups, main group first).
static func layout(battle: Dictionary, wave: Dictionary) -> Array:
    var out: Array = []
    for g in groups(wave):
        var ids := expand(battle, g.units)
        for i in range(ids.size()):
            out.append([ids[i], position(g.pattern, i, ids[i])])
    return out

# KES-C-30 field spawn grid (battle.json field_rules.grid): rows from y0 every dy; even rows
# use cols, odd rows the staggered cols_odd. Row-major order, top row first.
static func field_slots(battle: Dictionary) -> Array:
    var g: Dictionary = battle.field_rules.grid
    var out: Array = []
    for r in range(int(g.rows)):
        var y := float(g.y0) + float(g.dy) * r
        for x in (g.cols if r % 2 == 0 else g.cols_odd):
            out.append(Vector2(float(x), y))
    return out
