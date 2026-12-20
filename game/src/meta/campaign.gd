extends RefCounted
# K05b campaign record for this run of the game only (persistence is K06a): the best of
# each stage star kept item by item across retries, and stage unlocks. A stage is
# unlocked when it is the first in the order or the stage before it has been won.
# Pure logic, no Node access.
const KEYS := ["clear", "hp", "time"]

var order: Array = []
var best := {}            # stage id -> {clear, hp, time}

func _init(stage_order: Array = []):
    order = stage_order.duplicate()

static func empty() -> Dictionary:
    return {"clear": false, "hp": false, "time": false}

static func count(stars: Dictionary) -> int:
    var n := 0
    for k in KEYS:
        if stars.get(k, false):
            n += 1
    return n

# Merges one run's stars into the stage best (each item OR-ed) and returns the new best.
func record(stage_id: String, stars: Dictionary) -> Dictionary:
    var b: Dictionary = best.get(stage_id, empty()).duplicate()
    for k in KEYS:
        b[k] = bool(b[k]) or bool(stars.get(k, false))
    best[stage_id] = b
    return b.duplicate()

func stars_of(stage_id: String) -> Dictionary:
    return best.get(stage_id, empty()).duplicate()

func cleared(stage_id: String) -> bool:
    return bool(stars_of(stage_id).clear)

func unlocked(stage_id: String) -> bool:
    var i := order.find(stage_id)
    if i < 0:
        return false
    return i == 0 or cleared(order[i - 1])
