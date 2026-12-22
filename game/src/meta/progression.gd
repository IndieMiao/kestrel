extends RefCounted
# K06b growth rules (docs/03 一套队伍共享装备 / 资源账本): loot booking, forging, the three
# shared gear slots, team level and talents, plus the battle snapshot they produce. Pure
# logic on plain Dictionaries; numbers come from progression.json (gear_fx, talent_fx,
# costs) and battle.json (which stage's first clear gives which badge).
#
# KES-C-34: the talent tree (progression.json talent_tree): three branches of six nodes,
# each node lit once for its tier's cost in talent points, only after the node before it
# in the same branch; the sixth node of each branch is a capstone that changes how the
# squad fights. Points come from the team level (points_start + points_per_level x
# (level - 1)) plus talent_refund (points the schema 4 migration gave back for old ranks).
#
# Every spending transaction (craft, unlock, level_up, reset_talents) takes a request ID
# and returns {ok, body, receipt, code, args, duplicate}:
#   - ok false: nothing changed, body is the input; code names the reason (coins, scrap,
#     xp, points, prereq, lit, max_level, owned, badge, locked, unknown, nothing), args
#     fill the text.
#   - ok true: body is a new deep copy with the cost taken and the item given in the same
#     body, so one commit holds both (SAVE-01: never paid without the item, never twice).
#     The receipt is appended to body.ops.
#   - a request ID already in body.ops returns the stored receipt and the body unchanged.
# equip / unequip cost nothing and are idempotent, so they take no request ID.
#
# C-33 qualities: every gear copy has a quality (white, green, blue, purple, gold; index 0-4
# in progression.json qualities). The profile keeps a stock of copies per template and
# quality (gear.stock {id: [count per quality]}); drops can repeat a template and add a
# white copy. merge turns merge_count copies of one template and quality into one copy a
# quality higher (merge_scrap scrap fee), up to gold; dismantle turns one copy into scrap.
# A slot holds a template; it always uses the best quality of that template in stock.
const OPS_KEEP := 64

# ---- tables ----

static func gear_table(data: Dictionary) -> Dictionary:
    var out := {}
    var i := 0
    for g in data.progression.gear:
        out[g[0]] = {"id": g[0], "name": g[1], "slot": g[2], "desc": g[3], "index": i}
        i += 1
    return out

static func gear_ids(data: Dictionary) -> Array:
    return data.progression.gear.map(func(g): return g[0])

# Talent nodes by ID: name, description, branch, tier (0-5), point cost and the node
# that has to be lit first ("" for the first of a branch).
static func talent_table(data: Dictionary) -> Dictionary:
    var tree: Dictionary = data.progression.talent_tree
    var where := {}
    for br in tree.branches:
        for k in range(br[2].size()):
            where[br[2][k]] = {"branch": br[0], "tier": k, "prev": br[2][k - 1] if k > 0 else ""}
    var out := {}
    var i := 0
    for t in data.progression.talents:
        var w: Dictionary = where.get(t[0], {"branch": "", "tier": -1, "prev": ""})
        out[t[0]] = {"id": t[0], "name": t[1], "desc": t[2], "index": i, "branch": w.branch, "tier": w.tier,
            "prev": w.prev, "cost": int(tree.costs[w.tier]) if w.tier >= 0 else -1,
            "capstone": w.tier == tree.costs.size() - 1}
        i += 1
    return out

static func talent_ids(data: Dictionary) -> Array:
    return data.progression.talents.map(func(t): return t[0])

# [{id, name, nodes: [talent IDs in order]}]
static func branches(data: Dictionary) -> Array:
    return data.progression.talent_tree.branches.map(func(br): return {"id": br[0], "name": br[1], "nodes": br[2].duplicate()})

# Gear that can drop and be forged: the templates of the normal (non badge) slots.
static func normal_pool(data: Dictionary) -> Array:
    var slots: Array = data.progression.normal_slots
    return data.progression.gear.filter(func(g): return slots.has(g[2])).map(func(g): return g[0])

# Stage whose first clear grants this badge (battle.json reward), "" if none.
static func badge_stage(data: Dictionary, id: String) -> String:
    for s in data.battle.stages:
        if str(s.get("reward", "")) == id:
            return str(s.id)
    return ""

# ---- qualities (C-33) ----

static func quality_count(data: Dictionary) -> int:
    return data.progression.qualities.size()

static func max_quality(data: Dictionary) -> int:
    return quality_count(data) - 1

static func quality_name(data: Dictionary, q: int) -> String:
    var qs: Array = data.progression.qualities
    return str(qs[q][1]) if q >= 0 and q < qs.size() else "?"

static func quality_mult(data: Dictionary, q: int) -> float:
    var m: Array = data.progression.quality_mult
    return float(m[clampi(q, 0, m.size() - 1)])

# Scrap fee to merge copies of quality q into one of quality q + 1 (-1: q is the top).
static func merge_fee(data: Dictionary, q: int) -> int:
    var fees: Array = data.progression.merge_scrap
    return int(fees[q]) if q >= 0 and q < fees.size() and q < max_quality(data) else -1

# "锋刃·蓝"
static func item_name(data: Dictionary, id: String, q: int) -> String:
    var t := gear_table(data)
    return "%s·%s" % [t[id].name if t.has(id) else id, quality_name(data, q)]

# Stock counts of a template, one per quality (zeros when none).
static func stock_of(b: Dictionary, id: String, data: Dictionary) -> Array:
    var out: Array = []
    out.resize(quality_count(data))
    out.fill(0)
    var have = b.gear.get("stock", {}).get(id, [])
    if have is Array:
        for q in range(mini(have.size(), out.size())):
            out[q] = int(have[q])
    return out

static func count(b: Dictionary, id: String, q: int) -> int:
    var have = b.gear.get("stock", {}).get(id, [])
    return int(have[q]) if have is Array and q >= 0 and q < have.size() else 0

static func total(b: Dictionary, id: String) -> int:
    var have = b.gear.get("stock", {}).get(id, [])
    var n := 0
    if have is Array:
        for c in have:
            n += int(c)
    return n

# Best quality of a template in stock, -1 when there is none.
static func best_quality(b: Dictionary, id: String) -> int:
    var have = b.gear.get("stock", {}).get(id, [])
    if have is Array:
        for q in range(have.size() - 1, -1, -1):
            if int(have[q]) > 0:
                return q
    return -1

# Templates in stock, in progression.json order (IDs this build does not know are skipped).
static func owned_ids(b: Dictionary, data: Dictionary) -> Array:
    return gear_ids(data).filter(func(id): return owns(b, id))

# Adds k (may be negative) copies of id at quality q, in place. The row is padded to the
# quality count (data may be {} for K06a callers: then only up to q).
static func _add(n: Dictionary, id: String, q: int, k: int, data: Dictionary):
    if not (n.gear.get("stock") is Dictionary):
        n.gear.stock = {}
    var have = n.gear.stock.get(id, [])
    var row: Array = have.duplicate() if have is Array else []
    var size := maxi(quality_count(data) if not data.is_empty() else 0, q + 1)
    while row.size() < size:
        row.append(0)
    row[q] = int(row[q]) + k
    n.gear.stock[id] = row

# One template's effect at quality q: base (gear_fx scaled by quality_mult; for the
# multiplier keys the distance from 1 is scaled) and extra (gear_extra, from extra_from
# up, unscaled). Badges have no qualities above white in play and are not scaled.
const ADD_KEYS := ["normal_add", "skill_add", "speed_add", "anchor_add", "radius_add", "break_sec"]
const INT_KEYS := ["hp_add", "wave_heal", "wave_gold"]
const MULT_KEYS := ["lead_cd_mult", "interval_mult"]

static func gear_fx_at(data: Dictionary, id: String, q: int) -> Dictionary:
    var p: Dictionary = data.progression
    var base := {}
    var extra := {}
    if not normal_pool(data).has(id):
        return {"base": p.gear_fx.get(id, {}).duplicate(true), "extra": extra}
    var k := quality_mult(data, q)
    var fx: Dictionary = p.gear_fx.get(id, {})
    for key in fx:
        if k == 1.0:
            base[key] = fx[key]          # white: the table value exactly (replays stay identical)
        elif MULT_KEYS.has(key):
            base[key] = 1.0 - (1.0 - float(fx[key])) * k
        elif INT_KEYS.has(key):
            base[key] = roundi(float(fx[key]) * k)
        else:
            base[key] = float(fx[key]) * k
    if q >= int(p.extra_from):
        extra = p.get("gear_extra", {}).get(id, {}).duplicate(true)
    return {"base": base, "extra": extra}

# ---- reads ----

static func level(b: Dictionary) -> int:
    return int(b.get("level", 1))

static func rank(b: Dictionary, id: String) -> int:
    return int(b.get("talents", {}).get(id, 0))

static func owns(b: Dictionary, id: String) -> bool:
    return total(b, id) > 0

static func empty_slots(data: Dictionary) -> Dictionary:
    var out := {}
    for s in data.progression.slots:
        out[s] = ""
    return out

# Equipped gear IDs in slot order, skipping empty slots and IDs this build does not know
# or the profile does not own (a content update must not crash or grant anything).
static func equipped_ids(b: Dictionary, data: Dictionary) -> Array:
    var table := gear_table(data)
    var out: Array = []
    var eq: Dictionary = b.gear.get("equipped", {})
    for s in data.progression.slots:
        var id := str(eq.get(s, ""))
        if id != "" and table.has(id) and table[id].slot == s and owns(b, id):
            out.append(id)
    return out

static func lit(b: Dictionary, id: String) -> bool:
    return rank(b, id) > 0

# Lit nodes this build knows, as {id: 1} (the battle snapshot multiplies by it).
static func talent_ranks(b: Dictionary, data: Dictionary) -> Dictionary:
    var out := {}
    for id in talent_ids(data):
        if lit(b, id):
            out[id] = 1
    return out

# What a new battle starts with (BattleSim options). gear_q: the quality each equipped
# template is used at (its best copy).
# KES-C-61: stars ({hero ID: n}) of every owned hero; a hero only on loan fights at 1 star.
static func loadout(b: Dictionary, data: Dictionary) -> Dictionary:
    var ids := equipped_ids(b, data)
    var gq := {}
    for id in ids:
        gq[id] = best_quality(b, id)
    var stars := {}
    for id in b.get("heroes", {}).get("owned", {}):
        stars[str(id)] = hero_star(b, str(id), data)
    return {"gear": ids, "gear_q": gq, "talents": talent_ranks(b, data),
        "level": clampi(level(b), 1, int(data.progression.max_level)), "stars": stars}

# ---- stars and team level (KES-C-61) ----

# Star of a hero in the profile: 1 when on loan or unknown, never above the star table.
static func hero_star(b: Dictionary, id: String, data: Dictionary) -> int:
    var h = b.get("heroes", {}).get("owned", {}).get(id, {})
    var n := int(h.get("stars", 1)) if h is Dictionary else 1
    return clampi(n, 1, max_star(data))

static func max_star(data: Dictionary) -> int:
    return maxi(1, mini(data.progression.get("star_damage", [1.0]).size(), data.progression.get("star_hp", [1.0]).size()))

# Damage and max HP factors one hero gets from its own star (progression.json star_damage,
# star_hp; docs/04: at most +12% each). Out-of-range stars clamp to the table.
static func star_damage(data: Dictionary, star: int) -> float:
    return float(data.progression.get("star_damage", [1.0])[clampi(star, 1, max_star(data)) - 1])

static func star_hp(data: Dictionary, star: int) -> float:
    return float(data.progression.get("star_hp", [1.0])[clampi(star, 1, max_star(data)) - 1])

# Team level factors, the same for every hero: damage 1 + damage_per_level x (level - 1),
# max HP 1 + hp_per_level x (level - 1).
static func level_damage(data: Dictionary, lvl: int) -> float:
    return 1.0 + float(data.progression.damage_per_level) * (maxi(1, lvl) - 1)

static func level_hp(data: Dictionary, lvl: int) -> float:
    return 1.0 + float(data.progression.get("hp_per_level", 0.0)) * (maxi(1, lvl) - 1)

# Whole percent a star adds ({damage, hp}), for the screens.
static func star_bonus(data: Dictionary, star: int) -> Dictionary:
    return {"star": clampi(star, 1, max_star(data)), "damage": roundi((star_damage(data, star) - 1.0) * 100.0),
        "hp": roundi((star_hp(data, star) - 1.0) * 100.0)}

# Scrap from dismantling one copy of quality q: (salvage + 精炼 ranks) x (q + 1).
static func salvage_value(b: Dictionary, data: Dictionary, q := 0) -> int:
    var p: Dictionary = data.progression
    return (int(p.salvage) + rank(b, "forge") * int(p.talent_fx.forge.salvage_add)) * (q + 1)

# Points the team level gives plus those the migration refunded.
static func points_total(b: Dictionary, data: Dictionary) -> int:
    var t: Dictionary = data.progression.talent_tree
    return int(t.points_start) + int(t.points_per_level) * (level(b) - 1) + int(b.get("talent_refund", 0))

static func points_spent(b: Dictionary, data: Dictionary) -> int:
    var table := talent_table(data)
    var total := 0
    for id in talent_ranks(b, data):
        total += maxi(0, int(table[id].cost))
    return total

# Never below 0, even if a content update made lit nodes dearer.
static func points_free(b: Dictionary, data: Dictionary) -> int:
    return maxi(0, points_total(b, data) - points_spent(b, data))

# Why a node cannot be lit now ("" when it can): unknown, lit, prereq (the node before it
# in its branch is dark), points.
static func talent_block(b: Dictionary, data: Dictionary, id: String) -> Dictionary:
    var table := talent_table(data)
    if not table.has(id) or int(table[id].tier) < 0:
        return {"code": "unknown", "args": [id]}
    var t: Dictionary = table[id]
    if lit(b, id):
        return {"code": "lit", "args": [t.name]}
    if t.prev != "" and not lit(b, t.prev):
        return {"code": "prereq", "args": [table[t.prev].name]}
    if points_free(b, data) < int(t.cost):
        return {"code": "points", "args": [int(t.cost), points_free(b, data)]}
    return {"code": "", "args": []}

# Why a template cannot be forged now ("" when it can): unknown, owned, badge (first clear
# only), locked (no clear of the unlock stage yet), scrap.
static func craft_block(b: Dictionary, data: Dictionary, id: String) -> Dictionary:
    var table := gear_table(data)
    if not table.has(id):
        return {"code": "unknown", "args": [id]}
    var g: Dictionary = table[id]
    if owns(b, id):
        return {"code": "owned", "args": [g.name]}
    if not normal_pool(data).has(id):
        return {"code": "badge", "args": [g.name, badge_stage(data, id)]}
    var unlock := str(data.progression.craft_unlock_stage)
    if not bool(b.stages.get(unlock, {}).get("stars", {}).get("clear", false)):
        return {"code": "locked", "args": [g.name, unlock]}
    var cost := int(data.progression.craft_cost)
    if int(b.wallet.get("scrap", 0)) < cost:
        return {"code": "scrap", "args": [cost, int(b.wallet.get("scrap", 0))]}
    return {"code": "", "args": []}

# ---- transactions ----

static func find_op(b: Dictionary, req: String) -> Dictionary:
    for e in b.get("ops", []):
        if e.req == req:
            return e.duplicate(true)
    return {}

static func _reject(b: Dictionary, code: String, args: Array) -> Dictionary:
    return {"ok": false, "body": b, "receipt": {}, "code": code, "args": args, "duplicate": false}

static func _done(n: Dictionary, e: Dictionary) -> Dictionary:
    if not n.has("ops"):
        n.ops = []
    n.ops.append(e)
    while n.ops.size() > OPS_KEEP:
        n.ops.pop_front()
    return {"ok": true, "body": n, "receipt": e.duplicate(true), "code": "", "args": [], "duplicate": false}

static func _replay(b: Dictionary, req: String) -> Dictionary:
    var old := find_op(b, req)
    if old.is_empty():
        return {}
    return {"ok": true, "body": b, "receipt": old, "code": "", "args": [], "duplicate": true}

# Forge one unowned normal template for craft_cost scrap.
static func craft(b: Dictionary, req: String, id: String, data: Dictionary) -> Dictionary:
    var again := _replay(b, req)
    if not again.is_empty():
        return again
    var why := craft_block(b, data, id)
    if why.code != "":
        return _reject(b, why.code, why.args)
    var n: Dictionary = b.duplicate(true)
    var cost := int(data.progression.craft_cost)
    n.wallet.scrap = int(n.wallet.scrap) - cost
    _add(n, id, 0, 1, data)
    return _done(n, {"req": req, "op": "craft", "gear": id, "q": 0, "scrap": cost, "coins": 0, "xp": 0})

# Why merge_count copies of id at quality q cannot be merged now ("" when they can):
# unknown, badge (one copy only, never merged), max_quality (gold is the top), count
# (fewer than merge_count copies), scrap (the fee).
static func merge_block(b: Dictionary, data: Dictionary, id: String, q: int) -> Dictionary:
    var table := gear_table(data)
    if not table.has(id) or q < 0 or q > max_quality(data):
        return {"code": "unknown", "args": [id]}
    if not normal_pool(data).has(id):
        return {"code": "merge_badge", "args": [table[id].name]}
    if q >= max_quality(data):
        return {"code": "max_quality", "args": [item_name(data, id, q)]}
    var need := int(data.progression.merge_count)
    if count(b, id, q) < need:
        return {"code": "count", "args": [need, item_name(data, id, q), count(b, id, q)]}
    var fee := merge_fee(data, q)
    if int(b.wallet.get("scrap", 0)) < fee:
        return {"code": "scrap", "args": [fee, int(b.wallet.get("scrap", 0))]}
    return {"code": "", "args": []}

# merge_count copies of id at quality q -> one copy at q + 1, for merge_scrap[q] scrap,
# in one body (one commit): never the copies taken without the new one, never twice.
static func merge(b: Dictionary, req: String, id: String, q: int, data: Dictionary) -> Dictionary:
    var again := _replay(b, req)
    if not again.is_empty():
        return again
    var why := merge_block(b, data, id, q)
    if why.code != "":
        return _reject(b, why.code, why.args)
    var n: Dictionary = b.duplicate(true)
    var fee := merge_fee(data, q)
    var need := int(data.progression.merge_count)
    n.wallet.scrap = int(n.wallet.scrap) - fee
    _add(n, id, q, -need, data)
    _add(n, id, q + 1, 1, data)
    return _done(n, {"req": req, "op": "merge", "gear": id, "from": q, "to": q + 1, "used": need,
        "scrap": fee, "coins": 0, "xp": 0})

# Why one copy of id at quality q cannot be dismantled ("" when it can): unknown,
# keep_badge (badges are kept), none (no such copy), equipped (the copy a slot uses: the
# only one left at the best quality of an equipped template; spare copies can go).
static func dismantle_block(b: Dictionary, data: Dictionary, id: String, q: int) -> Dictionary:
    var table := gear_table(data)
    if not table.has(id) or q < 0 or q > max_quality(data):
        return {"code": "unknown", "args": [id]}
    if not normal_pool(data).has(id):
        return {"code": "keep_badge", "args": [table[id].name]}
    if count(b, id, q) < 1:
        return {"code": "none", "args": [item_name(data, id, q)]}
    var slot := str(table[id].slot)
    if str(b.gear.get("equipped", {}).get(slot, "")) == id and q == best_quality(b, id) and count(b, id, q) == 1:
        return {"code": "equipped", "args": [item_name(data, id, q)]}
    return {"code": "", "args": []}

# One copy of id at quality q -> salvage_value(q) scrap.
static func dismantle(b: Dictionary, req: String, id: String, q: int, data: Dictionary) -> Dictionary:
    var again := _replay(b, req)
    if not again.is_empty():
        return again
    var why := dismantle_block(b, data, id, q)
    if why.code != "":
        return _reject(b, why.code, why.args)
    var n: Dictionary = b.duplicate(true)
    var gain := salvage_value(b, data, q)
    _add(n, id, q, -1, data)
    n.wallet.scrap = int(n.wallet.scrap) + gain
    return _done(n, {"req": req, "op": "dismantle", "gear": id, "q": q, "gain": gain, "scrap": 0, "coins": 0, "xp": 0})

# Lights one node for its tier's cost in talent points (no coins).
static func unlock(b: Dictionary, req: String, id: String, data: Dictionary) -> Dictionary:
    var again := _replay(b, req)
    if not again.is_empty():
        return again
    var why := talent_block(b, data, id)
    if why.code != "":
        return _reject(b, why.code, why.args)
    var cost := int(talent_table(data)[id].cost)
    var n: Dictionary = b.duplicate(true)
    if not (n.get("talents") is Dictionary):
        n.talents = {}
    n.talents[id] = 1
    return _done(n, {"req": req, "op": "unlock", "talent": id, "points": cost, "coins": 0, "scrap": 0, "xp": 0})

# KES-C-39: coins for the next team level, level_coins.base + level_coins.step x (level - 1)
# (no level_coins: free).
static func level_coins(b: Dictionary, data: Dictionary) -> int:
    var c: Dictionary = data.progression.get("level_coins", {})
    return int(c.get("base", 0)) + int(c.get("step", 0)) * (level(b) - 1)

# One team level for xp_per_level XP and level_coins coins (KES-C-39), up to max_level.
static func level_up(b: Dictionary, req: String, data: Dictionary) -> Dictionary:
    var again := _replay(b, req)
    if not again.is_empty():
        return again
    var p: Dictionary = data.progression
    if level(b) >= int(p.max_level):
        return _reject(b, "max_level", [int(p.max_level)])
    var cost := int(p.xp_per_level)
    if int(b.xp) < cost:
        return _reject(b, "xp", [cost, int(b.xp)])
    var price := level_coins(b, data)
    if int(b.wallet.coins) < price:
        return _reject(b, "coins", [price, int(b.wallet.coins)])
    var n: Dictionary = b.duplicate(true)
    n.xp = int(n.xp) - cost
    n.wallet.coins = int(n.wallet.coins) - price
    n.level = level(b) + 1
    return _done(n, {"req": req, "op": "level_up", "level": int(n.level), "xp": cost, "coins": price, "scrap": 0})

# Darkens every node and gives all their points back, for reset_coins coins
# (talent_tree; 0 makes it free). Refused when nothing is lit or the coins are short.
static func reset_talents(b: Dictionary, req: String, data: Dictionary) -> Dictionary:
    var again := _replay(b, req)
    if not again.is_empty():
        return again
    if talent_ranks(b, data).is_empty():
        return _reject(b, "nothing", [])
    var price := int(data.progression.talent_tree.reset_coins)
    if int(b.wallet.coins) < price:
        return _reject(b, "coins", [price, int(b.wallet.coins)])
    var refund := points_spent(b, data)
    var n: Dictionary = b.duplicate(true)
    n.wallet.coins = int(n.wallet.coins) - price
    n.talents = {}
    return _done(n, {"req": req, "op": "reset_talents", "refund": refund, "coins": price, "scrap": 0, "xp": 0})

# Puts an owned template into its own slot (replacing what was there).
static func equip(b: Dictionary, id: String, data: Dictionary) -> Dictionary:
    var table := gear_table(data)
    if not table.has(id):
        return _reject(b, "unknown", [id])
    if not owns(b, id):
        return _reject(b, "not_owned", [table[id].name])
    var n: Dictionary = b.duplicate(true)
    if not (n.gear.get("equipped") is Dictionary):
        n.gear.equipped = empty_slots(data)
    n.gear.equipped[table[id].slot] = id
    return {"ok": true, "body": n, "receipt": {}, "code": "", "args": [], "duplicate": false}

static func unequip(b: Dictionary, slot: String, data: Dictionary) -> Dictionary:
    if not data.progression.slots.has(slot):
        return _reject(b, "unknown", [slot])
    var n: Dictionary = b.duplicate(true)
    if not (n.gear.get("equipped") is Dictionary):
        n.gear.equipped = empty_slots(data)
    n.gear.equipped[slot] = ""
    return {"ok": true, "body": n, "receipt": {}, "code": "", "args": [], "duplicate": false}

# Loot of one settled run, in drop order, into the body n (in place; Profile.settle passes
# its own copy). C-33: every drop is kept as one copy at drop_quality (white), a repeat of
# a template already owned too (nothing is dismantled automatically any more); new marks
# the first copy of a template. Returns {drops: [{gear, q, new, scrap: 0}], scrap: 0}.
# Unknown IDs are ignored.
static func book_drops(n: Dictionary, drops: Array, data: Dictionary) -> Dictionary:
    var table := gear_table(data)
    var out: Array = []
    var q := clampi(int(data.progression.get("drop_quality", 0)), 0, max_quality(data))
    for id in drops:
        id = str(id)
        if not table.has(id):
            continue
        var first := not owns(n, id)
        _add(n, id, q, 1, data)
        out.append({"gear": id, "q": q, "new": first, "scrap": 0})
    return {"drops": out, "scrap": 0}

# ---- battle snapshot ----

# Battle modifiers of a loadout, taken once when the battle starts (docs/03 战斗属性在进场
#时做快照). Additive percentages of the same stat add up first (edge + strike, boots +
# march, cast + fuse); different kinds multiply. lead_skill / assist_skills are the skill
# entries fielded (skills.json), so the badges can check what the team actually has.
# gear_q: quality per gear ID (C-33; missing means white), scaling the normal templates and
# adding their purple+ extra (gear_fx_at).
static func battle_mods(gear: Array, talents: Dictionary, lead_skill_id: String, assist_skill_ids: Array,
        data: Dictionary, gear_q: Dictionary = {}) -> Dictionary:
    var p: Dictionary = data.progression
    var gfx: Dictionary = p.gear_fx
    var tfx: Dictionary = p.talent_fx
    # KES-C-59: hp_pct / wave_heal_pct (talents) are per hero; hp_add / wave_heal (gear, not
    # yet per hero) stay flat for the team and BattleSim splits them.
    var m := {"normal_add": 0.0, "skill_add": 0.0, "lead_add": 0.0, "lead_cd_mult": 1.0, "hp_add": 0, "hp_pct": 0.0,
        "speed_add": 0.0, "anchor_add": 0.0, "break_sec": 0.0, "wave_heal": 0, "wave_heal_pct": 0.0, "wave_gold": 0, "radius_add": 0.0,
        "interval_mult": 1.0, "twin": false, "range_add": 0.0, "fuse": {}, "coil": {}, "gear": gear.duplicate(),
        "talents": talents.duplicate(), "start_shield": 0, "taken_mult": 1.0, "kill_blast": {}, "thorns": {},
        "moving": {}, "gear_q": {}}
    for id in talents:
        if not tfx.has(id):
            continue
        var r := int(talents[id])
        var fx: Dictionary = tfx[id]
        for k in ["normal_add", "skill_add", "speed_add", "anchor_add", "break_sec", "radius_add", "hp_pct", "wave_heal_pct"]:
            if fx.has(k):
                m[k] += float(fx[k]) * r
        for k in ["hp_add", "wave_heal", "wave_gold", "start_shield"]:
            if fx.has(k):
                m[k] += int(fx[k]) * r
        for k in ["interval_mult", "lead_cd_mult", "taken_mult"]:
            if fx.has(k):
                m[k] *= pow(float(fx[k]), r)
        # The three capstones (KES-C-34), read by BattleSim as they are.
        for k in ["kill_blast", "thorns", "moving"]:
            if fx.has(k) and r > 0:
                m[k] = fx[k].duplicate(true)
    var lead_kind := str(data.skills.skills.get(lead_skill_id, {}).get("kind", ""))
    var fielded: Array = [lead_skill_id] + assist_skill_ids
    for id in gear:
        if not gfx.has(id):
            continue
        var fx: Dictionary = gfx[id]
        match id:
            "twin":
                if lead_skill_id == str(fx.twin_skill):
                    m.twin = true
                else:
                    m.range_add += float(fx.range_add)
            "fuse":
                if fielded.any(func(s): return fx.bomb_skills.has(s)):
                    m.fuse = {"delay": float(fx.delay), "ratio": float(fx.ratio)}
                else:
                    m.lead_add += float(fx.lead_add)
            "coil":
                if fx.chain_kinds.has(lead_kind):
                    m.coil = {"extra_jumps": int(fx.extra_jumps), "last_decay": float(fx.last_decay)}
                else:
                    m.interval_mult *= float(fx.interval_mult)
            _:
                var q := clampi(int(gear_q.get(id, 0)), 0, max_quality(data))
                m.gear_q[id] = q
                var at := gear_fx_at(data, id, q)
                _apply_fx(m, at.base)
                _apply_fx(m, at.extra)
    return m

static func _apply_fx(m: Dictionary, fx: Dictionary):
    for k in fx:
        if ADD_KEYS.has(k):
            m[k] += float(fx[k])
        elif INT_KEYS.has(k):
            m[k] += int(fx[k])
        elif MULT_KEYS.has(k):
            m[k] *= float(fx[k])
