extends SceneTree
# KES-C-69 evidence tool (not in check.py): scripted battles heard through the game's cue
# policy, with the cue timeline and the pre-limiter peak of the Sfx bus.
#   godot --headless --path game --script res://tests/c69_sound.gd -- [--out <dir>] [--sfx <sfx.json>]
# engine-tests: skip evidence tool (cue timelines for tools/sfx_mix.py compare), not a test
# For each run in RUNS prints C69_RUN {stage, team, outcome, sec, cues, per cue counts, peak_db,
# peak_sec, max_voices} and the event types seen; --out writes <dir>/<run>.json
# ({cues: [[sec, cue, clip, pitch, volume_db]]}, the input of tools/sfx_mix.py burst). --sfx
# hears the same battles through another sfx.json (e.g. the one before KES-C-69, for the
# before / after mix; tools/sfx_mix.py compare writes one with a "clips" table pointing at the
# old files), with the old hit merge and shield-break rule when it has no limits.
const Sfx = preload("res://src/ui/sfx.gd")
const Run = preload("res://tests/lib/sound_run.gd")
const RUNS := Run.RUNS

func _initialize():
    var args := OS.get_cmdline_user_args()
    var out := ""
    var cfg := {}
    for i in range(args.size()):
        if args[i] == "--out" and i + 1 < args.size():
            out = args[i + 1]
        if args[i] == "--sfx" and i + 1 < args.size():
            cfg = JSON.parse_string(FileAccess.get_file_as_string(args[i + 1]))
            if not cfg.has("limits"):
                # An sfx.json from before KES-C-69: its hit merge and shield-break rule as the old sfx.gd ran them.
                cfg["limits"] = {"hit": {"gap_sec": float(cfg.get("hit_merge_sec", 0.0))}}
                cfg["replaces"] = {"shield_break": ["hit"]}
    if out != "":
        DirAccess.make_dir_recursive_absolute(out)
    for name in RUNS:
        var r: Dictionary = RUNS[name]
        var sfx = Sfx.new(cfg, 60)
        var res: Dictionary = Run.run(r.stage, r.team, r.prefs, 1, 7200, sfx, r.get("slots", {}))
        var per := {}
        for c in res.cues:
            per[c[1]] = int(per.get(c[1], 0)) + 1
        var mix: Dictionary = Run.mixdown(res.cues, sfx)
        print("C69_RUN ", JSON.stringify({"run": name, "stage": r.stage, "team": r.team, "outcome": res.outcome,
            "sec": snappedf(res.sec, 0.01), "cues": res.cues.size(), "per_cue": per, "peak_db": snappedf(mix.peak_db, 0.01),
            "peak_sec": snappedf(mix.peak_sec, 0.01), "max_voices": mix.max_voices, "skipped": mix.skipped}))
        print("C69_EVENTS ", name, " ", JSON.stringify(res.events))
        if out != "":
            var f := FileAccess.open(out.path_join(name + ".json"), FileAccess.WRITE)
            f.store_string(JSON.stringify({"run": name, "cues": res.cues}))
            f.close()
    quit(0)
