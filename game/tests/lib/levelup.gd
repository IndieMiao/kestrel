extends RefCounted
# KES-C-32 test helper: takes the open level-up offer, on a sim or on a flow (by pressing
# the card on screen). prefs lists upgrade IDs in order of preference; the first offered
# one is taken, otherwise the first card.
const BattleFlow = preload("res://src/ui/battle_flow.gd")

# Named builds for scripted runs (STATUS.md build comparison).
const BUILDS := {
    "first": [],
    "offense": ["edge", "haste", "crit", "ricochet", "pierce", "blast", "wide"],
    "defense": ["vigor", "regen", "pulse", "thorns", "leech", "swift"],
    "summon": ["orbit", "spirit", "meteor", "nova", "chain", "burn"],
    "control": ["frost", "wide", "chain", "nova", "swift", "thorns"],
}

static func choose(offer: Array, prefs: Array) -> int:
    for id in prefs:
        var i := offer.find(id)
        if i >= 0:
            return i
    return 0

# Sim: picks while an offer is open. Returns the picked IDs.
static func sim(s, prefs: Array = []) -> Array:
    var out: Array = []
    while s.levelup_pending():
        var id: String = s.up.offer[choose(s.up.offer, prefs)]
        s.pick(id)
        out.append(id)
    return out

# Flow: presses the chosen card while the level-up panel is open. Returns the press results.
static func flow(f, prefs: Array = []) -> Array:
    var out: Array = []
    while f.overlay == "levelup":
        var i := choose(f.sim.up.offer, prefs)
        var what: String = f.press(BattleFlow.rect(f.ui.layout.levelup_cards[i]).get_center(), 1)
        out.append(what)
        if not what.begins_with("pick:"):
            break
    return out
