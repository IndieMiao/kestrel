extends SceneTree
# KES-C-137 evidence tool (not in check.py): the 更好 hints, 综合 and 一键 / 全队换装 (design KES-C-134 v2
# section 3, plan G-A) in the game (scenes/battle.tscn) with the new gear on. On macOS it opens a
# window (a real display, not a phone); on Linux run it under Xvfb.
#   godot --path game --resolution 720x1280 --script res://tests/c137_shots.gd -- <out dir>
# Without a display, "-- --dry" walks the same steps headless and saves nothing.
# Writes (PNG, 720x1280; the profile lives in memory only):
#   home            据点: the team cards with the green triangle (Bruno: a better helm; Nick: a wand)
#   doll            英雄 · 装备 for Bruno (white sword, white helm): the head slot's triangle, the cards'
#                   triangles (beside the talent dot), 一键换装 ▲n, 全队换装
#   detail_better   the blue helm's detail for Bruno: 综合 +x % over the per-stat comparison
#   detail_worse    the blue wand's detail for Bruno: 综合 -x % (a warrior has no use for spell power)
#   pick            the head slot's list: the better helm first, marked 战
#   bag             背包 sorted by 更好: triangles and class glyphs (战 / 祭 / 法)
#   doll_auto       after 一键换装: the helm on, the sword kept, the button grey
#   doll_team       after 全队换装: the notice names what each hero put on
#   result          a won 1-4 (its chest) opened, and 本局拾取 with an item better for Bruno
#                   (the 本局拾取 entries are booked by the tool through Gear.give, not picked up in play)
# Each shot prints C137_SHOTS <name> with what the page model says.
const Unlocks = preload("res://src/meta/unlocks.gd")
const Gear = preload("res://src/meta/gear.gd")
const Slots = preload("res://tests/lib/slots.gd")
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
    print("C137_SHOTS ", name, " (dry)" if dry else "", " overlay=", f.overlay, " pop=", f.kit.pop, " ", note)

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
    view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = "user://c137_shots_settings.cfg"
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
    # Everyone dressed except where the shots need a gap: Bruno a white sword and helm, Penny and Nick
    # most slots, Nick no main hand.
    var res := {"res_frost": 10, "res_fire": 10, "res_arcane": 10, "res_nature": 10}
    var sword := give(make("sword", 9, 0, [], {"atk": 16}))
    wear("bruno", sword)
    wear("bruno", give(make("helm", 9, 0, [], {"armor": 10, "hp": 15})))
    for p in [["pauldron", {"armor": 10, "hp": 10}], ["mail", {"armor": 15, "hp": 25}], ["boots", {"armor": 5, "hp": 10}], ["necklace", res],
            ["ring", {"crit": 0.026}], ["shield", {"armor": 15, "hp": 20}]]:
        wear("bruno", give(make(p[0], 9, 0, [], p[1])))
    for h in ["penny", "nick"]:
        for p in [["hood", {"armor": 10, "hp": 15}], ["mantle", {"armor": 10, "hp": 10}], ["robe", {"armor": 15, "hp": 25}], ["boots", {"armor": 5, "hp": 10}],
                ["necklace", res], ["ring", {"crit": 0.026}], ["focus", {"spell": 8}]]:
            wear(h, give(make(p[0], 9, 0, [], p[1], {"lean": "spell"})))
    wear("penny", give(make("wand", 9, 0, [], {"spell": 16}, {"lean": "spell"})))
    var helm := give(make("helm", 9, 1, [["hp", 12]], {"armor": 11, "hp": 16}))
    var wand := give(make("wand", 9, 1, [["dmg", 0.051]], {"spell": 16}, {"lean": "spell"}))
    give(make("ring", 9, 1, [["spell_heal", 7]], {"crit": 0.027}, {"lean": "spell"}))
    for i in range(6):
        give(make(["helm", "boots", "mail", "pauldron", "necklace", "ring"][i], 3 + i, i % 2, [["res_fire", 4]] if i % 2 == 1 else [],
            {"armor": 3, "hp": 4} if i < 4 else ({"crit": 0.012} if i == 5 else {"res_fire": 4, "res_frost": 4, "res_arcane": 4, "res_nature": 4})))
    f.save()
    f.open_home()
    await shot("home", "better=%s" % [f.home_model().team.map(func(h): return [h.hero, h.get("better", false)])])
    f.open_hero("bruno")
    f.hero_segment("gear")
    var m: Dictionary = f.hero_model()
    await shot("doll", "auto_n=%d team=%s tabs=%s" % [int(m.kit.auto_n), m.kit.team_can, m.tabs.map(func(t): return [t.hero, t.better, t.dot])])
    f.kit.open_item(helm, "doll")
    await shot("detail_better", "total=%s" % [f.kit.item_model().compare.get("total", {})])
    f.kit.close()
    f.kit.open_item(wand, "doll")
    await shot("detail_worse", "total=%s" % [f.kit.item_model().compare.get("total", {})])
    f.kit.close()
    tap(f.rect(f.ui.layout.kit_doll.head))
    await shot("pick", "cells=%s" % [f.kit.open_list("head").cells.map(func(c): return [c.name, c.better, c.cls])])
    f.kit.close()
    tap(f.layout("hero_talent"))
    f.kit.bag_sort = "better"
    await shot("bag", "cells=%s" % [f.kit.bag_model().cells.slice(0, 6).map(func(c): return [c.better, c.cls])])
    f.back()
    check(tap(f.layout("kit_auto")) == "auto", "一键换装")
    await shot("doll_auto", "notice=%s auto_n=%d" % [f.grow_notice, int(f.hero_model().kit.auto_n)])
    check(tap(f.layout("kit_team")) == "team", "全队换装")
    await shot("doll_team", "notice=%s" % f.grow_notice)
    # A won 1-4: the chest opened, 本局拾取 with an axe better for Bruno and plain boots.
    f.quit()
    f.new_run("pine_04")
    f.sim.tick_count = 1800
    f.sim._finish("victory", "clear")
    f.step()
    var big := give(make("axe", 10, 2, [["atk", 7], ["crit", 0.03], ["dmg", 0.05]], {"atk": 18}, {"name": "裂刃 · 战斧"}))
    var plain := give(make("boots", 8, 0, [], {"armor": 4, "hp": 8}))
    f.receipt["finds"] = [{"uid": big, "name": "裂刃 · 战斧", "q": 2, "slot": "main", "to": "bag", "coins": 0, "key": "c137/a", "kind": "prop"},
        {"uid": plain, "name": "靴子", "q": 0, "slot": "feet", "to": "bag", "coins": 0, "key": "c137/b", "kind": "prop"}]
    var keep: Dictionary = f._result      # the result model is built once at settlement: again with these finds
    f._result = f._build_result()
    for k in ["best_before", "best", "best_count"]:
        f._result[k] = keep[k]
    tap(f.kit.chest_model(f.result_lift()).rect)
    await shot("result", "cards=%s haul=%s" % [f.kit.chest_model(f.result_lift()).cards.map(func(c): return [c.name, c.better]),
        f.result_model().haul.get("items", []).map(func(x): return [x.name, x.better])])
    Unlocks.all_open = false
    print("C137_SHOTS done failures=%d" % failures)
    quit(1 if failures > 0 else 0)
