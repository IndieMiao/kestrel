extends SceneTree
# K03d export check. tools/check.py exports the game with the "Linux" preset to a .pck, then
# runs this script from an empty scratch project, so res:// only holds what the pack brings:
#   godot --headless --path <scratch> --script res://export_pack_probe.gd -- <pck> <font> <font sha256> <license> <license sha256>
# The bundled font and its OFL text must come out of the pack byte for byte, the font must
# load and carry the UI's Chinese text, and data/ui.json in the pack must point at it.
# K08a: every hero sprite set named by the pack's data/sprites.json is in the pack, each atlas
# matches the atlas_sha256 its metadata records and decodes to the recorded size.
# K07: the formal pack leaves the dev tavern out (src/dev/, data/dev_*.json) while the
# battle flow that would offer it is in the pack.
# K07b (KES-C-35): the formal tavern is in the pack and works from it: the packed battle flow
# (profile kept in memory) opens 酒馆 from the map, without the 测试池 entry or the dev label,
# and a battle's recruitment tickets buy a ten pull.
# K09a: the same probe runs on the pack of the "Android Debug" preset. An optional sixth
# argument names a JSON file {res path: sha256} listing every game/data/*.json the build must
# carry; each one must come out of the pack byte for byte and parse as JSON.
# KES-C-38: recorded ElevenLabs clips named by data/audio_clips.json ship byte for byte.
# KES-C-37: check.py runs the probe for the pixel font (ui.json font_file) and for its Noto
# fallback (font_fallback_file); every prop pack and mob set named by data/pixel_art.json is
# in the pack with its recorded hashes and sizes.
# C-27: an optional seventh argument is the release version; the pack's project.binary must
# carry it as application/config/version (the map corner shows it, "版本 0.3.3").
# KES-C-55: the project icon the pack names (application/config/icon) is in the pack as the raw
# pixel PNG, so the engine can load it for the desktop window icon at start-up.
# KES-C-57: the text server's ICU break data (icudt_godot.dat) is in the pack.
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    run.call_deferred()

func run():
    var a := OS.get_cmdline_user_args()
    if a.size() < 5 or a.size() > 7:
        check(false, "usage: -- <pck> <font> <font sha256> <license> <license sha256> [<data manifest> [<version>]]")
    else:
        var expect = {}
        if a.size() >= 6:
            expect = JSON.parse_string(FileAccess.get_file_as_string(a[5]))
            check(expect is Dictionary and not expect.is_empty(), "data manifest lists files: " + a[5])
        probe(a[0], a[1], a[2], a[3], a[4])
        if expect is Dictionary:
            probe_data(expect)
        if a.size() == 7:
            probe_version(a[6])
    print("EXPORT_PACK failures=", failures)
    quit(1 if failures else 0)

func probe(pck: String, font: String, font_sha: String, license: String, license_sha: String):
    check(not FileAccess.file_exists(font) and not FileAccess.file_exists("res://data/ui.json"), "scratch project starts empty")
    check(ProjectSettings.load_resource_pack(pck, false), "pack mounts: " + pck)
    for f in [[font, font_sha], [license, license_sha]]:
        check(FileAccess.file_exists(f[0]), "pack has " + f[0])
        check(FileAccess.get_sha256(f[0]) == f[1], "pack copy of %s matches the repo file" % f[0])
    check(FileAccess.get_file_as_string(license).contains("SIL Open Font License"), "license text is the OFL")
    # KES-C-57: the ICU line break data (project.godot include_text_server_data). Without it an
    # exported build wraps Chinese only at spaces and descriptions run out of their cards.
    var icu := "res://" + TextServerManager.get_primary_interface().get_support_data_filename()
    check(icu != "res://" and FileAccess.file_exists(icu), "pack carries the text server break data " + icu)
    var ui = JSON.parse_string(FileAccess.get_file_as_string("res://data/ui.json"))
    var main: bool = ui is Dictionary and ui.get("font_file", "") == font
    check(main or (ui is Dictionary and ui.get("font_fallback_file", "") == font), "pack's ui.json names the bundled font")
    var ff := FontFile.new()
    check(ff.load_dynamic_font(font) == OK and (ff.get_font_name().begins_with("Fusion Pixel") if main
        else ff.get_font_name().begins_with("Noto Sans SC")), "font loads from the pack")
    if ui is Dictionary:
        var missing := ""
        for group in [ui.text, ui.unit_names, ui.hints]:
            for k in group:
                for c in str(group[k]):
                    if c.strip_edges() != "" and not ff.has_char(c.unicode_at(0)) and not missing.contains(c):
                        missing += c
        check(missing == "", "packed font covers ui.json text, missing: " + missing)
    probe_icon()
    probe_sprites()
    probe_pixel_art()
    probe_audio()
    probe_no_dev()
    print("EXPORT_PACK font=", font, " bytes=", FileAccess.get_file_as_bytes(font).size(), " name=", ff.get_font_name())

# KES-C-37: the pixel art the game loads (data/pixel_art.json) comes out of the pack intact.
func probe_pixel_art():
    var cfg = JSON.parse_string(FileAccess.get_file_as_string("res://data/pixel_art.json"))
    check(cfg is Dictionary, "pack has data/pixel_art.json")
    if not cfg is Dictionary:
        return
    var n := 0
    for g in cfg.packs:
        var path := str(cfg.packs[g])
        var meta = JSON.parse_string(FileAccess.get_file_as_string(path))
        check(meta is Dictionary and meta.get("kind") == "kestrel.pixel_pack", "pack has " + path)
        if not meta is Dictionary:
            continue
        for id in meta.items:
            var e: Dictionary = meta.items[id]
            var f := path.get_base_dir().path_join(str(e.file))
            var img := Image.new()
            check(FileAccess.file_exists(f) and FileAccess.get_sha256(f) == str(e.sha256)
                and img.load_png_from_buffer(FileAccess.get_file_as_bytes(f)) == OK
                and img.get_size() == Vector2i(int(e.size[0]) * int(e.get("frames", 1)), int(e.size[1])), "pack has %s intact" % f)
            n += 1
    for u in cfg.mobs:
        var path := str(cfg.mobs[u])
        var meta = JSON.parse_string(FileAccess.get_file_as_string(path))
        check(meta is Dictionary and meta.get("kind") == "kestrel.sprite_anim", "pack has mob set " + path)
        if not meta is Dictionary:
            continue
        for anim in meta.animations:
            var f := path.get_base_dir().path_join(str(meta.animations[anim].atlas))
            check(FileAccess.file_exists(f) and FileAccess.get_sha256(f) == str(meta.animations[anim].atlas_sha256), "pack has %s intact" % f)
            n += 1
    print("EXPORT_PACK pixel_art files=", n)

# KES-C-38: every recorded clip listed in the pack's data/audio_clips.json is in the pack with
# the recorded hash and decodes as MP3; KES-C-49 music loops (.res) load as looping AudioStreamWAV;
# KES-C-69 layered sound effects (.wav) load as AudioStreamWAV.
func probe_audio():
    var doc = JSON.parse_string(FileAccess.get_file_as_string("res://data/audio_clips.json"))
    check(doc is Dictionary and doc.get("clips") is Dictionary, "pack has data/audio_clips.json")
    if not doc is Dictionary or not doc.get("clips") is Dictionary:
        return
    for id in doc.clips:
        var c: Dictionary = doc.clips[id]
        var f := str(c.file)
        check(FileAccess.file_exists(f) and FileAccess.get_sha256(f) == str(c.sha256), "pack has clip %s with its hash" % f)
        if f.get_extension() == "res":
            var w = ResourceLoader.load(f, "AudioStreamWAV") if FileAccess.file_exists(f) else null
            check(w is AudioStreamWAV and w.get_length() > 0.0 and w.loop_mode == AudioStreamWAV.LOOP_FORWARD, "loop %s loads" % f)
            continue
        if f.get_extension() == "wav":     # KES-C-69 layered sound effects (importer "keep")
            var w = AudioStreamWAV.load_from_buffer(FileAccess.get_file_as_bytes(f)) if FileAccess.file_exists(f) else null
            check(w is AudioStreamWAV and w.get_length() > 0.0, "clip %s loads as WAV" % f)
            continue
        var m := AudioStreamMP3.new()
        if FileAccess.file_exists(f):
            m.data = FileAccess.get_file_as_bytes(f)
        check(m.get_length() > 0.0, "clip %s decodes" % f)
    print("EXPORT_PACK clips=", doc.clips.size())

func probe_no_dev():
    check(ResourceLoader.exists("res://src/ui/battle_flow.gd"), "pack has the battle flow script")
    for f in ["res://src/dev/dev_tavern.gd", "res://src/dev/tavern_view.gd", "res://data/dev_tavern.json"]:
        check(not ResourceLoader.exists(f) and not FileAccess.file_exists(f), "formal pack leaves out " + f)
    check(not DirAccess.dir_exists_absolute("res://src/dev") or DirAccess.get_files_at("res://src/dev").is_empty(),
        "formal pack has no src/dev files")
    check(FileAccess.file_exists("res://data/tavern.json"), "pack keeps data/tavern.json (rules, not the dev pool)")
    for f in ["res://src/meta/tavern_flow.gd", "res://src/ui/tavern_view.gd", "res://data/recruit.json"]:
        check(ResourceLoader.exists(f) or FileAccess.file_exists(f), "formal pack has " + f)
    probe_tavern()

# The packed game's own flow: win 1-1, 回据点, the 酒馆 tab (KES-C-79), a ten pull on the tickets it paid.
func probe_tavern():
    var flow_script = load("res://src/ui/battle_flow.gd")
    if flow_script == null:
        check(false, "battle flow loads from the pack")
        return
    # KES-C-80: 酒馆 opens with 1-4 (data/unlocks.json); this probe is about the packed tavern, so
    # every feature is open (the test seam, as in the engine tests).
    load("res://src/meta/unlocks.gd").all_open = true
    var f = flow_script.new({}, {}, "user://probe_settings.cfg", "")
    check(not f.dev_tavern_available(), "packed game offers no 测试池")
    f.sim.tick_count = 3000
    f.sim._finish("victory", "clear")
    f.step()
    var paid: int = f.result_model().get("tickets", 0)
    check(f.overlay == "result" and paid >= 10, "packed 1-1 win pays recruitment tickets (%d)" % paid)
    var L: Dictionary = f.ui.layout
    f.press(f.result_buttons().home.get_center(), 1)
    check(f.press(f.rect(L.home_tabs.tavern).get_center(), 1) == "tavern" and f.tavern != null, "packed 酒馆 tab opens the tavern")
    if f.tavern == null:
        return
    var m: Dictionary = f.tavern.main_model()
    check(m.label == "" and not m.buttons.has("trial") and not m.buttons.has("reset"), "packed tavern: no dev label, trial or reset")
    check(f.press(f.tavern.layout("multi").get_center(), 1) == "tavern:multi" and f.tavern.order.items.size() == 10
        and f.tickets() == paid - 10 and f.profile.tavern.orders.size() == 1, "packed tavern: a ten pull is booked")
    print("EXPORT_PACK tavern tickets=", paid, " after=", f.tickets())

func probe_sprites():
    var cfg = JSON.parse_string(FileAccess.get_file_as_string("res://data/sprites.json"))
    check(cfg is Dictionary and not cfg.get("heroes", {}).is_empty(), "pack has data/sprites.json with heroes")
    if not cfg is Dictionary:
        return
    var atlases := 0
    for id in cfg.heroes:
        var path: String = cfg.heroes[id]
        var meta = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
        check(meta is Dictionary and meta.get("kind") == "kestrel.sprite_anim", "pack has sprite metadata " + path)
        if not meta is Dictionary:
            continue
        for anim in cfg.animations:
            var a: Dictionary = meta.animations.get(anim, {})
            check(not a.is_empty(), "%s has %s" % [path, anim])
            if a.is_empty():
                continue
            var file: String = path.get_base_dir().path_join(str(a.get("atlas", "")))
            check(FileAccess.file_exists(file) and FileAccess.get_sha256(file) == a.get("atlas_sha256"), "pack copy of " + file)
            if not FileAccess.file_exists(file):
                continue
            var img := Image.new()
            check(img.load_png_from_buffer(FileAccess.get_file_as_bytes(file)) == OK
                and img.get_size() == Vector2i(int(a.atlas_px[0]), int(a.atlas_px[1])), "atlas decodes from the pack: " + file)
            atlases += 1
    print("EXPORT_PACK sprites heroes=", cfg.heroes.size(), " atlases=", atlases)

func probe_data(expect: Dictionary):
    for f in expect:
        check(FileAccess.file_exists(f) and FileAccess.get_sha256(f) == expect[f], "pack copy of " + f)
        if FileAccess.file_exists(f):
            var v = JSON.parse_string(FileAccess.get_file_as_string(f))
            check(v is Dictionary or v is Array, "pack's %s parses as JSON" % f)
    var packed := Array(DirAccess.get_files_at("res://data")).filter(func(n): return n.ends_with(".json"))
    for n in packed:
        check(expect.has("res://data/" + n), "pack carries no unexpected data file: " + n)
    print("EXPORT_PACK data files=", packed.size())

# project.binary: "ECFG", u32 count, then per setting u32 key length, key, u32 value length and
# the value as var_to_bytes. Read from the mounted pack, not this scratch project's settings.
func packed_setting(name: String):
    var f := FileAccess.open("res://project.binary", FileAccess.READ)
    check(f != null and f.get_buffer(4).get_string_from_ascii() == "ECFG", "pack has project.binary")
    if f == null:
        return null
    var got = null
    for i in range(f.get_32()):
        var key := f.get_buffer(f.get_32()).get_string_from_utf8()
        var v = bytes_to_var(f.get_buffer(f.get_32()))
        if key == name:
            got = v
    return got

func probe_version(want: String):
    var got = packed_setting("application/config/version")
    check(got == want, "pack's application/config/version is %s, got %s" % [want, got])
    print("EXPORT_PACK version=", got)

# The engine loads the window icon with the image loader straight from the named file.
func probe_icon():
    var path = packed_setting("application/config/icon")
    var img := Image.new()
    var ok: bool = path is String and path.ends_with(".png") and FileAccess.file_exists(path) \
        and img.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) == OK
    check(ok and img.get_width() == img.get_height() and img.get_width() >= 256, "pack has the project icon %s as a PNG" % path)
    print("EXPORT_PACK icon=", path, " size=", img.get_size())
