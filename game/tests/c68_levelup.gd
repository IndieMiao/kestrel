extends SceneTree
# KES-C-68 slower in-run leveling, headless:
#   1. Rules (upgrades.json xp): no level-up offer before xp.first_sec of battle time; XP
#      earned before then banks up to one level (xp.first_bank levels), the rest is lost, so
#      the first offer opens right at first_sec when the player has been killing. Killing the
#      first enemy on 1-1 never levels up. After first_sec the curve base + step * (L - 1),
#      capped at cap, applies as before.
#   2. Before / after on 1-1 to 1-5: the same scripted players (casual 普通走位 and active
#      走位, seeds 1-6, the team a player has on reaching the stage, new profile; 1-5 also
#      with the grown reference profile) with the old numbers (c68_rows.gd OLD_XP, no first_sec) and the
#      current upgrades.json. Prints C68_ROW lines for the before / after table in
#      docs/plans/C-68.md; every stage levels up fewer times, the first offer opens at or
#      after first_sec, and the runs still clear the stages. KES-C-66 took the time limits
#      out, so runs play to their end; wins inside C-66's judging window (the old limits) are
#      printed too. Since KES-C-83 this file plays 1-1 to 1-4 and 1-5 casual (KES-C-101: 1-1, 1-2 and 1-4 casual here, the rest tests/c68_fort.gd and c68_grown.gd); 1-5 active is
#      tests/c68_boss.gd and 1-5 active + grown tests/c68_grown.gd (runs in tests/lib/c68_rows.gd),
#      so each engine test stays well inside the 90 s limit.
# Scripted fingers do not stand for a real hand.
#   godot --headless --path game --script res://tests/c68_levelup.gd
const BattleSim = preload("res://src/battle/battle_sim.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Upgrades = preload("res://src/battle/upgrades.gd")
const Rows = preload("res://tests/lib/c68_rows.gd")
# Stage, hand, grown profile; the other 1-5 rows are tests/c68_boss.gd and tests/c68_grown.gd.
# KES-C-101: 1-3 and 1-5 casual are tests/c68_fort.gd, 1-4 active tests/c68_grown.gd (the runs got
# longer; 90 s engine test limit).
const CASES := [["pine_01", "casual", false], ["pine_01", "active", false], ["pine_02", "casual", false], ["pine_02", "active", false],
    ["pine_04", "casual", false]]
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
    old_data = Rows.old_content(data)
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

func test_before_after():
    for c in CASES:
        for r in Rows.compare(data, old_data, c[0], c[1], c[2]):
            check(r[0], r[1])
