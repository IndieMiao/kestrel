extends SceneTree
# engine-tests: skip report tool: ten-seed tables for docs/plans/C-133.md, minutes of runs
# KES-C-133 report runs (not in check.py): the chapter as shipped, 走位 and 原地 fingers (tests/lib/c133_rows.gd).
# Prints C133_ROW / C133_RUN lines for docs/plans/C-133.md. Environment: SEEDS=1,...,10, STAGES=pine_01,pine_02,
# FINGERS=active,still; PATCH={"pine_01": {dungeon block keys}, "elites": {elites.json stages keys}} merged
# over the data (to try values before writing them into game/data; "key=" replaces instead of merging).
#   SEEDS=1,2,3,4,5,6,7,8,9,10 godot --headless --path game --script res://tests/c133_report.gd
const Content = preload("res://src/battle/battle_content.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const Rows = preload("res://tests/lib/c133_rows.gd")

static func env_list(k: String, dflt: Array) -> Array:
    var v := OS.get_environment(k)
    return dflt if v == "" else Array(v.split(","))

# Nested dictionaries merge key by key; a key ending in "=" replaces the whole value ({"first=": {}}).
static func merge(a: Dictionary, b: Dictionary):
    for k in b:
        if str(k).ends_with("="):
            a[str(k).trim_suffix("=")] = b[k]
        elif a.get(k) is Dictionary and b[k] is Dictionary:
            merge(a[k], b[k])
        else:
            a[k] = b[k]

func _initialize():
    Unlocks.all_open = true
    var seeds: Array = env_list("SEEDS", ["1", "2", "3", "4", "5", "6", "7", "8", "9", "10"]).map(func(x): return int(x))
    var data := Content.load_all()
    if OS.get_environment("PATCH") != "":
        var p: Dictionary = JSON.parse_string(OS.get_environment("PATCH"))
        for k in p:
            if k == "elites":
                merge(data.elites.stages, p[k])
            else:
                for st in data.battle.stages:
                    if st.id == k:
                        merge(st.dungeon, p[k])
    Rows.runs(data, env_list("STAGES", Rows.PINE), seeds, env_list("FINGERS", Rows.FINGERS))
    quit(0)
