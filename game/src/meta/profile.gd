extends RefCounted
# K06a local profile body (docs/07 持久化): the persisted team, coins, XP, first clears and
# best stage stars, plus the settlement ledger. Pure logic on plain Dictionaries, no file
# access (SaveStore does the writing). Every change returns a modified deep copy, so a
# failed save leaves the caller's state as it was.
#
# Schema 10 (current, KES-C-71 bestiary; schema 9 KES-C-80 features opened stage by stage;
# schema 8 KES-C-77 talent tree plan A):
#   {schema, rev, content, profile_id,
#    team: {lead, aids:[a, b]}, team_slots (open slots, 1..3: lead, left aid, right aid),
#    level, xp (unspent), wallet: {coins, scrap, ...},
#    heroes: {owned: {id: {stars}}, loans: {id: kind}},
#    gear: {stock: {id: [copies per quality, white..gold]} (every copy, worn or not),
#           worn: {hero: {slot: {id, q}}} (empty slots left out; at most count(id, q) copies
#           of one template and quality are worn in all)},
#    talents: {node id: rank 1..3} (lit tree nodes), talent_refund (points given back by migration),
#    talent_free_reset (tree resets left that take no coins), talent_notice (optional: points the
#    old tree held, shown once when the new tree first opens, then removed),
#    stages: {stage_id: {stars: {clear, hp, time}, first: bool}},
#    settled: [run_id],
#    ledger: [{run, stage, outcome, coins, xp, first, first_key, drops: [{gear, new, scrap}], scrap}],
#    ops: [{req, op, coins, scrap, xp, ...}] (spending receipts, Progression),
#    tavern: {pity, universal, orders, placed} (optional, K07b: added by the first pull,
#            src/meta/tavern.gd; checked by Tavern.check when present),
#    intros: [feature id] (first-time intros still to show, oldest first),
#    bestiary: {unit: 1} (KES-C-71: enemies met, src/meta/bestiary.gd)}
# KES-C-80: which features are open is not stored; src/meta/unlocks.gd reads it from the won
# stages (data/unlocks.json), so a migrated profile has every feature of the stages it won.
# settle() queues the intros of the features a first clear opens; the flow removes one once it
# was shown. Before 关卡星章 opens (data/unlocks.json "stars") a run only books the clear
# star (the stage's clear record, which opens the next stage): no 用时 / 无人倒下 stars and no
# star tickets. Migrating 8 -> 9 adds intros [] and changes nothing else: an old profile never
# replays the intros of what it already used.
# KES-C-71: schema 9 had no bestiary. Migrating to 10 fills it with the units of every stage
# the save has already won (first clear booked or the clear star held: field order, field boss
# and what its kit summons); settle() adds the units each booked run met. Nothing else changes.
# KES-C-77: schema 7 had the KES-C-34 tree (three branches of six nodes, talents {id: 1}).
# Migrating to 8 moves that table to talents_v7 untouched and lights nothing, so every point
# the old tree held is free again (talent_refund stays as it is); talent_free_reset gets
# talent_tree.free_resets and talent_notice the points the old tree held (V7_COSTS; unknown
# IDs and bad ranks count nothing). Coins once paid for resets stay spent.
# KES-C-60: schema 6 had one set of three slots for the whole team, gear.equipped {slot: id}
# (each slot used the best copy of its template). Migrating to 7 puts that set on the team's
# lead (the best copy of each template), then gives each aid, in order, the best copy still
# free of each of those templates; the rest stays in the stock, nothing is lost or added.
# The old slots stay in gear.equipped_v6.
# KES-C-47: a new profile fields team.json start.team (the lead alone) with team_slots from
# team.json slot_unlock; settle() opens the next slot on the first clear of its stage and
# never closes one. Schema 5 (C-33) had no team_slots: migrating to 6 opens the slots of
# the stages the save has already won and fits the team into them (aids that no longer
# fit leave the team; heroes, gear, talents and tickets stay).
# K07b: wallet.<ticket> (progression.json recruit_tickets.ticket, "blue") holds the
# recruitment tickets settle() books; ledger entries carry them as "tickets".
# Schema 4 (KES-C-34 talent tree) kept gear.owned [id], one copy per template; migrating
# to 5 (C-33) makes each one white copy in gear.stock.
# Schema 3 (K06b) had nine flat talents of three ranks each, bought with coins: talents
# {id: rank}. Migrating to 4 darkens them all and gives every rank back as
# migrate_points_per_rank talent points (talent_refund); the old table stays in talents_v3.
# Schema 2 (K06a) had no level, scrap, equipped slots, talents or ops; XP was a running
# total, now it is the unspent balance (level 1, nothing spent yet).
# Schema 1 is the docs/07 target example (flat team.level / team.xp, heroes as owned map,
# stars_by_stage, flags "first:<stage>"), stored as plain JSON. migrate() lifts it step by
# step; fields schema 2 does not use are carried over untouched, nothing is topped up.
const TeamRules = preload("res://src/meta/team_rules.gd")
const Progression = preload("res://src/meta/progression.gd")
const Tavern = preload("res://src/meta/tavern.gd")
const Bestiary = preload("res://src/meta/bestiary.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const SCHEMA := 10
# KES-C-77: points each node of the schema 7 (KES-C-34) tree cost, for the migration notice.
const V7_COSTS := {"strike": 1, "cast": 1, "sunder": 1, "haste": 2, "focus": 2, "overkill": 3,
    "vigor": 1, "rescue": 1, "bulwark": 1, "tough": 2, "hardy": 2, "thorns": 3,
    "march": 1, "scout": 1, "purse": 1, "forge": 2, "swift": 2, "skirmish": 3}
const MAX_TALENT_RANK := 3   # progression.json talent_tree node ranks (verify.py)
# The K06b talents a schema 1 or 2 body may carry into schema 3, and their rank cap then.
const V3_TALENTS := ["strike", "cast", "sunder", "vigor", "march", "rescue", "purse", "forge", "scout"]
const V3_MAX_RANK := 3
const STAR_KEYS := ["clear", "hp", "time"]
const MAX_QUALITIES := 5      # gear.stock rows: white .. gold (progression.json qualities, verify.py)

static func empty_stars() -> Dictionary:
    return {"clear": false, "hp": false, "time": false}

static func fresh(data: Dictionary, cfg: Dictionary, profile_id: String) -> Dictionary:
    var start: Dictionary = data.team.start
    var n := TeamRules.open_count(data, func(_s): return false)
    return normalize({
        "schema": SCHEMA, "rev": 0, "content": str(cfg.content), "profile_id": profile_id,
        "team": TeamRules.fit(start.get("team", data.follow.team), n), "team_slots": n,
        "level": 1, "xp": 0, "wallet": {"coins": 0, "scrap": 0},
        "heroes": {"owned": start.get("owned", {}).duplicate(true), "loans": start.get("loans", {}).duplicate(true)},
        "gear": {"stock": {}, "worn": {}}, "talents": {}, "talent_refund": 0, "talent_free_reset": 0,
        "stages": {}, "settled": [], "ledger": [], "ops": [], "intros": [], "bestiary": {},
    })

# ---- migration ----

# Returns {ok, body, from, code}: code "" on success, "newer" for a schema this build does
# not know (the file must stay untouched), "bad" when there is no usable schema number.
static func migrate(body: Dictionary, data: Dictionary, profile_id: String) -> Dictionary:
    var v = body.get("schema")
    if not (v is float or v is int) or int(v) < 1 or float(v) != floorf(float(v)):
        return {"ok": false, "code": "bad", "from": -1, "body": {}}
    var from := int(v)
    if from > SCHEMA:
        return {"ok": false, "code": "newer", "from": from, "body": {}}
    var b: Dictionary = body.duplicate(true)
    var at := from
    while at < SCHEMA:
        match at:
            1:
                b = _v1_to_v2(b, data, profile_id)
            2:
                b = _v2_to_v3(b, data)
            3:
                b = _v3_to_v4(b, data)
            4:
                b = _v4_to_v5(b, data)
            5:
                b = _v5_to_v6(b, data)
            6:
                b = _v6_to_v7(b, data)
            7:
                b = _v7_to_v8(b, data)
            8:
                b = _v8_to_v9(b)
            9:
                b = _v9_to_v10(b, data)
        at += 1
    b.schema = SCHEMA
    return {"ok": true, "code": "", "from": from, "body": b}

const V1_REPLACED := ["schema", "team", "heroes", "stars_by_stage", "flags", "ledger"]

static func _v1_to_v2(b: Dictionary, data: Dictionary, profile_id: String) -> Dictionary:
    var out := {}
    for k in b:
        if not V1_REPLACED.has(k):
            out[k] = b[k]          # wallet, gear, talents, pity, active_run... carried as is
    var t = b.get("team", {})
    t = t if t is Dictionary else {}
    out.team = TeamRules.from_slots(TeamRules.slots(t))
    out.xp = t.get("xp", 0)
    if t.has("level"):
        out.level = t.level        # kept in range by _v2_to_v3
    if not out.has("profile_id"):
        out.profile_id = profile_id
    if not out.has("rev"):
        out.rev = 0
    var owned = b.get("heroes", {})
    owned = owned.duplicate(true) if owned is Dictionary else {}
    # Loans are teaching / trial flags, not balances: the start loans apply to heroes the
    # old save does not own, as on a fresh profile.
    var loans := {}
    var start_loans: Dictionary = data.team.start.get("loans", {})
    for id in start_loans:
        if not owned.has(id):
            loans[id] = start_loans[id]
    out.heroes = {"owned": owned, "loans": loans}
    var gear = out.get("gear", {})
    gear = gear if gear is Dictionary else {}
    if not gear.has("owned"):
        gear.owned = []
    out.gear = gear
    var stages := {}
    var sbs = b.get("stars_by_stage", {})
    if sbs is Dictionary:
        for id in sbs:
            stages[id] = {"stars": _v1_stars(sbs[id]), "first": false}
    var flags = b.get("flags", {})
    var rest := {}
    if flags is Dictionary:
        for k in flags:
            if str(k).begins_with("first:") and bool(flags[k]):
                var id := str(k).substr(6)
                if not stages.has(id):
                    stages[id] = {"stars": empty_stars(), "first": false}
                stages[id].first = true
            else:
                rest[k] = flags[k]
    if not rest.is_empty():
        out.flags = rest
    out.stages = stages
    out.settled = []
    out.ledger = []
    var old_ledger = b.get("ledger", [])
    if old_ledger is Array and not old_ledger.is_empty():
        out.ledger_v1 = old_ledger
    return out

# Schema 2 -> 3: level 1 (or a level schema 1 carried, kept in range), the XP total stays
# as the unspent balance, no scrap, nothing equipped, no talents, no spending receipts.
# A talents field carried over from schema 1 is kept only if every entry is a known
# talent with a valid rank; otherwise it moves to talents_v1 untouched. Nothing is topped up.
static func _v2_to_v3(b: Dictionary, data: Dictionary) -> Dictionary:
    var out: Dictionary = b.duplicate(true)
    var lv = b.get("level", 1)
    var max_level := int(data.progression.max_level)
    out.level = clampi(int(lv), 1, max_level) if (lv is int or lv is float) else 1
    var w = out.get("wallet", {})
    w = w if w is Dictionary else {}
    if not w.has("scrap"):
        w.scrap = 0
    out.wallet = w
    var g = out.get("gear", {})
    g = g if g is Dictionary else {}
    if not (g.get("owned") is Array):
        g.owned = []
    g.equipped = Progression.empty_slots(data)
    out.gear = g
    var t = b.get("talents", null)
    var keep := t is Dictionary
    if keep:
        for id in t:
            var r = t[id]
            if not V3_TALENTS.has(id) or not _count(r) or int(r) > V3_MAX_RANK:
                keep = false
    if t != null and not keep:
        out.talents_v1 = t
    out.talents = t if keep else {}
    out.ops = []
    return out

# Schema 3 -> 4 (talent tree): every old rank of a known K06b talent comes back as
# migrate_points_per_rank points in talent_refund and no node is lit; the coins once paid
# stay spent. The old table is kept in talents_v3; entries that are not a K06b talent
# with a whole rank in range give nothing. Receipts, wallet and the rest stay as they were.
static func _v3_to_v4(b: Dictionary, data: Dictionary) -> Dictionary:
    var out: Dictionary = b.duplicate(true)
    var t = b.get("talents", {})
    var refund := 0
    if t is Dictionary:
        for id in t:
            var r = t[id]
            if V3_TALENTS.has(id) and _count(r) and int(r) <= V3_MAX_RANK:
                refund += int(r) * int(data.progression.talent_tree.migrate_points_per_rank)
        if not t.is_empty():
            out.talents_v3 = t
    elif t != null:
        out.talents_v3 = t
    out.talents = {}
    out.talent_refund = refund
    return out

# Schema 4 -> 5 (C-33): every template in gear.owned becomes one white copy in gear.stock
# (unknown IDs too, so a content rollback loses nothing); a slot stays equipped when its
# template is in stock. Scrap, coins, XP, talents, receipts are untouched; nothing is topped up.
static func _v4_to_v5(b: Dictionary, data: Dictionary) -> Dictionary:
    var out: Dictionary = b.duplicate(true)
    var g = out.get("gear", {})
    g = g if g is Dictionary else {}
    var stock := {}
    var owned = g.get("owned", [])
    if owned is Array:
        for id in owned:
            if id is String and not stock.has(id):
                var row: Array = []
                row.resize(Progression.quality_count(data))
                row.fill(0)
                row[0] = 1
                stock[id] = row
    var eq = g.get("equipped", {})
    eq = eq if eq is Dictionary else Progression.empty_slots(data)
    for slot in eq:
        if not (eq[slot] is String) or not stock.has(eq[slot]):
            eq[slot] = ""
    g.erase("owned")
    g.stock = stock
    g.equipped = eq
    out.gear = g
    return out

# Schema 5 -> 6 (KES-C-47): team_slots from the stages already won (first clear booked or
# the clear star held), and the team fitted into them. Nothing else changes.
static func _v5_to_v6(b: Dictionary, data: Dictionary) -> Dictionary:
    var out: Dictionary = b.duplicate(true)
    var st = out.get("stages", {})
    st = st if st is Dictionary else {}
    var won := func(id): return st.get(id) is Dictionary and (bool(st[id].get("first", false)) \
        or (st[id].get("stars") is Dictionary and bool(st[id].stars.get("clear", false))))
    out.team_slots = TeamRules.open_count(data, won)
    var t = out.get("team", {})
    out.team = TeamRules.fit(t if t is Dictionary else {}, int(out.team_slots))
    return out

# Schema 6 -> 7 (KES-C-60): the team's set of three goes to the lead, spare copies of the same
# templates to the aids (see the header). Unknown templates, slots that do not match their
# template and templates not in stock are left off; the stock is untouched.
static func _v6_to_v7(b: Dictionary, data: Dictionary) -> Dictionary:
    var out: Dictionary = b.duplicate(true)
    var g = out.get("gear", {})
    g = g if g is Dictionary else {}
    if not (g.get("stock") is Dictionary):
        g.stock = {}
    var eq = g.get("equipped", {})
    g.erase("equipped")
    if eq != null and not (eq is Dictionary and eq.values().all(func(x): return x == "")):
        g.equipped_v6 = eq
    g.worn = {}
    out.gear = g
    if not (eq is Dictionary):
        return out
    var table := Progression.gear_table(data)
    var heroes := Progression.team_ids(out)
    for hero in heroes:
        if not Progression.hero_known(hero, data):
            continue
        var slots := {}
        for slot in data.progression.slots:
            var id = eq.get(slot, "")
            if not (id is String) or not table.has(id) or table[id].slot != slot:
                continue
            for q in range(Progression.max_quality(data), -1, -1):
                if Progression.free_count(out, id, q) > 0:
                    slots[slot] = {"id": id, "q": q}
                    break
            if slots.has(slot):
                g.worn[hero] = slots
    return out

# Schema 7 -> 8 (KES-C-77): the old tree goes dark (see the header). Nothing else changes.
static func _v7_to_v8(b: Dictionary, data: Dictionary) -> Dictionary:
    var out: Dictionary = b.duplicate(true)
    var t = b.get("talents", {})
    var held := 0
    if t is Dictionary:
        for id in t:
            if V7_COSTS.has(id) and _count(t[id]) and int(t[id]) == 1:
                held += int(V7_COSTS[id])
        if not t.is_empty():
            out.talents_v7 = t
    elif t != null:
        out.talents_v7 = t
    out.talents = {}
    out.talent_free_reset = int(data.progression.talent_tree.get("free_resets", 0))
    out.talent_notice = held
    return out

# Schema 8 -> 9 (KES-C-80): no intros queued; the features of the won stages are open as they
# were (Unlocks reads them from the stages). Nothing else changes.
static func _v8_to_v9(b: Dictionary) -> Dictionary:
    var out: Dictionary = b.duplicate(true)
    out.intros = []
    return out

# Schema 9 -> 10 (KES-C-71): the bestiary from the stages already won (see the header). A
# bestiary table the body somehow carries already is kept and topped up, never shrunk.
static func _v9_to_v10(b: Dictionary, data: Dictionary) -> Dictionary:
    var out: Dictionary = b.duplicate(true)
    var st = out.get("stages", {})
    st = st if st is Dictionary else {}
    var won := func(id): return st.get(id) is Dictionary and (bool(st[id].get("first", false)) \
        or (st[id].get("stars") is Dictionary and bool(st[id].stars.get("clear", false))))
    var have = out.get("bestiary", {})
    var book: Dictionary = {}
    if have is Dictionary:
        for u in have:
            book[str(u)] = 1
    elif have != null:
        out.bestiary_v9 = have
    if data.has("battle"):
        book.merge(Bestiary.from_stages(data, won), true)
    out.bestiary = book
    return out

# Schema 1 stored a stage's best either as {clear, hp, time} or as a star count. A count
# only proves the clear (1+) or all three (3); two stars cannot say which, so only the
# clear is kept rather than guessing an item.
static func _v1_stars(v) -> Dictionary:
    var s := empty_stars()
    if v is Dictionary:
        for k in STAR_KEYS:
            s[k] = bool(v.get(k, false))
    elif v is float or v is int:
        var n := int(v)
        s.clear = n >= 1
        if n >= 3:
            s.hp = true
            s.time = true
    return s

# ---- checks ----

static func _count(v) -> bool:
    return (v is float or v is int) and float(v) >= 0 and float(v) == floorf(float(v)) and float(v) < 1e15

# JSON gives floats; whole numbers become ints again (the schema has no fractional
# fields), so a reloaded body compares equal to the one that was written. In place.
static func normalize(b: Dictionary) -> Dictionary:
    for k in b:
        b[k] = _ints(b[k])
    return b

static func _ints(v):
    if v is float and v == floorf(v) and absf(v) < 1e15:
        return int(v)
    if v is Dictionary:
        for k in v:
            v[k] = _ints(v[k])
    elif v is Array:
        for i in range(v.size()):
            v[i] = _ints(v[i])
    return v

# Shape and range check of a current schema body. Returns "" or the first bad field. The team is
# judged separately (team_ok), since content updates may retire a hero without the save
# being damaged.
static func check(b: Dictionary) -> String:
    if int(b.get("schema", -1)) != SCHEMA:
        return "schema"
    if not _count(b.get("rev")):
        return "rev"
    if not (b.get("profile_id") is String) or str(b.profile_id) == "":
        return "profile_id"
    if not _count(b.get("xp")):
        return "xp"
    if not _count(b.get("level")) or int(b.level) < 1:
        return "level"
    var w = b.get("wallet")
    if not (w is Dictionary) or not w.has("coins") or not w.has("scrap"):
        return "wallet"
    for k in w:
        if not _count(w[k]):
            return "wallet." + str(k)
    var h = b.get("heroes")
    if not (h is Dictionary) or not (h.get("owned") is Dictionary) or not (h.get("loans") is Dictionary):
        return "heroes"
    var g = b.get("gear")
    if not (g is Dictionary) or not (g.get("stock") is Dictionary):
        return "gear"
    for id in g.stock:
        var row = g.stock[id]
        if not (row is Array) or row.is_empty() or row.size() > MAX_QUALITIES:
            return "gear.stock." + str(id)
        for c in row:
            if not _count(c):
                return "gear.stock." + str(id)
    var worn = g.get("worn")
    if not (worn is Dictionary):
        return "gear.worn"
    for who in worn:
        if not (worn[who] is Dictionary):
            return "gear.worn." + str(who)
        for s in worn[who]:
            var x = worn[who][s]
            if not (x is Dictionary) or not (x.get("id") is String) or not _count(x.get("q")) or int(x.q) >= MAX_QUALITIES \
                    or Progression.worn_count(b, x.id, int(x.q)) > Progression.count(b, x.id, int(x.q)):
                return "gear.worn.%s.%s" % [who, s]
    var tl = b.get("talents")
    if not (tl is Dictionary):
        return "talents"
    for id in tl:
        if not _count(tl[id]) or int(tl[id]) > MAX_TALENT_RANK:
            return "talents." + str(id)
    if not _count(b.get("talent_refund")):
        return "talent_refund"
    if not _count(b.get("talent_free_reset")):
        return "talent_free_reset"
    if b.has("talent_notice") and not _count(b.talent_notice):
        return "talent_notice"
    var it = b.get("intros")
    if not (it is Array) or not it.all(func(x): return x is String):
        return "intros"
    if not (b.get("ops") is Array):
        return "ops"
    for e in b.ops:
        if not (e is Dictionary) or not (e.get("req") is String):
            return "ops"
    var st = b.get("stages")
    if not (st is Dictionary):
        return "stages"
    for id in st:
        var e = st[id]
        if not (e is Dictionary) or not (e.get("stars") is Dictionary) or not (e.get("first") is bool):
            return "stages." + str(id)
        for k in STAR_KEYS:
            if not (e.stars.get(k) is bool):
                return "stages.%s.stars.%s" % [id, k]
    if not (b.get("settled") is Array):
        return "settled"
    if not (b.get("ledger") is Array):
        return "ledger"
    for e in b.ledger:
        if not (e is Dictionary) or not (e.get("run") is String) or not _count(e.get("coins")) or not _count(e.get("xp")):
            return "ledger"
    if not (b.get("team") is Dictionary):
        return "team"
    if not _count(b.get("team_slots")) or int(b.team_slots) < 1 or int(b.team_slots) > TeamRules.MAX_SLOTS:
        return "team_slots"
    var bs = b.get("bestiary")
    if not (bs is Dictionary):
        return "bestiary"
    for u in bs:
        if not _count(bs[u]) or int(bs[u]) != 1:
            return "bestiary." + str(u)
    if b.has("tavern"):
        return Tavern.check(b)
    return ""

# roster: a RosterState built from the body's heroes.
static func team_ok(b: Dictionary, roster, data: Dictionary) -> bool:
    return TeamRules.validate(b.team, roster, data).ok

# ---- reads ----

static func stars(b: Dictionary, stage_id: String) -> Dictionary:
    var e: Dictionary = b.stages.get(stage_id, {})
    return e.get("stars", empty_stars()).duplicate()

static func first_done(b: Dictionary, stage_id: String) -> bool:
    return bool(b.stages.get(stage_id, {}).get("first", false))

static func receipt(b: Dictionary, run_id: String) -> Dictionary:
    for e in b.ledger:
        if e.run == run_id:
            return e.duplicate(true)
    return {}

# ---- transactions (each returns a new body, the input is not touched) ----

# Books one finished run once per run_id. run is BattleSim.result() (stage, outcome, gold,
# xp, stars, drops). reward is the stage's first clear gear ID; it is granted on the first victory
# of the stage only (key profile_id/stage_id/first), whatever the run itself previewed.
# K06b: the run's drops (gear IDs) are booked after the badge (Progression.book_drops; C-33:
# each drop is one more white copy, repeats included). data is needed for that; without it
# (K06a callers) drops are not booked.
# K07b: recruitment tickets (data.progression.recruit_tickets, also only with data):
# victory per won run, first_clear on a stage's first victory, star for each stage star
# item held for the first time. A stage's first victory always marks it first (the badge
# still needs a reward), so the first clear tickets come once per stage.
# KES-C-47 (also only with data): a stage's first victory that opens a team slot raises
# team_slots; the receipt's "slots" is the new count then (0 otherwise). The opened slot,
# if empty, takes the first hero of team.json selectable the profile can field and has not
# fielded (owned before loaned; receipt "slot_hero", "" when there is none), so the next
# stage is not fought short-handed; the player changes it on the prepare screen.
# KES-C-80 (also only with data): before 关卡星章 opens only the clear star is booked and no star
# tickets (receipt "rated" false); the receipt's "unlocks" lists the features this settlement
# opened (data/unlocks.json order) and their intros join the body's queue.
# Returns {body, receipt, duplicate}. A run_id already booked returns the stored receipt
# and the body unchanged.
static func settle(b: Dictionary, run_id: String, run: Dictionary, reward: String, cfg: Dictionary,
        data: Dictionary = {}) -> Dictionary:
    var old := receipt(b, run_id)
    if not old.is_empty():
        return {"body": b, "receipt": old, "duplicate": true}
    if b.settled.has(run_id):
        return {"body": b, "receipt": {"run": run_id, "stage": str(run.stage), "outcome": str(run.outcome),
            "coins": 0, "xp": 0, "first": "", "first_key": "", "drops": [], "scrap": 0, "tickets": 0, "slots": 0, "expired": true}, "duplicate": true}
    var n: Dictionary = b.duplicate(true)
    var stage := str(run.stage)
    var win: bool = run.outcome == "victory"
    var st: Dictionary = n.stages.get(stage, {"stars": empty_stars(), "first": false})
    var first := ""
    var first_key := ""
    var first_win: bool = win and not st.first
    if first_win:
        st.first = true
        if reward != "":
            first = reward
            first_key = "%s/%s/first" % [n.profile_id, stage]
            if not Progression.owns(n, reward):
                Progression._add(n, reward, 0, 1, data)
    var got: Dictionary = run.get("stars", {})
    var rated := data.is_empty() or Unlocks.is_open(b, "stars", data)
    if not rated:
        got = {"clear": bool(got.get("clear", false))}
    var new_stars := 0
    for k in STAR_KEYS:
        if bool(got.get(k, false)) and not bool(st.stars[k]):
            new_stars += 1
        st.stars[k] = bool(st.stars[k]) or bool(got.get(k, false))
    n.stages[stage] = st
    var coins := int(run.gold)
    var xp := int(run.xp) if win else 0
    n.wallet.coins = int(n.wallet.coins) + coins
    n.xp = int(n.xp) + xp
    var loot := {"drops": [], "scrap": 0}
    var tickets := 0
    var slots := 0
    var slot_hero := ""
    if not data.is_empty():
        var open := slot_count(n, data)
        if open > int(n.get("team_slots", 1)):
            n.team_slots = open
            slots = open
            slot_hero = _fill_slot(n, open - 1, data)
        loot = Progression.book_drops(n, run.get("drops", []), data)
        tickets = earned_tickets(data, win, first_win, new_stars if rated else 0)
        if tickets > 0:
            var kind := str(data.progression.recruit_tickets.ticket)
            n.wallet[kind] = int(n.wallet.get(kind, 0)) + tickets
    var unlocked: Array = []
    if not data.is_empty():
        unlocked = Unlocks.opened(b, n, data)
        var queue: Array = n.get("intros", []).duplicate()
        for id in Unlocks.with_intro(unlocked, data):
            if not queue.has(id):
                queue.append(id)
        n.intros = queue
    var e := {"run": run_id, "stage": stage, "outcome": str(run.outcome), "coins": coins, "xp": xp,
        "first": first, "first_key": first_key, "drops": loot.drops, "scrap": int(loot.scrap), "tickets": tickets,
        "slots": slots, "slot_hero": slot_hero, "rated": rated, "unlocks": unlocked}
    # KES-C-71: enemies this run met join the bestiary ("met_new": the ones met for the first time).
    e["met_new"] = Bestiary.record(n, run.get("met", []))
    n.ledger.append(e)
    n.settled.append(run_id)
    _trim(n.ledger, int(cfg.ledger_keep))
    _trim(n.settled, int(cfg.settled_keep))
    return {"body": n, "receipt": e.duplicate(true), "duplicate": false}

# KES-C-47: puts a fieldable hero not yet in the team into empty slot i of n.team (in place);
# returns its ID or "" (slot taken, or nobody left to field).
static func _fill_slot(n: Dictionary, i: int, data: Dictionary) -> String:
    var ids := TeamRules.slots(n.team)
    if i < 1 or i >= ids.size() or ids[i] != null:
        return ""
    for pool in [n.heroes.owned, n.heroes.loans]:
        for id in data.team.selectable:
            if pool.has(id) and not ids.has(id) and TeamRules.is_known(str(id), data):
                ids[i] = str(id)
                n.team = TeamRules.from_slots(ids)
                return str(id)
    return ""

# KES-C-47: open team slots for the body's first clears (never below what it holds).
static func slot_count(b: Dictionary, data: Dictionary) -> int:
    var n := TeamRules.open_count(data, func(id): return first_done(b, id))
    return maxi(n, int(b.get("team_slots", 1)))

# Recruitment tickets one settlement books (progression.json recruit_tickets).
static func earned_tickets(data: Dictionary, win: bool, first_win: bool, new_stars: int) -> int:
    var c: Dictionary = data.progression.get("recruit_tickets", {})
    if c.is_empty():
        return 0
    return (int(c.victory) if win else 0) + (int(c.first_clear) if first_win else 0) + new_stars * int(c.star)

static func with_team(b: Dictionary, team: Dictionary) -> Dictionary:
    var n: Dictionary = b.duplicate(true)
    n.team = TeamRules.from_slots(TeamRules.slots(team))
    return n

static func _trim(a: Array, keep: int):
    while a.size() > maxi(1, keep):
        a.pop_front()
