extends SceneTree
# KES-C-74 evidence tool (not in check.py): screenshots of the two-chapter stage select on a
# (virtual) display. On Linux: Xvfb + Mesa llvmpipe software GL, not a physical screen.
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c74_shots.gd -- <out dir>
# Writes map_new (a new profile: chapter 1 with 1-1 open, chapter 2 下一轮开放), map_won
# (1-1 .. 1-5 won with stars; chapter 2 tapped, nothing opens), grow (the growth screen at
# level 1: the new level price) and map_data_ch2 (the same ui.json with a test chapter 2 of
# three stages added in the data only, 1-5 won: chapter 2 open and shown). PNG, 720x1280.
# The profile lives in memory only.
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const HZ := 60.0
var out := ""
var view
var f
var failures := 0

func _initialize():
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
    print("C74_SHOTS ", name, " overlay=", f.overlay, " chapter=", f.map_chapter)

func tap(key: String) -> String:
    return view.press(f.layout(key).get_center(), 1)

func win_all():
    for id in ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]:
        f.new_run(id)
        f.sim.tick_count = 600
        f.sim._finish("victory", "clear")
        f.step()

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
    view.settings_path = "user://c74_shots_settings.cfg"
    root.add_child(view)
    f = view.flow
    f.set_low_fx(false)
    check(tap("home_map") == "map", "选关 from home")
    await shot("map_new")
    tap("map_back")
    win_all()
    check(tap("result_map") == "map" or view.press(f.layout("result_map_pair").get_center(), 1) == "map", "选关 from the 1-5 result")
    check(view.press(f.chapter_model()[1].rect.get_center(), 1) == "soon" and f.overlay == "map", "chapter 2 tab: nothing opens")
    await shot("map_won")
    tap("map_back")
    check(tap("result_grow") == "grow", "成长")
    await shot("grow")
    # A chapter 2 in the data only (same ui.json): the view gets a flow on that content.
    var d: Dictionary = Content.load_all()
    var names := {"c2_01": "试作一", "c2_02": "试作二", "c2_03": "试作三"}
    var src := {"c2_01": "pine_01", "c2_02": "pine_02", "c2_03": "pine_04"}
    for id in src:
        var s: Dictionary = Content.find_stage(d.battle, src[id]).duplicate(true)
        s.id = id
        s.name = names[id]
        s.reward = ""
        d.battle.stages.append(s)
    d.battle.chapters[1] = {"id": "chapter_2", "name": "试作章", "stages": ["c2_01", "c2_02", "c2_03"]}
    view.flow = BattleFlow.new(d, {}, "user://c74_shots_settings.cfg", "")
    f = view.flow
    win_all()
    f.open_map()
    check(view.press(f.chapter_model()[1].rect.get_center(), 1) == "chapter:1", "data chapter 2 opens")
    await shot("map_data_ch2")
    check(view.art.warnings.is_empty(), "every piece of art loaded")
    print("C74_SHOTS failures=", failures)
    view.free()
    quit(1 if failures else 0)
