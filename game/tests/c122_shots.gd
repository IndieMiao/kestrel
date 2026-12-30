extends SceneTree
# KES-C-122 evidence tool (not in check.py): screenshots of the hero arrival show and the one-time
# 编队 guide, on a (virtual) display. On Linux: Xvfb + Mesa llvmpipe software GL, not a physical screen.
#   xvfb-run -a -s "-screen 0 720x1280x24" "$GODOT_BIN" --path game --resolution 720x1280 \
#     --script res://tests/c122_shots.gd -- <out dir>
# Without a display, "-- --dry" walks the same steps headless and saves nothing.
# The profile lives in memory. 1-1 .. 1-4 are won at once (BattleSim._finish, 20 s, nobody down), so
# the gifts, unlocks and intros are the real ones; the show's clock is set to the moment each shot
# names (the show reads only its clock). Tavern pulls are scripted (the rolls, not the rules).
# Writes (PNG, 720x1280):
#   gift_1_charge / _burst / _land / _card   刚通 1-2：佩妮（SSR）的演出，蓄力（蓝转紫）、爆开、落地、名字职业稀有度
#   gift_1_result                            演出关掉后的结算页：主按钮“回据点编队”
#   guide_1_home / _slot / _start            佩妮的编队引导：据点“佩妮 加入了，去编队” → 编队页她的位置 → 出战
#   gift_2_card                              刚通 1-4：尼克（SSR）
#   tavern_ur_charge / _gate / _burst / _card   酒馆单抽到阿斯特拉（UR）：金门里蓄力（蓝紫金）→ 门开 → 落地 → 名字
#   tavern_ur_detail                         演出之后的卡片：替换主将 / 放入援军 / 稍后
#   dupe_stamp / _fly / _card                单抽到布鲁诺（已拥有）：已拥有章 → 碎片飞进碎片条 → 碎片 +20 和升星
#   dupe_shards_card                         再抽到布鲁诺：碎片 +20（不升星）
#   ten_summary                              十连全是已拥有：总览里每张标“已拥有”和碎片数
#   guide_2_home / _swap / _card / _start    阿斯特拉点了“稍后”：据点引导 → 先点要换下的位置 → 再点她 → 出战
#   tier_sr_card / tier_ssr_card / tier_ur_card   演示：同一时刻（爆开后 1.2 秒）三档的对比（SR 用布鲁诺演示，正式游戏里布鲁诺是开局英雄）
const Showcase = preload("res://src/meta/showcase.gd")
const Content = preload("res://src/battle/battle_content.gd")
const HZ := 60.0
var out := ""
var view
var f
var failures := 0
var dry := false
var rc: Dictionary

func _initialize():
    run.call_deferred()

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func shot(name: String):
    view.queue_redraw()
    await process_frame
    await process_frame
    if not dry:
        var img: Image = root.get_texture().get_image()
        check(img.get_size() == Vector2i(720, 1280), "%s is 720x1280 (got %s; pass --resolution 720x1280)" % [name, img.get_size()])
        img.save_png(out.path_join(name + ".png"))
    print("C122_SHOTS ", name, " (dry)" if dry else "", " overlay=", f.overlay, " intro=", f.intro_model().get("text", ""))

func tap(p: Vector2) -> String:
    return view.press(p, 1)

func tap_rect(r: Rect2) -> String:
    return tap(r.get_center())

func win(id: String):
    f.new_run(id)
    f.sim.tick_count = 1200
    f.sim._finish("victory", "clear")
    view.tick(1.0 / HZ)

# The show at second sec of its current card.
func at(sh, sec: float):
    sh.t = minf(sec, sh.total())
    sh.held = sh.t >= sh.total()

func end_intros():
    f.open_home()
    while f.intro_id != "" or not f.intro_model().is_empty():
        f._intro_end()

func scripted(tier_rolls: Array, idx: Array = []) -> Callable:
    var st := {"t": 0, "h": 0}
    return func(mx: int) -> int:
        if mx == 9999:
            var r: int = tier_rolls[mini(st.t, tier_rolls.size() - 1)]
            st.t += 1
            return r
        var k: int = idx[st.h] if st.h < idx.size() else 0
        st.h += 1
        return mini(k, mx)

func run():
    var args := OS.get_cmdline_user_args()
    dry = args.has("--dry")
    for a in args:
        if not a.begins_with("--"):
            out = a
    if out == "" and not dry:
        printerr("usage: -- <out dir> (or -- --dry)")
        quit(2)
        return
    if not dry:
        DirAccess.make_dir_recursive_absolute(out)
    rc = JSON.parse_string(FileAccess.get_file_as_string("res://data/recruit.json"))
    view = load("res://scenes/battle.tscn").instantiate()
    view.save_dir = ""
    view.manual = true
    view.home_at_start = false
    view.settings_path = "user://c122_shots_settings.cfg"
    DirAccess.remove_absolute(view.settings_path)
    root.add_child(view)
    f = view.flow
    var sc: Dictionary = f.data.showcase
    win("pine_01")
    end_intros()
    # 1-2: 佩妮.
    win("pine_02")
    check(f.showing() and f.show.current().hero == "penny", "1-2: 佩妮's show")
    var ssr: Dictionary = sc.new.SSR
    at(f.show, float(ssr.charge) * 0.8)
    await shot("gift_1_charge")
    at(f.show, float(ssr.burst) + 0.1)
    await shot("gift_1_burst")
    at(f.show, float(ssr.burst) + float(sc.land_sec) + 0.06)
    await shot("gift_1_land")
    at(f.show, 99.0)
    await shot("gift_1_card")
    check(tap(Vector2(360, 640)) == "show_done" and f.overlay == "result", "closed")
    await shot("gift_1_result")
    tap_rect(f.result_buttons().main)
    check(f.overlay == "home" and f.intro_model().get("id", "") == "hero:penny", "home with her guide")
    await shot("guide_1_home")
    tap_rect(f.layout("home_team"))
    await shot("guide_1_slot")
    tap_rect(f.intro_model().rect)
    await shot("guide_1_start")
    tap_rect(f.intro_model().rect)
    f.quit()
    win("pine_03")
    end_intros()
    win("pine_04")
    check(f.showing() and f.show.current().hero == "nick", "1-4: 尼克's show")
    at(f.show, 99.0)
    await shot("gift_2_card")
    f.show.skip_all()
    # The tavern.
    end_intros()
    f.profile.wallet[str(f.data.progression.recruit_tickets.ticket)] = 40
    f.team_hint = -1
    f.save()
    tap_rect(f.rect(f.ui.layout.home_tabs.tavern))
    check(f.overlay == "tavern" and f.tavern.showcase_on(), "the formal tavern, the show on")
    var t = f.tavern
    var ur: Dictionary = sc.new.UR
    t.source = scripted([0])
    tap_rect(t.layout("single"))
    check(t.state == "reveal" and t.show.current().hero == "astra", "阿斯特拉's show")
    at(t.show, float(ur.charge) * 0.9)
    await shot("tavern_ur_charge")
    at(t.show, float(ur.burst) + 0.25)
    await shot("tavern_ur_gate")
    at(t.show, float(ur.burst) + float(sc.land_sec) + 0.08)
    await shot("tavern_ur_burst")
    at(t.show, 99.0)
    await shot("tavern_ur_card")
    tap(Vector2(360, 640))
    check(t.state == "detail", "her card")
    await shot("tavern_ur_detail")
    tap_rect(f.rect(rc.layout.place.later))
    t.source = scripted([9999])
    tap_rect(t.layout("single"))
    check(t.state == "reveal" and not Showcase.is_new(t.show.current()), "a duplicate's show (%s)" % [t.show.current() if t.show != null else {}])
    var d: Dictionary = sc.dupe
    at(t.show, float(d.stamp) + 0.15)
    await shot("dupe_stamp")
    at(t.show, float(d.fly) + float(d.fly_sec) * 0.5)
    await shot("dupe_fly")
    at(t.show, 99.0)
    await shot("dupe_card")
    tap(Vector2(360, 640))
    t.source = scripted([9999])
    tap_rect(t.layout("single"))
    at(t.show, 99.0)
    await shot("dupe_shards_card")
    tap(Vector2(360, 640))
    t.source = scripted([9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 5000], [0, 0, 0, 0, 0, 0, 0, 0, 0, 1])
    tap_rect(t.layout("multi"))
    check(t.state == "summary", "a ten pull without a new hero: the summary at once")
    await shot("ten_summary")
    tap_rect(t.layout("ok"))
    tap_rect(t.layout("back"))
    check(f.overlay == "home" and f.intro_model().get("id", "") == "hero:astra", "home with her guide")
    await shot("guide_2_home")
    tap_rect(f.layout("home_team"))
    await shot("guide_2_swap")
    tap_rect(f.intro_model().rect)
    await shot("guide_2_card")
    tap_rect(f.intro_model().rect)
    await shot("guide_2_start")
    tap_rect(f.intro_model().rect)
    # The three tiers side by side at the same moment (a demo show over the result).
    f.quit()
    var tc: Dictionary = Content.read("tavern")
    for pair in [["bruno", "SR", "tier_sr_card"], ["penny", "SSR", "tier_ssr_card"], ["astra", "UR", "tier_ur_card"]]:
        f.show = Showcase.new(sc)
        f.show.start([Showcase.entry(f.data, tc, pair[0], {"kind": "new", "tier": pair[1]}, "tavern")])
        at(f.show, float(sc.new[pair[1]].burst) + 1.2)
        await shot(pair[2])
    f.show = null
    DirAccess.remove_absolute(view.settings_path)
    print("C122_SHOTS failures=", failures)
    quit(1 if failures else 0)
