extends SceneTree
# KES-C-117: every looping AudioStreamWAV the game plays wraps inside its data. The 0.6.0 Android
# build died in the audio thread each time the 16 s dungeon / jungle ambient loop wrapped: the loop
# ended at the frame count (loop_end = frames) and the mixer read the sample at index loop_end, one
# frame past the sample buffer (docs/plans/C-117.md). Headless: the frame counts are taken from the
# data here, not from src/ui/wav_loop.gd, so the old setting fails these checks.
#   godot --headless --path game --script res://tests/c117_audio_loops.gd
const DungeonFlow = preload("res://src/ui/dungeon_flow.gd")
const Sfx = preload("res://src/ui/sfx.gd")
const WavLoop = preload("res://src/ui/wav_loop.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const CFG := "user://c117_audio_loops.cfg"
const MARGIN := 16     # frames a PCM loop keeps readable after its end (the mixer was measured to read 1)
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Unlocks.all_open = true
    run.call_deferred()

func run():
    helper()
    music_loops()
    clip_loops()
    only_helper_sets_loop_end()
    await ambient_loops()
    await create_timer(0.1).timeout     # let the audio thread drop the ambient player's last playback (else 'leaked' at quit)
    print("C117_AUDIO_LOOPS failures=", failures)
    quit(1 if failures > 0 else 0)

# Frames in the data, counted from its bytes (PCM) or its length (QOA / IMA ADPCM).
func data_frames(w: AudioStreamWAV) -> int:
    var ch := 2 if w.stereo else 1
    if w.format == AudioStreamWAV.FORMAT_16_BITS:
        return w.data.size() / (2 * ch)
    if w.format == AudioStreamWAV.FORMAT_8_BITS:
        return w.data.size() / ch
    return roundi(w.get_length() * w.mix_rate)

# The mixer reads the sample at index loop_end at the wrap: loop_end must stay below the frame count.
func inside(w: AudioStreamWAV, what: String):
    var n := data_frames(w)
    check(w.loop_end <= n - 1, "%s: loop end %d stays inside its %d frames (at most %d)" % [what, w.loop_end, n, n - 1])
    check(w.loop_begin >= 0 and w.loop_begin < w.loop_end, "%s: loop %d..%d is not empty" % [what, w.loop_begin, w.loop_end])

# A PCM loop over a whole clip of `frames` frames: it ends at the clip's end, at least MARGIN
# frames stay readable after it, and those are the loop's first frames (an exact seam).
func padded(w: AudioStreamWAV, frames: int, what: String):
    var bpf := (2 if w.stereo else 1) * (2 if w.format == AudioStreamWAV.FORMAT_16_BITS else 1)
    var n := data_frames(w)
    check(w.loop_mode == AudioStreamWAV.LOOP_FORWARD and w.loop_begin == 0 and w.loop_end == frames,
        "%s: loops forward over all %d frames (%d..%d)" % [what, frames, w.loop_begin, w.loop_end])
    check(n - w.loop_end >= mini(MARGIN, frames), "%s: %d frames readable after the loop end (at least %d)" % [what, n - w.loop_end, mini(MARGIN, frames)])
    var tail := n - w.loop_end
    check(w.data.slice(w.loop_end * bpf, n * bpf) == w.data.slice(0, tail * bpf), "%s: the frames after the end repeat the loop start" % what)

func pcm(frames: int, stereo: bool, fmt: int) -> AudioStreamWAV:
    var w := AudioStreamWAV.new()
    w.format = fmt
    w.stereo = stereo
    w.mix_rate = 22050
    var b := PackedByteArray()
    b.resize(frames * (2 if stereo else 1) * (2 if fmt == AudioStreamWAV.FORMAT_16_BITS else 1))
    for i in b.size():
        b[i] = (i * 7 + 3) % 251
    w.data = b
    return w

func helper():
    for c in [[352800, false, AudioStreamWAV.FORMAT_16_BITS], [1000, true, AudioStreamWAV.FORMAT_16_BITS],
            [777, false, AudioStreamWAV.FORMAT_8_BITS], [500, true, AudioStreamWAV.FORMAT_8_BITS], [10, false, AudioStreamWAV.FORMAT_16_BITS]]:
        var w := pcm(c[0], c[1], c[2])
        check(WavLoop.frames(w) == c[0], "helper: %d frames counted (%d)" % [c[0], WavLoop.frames(w)])
        WavLoop.loop_whole(w)
        padded(w, c[0], "helper %d frames" % c[0])
        check(WavLoop.problem(w) == "", "helper: no problem after loop_whole (%s)" % WavLoop.problem(w))
        var old := pcm(c[0], c[1], c[2])
        old.loop_mode = AudioStreamWAV.LOOP_FORWARD
        old.loop_end = c[0]     # the 0.6.0 setting
        check(WavLoop.problem(old) != "", "helper: loop_end = frames without padding is reported")
        WavLoop.clamp_end(old)
        check(old.loop_end == c[0] - 1 and WavLoop.problem(old) == "", "helper: clamp_end pulls frames back to frames - 1 (%d)" % old.loop_end)
    var off := pcm(100, false, AudioStreamWAV.FORMAT_16_BITS)
    check(WavLoop.problem(off) == "" and WavLoop.clamp_end(off).loop_end == 0, "helper: a stream without a loop is left alone")
    check(WavLoop.loop_whole(null) == null and WavLoop.clamp_end(null) == null, "helper: null passes through")

# The music tracks (QOA .res, saved with loop_end = frames by KES-C-49; KES-C-120 adds the jungle,
# dungeon and new boss ones, saved with frames - 1) as Sfx hands them out.
func music_loops():
    var s = Sfx.new()
    for scene in s.cfg.music:
        var m = s.music(scene)
        check(m is AudioStreamWAV, "music %s: a looping AudioStreamWAV" % scene)
        if m is AudioStreamWAV:
            check(m.loop_mode == AudioStreamWAV.LOOP_FORWARD, "music %s: loops forward" % scene)
            inside(m, "music %s" % scene)
            check(m.loop_end >= data_frames(m) - 2, "music %s: still loops over (nearly) every frame (%d of %d)" % [scene, m.loop_end, data_frames(m)])
    check(s.problems.is_empty(), "music: no clip problems %s" % [s.problems])

# Every recorded clip that comes back as a WAV (sound effects keep no loop; any loop stays inside).
func clip_loops():
    var s = Sfx.new()
    var n := 0
    for id in s.clips:
        var w = s.stream(id)
        if w is AudioStreamWAV:
            n += 1
            if w.loop_mode != AudioStreamWAV.LOOP_DISABLED:
                inside(w, "clip %s" % id)
    check(n >= 20, "clips: %d WAV clips checked" % n)

# Source rule: only src/ui/wav_loop.gd sets a loop end, so no player sets loop_end = frames again.
func only_helper_sets_loop_end():
    var bad := []
    var files := 0
    var re := RegEx.create_from_string("\\.loop_end\\s*=[^=]")
    for path in gd_files("res://src"):
        files += 1
        if path == "res://src/ui/wav_loop.gd":
            continue
        if re.search(FileAccess.get_file_as_string(path)) != null:
            bad.append(path)
    check(files > 20, "source rule: %d scripts scanned" % files)
    check(bad.is_empty(), "source rule: loop_end is only set in src/ui/wav_loop.gd (also in %s)" % [bad])

func gd_files(dir: String) -> Array:
    var out := []
    for f in DirAccess.get_files_at(dir):
        if f.get_extension() == "gd":
            out.append(dir.path_join(f))
    for d in DirAccess.get_directories_at(dir):
        out += gd_files(dir.path_join(d))
    return out

# The ambient loop exactly as the dungeon view sets it on its player, for both themes, and played
# through its wrap point.
func ambient_loops():
    var v = load("res://scenes/dungeon.tscn").instantiate()
    v.save_dir = ""
    v.settings_path = CFG
    DirAccess.remove_absolute(CFG)
    v.manual = true
    v.home_at_start = false
    root.add_child(v)
    var f = v.flow
    var seen := {}
    for theme in ["dungeon"]:     # KES-C-135: the jungle plays no ambience
        f.next_seed = 2
        f.new_run("dungeon_02")
        f.step()
        if f.theme != theme:
            f.toggle_theme()
        f.set_all_amb(true)
        f.sfx_on = true
        for k in 3:
            v.tick(1.0 / 60.0)
            await process_frame
        check(f.theme == theme and v.amb_playing, "ambient %s: the loop plays (theme %s)" % [theme, f.theme])
        var w = v._amb_player.stream if v._amb_player != null else null
        check(w is AudioStreamWAV, "ambient %s: the player holds an AudioStreamWAV" % theme)
        if not (w is AudioStreamWAV):
            continue
        seen[theme] = true
        var file := AudioStreamWAV.load_from_buffer(FileAccess.get_file_as_bytes(str(f.data.dungeon.ambience.fx.sound[theme])))
        inside(w, "ambient %s" % theme)
        padded(w, data_frames(file), "ambient %s" % theme)
        plays_past_wrap(w, "ambient %s" % theme)
        w = null
    check(seen.size() == 1, "ambient: the dungeon loop checked %s" % [seen.keys()])
    f.sfx_on = false
    v.tick(1.0 / 60.0)
    check(not v.amb_playing, "ambient: the sound off stops the loop")
    v.queue_free()
    for k in 3:
        await process_frame

# Not in the coroutine above, so the playback is released before the quit.
func plays_past_wrap(w: AudioStreamWAV, what: String):
    var pb = w.instantiate_playback()
    pb.start(w.get_length() - 0.25)
    var buf: PackedVector2Array = pb.mix_audio(1.0, roundi(0.5 * AudioServer.get_mix_rate()))
    check(pb.is_playing() and pb.get_playback_position() < 0.3, "%s: plays on past its wrap (at %.3f s)" % [what, pb.get_playback_position()])
    check(buf.size() == roundi(0.5 * AudioServer.get_mix_rate()), "%s: mixed %d frames over the wrap" % [what, buf.size()])
