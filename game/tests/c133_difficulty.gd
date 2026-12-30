extends SceneTree
# KES-C-133 (A5) the chapter's early difficulty retune (design KES-C-119 v2 2.4 第 2 条), headless:
#   1. maps (seeds 1-10): 1-1 has two bombers in every pack room, 1-2's first room (nearest the start
#      by walk) a shaman and a guard (battle.json packs.first); packs.first only changes who stands in
#      the packs: the spots and the pack sizes are those of the same map without it;
#   2. scripted runs (tests/lib/c133_rows.gd, seeds 1 and 3; the ten-seed tables are in
#      docs/plans/C-133.md, tests/c133_report.gd): 1-1 the 走位 finger wins with at most 70 % of its
#      HP left on average and a bomber's red circle on the hero inside 15 s, the 原地 finger loses
#      both; 1-2 the 走位 finger wins both, a shaman and a guard in its first room, the 原地 finger
#      loses both;
#   3. the stage numbers climb: hit scale up from 0.6.0 on every stage, the elites per stage
#      1, 2, 3 (2 + the escort), 3, 4 (3 + the escort);
#   4. save: a real 0.6.0 save opens as it was and a 1-1 run on it books into the same profile.
# Scripted hands stand for no real player.
#   godot --headless --path game --script res://tests/c133_difficulty.gd
const DungeonSim = preload("res://src/battle/dungeon_sim.gd")
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Profile = preload("res://src/meta/profile.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const Rows = preload("res://tests/lib/c133_rows.gd")
const ROOT := "user://c133_difficulty"
const CFG := "user://c133_difficulty.cfg"
# 0.6.0's battle.json dungeon hit scales (KES-C-131's main e796e28).
const HIT_060 := {"pine_01": 1.1, "pine_02": 1.1, "pine_03": 1.2, "pine_04": 1.4, "pine_05": 1.4}
var failures := 0
var checks := 0
var data: Dictionary

func check(ok: bool, what: String):
    checks += 1
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Unlocks.all_open = true
    data = Content.load_all()
    maps()
    runs()
    numbers()
    save_060()
    DirAccess.remove_absolute(CFG)
    print("C133_DIFFICULTY failures=", failures, " checks=", checks)
    quit(1 if failures else 0)

func stage_map(id: String, seed: int, drop_first := false) -> Dictionary:
    var st: Dictionary = DungeonSim.stage_entry(data, data.dungeon, id)
    var cfg := DungeonSim.stage_cfg(data.dungeon, st.over)
    if drop_first:
        cfg = cfg.duplicate()
        cfg.packs = cfg.packs.duplicate()
        cfg.packs.erase("first")
    return DungeonGen.generate(cfg, seed, bool(st.boss))

# ---- 1. maps ----

func maps():
    for sd in range(1, 11):
        var m := stage_map("pine_01", sd)
        var rooms := {}
        for p in m.packs:
            rooms[int(p.room)] = int(rooms.get(int(p.room), 0)) + p.units.filter(func(u): return str(u[0]) == "bomber").size()
        check(not rooms.is_empty() and rooms.values().all(func(n): return n >= 2), "1-1 map %d: two bombers in every pack room (%s)" % [sd, rooms])
        same_spots("pine_01", sd, m)
        var m2 := stage_map("pine_02", sd)
        var first := Rows.first_room(m2)
        check(first.has("shaman") and first.has("guard"), "1-2 map %d: a shaman and a guard in the first room (%s)" % [sd, first])
        same_spots("pine_02", sd, m2)

func same_spots(id: String, sd: int, m: Dictionary):
    var old := stage_map(id, sd, true)
    var ok: bool = old.packs.size() == m.packs.size()
    var changed := 0
    for i in range(mini(old.packs.size(), m.packs.size())):
        ok = ok and old.packs[i].center == m.packs[i].center and old.packs[i].units.size() == m.packs[i].units.size()
        for k in range(mini(old.packs[i].units.size(), m.packs[i].units.size())):
            ok = ok and old.packs[i].units[k][1] == m.packs[i].units[k][1]
            if old.packs[i].units[k][0] != m.packs[i].units[k][0]:
                changed += 1
    check(ok, "%s map %d: the packs stand where they do without packs.first" % [id, sd])
    check(changed <= m.get("first_set", []).size() * 2, "%s map %d: only the first-room units changed (%d)" % [id, sd, changed])

# ---- 2. scripted runs ----

func runs():
    var seeds := [1, 3]
    var r: Dictionary = Rows.runs(data, ["pine_01", "pine_02"], seeds)
    var a1: Array = r.pine_01.active
    check(a1.all(func(x): return x.outcome == "victory"), "1-1: the 走位 finger wins (%s)" % [a1.map(func(x): return x.outcome)])
    check(Rows.mean(a1, "hp_pct") <= 0.7, "1-1: the 走位 finger ends with at most 70%% HP on average (%.0f%%)" % (Rows.mean(a1, "hp_pct") * 100.0))
    check(a1.all(func(x): return x.bomber_at >= 0.0 and x.bomber_at <= Rows.EARLY_SEC), "1-1: a bomber's red circle on the hero inside 15 s (%s)" % [a1.map(func(x): return x.bomber_at)])
    check(r.pine_01.still.all(func(x): return x.outcome != "victory"), "1-1: the 原地 finger loses (%s)" % [r.pine_01.still.map(func(x): return x.outcome)])
    var a2: Array = r.pine_02.active
    check(a2.all(func(x): return x.outcome == "victory"), "1-2: the 走位 finger wins (%s)" % [a2.map(func(x): return x.outcome)])
    check(a2.all(func(x): return x.first_room.has("shaman") and x.first_room.has("guard")), "1-2: a shaman and a guard in the first room")
    check(r.pine_02.still.all(func(x): return x.outcome != "victory"), "1-2: the 原地 finger loses (%s)" % [r.pine_02.still.map(func(x): return x.outcome)])
    for st in ["pine_01", "pine_02"]:
        var a: float = Rows.mean(r[st].active, "tell_dmg")
        var s: float = Rows.mean(r[st].still, "tell_dmg")
        check(s > a * 1.5, "%s: the 原地 finger takes far more from red warnings (%.0f vs %.0f)" % [st, s, a])

# ---- 3. numbers ----

func numbers():
    var hits := []
    for st in data.battle.stages:
        if not st.has("dungeon") or st.has("nightmare_of"):
            continue        # KES-C-142: the nightmare twins are tests/c142_nightmare.gd's
        var h := float(st.dungeon.scale.hit)
        hits.append(h)
        check(h > float(HIT_060[st.id]), "%s: red-warning hits up from 0.6.0 (%.1f > %.1f)" % [st.id, h, float(HIT_060[st.id])])
    var n: Array = Rows.PINE.map(func(id): return data.elites.stages[id].affixes.size())
    check(n == [1, 2, 3, 3, 4], "elites per stage 1, 2, 3, 3, 4 (%s)" % [n])

# ---- 4. a 0.6.0 save ----

func save_060():
    var dir := ROOT.path_join("save060")
    DirAccess.make_dir_recursive_absolute(dir)
    for fn in DirAccess.get_files_at(dir):
        DirAccess.remove_absolute(dir.path_join(fn))
    var raw := FileAccess.get_file_as_bytes("res://tests/fixtures/c122_profile_060.sav")
    check(raw.size() > 1000, "the 0.6.0 fixture is there")
    var w := FileAccess.open(dir.path_join("profile.sav"), FileAccess.WRITE)
    w.store_buffer(raw)
    w.close()
    var txt := raw.get_string_from_utf8()
    var want: Dictionary = Profile.normalize(JSON.parse_string(txt.substr(txt.find("\n") + 1)))
    var f = BattleFlow.new({}, {}, CFG, dir)
    check(f.save_notice == "", "0.6.0's save opens without a notice (%s)" % f.save_notice)
    for k in ["profile_id", "heroes", "wallet", "stages", "team", "team_slots", "gear", "kit"]:
        check(f.profile.get(k) == want.get(k), "%s as 0.6.0 left it" % k)
    f.next_seed = 1
    f.new_run("pine_01")
    f.advance(0.5)
    f.pause()
    f.quit()
    var f2 = BattleFlow.new({}, {}, CFG, dir)
    check(f2.save_notice == "", "the save opens again after a 1-1 run (%s)" % f2.save_notice)
    check(f2.profile.heroes == f.profile.heroes and f2.profile.stages.size() == want.stages.size(), "heroes and stages kept")
