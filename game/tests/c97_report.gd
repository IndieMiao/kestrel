extends SceneTree
# engine-tests: skip report tool: same-seed fingerprints of every enemy attack for docs/plans/C-97.md (long)
# KES-C-97 before / after check: the enemy attacks now come from the skill and buff tables, and
# with the same scripted fingers and seeds every run must play out exactly as before. Plays the
# five field stages (team on reaching the stage, the full three-hero team and Astra leading Bruno
# and Penny; level-ups in card order) and the K03-K05b timed-wave fixtures (tests/fixtures/
# wave_stages.json: the walking K05b ogre with its rivet trial and aftershock), each with several
# fingers and seeds, and prints one
# C97_RUN line per run: outcome, ticks, HP left, kills, and an md5 over every warning, wind-up,
# bolt, hit on a hero, down, trial, stun, boss skill, phase and haste step (tick, attacker,
# attack, end tick, damage, hero) and every hit on an enemy (tick, target, amount). Only
# fields that existed before KES-C-97 go into the hash. Run it on the base commit and on this
# branch and diff the two outputs (docs/plans/C-97.md):
#   "$GODOT_BIN" --headless --path game --script res://tests/c97_report.gd > after.txt
# Scripted fingers do not stand for a real hand.
const BattleSim = preload("res://src/battle/battle_sim.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const WaveContent = preload("res://tests/lib/wave_content.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const STAGES := ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]
const MAX_TICKS := 9000
const ASTRA := {"lead": "astra", "aids": ["bruno", "penny"]}     # the fourth hero leads
const KEYS := ["target", "attack_id", "end_tick", "damage", "absorbed", "hero", "shape", "skill", "result", "level", "phase",
    "amount", "unit", "kind", "hp", "radius", "volley"]

func _initialize():
    Unlocks.all_open = true
    var full: Dictionary = BattleSim.new().data.follow.team
    for id in STAGES:
        for team_name in ["stage", "full", "astra"]:
            var team: Dictionary = Play.stage_team(id) if team_name == "stage" else (full if team_name == "full" else ASTRA)
            for style in ["active0", "active18", "casual", "random", "park"]:
                for sd in [1, 2, 3]:
                    run({}, id, team, team_name, style, sd)
    var wc := WaveContent.load_all()
    for st in wc.battle.stages:
        for style in ["active0", "casual", "park"]:
            for sd in [1, 2]:
                run(wc, str(st.id), wc.follow.team, "waves", style, sd)
    print("C97_REPORT done")
    quit(0)

func run(content: Dictionary, stage: String, team: Dictionary, team_name: String, style: String, sd: int):
    var s = BattleSim.new(content, stage, {"seed": sd, "team": team})
    var rng := RandomNumberGenerator.new()
    rng.seed = hash("c97:%s:%s:%d" % [stage, style, sd])
    var next := 0
    var ctx := HashingContext.new()
    ctx.start(HashingContext.HASH_MD5)
    var n := 0
    var taken := 0
    while s.outcome == "" and s.tick_count < MAX_TICKS:
        LevelUp.sim(s, [])
        match style:
            "active0":
                Finger.active(s, false, 0)
            "active18":
                Finger.active(s, false, 18)
            "park":
                if s.tick_count == 0:
                    s.set_goal(Vector2(360, 690))
                elif s.center.distance_to(Vector2(360, 690)) < 2.0:
                    s.release()
            "casual":
                if s.tick_count >= next:
                    var best = null
                    var bd := INF
                    for m in s.mobs:
                        if m.hp > 0 and m.p.distance_to(s.center) < bd:
                            best = m
                            bd = m.p.distance_to(s.center)
                    if best != null:
                        s.set_goal(best.p + (s.center - best.p).normalized() * 60)
                    next = s.tick_count + rng.randi_range(36, 72)
            "random":
                if s.tick_count >= next:
                    s.set_goal(Vector2(rng.randf_range(130, 590), rng.randf_range(250, 1250)))
                    next = s.tick_count + rng.randi_range(24, 54)
        if s.choice_pending:
            s.choose("regroup")
        s.step()
        for e in s.drain_events():
            var t := str(e.type)
            if not (t in ["warn", "mob_basic", "mob_basic_miss", "mob_bolt", "team_damage", "hero_down", "enemy_miss", "trial_start",
                    "trial_end", "rivet_break", "stun", "stun_end", "boss_phase", "boss_haste", "boss_cancel", "interrupt", "damage",
                    "kill", "spawn", "boss_move", "cover_up", "cover_break"] or t.begins_with("boss_")):
                continue
            var row := [int(e.tick), t]
            for k in KEYS:
                if e.has(k):
                    row.append("%s=%s" % [k, str(e[k])])
            ctx.update(str(row).to_utf8_buffer())
            n += 1
            if t == "team_damage":
                taken += int(e.damage) + int(e.get("absorbed", 0))
    var r: Dictionary = s.result()
    print("C97_RUN %s %s %s seed=%d outcome=%s ticks=%d hp=%d/%d kills=%d taken=%d events=%d md5=%s" % [stage, team_name, style, sd,
        r.outcome, s.tick_count, int(r.hp), int(s.max_hp), int(r.kills), taken, n, ctx.finish().hex_encode()])
