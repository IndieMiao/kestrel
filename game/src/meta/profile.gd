extends RefCounted
# K06a local profile body (docs/07 持久化): the persisted team, coins, first clears and best
# stage stars, the heroes and the settlement ledger. Pure logic on plain Dictionaries, no file
# access (SaveStore does the writing). Every change returns a modified deep copy, so a failed
# save leaves the caller's state as it was.
#
# Schema 11 (current, KES-C-101 0.4.0: three classes, each hero's own level and skill tree):
#   {schema, rev, content, profile_id,
#    team: {lead, aids:[a, b]}, team_slots (open slots, 1..3: first, left, right),
#    wallet: {coins, scrap, ...},
#    heroes: {owned: {id: {stars, shards?, level, xp, nodes {tree node: points}, slots [skill or
#             null] x 3}}, loans: {id: kind}} (src/meta/heroes.gd; a missing level, xp, nodes or
#             slots reads as a new hero's: level 1, the class starter skill learned and slotted),
#    gear: {stock: {id: [copies per quality, white..gold]} (every copy, worn or not),
#           worn: {hero: {slot: {id, q}}} (empty slots left out; at most count(id, q) copies
#           of one template and quality are worn in all)},
#    kit: {items, bag, stash, worn {hero: {slot: uid}}, next, pity, market} (KES-C-99 new gear,
#         src/meta/gear.gd; empty while gear.json enabled is off; added to a file that has none),
#    stages: {stage_id: {stars: {clear, hp, time}, first: bool}},
#    settled: [run_id],
#    ledger: [{run, stage, outcome, coins, xp, first, first_key, drops: [{gear, new, scrap}], scrap,
#              tickets, slots, slot_hero, gift, rated, unlocks, met_new, heroes_xp}],
#    ops: [{req, op, coins, scrap, xp, ...}] (spending receipts, Progression and Heroes),
#    tavern: {pity, universal, orders, placed} (optional, K07b: added by the first pull,
#            src/meta/tavern.gd; checked by Tavern.check when present),
#    intros: [feature id] (first-time intros still to show, oldest first),
#    bestiary: {unit: 1} (KES-C-71: enemies met, src/meta/bestiary.gd)}
# KES-C-99 (switch gear.json enabled, PM C-99#6): with the new gear on, opening a profile that
# still has old gear or scrap turns them into coins once (Gear.convert, migrate's "converted");
# off, nothing of the old gear changes.
# KES-C-101 (design KES-C-94 section 8, C-94#37): a body of any older schema is not converted.
# migrate() answers "old" and SaveStore renames the old files beside the save (kept on the
# device, never read again) and starts a new profile: Bruno at level 1 with 旋风斩, only 1-1
# open, the start coins and tickets. The team level, the shared XP, the KES-C-77 tree (talents,
# talent_refund, talent_free_reset, talent_notice) and the trial loans are gone.
# KES-C-80: which features are open is not stored; src/meta/unlocks.gd reads it from the won
# stages (data/unlocks.json). settle() queues the intros of the features a first clear opens;
# the flow removes one once it was shown. Before 关卡星章 opens (data/unlocks.json "stars") a run
# only books the clear star (the stage's clear record, which opens the next stage): no 用时 /
# 无人倒下 stars and no star tickets.
# KES-C-47: a new profile fields team.json start.team (the first hero alone) with team_slots from
# team.json slot_unlock; settle() opens the next slot on the first clear of its stage and never
# closes one. KES-C-101: team.json gifts gives a hero on a stage's first clear (佩妮 1-2, 尼克 1-4)
# before the opened slot is filled, so the new slot takes the new hero.
# K07b: wallet.<ticket> (progression.json recruit_tickets.ticket, "blue") holds the
# recruitment tickets settle() books; ledger entries carry them as "tickets".
const TeamRules = preload("res://src/meta/team_rules.gd")
const Progression = preload("res://src/meta/progression.gd")
const Tavern = preload("res://src/meta/tavern.gd")
const Bestiary = preload("res://src/meta/bestiary.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const Gear = preload("res://src/meta/gear.gd")      # KES-C-99
const GearScore = preload("res://src/meta/gear_score.gd")      # KES-C-139 结算时自动卖 keeps the better ones
const SCHEMA := 11
const STAR_KEYS := ["clear", "hp", "time"]
const MAX_QUALITIES := 5      # gear.stock rows: white .. gold (progression.json qualities, verify.py)
const MAX_LEVEL := 30         # progression.json hero_levels.max (verify.py)
const MAX_NODE := 5           # talent_trees.json node max (verify.py)

static func empty_stars() -> Dictionary:
    return {"clear": false, "hp": false, "time": false}

static func fresh(data: Dictionary, cfg: Dictionary, profile_id: String) -> Dictionary:
    var start: Dictionary = data.team.start
    var n := TeamRules.open_count(data, func(_s): return false)
    var owned := {}
    for id in start.get("owned", {}):
        # KES-C-101: a new hero's entry (level 1, the starter skill), the start stars kept.
        owned[str(id)] = Heroes.fresh_entry(data, str(id), int(start.owned[id].get("stars", 1)))
    return normalize({
        "schema": SCHEMA, "rev": 0, "content": str(cfg.content), "profile_id": profile_id,
        "team": TeamRules.fit(start.get("team", data.follow.team), n), "team_slots": n,
        "wallet": {"coins": 0, "scrap": 0},
        "heroes": {"owned": owned, "loans": start.get("loans", {}).duplicate(true)},
        "gear": {"stock": {}, "worn": {}}, "kit": Gear.fresh_gear(),
        "stages": {}, "settled": [], "ledger": [], "ops": [], "intros": [], "bestiary": {},
    })

# ---- migration ----

# Returns {ok, body, from, code, converted}: code "" for a current body, "old" for an older schema (KES-C-101:
# not converted, SaveStore keeps the file aside and starts anew), "newer" for a schema this build
# does not know (the file must stay untouched), "bad" when there is no usable schema number.
static func migrate(body: Dictionary, data: Dictionary, _profile_id: String) -> Dictionary:
    var v = body.get("schema")
    if not (v is float or v is int) or int(v) < 1 or float(v) != floorf(float(v)):
        return {"ok": false, "code": "bad", "from": -1, "body": {}}
    var from := int(v)
    if from > SCHEMA:
        return {"ok": false, "code": "newer", "from": from, "body": {}}
    if from < SCHEMA:
        return {"ok": false, "code": "old", "from": from, "body": {}}
    var n: Dictionary = body.duplicate(true)
    if not n.has("kit"):
        n["kit"] = Gear.fresh_gear()     # KES-C-99: a file written before the new gear
    var converted := false
    if Gear.needs_convert(n, data):
        n = Gear.convert(n, data)        # KES-C-99: switch on, old gear and scrap into coins (once)
        converted = true
    return {"ok": true, "code": "", "from": from, "body": n, "converted": converted}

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
    var w = b.get("wallet")
    if not (w is Dictionary) or not w.has("coins") or not w.has("scrap"):
        return "wallet"
    for k in w:
        if not _count(w[k]):
            return "wallet." + str(k)
    var h = b.get("heroes")
    if not (h is Dictionary) or not (h.get("owned") is Dictionary) or not (h.get("loans") is Dictionary):
        return "heroes"
    for id in h.owned:
        var bad_h := _hero_bad(h.owned[id])
        if bad_h != "":
            return "heroes.owned.%s%s" % [id, bad_h]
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
    if b.has("kit"):
        var bad_k := Gear.check(b)      # KES-C-99
        if bad_k != "":
            return bad_k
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

# One owned hero's fields ("" when fine): stars, and when present level 1..30, xp, nodes {id:
# 0..5} and slots (at most 3 skill IDs or null). Whether the tree rules hold is Heroes' business
# (a content update may move nodes; the battle only counts what the tree knows).
static func _hero_bad(e) -> String:
    if not (e is Dictionary):
        return ""
    if not _count(e.get("stars")):
        return ".stars"
    if e.has("level") and (not _count(e.level) or int(e.level) < 1 or int(e.level) > MAX_LEVEL):
        return ".level"
    if e.has("xp") and not _count(e.xp):
        return ".xp"
    if e.has("nodes"):
        if not (e.nodes is Dictionary):
            return ".nodes"
        for k in e.nodes:
            if not _count(e.nodes[k]) or int(e.nodes[k]) > MAX_NODE:
                return ".nodes." + str(k)
    if e.has("slots"):
        if not (e.slots is Array) or e.slots.size() > 3 or not e.slots.all(func(x): return x == null or x is String):
            return ".slots"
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
# KES-C-101 (also only with data): run.xp (BattleSim: the stage XP each fielded hero earns) is
# booked on each owned fielded hero (receipt "heroes_xp" {hero: {xp, catch_up, from, to}}); a
# stage's first victory with a team.json gift gives that hero (receipt "gift") before the slot
# it opens is filled. Coins are the only thing the ledger's xp no longer adds to (no team XP).
# KES-C-99 (also only with data, and only with gear.json enabled on): no badge and no drops from the
# run; a victory books the stage's chest (Gear.book_chest, plan A) into the kit in this same body,
# so the items are there whether or not the chest is ever opened, and a run_id booked again gives
# nothing again (receipt "chest", "drops" the chest's items); a victory also gives the market's
# free refresh back.
# KES-C-132 (also only with the new gear on): the run's own drops, run.haul.items (DungeonSim: picked
# up from the ground, a loss included) and run.elite_drops (KES-C-130), go into the kit after the chest
# through Gear.book_drops (bag, stash, then a white or blue over a full stash is sold for its price);
# receipt "finds" (the give() receipts with key and kind, only when there are any) and "pick_gold" (coins
# picked up, already part of run.gold). No new save fields: the items are kit items like the chest's
# and the receipt is a ledger entry.
# KES-C-139 (plan F-A, only with the new gear on): opts.auto_sell (the qualities of 设置 结算时自动卖,
# settings.cfg, not the save; Gear.auto_sell_q) sells this run's new items (the chest's and the finds,
# after they are booked) of those qualities for their price unless better for an owned hero
# (GearScore.better_any); their receipts read to "sold", auto true. What the bag held before is never
# touched (a full stash still sells only new whites and blues, give()).
# Returns {body, receipt, duplicate}. A run_id already booked returns the stored receipt
# and the body unchanged.
static func settle(b: Dictionary, run_id: String, run: Dictionary, reward: String, cfg: Dictionary,
        data: Dictionary = {}, opts: Dictionary = {}) -> Dictionary:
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
        # KES-C-100 (review V-332 #1): with the new gear on there is no first clear badge, so the
        # receipt names none (the result shows no 首通 cell for a badge that is not given).
        if reward != "" and not Gear.on(data):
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
    var xp := int(run.get("xp", 0))
    n.wallet.coins = int(n.wallet.coins) + coins
    var loot := {"drops": [], "scrap": 0}
    var tickets := 0
    var slots := 0
    var slot_hero := ""
    var gift := ""
    var heroes_xp := {}
    if not data.is_empty():
        # KES-C-101: every fielded hero the profile owns gets the run's XP (the catch-up doubles it
        # for one under the highest hero level) and levels up on its own.
        heroes_xp = Heroes.book_xp(n, TeamRules.slots(run.get("team", n.team)), xp, data)
        var g := str(data.team.get("gifts", {}).get(stage, ""))
        if first_win and g != "" and Heroes.grant(n, g, data):
            gift = g
        var open := slot_count(n, data)
        if open > int(n.get("team_slots", 1)):
            n.team_slots = open
            slots = open
            slot_hero = _fill_slot(n, open - 1, data)
        if Gear.on(data):
            if not n.has("kit"):
                n["kit"] = Gear.fresh_gear()
            var chest := Gear.book_chest(n, run_id, stage, win, first_win, TeamRules.slots(run.get("team", n.team)), data)
            loot = {"drops": chest.items, "scrap": 0, "chest": chest.kind}
            # KES-C-132: the run's own drops, on a loss too, after the chest, through Gear.book_drops (the
            # one way in for drops found in a run, PM C-132#7): the items picked up from the ground (the
            # sim's haul is already empty on a loss when dungeon.json props keep_on_defeat is off) and,
            # once KES-C-130 is in, the elites' (run.elite_drops).
            var found: Array = run.get("elite_drops", []).duplicate()
            var haul_items: Array = run.get("haul", {}).get("items", [])
            for i in range(haul_items.size()):
                found.append({"key": "find:%d" % i, "kind": "ground", "item": haul_items[i]})
            loot["finds"] = Gear.book_drops(n, run_id, stage, found, TeamRules.slots(run.get("team", n.team)), data)
            var auto: Array = opts.get("auto_sell", [])
            if not auto.is_empty():
                var fresh: Array = chest.items + loot.finds
                var uids: Array = fresh.filter(func(r): return str(r.get("to", "")) != "sold").map(func(r): return str(r.uid))
                Gear.auto_sell(n, fresh, auto, GearScore.better_any(n, data, uids), data)
            if win and bool(Gear.cfg(data).get("market", {}).get("free_per_win", false)):
                n.kit.market.free = true
        else:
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
        "slots": slots, "slot_hero": slot_hero, "gift": gift, "rated": rated, "unlocks": unlocked, "heroes_xp": heroes_xp}
    if loot.has("chest"):
        e["chest"] = str(loot.chest)     # KES-C-99 (new gear on): "", normal, boss or replay
    if not loot.get("finds", []).is_empty():
        e["finds"] = loot.finds          # KES-C-132 / KES-C-130: the run's own items (Gear.book_drops receipts)
    if int(run.get("haul", {}).get("gold", 0)) > 0:
        e["pick_gold"] = int(run.haul.gold)  # KES-C-132: coins picked up from the ground (already in coins)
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
