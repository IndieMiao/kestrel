extends SceneTree
# KES-C-60 evidence tool (not in check.py): screenshots of each hero's own gear on a (virtual)
# display, not a physical screen. A profile with all three slots open (Bruno, Penny, Nick),
# some gear in stock (two white and a blue 锋刃, 发条, 重甲, 疾行靴 and the three badges):
#   hero_bruno_before   Bruno's hero page, nothing worn, before 一键换装
#   hero_bruno_after    after 一键换装: blue 锋刃, 重甲, 双翼徽记 on Bruno
#   hero_penny_after    Penny's tab after her 一键换装: white 锋刃, 疾行靴, 延时引信
#   hero_nick_take      Nick takes 重甲 off Bruno (the notice says from whom)
#   home                home: each hero's own three slots under its card
#   grow                growth screen: a card per hero with its gear count
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c60_shots.gd -- <out dir>
# Without a display, "-- --dry" walks the same steps headless and saves nothing.
const Unlocks = preload("res://src/meta/unlocks.gd")
const Slots = preload("res://tests/lib/slots.gd")
var out := ""
var view
var f
var failures := 0
var dry := false

func _initialize():
    Unlocks.all_open = true      # KES-C-80: every feature open, no intros (c80_shots.gd shows the opening)
    run.call_deferred()

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func worn() -> String:
    var parts: Array = []
    for id in ["bruno", "penny", "nick"]:
        parts.append("%s[%s]" % [id, ",".join(f.hero_slots(id).map(func(x): return x.name))])
    return " ".join(parts)

func shot(name: String):
    view.tick(1.0 / 60.0)
    view.queue_redraw()
    await process_frame
    await process_frame
    if dry:
        print("C60_SHOTS %s (dry) overlay=%s hero=%s notice=%s worn=%s" % [name, f.overlay, f.hero_sel, f.grow_notice, worn()])
        return
    var img: Image = root.get_texture().get_image()
    check(img.get_size() == Vector2i(720, 1280), "%s is 720x1280 (got %s)" % [name, img.get_size()])
    img.save_png(out.path_join(name + ".png"))
    print("C60_SHOTS %s overlay=%s hero=%s notice=%s worn=%s" % [name, f.overlay, f.hero_sel, f.grow_notice, worn()])

func run():
    var args := OS.get_cmdline_user_args()
    dry = args.has("--dry")
    if not dry and (args.is_empty() or DisplayServer.get_name() == "headless"):
        printerr("usage (needs a display): -- <out dir>")
        quit(2)
        return
    if not dry:
        out = args[0]
        DirAccess.make_dir_recursive_absolute(out)
    view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = "user://c60_shots_settings.cfg"
    root.add_child(view)
    f = view.flow
    Slots.open_all(f)
    f.profile.gear.stock = {"edge": [2, 0, 1, 0, 0], "spring": [1, 0, 0, 0, 0], "plate": [1, 0, 0, 0, 0], "boots": [1, 0, 0, 0, 0],
        "twin": [1, 0, 0, 0, 0], "fuse": [1, 0, 0, 0, 0], "coil": [1, 0, 0, 0, 0]}
    f.quit()
    f.open_home()
    check(f.open_hero("bruno") == "hero", "Bruno's hero page")
    f.hero_focus = "edge"
    await shot("hero_bruno_before")
    check(f.hero_auto() == "auto", "一键换装 for Bruno")
    await shot("hero_bruno_after")
    check(f.hero_tab("penny") == "tab:penny" and f.hero_auto() == "auto", "一键换装 for Penny")
    await shot("hero_penny_after")
    check(f.hero_tab("nick") == "tab:nick" and f.hero_gear_tap("plate") == "equip" and f.grow_notice.find("布鲁诺") >= 0, "Nick takes 重甲 off Bruno")
    await shot("hero_nick_take")
    f.back()
    check(f.overlay == "home", "home")
    await shot("home")
    print("C60_SHOTS failures=", failures)
    quit(1 if failures else 0)
