extends SceneTree
# K06a headless tests for the local profile and its settlement:
#  - ECO-01: a 1-1 victory without gear books 164 coins and (KES-C-101) 80 XP on each fielded
#    hero (40 on a replay, the stage's first clear XP); the first clear badge
#    only on the first win; reopening the result, the map and back, or settling the same
#    run_id again books nothing; a new run gets the normal reward again.
#  - restart: coins, XP, first clears, best stars, unlocks and the team come back from the
#    file in a new flow and in a new battle scene.
#  - SAVE-01: a commit stopped at each step (half written temp, complete temp, backup
#    copied) opens as the state before or after the commit, never a mix, and replaying the
#    interrupted settlement never books twice; a real child process SIGKILLed while it
#    keeps committing (k06a_writer.gd) always leaves a complete, consistent profile.
#  - damaged files (truncated, checksum, garbage, bad fields) are kept aside, never
#    silently reset, the newest complete copy is used and the player sees a notice; a save
#    from a newer schema is left untouched. KES-C-101: a save of an older schema (1, 10) is not
#    read: the files are renamed aside (kept, never read again) and a new profile starts with
#    Bruno at level 1, 旋风斩 learned, only 1-1 open, no coins and no tickets.
#   godot --headless --path game --script res://tests/k06a_save.gd
const Unlocks = preload("res://src/meta/unlocks.gd")
const WaveContent = preload("res://tests/lib/wave_content.gd")  # KES-C-30: old timed-wave stages
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Profile = preload("res://src/meta/profile.gd")
const Progression = preload("res://src/meta/progression.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const ROOT := "user://k06a_test"
const WIN := 50
var failures := 0
var data: Dictionary
var kills_mid_commit := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

# KES-C-100: gear.json ships the new gear on; this test checks the old three-slot gear, workshop and
# first clear badges (still there behind the switch), so it runs with the switch off (Gear.test_off).
const GearSwitch = preload("res://src/meta/gear.gd")

func _initialize():
    GearSwitch.test_off = true
    Unlocks.all_open = true      # KES-C-80: every feature open, no intros (tests/c80_unlocks.gd checks the opening)
    run.call_deferred()

func run():
    data = WaveContent.load_all()
    test_fresh()
    test_eco01()
    test_abandon()
    test_restart()
    test_team_saved()
    test_faults()
    test_damaged()
    test_newer()
    test_wipe()
    test_bad_team()
    test_write_failure()
    await test_view_restart()
    test_kill()
    wipe(ROOT)
    print("K06A_SAVE failures=%d" % failures)
    quit(1 if failures else 0)

# ---- helpers ----

func wipe(dir: String):
    if not DirAccess.dir_exists_absolute(dir):
        return
    for f in DirAccess.get_files_at(dir):
        DirAccess.remove_absolute(dir.path_join(f))
    for d in DirAccess.get_directories_at(dir):
        wipe(dir.path_join(d))
    DirAccess.remove_absolute(dir)

func fresh_dir(name: String) -> String:
    var d := ROOT.path_join(name)
    wipe(d)
    DirAccess.make_dir_recursive_absolute(d)
    return d

func pid_fn() -> Callable:
    return BattleFlow.new_id.bind("p")

func open(dir: String, repair := true) -> Dictionary:
    return SaveStore.new(dir).open_profile(data, pid_fn(), repair)

func files(dir: String) -> Array:
    var a := Array(DirAccess.get_files_at(dir))
    a.sort()
    return a

# Plays the current stage standing still (always picks 急速) until the result opens.
func play(f) -> Dictionary:
    var rush: Rect2 = BattleFlow.rect(f.ui.layout.choice_cards.rush)
    # KES-C-66: no time limit; a cap for the test only.
    for i in range(20000):
        if f.overlay == "choice":
            f.press(rush.get_center(), 0)
        f.step()
        if f.overlay == "result":
            break
    return f.result_model()

# Shortcut win for flow checks that do not need a real battle: no kills, so it pays only
# the win bonus (WIN coins) and the stage XP.
func win(f, hp := 300, ticks := 3000):
    f.sim.team_hp = hp
    f.sim.tick_count = ticks
    f.sim._finish("victory", "clear")
    f.step()

# All the XP a hero has had (its levels' XP plus what it holds now).
func hero_xp(b: Dictionary, id: String) -> int:
    var e := Heroes.entry(b, id, data)
    var n := int(e.xp)
    for l in range(1, int(e.level)):
        n += Heroes.need(data, l)
    return n

# Ledger sums and dedup lists agree with the wallet and Bruno's XP (a profile is never half applied).
func consistent(b: Dictionary, what: String):
    var coins := 0
    var xp := 0
    var runs := []
    for e in b.ledger:
        coins += int(e.coins)
        xp += int(e.get("heroes_xp", {}).get("bruno", {}).get("xp", 0))
        runs.append(e.run)
    check(int(b.wallet.coins) == coins and hero_xp(b, "bruno") == xp, "%s: wallet %d / Bruno's XP %d match the ledger %d / %d" % [what, b.wallet.coins, hero_xp(b, "bruno"), coins, xp])
    check(b.settled.slice(b.settled.size() - runs.size()) == runs, what + ": every receipt is in the dedup list")
    var firsts: Array = b.ledger.filter(func(e): return e.first != "")
    check(firsts.size() == (1 if Profile.first_done(b, "pine_01") else 0) and Progression.total(b, "twin") <= 1,
        what + ": first clear booked at most once")

# ---- tests ----

func test_fresh():
    var f = BattleFlow.new(WaveContent.load_all())
    check(f.store.dir == "" and f.save_notice == "" and f.overlay == "", "default flow keeps the profile in memory")
    check(f.coins() == 0 and hero_xp(f.profile, "bruno") == 0 and f.first_clear_open("pine_01"), "fresh profile: no coins, no XP, first clear open")
    check(f.profile.schema == Profile.SCHEMA and f.profile.team == {"lead": "bruno", "aids": ["penny", "nick"]}, "fresh profile: schema and default team")
    check(f.run_id.begins_with("run-") and f.run_id.length() == 20, "each run has a run_id")
    var first_id: String = f.run_id
    f.new_run()
    check(f.run_id != first_id, "a new run gets a new run_id")
    check(Profile.check(f.profile) == "", "fresh profile passes the shape check")

# ECO-01 on the real 1-1 battle (standing still, no gear).
func test_eco01():
    var f = BattleFlow.new(WaveContent.load_all())
    check(f.sim.opts.get("gear", []).is_empty(), "no gear in the run")
    var m := play(f)
    check(m.outcome == "victory", "1-1 standing still is won (%s %s)" % [m.outcome, m.reason])
    check(m.gold == 164 and m.xp == 80 and m.first_clear == "twin" and m.first_clear_name == "双翼徽记", "ECO-01: 164 coins, 80 XP, twin badge")
    # K06b: the win also drops a normal template (booked after the badge).
    # C-33: every drop is kept as a copy, repeats included.
    var copies := 0
    for id in f.profile.gear.stock:
        copies += Progression.total(f.profile, id)
    check(f.coins() == 164 and hero_xp(f.profile, "bruno") == 80 and hero_xp(f.profile, "penny") == 80 and Progression.count(f.profile, "twin", 0) == 1 and Progression.total(f.profile, "twin") == 1
        and copies == 1 + f.receipt.drops.size(), "booked into the profile")
    check(f.receipt.run == f.run_id and f.receipt.first_key.ends_with("/pine_01/first"), "receipt keyed by run_id, first by profile/stage/first")
    var rev: int = f.profile.rev
    # Reopening the result, or going home from it, books nothing more.
    f._open_result()
    check(f.result_model() == m and f.coins() == 164 and f.profile.ledger.size() == 1, "result reopened: same receipt, no second booking")
    f.open_home()
    f.open_map()
    f.back()
    check(f.overlay == "home" and f.coins() == 164 and f.profile.ledger.size() == 1, "home and the map book nothing more")
    var again: Dictionary = Profile.settle(f.profile, f.run_id, f.sim.result(), "twin", f.store.cfg)
    check(again.duplicate and again.receipt == f.receipt and again.body == f.profile, "same run_id settled again: duplicate, body unchanged")
    check(f.profile.rev == rev, "no extra write for a reopened result")
    # A new run of the same stage: normal reward, no badge.
    f.retry()
    check(f.sim.opts.first_clear == false, "replay: first clear closed")
    m = play(f)
    check(m.outcome == "victory" and m.gold == 164 and m.xp == 40 and m.first_clear == "" and m.first_clear_name == "",
        "new run: 164 coins, 40 XP (replay half), no badge")
    check(f.coins() == 328 and hero_xp(f.profile, "bruno") == 120 and Progression.total(f.profile, "twin") == 1 and f.profile.ledger.size() == 2, "two wins booked")
    # The run's own preview cannot make a second badge either.
    var fake: Dictionary = f.sim.result()
    fake.first_clear = "twin"
    var s: Dictionary = Profile.settle(f.profile, "run-other", fake, "twin", f.store.cfg)
    check(s.receipt.first == "" and Progression.total(s.body, "twin") == 1, "first clear decided by the profile, not the run")
    consistent(f.profile, "ECO-01")
    # Defeat: kill and wave gold only, XP for the progress made (none here), first clear not used up.
    var g = BattleFlow.new(WaveContent.load_all())
    g.new_run("pine_02")
    g.sim.kills = 0
    g.quit()
    var d: Dictionary = g.result_model()
    check(d.outcome == "defeat" and d.xp == 0 and hero_xp(g.profile, "bruno") == 0 and g.first_clear_open("pine_02"), "defeat at once: no XP, first clear open")

func test_abandon():
    var f = BattleFlow.new(WaveContent.load_all())
    for i in range(60 * 25):
        if f.overlay == "choice":
            f.press(BattleFlow.rect(f.ui.layout.choice_cards.rush).get_center(), 0)
        f.step()
    var kept: int = f.kept_gold()
    check(kept > 0, "some gold earned before retrying (%d)" % kept)
    f.pause()
    f.press(BattleFlow.rect(f.ui.layout.panel_buttons.retry).get_center(), 0)
    check(f.press(BattleFlow.rect(f.ui.layout.confirm_buttons.yes).get_center(), 0) == "retry", "retry confirmed")
    check(f.coins() == kept and f.profile.ledger.size() == 1 and f.profile.ledger[0].outcome == "defeat"
        and hero_xp(f.profile, "bruno") == int(f.profile.ledger[0].heroes_xp.bruno.xp),
        "retry from pause settles a defeat keeping %d gold, as the confirm text says" % kept)
    check(f.sim.tick_count == 0 and f.receipt.is_empty(), "then a fresh run")
    f.retry()
    check(f.profile.ledger.size() == 2 and f.profile.ledger[1].coins == 0, "retry at once: a 0-gold defeat, still booked once")

# AC1: win, quit the game, start again.
func test_restart():
    var dir := fresh_dir("restart")
    var f = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir)
    check(f.save_notice == "" and f.store.dir == dir, "empty folder: new profile, no notice")
    win(f, 200, 4200)
    var m: Dictionary = f.result_model()
    check(m.gold == WIN and m.xp == 80 and m.first_clear == "twin" and not m.save_failed, "1-1 won and saved")
    check(files(dir) == ["profile.bak", "profile.sav"] or files(dir) == ["profile.sav"], "only the profile and its backup on disk: %s" % [files(dir)])
    var g = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir)
    check(g.coins() == WIN and hero_xp(g.profile, "bruno") == 80 and Heroes.level(g.profile, "bruno", data) == 3, "restart: coins, XP and Bruno's level 3 back")
    check(not g.first_clear_open("pine_01") and g.first_clear_open("pine_02") and g.sim.opts.first_clear == false, "restart: first clear remembered")
    check(g.campaign.stars_of("pine_01") == {"clear": true, "hp": true, "time": true} and g.campaign.unlocked("pine_02"), "restart: best stars and unlock back")
    check(g.map_model()[1].unlocked and g.map_model()[0].count == 3, "restart: map shows them")
    var hm: Dictionary = g.home_model()
    check(not hm.level_on and hm.coins == 50 and hm.scrap == g.scrap(), "home top bar: coins, scrap; no expedition level (KES-C-101)")
    check(g.version_line() == "版本 0.5.0", "map corner shows the build version (C-27): " + g.version_line())
    check(g.profile.profile_id == f.profile.profile_id and g.profile.rev == f.profile.rev, "same profile, same rev")
    win(g, 100, 6000)
    check(g.result_model().first_clear == "" and g.coins() == 2 * WIN, "second win after restart: no badge, normal reward")
    var h = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir)
    check(h.coins() == 2 * WIN and hero_xp(h.profile, "bruno") == 120 and h.campaign.stars_of("pine_01").hp, "best kept item by item across restarts")
    consistent(h.profile, "restart")

func test_team_saved():
    var dir := fresh_dir("team")
    var f = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir)
    win(f)
    f.open_prepare()
    f.draft = {"lead": "nick", "aids": ["bruno", null]}
    check(f.start_team() == "start", "team changed")
    var g = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir)
    check(g.roster.team == {"lead": "nick", "aids": ["bruno", null]} and g.sim.team.lead == "nick", "restart: team back (%s)" % [g.roster.team])
    check(g.coins() == WIN, "team change kept the rewards")

# SAVE-01: stop the commit at each step as a kill would, then open and replay.
func test_faults():
    for fault in ["tmp_partial", "tmp_written", "backup_copied"]:
        var dir := fresh_dir("fault_" + fault)
        var f = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir)
        win(f)
        var before: Dictionary = f.profile.duplicate(true)
        f.retry()
        f.store.fault = fault
        win(f)
        var interrupted: String = f.run_id
        var after: Dictionary = Profile.settle(before, interrupted, f.sim.result(), "twin", f.store.cfg, data).body
        after.rev = before.rev + 1
        var o := open(dir)
        var b: Dictionary = o.body
        var expect := before if fault == "tmp_partial" else after
        check(b == Profile.normalize(expect.duplicate(true)), "%s: opens as the state %s the commit" % [fault, "before" if fault == "tmp_partial" else "after"])
        check(o.notice == "", "%s: an interrupted commit is not a damaged save" % fault)
        check(not FileAccess.file_exists(dir.path_join("profile.tmp")) and SaveStore.new(dir).read_file(dir.path_join("profile.sav")).ok,
            "%s: temp file gone, main file complete" % fault)
        consistent(b, fault)
        # The game restarts and the interrupted run is replayed: booked exactly once.
        var s: Dictionary = Profile.settle(b, interrupted, f.sim.result(), "twin", f.store.cfg, data)
        check(s.duplicate == (fault != "tmp_partial"), "%s: replay is %s" % [fault, "a duplicate" if fault != "tmp_partial" else "booked"])
        check(int(s.body.wallet.coins) == 2 * WIN and hero_xp(s.body, "bruno") == 120, "%s: after replay two wins booked, never three" % fault)
        var o2 := open(dir)
        check(o2.body == b and o2.source == "main", "%s: opening again changes nothing" % fault)

func corrupt(p: String, how: String):
    var raw := FileAccess.get_file_as_string(p)
    var out := raw
    match how:
        "truncate":
            out = raw.substr(0, raw.length() / 2)
        "flip":
            var i := raw.find("\"coins\": ") + 9
            out = raw.substr(0, i) + "9" + raw.substr(i)
        "swap":
            # Same length, one digit changed: only the checksum can tell.
            var i := raw.find("\"coins\": ") + 9
            out = raw.substr(0, i) + ("1" if raw[i] != "1" else "2") + raw.substr(i + 1)
        "garbage":
            out = "#~ not a save ~#"
        "field":
            var b: Dictionary = JSON.parse_string(raw.substr(raw.find("\n") + 1))
            b.wallet.coins = -5
            out = SaveStore.new("").encode(b)
    var f := FileAccess.open(p, FileAccess.WRITE)
    f.store_string(out)
    f.close()

func two_commits(dir: String) -> Dictionary:
    var f = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir)
    win(f)
    var first: Dictionary = f.profile.duplicate(true)
    f.retry()
    win(f)
    return {"first": first, "second": f.profile.duplicate(true)}

func test_damaged():
    for how in ["truncate", "flip", "swap", "garbage", "field"]:
        var dir := fresh_dir("damaged_" + how)
        var p := two_commits(dir)
        corrupt(dir.path_join("profile.sav"), how)
        var o := open(dir)
        check(o.notice == "recovered" and o.source == "backup", "%s main file: notice, backup used (%s)" % [how, o.notice])
        check(o.body == p.first, "%s: the previous complete version, coins %d" % [how, o.body.wallet.coins])
        check(FileAccess.file_exists(dir.path_join("profile.sav.bad-1")), "%s: damaged file kept aside, not deleted" % how)
        check(SaveStore.new(dir).read_file(dir.path_join("profile.sav")).ok, "%s: main file rewritten from the backup" % how)
        var g = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir)
        check(g.save_notice == "" and g.coins() == WIN, "%s: next start is clean" % how)
    # Both copies unreadable: a new profile, nothing deleted, the player is told.
    var dir := fresh_dir("damaged_all")
    two_commits(dir)
    corrupt(dir.path_join("profile.sav"), "garbage")
    corrupt(dir.path_join("profile.bak"), "truncate")
    var f = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir)
    check(f.save_notice == "reset" and f.coins() == 0 and f.overlay == "notice", "nothing readable: reset with a notice")
    check(f.notice_text() == "存档损坏无法读取，已另存旧文件并重新开始", "reset notice text")
    var names := files(dir)
    check(names.has("profile.sav.bad-1") and names.has("profile.bak.bad-1") and names.has("profile.sav"), "damaged files kept: %s" % [names])
    # The notice holds the battle until 知道了.
    check(f.step().is_empty() and f.sim.tick_count == 0, "notice holds time")
    check(f.press(Vector2(20, 20), 0) == "blocked", "notice swallows other presses")
    check(f.press(f.layout("notice_ok").get_center(), 0) == "notice_ok" and f.overlay == "", "知道了 closes it")
    f.step()
    check(f.sim.tick_count == 1, "battle runs after the notice")
    # Damaged main without any backup, the back key also closes the notice.
    dir = fresh_dir("damaged_single")
    var g = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir)
    win(g)
    corrupt(dir.path_join("profile.sav"), "flip")
    var h = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir)
    check(h.save_notice == "reset" and h.back() == "notice_ok" and h.overlay == "", "single damaged file: reset notice, back closes it")
    # A leftover half temp file after a kill is no damage at all.
    dir = fresh_dir("leftover_tmp")
    g = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir)
    win(g)
    var t := FileAccess.open(dir.path_join("profile.tmp"), FileAccess.WRITE)
    t.store_string("KESTREL-SAVE 00 12\n{\"schem")
    t.close()
    h = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir)
    check(h.save_notice == "" and h.coins() == WIN and not FileAccess.file_exists(dir.path_join("profile.tmp")), "half temp file: ignored and removed")

func test_newer():
    var dir := fresh_dir("newer")
    var b := Profile.fresh(data, SaveStore.load_config(), "p-future")
    b.schema = Profile.SCHEMA + 1
    b.wallet.coins = 777
    var raw := SaveStore.new("").encode(b)
    var w := FileAccess.open(dir.path_join("profile.sav"), FileAccess.WRITE)
    w.store_string(raw)
    w.close()
    var f = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir)
    check(f.save_notice == "newer" and f.store.read_only and f.coins() == 0, "newer schema: notice, played unsaved")
    check(f.notice_text() == "存档来自更新的版本，本次进度不会保存", "newer notice text")
    f.overlay = ""
    win(f)
    check(f.coins() == WIN and not f.result_model().save_failed, "the session still plays")
    check(FileAccess.get_file_as_string(dir.path_join("profile.sav")) == raw and files(dir) == ["profile.sav"], "the newer file is left untouched")

func write_v1(dir: String) -> String:
    var v1 := {
        "schema": 1, "rev": 7, "content": "1.0.0",
        "team": {"lead": "bruno", "aids": ["nick", "penny"], "level": 2, "xp": 140},
        "heroes": {"bruno": {"stars": 1, "shards": 0}},
        "wallet": {"coins": 300, "scrap": 5, "blue": 0, "gold": 0, "selector": 0},
        "gear": {"owned": ["twin"], "preset": {}}, "talents": {},
        "stars_by_stage": {"pine_01": {"clear": true, "hp": true, "time": false}, "pine_02": 3},
        "flags": {"first:pine_01": true}, "ledger": [{"id": "old"}],
    }
    var text := JSON.stringify(v1, " ")
    var w := FileAccess.open(dir.path_join("profile.sav"), FileAccess.WRITE)
    w.store_string(text)
    w.close()
    return text

# A schema 10 body as 0.3.x wrote it (team level 4, 3 talents lit, 1-3 won, 900 coins).
func v10_body() -> Dictionary:
    return {"schema": 10, "rev": 40, "content": "1.0.0", "profile_id": "p-old", "team": {"lead": "bruno", "aids": ["penny", null]},
        "team_slots": 2, "level": 4, "xp": 55, "wallet": {"coins": 900, "scrap": 30, "blue": 12},
        "heroes": {"owned": {"bruno": {"stars": 2, "shards": 5}, "penny": {"stars": 1, "shards": 0}}, "loans": {"nick": "tutorial"}},
        "gear": {"stock": {"twin": [1, 0, 0, 0, 0]}, "worn": {}}, "talents": {"strike": 2, "vigor": 1, "haste": 1},
        "talent_refund": 0, "talent_free_reset": 0,
        "stages": {"pine_01": {"stars": {"clear": true, "hp": true, "time": true}, "first": true},
            "pine_02": {"stars": {"clear": true, "hp": false, "time": false}, "first": true},
            "pine_03": {"stars": {"clear": true, "hp": false, "time": false}, "first": true}},
        "settled": [], "ledger": [], "ops": [], "intros": [], "bestiary": {"goblin": 1, "ogre": 1}}

# KES-C-101 清档 (design KES-C-94 section 8, C-94#37): an older schema is renamed aside, never read,
# and the game starts a new profile.
func test_wipe():
    var dir := fresh_dir("v10")
    var store := SaveStore.new(dir)
    var raw := store.encode(v10_body())
    for ext in ["sav", "bak"]:
        var w := FileAccess.open(dir.path_join("profile." + ext), FileAccess.WRITE)
        w.store_string(raw)
        w.close()
    var real := Content.load_all()       # the shipped start (WaveContent opens every slot)
    var o := SaveStore.new(dir).open_profile(real, pid_fn())
    var b: Dictionary = o.body
    check(o.notice == "wiped" and o.source == "new" and int(o.migrated_from) == 10, "schema 10: notice wiped, a new profile")
    check(files(dir).has("profile.sav.old-v10") and files(dir).has("profile.bak.old-v10"), "the old files renamed aside: %s" % [files(dir)])
    check(FileAccess.get_file_as_string(dir.path_join("profile.sav.old-v10")) == raw, "the old save kept byte for byte")
    check(b.schema == Profile.SCHEMA and b.profile_id != "p-old" and b.stages.is_empty() and int(b.wallet.coins) == 0
        and not b.wallet.has("blue") and int(b.wallet.scrap) == 0 and b.gear.stock.is_empty() and b.bestiary.is_empty(),
        "new profile: nothing of the old one (coins, stages, gear, bestiary)")
    check(b.heroes.owned.keys() == ["bruno"] and b.heroes.loans.is_empty() and b.team == {"lead": "bruno", "aids": [null, null]}
        and int(b.team_slots) == 1, "Bruno alone, one slot, no trial loans")
    var e := Heroes.entry(b, "bruno", data)
    check(int(e.level) == 1 and int(e.xp) == 0 and e.nodes == {"w_whirlwind": 1} and e.slots == ["whirlwind", null, null]
        and Heroes.points_free(e, data, "bruno") == 1, "Bruno 1 级, 旋风斩 learned and slotted, 1 talent point")
    check(not b.has("level") and not b.has("xp") and not b.has("talents") and not b.has("talent_refund"), "no team level, XP or old tree")
    check(FileAccess.get_file_as_string(dir.path_join("profile.sav")).begins_with("KESTREL-SAVE ") and SaveStore.new(dir).read_file(dir.path_join("profile.sav")).ok,
        "the new profile is written at once")
    var o2 := SaveStore.new(dir).open_profile(real, pid_fn())
    check(o2.notice == "" and o2.source == "main" and o2.body == b, "second start: the new profile, no notice")
    check(files(dir).filter(func(x): return x.contains("old-v")).size() == 2, "the old files stay")
    var f = BattleFlow.new(Content.load_all(), {}, ROOT.path_join("settings.cfg"), fresh_dir_with_v10())
    check(f.save_notice == "wiped" and f.overlay == "notice" and f.notice_text() == "游戏大改版 · 旧存档已重置" and f.notice_button() == "开始新档",
        "the game shows 游戏大改版 · 旧存档已重置 with 开始新档: " + f.notice_text())
    check(f.first_clear_open("pine_01") and not f.campaign.unlocked("pine_02") and f.coins() == 0, "only 1-1 open")
    # Schema 1 (plain JSON) is just as old: kept aside too.
    var d1 := fresh_dir("v1")
    var text := write_v1(d1)
    var o1 := open(d1)
    check(o1.notice == "wiped" and int(o1.migrated_from) == 1 and FileAccess.get_file_as_string(d1.path_join("profile.sav.old-v1")) == text,
        "schema 1: kept aside as it was, new profile")
    # A second old file of the same name: a number is added, nothing overwritten.
    var w2 := FileAccess.open(d1.path_join("profile.sav"), FileAccess.WRITE)
    w2.store_string(text)
    w2.close()
    var keep := FileAccess.get_file_as_string(d1.path_join("profile.sav.old-v1"))
    open(d1)
    check(files(d1).has("profile.sav.old-v1-2") and FileAccess.get_file_as_string(d1.path_join("profile.sav.old-v1")) == keep, "old-v1-2 beside old-v1")
    check(Profile.migrate({"rev": 1}, data, "p").code == "bad" and Profile.migrate({"schema": "1"}, data, "p").code == "bad", "no schema number: bad")
    check(Profile.migrate({"schema": Profile.SCHEMA + 1}, data, "p").code == "newer", "unknown higher schema: newer")
    check(Profile.migrate({"schema": 10}, data, "p").code == "old" and Profile.migrate({"schema": Profile.SCHEMA}, data, "p").ok, "older: old; current: read")

func fresh_dir_with_v10() -> String:
    var d := fresh_dir("v10_flow")
    var w := FileAccess.open(d.path_join("profile.sav"), FileAccess.WRITE)
    w.store_string(SaveStore.new(d).encode(v10_body()))
    w.close()
    return d

func test_bad_team():
    var dir := fresh_dir("bad_team")
    var f = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir)
    win(f)
    var b: Dictionary = f.profile.duplicate(true)
    b.team = {"lead": "nobody", "aids": []}
    check(f.store.commit(b).ok, "write a team that is no longer valid")
    var g = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir)
    check(g.save_notice == "team" and g.roster.team == {"lead": "bruno", "aids": ["penny", "nick"]} and g.coins() == WIN,
        "invalid saved team: default team, rewards kept, notice")

func test_write_failure():
    var dir := fresh_dir("readonly")
    var f = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir)
    win(f)
    var rev: int = f.profile.rev
    # The disk refuses the write.
    f.retry()
    f.store.fault = "write_fail"
    win(f)
    var m: Dictionary = f.result_model()
    check(m.save_failed and f.save_dirty and f.coins() == 2 * WIN, "write failed: shown on the result, live state kept")
    check(f.text("save_failed") == "保存失败，下一局开始前会再试", "save failed text")
    var on_disk: Dictionary = open(dir).body
    check(on_disk.rev == rev and int(on_disk.wallet.coins) == WIN and files(dir) == ["profile.sav"], "file keeps the last complete version")
    f.store.fault = ""
    f.retry()
    check(not f.save_dirty and int(open(dir).body.wallet.coins) == 2 * WIN, "written before the next run")
    consistent(open(dir).body, "after retrying the write")

func test_view_restart():
    var dir := fresh_dir("view")
    var view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = dir
    root.add_child(view)
    check(view.flow.store.dir == dir, "scene uses its save folder")
    # KES-C-48: the scene opens on home; 出战 starts 1-1.
    check(view.flow.overlay == "home" and view.press(view.flow.layout("home_go").get_center(), 1) == "go", "出战 from home")
    win(view.flow)
    view.tick(1.0 / 60)
    await process_frame
    root.remove_child(view)
    view.free()
    var again = load("res://scenes/battle.tscn").instantiate()
    again.manual = true
    again.save_dir = dir
    root.add_child(again)
    var f = again.flow
    # KES-C-74: the shipped 1-1 pays its own win gold (stage pay), not the fixture's WIN.
    # KES-C-116: 1-1 is a dungeon now: its dungeon block's pay.
    var st1: Dictionary = Content.find_stage(f.data.battle, "pine_01")
    var win1 := int(st1.get("dungeon", st1).get("pay", {}).get("win", WIN))
    check(f.coins() == win1 and hero_xp(f.profile, "bruno") == 80 and not f.first_clear_open("pine_01") and f.campaign.cleared("pine_01"), "new scene: profile back")
    var home: Dictionary = f.home_model()
    check(f.overlay == "home" and home.coins == win1 and home.tickets == f.tickets() and home.tickets > 0 and home.go == "pine_02",
        "new scene opens on home with the saved coins and tickets, 出战 offers 1-2")
    f.home_go()
    win(f)
    f.open_home()
    f.open_map()
    again.tick(1.0 / 60)
    await process_frame
    check(f.overlay == "map" and again.layer_log.size() == again.layers().size(), "map drawn")
    # The notice overlay draws too.
    f.save_notice = "recovered"
    f.overlay = "notice"
    again.tick(1.0 / 60)
    await process_frame
    check(again.layer_log.size() == again.layers().size(), "notice drawn")
    root.remove_child(again)
    again.free()
    check(BattleFlow.SAVE_DIR == SaveStore.load_config().dir, "the game saves where save.json says")

# SAVE-01 with real forced exits: a child Godot keeps booking 1-1 wins and is killed with
# SIGKILL at a random moment, eight times in a row on the same folder.
func test_kill():
    var dir := fresh_dir("kill")
    var abs_dir := ProjectSettings.globalize_path(dir)
    var exe := OS.get_executable_path()
    var proj := ProjectSettings.globalize_path("res://")
    var rng := RandomNumberGenerator.new()
    rng.seed = 6
    var last_rev := 0
    var last_coins := 0
    for i in range(8):
        var pid := OS.create_process(exe, ["--headless", "--path", proj, "--script", "res://tests/k06a_writer.gd", "--", abs_dir, "15"])
        check(pid > 0, "writer started")
        # Wait until this writer has committed something, then kill it a moment later.
        var t0 := Time.get_ticks_msec()
        while Time.get_ticks_msec() - t0 < 15000:
            var peek := open(dir, false)
            if int(peek.body.rev) > last_rev and peek.source == "main":
                break
            OS.delay_msec(5)
        OS.delay_msec(rng.randi_range(0, 40))
        var killed := OS.kill(pid)
        check(killed == OK, "writer %d killed" % i)
        OS.delay_msec(50)   # SIGKILL; OS.kill already reaps the child
        if FileAccess.file_exists(dir.path_join("profile.tmp")):
            kills_mid_commit += 1
        var o := open(dir)
        var b: Dictionary = o.body
        check(o.notice == "" and Profile.check(b) == "", "kill %d: complete profile, no damage notice (%s)" % [i, o.notice])
        check(int(b.rev) >= last_rev and int(b.wallet.coins) >= last_coins, "kill %d: nothing committed is lost" % i)
        var n := int(b.wallet.coins) / 164
        check(int(b.wallet.coins) == 164 * n and b.ledger.all(func(e): return int(e.xp) == 20) and n == int(b.rev), "kill %d: %d wins, 164 coins and 20 XP each, one rev each" % [i, n])
        var firsts: int = b.ledger.filter(func(e): return e.first != "").size()
        check(b.gear.stock.keys() == ["twin"] and Progression.total(b, "twin") == 1 and Profile.first_done(b, "pine_01") and firsts <= 1 and (firsts == 1 or n > b.ledger.size()),
            "kill %d: badge once" % i)
        check(b.settled.slice(b.settled.size() - b.ledger.size()) == b.ledger.map(func(e): return e.run), "kill %d: receipts deduplicated" % i)
        last_rev = int(b.rev)
        last_coins = int(b.wallet.coins)
    check(last_rev >= 8, "every writer committed (rev %d)" % last_rev)
    print("K06A_KILL kills=8 wins=%d rev=%d tmp_left_at_kill=%d" % [last_coins / 164, last_rev, kills_mid_commit])
