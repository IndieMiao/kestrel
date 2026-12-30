extends SceneTree
# KES-C-139 evidence tool (not in check.py): 一键卖出 保留更好的 and 设置 结算时自动卖 (design KES-C-134 v2
# section 4, plan F-A) in the game (scenes/battle.tscn) with the new gear on. On Linux run it under
# Xvfb; on macOS it opens a window (a real display, not a phone).
#   godot --path game --resolution 720x1280 --script res://tests/c139_shots.gd -- <out dir>
# Without a display, "-- --dry" walks the same steps headless and saves nothing.
# Writes (PNG, 720x1280; the profile lives in memory only, settings in user://c139_shots_settings.cfg):
#   settings_off    设置 with 结算自动卖：关 (the default)
#   settings_on     设置 after two taps: 结算自动卖：白蓝装
#   quick_keep      背包 → 一键卖出: 白 蓝 ticked, 保留更好的 n 件 ticked (the better ones are not counted)
#   quick_all       the same with 保留更好的 unticked (the old rule)
#   bag_after       背包 after 卖出 with 保留更好的: the better ones (triangles) still there
#   result_auto     a won 1-4 with 白蓝装 on: the run's own finds (put into the run's haul by the tool
#                   before it ends, then booked by the real settlement) and the chest; the weak white and
#                   blue struck through, 结算自动卖出 n 件 line; the better ones kept and marked
# Each shot prints C139_SHOTS <name> with what the page model says.
const Unlocks = preload("res://src/meta/unlocks.gd")
const Gear = preload("res://src/meta/gear.gd")
const Slots = preload("res://tests/lib/slots.gd")
const CFG := "user://c139_shots_settings.cfg"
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

func shot(name: String, note := ""):
    view.queue_redraw()
    await process_frame
    await process_frame
    if not dry:
        var img: Image = root.get_texture().get_image()
        check(img.get_size() == Vector2i(720, 1280), "%s is 720x1280 (got %s; pass --resolution 720x1280)" % [name, img.get_size()])
        img.save_png(out.path_join(name + ".png"))
    print("C139_SHOTS ", name, " (dry)" if dry else "", " overlay=", f.overlay, " pop=", f.kit.pop, " ", note)

func tap(r: Rect2) -> String:
    return view.press(r.get_center(), 1)

func make(t: String, level: int, q := 0, affixes: Array = [], base := {}, extra := {}) -> Dictionary:
    var td: Dictionary = Gear.type_def(f.data, t)
    var nm := str(td.name)
    if q == Gear.BLUE and not affixes.is_empty():
        nm = str(Gear.affix_def(f.data, str(affixes[0][0])).get("prefix", "")) + nm
    var it := {"type": t, "slot": str(td.slot), "level": level, "q": q, "lean": str(td.get("lean", "phys")), "base": base,
        "affixes": affixes, "fixed": [], "name": nm, "lock": false, "new": true}
    it.merge(extra, true)
    return it

func give(it: Dictionary) -> String:
    return str(Gear.give(f.profile, it, f.data).uid)

func wear(hero: String, uid: String):
    var r := Gear.equip(f.profile, hero, uid, f.data)
    check(r.ok, "wear %s on %s (%s)" % [uid, hero, r.get("code", "")])
    if r.ok:
        f.profile = r.body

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
    DirAccess.remove_absolute(CFG)
    view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = CFG
    root.add_child(view)
    f = view.flow
    f.set_low_fx(false)
    Unlocks.all_open = true
    Slots.open_all(f, {"lead": "bruno", "aids": ["penny", "nick"]})
    for s in ["pine_01", "pine_02", "pine_03", "pine_04"]:
        f.profile.stages[s] = {"stars": {"clear": true, "hp": true, "time": false}, "first": true}
    for h in ["bruno", "penny", "nick"]:
        f.profile.heroes.owned[h]["level"] = 9
    f.profile.wallet.coins = 4048
    # Everyone dressed in Lv9 whites; Bruno's head and Nick's ring are left empty so a few items are better.
    var res := {"res_frost": 10, "res_fire": 10, "res_arcane": 10, "res_nature": 10}
    wear("bruno", give(make("sword", 9, 0, [], {"atk": 16})))
    for p in [["pauldron", {"armor": 10, "hp": 10}], ["mail", {"armor": 15, "hp": 25}], ["boots", {"armor": 5, "hp": 10}], ["necklace", res],
            ["ring", {"crit": 0.026}], ["shield", {"armor": 15, "hp": 20}]]:
        wear("bruno", give(make(p[0], 9, 0, [], p[1])))
    for h in ["penny", "nick"]:
        for p in [["hood", {"armor": 10, "hp": 15}], ["mantle", {"armor": 10, "hp": 10}], ["robe", {"armor": 15, "hp": 25}], ["boots", {"armor": 5, "hp": 10}],
                ["necklace", res], ["focus", {"spell": 8}], ["wand", {"spell": 16}]]:
            wear(h, give(make(p[0], 9, 0, [], p[1], {"lean": "spell"})))
    wear("penny", give(make("ring", 9, 0, [], {"crit": 0.026}, {"lean": "spell"})))
    # The bag: three better (a helm and a strong sword for Bruno, a ring for Nick), the rest weaker.
    give(make("helm", 9, 1, [["hp", 12]], {"armor": 11, "hp": 16}))
    give(make("sword", 9, 0, [], {"atk": 30}))
    give(make("ring", 9, 0, [], {"crit": 0.03}, {"lean": "spell"}))
    for i in range(14):
        give(make(["sword", "boots", "mail", "pauldron", "necklace", "shield", "robe"][i % 7], 2 + i % 4, i % 2, [["res_fire", 2]] if i % 2 == 1 else [],
            {"atk": 4} if i % 7 == 0 else ({"res_fire": 3, "res_frost": 3, "res_arcane": 3, "res_nature": 3} if i % 7 == 4 else {"armor": 2, "hp": 3}),
            {"lean": "spell"} if i % 7 == 6 else {}))
    give(make("axe", 6, 2, [["atk", 4], ["hp", 6], ["crit", 0.01]], {"atk": 10}, {"name": "钝口 · 战斧"}))
    f.save()
    # 设置
    f.open_home()
    check(tap(f.layout("home_settings")) == "settings", "设置")
    await shot("settings_off", "auto_sell=%s text=%s" % [f.auto_sell, f.auto_sell_text()])
    var b: Dictionary = f.ui.layout.settings_buttons
    check(tap(f.rect(b.auto_sell)) == "auto_sell" and tap(f.rect(b.auto_sell)) == "auto_sell" and f.auto_sell == "white_blue", "two taps: 白蓝装")
    await shot("settings_on", "auto_sell=%s text=%s" % [f.auto_sell, f.auto_sell_text()])
    f.open_home()
    # 一键卖出
    f.open_hero("bruno")
    f.hero_segment("gear")
    check(tap(f.layout("hero_talent")) == "bag", "背包")
    check(tap(f.layout("kit_quick_btn")) == "quick", "一键卖出")
    var q: Dictionary = f.kit.quick_model()
    await shot("quick_keep", "keep=%s n=%d coins=%d rows=%s" % [q.keep.text, int(q.n), int(q.coins), q.rows.map(func(r): return [r.name, r.n])])
    check(tap(f.rect(f.ui.layout.kit_quick.keep)) == "keep", "保留更好的 off")
    q = f.kit.quick_model()
    await shot("quick_all", "keep_on=%s n=%d coins=%d" % [q.keep.on, int(q.n), int(q.coins)])
    check(tap(f.rect(f.ui.layout.kit_quick.keep)) == "keep" and tap(f.rect(f.ui.layout.kit_quick.yes)) == "quick_sell", "卖出 with 保留更好的")
    f.kit.bag_sort = "better"
    await shot("bag_after", "notice=%s cells=%s" % [f.grow_notice, f.kit.bag_model().cells.map(func(c): return [c.q, c.better])])
    f.back()
    # A won 1-4 with 白蓝装: the run's finds go through the real settlement.
    f.quit()
    f.new_run("pine_04")
    for it in [make("sword", 3, 0, [], {"atk": 5}), make("helm", 10, 0, [], {"armor": 12, "hp": 18}), make("boots", 4, 1, [["res_fire", 2]], {"armor": 2, "hp": 3}),
            make("ring", 10, 0, [], {"crit": 0.032}, {"lean": "spell"}), make("mail", 3, 0, [], {"armor": 4, "hp": 6}),
            make("axe", 8, 2, [["atk", 5], ["crit", 0.02], ["hp", 6]], {"atk": 14}, {"name": "裂刃 · 战斧"})]:
        f.sim.picked.items.append(it)
    f.sim.tick_count = 1800
    f.sim._finish("victory", "clear")
    f.step()
    tap(f.kit.chest_model(f.result_lift()).rect)
    var hm: Dictionary = f.result_model().haul
    await shot("result_auto", "sold_line=%s haul=%s chest=%s" % [hm.get("sold_line", ""), hm.get("items", []).map(func(x): return [x.name, x.q, x.to, x.better]),
        f.kit.chest_model(f.result_lift()).get("cards", []).map(func(c): return [c.name, c.q, c.sub, c.better])])
    check(int(hm.get("auto_sold", 0)) > 0, "something was sold by 结算时自动卖")
    Unlocks.all_open = false
    DirAccess.remove_absolute(CFG)
    print("C139_SHOTS done failures=%d" % failures)
    quit(1 if failures > 0 else 0)
