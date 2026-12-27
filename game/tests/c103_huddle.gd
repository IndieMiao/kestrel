extends SceneTree
# KES-C-103 局内“集合”按钮 (KES-C-94 design v2.1 9.5 / 9.6), headless:
#   1. data: battle.json huddle (2.5 x speed, 1 s hold, 8 s cooldown, spacing 24, two standing)
#      and ui.json huddle (diameter 112, 34 from the side, 54 from the bottom, lower right).
#   2. gather: a press sends the three heroes at 2.5 x their speed into a small triangle at the
#      rally point (closest two about 24 apart), they hold 1 s once there, then walk back to their
#      own slots; huddle_start / huddle_hold / huddle_end.
#   3. fighting: normal attacks go on during the huddle, a melee hero out of reach never chases
#      (and does chase again once it is over).
#   4. the stick during the huddle: the rally point moves, the three keep their places with it;
#      the hold time is not reset by moving.
#   5. cooldown 8 s from the press (a press meanwhile does nothing); one hero standing: grey, a
#      press does nothing; a downed hero is never raised by it (rally revive works as before).
#   6. config: other speed, hold, cooldown and spacing values change the huddle accordingly.
#   7. flow: hidden until the profile has two slots open; a press inside the circle never opens
#      the stick, just outside it does; a second finger presses it while the first steers; the
#      model's states (ready, active, cooldown with seconds left and the sweep, alone); hidden
#      under panels; 设置 moves it to the lower left and keeps that; ui.json moves and sizes it.
#   8. guide: the first battle that shows it starts with the spotlight (点这里队伍靠拢) while the
#      battle runs on; the first press ends it and still acts; it times out; once only (saved);
#      after the real first clear of 1-2, not before; never in a trial or with Unlocks.all_open.
#   9. layout: on both sides inside the screen, clear of the bottom gesture strip, the top band,
#      the pause button, the boss bar and 下一波; the guide bubble on screen above it.
#  10. replay: a recorded press replays on the same tick to the same events.
#  11. view: the four button looks and the guide draw without script errors; Space presses it.
#   godot --headless --path game --script res://tests/c103_huddle.gd
const BattleSim = preload("res://src/battle/battle_sim.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const RallyInput = preload("res://src/battle/rally_input.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const Slots = preload("res://tests/lib/slots.gd")
const StickHand = preload("res://tests/lib/stick_hand.gd")
const NoSkills = preload("res://tests/lib/no_skills.gd")
const TEAM := {"lead": "bruno", "aids": ["penny", "nick"]}
const NEVER := 1000000
var failures := 0
var data: Dictionary
var settings := ""

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    run.call_deferred()

func run():
    data = Content.load_all()
    settings = "user://c103_settings_%d.cfg" % OS.get_process_id()
    test_data()
    test_gather()
    test_fighting()
    test_stick()
    test_cooldown_alone_down()
    test_config()
    test_flow()
    test_side()
    test_guide()
    test_layout()
    test_replay()
    await test_view()
    DirAccess.remove_absolute(settings)
    print("C103_HUDDLE failures=", failures)
    quit(1 if failures else 0)

# ---- helpers ----

func hero(s, id: String) -> Dictionary:
    for h in s.heroes:
        if h.stats.id == id:
            return h
    return {}

func of(events: Array, type: String) -> Array:
    return events.filter(func(e): return e.type == type)

func steps(s, n: int) -> Array:
    var out: Array = []
    for i in range(n):
        s.step()
        out.append_array(s.drain_events())
    return out

# 1-1 field with nothing on it (no spawns, no level-ups, no hero skills): heroes and rules only.
func empty_field(content: Dictionary = {}, team := TEAM) -> Object:
    var s = BattleSim.new(content if not content.is_empty() else data, "pine_01", {"team": team})
    s.field.initial = 0
    s.field.cap = 0
    s.barrels = []
    s.up.on = false
    NoSkills.off(s)      # KES-C-101: no lead skill any more; every hero's skill slots off
    return s

# A tough enemy that stands still and never attacks.
func dummy(s, p: Vector2) -> Dictionary:
    var m: Dictionary = s._make_enemy("goblin", p, -1)
    m.hp = 999999.0
    m.max_hp = m.hp
    m.cd = NEVER
    m.bcd = NEVER
    s.mobs.append(m)
    return m

func lay_down(s, h: Dictionary):
    var m := dummy(s, Vector2(360, 260))
    s._strike(m, {"attack_id": "down:%s:%d" % [h.stats.id, s.tick_count], "damage": 99999}, [h])
    s.mobs.erase(m)

func places_ok(s, tol: float) -> bool:
    for h in s.heroes:
        if not h.down and h.p.distance_to(s._clamp_hero(s.slot_of(h))) > tol:
            return false
    return true

func pair_dists(s) -> Array:
    var out: Array = []
    var alive: Array = s.living()
    for i in range(alive.size()):
        for j in range(i + 1, alive.size()):
            out.append(alive[i].p.distance_to(alive[j].p))
    return out

func flow_with(slots := true, cfg := ""):
    var f = BattleFlow.new({}, {}, cfg if cfg != "" else settings, "")
    if slots:
        f.huddle_seen = true     # the guide has its own test
        Slots.open_all(f, TEAM)
    f.sim.up.on = false
    return f

func at(r) -> Vector2:
    return (BattleFlow.rect(r) if r is Array else r).get_center()

# ---- 1. data ----

func test_data():
    var h: Dictionary = data.battle.huddle
    check(bool(h.on) and float(h.speed_mult) == 2.5 and float(h.hold_sec) == 1.0 and float(h.cooldown_sec) == 8.0,
        "battle.json huddle: 2.5 x speed, hold 1 s, cooldown 8 s")
    check(float(h.spacing) == 24.0 and int(h.min_alive) == 2, "spacing 24, usable with two standing")
    var u: Dictionary = BattleFlow.load_ui().huddle
    check(float(u.d) == 112 and float(u.margin_x) == 34 and float(u.margin_bottom) == 54 and str(u.side) == "right"
        and int(u.min_slots) == 2 and bool(u.guide), "ui.json huddle: 112 across, 34 from the right, 54 from the bottom")
    var places: Array = BattleSim.huddle_places(data.follow.slots, 24.0)
    var near := INF
    for i in range(places.size()):
        for j in range(i + 1, places.size()):
            near = minf(near, places[i].distance_to(places[j]))
    check(absf(near - 24.0) < 0.01 and places[0].y < 0 and places[1].x < 0 and places[2].x > 0,
        "the huddle triangle keeps the formation's shape, closest two 24 apart: %s" % [places])

# ---- 2. gather, hold, back ----

func test_gather():
    var s = empty_field()
    steps(s, 30)
    var home: Dictionary = {}
    for h in s.heroes:
        home[h.stats.id] = h.p
    check(s.huddle_block() == "" and s.huddle(), "a press takes effect")
    var ev: Array = s.drain_events()
    check(of(ev, "huddle_start").size() == 1 and s.huddling(), "huddle_start")
    var p0: Vector2 = hero(s, "penny").p
    var spd: float = float(hero(s, "penny").stats.speed)
    ev = steps(s, 1)
    var moved: float = hero(s, "penny").p.distance_to(p0)
    check(absf(moved - spd * 2.5 / 60.0) < 0.6, "the first step covers 2.5 x the hero's speed (%.1f of %.1f)" % [moved, spd * 2.5 / 60.0])
    var start: int = s.huddle_start
    var hold_at := -1
    var end_at := -1
    for i in range(240):
        for e in steps(s, 1):
            if e.type == "huddle_hold":
                hold_at = int(e.tick)
                check(not bool(e.late), "everyone arrived before gather_max_sec")
                var d: Array = pair_dists(s)
                check(d.size() == 3 and d.all(func(x): return x >= 22.0 and x <= 30.0),
                    "they stand in a small triangle, about 24 apart: %s" % [d])
                check(s.heroes.all(func(h): return h.p.distance_to(s.center) <= 16.0), "all next to the rally point")
            elif e.type == "huddle_end":
                end_at = int(e.tick)
        if s.huddling():
            check(hold_at < 0 or places_ok(s, 6.5), "they keep their places while holding")
        if end_at >= 0:
            break
    check(hold_at > start and hold_at - start <= s.ticks(0.5), "the gather takes under half a second (%d ticks)" % (hold_at - start))
    check(end_at - hold_at == s.ticks(1.0), "they hold 1 s (%d ticks)" % (end_at - hold_at))
    steps(s, 90)
    for h in s.heroes:
        check(h.p.distance_to(home[h.stats.id]) <= float(s.cfg.slot_settle) + 0.5, "%s is back on its slot" % h.stats.id)
    check(not s.huddling() and s.huddle_count == 1, "the huddle is over")

# ---- 3. fighting during the huddle ----

func test_fighting():
    var s = empty_field()
    steps(s, 30)
    # In reach of the ranged heroes from the triangle, out of Bruno's (melee 80) reach.
    var m := dummy(s, s.center + Vector2(0, -140))
    s.huddle()
    var ev: Array = []
    var bruno_chased := false
    var bruno_off := 0.0
    while s.huddling():
        ev.append_array(steps(s, 1))
        var b := hero(s, "bruno")
        bruno_chased = bruno_chased or b.intent == "CHASE"
        if s.huddle_state == "hold":
            bruno_off = maxf(bruno_off, b.p.distance_to(s._clamp_hero(s.slot_of(b))))
    var shooters := {}
    for e in of(ev, "attack_start"):
        shooters[e.hero] = true
    check(shooters.has("penny") and shooters.has("nick"), "normal attacks go on during the huddle: %s" % [shooters.keys()])
    check(of(ev, "attack_hit").size() > 0 or of(ev, "hit").size() > 0 or m.hp < m.max_hp, "and they land")
    check(not bruno_chased and bruno_off <= 6.5, "Bruno does not chase the enemy out of his reach (%.1f off his place)" % bruno_off)
    var after := false
    for i in range(30):
        steps(s, 1)
        after = after or hero(s, "bruno").intent == "CHASE"
    check(after, "after the huddle Bruno chases it again")
    # Skills: a hero's cast is not stopped by the huddle (KES-C-93 section 8; KES-C-101: every
    # hero casts its own skill slots, the lead skill is gone).
    var s2 = BattleSim.new(data, "pine_01", {"team": TEAM})
    s2.field.initial = 0
    s2.field.cap = 0
    s2.barrels = []
    s2.up.on = false
    steps(s2, 30)
    dummy(s2, s2.center + Vector2(0, -140))
    var before := 0
    for h in s2.heroes:
        before += int(h.casts)
    s2.huddle()
    var cast := false
    while s2.huddling():
        var n := 0
        for h in s2.heroes:
            n += int(h.casts)
        cast = cast or n > before
        steps(s2, 1)
    check(cast, "a hero skill is cast during the huddle")

# ---- 4. the stick during the huddle ----

func test_stick():
    var s = empty_field()
    steps(s, 30)
    s.huddle()
    var hold_at := -1
    var end_at := -1
    var c0: Vector2 = s.center
    var far := 0.0
    var worst := 0.0
    for i in range(200):
        if i == 12:
            s.set_drive(Vector2.RIGHT * 0.6)
        if i == 40:
            s.set_drive(Vector2.LEFT * 0.6)
        for e in steps(s, 1):
            if e.type == "huddle_hold":
                hold_at = int(e.tick)
            elif e.type == "huddle_end":
                end_at = int(e.tick)
        far = maxf(far, s.center.distance_to(c0))
        if s.huddle_state == "hold":
            worst = maxf(worst, s.heroes.map(func(h): return h.p.distance_to(s._clamp_hero(s.slot_of(h)))).max())
        if end_at >= 0:
            break
    check(hold_at >= 0 and end_at - hold_at == s.ticks(1.0), "moving does not reset the hold (%d ticks)" % (end_at - hold_at))
    check(worst <= 12.0, "the three keep their places as the rally point moves (worst %.1f)" % worst)
    check(far > 60.0, "the rally point moved with the stick (%.0f)" % far)

# ---- 5. cooldown, one standing, downed heroes ----

func test_cooldown_alone_down():
    var s = empty_field()
    steps(s, 30)
    var t0: int = s.tick_count
    check(s.huddle(), "first press")
    steps(s, 10)
    check(not s.huddle() and s.huddle_block() == "active", "a press during the huddle does nothing")
    while s.huddling():
        steps(s, 1)
    check(s.huddle_block() == "cooldown" and s.huddle_cd_left() == t0 + s.ticks(8.0) - s.tick_count, "cooldown counted from the press")
    steps(s, t0 + s.ticks(8.0) - 1 - s.tick_count)
    check(not s.huddle() and s.huddle_cd_left() == 1, "one tick before 8 s: still cooling down")
    steps(s, 1)
    check(s.huddle_block() == "" and s.huddle(), "8 s after the press it works again")
    # One hero standing: no huddle.
    var a = empty_field()
    steps(a, 10)
    lay_down(a, hero(a, "penny"))
    lay_down(a, hero(a, "nick"))
    check(a.living().size() == 1 and a.huddle_block() == "alone" and not a.huddle() and a.huddle_count == 0, "one standing: a press does nothing")
    var solo = empty_field({}, {"lead": "bruno", "aids": [null, null]})
    check(solo.huddle_block() == "alone", "Bruno alone cannot huddle")
    # A downed hero stays down; revive by the rally point is unchanged.
    var d = empty_field()
    steps(d, 30)
    var nick := hero(d, "nick")
    nick.p = Vector2(620, 700)
    lay_down(d, nick)
    var lie: Vector2 = nick.p
    check(d.huddle(), "two standing: it works")
    var ev: Array = []
    while d.huddling():
        ev.append_array(steps(d, 1))
    ev.append_array(steps(d, 60))
    check(nick.down and nick.p == lie and int(nick.revives) == 0 and of(ev, "hero_revive").is_empty() and of(ev, "revive_start").is_empty(),
        "the huddle does not raise the downed hero nor move it")
    var d2: Array = pair_dists(d)
    check(d2.size() == 1, "only the two standing heroes huddled")
    d.set_goal(d.revive_spot(nick))
    ev = steps(d, 240)
    check(not nick.down and of(ev, "hero_revive").size() == 1 and str(of(ev, "hero_revive")[0].cause) == "rally",
        "revive is still the rally point staying by the hero")

# ---- 6. config ----

func test_config():
    var c: Dictionary = data.duplicate(true)
    c.battle.huddle.merge({"speed_mult": 1.5, "hold_sec": 0.5, "cooldown_sec": 3.0, "spacing": 40, "separation": 30}, true)
    var s = empty_field(c)
    steps(s, 30)
    var p0: Vector2 = hero(s, "penny").p
    s.huddle()
    s.drain_events()
    steps(s, 1)
    check(absf(hero(s, "penny").p.distance_to(p0) - float(hero(s, "penny").stats.speed) * 1.5 / 60.0) < 0.6, "speed_mult 1.5")
    var hold_at := -1
    var end_at := -1
    for i in range(240):
        for e in steps(s, 1):
            if e.type == "huddle_hold":
                hold_at = int(e.tick)
                var d: Array = pair_dists(s)
                check(d.min() >= 38.0 and d.min() <= 42.0, "spacing 40: %s" % [d])
            elif e.type == "huddle_end":
                end_at = int(e.tick)
        if end_at >= 0:
            break
    check(end_at - hold_at == s.ticks(0.5), "hold_sec 0.5")
    check(s.huddle_cd_left() == s.huddle_start + s.ticks(3.0) - s.tick_count, "cooldown_sec 3")
    c.battle.huddle.on = false
    var off = empty_field(c)
    check(off.huddle_block() == "off" and not off.huddle(), "on false: no huddle")
    var f = BattleFlow.new(c, {}, settings, "")
    f.huddle_seen = true
    Slots.open_all(f, TEAM)
    check(not f.huddle_shown() and f.hud().huddle.is_empty(), "on false: no button")

# ---- 7. flow ----

func test_flow():
    DirAccess.remove_absolute(settings)
    var f = BattleFlow.new({}, {}, settings, "")
    f.new_run("pine_01")
    check(f.roster.open_slots == 1 and not f.huddle_shown() and f.hud().huddle.is_empty(), "a new profile (one slot) has no button")
    var c: Vector2 = f.huddle_center()
    check(f.press(c, 0) == "rally", "without the button its corner is plain field: the stick opens")
    f.release(0)
    f = flow_with()
    c = f.huddle_center()
    check(f.huddle_shown() and f.hud().huddle.state == "ready", "two slots open: the button shows, ready")
    check(f.press(c, 1) == "huddle" and f.input.pointer == RallyInput.NONE and f.sim.huddling(), "a press inside the circle huddles, no stick")
    f.release(1)
    check(f.hud().huddle.state == "active", "集合中")
    var r: float = f.huddle_radius()
    check(f.press(c + Vector2(r, r) * 0.95, 2) == "rally" and f.input.pointer == 2, "just outside the circle (the square's corner) opens the stick")
    f.release(2)
    check(f.press(c + Vector2(0, r - 2), 3) == "huddle_wait" and f.input.pointer == RallyInput.NONE, "inside the circle on cooldown: nothing, no stick")
    f.release(3)
    while f.sim.huddling():
        f.step()
    var m: Dictionary = f.hud().huddle
    var left: int = ceili(float(f.sim.huddle_cd_left()) / 60.0)
    check(m.state == "cooldown" and m.left == left and m.left <= 8 and m.left >= 6, "cooldown: grey with the seconds left (%d)" % m.left)
    for i in range(f.sim.huddle_start + 180 - f.sim.tick_count):
        f.step()
    m = f.hud().huddle
    check(m.left == 5 and absf(float(m.sweep) - 0.375) < 0.01, "3 s after the press: 5 s left, 3/8 swept (%d, %.3f)" % [m.left, m.sweep])
    for i in range(f.sim.huddle_cd_left()):
        f.step()
    check(f.hud().huddle.state == "ready", "ready again after 8 s")
    # Steering with one finger, the button with another: the squad keeps walking, huddled.
    check(f.press(StickHand.BASE, 0) == "rally", "thumb on the stick")
    f.move(0, StickHand.BASE + Vector2(f.input.stick.radius_px, 0))
    for i in range(10):
        f.step()
    check(f.press(c, 1) == "huddle" and f.input.pointer == 0, "a second finger presses 集合 while the first steers")
    f.release(1)
    var x0: float = f.sim.center.x
    var worst := 0.0
    while f.sim.huddling():
        f.step()
        if f.sim.huddle_state == "hold":
            worst = maxf(worst, f.sim.heroes.map(func(h): return h.p.distance_to(f.sim._clamp_hero(f.sim.slot_of(h)))).max())
    check(f.sim.center.x > x0 + 20.0 and worst <= 12.0, "the rally point walks on and the three walk with it (worst %.1f)" % worst)
    f.release(0)
    # Hidden under panels.
    f.pause()
    check(f.hud().huddle.is_empty() and f.press(c, 1) != "huddle", "no button under the pause panel")
    f.resume()
    # One standing: grey, a press does nothing.
    for i in range(f.sim.huddle_cd_left()):
        f.step()
    lay_down(f.sim, hero(f.sim, "penny"))
    lay_down(f.sim, hero(f.sim, "nick"))
    check(f.hud().huddle.state == "alone" and f.press(c, 1) == "huddle_wait" and not f.sim.huddling(), "只剩一人: grey, nothing happens")
    # A trial shows it whatever the slots.
    var g = BattleFlow.new({}, {}, settings, "")
    g.huddle_seen = true
    g.new_run("pine_01", TEAM)
    check(g.trial and g.huddle_shown(), "a tavern trial shows the button")

# 设置 moves it to the lower left and keeps it; ui.json sizes and places it.
func test_side():
    DirAccess.remove_absolute(settings)
    var f = flow_with()
    var L: Dictionary = f.ui.layout
    check(f.huddle_side == "right" and f.huddle_center() == Vector2(720 - 34 - 56, 1280 - 54 - 56), "lower right by default: centre (630, 1170)")
    f.open_home()
    check(f.press(at(L.home_settings), 0) == "settings", "设置 opens")
    check(f.press(at(L.settings_buttons.huddle), 0) == "huddle_side" and f.huddle_side == "left", "设置: 集合按钮 to the lower left")
    check(f.huddle_center() == Vector2(34 + 56, 1170), "lower left: centre (90, 1170)")
    var g = flow_with()
    check(g.huddle_side == "left" and g.press(g.huddle_center(), 1) == "huddle", "kept in settings.cfg and pressable there")
    g.release(1)
    check(g.press(Vector2(630, 1170), 2) == "rally", "the lower right is plain field then")
    var cf := ConfigFile.new()
    cf.load(settings)
    cf.set_value("input", "huddle_side", "middle")
    cf.save(settings)
    check(flow_with().huddle_side == "right", "a bad saved side falls back to the default")
    DirAccess.remove_absolute(settings)
    var ui: Dictionary = BattleFlow.load_ui()
    ui.huddle.merge({"d": 140, "margin_x": 20, "margin_bottom": 80, "side": "left"}, true)
    var h = BattleFlow.new({}, ui, settings, "")
    h.huddle_seen = true
    Slots.open_all(h, TEAM)
    check(h.huddle_radius() == 70.0 and h.huddle_center() == Vector2(90, 1280 - 80 - 70), "ui.json: size, margins and side")
    ui.huddle.min_slots = 3
    var k = BattleFlow.new({}, ui, settings, "")
    k.huddle_seen = true
    k.profile.team_slots = 2
    k.profile.team = {"lead": "bruno", "aids": ["penny", null]}
    k._apply_profile()
    k.new_run("pine_01")
    check(not k.huddle_shown(), "min_slots 3: two slots open is not enough")

# ---- 8. guide ----

func test_guide():
    DirAccess.remove_absolute(settings)
    var f = BattleFlow.new({}, {}, settings, "")
    Slots.open_all(f, TEAM)
    f.sim.up.on = false
    var g: Dictionary = f.hud().huddle_guide
    check(not g.is_empty() and g.text == "点这里队伍靠拢" and g.center == f.huddle_center(), "the first battle with the button opens the guide")
    check(f.overlay == "", "the battle is not stopped for it")
    var t0: int = f.sim.tick_count
    for i in range(30):
        f.step()
    check(f.sim.tick_count == t0 + 30 and not f.hud().huddle_guide.is_empty(), "the battle runs on under it")
    f.pause()
    check(f.hud().huddle_guide.is_empty(), "not over the pause panel")
    f.resume()
    check(not f.hud().huddle_guide.is_empty(), "back after the panel")
    check(f.press(StickHand.BASE, 0) == "rally" and f.hud().huddle_guide.is_empty() and f.huddle_seen, "the first press ends it and still opens the stick")
    f.release(0)
    var cf := ConfigFile.new()
    check(cf.load(settings) == OK and bool(cf.get_value("guide", "huddle", false)), "saved in settings.cfg")
    var again = BattleFlow.new({}, {}, settings, "")
    Slots.open_all(again, TEAM)
    check(again.hud().huddle_guide.is_empty(), "only once")
    # A press on the button ends it and huddles.
    DirAccess.remove_absolute(settings)
    var b = BattleFlow.new({}, {}, settings, "")
    Slots.open_all(b, TEAM)
    check(b.press(b.huddle_center(), 1) == "huddle" and b.hud().huddle_guide.is_empty() and b.sim.huddling(), "pressing the spotlit button huddles")
    # Device back (Esc) during the guide counts as seen too (review V-325).
    DirAccess.remove_absolute(settings)
    var bk = BattleFlow.new({}, {}, settings, "")
    Slots.open_all(bk, TEAM)
    check(bk.back() == "pause" and bk.huddle_seen and bk.huddle_guide < 0, "device back ends the guide for good")
    var bk2 = BattleFlow.new({}, {}, settings, "")
    Slots.open_all(bk2, TEAM)
    check(bk2.hud().huddle_guide.is_empty(), "and it does not come back after device back")
    # It times out.
    DirAccess.remove_absolute(settings)
    var t = BattleFlow.new({}, {}, settings, "")
    Slots.open_all(t, TEAM)
    t.sim.up.on = false
    for i in range(t.sim.ticks(float(t.ui.huddle.guide_sec)) - 1):
        t.step()
    check(not t.hud().huddle_guide.is_empty(), "still up just before guide_sec")
    t.step()
    check(t.hud().huddle_guide.is_empty() and t.huddle_seen, "gone after guide_sec, for good")
    # The real path: not before 1-2 is cleared, at the first battle after.
    DirAccess.remove_absolute(settings)
    var p = BattleFlow.new({}, {}, settings, "")
    win(p, "pine_01")
    p.new_run("pine_02")
    check(not p.huddle_shown() and p.hud().huddle_guide.is_empty(), "1-2 before its first clear: no button, no guide")
    win(p, "pine_02")
    check(p.roster.open_slots == 2, "the first clear of 1-2 opens the second slot")
    p.new_run("pine_03")
    check(p.huddle_shown() and not p.hud().huddle_guide.is_empty() and p.sim.living().size() == 2, "the next battle shows the button and its guide")
    # Never in a trial, never with every feature forced open.
    DirAccess.remove_absolute(settings)
    var tr = BattleFlow.new({}, {}, settings, "")
    tr.new_run("pine_01", TEAM)
    check(tr.huddle_shown() and tr.hud().huddle_guide.is_empty(), "no guide in a trial")
    Unlocks.all_open = true
    var ao = BattleFlow.new({}, {}, settings, "")
    Slots.open_all(ao, TEAM)
    check(ao.hud().huddle_guide.is_empty(), "no guide with Unlocks.all_open")
    Unlocks.all_open = false
    var off: Dictionary = BattleFlow.load_ui()
    off.huddle.guide = false
    var no = BattleFlow.new({}, off, settings, "")
    Slots.open_all(no, TEAM)
    check(no.hud().huddle_guide.is_empty(), "guide false: none")
    DirAccess.remove_absolute(settings)

func win(f, id: String):
    f.new_run(id)
    f.sim.tick_count = 1200
    f.sim._finish("victory", "clear")
    f.step()

# ---- 9. layout ----

func test_layout():
    DirAccess.remove_absolute(settings)
    var f = flow_with()
    var L: Dictionary = f.ui.layout
    var screen := Rect2(0, 0, 720, 1280)
    var others := {"top_bar": BattleFlow.rect(L.top_bar), "pause": BattleFlow.rect(L.pause), "boss_bar": BattleFlow.rect(L.boss_bar),
        "next_wave": BattleFlow.rect(L.next_wave)}
    for side in ["right", "left"]:
        f.set_huddle_side(side)
        var r: Rect2 = f.huddle_rect()
        check(screen.encloses(r) and r.size.x >= 96, "%s: on screen, at least 48 dp across" % side)
        check(1280.0 - r.end.y >= 48.0, "%s: clear of the bottom gesture strip (%.0f px)" % [side, 1280.0 - r.end.y])
        check(r.position.x >= 24.0 and 720.0 - r.end.x >= 24.0, "%s: off the side edge" % side)
        for k in others:
            check(not r.intersects(others[k]), "%s: not over %s" % [side, k])
        # The stick still opens right beside it and anywhere else on the field.
        var beside := Vector2(r.position.x - 10, r.get_center().y) if side == "right" else Vector2(r.end.x + 10, r.get_center().y)
        check(f.press(beside, 4) == "rally", "%s: the stick opens just beside the button" % side)
        f.release(4)
    f.set_huddle_side("right")
    # The guide's bubble: above the button, on screen, not over it.
    var c: Vector2 = f.huddle_center()
    var s := f.huddle_radius() + 12.0
    var by := c.y - s - 30.0 - 68.0
    check(by > float(L.top_bar[3]) and by + 68.0 + 18.0 < c.y - s + 0.5, "the guide bubble sits above the spotlight, under the top band")

# ---- 10. replay ----

func test_replay():
    var f = flow_with()
    f.input.recording = true
    # KES-C-99: the replay below builds its sim from these same opts, so it keeps the run's own seed
    # (setting opts.seed here came after the run's heroes were seeded from its run_id, so a crit roll
    # could differ between the run and its replay now and then).
    var ev: Array = []
    for i in range(700):
        match i:
            20:
                f.press(StickHand.BASE, 0)
                f.move(0, StickHand.BASE + Vector2(60, -40))
            50:
                f.press(f.huddle_center(), 1)
                f.release(1)
            120:
                f.release(0)
            600:
                f.press(f.huddle_center(), 1)
                f.release(1)
        ev.append_array(f.step())
    var log: Array = JSON.parse_string(JSON.stringify(f.input.record_log))
    check(log.filter(func(e): return e.op == "huddle").size() == 2, "both presses are in the log")
    # KES-C-116: the run's own sim class (1-1 is a dungeon now: the same map seed is in the opts).
    var s = f.sim.get_script().new(f.data, f.stage_id, f.sim.opts)
    s.up.on = false
    var inp = RallyInput.new(s, f.layout("field"))
    inp.set_stick(f.ui.stick)
    inp.set_control(f.control)
    var again: Array = []
    var next := 0
    for i in range(700):
        while next < log.size() and int(log[next].tick) <= s.tick_count:
            inp.play_entry(log[next])
            next += 1
        s.step()
        again.append_array(s.drain_events())
    var a: Array = ev.map(func(e): return BattleSim.signature(e))
    var b: Array = again.map(func(e): return BattleSim.signature(e))
    check(a == b and of(ev, "huddle_start").size() == 2, "the replay gives the same events (%d)" % a.size())

# ---- 11. view ----

func key(view, code: int):
    var e := InputEventKey.new()
    e.physical_keycode = code
    e.keycode = code
    e.pressed = true
    view._input(e)

func test_view():
    DirAccess.remove_absolute(settings)
    var view = load("res://scenes/battle.tscn").instantiate()
    view.save_dir = ""
    view.settings_path = settings
    view.manual = true
    root.add_child(view)
    var f = view.flow
    Slots.open_all(f, TEAM)
    f.sim.up.on = false
    await frames(view, 2)
    check(view.huddle_drawn == "ready" and view.huddle_guide_drawn > 0, "ready button and the guide drawn")
    key(view, KEY_SPACE)
    check(f.sim.huddling() and f.hud().huddle_guide.is_empty(), "Space presses 集合 (and ends the guide)")
    await frames(view, 2)
    check(view.huddle_drawn == "active", "集合中 drawn with its white ring")
    var g: int = view.huddle_guide_drawn
    for i in range(150):
        view.tick(1.0 / 60)
    await frames(view, 2)
    check(view.huddle_drawn == "cooldown" and view.huddle_guide_drawn == g, "cooldown drawn, the guide gone")
    key(view, KEY_SPACE)
    check(f.sim.huddle_count == 1, "Space on cooldown does nothing")
    lay_down(f.sim, hero(f.sim, "penny"))
    lay_down(f.sim, hero(f.sim, "nick"))
    await frames(view, 2)
    check(view.huddle_drawn == "alone", "只剩一人 drawn grey")
    f.pause()
    await frames(view, 2)
    check(view.huddle_drawn == "", "not drawn under the pause panel")
    view.free()

func frames(view, n: int):
    for i in range(n):
        view.tick(1.0 / 60)
        view.queue_redraw()
        await process_frame
