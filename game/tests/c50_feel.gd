extends SceneTree
# KES-C-50 evidence tool (not in check.py): close-ups of each hit-feel tier and a clip for
# Movie Maker, on a (virtual) display. Runs on this tree and on the 0.2.0 tree (git archive of
# the baseline with this file copied in), so the same scenes give before / after pictures.
#   <display> godot --path game --resolution 720x1280 --script res://tests/c50_feel.gd -- \
#     --sheet <out dir> [--low]
#   <display> godot --path game --resolution 720x1280 --script res://tests/c50_feel.gd -- \
#     --clip <frames dir> [--low]
#   (--clip saves every drawn frame of the viewport as <frames dir>/%05d.png, 720x1280 at 60
#   frames a second of game time: ffmpeg -framerate 60 -i %05d.png ... makes the video. Movie
#   Maker records the window, which a virtual screen may size smaller.)
# Display used for KES-C-50: gamescope --backend headless (a virtual screen, no physical
# output) with LIBGL_ALWAYS_SOFTWARE=1 (Mesa llvmpipe software GL).
# Scenes: 1-2 with the crit upgrade maxed and a few lightly armoured enemies (hit, heavy,
# crit, kill, guard kill), then 1-3 until the boss's first skill lands, the boss pushed to
# its next phase, and its death. --sheet writes <tier>.png: three crops (300x300 around the
# event, 1, 4 and 10 frames after it) side by side. The view ticks once per drawn frame with
# the game's hitstop on (as in play; held frames draw too).
const Finger = preload("res://tests/lib/scripted_finger.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const Upgrades = preload("res://src/battle/upgrades.gd")
const Ground = preload("res://src/battle/ground.gd")
const HZ := 60.0
const CROP := 300
const AFTER := [1, 4, 10]
const TIERS := ["hit", "heavy", "crit", "kill", "kill_big", "blast", "boss_land", "boss_phase", "boss_death"]
const HEAVY_TAGS := ["shield", "hammer", "bounce_bomb", "barrel", "stick_bomb", "fuse", "overkill"]
var view
var f
var out := ""
var sheet := false
var failures := 0
var frame := 0
var pending: Array = []      # {tier, at (screen), frame, shots: {k: Image}}
var done := {}               # tier -> true once its crops are saved
var new_tree := false
var seen := {}               # tier -> first tick seen
var frames_dir := ""         # --clip: every drawn frame goes here

func _initialize():
    run.call_deferred()

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func tier_of(e: Dictionary) -> String:
    match str(e.type):
        "damage":
            if bool(e.get("crit", false)):
                return "crit"
            if bool(e.get("back", false)) or bool(e.get("broke", false)) or HEAVY_TAGS.any(func(h): return str(e.tag).begins_with(h)):
                return "heavy"
            if e.tag == "normal":
                return "hit"
        "kill":
            return "kill_big" if str(e.get("unit", "")) in ["guard", "ogre"] else "kill"
        "blast":
            return "blast"
        "boss_slam", "boss_aftershock", "boss_summon", "boss_sweep", "boss_barrage":
            return "boss_land"
        "boss_phase":
            return "boss_phase"
        "boss_death":
            return "boss_death"
    return ""

func where(e: Dictionary, last_pos: Dictionary) -> Vector2:
    var p = null
    match str(e.type):
        "damage":
            p = e.impact
        "kill":
            p = last_pos.get(e.target)
        "blast", "boss_death":
            p = e.pos
        "boss_phase":
            var m = f.sim.find_mob(e.target)
            p = m.p if m != null else null
        _:
            if e.has("parts") and not e.parts.is_empty():
                var part: Dictionary = e.parts[0]
                p = part.center if part.has("center") else part.from.lerp(part.to, 0.5)
    if p == null:
        return Vector2(-1, -1)
    return Ground.to_screen(f.sim.cfg, p) + Vector2(0, -30)

# One drawn frame: tick the view once (the game path, hitstop included), note new tiers.
func step():
    var last: Dictionary = view.fx.last_pos.duplicate()
    var ev: Array = []
    if new_tree:
        view.tick(1.0 / HZ)
        ev = view.last_events
    else:
        # 0.2.0 tree: no last_events; the same steps its tick() took.
        ev = f.advance(1.0 / HZ)
        view.pfx.consume(f.sim, ev, view.fx.last_pos)
        view.fx.consume(f.sim, ev)
        view.sprites.observe(f.sim, ev, 1.0 / HZ)
        view.mob_sprites.observe(f.sim, ev)
    for e in ev:
        var t0 := tier_of(e)
        if t0 != "" and not seen.has(t0):
            seen[t0] = f.sim.tick_count
    if sheet:
        for e in ev:
            var t := tier_of(e)
            if t == "" or done.has(t) or pending.any(func(x): return x.tier == t):
                continue
            var at := where(e, last)
            if at.x < 0:
                continue
            pending.append({"tier": t, "at": at, "frame": frame, "shots": {}})
            print("C50_FEEL event ", t, " tick=", f.sim.tick_count, " at=", at)
    frame += 1
    await process_frame
    if frames_dir != "":
        root.get_texture().get_image().save_png(frames_dir.path_join("%05d.png" % frame))
    if sheet:
        await capture()

func capture():
    if pending.is_empty():
        return
    var img: Image = null
    for x in pending.duplicate():
        var k: int = frame - int(x.frame)
        if not AFTER.has(k):
            continue
        if img == null:
            img = root.get_texture().get_image()
        var r := Rect2i(Vector2i(clampi(int(x.at.x) - CROP / 2, 0, 720 - CROP), clampi(int(x.at.y) - CROP / 2, 0, 1280 - CROP)),
            Vector2i(CROP, CROP))
        x.shots[k] = img.get_region(r)
        if x.shots.size() == AFTER.size():
            var s := Image.create(CROP * AFTER.size() + 2 * (AFTER.size() - 1), CROP, false, img.get_format())
            s.fill(Color(0.08, 0.05, 0.11))
            for i in range(AFTER.size()):
                s.blit_rect(x.shots[AFTER[i]], Rect2i(Vector2i.ZERO, Vector2i(CROP, CROP)), Vector2i(i * (CROP + 2), 0))
            s.save_png(out.path_join(str(x.tier) + ".png"))
            done[x.tier] = true
            pending.erase(x)
            print("C50_FEEL saved ", x.tier)

func play(n: int):
    for i in range(n):
        LevelUp.flow(f)
        Finger.active(f.sim)
        await step()

func run():
    var args := OS.get_cmdline_user_args()
    if DisplayServer.get_name() == "headless":
        printerr("needs a display: -- --sheet <out dir> | --clip [--low]")
        quit(2)
        return
    var i := args.find("--sheet")
    sheet = i >= 0
    if sheet:
        out = args[i + 1]
        DirAccess.make_dir_recursive_absolute(out)
    var c := args.find("--clip")
    if c >= 0 and c + 1 < args.size() and not args[c + 1].begins_with("--"):
        frames_dir = args[c + 1]
        DirAccess.make_dir_recursive_absolute(frames_dir)
    view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.home_at_start = false   # KES-C-48: straight into a battle
    view.save_dir = ""
    view.settings_path = "user://c50_feel_settings.cfg"
    root.add_child(view)
    new_tree = "last_events" in view
    if new_tree:
        view.hitstop_on = true
    f = view.flow
    f.set_low_fx(args.has("--low"))
    print("C50_FEEL tree=", "new" if new_tree else "0.2.0", " low_fx=", f.low_fx, " adapter=", RenderingServer.get_video_adapter_name())
    # 1-2 with crits: normal hits, skills, crits and kills on lightly armoured enemies.
    f.new_run("pine_02")
    var s = f.sim
    s.up.xp = -1000000000
    Upgrades.grant(s, "crit", Upgrades.max_level(s))
    s.max_hp = 1000000
    s.team_hp = s.max_hp
    for k in range(900):
        if done.has("hit") and done.has("heavy") and done.has("crit") and done.has("kill") and done.has("kill_big") and done.has("blast") and pending.is_empty():
            break
        await play(1)
        if f.overlay == "result":
            break
    if not sheet:
        await play(60)
    # 1-3: the first boss skill landing, its next phase and its death.
    f.new_run("pine_03")
    s = f.sim
    s.max_hp = 1000000
    s.team_hp = s.max_hp
    for k in range(2400):
        await play(1)
        if done.has("boss_land") and pending.is_empty() or (not sheet and seen.has("boss_land")):
            break
    if not sheet:
        await play(90)
    var boss = null
    for m in s.mobs:
        if m.has("phase"):
            boss = m
    if boss != null:
        # Next phase: just above its threshold, the squad's next hits cross it.
        var ph: Array = s.kit.phases
        var next := int(boss.phase) + 1
        if next < ph.size():
            boss.hp = int(float(boss.max_hp) * float(ph[next].below)) + 1
        for k in range(600):
            await play(1)
            if done.has("boss_phase") and pending.is_empty() or (not sheet and int(boss.phase) >= next and k > 90):
                break
        if s.find_mob(boss.id) != null:
            boss.hp = 1
        for k in range(600):
            await play(1)
            if done.has("boss_death") and pending.is_empty() or (not sheet and not s.boss_death.is_empty() and k > 150):
                break
    if sheet:
        for t in TIERS:
            check(done.has(t), "%s close-up saved" % t)
    if new_tree:
        print("C50_FEEL stops=%d stopped_sec=%.2f held_frames=%d shakes=%d particles=%d tiers=%s" % [view.impact.stops,
            view.impact.stopped_sec, view.held_frames, view.impact.shakes, view.impact.sparks.spawned, view.impact.tiers])
    print("C50_FEEL frames=", frame, " failures=", failures)
    quit(1 if failures else 0)
