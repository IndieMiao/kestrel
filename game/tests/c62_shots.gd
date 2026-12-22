extends SceneTree
# KES-C-62 evidence tool (not in check.py): hero page screenshots on a (virtual) display, not a
# physical screen. Profile: team level 8, Bruno 5 stars, Penny 3 stars, Nick 1 star (all owned),
# Bruno wearing 锋刃·蓝, 重甲·蓝 and 双翼徽记, spare gear in several qualities:
#   hero_high   Bruno's page (5★): star row "5★ · 星级加成 伤害+12% · 生命+12%", 锋刃 card
#               "空闲 白2 绿1", 发条 "空闲 白1 紫1", 疾行靴 "空闲 白1 绿1"
#   hero_low    Nick's page (1★): "1★ · 星级加成 伤害+0% · 生命+0%", 锋刃·绿 "空闲 白2 绿1",
#               重甲 "空闲 白2", 双翼徽记 "布鲁诺穿着"
#   hero_mid    Penny's page (3★): "3★ · 星级加成 伤害+6% · 生命+6%"
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c62_shots.gd -- <out dir>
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

func shot(name: String):
    view.tick(1.0 / 60.0)
    view.queue_redraw()
    await process_frame
    await process_frame
    var m: Dictionary = f.hero_model()
    var cards: Array = m.cards.map(func(c): return "%s:%s" % [c.name, c.line])
    var tag := "C62_SHOTS %s%s hero=%s star=%s stats=%s cards=[%s]" % [name, " (dry)" if dry else "", f.hero_sel, m.star_line,
        m.stats, " | ".join(cards)]
    if not dry:
        var img: Image = root.get_texture().get_image()
        check(img.get_size() == Vector2i(720, 1280), "%s is 720x1280 (got %s)" % [name, img.get_size()])
        img.save_png(out.path_join(name + ".png"))
    print(tag)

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
    view.settings_path = "user://c62_shots_settings.cfg"
    root.add_child(view)
    f = view.flow
    f.profile.level = 8
    f.profile.heroes.owned["bruno"] = {"stars": 5, "shards": 0}
    f.profile.heroes.owned["penny"] = {"stars": 3, "shards": 0}
    f.profile.heroes.owned["nick"] = {"stars": 1, "shards": 0}
    f.profile.heroes.loans.erase("penny")
    f.profile.heroes.loans.erase("nick")
    Slots.open_all(f, {"lead": "bruno", "aids": ["penny", "nick"]})
    f.profile.gear.stock = {"edge": [2, 1, 1, 0, 0], "spring": [1, 0, 0, 1, 0], "plate": [2, 0, 1, 0, 0], "boots": [1, 1, 0, 0, 0],
        "twin": [1, 0, 0, 0, 0], "fuse": [1, 0, 0, 0, 0], "coil": [1, 0, 0, 0, 0]}
    f.profile.gear.worn = {"bruno": {"weapon": {"id": "edge", "q": 2}, "armor": {"id": "plate", "q": 2}, "badge": {"id": "twin", "q": 0}}}
    f.quit()
    f.open_home()
    check(f.open_hero("bruno") == "hero", "Bruno's hero page")
    f.hero_focus = "edge"
    var m: Dictionary = f.hero_model()
    check(m.star_line == "5★ · 星级加成 伤害+12% · 生命+12%", "Bruno 5★: %s" % m.star_line)
    check(m.cards[0].line == "空闲 白2 绿1", "Bruno 锋刃: %s" % m.cards[0].line)
    await shot("hero_high")
    check(f.hero_tab("nick") == "tab:nick", "Nick's tab")
    f.hero_focus = "edge"
    m = f.hero_model()
    check(m.star_line == "1★ · 星级加成 伤害+0% · 生命+0%", "Nick 1★: %s" % m.star_line)
    check(m.cards[0].name == "锋刃·绿" and m.cards[0].line == "空闲 白2 绿1", "Nick 锋刃: %s %s" % [m.cards[0].name, m.cards[0].line])
    await shot("hero_low")
    check(f.hero_tab("penny") == "tab:penny", "Penny's tab")
    check(f.hero_model().star_line == "3★ · 星级加成 伤害+6% · 生命+6%", "Penny 3★")
    await shot("hero_mid")
    print("C62_SHOTS failures=", failures)
    quit(1 if failures else 0)
