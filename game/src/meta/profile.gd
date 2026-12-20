extends RefCounted
# K06a local profile body (docs/07 持久化): the persisted team, coins, XP, first clears and
# best stage stars, plus the settlement ledger. Pure logic on plain Dictionaries, no file
# access (SaveStore does the writing). Every change returns a modified deep copy, so a
# failed save leaves the caller's state as it was.
#
# Schema 2 (current):
#   {schema, rev, content, profile_id,
#    team: {lead, aids:[a, b]}, xp, wallet: {coins, ...},
#    heroes: {owned: {id: {stars}}, loans: {id: kind}}, gear: {owned: [id]},
#    stages: {stage_id: {stars: {clear, hp, time}, first: bool}},
#    settled: [run_id], ledger: [{run, stage, outcome, coins, xp, first, first_key}]}
# Schema 1 is the docs/07 target example (flat team.level / team.xp, heroes as owned map,
# stars_by_stage, flags "first:<stage>"), stored as plain JSON. migrate() lifts it step by
# step; fields schema 2 does not use are carried over untouched, nothing is topped up.
const TeamRules = preload("res://src/meta/team_rules.gd")
const SCHEMA := 2
const STAR_KEYS := ["clear", "hp", "time"]

static func empty_stars() -> Dictionary:
    return {"clear": false, "hp": false, "time": false}

static func fresh(data: Dictionary, cfg: Dictionary, profile_id: String) -> Dictionary:
    var start: Dictionary = data.team.start
    return normalize({
        "schema": SCHEMA, "rev": 0, "content": str(cfg.content), "profile_id": profile_id,
        "team": TeamRules.from_slots(TeamRules.slots(data.follow.team)),
        "xp": 0, "wallet": {"coins": 0},
        "heroes": {"owned": start.get("owned", {}).duplicate(true), "loans": start.get("loans", {}).duplicate(true)},
        "gear": {"owned": []}, "stages": {}, "settled": [], "ledger": [],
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
        out.level = t.level        # K06b decides what to do with it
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

# Shape and range check of a schema 2 body. Returns "" or the first bad field. The team is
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
    var w = b.get("wallet")
    if not (w is Dictionary) or not w.has("coins"):
        return "wallet"
    for k in w:
        if not _count(w[k]):
            return "wallet." + str(k)
    var h = b.get("heroes")
    if not (h is Dictionary) or not (h.get("owned") is Dictionary) or not (h.get("loans") is Dictionary):
        return "heroes"
    var g = b.get("gear")
    if not (g is Dictionary) or not (g.get("owned") is Array):
        return "gear"
    for x in g.owned:
        if not (x is String):
            return "gear.owned"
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
# xp, stars). reward is the stage's first clear gear ID; it is granted on the first victory
# of the stage only (key profile_id/stage_id/first), whatever the run itself previewed.
# Returns {body, receipt, duplicate}. A run_id already booked returns the stored receipt
# and the body unchanged.
static func settle(b: Dictionary, run_id: String, run: Dictionary, reward: String, cfg: Dictionary) -> Dictionary:
    var old := receipt(b, run_id)
    if not old.is_empty():
        return {"body": b, "receipt": old, "duplicate": true}
    if b.settled.has(run_id):
        return {"body": b, "receipt": {"run": run_id, "stage": str(run.stage), "outcome": str(run.outcome),
            "coins": 0, "xp": 0, "first": "", "first_key": "", "expired": true}, "duplicate": true}
    var n: Dictionary = b.duplicate(true)
    var stage := str(run.stage)
    var win: bool = run.outcome == "victory"
    var st: Dictionary = n.stages.get(stage, {"stars": empty_stars(), "first": false})
    var first := ""
    var first_key := ""
    if win and not st.first and reward != "":
        first = reward
        first_key = "%s/%s/first" % [n.profile_id, stage]
        st.first = true
        if not n.gear.owned.has(reward):
            n.gear.owned.append(reward)
    var got: Dictionary = run.get("stars", {})
    for k in STAR_KEYS:
        st.stars[k] = bool(st.stars[k]) or bool(got.get(k, false))
    n.stages[stage] = st
    var coins := int(run.gold)
    var xp := int(run.xp) if win else 0
    n.wallet.coins = int(n.wallet.coins) + coins
    n.xp = int(n.xp) + xp
    var e := {"run": run_id, "stage": stage, "outcome": str(run.outcome), "coins": coins, "xp": xp,
        "first": first, "first_key": first_key}
    n.ledger.append(e)
    n.settled.append(run_id)
    _trim(n.ledger, int(cfg.ledger_keep))
    _trim(n.settled, int(cfg.settled_keep))
    return {"body": n, "receipt": e.duplicate(true), "duplicate": false}

static func with_team(b: Dictionary, team: Dictionary) -> Dictionary:
    var n: Dictionary = b.duplicate(true)
    n.team = TeamRules.from_slots(TeamRules.slots(team))
    return n

static func _trim(a: Array, keep: int):
    while a.size() > maxi(1, keep):
        a.pop_front()
