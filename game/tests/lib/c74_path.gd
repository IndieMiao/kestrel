extends RefCounted
# KES-C-74 reference player (参考玩家) for the out-of-battle growth pace. Starts from a fresh
# save and walks chapter 1 in order with the real battle sim and the real bookkeeping:
#   - each stage is played (tests/lib/c39_play.gd "active" finger, 0.15 s reaction, first
#     level-up card) until its first victory, then REPLAYS more runs on it (a player going
#     back for stars and coins) before moving on;
#   - every run is booked with Profile.settle (coins, XP, drops, first clear, slots);
#   - after each run spare white / green copies are merged up (a spare copy of the same piece
#     is dismantled when the fee is short), every fielded hero takes its best gear (auto_equip),
#     and every owned hero's free talent points go along tests/lib/hero_path.gd PATH.
# KES-C-101: the team level is gone; settle books the run's XP on each fielded hero (its own
# level). The level here is the highest hero level (Heroes.top_level): the one a player has on
# entering each stage and on its first clear is the stage's expected level (每关预期等级). Nothing here is a real hand: it is a fixed yardstick to
# compare two economies with.
const Content = preload("res://src/battle/battle_content.gd")
const Profile = preload("res://src/meta/profile.gd")
const Progression = preload("res://src/meta/progression.gd")
const TeamRules = preload("res://src/meta/team_rules.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const HeroPath = preload("res://tests/lib/hero_path.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const REPLAYS := 2
const MAX_TRIES := 8
const SEEN := 9                  # ticks of reaction (0.15 s)
const CAP_SEC := 150.0           # a scripted run not done by then is quit (no time limit in game)

# data: game data (Content.load_all(), possibly with overrides). stages: the order to walk.
# tail: more runs on the last stage after the walk (a player farming before the next chapter).
# Returns {rows: [{stage, enter_level, clear_level, after_level, tries, runs, won}], body,
# runs, wins, coins (earned in all), drops (gear copies dropped), tail_level}.
static func walk(data: Dictionary, stages: Array, tail := 0) -> Dictionary:
    var cfg: Dictionary = Content.read("save")
    var st := {"b": Profile.fresh(data, cfg, "c74"), "n": 0, "wins": 0, "coins": 0, "drops": 0}
    var rows: Array = []
    for stage in stages:
        var row := {"stage": stage, "enter_level": Heroes.top_level(st.b, data), "clear_level": 0, "tries": 0, "runs": 0}
        var won := false
        var extra := 0
        while (not won and row.tries < MAX_TRIES) or (won and extra < REPLAYS):
            var win := _run(st, data, cfg, stage)
            row.runs += 1
            if won:
                extra += 1
            else:
                row.tries += 1
            if win and not won:
                won = true
                row.clear_level = Heroes.top_level(st.b, data)
        row["won"] = won
        row["after_level"] = Heroes.top_level(st.b, data)
        rows.append(row)
    for k in range(tail):
        _run(st, data, cfg, str(stages[stages.size() - 1]))
    return {"rows": rows, "body": st.b, "runs": st.n, "wins": st.wins, "coins": st.coins, "drops": st.drops,
        "tail_level": Heroes.top_level(st.b, data)}

# One run on stage with the body's loadout, booked, then everything spent. True on a victory.
static func _run(st: Dictionary, data: Dictionary, cfg: Dictionary, stage: String) -> bool:
    st.n += 1
    var opts: Dictionary = Progression.loadout(st.b, data)
    opts["team"] = st.b.team
    opts["first_clear"] = not Profile.first_done(st.b, stage)
    var r: Dictionary = Play.play(stage, {"style": "active", "seed": st.n, "seen": SEEN, "opts": opts,
        "cap_sec": CAP_SEC, "content": data})
    if r.outcome == "":
        r.outcome = "defeat"     # quit by the player: kill and milestone coins only
    var info: Dictionary = Content.find_stage(data.battle, stage)
    st.b = Profile.settle(st.b, "c74-%d" % st.n, r, str(info.get("reward", "")), cfg, data).body
    st.coins += int(r.gold)
    st.drops += r.get("drops", []).size()
    var win: bool = r.outcome == "victory"
    if win:
        st.wins += 1
    st.b = spend(st.b, data, st.n)
    return win

# Spare copies merged, best gear on every fielded hero, free points along HeroPath.PATH.
static func spend(b: Dictionary, data: Dictionary, n: int) -> Dictionary:
    for id in Progression.normal_pool(data):
        for q in range(Progression.max_quality(data)):
            var j := 0
            while j < 40:
                j += 1
                var m: Dictionary = Progression.merge(b, "mg-%d-%s-%d-%d" % [n, id, q, j], str(id), q, data)
                if m.ok:
                    b = m.body
                    continue
                if m.code == "scrap" and Progression.free_count(b, str(id), q) > int(data.progression.merge_count):
                    var d: Dictionary = Progression.dismantle(b, "dm-%d-%s-%d-%d" % [n, id, q, j], str(id), q, data)
                    if d.ok:
                        b = d.body
                        continue
                break
    for id in TeamRules.slots(b.team):
        if id == null:
            continue
        var e: Dictionary = Progression.auto_equip(b, str(id), data)
        if e.ok:
            b = e.body
    for id in b.heroes.owned:
        var k := 0
        for node in HeroPath.PATH.get(Heroes.class_id(data, str(id)), []):
            if Heroes.points_free(Heroes.entry(b, str(id), data), data, str(id)) <= 0:
                break
            var t: Dictionary = Heroes.invest(b, "tal-%d-%s-%d" % [n, id, k], str(id), str(node), data)
            k += 1
            if t.ok:
                b = t.body
    return b
