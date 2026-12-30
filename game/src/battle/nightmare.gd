extends RefCounted
# KES-C-142 (B6, design KES-C-134 v2 section 8 plan N-A) 第一章噩梦: every chapter stage whose
# battle.json row has a "nightmare" block gets a nightmare twin, made when the content is loaded
# (BattleContent.load_all -> expand): its own stage ID (the stage's ID + battle.json nightmare.suffix,
# pine_01 -> pine_01_nm), the same name, goal, map rules and packs, only numbers changed:
#   scale.hp x hp, scale.hit x hit, scale.basic x basic (default hit): the rank and file;
#   boss.hp x boss_hp, boss.hit x boss_hit (default hit): the boss;
#   packs.min + packs_min (packs.max raised to it when lower): packs per room; packs.size + pack_size
#   (both ends): enemies per pack;
#   pay.kill and pay.win x nightmare.pay (rounded);
#   props: nightmare.props merged over the stage's own (gear_odds: the gear.json chests row of the
#   props' gear).
# The twin carries "nightmare_of": the stage it was made from, and no first clear reward. It is in
# battle.stages (so DungeonSim, the settlement and the save treat it as any stage, its stars and
# first clear kept under its own ID: the save format does not change) but in no chapter, so the
# normal order (Campaign.stage_order, 出战, 下一关) never reaches it. Its own order: the chapter's
# twins in chapter order; the first opens with the first clear of the stage that opens the feature
# nightmare.unlock (unlocks.json, 1-5), each next one after the one before (gates()).
# Elites (elites.json stages), the drop level cap and chest row (gear.json stages) and the first
# clear XP (progression.json hero_levels.first) of a twin are rows of their own in those files.
# Pure functions on the content; no Node access.

static func cfg(data: Dictionary) -> Dictionary:
    return data.get("battle", {}).get("nightmare", {})

static func suffix(data: Dictionary) -> String:
    return str(cfg(data).get("suffix", "_nm"))

# Adds the twins to c.battle.stages (copies of the stage rows; c.battle is replaced by a copy, the
# rows read are never changed). Content without battle.json nightmare is left as it is.
static func expand(c: Dictionary):
    var n := cfg(c)
    if n.is_empty() or not bool(n.get("on", true)) or not c.has("battle"):
        return
    var b: Dictionary = c.battle.duplicate()
    var stages: Array = b.stages.duplicate()
    var known: Array = stages.map(func(x): return str(x.id))
    for s in b.stages:
        if not (s.get("nightmare") is Dictionary) or not (s.get("dungeon") is Dictionary):
            continue
        var id := str(s.id) + suffix(c)
        if known.has(id):
            continue
        stages.append(twin(c, s))
        known.append(id)
    b.stages = stages
    c.battle = b

# The nightmare twin of stage row s (see the top).
static func twin(c: Dictionary, s: Dictionary) -> Dictionary:
    var n := cfg(c)
    var k: Dictionary = s.nightmare
    var t: Dictionary = s.duplicate(true)
    t.erase("nightmare")
    t.id = str(s.id) + suffix(c)
    t.reward = ""
    t["nightmare_of"] = str(s.id)
    var d: Dictionary = t.dungeon
    var hit := float(k.get("hit", 1.0))
    var sc: Dictionary = d.get("scale", {})
    sc.hp = float(sc.get("hp", 1.0)) * float(k.get("hp", 1.0))
    sc.hit = float(sc.get("hit", 1.0)) * hit
    sc.basic = float(sc.get("basic", 1.0)) * float(k.get("basic", hit))
    d.scale = sc
    var pay: Dictionary = d.get("pay", {})
    for key in pay:
        pay[key] = roundi(float(pay[key]) * float(n.get("pay", 1.0)))
    d.pay = pay
    var add := int(k.get("packs_min", 0))
    var grow := int(k.get("pack_size", 0))
    if add != 0 or grow != 0:
        var base_packs: Dictionary = c.get("dungeon", {}).get("packs", {})
        var pk: Dictionary = d.get("packs", {})
        pk.min = int(pk.get("min", base_packs.get("min", 1))) + add
        pk.max = maxi(int(pk.get("max", base_packs.get("max", pk.min))), int(pk.min))
        if grow != 0:
            var sz: Array = pk.get("size", base_packs.get("size", [2, 3]))
            pk.size = [int(sz[0]) + grow, int(sz[1]) + grow]
        d.packs = pk
    if d.get("boss") is Dictionary:
        var bo: Dictionary = d.boss
        bo.hp = roundi(float(bo.hp) * float(k.get("boss_hp", 1.0)))
        bo.hit = float(bo.get("hit", 1.0)) * float(k.get("boss_hit", hit))
    var pr: Dictionary = n.get("props", {})
    if not pr.is_empty():
        var own: Dictionary = d.get("props", {})
        own.merge(pr, true)
        d.props = own
    return t

# The stage a twin was made from ("" for a stage that is not a twin).
static func base_of(data: Dictionary, stage_id: String) -> String:
    for s in data.get("battle", {}).get("stages", []):
        if str(s.id) == stage_id:
            return str(s.get("nightmare_of", ""))
    return ""

static func is_nightmare(data: Dictionary, stage_id: String) -> bool:
    return base_of(data, stage_id) != ""

# The twin of a normal stage ("" when it has none).
static func twin_of(data: Dictionary, stage_id: String) -> String:
    var id := stage_id + suffix(data)
    return id if base_of(data, id) == stage_id else ""

# The normal stage of any stage (itself when it is not a twin).
static func normal_of(data: Dictionary, stage_id: String) -> String:
    var b := base_of(data, stage_id)
    return b if b != "" else stage_id

# The twins of a list of normal stage IDs, in that order (stages without one left out).
static func twins(data: Dictionary, ids: Array) -> Array:
    return ids.map(func(x): return twin_of(data, str(x))).filter(func(x): return x != "")

# The feature that opens the nightmare stages (unlocks.json features), "" when none is named.
static func feature_id(data: Dictionary) -> String:
    return str(cfg(data).get("unlock", ""))

# {twin: the stage whose clear unlocks it}: per chapter (the chapter stage lists given, in order),
# the first twin needs the stage that opens the feature (opens_at; the chapter's last stage when ""),
# each next twin the twin before it.
static func gates(data: Dictionary, chapters: Array, opens_at := "") -> Dictionary:
    var out := {}
    for ch in chapters:
        var ids: Array = ch.get("stages", [])
        var tw := twins(data, ids)
        if tw.is_empty():
            continue
        var prev: String = opens_at if opens_at != "" else str(ids[ids.size() - 1])
        for t in tw:
            out[t] = prev
            prev = t
    return out
