extends SceneTree
# K03d export check. tools/check.py exports the game with the "Linux" preset to a .pck, then
# runs this script from an empty scratch project, so res:// only holds what the pack brings:
#   godot --headless --path <scratch> --script res://export_pack_probe.gd -- <pck> <font> <font sha256> <license> <license sha256>
# The bundled font and its OFL text must come out of the pack byte for byte, the font must
# load and carry the UI's Chinese text, and data/ui.json in the pack must point at it.
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    run.call_deferred()

func run():
    var a := OS.get_cmdline_user_args()
    if a.size() != 5:
        check(false, "usage: -- <pck> <font> <font sha256> <license> <license sha256>")
    else:
        probe(a[0], a[1], a[2], a[3], a[4])
    print("EXPORT_PACK failures=", failures)
    quit(1 if failures else 0)

func probe(pck: String, font: String, font_sha: String, license: String, license_sha: String):
    check(not FileAccess.file_exists(font) and not FileAccess.file_exists("res://data/ui.json"), "scratch project starts empty")
    check(ProjectSettings.load_resource_pack(pck, false), "pack mounts: " + pck)
    for f in [[font, font_sha], [license, license_sha]]:
        check(FileAccess.file_exists(f[0]), "pack has " + f[0])
        check(FileAccess.get_sha256(f[0]) == f[1], "pack copy of %s matches the repo file" % f[0])
    check(FileAccess.get_file_as_string(license).contains("SIL Open Font License"), "license text is the OFL")
    var ui = JSON.parse_string(FileAccess.get_file_as_string("res://data/ui.json"))
    check(ui is Dictionary and ui.get("font_file", "") == font, "pack's ui.json names the bundled font")
    var ff := FontFile.new()
    check(ff.load_dynamic_font(font) == OK and ff.get_font_name().begins_with("Noto Sans SC"), "font loads from the pack")
    if ui is Dictionary:
        var missing := ""
        for group in [ui.text, ui.unit_names, ui.hints]:
            for k in group:
                for c in str(group[k]):
                    if c.strip_edges() != "" and not ff.has_char(c.unicode_at(0)) and not missing.contains(c):
                        missing += c
        check(missing == "", "packed font covers ui.json text, missing: " + missing)
    print("EXPORT_PACK font=", font, " bytes=", FileAccess.get_file_as_bytes(font).size(), " name=", ff.get_font_name())
