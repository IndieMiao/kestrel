extends SceneTree
# engine-tests: skip KES-C-117 live repro, 40 s of real time; run under tools/guard_alloc (docs/plans/C-117.md)
# Plays a dungeon run's ambient loop for 40 s on the dummy audio driver (it mixes in real time),
# printing the play position every 5 s; with the guard allocator preloaded the 0.6.0 loop end
# crashed at the first wrap (16 s).
#   LD_PRELOAD=<guard_alloc.so> godot --headless --path game --script res://tests/c117_live_wrap.gd -- dungeon_01
const Unlocks = preload("res://src/meta/unlocks.gd")
func _initialize():
    Unlocks.all_open = true
    run.call_deferred()
func run():
    var v = load("res://scenes/dungeon.tscn").instantiate()
    v.save_dir = ""
    v.settings_path = "user://c117_live_wrap.cfg"
    v.manual = true
    v.home_at_start = false
    root.add_child(v)
    var f = v.flow
    f.next_seed = 2
    var args := OS.get_cmdline_user_args()
    f.new_run(args[0] if args.size() > 0 else "dungeon_01")
    f.step()
    f.set_all_amb(true)
    f.sfx_on = true
    var t0 := Time.get_ticks_msec()
    var last := -1
    while Time.get_ticks_msec() - t0 < 40000:
        v.tick(1.0 / 60.0)
        var sec := (Time.get_ticks_msec() - t0) / 1000
        if sec % 5 == 0 and sec != last:
            last = sec
            var p = v._amb_player
            print("t=%ds theme=%s amb_playing=%s pos=%.2f loop_end=%d" % [sec, f.theme, v.amb_playing,
                p.get_playback_position() if p != null else -1.0, p.stream.loop_end if p != null and p.stream != null else -1])
        await process_frame
    print("LIVE survived 40 s")
    v.queue_free()
    await create_timer(0.1).timeout
    quit()
