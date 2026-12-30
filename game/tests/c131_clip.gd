extends SceneTree
# engine-tests: skip KES-C-131 evidence clip and screenshots of the four new enemies (needs a display; tools/record_c131.py records it)
# KES-C-131 the four new enemies in the game (scenes/battle.tscn, each on a stage it belongs to, the
# team a player has on reaching it), one scene each, then the codex:
#   萨满 1-2    the shaman behind two goblins wards them: the green ring, a shield bubble and rage
#               flames on each, "护盾 · 狂怒";
#   炸药 1-1    the bomber runs at the squad, its red circle on its own feet, the blast: the heroes in it
#               and the two goblins next to them lose HP;
#   蜘蛛 1-4    the spider's dashed aim line to a circle on a hero, the web: that hero stays (定身) while
#               the rally point moves on, then walks again;
#   骸骨 1-3    the skeleton falls into a bone pile with its ring filling, stands up again, falls again;
#               the squad's area skills on piles break them (碎骨) when they land on one;
#   图鉴        the codex with the four new entries met.
# Test set-up (said on the title and in the strip): the stage's own map and squad, its enemies taken off
# and the scene's put in front of the squad; the bomber's HP raised (200) so it reaches the squad; the
# squad stands (no stick) unless the strip says it moves; the kill XP (KES-C-129) is off. Title card and strip say "非实体屏幕";
# the sound is not recorded.
#   godot --path game --resolution 720x1280 --script res://tests/c131_clip.gd -- --shots <dir>
#   python3 tools/record_c131.py   (the mp4; --screen gamescope on a machine without Xvfb)
const Unlocks = preload("res://src/meta/unlocks.gd")
const Profile = preload("res://src/meta/profile.gd")
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")
const MobKits = preload("res://src/battle/mob_kits.gd")
const HeroPath = preload("res://tests/lib/hero_path.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const SETTINGS := "user://c131_clip_settings.cfg"
const HZ := 60
const STRIP := Rect2(0, 1244, 720, 36)
var failures := 0
var view
var flow
var fps := 30
var commit := "unknown"
var machine := "unknown"
var screen := "虚拟屏幕"
var shots := ""
var overlay: Node2D
var caption := ""
var title := true
var frames := 0
var facts := {"wards": 0, "blasts": 0, "blast_mob_hits": 0, "roots": 0, "piles": 0, "rises": 0, "shatters": 0, "shots": []}
var _tick := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Unlocks.all_open = true
    var args := OS.get_cmdline_user_args()
    for k in range(0, args.size()):
        match args[k]:
            "--fps": fps = int(args[k + 1])
            "--commit": commit = args[k + 1]
            "--machine": machine = args[k + 1]
            "--screen": screen = args[k + 1]
            "--shots": shots = args[k + 1]
    check(fps > 0 and HZ % fps == 0, "--fps divides %d" % HZ)
    run.call_deferred()

func run():
    view = load("res://scenes/battle.tscn").instantiate()
    view.save_dir = ""
    DirAccess.remove_absolute(SETTINGS)
    view.settings_path = SETTINGS
    view.manual = true
    view.home_at_start = false
    root.add_child(view)
    flow = view.flow
    var layer := CanvasLayer.new()
    layer.layer = 100
    root.add_child(layer)
    overlay = Node2D.new()
    overlay.draw.connect(_draw_overlay)
    layer.add_child(overlay)
    if shots != "":
        DirAccess.make_dir_recursive_absolute(shots)
    print("CLIP start fps=%d commit=%s machine=%s movie=%s adapter=%s shots=%s" % [fps, commit, machine,
        Engine.get_write_movie_path(), RenderingServer.get_video_adapter_name(), shots])
    flow.open_home()
    await hold(3.0)
    title = false
    await shaman()
    await bomber()
    await spider()
    await skeleton()
    await codex()
    print("CLIP_RUN seconds=%.1f frames=%d wards=%d blasts=%d blast_mob_hits=%d roots=%d piles=%d rises=%d shatters=%d shots=%s" % [
        float(frames) / fps, frames, facts.wards, facts.blasts, facts.blast_mob_hits, facts.roots, facts.piles, facts.rises, facts.shatters,
        ",".join(facts.shots)])
    check(facts.wards > 0 and facts.blasts > 0 and facts.blast_mob_hits > 0 and facts.roots > 0 and facts.piles > 0 and facts.rises > 0,
        "every mechanic on screen")
    DirAccess.remove_absolute(SETTINGS)
    view.queue_free()
    await create_timer(0.1).timeout
    print("C131_CLIP failures=", failures)
    quit(1 if failures else 0)

# ---- scenes ----

func stage(id: String):
    var lv: Dictionary = HeroPath.levels(flow.data)[id]
    for h in lv:
        flow.profile.heroes.owned[h] = HeroPath.spend(flow.data, str(h), int(lv[h])).heroes.owned[h]
    var team: Dictionary = Play.stage_team(id, flow.data)
    flow.profile.team_slots = 1 + team.aids.filter(func(x): return x != null).size()
    flow._roster_from_profile()
    flow.roster.set_team(team)
    flow.profile = Profile.with_team(flow.profile, flow.roster.team)
    # 1-1 counted as cleared: its first-run drag guide stays off the shots.
    flow.profile.stages["pine_01"] = {"stars": {"clear": true, "hp": false, "time": false}, "first": true}
    flow.next_seed = 1
    flow.new_run(id)
    flow.sim.opts["seed"] = 1
    flow.sim.reset()
    view.tick(1.0 / HZ)
    var s = flow.sim
    # KES-C-129's kill XP counts against the map's enemies; with the scene's few it would level the
    # heroes up on every kill, so it is off here (test set-up, not what a run gives).
    s.hx["on"] = false
    # One idle goblin far off (the map's farthest enemy) keeps the run going between the scene's enemies.
    var keep: Dictionary = s.mobs[0]
    for m in s.mobs:
        if m.p.distance_to(s.center) > keep.p.distance_to(s.center):
            keep = m
    s.mobs.clear()
    var k: Dictionary = s._make_enemy("goblin", keep.p, -1)
    s._ai_init(k, -1)
    k.hp = 9999.0
    s.mobs.append(k)
    s.drain_events()

func put(uid: String, off: Vector2, hp := -1.0) -> Dictionary:
    var s = flow.sim
    var p := DungeonGen.resolve(s.map, s.center + off, float(s.ai.mob_radius))
    var m: Dictionary = s._make_enemy(uid, p, -1)
    s._ai_init(m, -1)
    if hp > 0:
        m.hp = hp
        m.max_hp = hp
    s.mobs.append(m)
    s.emit("spawn", {"target": m.id, "unit": m.unit, "wave": -1, "pos": m.p})
    s.total_mobs = s.mobs.size()
    return m

func alert_all():
    for m in flow.sim.mobs:
        if float(m.hp) < 9000.0:
            m.ai = "chase"

# Plays until want(events of the tick) or sec seconds; returns the event that matched or {}.
func until(want: Callable, sec: float) -> Dictionary:
    for i in range(roundi(sec * HZ)):
        if flow.sim.outcome != "":
            return {}
        view.tick(1.0 / HZ)
        for e in view.last_events:
            _count(e)
            if want.call(e):
                await sync_frame()
                return e
        _tick += 1
        if _tick % (HZ / fps) == 0:
            await frame()
    return {}

func _count(e: Dictionary):
    match str(e.type):
        "mob_ward": facts.wards += 1
        "hero_rooted": facts.roots += 1
        "bone_pile": facts.piles += 1
        "bone_rise": facts.rises += 1
        "bone_shatter": facts.shatters += 1
        "blast":
            if str(e.get("kind", "")) == "bomber_blast":
                facts.blasts += 1
                facts.blast_mob_hits += int(e.get("mobs", 0))

func play(sec: float):
    await until(func(_e): return false, sec)

func sync_frame():
    _tick += 1
    await frame()

func shaman():
    caption = "哥布林萨满（1-2）：测试设置，萨满和两只哥布林摆在小队前方"
    stage("pine_02")
    put("shaman", Vector2(0, -360))
    put("goblin", Vector2(-80, -250))
    put("goblin", Vector2(80, -250))
    alert_all()
    var e := await until(func(x): return str(x.type) == "mob_ward", 8.0)
    check(not e.is_empty(), "the shaman warded")
    caption = "萨满给身边同伴加护盾（蓝圈）和狂怒（头顶火苗）"
    await play(0.4)
    await shot("c131-shaman-ward")
    await play(1.2)
    await shot("c131-shaman-marks")
    await play(3.0)

func bomber():
    caption = "炸药哥布林（1-1）：测试设置，血量调高到 200，两只盾兵在小队旁边"
    stage("pine_01")
    put("guard", Vector2(-60, -90))
    put("guard", Vector2(60, -90))
    put("bomber", Vector2(0, -430), 200.0).ai = "chase"
    var e := await until(func(x): return str(x.type) == "warn" and str(x.get("unit", "")) == "bomber", 8.0)
    check(not e.is_empty(), "the bomber lit its circle")
    caption = "贴近后脚下亮红圈，1 秒后自爆"
    await play(0.6)
    await shot("c131-bomber-circle")
    var b := await until(func(x): return str(x.type) == "blast" and str(x.get("kind", "")) == "bomber_blast", 2.0)
    check(not b.is_empty(), "the bomber blew up")
    caption = "爆炸炸到英雄，也炸到旁边的怪（%d 只）" % int(b.get("mobs", 0))
    await play(0.15)
    await shot("c131-bomber-blast")
    await play(3.0)

func spider():
    caption = "结网蜘蛛（1-4）：测试设置，蜘蛛摆在小队前方"
    stage("pine_04")
    put("spider", Vector2(-40, -330))
    alert_all()
    var e := await until(func(x): return str(x.type) == "warn" and str(x.get("unit", "")) == "spider", 8.0)
    check(not e.is_empty(), "the spider aimed")
    caption = "先画瞄准线（虚线），再朝落点吐网"
    await play(0.5)
    await shot("c131-spider-aim")
    var r := await until(func(x): return str(x.type) == "hero_rooted", 3.0)
    check(not r.is_empty(), "the web rooted a hero")
    caption = "被网粘住的英雄定身 1.5 秒；集结点往右移，它留在原地"
    flow.sim.set_drive(Vector2(1, 0))
    await play(0.5)
    await shot("c131-spider-web")
    await play(1.2)
    flow.sim.set_drive(Vector2.ZERO)
    caption = "定身结束，跟上队伍"
    await play(2.5)

func skeleton():
    caption = "骸骨兵（1-3）：测试设置，一只骸骨兵摆在小队前方"
    stage("pine_03")
    var sk := put("skeleton", Vector2(0, -230))
    alert_all()
    var e := await until(func(x): return str(x.type) == "bone_pile", 15.0)
    check(not e.is_empty(), "a skeleton fell into a pile")
    caption = "打倒后变成骨堆（白圈是站起来的倒计时）；小队后撤，不碰骨堆"
    flow.sim.set_drive(Vector2(0, 1))
    await play(0.7)
    flow.sim.set_drive(Vector2.ZERO)
    await play(1.0)
    await shot("c131-skeleton-pile")
    var r := await until(func(x): return str(x.type) == "bone_rise", 6.0)
    check(not r.is_empty(), "the pile stood again")
    caption = "5 秒后站起来，再打倒一次就彻底倒下"
    await play(0.25)
    await shot("c131-skeleton-rise")
    await until(func(x): return str(x.type) == "kill" and int(x.get("target", -1)) == sk.id, 10.0)
    caption = "测试设置：再摆两只；骨堆挨了范围技能就碎掉（碎骨）"
    put("skeleton", Vector2(-60, -200))
    put("skeleton", Vector2(60, -200))
    alert_all()
    var b := await until(func(x): return str(x.type) == "bone_shatter", 12.0)
    check(not b.is_empty(), "a pile broke under an area hit")
    await play(0.1)
    await shot("c131-skeleton-shatter")
    await play(2.5)

func codex():
    caption = "图鉴：四种新怪遇到后解锁"
    flow.sim._finish("defeat", "quit")
    flow.step()
    for u in ["shaman", "bomber", "spider", "skeleton"]:
        flow.profile.bestiary[u] = 1
    flow.open_home()
    flow.open_codex()
    for u in ["shaman", "bomber", "spider", "skeleton"]:
        flow.beast_sel = u
        await hold(1.6)
        await shot("c131-codex-" + u)

# ---- frames ----

func frame():
    overlay.queue_redraw()
    await process_frame
    frames += 1

func hold(sec: float):
    for k in range(roundi(sec * fps)):
        view.tick(1.0 / fps)
        await frame()

func shot(name: String):
    if shots == "":
        return
    view.queue_redraw()
    overlay.queue_redraw()
    await process_frame
    await process_frame
    var img: Image = root.get_texture().get_image()
    img.save_png(shots.path_join(name + ".png"))
    facts.shots.append(name)
    print("CLIP_SHOT %s stage=%s overlay=%s caption=%s" % [name, flow.stage_id, flow.overlay, caption])

func _draw_overlay():
    var font: Font = view.font
    if title:
        overlay.draw_rect(Rect2(0, 0, 720, 1280), Color(0.03, 0.06, 0.1))
        var lines := [["红隼 · 四种新小怪", 34, Color.WHITE], ["KES-C-131", 30, Color("9fb4c8")], ["非实体屏幕", 64, Color("ffd166")],
            [screen, 28, Color.WHITE], [RenderingServer.get_video_adapter_name(), 22, Color("9fb4c8")],
            ["提交 " + commit, 26, Color.WHITE], ["录制机器 " + machine, 26, Color.WHITE],
            ["萨满、炸药哥布林、结网蜘蛛、骸骨兵", 28, Color.WHITE],
            ["测试设置：各关自己的地图和小队，怪摆在小队前方", 24, Color.WHITE],
            ["录屏无声音", 24, Color("9fb4c8")]]
        var y := 330.0
        for i in range(lines.size()):
            var l: Array = lines[i]
            var k := fit_size(font, str(l[0]), int(l[1]), 680.0)
            overlay.draw_string(font, Vector2(20, y), l[0], HORIZONTAL_ALIGNMENT_CENTER, 680, k, l[2])
            var nxt: int = int(lines[i + 1][1]) if i + 1 < lines.size() else 0
            y += float(l[1]) * 0.35 + float(nxt) * 1.05 + 16.0
        return
    overlay.draw_rect(STRIP, Color(0, 0, 0, 0.6))
    overlay.draw_string(font, STRIP.position + Vector2(14, 26), "非实体屏幕", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color("ffd166"))
    overlay.draw_string(font, STRIP.position + Vector2(150, 26), caption, HORIZONTAL_ALIGNMENT_RIGHT, 556, fit_size(font, caption, 20, 556.0))

static func fit_size(font: Font, s: String, size: int, width: float) -> int:
    var k := size
    while k > 10 and font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, k).x > width:
        k -= 1
    return k
