extends SceneTree
# KES-C-122 evidence tool (not in check.py): writes the 0.6.0 save fixture
# tests/fixtures/c122_profile_060.sav. Run it on the 0.6.0 tree (main 554a334, before KES-C-122)
# so the file is exactly what 0.6.0 writes; tests/c122_showcase.gd then opens it with this build
# (the card's check: an install over 0.6.0 keeps the heroes, shards, tickets and cleared stages).
# Through the game's own flow: 1-1 .. 1-5 won (佩妮 and 尼克 given by 1-2 and 1-4), the 编队 and
# 酒馆 intros walked off, 30 tickets, then in the formal tavern a ten pull with scripted rolls
# (阿斯特拉, 佩妮 twice, 尼克 and 布鲁诺: shards and star ups) and a single pull, so tickets, shards, pity and
# the tavern record are all non-trivial.
#   git worktree add <tmp> 554a334 && cp game/tests/c122_save060_writer.gd <tmp>/game/tests/
#   "$GODOT_BIN" --headless --path <tmp>/game --script res://tests/c122_save060_writer.gd -- <out dir>
#   cp <out dir>/profile.sav game/tests/fixtures/c122_profile_060.sav
const BattleFlow = preload("res://src/ui/battle_flow.gd")
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    run.call_deferred()

func win(f, id: String):
    f.new_run(id)
    f.sim.tick_count = 1200
    f.sim._finish("victory", "clear")
    f.step()

# Rolls for the tavern: tier rolls (0 UR, 1000 SSR, 9999 SR) and the hero picks within a tier in turn.
func scripted(tier_rolls: Array, idx: Array = []) -> Callable:
    var st := {"t": 0, "h": 0}
    return func(mx: int) -> int:
        if mx == 9999:
            var r: int = tier_rolls[mini(st.t, tier_rolls.size() - 1)]
            st.t += 1
            return r
        var k: int = idx[st.h] if st.h < idx.size() else 0
        st.h += 1
        return mini(k, mx)

func run():
    var args := OS.get_cmdline_user_args()
    var out: String = ProjectSettings.globalize_path(args[0]) if args.size() > 0 else OS.get_user_data_dir().path_join("c122_save060")
    DirAccess.make_dir_recursive_absolute(out)
    for f in DirAccess.get_files_at(out):
        DirAccess.remove_absolute(out.path_join(f))
    var f = BattleFlow.new({}, {}, out.path_join("settings.cfg"), out)
    for id in ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]:
        win(f, id)
        check(f.overlay == "result", "%s won" % id)
        f.open_home()
        var n := 0
        while (f.intro_id != "" or not f.intro_model().is_empty()) and n < 20:
            f._intro_end()
            n += 1
    var tk := str(f.data.progression.recruit_tickets.ticket)
    f.profile.wallet[tk] = 30
    f.save()
    check(f.open_tavern(), "the formal tavern opens")
    var t = f.tavern
    t.source = scripted([9999, 1000, 1000, 0, 1000, 9999, 1000, 9999, 1000, 1000], [0, 0, 0, 0, 1, 0, 1, 0, 0, 1])
    check(t.pull(10) == "pulled", "a ten pull")
    t.skip()
    t.source = scripted([9999])
    t.state = "main"
    check(t.pull(1) == "pulled", "a single pull")
    t.skip()
    f.close_tavern() if f.has_method("close_tavern") else null
    var p: Dictionary = f.profile
    print("C122_SAVE060 version=%s schema=%s owned=%s wallet=%s stages=%s intros=%s" % [ProjectSettings.get_setting("application/config/version"),
        p.schema, p.heroes.owned.keys(), p.wallet, p.stages.keys(), p.intros])
    print("C122_SAVE060 out=%s failures=%d" % [out.path_join("profile.sav"), failures])
    quit(1 if failures else 0)
