extends SceneTree
# KES-C-49: tools/elevenlabs.py loop runs this headless in a throwaway project to turn a cut
# loop body (16-bit WAV) into a QOA-compressed AudioStreamWAV resource that loops forward over
# every frame, sample-accurately (an MP3 carries encoder padding, so its loop point is not exact).
#   godot --headless --path <tmp> --script res://music_loop.gd -- <in.wav> <out.res> <frames>
# Prints one line: MUSIC_LOOP {"format":..., "frames":..., "sec":..., "godot":...}

func _init():
    var args := OS.get_cmdline_user_args()
    if args.size() != 3:
        printerr("usage: -- <in.wav> <out.res> <frames>")
        quit(2)
        return
    var frames := int(args[2])
    var s := AudioStreamWAV.load_from_file(args[0], {"compress/mode": 2})   # 2 = QOA
    if s == null or s.format != AudioStreamWAV.FORMAT_QOA:
        printerr("cannot load ", args[0], " as QOA")
        quit(1)
        return
    s.loop_mode = AudioStreamWAV.LOOP_FORWARD
    s.loop_begin = 0
    s.loop_end = frames - 1    # KES-C-117: the mixer reads the frame after its position; frames would read one past the data
    var err := ResourceSaver.save(s, args[1])
    if err != OK:
        printerr("cannot save ", args[1], ": ", err)
        quit(1)
        return
    print("MUSIC_LOOP ", JSON.stringify({"format": "qoa", "frames": frames, "sec": s.get_length(),
        "godot": Engine.get_version_info().string}))
    quit(0)
