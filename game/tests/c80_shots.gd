extends SceneTree
# KES-C-80 evidence tool (not in check.py): screenshots of the features opening stage by stage
# and their first-time intros (C-72 plan A), on a (virtual) display. On Linux: Xvfb + Mesa
# llvmpipe software GL, not a physical screen.
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c80_shots.gd -- <out dir>
# Without a display, "-- --dry" walks the same steps headless and saves nothing.
# 1-1 is played with the scripted finger (kill goal cut to 3); 1-2 .. 1-5 are won at once at
# 20 s with nobody down (BattleSim._finish), so their results and unlocks are the real ones.
# Writes (PNG, 720x1280; the profile lives in memory only):
#   home_new          据点 on a new profile: coins only, 英雄 / 天赋 / 酒馆 / 图鉴 grey with 1-1 / 1-3 /
#                     1-4 / 1-3, no level badge, no 编队, no stars
#   map_new           选关 on a new profile: no stars, the chapter 2 tab says 通关 1-5
#   result_1_1        刚通 1-1: no star row, reward cells without tickets, the 新功能 strip
#                     (英雄、远征团等级), 回据点穿上徽记 with 重试 / 下一关 under it
#   intro_home        首次引导 step 1: 据点 dimmed, the 英雄 tab glowing, "新功能：英雄"
#   intro_badge       首次引导 step 2: the hero page, the badge in the bag lit (工坊 grey, 1-5)
#   intro_equip       首次引导 step 3: 穿上 lit
#   home_1_1          据点 after 1-1 and its intro: 英雄 lit, level badge, coins and scrap
#   intro_team        刚通 1-2, back on 据点: 编队 glowing
#   result_1_3        刚通 1-3: the first rated result (three stars), 新功能 天赋、图鉴
#   intro_talent      the 天赋 tab glowing
#   intro_tree        the tree: one cell that can be lit, spotlit
#   home_1_3          据点 after 1-3: 天赋 and 图鉴 lit (图鉴 dot), 酒馆 grey with 1-4, chapter stars
#   result_1_4        刚通 1-4: 新功能 酒馆、英雄星级 and "已攒下 n 张招募券", the ticket cell
#   intro_tavern      the tavern's 十连 spotlit, "已攒下 n 张招募券，试试十连"
#   result_1_5        刚通 1-5: 新功能 工坊、第二章预告, 回据点看工坊 with 重试
#   home_all          据点 with everything open (全部开放)
#   map_all           选关 with stars and the chapter 2 tab "第二章 下一轮开放"
#   hero_all          英雄 with hero stars and 工坊 lit
const Finger = preload("res://tests/lib/scripted_finger.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const HZ := 60.0
var out := ""
var view
var f
var failures := 0
var dry := false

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
    print("C80_SHOTS ", name, " (dry)" if dry else "", " overlay=", f.overlay, " intro=", f.intro_model().get("id", ""))

func tap_rect(r: Rect2) -> String:
    return view.press(r.get_center(), 1)

func tap(key: String) -> String:
    return tap_rect(f.layout(key))

func tab(key: String) -> String:
    return tap_rect(f.rect(f.ui.layout.home_tabs[key]))

func play(limit: int):
    for i in range(limit):
        if f.overlay == "result":
            return
        LevelUp.flow(f)
        Finger.active(f.sim)
        view.tick(1.0 / HZ)

# A first clear at 20 s with nobody down, then its result.
func win(id: String):
    f.new_run(id)
    f.sim.tick_count = 1200
    f.sim._finish("victory", "clear")
    view.tick(1.0 / HZ)
    check(f.overlay == "result" and f.result_model().outcome == "victory", "%s won" % id)

func run():
    var args := OS.get_cmdline_user_args()
    dry = args.has("--dry")
    if args.is_empty() or (not dry and DisplayServer.get_name() == "headless"):
        printerr("usage (needs a display): -- <out dir>   or   -- --dry")
        quit(2)
        return
    if not dry:
        out = args[0]
        DirAccess.make_dir_recursive_absolute(out)
    view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = "user://c80_shots_settings.cfg"
    root.add_child(view)
    f = view.flow
    f.set_low_fx(false)
    check(f.overlay == "home" and f.home_model().tabs.filter(func(t): return t.locked).size() == 4, "a new profile: four grey tabs")
    await shot("home_new")
    check(tap("home_chapter") == "map", "选关")
    await shot("map_new")
    tap("page_back")
    check(tap("home_go") == "go", "出战 1-1")
    f.sim.goal_cfg.kills = 3
    await play(7200)
    check(f.result_model().outcome == "victory" and f.result_buttons().main_kind == "home", "1-1 won: 回据点穿上徽记")
    await shot("result_1_1")
    check(tap_rect(f.result_buttons().main) == "home", "回据点")
    check(f.intro_model().get("id", "") == "hero", "the hero intro")
    await shot("intro_home")
    check(tab("hero") == "hero", "the 英雄 tab")
    await shot("intro_badge")
    tap_rect(f.intro_model().rect)
    await shot("intro_equip")
    check(tap_rect(f.intro_model().rect) == "equip" and f.intro_model().is_empty(), "穿上, the intro is over")
    tap("page_back")
    await shot("home_1_1")
    win("pine_02")
    tap_rect(f.result_buttons().main)
    check(f.intro_model().get("id", "") == "team", "the 编队 intro")
    await shot("intro_team")
    f.back()             # skipped
    win("pine_03")
    await shot("result_1_3")
    tap_rect(f.result_buttons().main)
    await shot("intro_talent")
    tab("talent")
    await shot("intro_tree")
    tap_rect(f.intro_model().rect)
    tap_rect(f.intro_model().rect)
    tap("page_back")
    await shot("home_1_3")
    win("pine_04")
    check(f.result_model().unlocks.banked != "", "已攒下 n 张招募券")
    await shot("result_1_4")
    tap_rect(f.result_buttons().main)
    tab("tavern")
    await shot("intro_tavern")
    f.back()             # skipped
    f.back()
    win("pine_05")
    await shot("result_1_5")
    tap_rect(f.result_buttons().main)
    f.back()             # skip the 工坊 intro
    check(f.home_model().tabs.all(func(t): return not t.locked), "everything open")
    await shot("home_all")
    tap("home_chapter")
    check(f.chapter_model()[1].name == "下一轮开放", "the chapter 2 tab: 下一轮开放")
    await shot("map_all")
    tap("page_back")
    tab("hero")
    await shot("hero_all")
    check(view.art.warnings.is_empty() and view.sprites.warnings.is_empty(), "every piece of art loaded")
    print("C80_SHOTS failures=", failures)
    quit(1 if failures else 0)
