extends RefCounted
# K04 hero roster state: owned heroes and loans kept apart (docs/03 "借用和持有").
#
# owned: hero ID -> {"stars": n}. loans: hero ID -> "tutorial" (1-1 teaching loan) or
# "trial" (event trial). A loaned hero can be fielded and shows "试用", but never counts as
# owned. Granting a hero adds it to owned and clears its loan flag; each grant_id is booked
# once. Changing the team goes through TeamRules.validate: a rejected change leaves every
# field as it was and returns the reason (ECO-02 formation part). No save yet (K06).
# KES-C-47: open_slots is how many slots (lead first) may be filled; the owner of the
# roster sets it from the profile (Profile team_slots) before setting the team.
const TeamRules = preload("res://src/meta/team_rules.gd")

var data: Dictionary
var owned := {}
var loans := {}
var team := {}
var grants := {}
var open_slots := TeamRules.MAX_SLOTS

func _init(content: Dictionary, start: Dictionary = {}, start_team: Dictionary = {}):
    data = content
    var s: Dictionary = start if not start.is_empty() else data.team.start
    owned = s.get("owned", {}).duplicate(true)
    loans = s.get("loans", {}).duplicate(true)
    # KES-C-101: without a team, the start team (team.json start; the trial loans are gone, so
    # follow.json's three-hero lineup is not something a new roster can field).
    var t: Dictionary = start_team if not start_team.is_empty() else s.get("team", data.team.start.get("team", data.follow.team))
    team = TeamRules.from_slots(TeamRules.slots(t))
    assert(TeamRules.validate(team, self, data).ok, "start team is not valid")

func slot_open(i: int) -> bool:
    return i >= 0 and i < open_slots

func is_owned(id: String) -> bool:
    return owned.has(id)

func can_field(id: String) -> bool:
    return owned.has(id) or loans.has(id)

# "owned", the loan kind ("tutorial" / "trial") or "" when the hero is unavailable.
func status(id: String) -> String:
    if owned.has(id):
        return "owned"
    return str(loans.get(id, ""))

func owned_ids() -> Array:
    var ids := owned.keys()
    ids.sort()
    return ids

func owned_count() -> int:
    return owned.size()

# Applies a new formation if it is valid; otherwise nothing changes.
func set_team(t: Dictionary) -> Dictionary:
    var normal := TeamRules.from_slots(TeamRules.slots(t))
    var r := TeamRules.validate(t, self, data)
    if r.ok:
        team = normal
    return r

# Books a hero grant once per grant_id: adds the hero (1 star) and clears its loan flag.
func grant_hero(id: String, grant_id: String) -> bool:
    if grants.has(grant_id) or not TeamRules.is_known(id, data):
        return false
    grants[grant_id] = id
    if not owned.has(id):
        owned[id] = {"stars": 1}
    loans.erase(id)
    return true
