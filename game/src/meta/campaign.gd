extends RefCounted
# K05b campaign record for this run of the game only (persistence is K06a): the best of
# each stage star kept item by item across retries, and stage unlocks. A stage is
# unlocked when it is the first in the order or the stage before it has been won.
# KES-C-74: battle.json "chapters" group the stages ({id, name, stages: [stage IDs]}); the
# order runs through the chapters one after another, so a chapter's first stage opens when
# the last stage of the chapter before it is won. A chapter without stages is a placeholder
# (shown, never entered). Without "chapters" all stages form one chapter.
# Pure logic, no Node access.
const KEYS := ["clear", "hp", "time"]

var order: Array = []
var best := {}            # stage id -> {clear, hp, time}
# KES-C-142: stages outside order with their own gate {stage id: the stage whose clear unlocks it}
# (the nightmare stages, Nightmare.gates).
var gates := {}

func _init(stages: Array = []):
    order = stages.duplicate()

# The chapters of battle.json, each {id, name, stages}; one chapter of all stages when the
# file has none. A listed ID with no stage in the file is left out (test content that swaps
# the stages).
static func chapters(battle: Dictionary) -> Array:
    var out: Array = []
    var known: Array = battle.stages.map(func(x): return str(x.id))
    for c in battle.get("chapters", []):
        var ids: Array = c.get("stages", []).map(func(x): return str(x)).filter(func(x): return known.has(x))
        out.append({"id": str(c.id), "name": str(c.get("name", "")), "stages": ids})
    if out.is_empty():
        # KES-C-142: the nightmare twins (battle.json nightmare) are never in a chapter.
        out.append({"id": "", "name": "", "stages": battle.stages.filter(func(x): return not x.has("nightmare_of")).map(func(x): return str(x.id))})
    return out

# Every stage in play order, chapter after chapter.
static func stage_order(battle: Dictionary) -> Array:
    var out: Array = []
    for c in chapters(battle):
        out.append_array(c.stages)
    return out

# [chapter index, stage index inside it] of a stage, [-1, -1] when no chapter lists it.
static func locate(battle: Dictionary, stage_id: String) -> Array:
    var all := chapters(battle)
    for i in range(all.size()):
        var k: int = all[i].stages.find(stage_id)
        if k >= 0:
            return [i, k]
    return [-1, -1]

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
    if gates.has(stage_id):
        return cleared(str(gates[stage_id]))
    var i := order.find(stage_id)
    if i < 0:
        return false
    return i == 0 or cleared(order[i - 1])

# KES-C-74: a chapter can be entered once it has stages and its first stage is unlocked.
func chapter_open(chapter: Dictionary) -> bool:
    return not chapter.stages.is_empty() and unlocked(str(chapter.stages[0]))
