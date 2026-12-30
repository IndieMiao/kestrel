extends SceneTree
# KES-C-138 evidence tool (not in check.py): the item detail and the comparison with the second batch's
# affixes, drawn by the game's view on a (virtual) display. Not a physical screen.
#   godot --path game --resolution 720x1280 --script res://tests/c138_shots.gd -- <out dir>
# Without a display, "-- --dry" walks the same steps headless and saves nothing.
# Writes (PNG, 720x1280; the profile lives in memory only), Nick (mage) leading, Bruno, Penny:
#   ring_nick    a yellow ring (对精英和首领伤害, 拾取金币, 击杀回血, 治疗暴击) against Nick's worn blue ring
#                (暴击伤害): the detail rows and the comparison chips; 治疗暴击 / 治暴 grey (no heal skill)
#   ring_why     ... the grey 治疗暴击 row tapped: 尼克没有治疗技能
#   wand_nick    a yellow wand (灼烧伤害, 暴击伤害, 治疗效果, 寻宝) against Nick's worn wand
#   cloak_bruno  a blue mantle (冰冷减速, 护盾强度) on Bruno's page: 冰冷减速 grey (物理英雄)
#   cloak_penny  ... on Penny's page (priest)
# Each shot prints C138_SHOTS <name> with the rows the page model holds.
const Unlocks = preload("res://src/meta/unlocks.gd")
const Gear = preload("res://src/meta/gear.gd")
const Slots = preload("res://tests/lib/slots.gd")
const Showcase = preload("res://src/meta/showcase.gd")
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
    var m: Dictionary = f.kit.item_model()
    print("C138_SHOTS ", name, " (dry)" if dry else "", " rows=", m.get("affixes", []).map(func(r): return "%s %s%s" % [r.label, r.value, " (grey)" if r.grey else ""]),
        " chips=", m.get("compare", {}).get("rows", []).map(func(r): return "%s %s" % [r.label, r.value]), " hint=", f.kit.hint)

func make(t: String, level: int, q: int, affixes: Array, extra := {}) -> Dictionary:
    var td: Dictionary = Gear.type_def(f.data, t)
    var it := {"type": t, "slot": str(td.slot), "level": level, "q": q, "lean": str(td.get("lean", "phys")), "base": {},
        "affixes": affixes, "fixed": [], "name": str(td.name), "lock": false, "new": true}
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
    Unlocks.all_open = true
    Showcase.off = true
    view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = "user://c138_shots_settings.cfg"
    root.add_child(view)
    f = view.flow
    f.set_low_fx(false)
    Slots.open_all(f, {"lead": "nick", "aids": ["bruno", "penny"]})
    for s in ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]:
        f.profile.stages[s] = {"stars": {"clear": true, "hp": true, "time": false}, "first": true}
    f.profile.wallet.coins = 5000
    f.intro_id = ""
    f.profile.intros = []
    wear("nick", give(make("ring", 9, 1, [["crit_dmg", 0.06]], {"name": "残暴的戒指"})))
    var ring := give(make("ring", 10, 2, [["elite_dmg", 0.103], ["gold_find", 0.139], ["kill_heal", 4], ["heal_crit", 0.025]], {"name": "星羽 · 戒指"}))
    wear("nick", give(make("wand", 9, 1, [["spell", 5]], {"name": "秘法的魔杖", "lean": "spell", "base": {"spell": 14}})))
    var wand := give(make("wand", 10, 2, [["burn", 0.214], ["crit_dmg", 0.127], ["heal_bonus", 0.072], ["find", 0.061]],
        {"name": "灼心 · 魔杖", "lean": "spell", "base": {"spell": 16}}))
    var cloak := give(make("mantle", 10, 1, [["chill", 0.042], ["shield", 0.105]], {"name": "凛冽的披风", "lean": "spell", "base": {"hp": 11}}))
    f.open_home()
    f.open_hero("nick")
    f.hero_segment("gear")
    f.kit.open_item(ring, "doll")
    await shot("ring_nick")
    var why: Array = f.kit.detail_rows(f.kit.item_view(ring, "nick")).filter(func(x): return x.row.grey)
    check(not why.is_empty(), "a grey row on the ring for Nick")
    if not why.is_empty():
        view.press(why[0].rect.get_center(), 1)
    await shot("ring_why")
    f.kit.close()
    f.kit.open_item(wand, "doll")
    await shot("wand_nick")
    f.kit.close()
    for hero in ["bruno", "penny"]:
        f.hero_tab(hero)
        f.hero_segment("gear")
        f.kit.open_item(cloak, "doll")
        await shot("cloak_" + hero)
        f.kit.close()
    Unlocks.all_open = false
    print("C138_SHOTS failures=%d" % failures)
    quit(1 if failures > 0 else 0)
