extends RefCounted
# KES-C-68 before / after level-up runs, moved out of tests/c68_levelup.gd by KES-C-83 so the
# runs are shared by three engine tests that each stay well inside the 90 s limit:
#   tests/c68_levelup.gd  rules, 1-1 to 1-4 (casual, active), 1-5 casual
#   tests/c68_boss.gd     1-5 active
#   tests/c68_grown.gd    1-5 active with the grown reference profile
# Same scripted players, seeds, numbers, C68_ROW lines and judgements as before the split.
# compare() returns [[ok, what], ...] for the caller's check().
const Content = preload("res://src/battle/battle_content.gd")
const Progression = preload("res://src/meta/progression.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const SEEDS := [1, 2, 3, 4, 5, 6]
# The numbers before KES-C-68 (KES-C-32): 2, 3, 4 ... XP per level, capped at 12, no wait.
const OLD_XP := {"base": 2, "step": 1, "cap": 12}

# data with the old XP numbers (OLD_XP, no first_sec / first_bank).
static func old_content(data: Dictionary) -> Dictionary:
    var old_data: Dictionary = data.duplicate(true)
    var ox: Dictionary = old_data.upgrades.xp
    for k in OLD_XP:
        ox[k] = OLD_XP[k]
    ox.erase("first_sec")
    ox.erase("first_bank")
    return old_data

# KES-C-101: the team level and the KES-C-77 talents are gone; every fielded hero at level 8
# with tests/lib/hero_path.gd points (Play builds them from opts.level), the gear on Bruno.
static func grown_body() -> Dictionary:
    return {"level": 8, "wallet": {"coins": 0, "scrap": 0},
        "gear": {"stock": {"edge": [0, 0, 1, 0, 0], "plate": [0, 0, 1, 0, 0], "coil": [1, 0, 0, 0, 0]},
            "worn": {"bruno": {"weapon": {"id": "edge", "q": 2}, "armor": {"id": "plate", "q": 2}, "badge": {"id": "coil", "q": 0}}}},
        "heroes": {"owned": {}}}

static func avg(rows: Array, key: String) -> float:
    var t := 0.0
    for r in rows:
        t += float(r[key])
    return t / maxf(1.0, rows.size())

static func wins(rows: Array) -> int:
    return rows.filter(func(r): return r.outcome == "victory").size()

static func runs(data: Dictionary, stage: String, style: String, content: Dictionary, grown: bool) -> Array:
    var out: Array = []
    for sd in SEEDS:
        # KES-C-66: no time limit in the game; a run plays to its end (cap_sec 0, up to the
        # helper's MAX_TICKS). in_window below still counts wins inside C-66's judging window.
        var o := {"style": style, "seed": sd, "content": content, "cap_sec": 0}
        if grown:
            var lo: Dictionary = Progression.loadout(grown_body(), data)
            lo.erase("heroes")
            lo["level"] = int(grown_body().level)
            lo["team"] = Play.stage_team(stage)
            o["opts"] = lo
        out.append(Play.play(stage, o))
    return out

static func summary(rows: Array) -> Dictionary:
    var ups: Array = rows.filter(func(r): return r.first_up_tick >= 0)
    var won: Array = rows.filter(func(r): return r.outcome == "victory")
    var stage: String = str(rows[0].stage)
    var window := float(Play.JUDGE_SEC.get(stage, 0))
    return {"wins": wins(rows), "n": rows.size(), "window": window,
        "in_window": won.filter(func(r): return window <= 0 or float(r.time) <= window).size(), "levels": avg(rows.map(func(r): return {"x": int(r.level) - 1}), "x"),
        "max_levels": rows.map(func(r): return int(r.level) - 1).max(),
        "first": avg(ups.map(func(r): return {"x": float(r.first_up_tick) / 60.0}), "x"),
        "first_min": ups.map(func(r): return float(r.first_up_tick) / 60.0).min() if not ups.is_empty() else -1.0,
        "first_kills": avg(ups.map(func(r): return {"x": r.first_up_kills}), "x"),
        "time": avg(won, "time"), "hp": 100.0 * avg(won.map(func(r): return {"x": float(r.hp) / float(r.max_hp)}), "x")}

static func line(tag: String, stage: String, style: String, m: Dictionary) -> String:
    return "C68_ROW %s %s %s wins=%d/%d in_%.0fs=%d levelups=%.1f max=%d first_up=%.1fs (min %.1fs) kills_at_first=%.1f win_time=%.1fs win_hp=%.0f%%" % [
        stage, style, tag, m.wins, m.n, m.window, m.in_window, m.levels, m.max_levels, m.first, m.first_min, m.first_kills, m.time, m.hp]

# One stage and hand (style casual / active, grown: the grown reference profile) with the old
# numbers and the current ones: prints both C68_ROW lines, returns the judgements.
static func compare(data: Dictionary, old_data: Dictionary, stage: String, hand: String, grown: bool) -> Array:
    var gate_s := float(data.upgrades.xp.first_sec)
    var style: String = hand + ("+grown" if grown else "")
    var b := summary(runs(data, stage, hand, old_data, grown))
    var a := summary(runs(data, stage, hand, {}, grown))
    print(line("before", stage, style, b))
    print(line("after", stage, style, a))
    var out := []
    # KES-C-101: no more level-ups than before (1-3 走位 with Bruno and Penny: 5.8 -> 5.8, the 20 s
    # wait banks one level and the rest of the run makes it up); fewer on the other rows (C68_ROW).
    out.append([a.levels <= b.levels, "%s %s: no more level-ups (%.1f -> %.1f)" % [stage, style, b.levels, a.levels]])
    out.append([a.first_min < 0 or a.first_min >= gate_s - 0.01, "%s %s: first level-up not before %.0f s (%.1f)" % [stage, style, gate_s, a.first_min]])
    # Still clears: the active hand (走位) clears every stage every time, as before. The
    # plain hand (普通走位, never dodges) still clears 1-1 every time (KES-C-45) and wins no
    # less often inside C-66's judging window (the old limits). Without any window it
    # can win or lose a long war of attrition on 1-4 either way (printed, not judged). KES-C-89:
    # so are its wins inside 80 s there: a few in 24 runs before, none after, on the old map too
    # (seeds 1-24: 2 -> 0; seeds 1-6 drew 0 -> 0 there, 1 -> 0 on the taller battle map).
    if hand == "active":
        out.append([a.wins == a.n, "%s %s: every run clears (%d/%d, before %d/%d)" % [stage, style, a.wins, a.n, b.wins, b.n]])
    else:
        if stage == "pine_01":
            out.append([a.wins == a.n, "1-1 casual: every run clears (%d/%d)" % [a.wins, a.n]])
        # KES-C-101: on 1-2 Bruno fights alone and the plain hand never dodges; the slower XP may
        # cost it one run in six there (seeds 1-6: 6 -> 5, docs/plans/C-101.md).
        var spare := 1 if stage == "pine_02" else 0
        if stage != "pine_04":
            out.append([a.in_window >= b.in_window - spare, "%s %s: wins inside %.0f s no less often (%d, before %d)" % [stage, style, a.window, a.in_window, b.in_window]])
    return out
