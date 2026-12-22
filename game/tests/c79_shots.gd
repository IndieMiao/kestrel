extends SceneTree
# KES-C-79 evidence tool (not in check.py): screenshots of 据点 with the five tabs and every
# main page after the C-72 plan A framework, on a (virtual) display. On Linux: Xvfb + Mesa
# llvmpipe software GL, not a physical screen.
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c79_shots.gd -- <out dir>
# Without a display, "-- --dry" walks the same steps headless and saves nothing.
# Writes (PNG, 720x1280; the profile lives in memory only):
#   home_new        据点 on a new profile: level badge, coins / tickets / scrap, chapter card,
#                   Bruno's card (crown, stars, three slots), 出战, the tab bar (天赋 dot)
#   battle_hud      1-1 under way: kills, green HP, hourglass time, pause
#   levelup         the run's level-up cards (icons by what they improve)
#   pause           继续 (green), switches (blue-grey), 重试 (wood), 退出 (red)
#   result_defeat   a defeat: 重试 as the main button, 回据点
#   result_victory  a win: chips, stars, reward cells, 下一关 with 重试 / 回据点 under it
#   home_after      据点 after the win (出战 1-2)
#   level           the level badge's popup (升级 with its price)
#   settings        the 设置 popup
#   map             选关: header, chapter tab, stage rows, 出战 1-2
#   prepare         编队 (L1 header)
#   hero_detail     英雄: the first clear badge picked, 穿上 in the detail area
#   hero            英雄 after 穿上 (the tick on the bag cell, the slot filled)
#   workshop        工坊 (the hero page's L2), a cell picked
#   talents         天赋 with a node picked, 点亮 with its price
#   talents_reset   the red 重置 asks first
#   tavern          酒馆: banner, hero rows, pity bars, 单抽 / 十连 with the ticket price
#   tavern_records  招募记录 (the tavern's L2)
#   codex           图鉴 (KES-C-71 fills it)
#   home_full       据点 with three heroes (5★ lead, a trial hero, gold gear) and the 编队 dot
#   hero_full       英雄 for the lead with spare copies in every quality
const Unlocks = preload("res://src/meta/unlocks.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const Slots = preload("res://tests/lib/slots.gd")
const HZ := 60.0
var out := ""
var view
var f
var failures := 0
var dry := false
var levelup_shot := false

func _initialize():
    Unlocks.all_open = true      # KES-C-80: every feature open, no intros (tests/c80_unlocks.gd checks the opening)
    run.call_deferred()

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func shot(name: String):
    view.tick(1.0 / HZ)
    view.queue_redraw()
    await process_frame
    await process_frame
    if not dry:
        var img: Image = root.get_texture().get_image()
        check(img.get_size() == Vector2i(720, 1280), "%s is 720x1280 (got %s; pass --resolution 720x1280)" % [name, img.get_size()])
        img.save_png(out.path_join(name + ".png"))
    print("C79_SHOTS ", name, " (dry)" if dry else "", " overlay=", f.overlay)

func tap_rect(r: Rect2) -> String:
    return view.press(r.get_center(), 1)

func tap(key: String) -> String:
    return tap_rect(f.layout(key))

# Plays the current stage with the scripted finger until its result, at most `limit` ticks;
# the first level-up panel is shot before its card is picked.
func play(limit: int):
    for i in range(limit):
        if f.overlay == "result":
            return
        if f.overlay == "levelup" and not levelup_shot:
            levelup_shot = true
            await shot("levelup")
        LevelUp.flow(f)
        Finger.active(f.sim)
        view.tick(1.0 / HZ)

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
    view.settings_path = "user://c79_shots_settings.cfg"
    root.add_child(view)
    f = view.flow
    f.set_low_fx(false)
    check(f.overlay == "home", "the game opens on 据点")
    await shot("home_new")
    check(tap("home_go") == "go", "出战")
    await play(600)
    await shot("battle_hud")
    check(tap("pause") == "pause", "pause")
    await shot("pause")
    f.quit()
    check(f.result_buttons().main_kind == "retry", "a defeat: 重试 is the main button")
    await shot("result_defeat")
    check(tap_rect(f.result_buttons().home) == "home", "回据点 on a defeat")
    tap("home_go")
    f.sim.goal_cfg.kills = 3
    await play(7200)
    check(f.result_model().outcome == "victory" and f.result_buttons().main_kind == "next", "1-1 won: 下一关")
    await shot("result_victory")
    check(tap_rect(f.result_buttons().home) == "home" and f.home_model().go == "pine_02", "回据点: 出战 offers 1-2")
    await shot("home_after")
    check(tap("home_level") == "level", "the level badge")
    await shot("level")
    tap("level_close")
    check(tap("home_settings") == "settings", "设置")
    await shot("settings")
    tap_rect(f.rect(f.ui.layout.settings_buttons.back))
    check(tap("home_chapter") == "map", "the chapter card opens 选关")
    await shot("map")
    tap("page_back")
    check(tap("home_team") == "team", "编队")
    await shot("prepare")
    tap("page_back")
    check(tap_rect(f.rect(f.ui.layout.home_tabs.hero)) == "hero", "英雄 tab")
    check(tap_rect(f.rect(f.ui.layout.hero_bag[4])) == "focus" and f.hero_model().act.kind == "equip", "pick the first clear badge: 穿上")
    await shot("hero_detail")
    check(tap("hero_act") == "equip", "穿上")
    await shot("hero")
    check(tap("hero_ws") == "workshop", "工坊")
    tap_rect(f.rect(f.ui.layout.ws_cells[0]))
    await shot("workshop")
    tap("page_back")
    tap("page_back")
    check(tap_rect(f.rect(f.ui.layout.home_tabs.talent)) == "tree", "天赋 tab")
    tap_rect(f.rect(f.ui.layout.tree_nodes.strike))
    await shot("talents")
    f.profile.wallet.coins += 100            # enough for the reset price, so 重置 asks
    tap("tree_act")
    check(tap("page_side") == "confirm", "重置 asks first")
    await shot("talents_reset")
    tap_rect(f.rect(f.ui.layout.confirm_buttons.no))
    tap("page_back")
    check(tap_rect(f.rect(f.ui.layout.home_tabs.tavern)) == "tavern", "酒馆 tab")
    await shot("tavern")
    tap_rect(f.tavern.layout("records"))
    await shot("tavern_records")
    tap_rect(f.tavern.layout("back"))
    tap_rect(f.tavern.layout("back"))
    check(tap_rect(f.rect(f.ui.layout.home_tabs.codex)) == "codex", "图鉴 tab")
    await shot("codex")
    tap("page_back")
    # A fuller profile: three slots, the lead at 5 stars, a trial hero, gold gear, spare copies.
    Slots.open_all(f)
    f.profile.heroes.owned["bruno"] = {"stars": 5, "shards": 0}
    f.profile.wallet.scrap = 120
    f.profile.gear.stock = {"edge": [2, 1, 1, 0, 1], "spring": [1, 0, 0, 1, 0], "plate": [2, 2, 0, 0, 0], "boots": [1, 1, 0, 0, 0],
        "twin": [1, 0, 0, 0, 0]}
    f.profile.gear.worn = {"bruno": {"weapon": {"id": "edge", "q": 4}, "armor": {"id": "plate", "q": 1}, "badge": {"id": "twin", "q": 0}},
        "penny": {"weapon": {"id": "spring", "q": 3}}}
    f.team_hint = 2
    f.open_home()
    await shot("home_full")
    f.open_hero("bruno")
    await shot("hero_full")
    check(view.art.warnings.is_empty() and view.sprites.warnings.is_empty(), "every piece of art loaded")
    print("C79_SHOTS failures=", failures)
    view.free()
    quit(1 if failures else 0)
