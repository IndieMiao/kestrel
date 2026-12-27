extends SceneTree
# KES-C-65 battle feedback (src/ui/battle_view.gd, impact.gd, sfx.gd; data/ui.json warn,
# impact.json hero_hit, sfx.json merge_sec / solo / cue_gain_db):
#   1. timing: in real battles (1-1 mobs, 1-3 and 1-5 boss kits; a squad that walks into the
#      red and one that dodges) every enemy warning resolves (team_damage, enemy_miss or the boss
#      skill event) on its end_tick, the last frame it is on screen shows the countdown full
#      (1.0) and every earlier frame less; it is gone on the frame of the hit
#   2. drawing: no hatching layer, the countdown front draws in both effect modes
#   3. hero hit: the hero hit (only that one) flashes white, then red, then plain; it jolts
#      sideways in whole art pixels in full effects and not in low effects mode
#   4. sound: heroes hit together or close together play one hurt, on its own player, never
#      on the shared voices; across a whole boss battle no two hurts are closer than merge_sec
# Headless (draw command counts, no rendering).
#   godot --headless --path game --script res://tests/c65_feedback.gd
const Sfx = preload("res://src/ui/sfx.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const Slots = preload("res://tests/lib/slots.gd")
const HZ := 60
const NEVER_DODGE := 1000000      # Finger reaction delay longer than any tell: walks into the red
var failures := 0
var checks := 0

func check(ok: bool, what: String):
    checks += 1
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    run.call_deferred()

func run():
    for stage in ["pine_01", "pine_03", "pine_05"]:
        for seen in [NEVER_DODGE, 0]:
            test_timing(stage, seen)
    await test_draw(false)
    await test_draw(true)
    test_hero_hit(false)
    test_hero_hit(true)
    test_sound()
    test_sound_battle()
    print("C65_FEEDBACK failures=%d checks=%d" % [failures, checks])
    quit(1 if failures else 0)

func new_view(low := false):
    var view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.home_at_start = false
    view.save_dir = ""
    view.settings_path = "user://c65_feedback_settings.cfg"
    # KES-C-116: the chapter's stages are dungeons now; this test counts enough warnings in a long
    # fight and a whole boss battle under fixed windows, which a dungeon run (over once its map is
    # cleared, its fights wherever the map puts them) does not give, so the view plays 0.5.0's
    # field (Content.field_stages, the fallback battle.json keeps).
    view.field_stages = true
    root.add_child(view)
    view.flow.set_low_fx(low)
    return view

# A long battle on stage: the full team, no level-up panels, heroes that do not fall.
func battle(view, stage: String):
    var f = view.flow
    f.new_run(stage)
    Slots.open_all(f)
    var s = f.sim
    s.up.xp = -1000000000
    s.goal_cfg.kills = 1000000
    for h in s.heroes:
        h.max_hp = 1000000
        h.hp = 1000000
    return s

const RESOLVES := ["team_damage", "enemy_miss", "boss_slam", "boss_aftershock", "boss_summon", "boss_sweep", "boss_barrage"]

# ---- 1. the countdown ends on the hit ----

func test_timing(stage: String, seen: int):
    var view = new_view()
    var s = battle(view, stage)
    var tag := "%s %s" % [stage, "walk in" if seen == NEVER_DODGE else "dodge"]
    var shown := {}      # attack_id -> {end, last (tick last on screen), p (its progress), early (a 1.0 before the last frame)}
    var resolved := {}   # attack_id -> tick of its first resolving event
    var hits := 0
    var misses := 0
    for i in range(5400):
        if s.outcome != "":
            break
        for w in s.warnings():
            if w.shape == "spawn":
                continue
            var id := str(w.attack_id)
            var p: float = view.warn_progress(w)
            var r: Dictionary = shown.get(id, {"end": int(w.end_tick), "early": false, "first": s.tick_count})
            if r.has("p") and float(r.p) >= 1.0 and int(r.last) < s.tick_count:
                r.early = true
            r.last = s.tick_count
            r.p = p
            shown[id] = r
        Finger.active(s, true, seen)
        view.tick(1.0 / HZ)
        for e in view.last_events:
            if str(e.type) in RESOLVES and e.has("attack_id") and not resolved.has(str(e.attack_id)):
                resolved[str(e.attack_id)] = int(e.tick)
                if str(e.type) == "team_damage":
                    hits += 1
                elif str(e.type) == "enemy_miss":
                    misses += 1
    var n := 0
    var bad: Array = []
    for id in resolved:
        if not shown.has(id):
            continue
        var r: Dictionary = shown[id]
        if int(r.first) == int(r.end):
            continue      # set and resolved within one step (never on screen)
        n += 1
        var ok: bool = int(resolved[id]) == int(r.end) and int(r.last) == int(r.end) - 1 and is_equal_approx(float(r.p), 1.0) and not r.early
        if not ok and bad.size() < 4:
            bad.append("%s end=%d hit=%d last=%d p=%.3f early=%s" % [id, r.end, resolved[id], r.last, r.p, r.early])
        check(ok, "%s: warning %s ends on its hit" % [tag, id])
    check(n >= 8, "%s: enough warnings resolved (%d)" % [tag, n])
    if seen == NEVER_DODGE:
        check(hits > 0, "%s: some warnings hit the squad (%d)" % [tag, hits])
    print("C65 timing %s: %d warnings resolved on their last frame (%d hit, %d missed) %s" % [tag, n, hits, misses,
        "" if bad.is_empty() else str(bad)])
    view.queue_free()

# ---- 2. drawing ----

func test_draw(low: bool):
    var view = new_view(low)
    var s = battle(view, "pine_03")
    var fronts := 0
    var frames := 0
    for i in range(3000):
        if s.outcome != "":
            break
        Finger.active(s, true, NEVER_DODGE)
        view.tick(1.0 / HZ)
        if s.warnings().any(func(w): return w.shape != "spawn" and view.warn_progress(w) > 0.05 and view.warn_progress(w) < 0.95):
            view.queue_redraw()
            await process_frame
            frames += 1
            fronts += view.warn_fronts
            check(not view.layer_log.has("warn_stripes") and view.layer_log.has("danger_fill") and view.layer_log.has("warn_outline"),
                "no hatching layer; wash and outline layers drawn")
            if frames >= 12:
                break
    check(frames >= 12 and fronts >= frames, "%s: the countdown front draws on every warned frame (%d fronts, %d frames)" % [
        "low effects" if low else "full effects", fronts, frames])
    view.queue_free()

# ---- 3. hero hit ----

func test_hero_hit(low: bool):
    var view = new_view(low)
    var s = battle(view, "pine_01")
    var im = view.impact
    var cfg: Dictionary = im.cfg
    var hit := {}
    for i in range(5400):
        Finger.active(s, true, NEVER_DODGE)
        view.tick(1.0 / HZ)
        var got: Array = view.last_events.filter(func(e): return str(e.type) == "team_damage" and int(e.damage) > 0)
        if not got.is_empty():
            hit = got[0]
            break
    var tag := "low effects" if low else "full effects"
    check(not hit.is_empty(), "%s: a hero is hit" % tag)
    if hit.is_empty():
        view.queue_free()
        return
    var id := str(hit.hero)
    var struck := {}
    for e in view.last_events:
        if str(e.type) == "team_damage":
            struck[str(e.hero)] = true
    var others: Array = s.heroes.map(func(h): return str(h.stats.id)).filter(func(x): return not struck.has(x))
    var now: int = view.fx_now()
    var w := float(cfg.flash.white_mod)
    check(view.impact.hero_mod(id, now) == Color(w, w, w), "%s: the hero hit flashes white" % tag)
    check(others.all(func(x): return im.hero_mod(x, now) == Color.WHITE), "%s: the heroes not hit do not flash" % tag)
    var j: Vector2 = im.hero_jolt(id, now, view.flow.low_fx)
    var px := int(view.art.scale)
    if low:
        check(j == Vector2.ZERO, "low effects: no jolt")
    else:
        check(j.y == 0 and absi(int(j.x)) == int(cfg.hero_hit.jolt_art_px) * px, "the hero jolts %d art px sideways (%s)" % [cfg.hero_hit.jolt_art_px, j])
    var white_t := ceili(float(cfg.hero_hit.white_sec) * HZ)
    var tint_t := ceili(float(cfg.hero_hit.tint_sec) * HZ)
    var m := Color(float(cfg.flash.team_mod[0]), float(cfg.flash.team_mod[1]), float(cfg.flash.team_mod[2]))
    check(im.hero_mod(id, now + white_t) == m, "%s: then red" % tag)
    check(im.hero_mod(id, now + tint_t) == Color.WHITE, "%s: then plain again" % tag)
    var sides := {}
    for k in range(ceili(float(cfg.hero_hit.jolt_sec) * HZ)):
        var jj: Vector2 = im.hero_jolt(id, now + k, view.flow.low_fx)
        check(int(jj.x) % px == 0, "%s: jolt in whole art pixels" % tag)
        sides[signi(int(jj.x))] = true
    if not low:
        check(sides.has(1) and sides.has(-1), "the jolt flips side")
    check(im.hero_jolt(id, now + ceili(float(cfg.hero_hit.jolt_sec) * HZ) + 1, view.flow.low_fx) == Vector2.ZERO, "%s: the jolt stops" % tag)
    view.queue_free()

# ---- 4. sound ----

func ev(type: String, tick: int, hero := "") -> Dictionary:
    return {"type": type, "tick": tick, "hero": hero, "damage": 5}

func test_sound():
    var s = Sfx.new()
    var w: int = s.merge_ticks("hurt")
    check(w > 0 and s.is_solo("hurt") and s.gain_db("hurt") > 0.0, "hurt merges (%d ticks), plays solo, a little louder" % w)
    check(s.cues([ev("team_damage", 100, "bruno"), ev("team_damage", 100, "penny"), ev("team_damage", 100, "nick"),
        ev("team_damage", 100, "astra")]) == ["hurt"], "four heroes hit on one tick: one hurt")
    check(s.cues([ev("team_damage", 100 + w - 1, "penny")]).is_empty(), "another hero hit inside the window: merged")
    check(s.cues([ev("team_damage", 100 + w, "penny")]) == ["hurt"], "after the window: hurt again")
    # KES-C-69: a batch lists its cues by priority (hurt before hit).
    var both: Array = s.cues([ev("damage", 300), ev("team_damage", 300, "bruno")])
    both.sort()
    check(both == ["hit", "hurt"], "a hit and a hurt on one tick both play")
    # The view: hurt on its own player, restarted, never on the shared voices.
    var view = new_view()
    check(view.solo_voices.has("hurt") and view.solo_voices.hurt is AudioStreamPlayer, "hurt has its own player")
    var hurt: AudioStream = view.sfx.stream("hurt")
    for k in range(3):
        view._cue([], ["hurt", "hit"])
    check(view.solo_voices.hurt.stream == hurt, "hurt plays on its player")
    check(view.voices.all(func(v): return v.stream != hurt), "no shared voice holds a hurt (no stacking)")
    var base := float(view.sfx.cfg.volume_db) + (float(view.sfx.cfg.get("clip_volume_db", 0)) if hurt is AudioStreamMP3 else 0.0)
    check(is_equal_approx(view.solo_voices.hurt.volume_db, base + view.sfx.gain_db("hurt")), "hurt volume = voice volume + clip trim + its gain")
    view.queue_free()

func test_sound_battle():
    var view = new_view()
    var s = battle(view, "pine_03")
    var hurt_ticks: Array = []
    var team_ticks := {}
    for i in range(5400):
        if s.outcome != "":
            break
        Finger.active(s, true, NEVER_DODGE)
        view.tick(1.0 / HZ)
        for e in view.last_events:
            if str(e.type) == "team_damage":
                team_ticks[int(e.tick)] = int(team_ticks.get(int(e.tick), 0)) + 1
    for p in view.sfx.played:
        if p[1] == "hurt":
            hurt_ticks.append(int(p[0]))
    var w: int = view.sfx.merge_ticks("hurt")
    var gap := 1000000
    for k in range(1, hurt_ticks.size()):
        gap = mini(gap, hurt_ticks[k] - hurt_ticks[k - 1])
    var multi: int = team_ticks.values().filter(func(c): return c > 1).size()
    check(hurt_ticks.size() > 3, "1-3: hurts play (%d)" % hurt_ticks.size())
    check(multi > 0, "1-3: some ticks hit several heroes at once (%d)" % multi)
    check(gap >= w, "1-3: no two hurts closer than the merge window (closest %d ticks, window %d)" % [gap, w])
    print("C65 sound 1-3: %d hero hits on %d ticks (%d with several heroes), %d hurt cues, closest %d ticks" % [
        team_ticks.values().reduce(func(a, b): return a + b, 0), team_ticks.size(), multi, hurt_ticks.size(), gap])
    view.queue_free()
