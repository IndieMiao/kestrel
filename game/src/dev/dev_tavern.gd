extends "res://src/meta/tavern_flow.gd"
# K07 dev test pool (docs/04 本地测试档). Development builds only: the formal export
# presets exclude src/dev/ and data/dev_*.json, and BattleFlow only offers the map's
# "测试池" entry when this script can be loaded. The formal tavern (KES-C-35) is the base
# class, src/meta/tavern_flow.gd, on the formal profile.
#
# Everything here reads and writes its own test profile, <save dir>/dev_tavern.sav
# (data/dev_tavern.json save_file) through a second SaveStore; the formal profile.sav is
# never opened. The test profile is a profile body plus the tavern section
# (src/meta/tavern.gd), with its own heroes, team and tickets. "重置测试档" (after a confirm)
# writes a fresh one holding the configured blue and gold tickets; a new or unreadable
# test profile starts the same way. Every screen carries the red "开发测试池" badge.
#
# Extra over the base flow: "试玩" (BattleFlow.start_trial fields the test team in a trial
# battle that books nothing anywhere), "重置测试档" and its "confirm" state.
const SaveStore = preload("res://src/meta/save_store.gd")
const DEV_CONFIG_PATH := "res://data/dev_tavern.json"

var store                         # SaveStore on the test profile file

static func dev_config(path := DEV_CONFIG_PATH) -> Dictionary:
    var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
    assert(parsed is Dictionary, "cannot parse " + path)
    return parsed

# save_dir "" keeps the test profile in memory. save_cfg is save.json; only the file name
# changes, so the test profile uses the same format, commit order and recovery.
func _init(content: Dictionary, save_dir: String, tavern_cfg: Dictionary, save_cfg: Dictionary, config: Dictionary = {}):
    super(content, tavern_cfg, config if not config.is_empty() else dev_config())
    var sc: Dictionary = save_cfg.duplicate(true)
    sc.file = str(cfg.save_file)
    assert(sc.file != str(save_cfg.file), "test profile must not share the formal file")
    store = SaveStore.new(save_dir, sc)
    open()

func _commit(b: Dictionary) -> Dictionary:
    return store.commit(b)

func buttons() -> Array:
    return ["single", "multi", "records", "trial", "reset", "back"]

# ---- test profile ----

func open():
    var opened: Dictionary = store.open_profile(data, _profile_id)
    body = opened.body
    notice = ""
    var fresh: bool = opened.source in ["new", "memory"]
    if fresh or Tavern.check(body) != "":
        if opened.notice == "reset" or not fresh:
            notice = text("save_reset")
        reset()
    state = "main"

func _profile_id() -> String:
    return "dev-" + Crypto.new().generate_random_bytes(8).hex_encode()

# A fresh test profile with the configured tickets; written at once. False when the write
# failed (the fresh body is still used for this session).
func reset() -> bool:
    var b: Dictionary = Tavern.with_state(Profile.fresh(data, store.cfg, _profile_id()))
    # KES-C-47: the test pool tries full teams, so its test profile has every slot open.
    b.team_slots = TeamRules.MAX_SLOTS
    b.team = TeamRules.from_slots(TeamRules.slots(data.follow.team))
    # KES-C-101: the shipped start has no loans any more; the test pool keeps lending the rest of
    # its full test team (as the old tutorial loans did), so 试玩 can field it at once.
    for id in TeamRules.slots(b.team):
        if id != null and not b.heroes.owned.has(id):
            b.heroes.loans[id] = "tutorial"
    for k in cfg.grant:
        b.wallet[k] = int(cfg.grant[k])
    b.rev = int(body.get("rev", 0))
    var w: Dictionary = store.commit(b)
    body = w.body if w.ok else b
    order = {}
    state = "main"
    return w.ok

func open_slots() -> int:
    return TeamRules.MAX_SLOTS

func team() -> Dictionary:
    return body.team.duplicate(true)

# ---- input ----

# "trial" (BattleFlow starts the trial run) and "reset" (opens the confirm).
func _press_main_extra(p: Vector2) -> String:
    if layout("trial").has_point(p):
        return "trial"
    if layout("reset").has_point(p):
        state = "confirm"
        return "reset"
    return ""

# "confirm": "confirm_reset" or "cancel".
func _press_other(p: Vector2) -> String:
    if state == "confirm":
        var L: Dictionary = cfg.layout
        if rect(L.confirm.yes).has_point(p):
            reset()
            notice = ""
            return "confirm_reset"
        if rect(L.confirm.no).has_point(p):
            state = "main"
            return "cancel"
    return "blocked"
