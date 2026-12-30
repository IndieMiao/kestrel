extends SceneTree
# engine-tests: skip report tool: the nightmare difficulty table for docs/plans/C-142.md, minutes of runs
# KES-C-142 report runs (not in check.py), tests/lib/c142_rows.gd: a new profile through the normal chapter
# (the opening), the nightmare stages from there (SEEDS, STAGES), then FARM runs of 噩梦 1-1 / 1-2 booked
# (talents and 全队换装 after each) and the AFTER stages again. Prints C142_PATH / C142_OPEN / C142_FARM /
# C142_AFTER lines. Environment: SEEDS=1,...,10, STAGES=pine_01_nm,... (opening), AFTER=pine_03_nm,pine_05_nm,
# FARM=10, PROFILE=p-c142 (the profile_id: its chest and drop luck), PATCH={"pine_01": {nightmare block keys}, "elites": {elites.json stages keys}, "nightmare": {battle.json
# nightmare keys}, "chests": {gear.json chests keys}} merged over the data before the twins are made again.
#   SEEDS=1,2,3,4,5,6,7,8,9,10 godot --headless --path game --script res://tests/c142_report.gd
const Content = preload("res://src/battle/battle_content.gd")
const Nightmare = preload("res://src/battle/nightmare.gd")
const Rows = preload("res://tests/lib/c142_rows.gd")

static func env_list(k: String, dflt: Array) -> Array:
    var v := OS.get_environment(k)
    return dflt if v == "" else Array(v.split(","))

static func merge(a: Dictionary, b: Dictionary):
    for k in b:
        if str(k).ends_with("="):
            a[str(k).trim_suffix("=")] = b[k]
        elif a.get(k) is Dictionary and b[k] is Dictionary:
            merge(a[k], b[k])
        else:
            a[k] = b[k]

# The content with PATCH applied and the twins made again.
static func patched(p: Dictionary) -> Dictionary:
    var data := Content.load_all()
    if p.is_empty():
        return data
    data.battle = data.battle.duplicate(true)
    data.battle.stages = data.battle.stages.filter(func(s): return not s.has("nightmare_of"))
    for k in p:
        match k:
            "elites":
                merge(data.elites.stages, p[k])
            "nightmare":
                merge(data.battle.nightmare, p[k])
            "chests":
                merge(data.gear.chests, p[k])
            _:
                for st in data.battle.stages:
                    if st.id == k:
                        merge(st, p[k])
    Nightmare.expand(data)
    return data

func _initialize():
    var seeds: Array = env_list("SEEDS", ["1", "2", "3", "4", "5", "6", "7", "8", "9", "10"]).map(func(x): return int(x))
    var p: Dictionary = {}
    if OS.get_environment("PATCH") != "":
        p = JSON.parse_string(OS.get_environment("PATCH"))
    var data := patched(p)
    var pid := OS.get_environment("PROFILE") if OS.get_environment("PROFILE") != "" else "p-c142"
    var c := Rows.chapter(data, 1, true, pid)
    for st in env_list("STAGES", Rows.NM):
        Rows.trial(data, c.body, str(st), seeds, "C142_OPEN")
    var n := int(OS.get_environment("FARM")) if OS.get_environment("FARM") != "" else 10
    if n > 0:
        var f := Rows.farm(data, c.body, n)
        for st in env_list("AFTER", ["pine_03_nm", "pine_05_nm"]):
            Rows.trial(data, f.body, str(st), seeds, "C142_AFTER")
    quit(0)
