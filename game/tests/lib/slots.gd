extends RefCounted
# KES-C-47 test helper: open every team slot on a BattleFlow's live profile, field a full team
# (follow.json's unless one is given) and start a fresh run of the same stage. For tests whose
# subject needs three heroes on the field while a new profile starts with the lead alone.
# KES-C-101: heroes the profile does not own are given to it first.
const TeamRules = preload("res://src/meta/team_rules.gd")
const Heroes = preload("res://src/meta/heroes.gd")

static func open_all(f, team: Dictionary = {}) -> void:
    f.profile.team_slots = TeamRules.MAX_SLOTS
    f.profile.team = TeamRules.from_slots(TeamRules.slots(team if not team.is_empty() else f.data.follow.team))
    # KES-C-101: no trial loans any more; the fielded heroes join the profile (level 1, starter).
    for id in TeamRules.slots(f.profile.team):
        if id != null and not f.profile.heroes.owned.has(id):
            f.profile.heroes.owned[id] = Heroes.fresh_entry(f.data, str(id))
    f._apply_profile()
    f.new_run(f.stage_id)
