extends RefCounted
# K06b growth rules (docs/03 资源账本): loot booking, forging and the gear slots (KES-C-60: three
# per hero), plus the battle snapshot gear produces. Pure logic on plain Dictionaries; numbers
# come from progression.json (gear_fx, costs) and battle.json (which stage's first clear gives
# which badge). KES-C-101: the team level and the KES-C-77 talent tree (三翼星盘) are gone; each
# hero's level, XP and skill talent tree are src/meta/heroes.gd.
#
# Every spending transaction (craft, merge, dismantle; Heroes.invest and reset too) takes a
# request ID and returns {ok, body, receipt, code, args, duplicate}:
#   - ok false: nothing changed, body is the input; code names the reason (coins, scrap,
#     badge, locked, unknown, nothing, ...), args fill the text.
#   - ok true: body is a new deep copy with the cost taken and the item given in the same
#     body, so one commit holds both (SAVE-01: never paid without the item, never twice).
#     The receipt is appended to body.ops.
#   - a request ID already in body.ops returns the stored receipt and the body unchanged.
# equip / unequip / auto_equip cost nothing and are idempotent, so they take no request ID.
#
# C-33 qualities: every gear copy has a quality (white, green, blue, purple, gold; index 0-4
# in progression.json qualities). The profile keeps a stock of copies per template and
# quality (gear.stock {id: [count per quality]}); drops can repeat a template and add a
# white copy. merge turns merge_count copies of one template and quality into one copy a
# quality higher (merge_scrap scrap fee), up to gold; dismantle turns one copy into scrap.
#
# KES-C-60 each hero's own gear (docs/design/heroes-growth-gear.html section 5, plan A): every
# hero has its own weapon, armor and badge slot, kept in gear.worn {hero: {slot: {id, q}}}.
# A slot holds one copy (template and quality) of the shared stock; gear.stock still counts
# every copy, worn or not, and a copy is worn by one hero at a time, so the copies of (id, q)
# worn never exceed its count (free_count is the rest). Gear stays on a hero who leaves the
# team. equip moves a copy onto a hero (a free one, else one another hero wears: that hero
# loses it), auto_equip fills a hero's slots from the free copies and those of heroes not in
# the team. Merging and dismantling only take free copies. Effects only touch the wearer
# (battle_mods: m.heroes). Forging makes another copy of any normal template, and a badge
# once its stage has been won (badge_craft_cost scrap).
const OPS_KEEP := 64
const Gear = preload("res://src/meta/gear.gd")      # KES-C-99 (the switch, the kit)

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
const ADD_KEYS := ["normal_add", "skill_add", "speed_add", "anchor_add", "radius_add", "hp_pct", "wave_heal_pct", "range_add"]
const INT_KEYS := []
const MULT_KEYS := ["interval_mult", "cd_mult"]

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

static func owns(b: Dictionary, id: String) -> bool:
    return total(b, id) > 0

static func empty_slots(data: Dictionary) -> Dictionary:
    var out := {}
    for s in data.progression.slots:
        out[s] = ""
    return out

# ---- worn gear (KES-C-60) ----

# A hero's slots as stored: {slot: {id, q}} ({} when it wears nothing).
static func worn_of(b: Dictionary, hero: String) -> Dictionary:
    var w = b.gear.get("worn", {})
    var e = w.get(hero, {}) if w is Dictionary else {}
    return e if e is Dictionary else {}

# Heroes wearing a copy of id at quality q, sorted.
static func wearers(b: Dictionary, id: String, q: int) -> Array:
    var out: Array = []
    var w = b.gear.get("worn", {})
    if w is Dictionary:
        for h in w:
            var e = w[h]
            if not (e is Dictionary):
                continue
            for s in e:
                var x = e[s]
                if x is Dictionary and str(x.get("id", "")) == id and int(x.get("q", -1)) == q:
                    out.append(str(h))
    out.sort()
    return out

static func worn_count(b: Dictionary, id: String, q: int) -> int:
    return wearers(b, id, q).size()

# Copies of id at quality q nobody wears.
static func free_count(b: Dictionary, id: String, q: int) -> int:
    return maxi(0, count(b, id, q) - worn_count(b, id, q))

# What a hero wears that this build knows, in the template's own slot and in stock, as {id: q}
# in slot order (a content update must not crash or grant anything).
static func hero_gear(b: Dictionary, hero: String, data: Dictionary) -> Dictionary:
    var table := gear_table(data)
    var w := worn_of(b, hero)
    var out := {}
    for s in data.progression.slots:
        var x = w.get(s)
        if not (x is Dictionary):
            continue
        var id := str(x.get("id", ""))
        var q := int(x.get("q", -1))
        if table.has(id) and table[id].slot == s and q >= 0 and count(b, id, q) > 0:
            out[id] = q
    return out

# The copy in one of a hero's slots, {id, q}, or {} for an empty (or unknown) slot.
static func slot_item(b: Dictionary, hero: String, slot: String, data: Dictionary) -> Dictionary:
    var g := hero_gear(b, hero, data)
    var table := gear_table(data)
    for id in g:
        if table[id].slot == slot:
            return {"id": id, "q": int(g[id])}
    return {}

# What a new battle starts with (BattleSim options). gear: what each hero wears,
# {hero: {id: q}} (KES-C-60; the battle only reads its fielded heroes). KES-C-99: with the new
# gear switched on (gear.json enabled) also kit {hero: [worn items]} (Gear.loadout).
# KES-C-61: stars ({hero ID: n}) of every owned hero. KES-C-101: heroes {id: level, stars,
# tree points, skill slots} (Heroes.loadout_of) of every owned hero.
static func loadout(b: Dictionary, data: Dictionary) -> Dictionary:
    var gear := {}
    var w = b.gear.get("worn", {})
    if w is Dictionary:
        for h in w:
            var g := hero_gear(b, str(h), data)
            if not g.is_empty():
                gear[str(h)] = g
    var stars := {}
    var heroes := {}
    var hs = load("res://src/meta/heroes.gd")      # (heroes.gd preloads this file)
    for id in b.get("heroes", {}).get("owned", {}):
        stars[str(id)] = hero_star(b, str(id), data)
        if data.get("classes", {}).get("heroes", {}).has(str(id)):
            heroes[str(id)] = hs.loadout_of(b, str(id), data)
    var out := {"gear": gear, "stars": stars, "heroes": heroes}
    if Gear.on(data):
        out["kit"] = Gear.loadout(b)
    return out

# ---- stars (KES-C-61) ----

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

# Whole percent a star adds ({damage, hp}), for the screens.
static func star_bonus(data: Dictionary, star: int) -> Dictionary:
    return {"star": clampi(star, 1, max_star(data)), "damage": roundi((star_damage(data, star) - 1.0) * 100.0),
        "hp": roundi((star_hp(data, star) - 1.0) * 100.0)}

# Scrap from dismantling one copy of quality q: salvage x (q + 1). (KES-C-77: the old tree's
# 精炼 node is gone.)
static func salvage_value(_b: Dictionary, data: Dictionary, q := 0) -> int:
    return int(data.progression.salvage) * (q + 1)

# Scrap to forge one white copy: craft_cost for a normal template, badge_craft_cost for a
# badge (KES-C-60; -1: badges cannot be forged).
static func craft_price(data: Dictionary, id: String) -> int:
    if normal_pool(data).has(id):
        return int(data.progression.craft_cost)
    return int(data.progression.get("badge_craft_cost", -1))

static func _won(b: Dictionary, stage_id: String) -> bool:
    var e = b.stages.get(stage_id, {})
    return e is Dictionary and (bool(e.get("first", false)) or bool(e.get("stars", {}).get("clear", false)))

# Why a template cannot be forged now ("" when it can): unknown, badge (a badge before its
# stage is won, or badges not forgeable at all), locked (no clear of the unlock stage yet),
# scrap. KES-C-60: a template already owned can be forged again (more slots to fill).
static func craft_block(b: Dictionary, data: Dictionary, id: String) -> Dictionary:
    if Gear.on(data):
        return {"code": "off", "args": []}      # KES-C-99
    var table := gear_table(data)
    if not table.has(id):
        return {"code": "unknown", "args": [id]}
    var g: Dictionary = table[id]
    var cost := craft_price(data, id)
    if not normal_pool(data).has(id):
        var st := badge_stage(data, id)
        if cost < 0 or not _won(b, st):
            return {"code": "badge", "args": [g.name, st]}
    else:
        var unlock := str(data.progression.craft_unlock_stage)
        if not bool(b.stages.get(unlock, {}).get("stars", {}).get("clear", false)):
            return {"code": "locked", "args": [g.name, unlock]}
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

# Forge one white copy for craft_price scrap.
static func craft(b: Dictionary, req: String, id: String, data: Dictionary) -> Dictionary:
    var again := _replay(b, req)
    if not again.is_empty():
        return again
    if Gear.on(data):
        return _reject(b, "off", [])     # KES-C-99: no forging with the new gear on
    var why := craft_block(b, data, id)
    if why.code != "":
        return _reject(b, why.code, why.args)
    var n: Dictionary = b.duplicate(true)
    var cost := craft_price(data, id)
    n.wallet.scrap = int(n.wallet.scrap) - cost
    _add(n, id, 0, 1, data)
    return _done(n, {"req": req, "op": "craft", "gear": id, "q": 0, "scrap": cost, "coins": 0, "xp": 0})

# Why merge_count copies of id at quality q cannot be merged now ("" when they can):
# unknown, badge (badges are never merged), max_quality (gold is the top), count (fewer than
# merge_count copies), worn (KES-C-60: enough copies, but more than one of them is worn),
# scrap (the fee). One worn copy may go in: its wearer gets the merged copy (merge_wearer).
static func merge_block(b: Dictionary, data: Dictionary, id: String, q: int) -> Dictionary:
    if Gear.on(data):
        return {"code": "off", "args": []}      # KES-C-99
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
    if free_count(b, id, q) < need - 1:
        return {"code": "worn", "args": [need, item_name(data, id, q), free_count(b, id, q)]}
    var fee := merge_fee(data, q)
    if int(b.wallet.get("scrap", 0)) < fee:
        return {"code": "scrap", "args": [fee, int(b.wallet.get("scrap", 0))]}
    return {"code": "", "args": []}

# KES-C-60: the hero whose copy a merge uses (and who then wears the merged one): "" when
# there are enough free copies, else the first wearer of id at quality q (teammates first).
static func merge_wearer(b: Dictionary, id: String, q: int, data: Dictionary) -> String:
    if free_count(b, id, q) >= int(data.progression.merge_count):
        return ""
    var team := team_ids(b)
    var all := wearers(b, id, q)
    for h in all:
        if team.has(h):
            return h
    return all[0] if not all.is_empty() else ""

# merge_count copies of id at quality q -> one copy at q + 1, for merge_scrap[q] scrap,
# in one body (one commit): never the copies taken without the new one, never twice.
# A worn copy that goes in is replaced on its wearer by the merged one (receipt "onto").
static func merge(b: Dictionary, req: String, id: String, q: int, data: Dictionary) -> Dictionary:
    var again := _replay(b, req)
    if not again.is_empty():
        return again
    if Gear.on(data):
        return _reject(b, "off", [])     # KES-C-99: no merging with the new gear on
    var why := merge_block(b, data, id, q)
    if why.code != "":
        return _reject(b, why.code, why.args)
    var n: Dictionary = b.duplicate(true)
    var fee := merge_fee(data, q)
    var need := int(data.progression.merge_count)
    var onto := merge_wearer(b, id, q, data)
    n.wallet.scrap = int(n.wallet.scrap) - fee
    _add(n, id, q, -need, data)
    _add(n, id, q + 1, 1, data)
    if onto != "":
        _slots_of(n, onto)[str(gear_table(data)[id].slot)] = {"id": id, "q": q + 1}
    return _done(n, {"req": req, "op": "merge", "gear": id, "from": q, "to": q + 1, "used": need,
        "scrap": fee, "coins": 0, "xp": 0, "onto": onto})

# Why one copy of id at quality q cannot be dismantled ("" when it can): unknown,
# keep_badge (badges are kept), none (no such copy), equipped (every copy of it is worn by a
# hero, KES-C-60; spare copies can go).
static func dismantle_block(b: Dictionary, data: Dictionary, id: String, q: int) -> Dictionary:
    if Gear.on(data):
        return {"code": "off", "args": []}      # KES-C-99
    var table := gear_table(data)
    if not table.has(id) or q < 0 or q > max_quality(data):
        return {"code": "unknown", "args": [id]}
    if not normal_pool(data).has(id):
        return {"code": "keep_badge", "args": [table[id].name]}
    if count(b, id, q) < 1:
        return {"code": "none", "args": [item_name(data, id, q)]}
    if free_count(b, id, q) < 1:
        return {"code": "equipped", "args": [item_name(data, id, q)]}
    return {"code": "", "args": []}

# One copy of id at quality q -> salvage_value(q) scrap.
static func dismantle(b: Dictionary, req: String, id: String, q: int, data: Dictionary) -> Dictionary:
    var again := _replay(b, req)
    if not again.is_empty():
        return again
    if Gear.on(data):
        return _reject(b, "off", [])     # KES-C-99: no dismantling with the new gear on
    var why := dismantle_block(b, data, id, q)
    if why.code != "":
        return _reject(b, why.code, why.args)
    var n: Dictionary = b.duplicate(true)
    var gain := salvage_value(b, data, q)
    _add(n, id, q, -1, data)
    n.wallet.scrap = int(n.wallet.scrap) + gain
    return _done(n, {"req": req, "op": "dismantle", "gear": id, "q": q, "gain": gain, "scrap": 0, "coins": 0, "xp": 0})

# ---- wearing (KES-C-60) ----

static func hero_known(hero: String, data: Dictionary) -> bool:
    return data.get("classes", {}).get("heroes", {}).has(hero)

static func _ok(n: Dictionary, e: Dictionary) -> Dictionary:
    return {"ok": true, "body": n, "receipt": e, "code": "", "args": [], "duplicate": false}

# n.gear.worn[hero] as a Dictionary to write into (in place).
static func _slots_of(n: Dictionary, hero: String) -> Dictionary:
    if not (n.gear.get("worn") is Dictionary):
        n.gear.worn = {}
    if not (n.gear.worn.get(hero) is Dictionary):
        n.gear.worn[hero] = {}
    return n.gear.worn[hero]

# Drops a hero's empty entry so the body stays small (in place).
static func _tidy(n: Dictionary, hero: String):
    if n.gear.get("worn") is Dictionary and n.gear.worn.get(hero) is Dictionary and n.gear.worn[hero].is_empty():
        n.gear.worn.erase(hero)

# The heroes in the body's team (lead and aids).
static func team_ids(b: Dictionary) -> Array:
    var t = b.get("team", {})
    var out: Array = []
    if t is Dictionary:
        if t.get("lead") is String:
            out.append(t.lead)
        for a in t.get("aids", []):
            if a is String:
                out.append(a)
    return out

# Who gives up a copy of id at quality q that hero wants: a hero outside the team first, then
# a teammate (sorted by ID within each); "" when only hero itself wears one.
static func _donor(b: Dictionary, hero: String, id: String, q: int) -> String:
    var team := team_ids(b)
    var all := wearers(b, id, q).filter(func(h): return h != hero)
    for h in all:
        if not team.has(h):
            return h
    return all[0] if not all.is_empty() else ""

# The quality a tap on a template gives hero: its best free copy, else the best copy another
# hero wears; -1 when there is none (or hero already wears the only ones).
static func pick_quality(b: Dictionary, hero: String, id: String, data: Dictionary) -> int:
    for q in range(max_quality(data), -1, -1):
        if free_count(b, id, q) > 0:
            return q
    for q in range(max_quality(data), -1, -1):
        if _donor(b, hero, id, q) != "":
            return q
    return -1

# Puts a copy of id at quality q into hero's slot for it, replacing what was there (that copy
# goes back to the stock). With no free copy, the copy comes off the hero _donor names (the
# receipt's "from"). Rejected: unknown (template, quality or hero), not_owned (no such copy).
# Wearing it already changes nothing. Equipping costs nothing, so it takes no request ID.
static func equip(b: Dictionary, hero: String, id: String, q: int, data: Dictionary) -> Dictionary:
    var table := gear_table(data)
    if not table.has(id) or q < 0 or q > max_quality(data) or not hero_known(hero, data):
        return _reject(b, "unknown", [id])
    if count(b, id, q) < 1:
        return _reject(b, "not_owned", [item_name(data, id, q) if normal_pool(data).has(id) else table[id].name])
    var slot := str(table[id].slot)
    var cur := slot_item(b, hero, slot, data)
    var e := {"op": "equip", "hero": hero, "slot": slot, "gear": id, "q": q, "from": "", "off": cur}
    if cur.get("id", "") == id and int(cur.get("q", -1)) == q:
        return _ok(b, e)
    var n: Dictionary = b.duplicate(true)
    if free_count(b, id, q) < 1:
        e.from = _donor(b, hero, id, q)
        _slots_of(n, e.from).erase(slot)
        _tidy(n, e.from)
    _slots_of(n, hero)[slot] = {"id": id, "q": q}
    return _ok(n, e)

# Empties one of hero's slots (the copy goes back to the stock). An empty slot stays as it is.
static func unequip(b: Dictionary, hero: String, slot: String, data: Dictionary) -> Dictionary:
    if not data.progression.slots.has(slot) or not hero_known(hero, data):
        return _reject(b, "unknown", [slot])
    var cur := slot_item(b, hero, slot, data)
    var e := {"op": "unequip", "hero": hero, "slot": slot, "off": cur}
    var n: Dictionary = b.duplicate(true)
    if n.gear.get("worn") is Dictionary and n.gear.worn.get(hero) is Dictionary:
        n.gear.worn[hero].erase(slot)
        _tidy(n, hero)
    return _ok(n, e)

# 一键换装: for each of hero's slots, the best copy it can take without stripping a teammate:
# free copies and those worn by heroes outside the team. An empty slot takes the highest
# quality there is (ties: a free copy before one taken off
# a benched hero, then progression.json order); a full one only changes for a higher quality.
# Rejected with "nothing_better" when no slot would change.
# The receipt lists the changes ({slot, gear, q, from, off}).
static func _better(a: Dictionary, b: Dictionary) -> bool:
    if int(a.q) != int(b.q):
        return int(a.q) > int(b.q)
    return a.from == "" and b.from != ""

static func auto_equip(b: Dictionary, hero: String, data: Dictionary) -> Dictionary:
    if not hero_known(hero, data):
        return _reject(b, "unknown", [hero])
    var table := gear_table(data)
    var team := team_ids(b)
    var n: Dictionary = b
    var copied := false
    var changes: Array = []
    for slot in data.progression.slots:
        var cur := slot_item(n, hero, slot, data)
        var best := {}
        for id in gear_ids(data):
            if table[id].slot != slot:
                continue
            for q in range(max_quality(data), -1, -1):
                var takers := wearers(n, id, q).filter(func(h): return h != hero and not team.has(h))
                if free_count(n, id, q) < 1 and takers.is_empty():
                    continue
                var c := {"id": id, "q": q, "from": "" if free_count(n, id, q) > 0 else str(takers[0])}
                if best.is_empty() or _better(c, best):
                    best = c
                break
        if best.is_empty() or (not cur.is_empty() and int(best.q) <= int(cur.q)):
            continue
        if not copied:
            n = b.duplicate(true)
            copied = true
        if best.from != "":
            _slots_of(n, best.from).erase(slot)
            _tidy(n, best.from)
        _slots_of(n, hero)[slot] = {"id": best.id, "q": int(best.q)}
        changes.append({"slot": slot, "gear": best.id, "q": int(best.q), "from": best.from, "off": cur})
    if changes.is_empty():
        return _reject(b, "nothing_better", [])
    return _ok(n, {"op": "auto_equip", "hero": hero, "changes": changes})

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
#时做快照). KES-C-60: m.heroes holds one hero_mods entry per fielded hero with what that hero
# wears ({hero: {id: q}} in gear; the quality scales the normal templates and adds their purple+
# extra, gear_fx_at). An Array of gear IDs (tests, tools) means the first slot's hero wears
# them, at the qualities in gear_q. KES-C-101: the talents are each hero's tree (Heroes), so the
# snapshot is gear only.
static func battle_mods(gear, team: Dictionary, data: Dictionary, gear_q: Dictionary = {}) -> Dictionary:
    var m := {"gear": {}, "heroes": {}}
    var worn := worn_map(gear, gear_q, team)
    var ids: Array = [team.get("lead")] + Array(team.get("aids", []))
    for h in ids:
        if not (h is String) or not hero_known(h, data):
            continue
        var g: Dictionary = worn.get(h, {})
        m.heroes[h] = hero_mods(g, data)
        if not g.is_empty():
            m.gear[h] = g.duplicate()
    return m

# {hero: {id: q}} from either form battle_mods takes.
static func worn_map(gear, gear_q: Dictionary, team: Dictionary) -> Dictionary:
    if gear is Dictionary:
        return gear
    var g := {}
    for id in gear:
        g[str(id)] = int(gear_q.get(id, 0))
    return {str(team.get("lead", "")): g} if not g.is_empty() else {}

# One hero's gear modifiers. KES-C-101: the badges no longer hook the old lead and assist
# skills: twin widens its wearer's skills (range_add), fuse adds to their damage (skill_add),
# coil shortens its normal attack (interval_mult). anchor_add and radius_add move the rally
# point, so BattleSim reads them from the first slot's hero only.
static func hero_mods(g: Dictionary, data: Dictionary) -> Dictionary:
    var gfx: Dictionary = data.progression.gear_fx
    var hm := {"normal_add": 0.0, "skill_add": 0.0, "cd_mult": 1.0, "hp_pct": 0.0, "speed_add": 0.0, "anchor_add": 0.0,
        "radius_add": 0.0, "interval_mult": 1.0, "wave_heal_pct": 0.0, "range_add": 0.0, "gear_q": {}}
    for id in g:
        if not gfx.has(id):
            continue
        var q := clampi(int(g[id]), 0, max_quality(data))
        hm.gear_q[id] = q
        var at := gear_fx_at(data, id, q)
        _apply_fx(hm, at.base)
        _apply_fx(hm, at.extra)
    return hm

static func _apply_fx(m: Dictionary, fx: Dictionary):
    for k in fx:
        if not m.has(k):
            continue
        if ADD_KEYS.has(k):
            m[k] += float(fx[k])
        elif INT_KEYS.has(k):
            m[k] += int(fx[k])
        elif MULT_KEYS.has(k):
            m[k] *= float(fx[k])
