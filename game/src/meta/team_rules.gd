extends RefCounted
# K04 formation rules. Pure functions over plain data, no Node access.
#
# A team is {"lead": id or null, "aids": [left id or null, right id or null]}. At most
# three different hero IDs; the lead is required to fight, aids may stay empty (docs/03).
# Faction pairs (two or more of one faction) apply that faction's bonus once; three of one
# faction also earns the banner look. Rules and texts live in game/data/team.json.
# KES-C-47: only the first roster_state.open_slots slots may hold a hero (slot unlocks).

# Slot list (lead, left, right) of hero IDs or null, padded to three entries.
static func slots(team: Dictionary) -> Array:
    var out: Array = [_id(team.get("lead"))]
    var aids = team.get("aids", [])
    for i in range(2):
        out.append(_id(aids[i]) if aids is Array and i < aids.size() else null)
    return out

static func from_slots(ids: Array) -> Dictionary:
    return {"lead": ids[0], "aids": [ids[1], ids[2]]}

# ---- KES-C-47 slot unlocks ----
# team.json slot_unlock lists, per slot (lead, left aid, right aid), the stage whose first
# clear opens it ("" = open from the start). The open slots are always the first n: a body
# stores n (Profile team_slots) and a hero in a later slot is refused ("locked").
const MAX_SLOTS := 3

static func unlock_stages(data: Dictionary) -> Array:
    var u = data.team.get("slot_unlock", [])
    var out: Array = []
    for i in range(MAX_SLOTS):
        out.append(str(u[i]) if u is Array and i < u.size() and u[i] != null else "")
    return out

# Open slot count for a set of cleared stages (cleared: Callable(stage_id) -> bool).
static func open_count(data: Dictionary, cleared: Callable) -> int:
    var n := 0
    for s in unlock_stages(data):
        if s == "" or cleared.call(s):
            n += 1
    return clampi(n, 1, MAX_SLOTS)

# Stage that opens slot i ("" when it is open from the start).
static func unlock_stage(data: Dictionary, i: int) -> String:
    return unlock_stages(data)[i] if i >= 0 and i < MAX_SLOTS else ""

# The team fitted into n open slots: the lead stays, the aids move left in order and the
# ones that no longer fit leave the team (they stay owned).
static func fit(team: Dictionary, n: int) -> Dictionary:
    var ids := slots(team)
    var aids: Array = [ids[1], ids[2]].filter(func(x): return x != null)
    var out: Array = [ids[0], null, null]
    for i in range(mini(aids.size(), maxi(0, n - 1))):
        out[i + 1] = aids[i]
    return from_slots(out)

static func _id(v):
    return null if v == null or str(v) == "" else str(v)

# Checks a formation. roster_state answers can_field(id). complete = false accepts a
# missing lead (a draft while editing); true is the check before a battle.
# Returns {"ok": bool, "code": "" | lead_missing | too_many | locked | unknown | unavailable |
# duplicate, "hero": offending ID or ""}. Never changes anything. Without a roster_state
# (the battle sim) slot locks are not checked.
static func validate(team: Dictionary, roster_state, data: Dictionary, complete := true) -> Dictionary:
    var aids = team.get("aids", [])
    if not aids is Array or aids.size() > int(data.team.max_aids):
        return _bad("too_many")
    var seen := {}
    var ids := slots(team)
    for i in range(ids.size()):
        var id = ids[i]
        if id == null:
            continue
        if roster_state != null and i >= int(roster_state.open_slots):
            return _bad("locked", id)
        if not is_known(id, data):
            return _bad("unknown", id)
        if seen.has(id):
            return _bad("duplicate", id)
        seen[id] = true
        if roster_state != null and not roster_state.can_field(id):
            return _bad("unavailable", id)
    if complete and slots(team)[0] == null:
        return _bad("lead_missing")
    return {"ok": true, "code": "", "hero": ""}

static func _bad(code: String, hero := "") -> Dictionary:
    return {"ok": false, "code": code, "hero": hero}

# A hero can fight when it is in roster.json and has battle stats and skills.
static func is_known(id: String, data: Dictionary) -> bool:
    return data.follow.heroes.has(id) and data.skills.heroes.has(id) and faction_of(id, data) != ""

static func faction_of(id: String, data: Dictionary) -> String:
    for h in data.roster:
        if h.id == id:
            return str(h.faction)
    return ""

# {"counts": {faction: n}, "active": {faction: pair bonus}, "banner": faction or ""}.
static func factions(team: Dictionary, data: Dictionary) -> Dictionary:
    var counts := {}
    for id in slots(team):
        if id != null:
            var f := faction_of(id, data)
            counts[f] = int(counts.get(f, 0)) + 1
    var active := {}
    var banner := ""
    for f in data.team.factions:
        var n := int(counts.get(f, 0))
        if n >= int(data.team.pair_count):
            active[f] = data.team.factions[f].pair
        if n >= int(data.team.banner_count):
            banner = f
    return {"counts": counts, "active": active, "banner": banner}

# Skills this formation actually uses: the lead's lead skill and each aid's assist.
static func used_skills(team: Dictionary, data: Dictionary) -> Array:
    var out: Array = []
    var ids := slots(team)
    for i in range(ids.size()):
        if ids[i] == null:
            continue
        var sid = data.skills.heroes[ids[i]].get("lead" if i == 0 else "assist")
        if sid != null:
            out.append(data.skills.skills[sid])
    return out

# Whether an active faction bonus has a skill in the team that it improves; the prepare
# screen says "当前无受益技能" otherwise.
static func faction_benefits(team: Dictionary, data: Dictionary, faction: String) -> bool:
    var want := str(data.team.factions[faction].benefits)
    for sk in used_skills(team, data):
        if want in sk.get("tags", []):
            return true
    return false

# An assist whose trigger needs a lead skill type the current lead lacks never fires.
static func assist_triggers(team: Dictionary, data: Dictionary, aid_id: String) -> bool:
    var sid = data.skills.heroes[aid_id].get("assist")
    if sid == null:
        return false
    var need := str(data.skills.skills[sid].get("needs_lead_tag", ""))
    if need == "":
        return true
    var lead = slots(team)[0]
    if lead == null:
        return false
    var lid = data.skills.heroes[lead].get("lead")
    return lid != null and need in data.skills.skills[lid].get("tags", [])
