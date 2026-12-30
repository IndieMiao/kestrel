extends RefCounted
# KES-C-101 heroes 0.4.0 (design KES-C-94 v2.1, the owner chose plan A 大树 in Q-147): three
# classes, each hero's own level and XP, the class skill talent tree and the three skill slots.
# Pure logic on plain Dictionaries; numbers from game/data classes.json (classes, heroes,
# rarity), talent_trees.json (hubs, nodes, effects), abilities.json (skill rows) and
# progression.json hero_levels (curve, stage XP, catch-up).
#
# A hero in the profile (heroes.owned[id]): {stars, level, xp, nodes {node id: points}, slots
# [skill id or null] x 3}. Missing fields read as a new hero's: level 1, XP 0, the class starter
# skill at level 1 (free) and in the first slot. entry() fills them in; writers store the full
# entry.
#
# Talent points: level + (stars - 1) (design section 6: 1 a level, 1 a star above the first).
# Spent: every node point except the starter skill's first level. Tree rules (block()):
#   - a node of hub n needs the points spent in hubs 1..n-1 >= hubs[n-1].need (0 / 5 / 10 / 15);
#   - every [node, points] in req must hold (an enhance needs its skill, a variant its enhance,
#     a child passive its root passive);
#   - a node with hero is that hero's only (UR / SSR exclusive legends);
#   - at most max points; one free point needed, except a group node (variants, key passives,
#     legends: one of the group) whose sibling is lit: investing then moves that point over
#     (改选, no cost, design 3 "可以直接改选").
# reset() takes every point back (free, design 3 "局外随时免费重置"): the starter stays at 1 and
# the slots keep only skills still learned. Learning a new skill puts it into the first empty
# slot; the slot order is the auto-cast priority.
#
# Every write takes a request ID and returns {ok, body, receipt, code, args, duplicate} like
# Progression (ops receipts, replays).
const Combat = preload("res://src/battle/combat.gd")
const Progression = preload("res://src/meta/progression.gd")

# ---- tables ----

static func classes(data: Dictionary) -> Dictionary:
    return data.get("classes", {})

static func info(data: Dictionary, hero: String) -> Dictionary:
    return classes(data).get("heroes", {}).get(hero, {})

static func known(data: Dictionary, hero: String) -> bool:
    return not info(data, hero).is_empty()

static func class_id(data: Dictionary, hero: String) -> String:
    return str(info(data, hero).get("class", ""))

static func cls(data: Dictionary, hero: String) -> Dictionary:
    return classes(data).get("classes", {}).get(class_id(data, hero), {})

static func rarity(data: Dictionary, hero: String) -> String:
    return str(info(data, hero).get("rarity", "SR"))

static func rarity_bonus(data: Dictionary, hero: String) -> float:
    return float(classes(data).get("rarity", {}).get(rarity(data, hero), {}).get("bonus", 0.0))

static func starter(data: Dictionary, hero: String) -> String:
    return str(cls(data, hero).get("starter", ""))

static func slot_count(data: Dictionary) -> int:
    return int(classes(data).get("slots", 3))

static func tree_of(data: Dictionary, hero: String) -> Dictionary:
    return data.get("talent_trees", {}).get("trees", {}).get(class_id(data, hero), {})

static func hubs(data: Dictionary) -> Array:
    return data.get("talent_trees", {}).get("hubs", [])

static var _nodes_of = null
static var _nodes := {}

# Node table of every class tree by ID (cached per talent_trees Dictionary; read only).
static func nodes(data: Dictionary) -> Dictionary:
    var t = data.get("talent_trees", {})
    if is_same(t, _nodes_of):
        return _nodes
    var out := {}
    for c in t.get("trees", {}):
        for n in t.trees[c].nodes:
            var x: Dictionary = n.duplicate(true)
            x["class"] = str(c)
            out[str(n.id)] = x
    _nodes_of = t
    _nodes = out
    return out

static func node(data: Dictionary, id: String) -> Dictionary:
    return nodes(data).get(id, {})

# Node IDs of a hero's class tree, in table order.
static func tree_ids(data: Dictionary, hero: String) -> Array:
    return tree_of(data, hero).get("nodes", []).map(func(n): return str(n.id))

# The skill node of a class skill ("" when the tree has none).
static func skill_node(data: Dictionary, hero: String, skill: String) -> String:
    for n in tree_of(data, hero).get("nodes", []):
        if str(n.kind) == "skill" and str(n.get("skill", "")) == skill:
            return str(n.id)
    return ""

# ---- one hero's entry ----

static func fresh_entry(data: Dictionary, hero: String, stars := 1) -> Dictionary:
    var st := starter(data, hero)
    var slots: Array = []
    slots.resize(slot_count(data))
    var sn := skill_node(data, hero, st)
    var nodes_v := {}
    if sn != "":
        nodes_v[sn] = 1
        slots[0] = st
    return {"stars": stars, "level": 1, "xp": 0, "nodes": nodes_v, "slots": slots}

static func raw_entry(b: Dictionary, hero: String):
    return b.get("heroes", {}).get("owned", {}).get(hero, null)

# The hero's entry with defaults filled (a copy; unknown or missing heroes read as new).
static func entry(b: Dictionary, hero: String, data: Dictionary) -> Dictionary:
    var e = raw_entry(b, hero)
    var f := fresh_entry(data, hero)
    if not (e is Dictionary):
        return f
    var out: Dictionary = f.duplicate(true)
    for k in ["stars", "level", "xp"]:
        if e.has(k) and (e[k] is int or e[k] is float):
            out[k] = int(e[k])
    if e.get("nodes") is Dictionary:
        out.nodes = {}
        for id in e.nodes:
            if e.nodes[id] is int or e.nodes[id] is float:
                out.nodes[str(id)] = int(e.nodes[id])
        var sn := skill_node(data, hero, starter(data, hero))
        if sn != "" and int(out.nodes.get(sn, 0)) < 1:
            out.nodes[sn] = 1      # the starter is always learned
    if e.get("slots") is Array:
        var s: Array = []
        for i in range(slot_count(data)):
            var v = e.slots[i] if i < e.slots.size() else null
            s.append(str(v) if v != null and str(v) != "" else null)
        out.slots = s
    out.level = clampi(int(out.level), 1, max_level(data))
    out.stars = clampi(int(out.stars), 1, Progression.max_star(data))
    return out

static func owned(b: Dictionary, hero: String) -> bool:
    return b.get("heroes", {}).get("owned", {}).has(hero)

static func level(b: Dictionary, hero: String, data: Dictionary) -> int:
    return int(entry(b, hero, data).level)

# Highest level among the owned heroes (catch-up reference).
static func top_level(b: Dictionary, data: Dictionary) -> int:
    var top := 1
    for id in b.get("heroes", {}).get("owned", {}):
        if known(data, str(id)):
            top = maxi(top, level(b, str(id), data))
    return top

# ---- levels and XP (design section 6) ----

static func levels_cfg(data: Dictionary) -> Dictionary:
    return data.progression.get("hero_levels", {})

static func max_level(data: Dictionary) -> int:
    return int(levels_cfg(data).get("max", 30))

# XP from level lvl to lvl + 1: base + lin x lvl + sq x lvl^2 (20 + 10 L + 2 L^2).
static func need(data: Dictionary, lvl: int) -> int:
    var c: Dictionary = levels_cfg(data).get("curve", {"base": 20, "lin": 10, "sq": 2})
    return int(c.base) + int(c.lin) * lvl + int(c.sq) * lvl * lvl

# XP one fielded hero earns for a run before the catch-up: the stage's first clear XP on its
# first victory, replay share of it after, defeat_max x progress (0..1) of it on a defeat.
static func stage_xp(data: Dictionary, stage: String, win: bool, first_win: bool, progress := 0.0) -> int:
    var c := levels_cfg(data)
    var base := float(c.get("first", {}).get(stage, 0))
    if win:
        return roundi(base * (1.0 if first_win else float(c.get("replay", 0.5))))
    return roundi(base * float(c.get("defeat_max", 0.3)) * clampf(progress, 0.0, 1.0))

# Adds xp to a hero entry (in place) and levels it up as far as it goes; returns the levels gained.
static func add_xp(e: Dictionary, xp: int, data: Dictionary) -> int:
    var up := 0
    e.xp = int(e.xp) + maxi(0, xp)
    while int(e.level) < max_level(data) and int(e.xp) >= need(data, int(e.level)):
        e.xp = int(e.xp) - need(data, int(e.level))
        e.level = int(e.level) + 1
        up += 1
    if int(e.level) >= max_level(data):
        e.xp = 0
    return up

# Books a run's XP on every fielded hero the profile owns (in place on n): each one the full
# stage_xp, x catch_up when below the profile's highest hero level before the run. Returns
# {hero: {xp, catch_up, from, to}}.
static func book_xp(n: Dictionary, ids: Array, xp: int, data: Dictionary) -> Dictionary:
    var top := top_level(n, data)
    var out := {}
    for id in ids:
        if id == null or not owned(n, str(id)) or not known(data, str(id)):
            continue
        var e := entry(n, str(id), data)
        var behind := int(e.level) < top
        var got := roundi(xp * (float(levels_cfg(data).get("catch_up", 2.0)) if behind else 1.0))
        var from := int(e.level)
        add_xp(e, got, data)
        _store(n, str(id), e)
        out[str(id)] = {"xp": got, "catch_up": behind, "from": from, "to": int(e.level)}
    return out

static func _store(n: Dictionary, hero: String, e: Dictionary):
    var o: Dictionary = n.heroes.owned
    var keep = o.get(hero, {})
    var x: Dictionary = keep.duplicate(true) if keep is Dictionary else {}
    x.merge(e, true)
    o[hero] = x

# A hero joins the profile (gift, recruit): a new entry, or nothing when owned already.
static func grant(n: Dictionary, hero: String, data: Dictionary) -> bool:
    if owned(n, hero) or not known(data, hero):
        return false
    n.heroes.owned[hero] = fresh_entry(data, hero)
    return true

# ---- talent points and the tree ----

static func points_total(e: Dictionary) -> int:
    return int(e.level) + int(e.stars) - 1

static func _free_rank(data: Dictionary, hero: String, id: String) -> int:
    return 1 if id == skill_node(data, hero, starter(data, hero)) else 0

static func points_in(e: Dictionary, data: Dictionary, hero: String, max_hub := 99) -> int:
    var n := 0
    for id in e.nodes:
        var nd := node(data, str(id))
        if nd.is_empty() or str(nd["class"]) != class_id(data, hero) or int(nd.hub) > max_hub:
            continue
        n += maxi(0, int(e.nodes[id]) - _free_rank(data, hero, str(id)))
    return n

static func points_spent(e: Dictionary, data: Dictionary, hero: String) -> int:
    return points_in(e, data, hero)

static func points_free(e: Dictionary, data: Dictionary, hero: String) -> int:
    return maxi(0, points_total(e) - points_spent(e, data, hero))

static func hub_need(data: Dictionary, hub: int) -> int:
    for h in hubs(data):
        if int(h.id) == hub:
            return int(h.need)
    return 0

# A hub is lit when the points spent in the hubs below it reach its need.
static func hub_lit(e: Dictionary, data: Dictionary, hero: String, hub: int) -> bool:
    return points_in(e, data, hero, hub - 1) >= hub_need(data, hub)

static func rank(e: Dictionary, id: String) -> int:
    return int(e.nodes.get(id, 0))

# The lit sibling of a group node ("" when none or no group).
static func sibling_lit(e: Dictionary, data: Dictionary, id: String) -> String:
    var nd := node(data, id)
    var g := str(nd.get("group", ""))
    if g == "":
        return ""
    for other in nodes(data):
        if other != id and str(nodes(data)[other].get("group", "")) == g and rank(e, other) > 0:
            return other
    return ""

# Why the node cannot take a point now ({code: "", args: []} when it can), in this order:
# unknown (not in this hero's tree), hero (another hero's exclusive), maxed, hub (the hub is
# not lit; args need, have), req (a prerequisite is short; args its name), points (no free
# point; a group switch needs none).
static func block(e: Dictionary, data: Dictionary, hero: String, id: String) -> Dictionary:
    var nd := node(data, id)
    if nd.is_empty() or str(nd["class"]) != class_id(data, hero):
        return {"code": "unknown", "args": [id]}
    if str(nd.get("hero", "")) != "" and str(nd.hero) != hero:
        return {"code": "hero", "args": [str(nd.hero)]}
    if rank(e, id) >= int(nd.max):
        return {"code": "maxed", "args": [str(nd.name)]}
    var hub := int(nd.hub)
    if not hub_lit(e, data, hero, hub):
        return {"code": "hub", "args": [hub_need(data, hub), points_in(e, data, hero, hub - 1)]}
    for r in nd.get("req", []):
        if rank(e, str(r[0])) < int(r[1]):
            return {"code": "req", "args": [str(node(data, str(r[0])).get("name", r[0]))]}
    if sibling_lit(e, data, id) == "" and points_free(e, data, hero) < 1:
        return {"code": "points", "args": [1, points_free(e, data, hero)]}
    return {"code": "", "args": []}

# Learned class skills (skill node >= 1), in class order.
static func learned(e: Dictionary, data: Dictionary, hero: String) -> Array:
    var out: Array = []
    for sk in cls(data, hero).get("skills", []):
        var sn := skill_node(data, hero, str(sk))
        if sn != "" and rank(e, sn) > 0:
            out.append(str(sk))
    return out

static func skill_level(e: Dictionary, data: Dictionary, hero: String, skill: String) -> int:
    return rank(e, skill_node(data, hero, skill))

# The slots with unlearned or unknown skills emptied (and no skill twice).
static func clean_slots(e: Dictionary, data: Dictionary, hero: String) -> Array:
    var know := learned(e, data, hero)
    var out: Array = []
    for v in e.slots:
        out.append(v if v != null and know.has(str(v)) and not out.has(v) else null)
    while out.size() < slot_count(data):
        out.append(null)
    return out.slice(0, slot_count(data))

static func equipped(e: Dictionary, data: Dictionary, hero: String) -> Array:
    return clean_slots(e, data, hero).filter(func(v): return v != null)

# ---- writes ----

static func _replay(b: Dictionary, req: String) -> Dictionary:
    var op := Progression.find_op(b, req)
    if op.is_empty():
        return {}
    return {"ok": true, "body": b, "receipt": op, "code": "", "args": [], "duplicate": true}

static func _reject(b: Dictionary, code: String, args: Array) -> Dictionary:
    return {"ok": false, "body": b, "receipt": {}, "code": code, "args": args, "duplicate": false}

static func _commit(b: Dictionary, hero: String, e: Dictionary, receipt: Dictionary) -> Dictionary:
    var n: Dictionary = b.duplicate(true)
    _store(n, hero, e)
    return Progression._done(n, receipt)

# One point into node id (or the switch of a group). A newly learned skill goes into the first
# empty slot.
static func invest(b: Dictionary, req: String, hero: String, id: String, data: Dictionary) -> Dictionary:
    var again := _replay(b, req)
    if not again.is_empty():
        return again
    if not owned(b, hero):
        return _reject(b, "unknown", [hero])
    var e := entry(b, hero, data)
    var why := block(e, data, hero, id)
    if why.code != "":
        return _reject(b, why.code, why.args)
    var sib := sibling_lit(e, data, id)
    if sib != "":
        e.nodes.erase(sib)
    e.nodes[id] = rank(e, id) + 1
    var nd := node(data, id)
    var slot := -1
    if str(nd.kind) == "skill" and int(e.nodes[id]) == 1:
        var s := clean_slots(e, data, hero)
        slot = s.find(null)
        if slot >= 0:
            s[slot] = str(nd.skill)
        e.slots = s
    return _commit(b, hero, e, {"req": req, "op": "invest", "hero": hero, "node": id, "rank": int(e.nodes[id]),
        "switched": sib, "slot": slot, "points": 0 if sib != "" else 1, "coins": 0, "scrap": 0, "xp": 0})

# Takes every point back (free): the starter skill stays at level 1, the slots keep only the
# skills still learned (the starter). Refused when nothing is spent.
static func reset(b: Dictionary, req: String, hero: String, data: Dictionary) -> Dictionary:
    var again := _replay(b, req)
    if not again.is_empty():
        return again
    if not owned(b, hero):
        return _reject(b, "unknown", [hero])
    var e := entry(b, hero, data)
    var refund := points_spent(e, data, hero)
    if refund == 0:
        return _reject(b, "nothing", [])
    var f := fresh_entry(data, hero)
    e.nodes = f.nodes
    var keep := clean_slots(e, data, hero)
    e.slots = keep if keep.has(starter(data, hero)) else f.slots
    return _commit(b, hero, e, {"req": req, "op": "reset_tree", "hero": hero, "refund": refund, "coins": 0, "scrap": 0, "xp": 0})

# Puts a learned skill into slot i (0-based; the skill leaves the slot it was in, the one it
# replaces moves there, so nothing is lost); skill null empties slot i. Free, no request ID.
static func set_slot(b: Dictionary, hero: String, i: int, skill, data: Dictionary) -> Dictionary:
    if not owned(b, hero) or i < 0 or i >= slot_count(data):
        return _reject(b, "unknown", [hero])
    var e := entry(b, hero, data)
    var s := clean_slots(e, data, hero)
    if skill == null:
        s[i] = null
    else:
        if not learned(e, data, hero).has(str(skill)):
            return _reject(b, "not_learned", [str(skill)])
        var was := s.find(str(skill))
        var old = s[i]
        s[i] = str(skill)
        if was >= 0 and was != i:
            s[was] = old
    e.slots = s
    var n: Dictionary = b.duplicate(true)
    _store(n, hero, e)
    return {"ok": true, "body": n, "receipt": {}, "code": "", "args": [], "duplicate": false}

# ---- battle loadout ----

# What BattleSim needs of one hero: {level, xp, stars, nodes, slots} (KES-C-129: xp, so the
# battle can tell when the kills' XP takes it to the next level).
static func loadout_of(b: Dictionary, hero: String, data: Dictionary) -> Dictionary:
    var e := entry(b, hero, data)
    return {"level": int(e.level), "xp": int(e.xp), "stars": int(e.stars), "nodes": e.nodes.duplicate(), "slots": clean_slots(e, data, hero)}

# A node counts in battle when it has points and, for an exclusive, its skill is equipped.
static func active_nodes(data: Dictionary, hero: String, lo: Dictionary) -> Dictionary:
    var out := {}
    var slots: Array = lo.get("slots", [])
    for id in lo.get("nodes", {}):
        var nd := node(data, str(id))
        var r := int(lo.nodes[id])
        if nd.is_empty() or r <= 0 or str(nd["class"]) != class_id(data, hero):
            continue
        if str(nd.get("hero", "")) != "" and str(nd.hero) != hero:
            continue
        if nd.has("needs_skill") and not slots.has(str(nd.needs_skill)):
            continue
        out[str(id)] = mini(r, int(nd.max))
    return out

# The hero's combat stat table at its level, stars and tree (combat.json hero defaults, the
# class's 1-level stats plus per_level, rarity bonus on the main stat, the tree's stat effects
# x points). hp is the max HP (battle.json hero_hp x (1 + hp_per_level x (level - 1)) x
# (1 + rarity) x star_hp x (1 + hp_pct)); hp_pct is left in for gear to add to.
static func stats(data: Dictionary, hero: String, lo: Dictionary) -> Dictionary:
    var c := cls(data, hero)
    var lv := int(lo.get("level", 1))
    var st := Combat.stats(data, "hero")
    for k in c.get("stats", {}):
        st[k] = float(c.stats[k]) + float(c.get("per_level", {}).get(k, 0.0)) * (lv - 1)
    var main := str(c.get("main", ""))
    if main != "":
        st[main] = float(st[main]) * (1.0 + rarity_bonus(data, hero))
    st["hp_pct"] = 0.0
    var act := active_nodes(data, hero, lo)
    for id in act:
        for fx in node(data, id).get("fx", []):
            if fx.has("stat"):
                st[str(fx.stat)] = float(st.get(str(fx.stat), 0.0)) + float(fx.add) * int(act[id])
    var base_hp := float(data.battle.hero_hp.get(hero, 100))
    var grown := base_hp * (1.0 + float(classes(data).get("hp_per_level", 0.04)) * (lv - 1)) * (1.0 + rarity_bonus(data, hero))
    st["hp_base"] = grown * Progression.star_hp(data, int(lo.get("stars", 1)))
    return st

# Max HP of the stat table with extra (gear) hp_pct, then the flat hp_add of the new gear (KES-C-99
# Gear.apply_stats: 生命 is a flat number; 0 with the switch off).
static func max_hp(st: Dictionary, extra_pct := 0.0) -> int:
    return maxi(1, roundi(float(st.hp_base) * (1.0 + float(st.get("hp_pct", 0.0)) + extra_pct) + float(st.get("hp_add", 0.0))))

# The skill row of skill at the hero's level with the tree's ability effects folded in:
# add (per point), set, mult (field_mult = 1 + x per point: base, out) and scale (the field x
# (1 + x per point)).
static func skill_row(data: Dictionary, hero: String, skill: String, lo: Dictionary) -> Dictionary:
    var lv := maxi(1, skill_level({"nodes": lo.get("nodes", {})}, data, hero, skill))
    var act := active_nodes(data, hero, lo)
    var row := Combat.ability(data, skill, lv)
    for id in act:
        var r := int(act[id])
        for fx in node(data, id).get("fx", []):
            if str(fx.get("ability", "")) != skill:
                continue
            for k in fx.get("set", {}):
                row[k] = fx.set[k]
            for k in fx.get("add", {}):
                row[k] = float(row.get(k, 0.0)) + float(fx.add[k]) * r
            for k in fx.get("mult", {}):
                row[k + "_mult"] = float(row.get(k + "_mult", 1.0)) + float(fx.mult[k]) * r
            for k in fx.get("scale", {}):
                row[k] = float(row.get(k, 0.0)) * (1.0 + float(fx.scale[k]) * r)
    # base_mult (风暴 x1.3) folds into the base; out_mult (愈合之环·强化 +20 %, 速疗 x0.75) is a
    # factor on the whole outgoing value, applied by BattleSim.
    if row.has("base_mult"):
        row.base = float(row.get("base", 0.0)) * float(row.base_mult)
    return row

# The hero's slot rows in slot order (the auto-cast priority).
static func slot_rows(data: Dictionary, hero: String, lo: Dictionary) -> Array:
    var out: Array = []
    for sk in lo.get("slots", []):
        if sk != null and skill_level({"nodes": lo.get("nodes", {})}, data, hero, str(sk)) > 0:
            out.append(skill_row(data, hero, str(sk), lo))
    return out

# Rule effects of the active nodes: {rule: params with numbers x points (per-point rules) and
# "rank"}.
const PER_POINT := ["add", "ratio"]
static func rules(data: Dictionary, hero: String, lo: Dictionary) -> Dictionary:
    var out := {}
    var act := active_nodes(data, hero, lo)
    for id in act:
        var nd := node(data, id)
        for fx in nd.get("fx", []):
            if not fx.has("rule"):
                continue
            var p: Dictionary = fx.duplicate(true)
            p.erase("rule")
            if int(nd.max) > 1:
                for k in PER_POINT:
                    if p.has(k):
                        p[k] = float(p[k]) * int(act[id])
            p["rank"] = int(act[id])
            out[str(fx.rule)] = p
    return out
