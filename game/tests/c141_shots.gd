extends SceneTree
# KES-C-141 evidence tool (not in check.py): the details of the six new legends and of the 林泉圣咏 set,
# drawn by the game's view on a (virtual) display. Not a physical screen.
#   godot --path game --resolution 720x1280 --script res://tests/c141_shots.gd -- <out dir>
# Without a display, "-- --dry" walks the same steps headless and saves nothing.
# Writes (PNG, 720x1280; the profile lives in memory only), Penny (priest) leading, Bruno, Nick; every item
# rolled at Lv 10 in the bag, opened from the page of the hero it suits:
#   legend_rift_boots     裂地战靴 on Bruno's page
#   legend_meteor_staff   陨星法杖 on Nick's page
#   legend_abyss_ring     寒渊指环 on Nick's page
#   legend_thorn_crown    荆棘冠冕 on Penny's page
#   legend_seeker_ring    寻宝者之戒 on Penny's page
#   legend_shrine_walker  神龛行者 on Penny's page
#   set_grove_robe        a 林泉法袍 with Penny wearing the hood and the mantle (2 of 4: the 2 piece bonus on)
#   set_grove_doll        Penny's gear page wearing all four: the set line on the doll
# Each shot prints C141_SHOTS <name> with the name, the legend text or set bonuses the page model holds.
const Unlocks = preload("res://src/meta/unlocks.gd")
const Gear = preload("res://src/meta/gear.gd")
const Slots = preload("res://tests/lib/slots.gd")
const Showcase = preload("res://src/meta/showcase.gd")
const NEW := {"rift_boots": "bruno", "meteor_staff": "nick", "abyss_ring": "nick", "thorn_crown": "penny", "seeker_ring": "penny",
    "shrine_walker": "penny"}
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

func shot(name: String, page := false):
    view.queue_redraw()
    await process_frame
    await process_frame
    if not dry:
        var img: Image = root.get_texture().get_image()
        check(img.get_size() == Vector2i(720, 1280), "%s is 720x1280 (got %s; pass --resolution 720x1280)" % [name, img.get_size()])
        img.save_png(out.path_join(name + ".png"))
    if page:
        print("C141_SHOTS ", name, " (dry)" if dry else "", " set=", f.kit.doll_model().get("set", {}))
        return
    var m: Dictionary = f.kit.item_model()
    print("C141_SHOTS ", name, " (dry)" if dry else "", " name=", m.get("name", ""), " sub=", m.get("sub", ""), " legend=", m.get("legend", ""),
        " set=", m.get("set", {}).get("bonus", []).map(func(b): return "%d %s%s" % [b.need, b.text, " (on)" if b.on else ""]))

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
    view.settings_path = "user://c141_shots_settings.cfg"
    root.add_child(view)
    f = view.flow
    f.set_low_fx(false)
    Slots.open_all(f, {"lead": "penny", "aids": ["bruno", "nick"]})
    for s in ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]:
        f.profile.stages[s] = {"stars": {"clear": true, "hp": true, "time": false}, "first": true}
    f.profile.wallet.coins = 5000
    f.intro_id = ""
    f.profile.intros = []
    var rng := RandomNumberGenerator.new()
    rng.seed = 141
    var u := {}
    for lid in NEW:
        var cls := "warrior" if NEW[lid] == "bruno" else "mage" if NEW[lid] == "nick" else "priest"
        u[lid] = give(Gear.roll_item(rng, f.data, {"level": 10, "q": Gear.ORANGE, "legend": lid}, [cls]))
    var parts: Array = []
    for slot in ["head", "shoulder", "chest", "off"]:
        parts.append(give(Gear.roll_item(rng, f.data, {"level": 10, "q": Gear.GREEN, "set": "grove_chant", "slot": slot})))
    f.open_home()
    f.open_hero("penny")
    for lid in NEW:
        f.hero_tab(NEW[lid])
        f.hero_segment("gear")
        f.kit.open_item(u[lid], "bag")
        await shot("legend_" + lid)
        f.kit.close()
    f.hero_tab("penny")
    f.hero_segment("gear")
    wear("penny", parts[0])
    wear("penny", parts[1])
    f.kit.open_item(parts[2], "bag")
    await shot("set_grove_robe")
    f.kit.close()
    wear("penny", parts[2])
    wear("penny", parts[3])
    f.hero_segment("gear")
    await shot("set_grove_doll", true)
    Unlocks.all_open = false
    print("C141_SHOTS failures=%d" % failures)
    quit(1 if failures > 0 else 0)
