extends SceneTree
# K05a scripted 1-2 (pine_02) runs comparing three ways to play the same stage:
#   still   原地不动: no input at all.
#   flank   绕后: dodge red circles sideways, go for archers first and come at archers and
#           raised shields from behind, walk onto a barrel under a crowd.
#   retreat 撤退: back off toward the bottom of the field when a telegraph or a crowd is on
#           the squad, otherwise walk at the nearest enemy from the front; no flanking.
# Each moving style runs a grid of variants: reaction delay 0 / 0.15 / 0.3 s (the finger
# follows decisions made that many ticks earlier) x level-up picks (KES-C-32; was the wave 2
# rush / regroup choice): "first" card or the "defense" build of tests/lib/levelup.gd x gear
# none / 双翼徽记. Standing still has no finger, so its delay makes no difference: it runs only the
# 4 pick x gear combinations. Prints one line per run and a clear rate per style for STATUS.md;
# checks that standing still clears clearly less often than either moving style.
#   godot --headless --path game --script res://tests/k05_runs.gd
const BattleSim = preload("res://src/battle/battle_sim.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const STAGE := "pine_02"
const MAX_TICKS := 6000
const DELAYS := [0, 9, 18]
const CHOICES := ["first", "defense"]
const GEARS := [[], ["twin"]]
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    var table := {}
    for style in ["still", "flank", "retreat"]:
        var rows: Array = []
        for delay in (DELAYS if style != "still" else [0]):
            for choice in CHOICES:
                for gear in GEARS:
                    rows.append(play(style, delay, choice, gear))
        table[style] = rows
    var rate := {}
    for style in table:
        var rows: Array = table[style]
        var wins := rows.filter(func(r): return r.outcome == "victory")
        rate[style] = float(wins.size()) / rows.size()
        var t := 0.0
        var hp := 0
        for r in wins:
            t += r.time
            hp += r.hp
        var n := maxi(1, wins.size())
        print("K05_RATE %s clears=%d/%d rate=%.0f%% avg_win_time=%.2fs avg_win_hp=%d" % [
            style, wins.size(), rows.size(), rate[style] * 100, t / n, hp / n])
    check(rate.still <= 0.25, "standing still rarely clears 1-2 (%.2f)" % rate.still)
    check(rate.flank >= 0.75, "flanking clears 1-2 most of the time (%.2f)" % rate.flank)
    check(rate.retreat >= 0.75, "retreating clears 1-2 most of the time (%.2f)" % rate.retreat)
    check(rate.still + 0.5 <= minf(rate.flank, rate.retreat), "still clear rate clearly below both moving styles")
    # The new archer pieces have to matter: still eats charged volleys, movers dodge them,
    # flanking lands back attacks (and breaks some volleys).
    var sum := func(style: String, key: String) -> int:
        var total := 0
        for r in table[style]:
            total += int(r[key])
        return total
    # KES-C-39: the sparser 1-2 field leaves no archer in reach of the start spot; standing
    # still now runs out of time instead of being shot down (both are losses).
    check(rate.still == 0.0, "standing still never clears 1-2")
    check(sum.call("flank", "volley_dodged") > sum.call("flank", "volley_hits"), "flanking dodges most volleys")
    check(sum.call("retreat", "volley_dodged") > sum.call("retreat", "volley_hits"), "retreating dodges most volleys")
    # KES-C-68: where the squad stands decides back attacks, so compare them without in-run
    # upgrades (the picks reshuffle every run's path and length; with only a few level-ups
    # the two styles' totals above came out level).
    var bare := func(style: String) -> int:
        var total := 0
        for delay in DELAYS:
            for gear in GEARS:
                total += int(play(style, delay, "none", gear, false).back_hits)
        return total
    var bf: int = bare.call("flank")
    var br: int = bare.call("retreat")
    print("K05_BACK no upgrades flank=%d retreat=%d" % [bf, br])
    check(bf > br, "flanking lands more back attacks than retreating (no upgrades: %d vs %d)" % [bf, br])
    # KES-C-101: with the class attacks (Penny's and Nick's are bolts from where they stand, no lead
    # skill) the scripted flank lands its back hits between volleys and breaks none mid-charge in
    # these runs (printed, not judged); the rule itself is k05_battle.gd test_back_interrupt.
    print("K05_INTERRUPTS flank=%d retreat=%d" % [sum.call("flank", "interrupts"), sum.call("retreat", "interrupts")])
    # Same build and input -> same result.
    var again := play("flank", 9, "defense", [], false)
    var ref: Dictionary = table.flank[DELAYS.find(9) * CHOICES.size() * GEARS.size() + CHOICES.find("defense") * GEARS.size()]
    check(again.ticks == ref.ticks and again.hp == ref.hp and again.taken == ref.taken, "flank run is deterministic")
    print("K05_RUNS failures=", failures)
    quit(1 if failures else 0)

func play(style: String, delay: int, choice: String, gear: Array, report := true) -> Dictionary:
    var s = BattleSim.new({}, STAGE, {"gear": gear, "upgrades": choice != "none"})
    var stats := {"dodged": 0, "hits": 0, "taken": 0, "volleys": 0, "volley_hits": 0, "volley_dodged": 0,
        "archer_taken": 0, "back_hits": 0, "interrupts": 0, "barrel": 0, "breaks": 0, "calls": 0}
    var volley_ids := {}
    var queue: Array = []
    while s.outcome == "" and s.tick_count < MAX_TICKS:
        LevelUp.sim(s, LevelUp.BUILDS.get(choice, []))
        if style != "still":
            if s.can_call_next_wave():
                # The button press is a decision too, but it does not steer; take it at once.
                s.call_next_wave()
                stats.calls += 1
            queue.append(flank_policy(s) if style == "flank" else retreat_policy(s))
            if queue.size() > delay:
                var cmd = queue.pop_front()
                if cmd == null:
                    s.release()
                else:
                    s.set_goal(cmd)
        s.step()
        for e in s.drain_events():
            match e.type:
                "warn":
                    if e.get("volley", false):
                        stats.volleys += 1
                        volley_ids[e.attack_id] = true
                "enemy_miss":
                    stats.dodged += 1
                    if volley_ids.has(e.attack_id):
                        stats.volley_dodged += 1
                "team_damage":
                    stats.hits += 1
                    stats.taken += int(e.damage) + int(e.absorbed)
                    if e.unit == "archer":
                        stats.archer_taken += int(e.damage) + int(e.absorbed)
                    if volley_ids.has(e.attack_id):
                        stats.volley_hits += 1
                "damage":
                    # Hero hits only: in-run upgrade hits (source up:<id>, KES-C-32) come from
                    # the picks, not from where the squad stands (KES-C-68).
                    if e.get("back", false) and not str(e.get("source_id", "")).begins_with("up:"):
                        stats.back_hits += 1
                "interrupt": stats.interrupts += 1
                "barrel_lit": stats.barrel += 1
                "sunder": stats.breaks += 1
    var r: Dictionary = s.result()
    r.merge(stats)
    if report:
        print("K05_RUN %s delay=%.2fs choice=%s gear=%s outcome=%s reason=%s time=%.2fs hp=%d/%d kills=%d/%d waves=%d taken=%d archer_taken=%d hits=%d dodged=%d volleys=%d volley_hits=%d volley_dodged=%d back_hits=%d interrupts=%d barrel=%d breaks=%d calls=%d" % [
            style, delay / 60.0, choice, "twin" if gear.has("twin") else "none", r.outcome, r.reason, r.time,
            r.hp, s.max_hp, r.kills, int(s.goal_cfg.get("kills", 0)), r.waves_cleared, r.taken, r.archer_taken, r.hits, r.dodged, r.volleys,
            r.volley_hits, r.volley_dodged, r.back_hits, r.interrupts, r.barrel, r.breaks, r.calls])
    return r

# Push away from every telegraph that covers (or nearly covers) a hero foot.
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

static func faced(s, m) -> bool:
    return (m.shield and m.broken == 0) or s.bcfg.units[m.unit].has("back_bonus")

func flank_policy(s):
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
    # Back line first: an archer charging a volley (get behind it to break the shot), else
    # the archer nearest the rally point, else the nearest enemy.
    var best = null
    var bd := INF
    for m in s.mobs:
        if m.tell != null and m.tell.get("volley", false) and m.p.distance_to(s.center) < bd:
            best = m
            bd = m.p.distance_to(s.center)
    if best == null:
        best = nearest(s, s.center, "archer")
    if best == null:
        best = nearest(s, s.center)
    if faced(s, best):
        return best.p - best.facing * 90
    return best.p + (s.center - best.p).normalized() * 70

func retreat_policy(s):
    var push := threat_push(s)
    var crowd := 0
    var mass := Vector2.ZERO
    for m in s.mobs:
        if m.p.distance_to(s.center) <= 110:
            crowd += 1
            mass += m.p
    if push != Vector2.ZERO or crowd >= 3:
        # Fall back toward the bottom of the field, away from the danger.
        var away: Vector2 = push.normalized() if push != Vector2.ZERO else (s.center - mass / crowd).normalized()
        return s.center + (away + Vector2(0, 0.6)).normalized() * 170
    if s.mobs.is_empty():
        return null
    var best = nearest(s, s.center)
    return best.p + (s.center - best.p).normalized() * 70
