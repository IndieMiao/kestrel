extends SceneTree
# K05b scripted 1-3 (pine_03) runs: the boss stage with the ogre's rivet trial.
#   rivets  打断: dodge telegraphs, flank archers and shields like K05a; during a rivet
#           trial walk the rally point onto the rivets (nearest unbroken first).
#   ignore  不打断: the same finger, but rivet trials are ignored (they time out).
#   still   原地不动: no input at all.
# Moving styles run reaction delay 0 / 0.15 / 0.3 s x wave 2 pick rush / regroup x gear
# none / 双翼徽记; standing still runs the 4 pick x gear combinations. Prints one line per
# run and a summary per style for STATUS.md, and checks that breaking the rivets clearly
# beats ignoring them (boss dead sooner, less HP lost to the boss, no timeout hits).
#   godot --headless --path game --script res://tests/k05b_runs.gd
const WaveContent = preload("res://tests/lib/wave_content.gd")  # KES-C-30: old timed-wave stages
const BattleSim = preload("res://src/battle/battle_sim.gd")
const STAGE := "pine_03"
const MAX_TICKS := 6000
const DELAYS := [0, 9, 18]
const CHOICES := ["rush", "regroup"]
const GEARS := [[], ["twin"]]
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    var table := {}
    for style in ["still", "rivets", "ignore"]:
        var rows: Array = []
        for delay in (DELAYS if style != "still" else [0]):
            for choice in CHOICES:
                for gear in GEARS:
                    rows.append(play(style, delay, choice, gear))
        table[style] = rows
    for style in table:
        var rows: Array = table[style]
        var wins := rows.filter(func(r): return r.outcome == "victory")
        var t := 0.0
        var hp := 0
        var boss := 0.0
        var stars := 0
        for r in wins:
            t += r.time
            hp += r.hp
            boss += r.boss_time
        for r in rows:
            stars += r.star_count
        var n := maxi(1, wins.size())
        print("K05B_RATE %s clears=%d/%d avg_win_time=%.2fs avg_win_hp=%d avg_boss_time=%.2fs stars=%d/%d trials=%d broken=%d timeouts=%d stuns=%d" % [
            style, wins.size(), rows.size(), t / n, hp / n, boss / n, stars, rows.size() * 3,
            total(rows, "trials"), total(rows, "broken"), total(rows, "timeouts"), total(rows, "stuns")])
    var avg := func(style: String, key: String) -> float:
        var rows: Array = table[style].filter(func(r): return r.outcome == "victory" and r.boss_dead >= 0)
        var t := 0.0
        for r in rows:
            t += float(r[key])
        return t / maxi(1, rows.size())
    var clears := func(style: String) -> int:
        return table[style].filter(func(r): return r.outcome == "victory").size()
    check(clears.call("still") == 0, "standing still does not clear 1-3")
    check(clears.call("rivets") == table.rivets.size() and clears.call("ignore") >= table.ignore.size() * 0.75,
        "both moving styles clear 1-3")
    # Breaking the rivets has to matter: every trial broken and stunned, none timed out;
    # ignoring them times out and costs 45 each; the boss dies clearly sooner when broken.
    check(total(table.rivets, "trials") >= table.rivets.size() and total(table.rivets, "broken") == total(table.rivets, "trials"),
        "rivets: every trial broken")
    check(total(table.rivets, "timeouts") == 0 and total(table.rivets, "stuns") == total(table.rivets, "broken"), "rivets: stun each time, no timeout")
    check(total(table.ignore, "broken") == 0 and total(table.ignore, "timeouts") >= table.ignore.size() / 2, "ignore: trials time out")
    check(avg.call("rivets", "boss_time") + 2.0 <= avg.call("ignore", "boss_time"),
        "boss dies at least 2 s sooner when the rivets are broken (%.2f vs %.2f)" % [avg.call("rivets", "boss_time"), avg.call("ignore", "boss_time")])
    check(total(table.ignore, "boss_taken") >= total(table.rivets, "boss_taken") + 45 * total(table.ignore, "timeouts"),
        "ignoring costs at least 45 HP per timeout")
    check(avg.call("rivets", "hp") > avg.call("ignore", "hp"), "more HP left when the rivets are broken")
    # Same build and input -> same result.
    var again := play("rivets", 9, "regroup", [], false)
    var ref: Dictionary = table.rivets[DELAYS.find(9) * CHOICES.size() * GEARS.size() + CHOICES.find("regroup") * GEARS.size()]
    check(again.ticks == ref.ticks and again.hp == ref.hp and again.taken == ref.taken, "rivets run is deterministic")
    print("K05B_RUNS failures=", failures)
    quit(1 if failures else 0)

func total(rows: Array, key: String) -> int:
    var n := 0
    for r in rows:
        n += int(r[key])
    return n

func play(style: String, delay: int, choice: String, gear: Array, report := true) -> Dictionary:
    var s = BattleSim.new(WaveContent.load_all(), STAGE, {"gear": gear})
    var stats := {"trials": 0, "broken": 0, "timeouts": 0, "stuns": 0, "rivet_hits": 0, "boss_taken": 0,
        "taken": 0, "boss_spawn": -1, "boss_dead": -1, "hammers": 0, "aftershocks": 0}
    var boss_id := -1
    var queue: Array = []
    while s.outcome == "" and s.tick_count < MAX_TICKS:
        if s.choice_pending:
            s.choose(choice)
        if style != "still":
            if s.can_call_next_wave():
                s.call_next_wave()
            queue.append(policy(s, style == "rivets"))
            if queue.size() > delay:
                var cmd = queue.pop_front()
                if cmd == null:
                    s.release()
                else:
                    s.set_goal(cmd)
        s.step()
        for e in s.drain_events():
            match e.type:
                "spawn":
                    if e.unit == "ogre":
                        boss_id = e.target
                        stats.boss_spawn = s.tick_count
                "trial_start": stats.trials += 1
                "trial_end":
                    if e.result == "broken":
                        stats.broken += 1
                    else:
                        stats.timeouts += 1
                "stun": stats.stuns += 1
                "warn":
                    if e.unit == "ogre" and e.shape == "circle":
                        if e.get("aftershock", false):
                            stats.aftershocks += 1
                        else:
                            stats.hammers += 1
                "team_damage":
                    stats.taken += int(e.damage) + int(e.absorbed)
                    if e.unit == "ogre":
                        stats.boss_taken += int(e.damage) + int(e.absorbed)
                "kill":
                    if e.target == boss_id:
                        stats.boss_dead = s.tick_count
    var r: Dictionary = s.result()
    r.merge(stats)
    r.boss_time = (stats.boss_dead - stats.boss_spawn) / 60.0 if stats.boss_dead >= 0 else -1.0
    r.star_count = [r.stars.clear, r.stars.hp, r.stars.time].filter(func(x): return x).size()
    if report:
        print("K05B_RUN %s delay=%.2fs choice=%s gear=%s outcome=%s reason=%s time=%.2fs hp=%d/%d kills=%d/25 stars=%d%d%d boss_time=%.2fs trials=%d broken=%d timeouts=%d stuns=%d hammers=%d aftershocks=%d boss_taken=%d taken=%d" % [
            style, delay / 60.0, choice, "twin" if gear.has("twin") else "none", r.outcome, r.reason, r.time,
            r.hp, s.max_hp, r.kills, int(r.stars.clear), int(r.stars.hp), int(r.stars.time), r.boss_time,
            r.trials, r.broken, r.timeouts, r.stuns, r.hammers, r.aftershocks, r.boss_taken, r.taken])
    return r

# Push away from every circle or line telegraph that covers (or nearly covers) a hero foot.
static func threat_push(s) -> Vector2:
    var push := Vector2.ZERO
    for w in s.warnings():
        for h in s.heroes:
            if w.shape == "circle" and h.p.distance_to(w.center) <= w.radius + 20:
                push += (h.p - w.center).normalized() if h.p != w.center else Vector2.DOWN
            elif w.shape == "line":
                var q: Vector2 = Geometry2D.get_closest_point_to_segment(h.p, w.from, w.to)
                if h.p.distance_to(q) <= w.half_width + 20:
                    push += (h.p - q).normalized() if h.p != q else Vector2(-w.dir.y, w.dir.x)
    return push

static func nearest(s, p: Vector2, only := ""):
    var best = null
    var bd := INF
    for m in s.mobs:
        if only != "" and m.unit != only:
            continue
        var d: float = m.p.distance_to(p)
        if d < bd:
            best = m
            bd = d
    return best

# Nearest unbroken rivet of an open trial (not yet timed out), or null.
static func rivet_goal(s):
    for m in s.mobs:
        if m.trial == null or m.trial.fail != null:
            continue
        var best = null
        var bd := INF
        for r in m.trial.rivets:
            if not r.broken and r.p.distance_to(s.center) < bd:
                best = r.p
                bd = r.p.distance_to(s.center)
        if best != null:
            return best
    return null

func policy(s, rivets: bool):
    if rivets:
        var g = rivet_goal(s)
        if g != null:
            return g
    var push := threat_push(s)
    if push != Vector2.ZERO:
        return s.center + push.normalized() * 150
    if s.mobs.is_empty():
        return null
    for b in s.barrels:
        if b.lit:
            continue
        var n := 0
        for m in s.mobs:
            if m.p.distance_to(b.p) <= float(s.bcfg.barrel.radius) * 0.8:
                n += 1
        if n >= 3:
            return b.p + Vector2(0, 60)
    var best = nearest(s, s.center, "archer")
    if best == null:
        best = nearest(s, s.center)
    if (best.shield and best.broken == 0) or s.bcfg.units[best.unit].has("back_bonus"):
        return best.p - best.facing * 90
    return best.p + (s.center - best.p).normalized() * 70
