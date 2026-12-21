# KES-C-55: lossless WebP for the Android launcher icons, run by tools/export_android.py in a scratch project.
#   godot --headless --path <scratch> --script res://icon_webp.gd -- encode <png> <webp> [<png> <webp> ...]
#   godot --headless --path <scratch> --script res://icon_webp.gd -- compare <webp> <png> [<webp> <png> ...]
# encode writes lossless WebP and reads it back; compare checks size and RGBA pixel for pixel (the colour of a
# fully transparent pixel does not count). One line per failure, then ICON_WEBP failures=<n>.
extends SceneTree


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var failures := 0
	if args.size() < 3 or (args.size() - 1) % 2 != 0 or not args[0] in ["encode", "compare"]:
		print("ICON_WEBP usage: encode <png> <webp> ... | compare <webp> <png> ...")
		failures += 1
	else:
		for i in range(1, args.size(), 2):
			var a := args[i]
			var b := args[i + 1]
			if args[0] == "encode":
				var img := Image.load_from_file(a)
				if img == null or img.save_webp(b, false) != OK:
					print("ICON_WEBP cannot encode %s" % a)
					failures += 1
				elif not _same(Image.load_from_file(b), img):
					print("ICON_WEBP %s changed in the round trip" % b)
					failures += 1
			elif not _same(Image.load_from_file(a), Image.load_from_file(b)):
				print("ICON_WEBP %s differs from %s" % [a, b])
				failures += 1
	print("ICON_WEBP failures=%d" % failures)
	quit(1 if failures else 0)


func _same(x: Image, y: Image) -> bool:
	if x == null or y == null or x.get_size() != y.get_size():
		return false
	x.convert(Image.FORMAT_RGBA8)
	y.convert(Image.FORMAT_RGBA8)
	var p := x.get_data()
	var q := y.get_data()
	for o in range(0, p.size(), 4):
		if p[o + 3] != q[o + 3]:
			return false
		if p[o + 3] and (p[o] != q[o] or p[o + 1] != q[o + 1] or p[o + 2] != q[o + 2]):
			return false
	return true
