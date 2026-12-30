extends SceneTree
# engine-tests: skip KES-C-140 evidence clip and screenshots (needs a display; tools/record_c140.py records it; "-- --dry" walks it headless)
# KES-C-140 (design KES-C-134 v2 section 5, plan R-A) in the game (scenes/battle.tscn), one clip:
#   精英掉落  1-2, the team a player has on reaching it, an in-memory profile whose heroes wear nothing in
#            most slots: the squad fights the first elite; at its death its item lands on the ground and
#            glows; the squad walks over it: the float text names the item and, better for a fielded
#            hero, "▲name" in green after it (the battle goes on).
#   局内提示  a second item laid on the ground (test set-up, said in the strip) for the lead's empty head:
#            picked up, "▲name".
#   结算      the run won (test set-up: the rest of the map is not played), the chest opened, 本局拾取
#            with the elite's item, the row "▲ n 件比身上好 · 全部换上"; 全部换上 pressed: the row says
#            what it put on.
#   首通      1-4's first clear (a slot opens, 新功能): 全部换上 beside the chest's card.
# Title card and strip say "非实体屏幕"; the sound is not recorded. Screenshots in the same run (--shots).
#   godot --path game --resolution 720x1280 --script res://tests/c140_clip.gd -- --shots <dir>
#   godot --headless --path game --script res://tests/c140_clip.gd -- --dry     (the same steps, nothing saved)
#   python3 tools/record_c140.py   (the mp4 and the PNGs; Linux with Xvfb)
const Unlocks = preload("res://src/meta/unlocks.gd")
const Profile = preload("res://src/meta/profile.gd")
const Gear = preload("res://src/meta/gear.gd")
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")
const HeroPath = preload("res://tests/lib/hero_path.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const SETTINGS := "user://c140_clip_settings.cfg"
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
var dry := false
var overlay: Node2D
var caption := ""
var title := true
var frames := 0
var facts := {"forced": false, "elite_drops": 0, "elite_pickups": 0, "hints": 0, "worn": 0, "side": false, "shots": []}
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
            "--dry": dry = true
    check(fps > 0 and HZ % fps == 0, "--fps divides %d" % HZ)
    if not dry and DisplayServer.get_name() == "headless":
        printerr("needs a display (or -- --dry)")
        quit(2)
        return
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
    if shots != "" and not dry:
        DirAccess.make_dir_recursive_absolute(shots)
    print("CLIP start fps=%d commit=%s machine=%s movie=%s adapter=%s dry=%s shots=%s" % [fps, commit, machine,
        Engine.get_write_movie_path(), RenderingServer.get_video_adapter_name(), dry, shots])
    flow.open_home()
    await hold(3.0)
    title = false
    await elite_drop()
    await result()
    await first_clear()
    print("CLIP_RUN seconds=%.1f frames=%d forced=%s elite_drops=%d elite_pickups=%d hints=%d worn=%d side=%s shots=%s" % [
        float(frames) / fps, frames, facts.forced, facts.elite_drops, facts.elite_pickups, facts.hints, facts.worn, facts.side, ",".join(facts.shots)])
    check(facts.elite_drops > 0 and facts.elite_pickups > 0 and facts.hints > 0 and facts.worn > 0 and facts.side, "everything on screen")
    DirAccess.remove_absolute(SETTINGS)
    view.queue_free()
    await create_timer(0.1).timeout
    print("C140_CLIP failures=", failures)
    quit(1 if failures else 0)

# ---- set-up ----

func item(t: String, level: int, q: int, affixes: Array, base: Dictionary, nm := "") -> Dictionary:
    var td: Dictionary = Gear.type_def(flow.data, t)
    return {"type": t, "slot": str(td.slot), "level": level, "q": q, "lean": str(td.get("lean", "phys")), "base": base,
        "affixes": affixes, "fixed": [], "name": nm if nm != "" else str(td.name), "lock": false, "new": true}

# The profile a player has on reaching stage id (HeroPath levels, the stage's team), the stages before it
# cleared, nothing worn but a white weapon on the lead.
func setup(id: String, cleared: Array):
    flow.profile = Profile.fresh(flow.data, flow.store.cfg, flow.profile.profile_id)
    var lv: Dictionary = HeroPath.levels(flow.data)[id]
    for h in lv:
        flow.profile.heroes.owned[h] = HeroPath.spend(flow.data, str(h), int(lv[h])).heroes.owned[h]
    for st in cleared:
        flow.profile.stages[st] = {"stars": {"clear": true, "hp": true, "time": false}, "first": true}
    var team: Dictionary = Play.stage_team(id, flow.data)
    flow.profile.team_slots = 1 + team.aids.filter(func(x): return x != null).size()
    flow._apply_profile()
    flow.roster.set_team(team)
    flow.profile = Profile.with_team(flow.profile, flow.roster.team)
    var lead := str(team.lead)
    var w := Gear.give(flow.profile, item("sword", 3, Gear.WHITE, [], {"atk": 6}), flow.data)
    flow.profile = Gear.equip(flow.profile, lead, str(w.uid), flow.data).body

func until(want: Callable, sec: float, drive := Callable()) -> Dictionary:
    for i in range(roundi(sec * HZ)):
        if flow.sim.outcome != "":
            return {}
        if drive.is_valid():
            drive.call()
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
        "loot_drop":
            if bool(e.get("elite", false)):
                facts.elite_drops += 1
        "pickup":
            if str(e.get("kind", "")) == "gear":
                if bool(e.get("elite", false)):
                    facts.elite_pickups += 1
                if str(e.get("better_name", "")) != "":
                    facts.hints += 1

func play(sec: float):
    await until(func(_e): return false, sec)

func sync_frame():
    _tick += 1
    await frame()

# The squad walks toward p (the stick) until a gear pickup or sec seconds.
func walk_to(p: Vector2, sec: float) -> Dictionary:
    var s = flow.sim
    var d := func():
        var v: Vector2 = p - s.center
        s.set_drive(v.normalized() if v.length() > 12.0 else Vector2.ZERO)
    var e := await until(func(x): return str(x.type) == "pickup" and str(x.get("kind", "")) == "gear", sec, d)
    s.set_drive(Vector2.ZERO)
    return e

# ---- scenes ----

func elite_drop():
    caption = "1-2：小队打第一只精英（测试设置：小队摆在它旁边）"
    setup("pine_02", ["pine_01"])
    flow.next_seed = 1
    flow.new_run("pine_02")
    view.tick(1.0 / HZ)
    var s = flow.sim
    var el: Array = s.mobs.filter(func(m): return m.has("elite"))
    check(not el.is_empty(), "1-2 has elites")
    var m: Dictionary = el[0]
    var at := DungeonGen.resolve(s.map, m.p + Vector2(0, 160), 20.0)
    s.center = at
    s.goal = at
    for h in s.heroes:
        h.p = at + Vector2(0, 20)
    m.ai = "chase"
    var k := await until(func(x): return str(x.type) == "elite_kill" and int(x.target) == int(m.id), 40.0)
    if k.is_empty() and s.outcome == "":
        caption = "测试设置：精英还没倒，直接击倒"
        facts.forced = true
        m.hp = 0.0
        s._cleanup()
        await play(0.1)
    var g: Array = s.ground.filter(func(x): return x.has("elite"))
    check(not g.is_empty(), "the elite's item lies on the ground")
    if g.is_empty():
        return
    caption = "精英倒下：它的装备掉在地上发光"
    # Shot while it pops out (it can be picked up after dungeon.json pickup.delay_sec, 0.35 s): a squad
    # standing next to it picks it up right after, so the walk below only runs when it is still lying.
    await play(0.15)
    await shot("c140-elite-drop")
    caption = "走过去捡起：飘字是装备名，对上阵英雄更好时后面跟绿色 ▲英雄名"
    var left: Array = s.ground.filter(func(x): return x.has("elite"))
    if facts.elite_pickups == 0 and not left.is_empty():
        await walk_to(left[0].p, 8.0)
    check(facts.elite_pickups > 0, "the elite's item picked up")
    await play(0.25)
    await shot("c140-elite-pickup")
    await play(1.5)
    caption = "测试设置：地上再放一件头盔（主将头部是空的）；战斗不暂停"
    var p := DungeonGen.resolve(s.map, s.center + Vector2(0, -150), 14.0)
    s.ground.append({"kind": "gear", "item": item("helm", 4, Gear.BLUE, [["hp", 8]], {"armor": 6, "hp": 10}, "坚韧的铁盔"), "id": 9000,
        "p": p, "from": p, "ready": s.tick_count})
    var e2 := await walk_to(p, 6.0)
    check(not e2.is_empty() and str(e2.get("better_name", "")) != "", "the helm names a hero (%s)" % [e2.get("better_name", "")])
    await play(0.25)
    await shot("c140-pickup-hint")
    await play(2.0)

func result():
    caption = "测试设置：直接判胜进结算（其余地图不打）"
    var s = flow.sim
    s._finish("victory", "clear")
    view.tick(1.0 / HZ)
    if flow.showing():
        flow.show.skip_all()
    await hold(1.0)
    var ch: Dictionary = flow.kit.chest_model(flow.result_lift())
    if not ch.is_empty():
        view.press(Rect2(ch.rect).get_center(), 1)
    var wm: Dictionary = flow.kit.wear_model(flow.result_lift())
    check(not wm.is_empty() and int(wm.n) > 0, "the result has the 全部换上 row (%s)" % [wm.get("line", "")])
    caption = "结算：本局拾取下面一行「▲ n 件比身上好 · 全部换上」"
    await hold(1.5)
    await shot("c140-result-wear")
    if wm.is_empty() or int(wm.n) == 0:
        return
    caption = "点「全部换上」：只用本局得到的装备做一次全队换装，马上存档"
    var r: String = view.press(Rect2(wm.button).get_center(), 1)
    check(r == "wear_all", "全部换上 (%s)" % r)
    facts.worn = int(flow.last_op.get("changes", []).size())
    await hold(1.5)
    await shot("c140-result-worn")
    await hold(1.0)

func first_clear():
    caption = "1-4 首通（开新英雄位、新功能）：全部换上放在宝箱旁边"
    setup("pine_04", ["pine_01", "pine_02", "pine_03"])
    flow.profile.team_slots = 2
    flow._apply_profile()
    flow.new_run("pine_04")
    view.tick(1.0 / HZ)
    var s = flow.sim
    s.picked.items = [item("helm", 8, Gear.YELLOW, [["hp", 12], ["armor", 6], ["dmg", 0.03]], {"armor": 12, "hp": 18}, "守望 · 铁盔")]
    s.tick_count = 1800
    s._finish("victory", "clear")
    view.tick(1.0 / HZ)
    if flow.showing():
        flow.show.skip_all()
    var ch: Dictionary = flow.kit.chest_model(flow.result_lift())
    if not ch.is_empty():
        view.press(Rect2(ch.rect).get_center(), 1)
    var wm: Dictionary = flow.kit.wear_model(flow.result_lift())
    facts.side = not wm.is_empty() and bool(wm.side)
    check(facts.side, "1-4's first clear: beside the chest (%s)" % [wm])
    await hold(2.0)
    await shot("c140-result-side")
    await hold(1.0)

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
    view.queue_redraw()
    overlay.queue_redraw()
    await process_frame
    await process_frame
    facts.shots.append(name)
    print("CLIP_SHOT %s stage=%s overlay=%s caption=%s%s" % [name, flow.stage_id, flow.overlay, caption, " (dry)" if dry else ""])
    if shots == "" or dry:
        return
    var img: Image = root.get_texture().get_image()
    img.save_png(shots.path_join(name + ".png"))

func _draw_overlay():
    var font: Font = view.font
    if title:
        overlay.draw_rect(Rect2(0, 0, 720, 1280), Color(0.03, 0.06, 0.1))
        var lines := [["红隼 · 精英掉落落地与「更好」提示", 34, Color.WHITE], ["KES-C-140", 30, Color("9fb4c8")], ["非实体屏幕", 64, Color("ffd166")],
            [screen, 28, Color.WHITE], [RenderingServer.get_video_adapter_name(), 22, Color("9fb4c8")],
            ["提交 " + commit, 26, Color.WHITE], ["录制机器 " + machine, 26, Color.WHITE],
            ["精英掉落、局内 ▲ 提示、结算全部换上", 28, Color.WHITE],
            ["测试设置：内存里的存档，小队摆在精英旁边，结算直接判胜", 24, Color.WHITE],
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
