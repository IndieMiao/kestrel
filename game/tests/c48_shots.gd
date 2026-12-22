extends SceneTree
# KES-C-48 evidence tool (not in check.py): screenshots of the home screen and the ways in and
# out of it, on a (virtual) display. On Linux: Xvfb + Mesa llvmpipe software GL, not a
# physical screen.
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c48_shots.gd -- <out dir>
# Writes home_new (a new profile, as the game opens), result_defeat and result_victory (both
# with 回主页), home_after (after the wins: coins, tickets, the first clear badge equipped,
# 出战 on the next stage), settings, map (with 返回, opened from home), prepare, grow, tree and
# tavern opened from home (PNG, 720x1280). The profile lives in memory only.
const Unlocks = preload("res://src/meta/unlocks.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const HZ := 60.0
var out := ""
var view
var f
var failures := 0

func _initialize():
    Unlocks.all_open = true      # KES-C-80: every feature open, no intros (c80_shots.gd shows the opening)
    run.call_deferred()

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func shot(name: String):
    view.tick(1.0 / HZ)
    await process_frame
    await process_frame
    var img: Image = root.get_texture().get_image()
    check(img.get_size() == Vector2i(720, 1280), "%s is 720x1280 (got %s; pass --resolution 720x1280)" % [name, img.get_size()])
    img.save_png(out.path_join(name + ".png"))
    print("C48_SHOTS ", name, " overlay=", f.overlay)

func tap(key: String) -> String:
    return view.press(f.layout(key).get_center(), 1)

# Plays the current stage with the scripted finger until its result, at most `limit` ticks.
func play(limit: int):
    for i in range(limit):
        if f.overlay == "result":
            return
        LevelUp.flow(f)
        Finger.active(f.sim)
        view.tick(1.0 / HZ)

func run():
    var args := OS.get_cmdline_user_args()
    if args.is_empty() or DisplayServer.get_name() == "headless":
        printerr("usage (needs a display): -- <out dir>")
        quit(2)
        return
    out = args[0]
    DirAccess.make_dir_recursive_absolute(out)
    view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = "user://c48_shots_settings.cfg"
    root.add_child(view)
    f = view.flow
    f.set_low_fx(false)
    check(f.overlay == "home", "the game opens on home")
    await shot("home_new")
    # A defeat (left from the pause panel), then a short win.
    check(tap("home_go") == "go", "出战")
    play(240)
    f.pause()
    f.quit()
    await shot("result_defeat")
    check(view.press(f.result_buttons().home.get_center(), 1) == "home", "回主页 on a defeat")
    tap("home_go")
    f.sim.goal_cfg.kills = 3
    play(7200)
    check(f.result_model().outcome == "victory", "1-1 won")
    await shot("result_victory")
    check(view.press(f.result_buttons().home.get_center(), 1) == "home", "回主页 on a victory")
    # Put the first clear badge on, back home.
    # KES-C-60: the badge goes on the lead from its hero page.
    # KES-C-79: from 据点 (the growth screen is gone).
    check(f.open_hero("bruno") == "hero" and f.hero_gear_tap("twin") == "equip", "equip the first clear badge")
    f.back()
    check(f.overlay == "home" and f.home_model().go == "pine_02", "home: 出战 offers 1-2")
    await shot("home_after")
    tap("home_settings")
    await shot("settings")
    view.press(f.rect(f.ui.layout.settings_buttons.back).get_center(), 1)
    # KES-C-79: the entries are the chapter card, 编队 and the tabs; every page's 返回 is in its header.
    for k in [[f.layout("home_chapter"), "map"], [f.layout("home_team"), "prepare"], [f.rect(f.ui.layout.home_tabs.hero), "grow"],
            [f.rect(f.ui.layout.home_tabs.talent), "tree"]]:
        view.press(k[0].get_center(), 1)
        await shot(k[1])
        tap("page_back")
        check(f.overlay == "home", k[1] + " back home")
    view.press(f.rect(f.ui.layout.home_tabs.tavern).get_center(), 1)
    await shot("tavern")
    check(view.art.warnings.is_empty() and view.sprites.warnings.is_empty(), "every piece of art loaded")
    print("C48_SHOTS failures=", failures)
    view.free()
    quit(1 if failures else 0)
