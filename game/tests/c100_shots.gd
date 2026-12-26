extends SceneTree
# KES-C-100 evidence tool (not in check.py): the gear screens (design KES-C-95 v2 section 11, plan A)
# on a (virtual) display with the new gear switched on. On Linux: Xvfb + Mesa llvmpipe software GL,
# not a physical screen.
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c100_shots.gd -- <out dir>
# Without a display, "-- --dry" walks the same steps headless and saves nothing.
# Writes (PNG, 720x1280; the profile lives in memory only):
#   new_result_closed   a new profile wins 1-1: the result with the closed chest (1 item, already in the bag)
#   new_result_open     ... tapped open: its card (新)
#   new_result_item     ... the card's detail (给布鲁诺穿上)
#   new_doll            back home, 英雄 · 装备 on that new profile: the item not worn yet, 背包 1/40 with the red dot
#   new_pick            ... its slot tapped: the slot's list (the new item)
#   new_item            ... the item's detail (装备)
#   new_doll_worn       ... after 装备
#   nick_doll           Nick (mage) in eight slots: 霜纹秘仪 2/4 (兜帽, 披肩), 余烬之心, the rest rolled
#   nick_item           ... a yellow wand from the bag: base, affixes (a grey one tapped: why), the comparison
#   nick_set_item       ... a 霜纹法袍 from the bag: the set's parts and bonuses
#   bruno_doll          Bruno (warrior) with 断崖 (two-handed: the off-hand cell taken) and 松林守望 3/4
#   bag                 背包 23/40, 2 in the stash, one locked
#   bag_filter          ... 部位 filter popup
#   bag_quick           ... 一键卖出 (白 and 蓝 ticked)
#   bag_quick_yellow    ... 黄 ticked too: 卖出 n 件黄装？
#   market              市场 · 赌博 at shelf level 10 (1-5 cleared), one bought, the free refresh
#   market_odds         ... 概率
#   market_buy          ... a card tapped: 花 n 金币买下？
#   market_reveal       ... 买下: the item revealed (forced orange: 余烬之心, the light pillar)
#   market_sell         ... 卖出 tab, 选白蓝 ticked
#   boss_result_closed  1-5 first clear: the boss chest closed (yellow+ inside: the light from the lid)
#   boss_result_open    ... opened: two cards
# Each shot prints C100_SHOTS <name> with what the page model says.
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
    print("C100_SHOTS ", name, " (dry)" if dry else "", " overlay=", f.overlay, " pop=", f.kit.pop, " ", note)

func tap(r: Rect2) -> String:
    return view.press(r.get_center(), 1)

func make_view(settings: String):
    if view != null:
        view.queue_free()
        await process_frame
    view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = settings
    root.add_child(view)
    f = view.flow
    f.set_low_fx(false)

func win(stage: String):
    f.quit()
    f.new_run(stage)
    f.sim.tick_count = 1800
    f.sim._finish("victory", "clear")
    f.step()

func roll(seed: int, spec: Dictionary) -> Dictionary:
    var r := RandomNumberGenerator.new()
    r.seed = seed
    return Gear.roll_item(r, f.data, spec, ["mage", "warrior", "priest"])

func give(it: Dictionary) -> String:
    return str(Gear.give(f.profile, it, f.data).uid)

func wear(hero: String, uid: String):
    var r := Gear.equip(f.profile, hero, uid, f.data)
    check(r.ok, "wear %s on %s (%s)" % [uid, hero, r.get("code", "")])
    if r.ok:
        f.profile = r.body

func cleared(stages: Array):
    for s in stages:
        f.profile.stages[s] = {"stars": {"clear": true, "hp": true, "time": false}, "first": true}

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
    await make_view("user://c100_shots_settings.cfg")
    check(f.kit_on(), "gear.json ships the switch on")
    # A new profile wins 1-1.
    win("pine_01")
    var cm: Dictionary = f.kit.chest_model(f.result_lift())
    check(not cm.is_empty() and not cm.open and cm.cards.size() == 1, "1-1: a closed chest with one item")
    await shot("new_result_closed", "chest=%s" % cm.kind)
    check(tap(cm.rect) == "chest_open", "tap the chest")
    cm = f.kit.chest_model(f.result_lift())
    await shot("new_result_open", "cards=%s" % [cm.cards.map(func(c): return c.name)])
    check(tap(cm.cards[0].rect) == "item", "a card: its detail")
    await shot("new_result_item", "buttons=%s" % [f.kit.item_buttons().map(func(b): return b.text)])
    f.back()
    f.open_home()
    f.intro_id = ""
    f.profile.intros = []
    f.open_hero("bruno")
    f.hero_segment("gear")
    await shot("new_doll", "bag=%s" % f.hero_model().kit.bag_text)
    var u: String = str(Gear.g(f.profile).bag[0])
    var s: String = str(Gear.item(f.profile, u).slot)
    check(tap(f.rect(f.ui.layout.kit_doll[s])) == "pick", "the slot's list")
    await shot("new_pick", "title=%s" % f.kit.open_list(s).title)
    check(tap(f.kit.open_list(s).cells[0].rect) == "item", "the new item's detail")
    await shot("new_item", "name=%s" % f.kit.item_model().name)
    check(tap(f.rect(f.ui.layout.kit_item.right)) == "equip", "装备")
    await shot("new_doll_worn", "notice=%s" % f.grow_notice)
    # Grown heroes, every feature open.
    Unlocks.all_open = true
    Slots.open_all(f, {"lead": "nick", "aids": ["bruno", "penny"]})
    cleared(["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"])
    f.profile.wallet.coins = 2860
    var hood := give(roll(11, {"level": 9, "q": 3, "slot": "head", "set": "frost_rite"}))
    var mantle := give(roll(12, {"level": 8, "q": 3, "slot": "shoulder", "set": "frost_rite"}))
    var ember := give(roll(13, {"level": 10, "q": 4, "slot": "neck", "legend": "ember_heart"}))
    var robe_w := give(roll(14, {"level": 9, "q": 1, "slot": "chest", "lean": "spell"}))
    var ring := give(roll(15, {"level": 7, "q": 2, "slot": "ring"}))
    var wand := give(roll(16, {"level": 7, "q": 1, "slot": "main", "lean": "spell"}))
    var focus := give(roll(17, {"level": 6, "q": 0, "slot": "off", "lean": "spell"}))
    for x in [hood, mantle, ember, robe_w, ring, wand, focus]:
        wear("nick", x)
    var cliff := give(roll(21, {"level": 10, "q": 4, "slot": "main", "legend": "cliff"}))
    for i in range(3):
        wear("bruno", give(roll(30 + i, {"level": 9 + i % 2, "q": 3, "slot": ["head", "chest", "feet"][i], "set": "pine_watch"})))
    wear("bruno", cliff)
    wear("bruno", give(roll(40, {"level": 8, "q": 1, "slot": "shoulder", "lean": "phys"})))
    wear("bruno", give(roll(41, {"level": 9, "q": 2, "slot": "neck"})))
    wear("bruno", give(roll(42, {"level": 9, "q": 1, "slot": "ring"})))
    # The bag: 21 more (a yellow wand, a frost robe), 2 in the stash, one locked.
    var ywand := give(roll(50, {"level": 9, "q": 2, "slot": "main", "lean": "spell"}))
    var frobe := give(roll(51, {"level": 9, "q": 3, "slot": "chest", "set": "frost_rite"}))
    for i in range(20):
        give(roll(60 + i, {"level": 6 + i % 4, "q": [0, 0, 1, 1, 0, 1, 2][i % 7], "slot": Gear.cfg(f.data).slots[i % 8]}))
    while Gear.g(f.profile).bag.size() < 40:
        give(roll(90 + Gear.g(f.profile).bag.size(), {"level": 5, "q": 0}))
    give(roll(200, {"level": 9, "q": 2, "slot": "ring"}))
    give(roll(201, {"level": 8, "q": 1, "slot": "head"}))
    # Sell back down to 23 in the bag (the stash keeps its 2).
    var extra: Array = Gear.g(f.profile).bag.slice(23)
    f.profile = Gear.sell(f.profile, "shots-trim", extra, f.data).body
    f.profile = Gear.set_lock(f.profile, ember, true)
    var lockme: String = str(Gear.g(f.profile).bag[3])
    f.profile = Gear.set_lock(f.profile, lockme, true)
    f.save()
    f.open_home()
    f.open_hero("nick")
    f.hero_segment("gear")
    await shot("nick_doll", "set=%s stats=%s" % [f.hero_model().kit.set, f.hero_model().kit.stats.map(func(x): return "%s %s" % [x.label, x.value])])
    f.kit.open_item(ywand, "bag")
    f.overlay = "bag"
    f.kit.ctx = "doll"
    f.overlay = "hero"
    var rows: Array = f.kit.detail_rows(f.kit.item_view(ywand, "nick"))
    for r in rows:
        if r.row.grey:
            tap(r.rect)
            break
    await shot("nick_item", "hint=%s compare=%s" % [f.kit.hint, f.kit.item_model().compare.get("rows", []).map(func(x): return "%s %s" % [x.label, x.value])])
    f.kit.close()
    f.kit.open_item(frobe, "doll")
    await shot("nick_set_item", "set=%s" % [f.kit.item_model().set])
    f.kit.close()
    f.hero_tab("bruno")
    f.hero_segment("gear")
    await shot("bruno_doll", "two_hand=%s set=%s" % [f.hero_model().kit.two_hand, f.hero_model().kit.set])
    check(tap(f.layout("hero_talent")) == "bag", "背包")
    await shot("bag", "title=%s stash=%d" % [f.kit.bag_model().title, f.kit.bag_model().stash_n])
    check(tap(f.layout("kit_filter_btn")) == "filter", "部位 filter")
    await shot("bag_filter")
    f.kit.close()
    check(tap(f.layout("kit_quick_btn")) == "quick", "一键卖出")
    await shot("bag_quick", "n=%d coins=%d" % [f.kit.quick_model().n, f.kit.quick_model().coins])
    tap(f.rect(f.ui.layout.kit_quick.rows[2]))
    check(tap(f.rect(f.ui.layout.kit_quick.yes)) == "ask", "yellow asks")
    await shot("bag_quick_yellow", "title=%s" % f.kit.confirm_model().title)
    f.kit.close()
    tap(f.layout("page_back"))
    check(tap(f.layout("hero_ws")) == "market", "市场")
    var sh: Array = Gear.g(f.profile).market.shelf
    sh[4].sold = true
    Gear.g(f.profile).market.free = true
    await shot("market", "level=%s cards=%s" % [f.kit.market_model().level_text, f.kit.market_model().cards.map(func(c): return c.line)])
    check(tap(f.layout("kit_odds")) == "odds", "概率")
    await shot("market_odds", "rows=%s" % [f.kit.odds_model().rows.map(func(r): return "%s %s" % [r.name, r.value])])
    f.kit.close()
    sh[1].item = roll(300, {"level": 10, "q": 4, "slot": "neck", "legend": "ember_heart"})
    sh[1].price = Gear.gamble_price(f.data, str(sh[1].item.type), 10)
    check(tap(f.rect(f.ui.layout.kit_shelf[1])) == "ask", "a card asks")
    await shot("market_buy", "title=%s" % f.kit.confirm_model().title)
    check(tap(f.rect(f.ui.layout.kit_confirm.yes)) == "buy", "买下")
    await shot("market_reveal", "name=%s pillar=%s" % [f.kit.item_model().name, f.kit.item_model().pillar])
    f.kit.close()
    tap(f.rect(f.ui.layout.kit_mtabs.sell))
    tap(f.layout("kit_msel_wb"))
    await shot("market_sell", "picked=%d coins=%d" % [f.kit.market_model().picked, f.kit.market_model().picked_coins])
    # 1-5 first clear on a fresh profile with every slot open.
    Unlocks.all_open = false
    await make_view("user://c100_shots_settings2.cfg")
    Slots.open_all(f, {"lead": "bruno", "aids": ["penny", "nick"]})
    cleared(["pine_01", "pine_02", "pine_03", "pine_04"])
    var tries := 0
    while true:
        win("pine_05")
        cm = f.kit.chest_model(f.result_lift())
        if int(cm.best_q) >= Gear.YELLOW or tries > 0:
            break
        tries += 1
    await shot("boss_result_closed", "kind=%s best_q=%d" % [cm.kind, cm.best_q])
    tap(cm.rect)
    cm = f.kit.chest_model(f.result_lift())
    await shot("boss_result_open", "cards=%s" % [cm.cards.map(func(c): return "%s %s" % [c.name, c.sub])])
    print("C100_SHOTS done failures=", failures)
    quit(1 if failures > 0 else 0)
