extends SceneTree
# KES-C-68 slower in-run leveling, headless:
#   1. Rules (upgrades.json xp): no level-up offer before xp.first_sec of battle time; XP
#      earned before then banks up to one level (xp.first_bank levels), the rest is lost, so
#      the first offer opens right at first_sec when the player has been killing. Killing the
#      first enemy on 1-1 never levels up. After first_sec the curve base + step * (L - 1),
#      capped at cap, applies as before.
#   2. Before / after on 1-1 to 1-5: the same scripted players (casual 普通走位 and active
#      走位, seeds 1-6, the team a player has on reaching the stage, new profile; 1-5 also
#      with the grown reference profile) with the old numbers (OLD_XP, no first_sec) and the
#      current upgrades.json. Prints C68_ROW lines for the before / after table in
#      docs/plans/C-68.md; every stage levels up fewer times, the first offer opens at or
#      after first_sec, and the runs still clear the stages. KES-C-66 took the time limits
#      out, so runs play to their end; wins inside C-66's judging window (the old limits) are
#      printed too.
# Scripted fingers do not stand for a real hand.
#   godot --headless --path game --script res://tests/c68_levelup.gd
const BattleSim = preload("res://src/battle/battle_sim.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Progression = preload("res://src/meta/progression.gd")
const Upgrades = preload("res://src/battle/upgrades.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const STAGES := ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]
const SEEDS := [1, 2, 3, 4, 5, 6]
# The numbers before KES-C-68 (KES-C-32): 2, 3, 4 ... XP per level, capped at 12, no wait.
const OLD_XP := {"base": 2, "step": 1, "cap": 12}
var failures := 0
var data: Dictionary
var old_data: Dictionary

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    run.call_deferred()

func run():
    data = Content.load_all()
    old_data = data.duplicate(true)
    var ox: Dictionary = old_data.upgrades.xp
    for k in OLD_XP:
        ox[k] = OLD_XP[k]
    ox.erase("first_sec")
    ox.erase("first_bank")
    test_config()
    test_first_kill()
    test_gate()
    test_old_numbers()
    test_before_after()
    print("C68_LEVELUP failures=", failures)
    quit(1 if failures else 0)

func xp_cfg() -> Dictionary:
    return data.upgrades.xp

# ---- 1. rules ----

func test_config():
    var x := xp_cfg()
    check(float(x.get("first_sec", 0)) >= 15.0 and float(x.first_sec) <= 30.0, "first level-up waits about 20 s (%s)" % x.get("first_sec"))
    check(int(x.get("first_bank", 0)) == 1, "one level banks during the wait")
    var s = BattleSim.new(data, "pine_01", {"seed": 1})
    var o = BattleSim.new(old_data, "pine_01", {"seed": 1})
    for l in range(1, 30):
        check(Upgrades.need(s, l) >= Upgrades.need(o, l), "Lv %d needs at least the old XP" % l)
    check(Upgrades.first_ticks(s) == s.ticks(float(x.first_sec)), "wait in battle ticks")
    check(Upgrades.first_ticks(o) == 0, "old numbers: no wait")

func kill(s, unit := ""):
    for m in s.mobs:
        if m.hp > 0 and (unit == "" or m.unit == unit) and m.id != s.boss_id:
            m.hp = 0
            return m
    return null

func test_first_kill():
    var s = BattleSim.new(data, "pine_01", {"seed": 3})
    s.step()
    check(kill(s, "goblin") != null, "1-1 has a goblin")
    s.step()
    s.step()
    check(s.kills == 1 and s.up.xp == 1 and s.up.level == 1 and not s.levelup_pending(), "1-1: the first kill does not level up")
    # The old numbers levelled up on the second goblin; now a handful of kills in a row still wait.
    for i in range(6):
        kill(s)
        s.step()
    check(s.kills >= 5 and not s.levelup_pending() and s.up.level == 1, "kills in the first seconds do not level up (%d kills)" % s.kills)
    var o = BattleSim.new(old_data, "pine_01", {"seed": 3})
    o.step()
    kill(o, "goblin")
    o.step()
    kill(o, "goblin")
    o.step()
    o.step()
    check(o.levelup_pending(), "old numbers: two goblins levelled up")

func test_gate():
    var s = BattleSim.new(data, "pine_01", {"seed": 5})
    var gate: int = Upgrades.first_ticks(s)
    s.step()
    # Lots of XP early: it banks up to one level, nothing opens.
    s.up.xp = 0
    Upgrades.gain(s, "guard")
    for i in range(40):
        Upgrades.gain(s, "goblin")
    check(s.up.xp == Upgrades.need(s, 1) * int(xp_cfg().first_bank), "XP banks up to one level during the wait (%d)" % s.up.xp)
    s.step()
    check(not s.levelup_pending(), "no offer during the wait")
    s.up.on = true
    var opened := -1
    while s.tick_count < gate + 5 and s.outcome == "":
        s.step()
        if s.levelup_pending():
            opened = s.tick_count
            break
    check(opened == gate, "the banked level opens right at the end of the wait (tick %d, gate %d)" % [opened, gate])
    check(s.up.queue == 1 and s.up.level == 2, "exactly one level from the wait, nothing else queued (queue %d)" % s.up.queue)
    s.pick(s.up.offer[0])
    check(s.up.level == 2 and not s.levelup_pending(), "Lv 2 after the pick")
    # After the wait the curve works as before: enough XP opens the next offer on the next tick.
    s.up.xp = Upgrades.need(s) - 1
    Upgrades.gain(s, "goblin")
    s.step()
    check(s.levelup_pending() and s.up.level == 3, "after the wait XP levels up at once")
    # No kills at all during the wait: nothing opens at first_sec.
    var q = BattleSim.new(data, "pine_01", {"seed": 5})
    while q.tick_count < gate + 2:
        q.step()
    check(not q.levelup_pending() and q.up.level == 1, "no XP, no offer at the end of the wait")
    # Not a field stage, or upgrades off: unchanged.
    var w = BattleSim.new(data, "pine_01", {"seed": 5, "upgrades": false})
    check(not Upgrades.enabled(w), "upgrades off stays off")

func test_old_numbers():
    var o = BattleSim.new(old_data, "pine_01", {"seed": 1})
    check(Upgrades.need(o, 1) == 2 and Upgrades.need(o, 2) == 3 and Upgrades.need(o, 50) == 12, "old curve 2, 3 ... 12")

# ---- 2. before / after ----

func grown_body() -> Dictionary:
    return {"level": 8, "xp": 0, "wallet": {"coins": 0, "scrap": 0}, "talent_refund": 0,
        "gear": {"stock": {"edge": [0, 0, 1, 0, 0], "plate": [0, 0, 1, 0, 0], "coil": [1, 0, 0, 0, 0]},
            "worn": {"bruno": {"weapon": {"id": "edge", "q": 2}, "armor": {"id": "plate", "q": 2}, "badge": {"id": "coil", "q": 0}}}},
        "talents": {"strike": 1, "cast": 1, "sunder": 1, "haste": 1, "vigor": 1, "rescue": 1}}

func avg(rows: Array, key: String) -> float:
    var t := 0.0
    for r in rows:
        t += float(r[key])
    return t / maxf(1.0, rows.size())

func wins(rows: Array) -> int:
    return rows.filter(func(r): return r.outcome == "victory").size()

func runs(stage: String, style: String, content: Dictionary, grown: bool) -> Array:
    var out: Array = []
    for sd in SEEDS:
        # KES-C-66: no time limit in the game; a run plays to its end (cap_sec 0, up to the
        # helper's MAX_TICKS). in_window below still counts wins inside C-66's judging window.
        var o := {"style": style, "seed": sd, "content": content, "cap_sec": 0}
        if grown:
            var lo: Dictionary = Progression.loadout(grown_body(), data)
            lo["team"] = Play.stage_team(stage)
            o["opts"] = lo
        out.append(Play.play(stage, o))
    return out

func summary(rows: Array) -> Dictionary:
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

func line(tag: String, stage: String, style: String, m: Dictionary) -> String:
    return "C68_ROW %s %s %s wins=%d/%d in_%.0fs=%d levelups=%.1f max=%d first_up=%.1fs (min %.1fs) kills_at_first=%.1f win_time=%.1fs win_hp=%.0f%%" % [
        stage, style, tag, m.wins, m.n, m.window, m.in_window, m.levels, m.max_levels, m.first, m.first_min, m.first_kills, m.time, m.hp]

func test_before_after():
    var gate_s := float(xp_cfg().first_sec)
    for stage in STAGES:
        var styles := [["casual", false], ["active", false]]
        if stage == "pine_05":
            styles.append(["active", true])
        for st in styles:
            var style: String = st[0] + ("+grown" if st[1] else "")
            var b := summary(runs(stage, st[0], old_data, st[1]))
            var a := summary(runs(stage, st[0], {}, st[1]))
            print(line("before", stage, style, b))
            print(line("after", stage, style, a))
            check(a.levels < b.levels, "%s %s: fewer level-ups (%.1f -> %.1f)" % [stage, style, b.levels, a.levels])
            check(a.first_min < 0 or a.first_min >= gate_s - 0.01, "%s %s: first level-up not before %.0f s (%.1f)" % [stage, style, gate_s, a.first_min])
            # Still clears: the active hand (走位) clears every stage every time, as before. The
            # plain hand (普通走位, never dodges) still clears 1-1 every time (KES-C-45) and wins no
            # less often inside C-66's judging window (the old limits). Without any window it
            # can win or lose a long war of attrition on 1-4 either way (printed, not judged).
            if st[0] == "active":
                check(a.wins == a.n, "%s %s: every run clears (%d/%d, before %d/%d)" % [stage, style, a.wins, a.n, b.wins, b.n])
            else:
                if stage == "pine_01":
                    check(a.wins == a.n, "1-1 casual: every run clears (%d/%d)" % [a.wins, a.n])
                check(a.in_window >= b.in_window, "%s %s: wins inside %.0f s no less often (%d, before %d)" % [stage, style, a.window, a.in_window, b.in_window])
