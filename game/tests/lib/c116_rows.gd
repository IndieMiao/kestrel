extends RefCounted
# KES-C-116 scripted runs of the chapter's dungeon stages (tests/c116_runs.gd 1-1 and 1-2, c116_fort_runs 1-3,
# c116_late_runs 1-4, c116_throne_runs 1-5): the team and heroes a player has on first reaching each
# stage (tests/lib/c39_play.gd stage_team, tests/lib/hero_path.gd), the dungeon autopilot
# (tests/lib/dungeon_pilot.gd: the nearest pack, the arena last, the 1-3 boss finger in the arena,
# reaction 9 ticks), the first level-up card. Beside them the same stage on 0.5.0's field (the
# stage without its dungeon block) played by the 走位 finger (tests/lib/c39_play.gd, reaction 9
# ticks, no time cap; the first two seeds) for the coins it paid. Scripted hands stand for no real player.
# KES-C-129: the runs play the main line as shipped, without the 三选一 (upgrades.json main_line false;
# the kills level the heroes, nothing to pick). C116_XP lines: each win's XP (0.6.0's stage XP), the
# XP the kills gave and the levels they announced. A stage in A5_RETUNE is not cleared two runs in
# three by the pilot without the cards (docs/plans/C-129.md); until the difficulty is retuned (KES-C-119
# plan A, A5: KES-C-133) the check there is the same stage with main_line true (0.6.0's rules: the map, the
# pilot and the stage still as KES-C-116 left them), and the main-line wins are printed.
const DungeonSim = preload("res://src/battle/dungeon_sim.gd")
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const HeroPath = preload("res://tests/lib/hero_path.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const PINE := ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]
const CAP_SEC := 600
# KES-C-133 (A5) retuned 1-2: it is off the list again (the pilot clears it without the cards).
const A5_RETUNE := []
# KES-C-133: 1-4 is retuned for a player who also picks up the herbs and shrines on the way (big packs,
# hard red-warning hits); this pilot walks past them, so its clear rate there is printed, and checked
# with the looting pilot in tests/c132_runs.gd (two runs in three) and tests/c133_report.gd.
const LOOT_CHECKED := ["pine_04"]
const FIELD_SEEDS := [1, 2]

# One dungeon run: {outcome, time, mobs, kills, gold, downs, hp, max_hp, boss_moves}.
static func dungeon(data: Dictionary, stage: String, seed: int, elites := false) -> Dictionary:
    # KES-C-130: the 0.6.0 dungeon, without the elites (their runs: tests/lib/c130_rows.gd); the
    # chapter's difficulty with them is KES-C-133's (A5) to tune.
    var s := DungeonSim.new(data, stage, {"dungeon_seed": seed, "team": Play.stage_team(stage, data),
        "heroes": HeroPath.stage_heroes(stage, data), "seed": seed, "elites": elites})
    while s.outcome == "" and s.tick_count < 60 * CAP_SEC:
        LevelUp.sim(s, [])
        Pilot.steer(s, Pilot.boss_goal_of(s, 9))
        s.step()
        s.drain_events()
    var r: Dictionary = s.result()
    r["mobs"] = s.total_mobs
    r["boss_moves"] = s.boss_moves.duplicate()
    return r

# One 0.5.0 field run of the stage (the content without the dungeon blocks).
static func field(stage: String, seed: int) -> Dictionary:
    return Play.play(stage, {"style": "active", "seed": seed, "seen": 9, "cap_sec": 0, "content": Content.field_stages(Content.load_all())})

static func wins(rows: Array) -> Array:
    return rows.filter(func(r): return r.outcome == "victory")

static func mean(rows: Array, key: String) -> float:
    if rows.is_empty():
        return 0.0
    var t := 0.0
    for r in rows:
        t += float(r[key])
    return t / rows.size()

# Enemies on the map (the boss not counted) of each stage, mean over seeds: the map alone.
static func map_mobs(data: Dictionary, seeds: Array) -> Array:
    var out: Array = []
    for id in PINE:
        var n := 0
        for sd in seeds:
            var st: Dictionary = DungeonSim.stage_entry(data, data.dungeon, id)
            var m := DungeonGen.generate(DungeonSim.stage_cfg(data.dungeon, st.over), sd, bool(st.boss))
            for p in m.packs:
                n += p.units.size()
            if bool(st.boss):
                for k in DungeonSim.stage_cfg(data.dungeon, st.over).boss.escort.values():
                    n += int(k)
        out.append(float(n) / seeds.size())
    return out

# The runs of stages; returns [[ok, what], ...] for the caller's check(). Prints C116_RUN lines.
static func runs(data: Dictionary, stages: Array, seeds: Array) -> Array:
    var out: Array = []
    var mm := map_mobs(data, seeds)
    print("C116_MAP_MOBS seeds=%s %s" % [seeds, mm.map(func(x): return "%.1f" % x)])
    for i in range(mm.size() - 1):
        out.append([mm[i + 1] > mm[i], "more enemies on %s's maps than on %s's (%.1f vs %.1f)" % [PINE[i + 1], PINE[i], mm[i + 1], mm[i]]])
    for id in stages:
        var st: Dictionary = Content.find_stage(data.battle, id)
        var d: Array = []
        var f: Array = []
        for sd in seeds:
            d.append(dungeon(data, id, sd))
        # The 0.5.0 field on the first two seeds only (its pay barely moves: a fixed kill goal, the
        # boss stages a few kills either way), to keep the remote check's load down. KES-C-136:
        # FIELD_RUNS=n (environment) plays the 走位 finger on the first n seeds instead. KES-C-133: by default
        # seeds 1 and 2 (c116_throne_runs_b runs the dungeon on seeds 3 and 4; the field it compares with
        # stays the same one).
        var fs: Array = seeds.slice(0, int(OS.get_environment("FIELD_RUNS"))) if OS.get_environment("FIELD_RUNS") != "" else FIELD_SEEDS
        for sd in fs:
            f.append(field(id, sd))
        var dw := wins(d)
        var fw := wins(f)
        var cards: Array = []
        if A5_RETUNE.has(id):
            var on := data.duplicate()
            on.upgrades = data.upgrades.duplicate()
            on.upgrades.main_line = true
            for sd in seeds.slice(0, 4):
                cards.append(dungeon(on, id, sd))
            print("C116_RUN %s cards_on wins=%d/%d time=%.1fs (main line without the cards: %d/%d, A5 retunes it)" % [id, wins(cards).size(),
                cards.size(), mean(wins(cards), "time"), dw.size(), d.size()])
        var times: Array = dw.map(func(r): return r.time)
        print("C116_RUN %s dungeon wins=%d/%d mobs=%.1f (%d..%d) time=%.1fs (%s) coins=%.1f downs=%d star_time=%d" % [id, dw.size(), d.size(),
            mean(d, "mobs"), d.map(func(r): return r.mobs).min(), d.map(func(r): return r.mobs).max(), mean(dw, "time"),
            "..".join([str(roundi(times.min())), str(roundi(times.max()))]) if not times.is_empty() else "-",
            mean(dw, "gold"), d.reduce(func(a, r): return a + int(r.downs), 0), int(st.dungeon.star_time)])
        print("C116_XP %s wins_xp=%s kill_xp=%s hero_ups=%s" % [id, dw.map(func(r): return int(r.xp)), d.map(func(r): return int(r.get("kill_xp", 0))),
            d.map(func(r): return r.get("hero_ups", []).size())])
        print("C116_RUN %s field_0.5.0 wins=%d/%d kills=%.1f time=%.1fs coins=%.1f" % [id, fw.size(), f.size(), mean(fw, "kills"), mean(fw, "time"), mean(fw, "gold")])
        for k in range(d.size()):
            print("C116_ROW %s seed=%d %s t=%.0f mobs=%d kills=%d coins=%d downs=%d hp=%d/%d boss_moves=%s kit=%s%s" % [id, seeds[k],
                d[k].outcome, d[k].time, d[k].mobs, d[k].kills, d[k].gold, d[k].downs, d[k].hp, d[k].max_hp, var_to_str(d[k].boss_moves).replace("\n", ""),
                var_to_str(d[k].get("kit", {})).replace("\n", "").replace(" ", ""),
                " | field %s t=%.0f coins=%d" % [f[k].outcome, f[k].time, f[k].gold] if k < f.size() else ""])
        if LOOT_CHECKED.has(id):
            print("C116_RUN %s: clear rate %d/%d printed only (checked with the looting pilot, tests/c132_runs.gd)" % [id, dw.size(), d.size()])
        elif cards.is_empty():
            out.append([dw.size() * 3 >= d.size() * 2, "%s: the scripted pilot clears at least two runs in three (%d/%d)" % [id, dw.size(), d.size()]])
        else:
            out.append([wins(cards).size() * 3 >= cards.size() * 2, "%s with the cards on: the pilot clears at least two runs in three (%d/%d)" % [id,
                wins(cards).size(), cards.size()]])
        var xp_ok := dw.all(func(r): return int(r.xp) == Heroes.stage_xp(data, id, true, false))
        out.append([xp_ok and d.all(func(r): return r.get("picks", []).is_empty()), "%s: no card picked, every win books 0.6.0's stage XP" % id])
        if not dw.is_empty() and not fw.is_empty():
            var ratio := mean(dw, "gold") / mean(fw, "gold")
            out.append([absf(ratio - 1.0) <= 0.2, "%s: a win pays within 20%% of 0.5.0's (%.0f vs %.0f, %+.0f%%)" % [id, mean(dw, "gold"), mean(fw, "gold"), (ratio - 1.0) * 100.0]])
            out.append([float(st.dungeon.star_time) >= mean(dw, "time"), "%s: the pilot's mean win is inside the time star (%.0f s <= %d s)" % [id, mean(dw, "time"), int(st.dungeon.star_time)]])
        if st.dungeon.has("boss"):
            out.append([dw.all(func(r): return int(r.boss_moves.get("charge", 0)) + int(r.boss_moves.get("leap", 0)) + int(r.boss_moves.get("shift", 0)) > 0),
                "%s: every won run saw the arena moves" % id])
    return out
