extends RefCounted
# K07 recruitment rules (docs/04 原型与完整池分离、重复转换). Pure functions over plain
# Dictionaries, no file or Node access; every transaction returns a modified deep copy, so a
# rejected pull or a failed save leaves the caller's body as it was.
#
# Rates, pity and duplicate rules come from game/data/tavern.json (odds_bp, max_gap,
# duplicate, rank_up_cost, max_star_universal); tools/verify.py pick() / grant() are the
# reference and game/tests/k07_tavern.gd compares both on the same inputs.
#
# Pity per pool family (pool_family): miss_high = draws in a row that were SR (no SSR or
# better), miss_ur = draws in a row without UR. Order of judging one draw (roll in
# [0, 9999]): miss_ur >= max_gap.UR - 1 or roll < UR -> UR; else miss_high >= SSR_plus - 1 or
# roll < UR + SSR -> SSR; else SR. SR: both +1. SSR: miss_high 0, miss_ur +1. UR: both 0.
# Single and multi pulls run the same draw one by one, so a ten pull equals ten singles and
# a pity reached mid batch keeps counting.
#
# Profile fields used (profile body, schema 3 since K06b, see profile.gd; the tavern section is added here):
#   wallet.<ticket>: tickets per pool ticket kind ("blue", "gold").
#   heroes.owned[id] = {stars, shards}; a new hero clears its loan flag.
#   tavern = {pity: {family: {miss_high, miss_ur}}, universal: {SR, SSR, UR},
#             orders: [order], placed: [order_id]}
#   order = {order, pool, family, version, ticket, cost, items: [item], before, after}
#   item  = {n, hero, tier, roll, kind (new | shards | star_up | universal), stars, shards,
#            universal, miss_high, miss_ur}
# Gifts (first grants, tutorials) use gift(): duplicate rules apply, pity never changes.

const TIERS := ["SR", "SSR", "UR"]

static func empty_state() -> Dictionary:
    return {"pity": {}, "universal": {"SR": 0, "SSR": 0, "UR": 0}, "orders": [], "placed": []}

static func max_star(t: Dictionary) -> int:
    return (t.rank_up_cost as Array).size() + 1

# ---- one draw ----

static func counts(body: Dictionary, family: String) -> Dictionary:
    var p: Dictionary = body.get("tavern", {}).get("pity", {}).get(family, {})
    return {"miss_high": int(p.get("miss_high", 0)), "miss_ur": int(p.get("miss_ur", 0))}

# Tier and the counters after one draw. c = {miss_high, miss_ur}, roll in [0, 9999].
static func pick(c: Dictionary, roll: int, t: Dictionary) -> Dictionary:
    assert(roll >= 0 and roll < 10000, "roll out of range")
    var hi := int(c.miss_high)
    var ur := int(c.miss_ur)
    var u := int(t.odds_bp.UR)
    if ur >= int(t.max_gap.UR) - 1 or roll < u:
        return {"tier": "UR", "miss_high": 0, "miss_ur": 0}
    if hi >= int(t.max_gap.SSR_plus) - 1 or roll < u + int(t.odds_bp.SSR):
        return {"tier": "SSR", "miss_high": 0, "miss_ur": ur + 1}
    return {"tier": "SR", "miss_high": hi + 1, "miss_ur": ur + 1}

# Chance of each tier on the next draw in basis points, pity included (docs/04 table).
static func next_odds(c: Dictionary, t: Dictionary) -> Dictionary:
    var out := {"SR": 0, "SSR": 0, "UR": 0}
    var u := int(t.odds_bp.UR)
    if int(c.miss_ur) >= int(t.max_gap.UR) - 1:
        out.UR = 10000
    elif int(c.miss_high) >= int(t.max_gap.SSR_plus) - 1:
        out.UR = u
        out.SSR = 10000 - u
    else:
        out.UR = u
        out.SSR = int(t.odds_bp.SSR)
        out.SR = 10000 - u - out.SSR
    return out

# Per hero chance of the next draw (basis points as float): a tier's share split evenly
# over its configured IDs. A tier without IDs in this pool is not drawable (heroes() refuses
# such a pool), so every tier with a chance has at least one ID.
static func hero_odds(pool: Dictionary, c: Dictionary, t: Dictionary) -> Dictionary:
    var tiers := next_odds(c, t)
    var out := {}
    for tier in TIERS:
        var ids: Array = pool.heroes.get(tier, [])
        for id in ids:
            out[id] = float(tiers[tier]) / ids.size()
    return out

# Most draws still needed for a guaranteed UR / a guaranteed SSR or better.
static func worst_case(c: Dictionary, t: Dictionary) -> Dictionary:
    return {"UR": maxi(1, int(t.max_gap.UR) - int(c.miss_ur)),
        "SSR_plus": mini(maxi(1, int(t.max_gap.SSR_plus) - int(c.miss_high)), maxi(1, int(t.max_gap.UR) - int(c.miss_ur)))}

# ---- duplicates ----

# One whole card of a hero. h = {stars, shards} or {} when not owned. Returns
# {stars, shards, universal (added same-tier universal shards), kind}.
static func grant(h: Dictionary, t: Dictionary) -> Dictionary:
    if h.is_empty() or int(h.get("stars", 0)) <= 0:
        return {"stars": 1, "shards": 0, "universal": 0, "kind": "new"}
    var star := int(h.stars)
    var shards := int(h.get("shards", 0))
    if star >= max_star(t):
        return {"stars": star, "shards": shards, "universal": int(t.max_star_universal), "kind": "universal"}
    shards += int(t.duplicate)
    var cost := int(t.rank_up_cost[star - 1])
    if shards >= cost:
        return {"stars": star + 1, "shards": shards - cost, "universal": 0, "kind": "star_up"}
    return {"stars": star, "shards": shards, "universal": 0, "kind": "shards"}

# Books one card of hero (tier) into body n in place; returns the grant result.
static func _apply(n: Dictionary, hero: String, tier: String, t: Dictionary) -> Dictionary:
    var owned: Dictionary = n.heroes.owned
    var g := grant(owned.get(hero, {}), t)
    # KES-C-101: the hero keeps its level, XP, tree and slots (Heroes); a new one starts at 1.
    var e: Dictionary = owned[hero].duplicate(true) if owned.get(hero) is Dictionary else {}
    e.stars = g.stars
    e.shards = g.shards
    owned[hero] = e
    n.heroes.loans.erase(hero)
    var u: Dictionary = n.tavern.universal
    u[tier] = int(u.get(tier, 0)) + int(g.universal)
    return g

static func with_state(b: Dictionary) -> Dictionary:
    var n: Dictionary = b.duplicate(true)
    if not (n.get("tavern") is Dictionary):
        n.tavern = empty_state()
    for k in empty_state():
        if not n.tavern.has(k):
            n.tavern[k] = empty_state()[k]
    for tier in TIERS:
        if not n.tavern.universal.has(tier):
            n.tavern.universal[tier] = 0
    for id in n.heroes.owned:
        var h: Dictionary = n.heroes.owned[id]
        if not h.has("shards"):
            h.shards = 0
    return n

# A hero given outside recruitment (first gift, tutorial): duplicate rules, no pity change.
static func gift(b: Dictionary, hero: String, tier: String, t: Dictionary) -> Dictionary:
    var n := with_state(b)
    var g := _apply(n, hero, tier, t)
    return {"body": n, "grant": g}

# ---- pulls ----

static func order_of(b: Dictionary, order_id: String) -> Dictionary:
    for o in b.get("tavern", {}).get("orders", []):
        if o.order == order_id:
            return o.duplicate(true)
    return {}

# "" or why the pool cannot be drawn from (missing tier IDs, no ticket kind).
static func pool_error(pool: Dictionary) -> String:
    if str(pool.get("ticket", "")) == "" or str(pool.get("family", "")) == "":
        return "pool"
    for tier in TIERS:
        if (pool.get("heroes", {}).get(tier, []) as Array).is_empty():
            return "tier:" + tier
    return ""

# Draws count cards from pool as order order_id. source.call(max) returns an integer in
# [0, max]: first the tier roll (max 9999), then the index inside the tier (max = IDs - 1).
# Returns {ok, code, body, order, duplicate}:
#   code "" | "tickets" (not enough tickets: nothing deducted, nothing drawn) | "count" |
#   "pool". An order_id already booked returns the stored order and the body unchanged, so a
#   skipped presentation, a reopened screen or a replayed request never draws again.
static func pull(b: Dictionary, pool: Dictionary, count: int, order_id: String, source: Callable, t: Dictionary,
        keep: Dictionary = {}) -> Dictionary:
    var old := order_of(b, order_id)
    if not old.is_empty():
        return {"ok": true, "code": "", "body": b, "order": old, "duplicate": true}
    if b.get("tavern", {}).get("placed", []).has(order_id):
        return {"ok": false, "code": "expired", "body": b, "order": {}, "duplicate": true}
    if count < 1:
        return {"ok": false, "code": "count", "body": b, "order": {}, "duplicate": false}
    var perr := pool_error(pool)
    if perr != "":
        return {"ok": false, "code": "pool", "body": b, "order": {}, "duplicate": false}
    var ticket := str(pool.ticket)
    var cost := count
    if int(b.wallet.get(ticket, 0)) < cost:
        return {"ok": false, "code": "tickets", "body": b, "order": {}, "duplicate": false,
            "have": int(b.wallet.get(ticket, 0)), "need": cost}
    var n := with_state(b)
    n.wallet[ticket] = int(n.wallet[ticket]) - cost
    var family := str(pool.family)
    var c := counts(n, family)
    var before := c.duplicate()
    var items: Array = []
    for i in range(count):
        var roll := int(source.call(9999))
        var p := pick(c, roll, t)
        c = {"miss_high": p.miss_high, "miss_ur": p.miss_ur}
        var ids: Array = pool.heroes[p.tier]
        var k := clampi(int(source.call(ids.size() - 1)), 0, ids.size() - 1)
        var hero := str(ids[k])
        var g := _apply(n, hero, p.tier, t)
        items.append({"n": i + 1, "hero": hero, "tier": p.tier, "roll": roll, "kind": g.kind, "stars": g.stars,
            "shards": g.shards, "universal": g.universal, "miss_high": c.miss_high, "miss_ur": c.miss_ur})
    n.tavern.pity[family] = c
    var o := {"order": order_id, "pool": str(pool.id), "family": family, "version": int(pool.get("version", 1)),
        "ticket": ticket, "cost": cost, "items": items, "before": before, "after": c.duplicate()}
    n.tavern.orders.append(o)
    n.tavern.placed.append(order_id)
    _trim(n.tavern.orders, int(keep.get("orders", 50)))
    _trim(n.tavern.placed, maxi(int(keep.get("placed", 200)), int(keep.get("orders", 50))))
    return {"ok": true, "code": "", "body": n, "order": o.duplicate(true), "duplicate": false}

# Highest tier first, then earliest; -1 for an empty list. Used to show the best card of a
# ten pull before the full grid (docs/04 体验和演出).
static func best_index(items: Array, only_new := false) -> int:
    var best := -1
    for i in range(items.size()):
        if only_new and items[i].kind != "new":
            continue
        if best < 0 or TIERS.find(items[i].tier) > TIERS.find(items[best].tier):
            best = i
    return best

# ---- team placement after a new card ("替换主将 / 放入援军 / 稍后") ----

# where "lead": hero becomes the lead; if it was an aid it swaps places with the old lead.
# where "aid": first empty aid slot, otherwise replaces the right aid; a hero already
# fielded as an aid stays where it is; the current lead moves to that aid slot.
# KES-C-47: open is the open slot count; an "aid" placement only uses open aid slots (the
# last open one is replaced when they are full). With no open aid slot nothing changes.
# Returns the new team ({lead, aids}); the caller validates it (TeamRules).
static func place(team: Dictionary, hero: String, where: String, open := 3) -> Dictionary:
    var ids: Array = [team.get("lead")]
    var aids: Array = team.get("aids", [])
    for i in range(2):
        ids.append(aids[i] if i < aids.size() else null)
    var at := ids.find(hero)
    if where == "lead":
        if at == 0:
            return {"lead": ids[0], "aids": [ids[1], ids[2]]}
        if at > 0:
            ids[at] = ids[0]
        ids[0] = hero
    else:
        if at > 0 or open < 2:
            return {"lead": ids[0], "aids": [ids[1], ids[2]]}
        var slot := 1 if ids[1] == null else mini(2, open - 1)
        if at == 0:
            # The lead itself moves to the aids: the slot it leaves takes the replaced aid.
            ids[0] = ids[slot]
        ids[slot] = hero
    return {"lead": ids[0], "aids": [ids[1], ids[2]]}

# ---- checks ----

static func _count(v) -> bool:
    return (v is float or v is int) and float(v) >= 0 and float(v) == floorf(float(v))

# "" or the first bad field of the tavern part of a body.
static func check(b: Dictionary) -> String:
    var s = b.get("tavern")
    if not (s is Dictionary):
        return "tavern"
    if not (s.get("pity") is Dictionary) or not (s.get("universal") is Dictionary) \
            or not (s.get("orders") is Array) or not (s.get("placed") is Array):
        return "tavern.shape"
    for f in s.pity:
        var p = s.pity[f]
        if not (p is Dictionary) or not _count(p.get("miss_high")) or not _count(p.get("miss_ur")):
            return "tavern.pity." + str(f)
    for tier in TIERS:
        if not _count(s.universal.get(tier)):
            return "tavern.universal." + tier
    for id in b.heroes.owned:
        var h = b.heroes.owned[id]
        if not (h is Dictionary) or not _count(h.get("stars")) or not _count(h.get("shards", 0)):
            return "heroes.owned." + str(id)
    for o in s.orders:
        if not (o is Dictionary) or not (o.get("order") is String) or not (o.get("items") is Array):
            return "tavern.orders"
    return ""

static func _trim(a: Array, keep: int):
    while a.size() > maxi(1, keep):
        a.pop_front()
