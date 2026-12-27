extends SceneTree
# KES-C-90 enemy normal attacks (battle.json units[u].basic, field_rules.basic, field.scale.basic /
# basic_cd; src/battle/battle_sim.gd), headless:
#   1. data: goblin, guard and runner hit physical, the archer magic, the boss has none
#   2. physical: a hero inside basic.range is wound up at ("mob_basic"), hit windup later with
#      the scaled damage (team_damage basic "physical", no red warning), again basic.cd x the
#      stage's basic_cd x the enemy pace later; out of range none; a hero gone past range + slack
#      when it lands is missed; the wind-up holds the skill back; freezing cancels it
#   3. magic: the archer looses a bolt that lands on the hero it was aimed at on arrival (the
#      flight time from the bolt speed), not on a hero that is down by then
#   4. options.basic false and timed-wave stages: no normal attacks
#   5. view and sound: claw marks / violet burst, bolt and charge drawn; the burst and the smaller
#      shake of impact.gd; many enemies landing at once play one cue on its own player, a skill
#      hit in the same batch keeps only hurt
#   6. 1-1 to 1-5: the scripted finger (active, seed 1) still clears every stage and takes
#      normal-attack damage on each (改前改后 table: tests/c90_report.gd, docs/plans/C-90.md)
#   godot --headless --path game --script res://tests/c90_basic.gd
const BattleSim = preload("res://src/battle/battle_sim.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Upgrades = preload("res://src/battle/upgrades.gd")
const Sfx = preload("res://src/ui/sfx.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const WaveContent = preload("res://tests/lib/wave_content.gd")
const EnemyRows = preload("res://tests/lib/enemy_rows.gd")
var failures := 0
var checks := 0
var data: Dictionary

func check(ok: bool, what: String):
    checks += 1
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    run.call_deferred()

func run():
    Unlocks.all_open = true
    data = Content.load_all()
    test_data()
    test_physical()
    test_magic()
    test_off()
    await test_view()
    test_sound()
    test_stages()
    print("C90_BASIC failures=%d checks=%d" % [failures, checks])
    quit(1 if failures else 0)

# ---- helpers ----

# A field sim on stage with only the enemies a test adds: no refill, no boss, no level-ups;
# the heroes' own attacks do nothing, so the enemies live.
func bare(stage := "pine_01", opts := {}):
    var c: Dictionary = data.duplicate(true)
    for h in c.follow.heroes:
        c.follow.heroes[h].damage = 0
    var o: Dictionary = {"upgrades": false, "team": {"lead": "bruno", "aids": ["penny", "nick"]}}
    o.merge(opts, true)
    var s = BattleSim.new(c, stage, o)
    s.field.initial = 0
    s.field.cap = 0
    s.field.erase("boss")
    s.kit = {}
    s.barrels = []
    return s

func add(s, uid: String, p: Vector2) -> Dictionary:
    var m: Dictionary = s._make_enemy(uid, p, -1)
    s.mobs.append(m)
    return m

func hero(s, id: String) -> Dictionary:
    for h in s.heroes:
        if h.stats.id == id:
            return h
    return {}

# Steps until an event of type shows (or n ticks); returns it ({} if none). Collects every event in log.
func until(s, type: String, n: int, log: Array, pin := Callable()) -> Dictionary:
    for i in range(n):
        if pin.is_valid():
            pin.call()
        s.step()
        var got: Dictionary = {}
        for e in s.drain_events():
            log.append(e)
            if got.is_empty() and str(e.type) == type:
                got = e
        if not got.is_empty():
            return got
    return {}

func scaled(stage: String, uid: String) -> int:
    var sc: Dictionary = Content.find_stage(data.battle, stage).field.get("scale", {})
    return maxi(1, roundi(float(EnemyRows.basic(data, uid).base) * float(sc.get("basic", sc.get("hit", 1.0)))))

# ---- 1. data ----

func test_data():
    # KES-C-97: the normal attacks are skill table rows (trigger basic); the archer's bolt is arcane.
    var u: Dictionary = data.battle.units
    for id in ["goblin", "guard", "runner"]:
        var b := EnemyRows.basic(data, id)
        check(str(b.school) == "physical" and str(b.delivery) == "melee" and str(b.trigger) == "basic", "%s hits physical" % id)
        check(float(b.range) > float(data.follow.heroes.bruno.range), "%s reaches Bruno at his attack range" % id)
    var ab := EnemyRows.basic(data, "archer")
    check(str(ab.school) == "arcane" and str(ab.delivery) == "projectile" and float(ab.speed) > 0 and BattleSim.basic_label(ab) == "magic",
        "the archer casts magic bolts")
    check(not u.ogre.has("basic"), "the boss has no normal attack")
    check(bool(data.battle.field_rules.basic.on), "normal attacks are on")

# ---- 2. physical ----

func test_physical():
    var s = bare()
    var br := hero(s, "bruno")
    var b: Dictionary = EnemyRows.basic(data, "goblin")
    # Bruno stands 90 from the goblin: inside its normal attack (95), outside its skill (52).
    var spot: Vector2 = br.p + Vector2(0, -90)
    var g := add(s, "goblin", spot)
    var pin := func():
        br.p = spot + Vector2(0, 90)
        br.target = s.NO_TARGET
    var log: Array = []
    var start := until(s, "mob_basic", 30, log, pin)
    check(not start.is_empty() and str(start.kind) == "physical" and str(start.hero) == "bruno", "goblin winds up at Bruno")
    if start.is_empty():
        return
    var t0: int = start.tick
    check(int(start.end_tick) == t0 + s.ticks(float(b.windup)), "wind-up %.2f s" % float(b.windup))
    var hit := until(s, "team_damage", 60, log, pin)
    check(not hit.is_empty() and hit.get("basic", "") == "physical" and int(hit.tick) == int(start.end_tick), "the blow lands at the end of the wind-up")
    check(int(hit.get("damage", 0)) + int(hit.get("absorbed", 0)) == scaled("pine_01", "goblin"),
        "1-1 goblin hit %d (basic.hit x field.scale.basic)" % scaled("pine_01", "goblin"))
    check(not log.any(func(e): return str(e.type) == "warn"), "no red warning for a normal attack")
    var again := until(s, "mob_basic", 600, log, pin)
    var sc: Dictionary = s.field.scale
    var gap := s.ticks(float(b.cooldown) * float(sc.get("basic_cd", 1.0)) * s.pace_of("enemy_cd"))
    check(not again.is_empty() and int(again.tick) - t0 == gap, "next one %d ticks later (cd x basic_cd x pace), got %d" % [gap, int(again.get("tick", 0)) - t0])
    # Out of range: nothing.
    s = bare()
    br = hero(s, "bruno")
    spot = br.p + Vector2(0, -150)
    add(s, "goblin", spot)
    log = []
    var none := until(s, "mob_basic", 240, log, func():
        br.p = spot + Vector2(0, 150)
        br.target = s.NO_TARGET)
    check(none.is_empty(), "no normal attack on a hero 150 away (range %d)" % int(b.range))
    # Walked out before it lands: a miss, no damage.
    s = bare()
    br = hero(s, "bruno")
    spot = br.p + Vector2(0, -90)
    add(s, "goblin", spot)
    log = []
    var st := {"near": true}         # lambdas capture locals by value: the switch lives in a dictionary
    var move := func():
        br.p = spot + Vector2(0, 90 if st.near else 260)
        br.target = s.NO_TARGET
    start = until(s, "mob_basic", 30, log, move)
    st.near = false
    var miss := until(s, "mob_basic_miss", 60, log, move)
    check(not start.is_empty() and not miss.is_empty() and str(miss.attack_id) == str(start.attack_id), "out past range + slack when it lands: missed")
    check(not log.any(func(e): return str(e.type) == "team_damage"), "the miss does no damage")
    # The wind-up holds the skill back; a freeze cancels it.
    s = bare()
    br = hero(s, "bruno")
    spot = br.p + Vector2(0, -90)
    g = add(s, "goblin", spot)
    log = []
    start = until(s, "mob_basic", 30, log, func():
        br.p = spot + Vector2(0, 90)
        br.target = s.NO_TARGET)
    br.p = spot + Vector2(0, 40)            # now inside the skill reach, skill cooldown 0
    s.step()
    s.drain_events()
    check(g.swing != null and g.tell == null, "no skill while the wind-up runs")
    check(Upgrades.freeze(s, g, 1.0) and g.swing == null, "a freeze stops the wind-up")
    log = s.drain_events()
    check(log.any(func(e): return str(e.type) == "mob_basic_cancel" and str(e.attack_id) == str(start.get("attack_id", ""))), "mob_basic_cancel")
    for i in range(30):
        s.step()
        log.append_array(s.drain_events())
    check(not log.any(func(e): return str(e.type) == "team_damage" and e.has("basic")), "a frozen enemy lands no normal attack")

# ---- 3. magic ----

# Pins Penny 200 below spot and the others far away (Penny is the nearest), with no targets.
func penny_near(s, spot: Vector2) -> Callable:
    var pn := hero(s, "penny")
    return func():
        pn.p = spot + Vector2(0, 200)
        pn.target = s.NO_TARGET
        for h in s.heroes:
            if h != pn:
                h.p = spot + Vector2(0, 600)
                h.target = s.NO_TARGET

func test_magic():
    var s = bare("pine_02")
    var pn := hero(s, "penny")
    var b: Dictionary = EnemyRows.basic(data, "archer")
    var spot: Vector2 = pn.p + Vector2(0, -200)
    var a := add(s, "archer", spot)
    a.cd = 100000                            # its aimed skill stays out of the way
    var others := penny_near(s, spot)
    var log: Array = []
    var start := until(s, "mob_basic", 30, log, others)
    check(not start.is_empty() and str(start.kind) == "magic" and str(start.hero) == "penny", "archer winds up a bolt at Penny")
    var bolt := until(s, "mob_bolt", 60, log, others)
    check(not bolt.is_empty() and int(bolt.tick) == int(start.end_tick), "the bolt leaves at the end of the wind-up")
    var fly := maxi(1, ceili(200.0 / float(b.speed) * s.hz))
    check(int(bolt.get("end_tick", 0)) - int(bolt.get("tick", 0)) == fly, "flight %d ticks at %d u/s" % [fly, int(b.speed)])
    check(s.bolts.size() == 1, "one bolt in flight")
    if not s.bolts.is_empty():
        var mid = s.bolt_pos(s.bolts[0])
        check(mid.distance_to(spot) < 200.0, "bolt on its way")
    var hit := until(s, "team_damage", 60, log, others)
    check(not hit.is_empty() and hit.get("basic", "") == "magic" and str(hit.hero) == "penny" and int(hit.tick) == int(bolt.get("end_tick", -1)),
        "the bolt hits Penny on arrival")
    check(int(hit.get("damage", 0)) + int(hit.get("absorbed", 0)) == scaled("pine_02", "archer"), "1-2 bolt hit %d" % scaled("pine_02", "archer"))
    check(s.bolts.is_empty(), "the bolt is gone")
    # A hero down before the bolt arrives is not hit.
    s = bare("pine_02")
    pn = hero(s, "penny")
    a = add(s, "archer", spot)
    a.cd = 100000
    others = penny_near(s, spot)
    log = []
    until(s, "mob_bolt", 90, log, others)
    s._fall(pn, a, {"attack_id": "t"})
    var miss := until(s, "mob_basic_miss", 60, log, others)
    check(not miss.is_empty(), "a bolt on a downed hero misses")
    check(not log.any(func(e): return str(e.type) == "team_damage" and e.has("basic")), "and does no damage")

# ---- 4. off ----

func test_off():
    var s = BattleSim.new({}, "pine_01", {"basic": false, "seed": 1})
    check(not s.basic_on, "options.basic false")
    var n := 0
    while s.outcome == "" and s.tick_count < 2400:
        Finger.active(s, false, 0)
        s.step()
        for e in s.drain_events():
            if str(e.type).begins_with("mob_basic") or e.has("basic"):
                n += 1
        Play.LevelUp.sim(s)
    check(n == 0, "no normal attacks with options.basic false (%d)" % n)
    var w = BattleSim.new(WaveContent.load_all(), "pine_01", {})
    check(not w.basic_on, "timed-wave stages (mechanics fixtures) have none")
    check(BattleSim.new({}, "pine_01", {}).basic_on, "on by default on a field stage")

# ---- 5. view and sound ----

func new_view():
    var view = load("res://scenes/battle.tscn").instantiate()
    # KES-C-116: the chapter's stages are dungeons now; the view part needs archers, runners and
    # guards hitting the squad within its window, which the field gives at once (a dungeon run
    # meets them only when its map puts them on the way), so it plays 0.5.0's field
    # (Content.field_stages, the fallback battle.json keeps).
    view.field_stages = true
    view.manual = true
    view.home_at_start = false
    view.save_dir = ""
    view.settings_path = "user://c90_basic_settings.cfg"
    root.add_child(view)
    return view

func test_view():
    var view = new_view()
    var f = view.flow
    f.new_run("pine_02")
    var s = f.sim
    s.up.xp = -1000000000
    s.goal_cfg.kills = 1000000
    for h in s.heroes:
        h.max_hp = 1000000
        h.hp = 1000000
    var seen := {"charge": 0, "bolt": 0, "physical": 0, "magic": 0}
    var items := {"mob_physical": 0, "mob_magic": 0}
    var bursts := {}
    var anim_attack := 0
    for i in range(3600):
        Finger.active(s, false, 1000000)
        view.tick(1.0 / 60.0)
        for e in view.last_events:
            if str(e.type) == "mob_basic":
                var tr = view.mob_sprites.tracks.get(e.target)
                if tr != null and tr.anim == "attack":
                    anim_attack += 1
        for it in view.fx.items:
            if items.has(str(it.kind)) and int(it.t0) == s.tick_count:
                items[it.kind] += 1
        var busy: bool = s.bolts.size() > 0 or s.mobs.any(func(m): return m.swing != null and m.swing.basic == "magic") \
            or view.fx.items.any(func(it): return items.has(str(it.kind)))
        if busy:
            view.queue_redraw()
            await process_frame
            for k in seen:
                seen[k] += int(view.mob_marks.get(k, 0))
        if seen.values().all(func(v): return v > 0) and items.values().all(func(v): return v > 0):
            break
    bursts = view.impact.tiers
    check(anim_attack > 0, "a normal attack plays the enemy's attack animation")
    check(items.mob_physical > 0 and items.mob_magic > 0, "hits mark the hero: claws and violet burst (%s)" % items)
    check(seen.values().all(func(v): return v > 0), "claws, burst, bolt and charge are drawn (%s)" % seen)
    check(int(bursts.get("basic_physical", 0)) > 0 and int(bursts.get("basic_magic", 0)) > 0, "normal-attack particle bursts (%s)" % bursts)
    view.queue_free()

func ev(type: String, tick: int, extra := {}) -> Dictionary:
    var e := {"type": type, "tick": tick, "hero": "bruno", "damage": 2, "absorbed": 0, "unit": "goblin"}
    e.merge(extra, true)
    return e

func test_sound():
    var sfx = Sfx.new({}, 60)
    check(sfx.has_sound("mob_hit_phys") and sfx.has_sound("mob_hit_magic"), "both normal-attack cues sound")
    var five: Array = []
    for i in range(5):
        five.append(ev("team_damage", 100, {"basic": "physical"}))
    check(sfx.cues(five) == ["mob_hit_phys"], "five goblins landing at once: one cue (%s)" % [sfx.cues(five)])
    check(sfx.cues([ev("team_damage", 103, {"basic": "physical"})]).is_empty(), "within its gap: none")
    check(sfx.is_solo("mob_hit_phys") and sfx.is_solo("mob_hit_magic"), "on their own player (never stacked)")
    var mixed := [ev("team_damage", 200, {"basic": "magic"}), ev("team_damage", 200, {"skill": ""})]
    check(sfx.cues(mixed) == ["hurt"], "a skill hit in the same batch keeps only hurt (%s)" % [sfx.cues(mixed)])
    check(sfx.cues([ev("team_damage", 300, {"basic": "magic"})]) == ["mob_hit_magic"], "a bolt has its own cue")
    check(sfx.cues([ev("team_damage", 400)]) == ["hurt"], "a skill hit is still hurt")

# ---- 6. stages ----

func test_stages():
    for id in ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]:
        var r := Play.play(id, {"style": "active", "seed": 1, "cap_sec": 0})
        print("C90_STAGE %s outcome=%s time=%.1fs hp=%d/%d taken=%d basic=%d downs=%d" % [id, r.outcome, r.time, r.hp, r.max_hp,
            r.taken, r.taken_basic, r.downs])
        check(r.outcome == "victory", "%s is still cleared by the scripted finger" % id)
        check(int(r.taken_basic) > 0, "%s: the enemies' normal attacks hurt (%d)" % [id, r.taken_basic])
