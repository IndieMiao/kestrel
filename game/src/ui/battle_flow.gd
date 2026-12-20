extends RefCounted
# K03b 1-1 flow: owns one BattleSim run plus its RallyInput, the HUD overlays and their
# touch routing. No Node access, so headless tests drive it with screen positions.
# K05a: the run's stage is stage_id; a victory offers "下一关" when ui.json stage_order has a
# later stage (1-1 -> 1-2). Retry replays the same stage.
# K05b: 1-3 joins stage_order; every result judges the three stage stars and records them
# in a session Campaign (best kept per item); "选关" on the result opens the campaign map,
# where a stage can be started once the stage before it has been won.
#
# Overlays: "" (fighting), "pause", "confirm" (retry or quit from pause), "choice"
# (wave 2 pick), "result", "map" (K05b stage select, opened from the result) and "prepare"
# (K04 team change before the next battle, opened from the result). Any overlay swallows
# touches that miss its buttons, so a press on a panel never moves the squad. The pause
# button wins even while another finger steers (docs/02). The view only draws
# hud()/result_model()/prepare_model()/map_model() and forwards input.
# The team cannot change during a battle; a new team starts a fresh run.
# K03d: the pause panel's sound toggle is kept in a ConfigFile (settings_path), so it
# survives a restart.
# K06a: the profile (team, coins, XP, first clears, best stars, settlement ledger) is kept
# by SaveStore under save_dir (BattleFlow.new(..., "") keeps it in memory for tests).
# Each run gets a run_id; the result books it once (Profile.settle), the first clear badge
# once per stage. Retry or quit from the pause panel settle the run as a defeat that keeps
# kill and wave gold, as the confirm text says. A failed write keeps the live state, shows
# a line on the result and is tried again before the next run. A damaged or newer save
# opens the "notice" overlay before the first battle.
# K07: in development builds the map has a "酒馆" button opening the dev tavern overlay
# ("tavern", src/dev/dev_tavern.gd, loaded only if present; formal exports leave src/dev out,
# so the button is not there). The tavern keeps its own test profile and never touches
# this flow's profile. Its "试玩" starts a trial run with the test team: same battle, but the
# result books nothing (no coins, XP, first clear, stars or unlocks) and offers no next stage.
const BattleSim = preload("res://src/battle/battle_sim.gd")
const RallyInput = preload("res://src/battle/rally_input.gd")
const Content = preload("res://src/battle/battle_content.gd")
const RosterState = preload("res://src/meta/roster_state.gd")
const TeamRules = preload("res://src/meta/team_rules.gd")
const Campaign = preload("res://src/meta/campaign.gd")
const Profile = preload("res://src/meta/profile.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const SLOT_KEYS := ["lead", "left", "right"]
const SETTINGS_PATH := "user://settings.cfg"
const SAVE_DIR := "user://save"
const DEV_TAVERN_PATH := "res://src/dev/dev_tavern.gd"

var data: Dictionary
var ui: Dictionary
var sim
var input
var overlay := ""
var confirm_action := ""          # "retry" or "quit" while overlay == "confirm"
var lift_mode := true
var sfx_on := true
var settings_path := SETTINGS_PATH
var stage_id := ""
var store                         # SaveStore (K06a)
var profile := {}                 # live profile body; the file holds the last committed rev
var save_notice := ""             # "" | recovered | reset | newer | team, shown once at start
var save_dirty := false           # the live profile has changes the last write did not keep
var run_id := ""
var receipt := {}                 # this run's ledger entry once settled
var runs := 0
var team_damage_by_unit := {}     # unit id -> damage taken this run (after shield)
var hero_names := {}              # hero id -> display name (roster.json)
var heroes_info := {}             # hero id -> roster.json entry
var roster                        # RosterState: owned heroes, loans, current team
var draft := {}                   # team being edited on the prepare screen
var pick_slot := -1               # selected slot index on the prepare screen, -1 none
var notice := ""                  # last rejection reason shown on the prepare screen
var campaign                      # session stars and unlocks (K05b)
var dev_tavern_path := DEV_TAVERN_PATH   # "" hides the dev tavern (as in a formal build)
var tavern = null                 # dev tavern flow while it has been opened (K07)
var trial := false                # this run is a tavern trial: nothing is booked
var trial_team := {}
var _result := {}

static func load_ui(path := "res://data/ui.json") -> Dictionary:
    var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
    assert(parsed is Dictionary, "cannot parse " + path)
    return parsed

static func rect(a: Array) -> Rect2:
    return Rect2(a[0], a[1], a[2], a[3])

func _init(content: Dictionary = {}, ui_cfg: Dictionary = {}, settings := SETTINGS_PATH, save_dir := ""):
    data = content if not content.is_empty() else Content.load_all()
    ui = ui_cfg if not ui_cfg.is_empty() else load_ui()
    lift_mode = bool(ui.lift_default)
    settings_path = settings
    sfx_on = bool(_settings().get_value("audio", "sfx_on", bool(ui.sfx_default)))
    stage_id = str(ui.stage)
    for h in data.roster:
        hero_names[h.id] = h.name
        heroes_info[h.id] = h
    roster = RosterState.new(data)
    campaign = Campaign.new(ui.stage_order)
    store = SaveStore.new(save_dir)
    var opened: Dictionary = store.open_profile(data, new_id.bind("p"))
    profile = opened.body
    save_notice = str(opened.notice)
    _apply_profile()
    new_run()
    if save_notice != "":
        overlay = "notice"

static func new_id(prefix: String) -> String:
    return prefix + "-" + Crypto.new().generate_random_bytes(8).hex_encode()

# Roster, team and campaign stars from the profile. A saved team that no longer passes
# TeamRules (content changed) falls back to the default team and says so.
func _apply_profile():
    roster.owned = profile.heroes.owned.duplicate(true)
    roster.loans = profile.heroes.loans.duplicate(true)
    if not roster.set_team(profile.team).ok:
        var r: Dictionary = roster.set_team(data.follow.team)
        profile = Profile.with_team(profile, roster.team)
        if save_notice == "":
            save_notice = "team"
        if not r.ok:
            push_warning("default team is not valid for the saved heroes")
    for id in profile.stages:
        campaign.best[id] = Profile.stars(profile, id)

# Writes the live profile as the next rev. False keeps save_dirty for a later try.
func save() -> bool:
    var w: Dictionary = store.commit(profile)
    if w.ok:
        profile = w.body
        save_dirty = false
    else:
        save_dirty = true
    return w.ok

func coins() -> int:
    return int(profile.wallet.coins)

func xp_total() -> int:
    return int(profile.xp)

func layout(key: String) -> Rect2:
    return rect(ui.layout[key])

func text(key: String) -> String:
    return str(ui.text[key])

# True while the profile has not yet booked the stage's first clear reward.
func first_clear_open(id := "") -> bool:
    return not Profile.first_done(profile, id if id != "" else stage_id)

# t: a tavern trial team ({} for a normal run with the profile's team).
func new_run(id := "", t: Dictionary = {}):
    if id != "":
        stage_id = id
    if save_dirty:
        save()
    trial = not t.is_empty()
    trial_team = t.duplicate(true)
    run_id = new_id("trial" if trial else "run")
    receipt = {}
    var team: Dictionary = trial_team if trial else roster.team
    sim = BattleSim.new(data, stage_id, {"first_clear": first_clear_open() and not trial, "team": team})
    input = RallyInput.new(sim, layout("field"))
    input.set_lift_mode(lift_mode)
    overlay = ""
    confirm_action = ""
    team_damage_by_unit = {}
    _result = {}
    runs += 1

# ---- time ----

# Advances the battle by real seconds (whole 60 Hz ticks inside the sim) unless a panel
# is open. Returns the drained sim events for the view's effects.
func advance(seconds: float) -> Array:
    if overlay == "tavern":
        tavern.advance(seconds)
    if overlay != "":
        return []
    sim.advance(seconds)
    return _after_step()

# One logic tick; used by headless tests for exact stepping.
func step() -> Array:
    if overlay != "":
        return []
    sim.step()
    return _after_step()

func _after_step() -> Array:
    var ev: Array = sim.drain_events()
    for e in ev:
        if e.type == "team_damage":
            team_damage_by_unit[e.unit] = int(team_damage_by_unit.get(e.unit, 0)) + int(e.damage)
    if sim.outcome != "":
        _open_result()
    elif sim.choice_pending:
        overlay = "choice"
        input.clear()
    return ev

func _open_result():
    if overlay == "result":
        return
    overlay = "result"
    confirm_action = ""
    input.clear()
    var before: Dictionary = campaign.stars_of(stage_id)
    _settle()
    var best: Dictionary = before if trial else campaign.record(stage_id, sim.stars())
    _result = _build_result()
    _result.merge({"best_before": before, "best": best, "best_count": Campaign.count(best)}, true)

# Books the finished run once (run_id) and writes the profile. Opening the result again,
# the map and back, or a replayed settle all read the same receipt.
func _settle() -> Dictionary:
    if not receipt.is_empty():
        return receipt
    if trial:
        receipt = {"run": run_id, "stage": stage_id, "outcome": str(sim.outcome), "coins": 0, "xp": 0, "first": "",
            "first_key": "", "trial": true}
        return receipt
    var s: Dictionary = Profile.settle(profile, run_id, sim.result(), str(sim.stage.get("reward", "")), store.cfg)
    receipt = s.receipt
    if not s.duplicate:
        profile = s.body
        save()
    return receipt

# Retry or quit from the pause panel: the run ends as a defeat keeping kill and wave gold.
func _abandon():
    sim.resume()
    sim.quit_battle()
    sim.drain_events()
    _settle()

# ---- input ----

# Returns what handled the press: "pause", "resume", "retry", "quit", "confirm_retry",
# "confirm_quit", "cancel", "lift", "sfx", "next_wave", "choice:<id>", "rally", "map",
# "stage:<id>", "locked", "blocked" or "none".
func press(p: Vector2, id: int) -> String:
    match overlay:
        "result":
            var buttons := result_buttons()
            if buttons.has("next") and buttons.next.has_point(p):
                next_stage()
                return "next"
            if buttons.retry.has_point(p):
                retry()
                return "retry"
            if buttons.map.has_point(p):
                open_map()
                return "map"
            if rect(ui.layout.result_team).has_point(p):
                open_prepare()
                return "team"
            return "blocked"
        "notice":
            if layout("notice_ok").has_point(p):
                overlay = ""
                return "notice_ok"
            return "blocked"
        "tavern":
            var what: String = tavern.press(p)
            if what == "close":
                overlay = "map"
            elif what == "trial":
                start_trial()
            return "tavern:" + what
        "map":
            if tavern_available() and layout("map_tavern").has_point(p):
                open_tavern()
                return "tavern"
            for n in map_model():
                if n.rect.has_point(p):
                    if not n.unlocked:
                        return "locked"
                    new_run(n.id)
                    return "stage:" + n.id
            return "blocked"
        "prepare":
            return _press_prepare(p)
        "choice":
            for key in ui.layout.choice_cards:
                if rect(ui.layout.choice_cards[key]).has_point(p) and sim.choose(key):
                    overlay = ""
                    return "choice:" + key
            return "blocked"
        "confirm":
            if rect(ui.layout.confirm_buttons.yes).has_point(p):
                var action := confirm_action
                if action == "retry":
                    retry()
                else:
                    quit()
                return action
            if rect(ui.layout.confirm_buttons.no).has_point(p):
                overlay = "pause"
                confirm_action = ""
                return "cancel"
            return "blocked"
        "pause":
            var b: Dictionary = ui.layout.panel_buttons
            if rect(b.resume).has_point(p) or layout("pause").has_point(p):
                resume()
                return "resume"
            if rect(b.lift).has_point(p):
                set_lift_mode(not lift_mode)
                return "lift"
            if rect(b.sfx).has_point(p):
                set_sfx(not sfx_on)
                return "sfx"
            if rect(b.retry).has_point(p):
                overlay = "confirm"
                confirm_action = "retry"
                return "confirm_retry"
            if rect(b.quit).has_point(p):
                overlay = "confirm"
                confirm_action = "quit"
                return "confirm_quit"
            return "blocked"
    if layout("pause").has_point(p):
        pause()
        return "pause"
    if layout("next_wave").has_point(p) and sim.can_call_next_wave():
        sim.call_next_wave()
        return "next_wave"
    if input.down(id, p):
        return "rally"
    return "none"

func move(id: int, p: Vector2):
    if overlay == "":
        input.move(id, p)

func release(id: int, canceled := false):
    input.up(id, canceled)

# Focus loss, phone call or app switch: drop the finger and pause.
func focus_lost():
    input.clear()
    if overlay == "":
        pause()

# Device back goes up one layer only.
func back() -> String:
    match overlay:
        "":
            pause()
            return "pause"
        "prepare", "map":
            overlay = "result"
            return "back"
        "tavern":
            if tavern.back() == "close":
                overlay = "map"
            return "back"
        "notice":
            overlay = ""
            return "notice_ok"
        "pause":
            resume()
            return "resume"
        "confirm":
            overlay = "pause"
            confirm_action = ""
            return "cancel"
    return "none"

func pause():
    if overlay != "":
        return
    overlay = "pause"
    input.clear()
    sim.pause()

func resume():
    if overlay != "pause":
        return
    overlay = ""
    sim.resume()

func set_lift_mode(on: bool):
    lift_mode = on
    input.set_lift_mode(on)

# Missing or unreadable settings file -> defaults; a failed save keeps the in-memory value.
func _settings() -> ConfigFile:
    var c := ConfigFile.new()
    if FileAccess.file_exists(settings_path):
        c.load(settings_path)
    return c

func set_sfx(on: bool):
    sfx_on = on
    var c := _settings()
    c.set_value("audio", "sfx_on", on)
    c.save(settings_path)

func retry():
    if sim.outcome == "":
        _abandon()
    new_run("", trial_team if trial else {})

# Stage after this one in ui.json stage_order, offered only after a victory; "" otherwise.
func next_stage_id() -> String:
    if sim.outcome != "victory" or trial:
        return ""
    var order: Array = ui.stage_order
    var i := order.find(stage_id)
    return str(order[i + 1]) if i >= 0 and i + 1 < order.size() else ""

func next_stage() -> bool:
    var id := next_stage_id()
    if id == "":
        return false
    new_run(id)
    return true

# Campaign map (stage select), opened from the result panel.
func open_map() -> bool:
    if overlay != "result":
        return false
    overlay = "map"
    input.clear()
    return true

# Result panel buttons: "重试" + "选关", or "重试" + "选关" + "下一关" after a victory with a
# later stage.
func result_buttons() -> Dictionary:
    if next_stage_id() != "":
        return {"retry": layout("result_retry_pair"), "map": layout("result_map_pair"), "next": layout("result_next")}
    return {"retry": layout("result_retry"), "map": layout("result_map")}

# "1-2 突破盾墙": chapter 1, stage index from battle.json order.
func stage_label(id := "") -> String:
    if id == "":
        id = stage_id
    var stages: Array = data.battle.stages
    for k in range(stages.size()):
        if stages[k].id == id:
            return text("stage_label") % [k + 1, str(stages[k].name)]
    return id

# Labels of the three stage stars, thresholds from progression.json stage_stars.
func star_labels() -> Dictionary:
    var c: Dictionary = data.progression.stage_stars
    return {"clear": text("star_clear"), "hp": text("star_hp") % roundi(float(c.hp_ratio) * 100),
        "time": text("star_time") % roundi(float(c.time_sec))}

# One node per stage_order entry: best stars this session, unlocked, cleared, button rect.
func map_model() -> Array:
    var out: Array = []
    for id in ui.stage_order:
        out.append({"id": id, "label": stage_label(id), "stars": campaign.stars_of(id),
            "count": Campaign.count(campaign.stars_of(id)), "unlocked": campaign.unlocked(id),
            "cleared": campaign.cleared(id), "current": id == stage_id, "rect": rect(ui.layout.map_nodes[id])})
    return out

# ---- dev tavern (K07, development builds only) ----

func tavern_available() -> bool:
    return dev_tavern_path != "" and ResourceLoader.exists(dev_tavern_path)

# Opens the dev tavern from the map; the test profile lives next to the formal one under
# the same save folder, in its own file ("" keeps it in memory as well).
func open_tavern() -> bool:
    if overlay != "map" or not tavern_available():
        return false
    if tavern == null:
        tavern = load(dev_tavern_path).new(data, store.dir, Content.read("tavern"), store.cfg)
    else:
        tavern.state = "main"
    overlay = "tavern"
    input.clear()
    return true

# "试玩": the tavern's test team in a trial run of the tavern's trial stage.
func start_trial() -> bool:
    if tavern == null:
        return false
    var t: Dictionary = tavern.team()
    if not TeamRules.validate(t, tavern.roster(), data).ok:
        return false
    new_run(str(tavern.cfg.trial_stage), t)
    return true

# Voluntary exit settles as a defeat and shows the result.
func quit():
    _abandon()
    overlay = ""
    _open_result()

# Map footer: the profile's coins and XP.
func wallet_line() -> String:
    return text("map_wallet") % [coins(), xp_total()]

func notice_text() -> String:
    return text("save_" + save_notice) if save_notice != "" else ""

# ---- prepare screen (K04): pick lead and two aids from the selectable heroes ----

func open_prepare():
    if overlay != "result":
        return
    overlay = "prepare"
    draft = roster.team.duplicate(true)
    pick_slot = -1
    notice = ""

func selectable() -> Array:
    return data.team.selectable

func _press_prepare(p: Vector2) -> String:
    var L: Dictionary = ui.layout
    for i in range(SLOT_KEYS.size()):
        if rect(L.prepare_slots[SLOT_KEYS[i]]).has_point(p):
            return tap_slot(i)
    var cards: Array = L.prepare_cards
    for i in range(mini(cards.size(), selectable().size())):
        if rect(cards[i]).has_point(p):
            return tap_hero(str(selectable()[i]))
    if rect(L.prepare_start).has_point(p):
        return start_team()
    if rect(L.prepare_back).has_point(p):
        overlay = "result"
        return "back"
    return "blocked"

# First tap selects a slot, tapping it again deselects, tapping another slot swaps the two.
func tap_slot(i: int) -> String:
    notice = ""
    if pick_slot < 0:
        pick_slot = i
        return "slot:%d" % i
    if pick_slot == i:
        pick_slot = -1
        return "slot:none"
    var ids := TeamRules.slots(draft)
    var t = ids[pick_slot]
    ids[pick_slot] = ids[i]
    ids[i] = t
    draft = TeamRules.from_slots(ids)
    pick_slot = -1
    return "swap"

# Puts a hero into the selected slot (or the first empty one) and clears the selection.
# Tapping the hero already in that slot empties it. A hero already in another slot is
# refused with the reason; the draft and the selection stay as they were.
func tap_hero(id: String) -> String:
    var ids := TeamRules.slots(draft)
    var slot := pick_slot
    if slot < 0:
        slot = ids.find(null)
        if slot < 0:
            notice = text("team_pick_slot")
            return "rejected"
    ids[slot] = null if ids[slot] == id else id
    var cand := TeamRules.from_slots(ids)
    var r := TeamRules.validate(cand, roster, data, false)
    if not r.ok:
        notice = reason_text(r)
        return "rejected"
    draft = cand
    notice = ""
    pick_slot = -1
    return "hero:" + id

# Fields the draft if the roster accepts it; otherwise shows why and changes nothing.
func start_team() -> String:
    var r: Dictionary = roster.set_team(draft)
    if not r.ok:
        notice = reason_text(r)
        return "rejected"
    profile = Profile.with_team(profile, roster.team)
    save()
    new_run()
    return "start"

func reason_text(r: Dictionary) -> String:
    var t := text("team_err_" + str(r.code))
    return t % hero_names.get(r.hero, r.hero) if "%s" in t else t

func _skill_entry(id, role: String) -> Dictionary:
    if id == null:
        return {}
    var sid = data.skills.heroes[id].get(role)
    return {} if sid == null else data.skills.skills[sid]

func prepare_model() -> Dictionary:
    var ids := TeamRules.slots(draft)
    var slots: Array = []
    for i in range(ids.size()):
        var id = ids[i]
        var role := "lead" if i == 0 else "assist"
        var sk := _skill_entry(id, role)
        slots.append({"index": i, "key": SLOT_KEYS[i], "label": text("slot_" + SLOT_KEYS[i]),
            "hero": "" if id == null else id, "name": text("slot_empty") if id == null else hero_names[id],
            "skill": str(sk.get("name", "")), "selected": pick_slot == i,
            "triggers": id == null or i == 0 or TeamRules.assist_triggers(draft, data, id),
            "loan": id != null and roster.status(id) not in ["owned", ""]})
    var cards: Array = []
    var desc_key := "assist" if pick_slot > 0 else "lead"
    for id in selectable():
        var info: Dictionary = heroes_info[id]
        var f := str(info.faction)
        cards.append({"hero": id, "name": hero_names[id], "tier": str(info.tier),
            "faction": str(data.team.factions[f].name), "loan": roster.status(id) not in ["owned", ""],
            "slot": ids.find(id), "role": desc_key, "skill": str(_skill_entry(id, desc_key).get("name", "")),
            "desc": str(info[desc_key])})
    var lines: Array = []
    var fx := TeamRules.factions(draft, data)
    for f in fx.active:
        var cfg: Dictionary = data.team.factions[f]
        if TeamRules.faction_benefits(draft, data, f):
            lines.append(text("faction_pair") % [cfg.name, cfg.desc])
        else:
            lines.append(text("faction_none") % cfg.name)
    if fx.banner != "":
        lines.append(text("banner"))
    return {"slots": slots, "cards": cards, "factions": lines, "notice": notice,
        "can_start": TeamRules.validate(draft, roster, data).ok}

# ---- models for the view ----

# Ledger gold kept if the run ended now (kills and whole waves; never the win bonus).
func kept_gold() -> int:
    var g := 0
    for k in sim.ledger:
        if not str(k).begins_with("win"):
            g += int(sim.ledger[k])
    return g

func hud() -> Dictionary:
    var waves: Array = []
    var started := 0
    for w in sim.waves:
        var state := "pending"
        if w.cleared:
            state = "cleared"
        elif w.spawned:
            state = "active"
        if w.spawned:
            started += 1
        waves.append(state)
    var left := maxf(0.0, float(sim.limit_ticks - sim.tick_count) / sim.hz)
    var secs := int(ceil(left - 0.0001))
    return {
        "waves": waves, "wave_label": text("wave") % [maxi(1, started), sim.waves.size()],
        "hp": sim.team_hp, "max_hp": sim.max_hp, "shield": sim.shield,
        "time_left": left, "timer": "%d:%02d" % [floori(secs / 60.0), secs % 60],
        "next_wave": overlay == "" and sim.can_call_next_wave(),
        "avatars": avatars(), "overlay": overlay,
    }

# Bottom row: left assist, lead, right assist (docs/02). progress 0..1 fills the ring;
# pips counts a passive's hits toward its trigger. An empty aid slot shows hero "".
# loan marks a borrowed hero ("试用", docs/03).
func avatars() -> Array:
    var order := [1, 0, 2]
    var out: Array = []
    for i in order:
        var h := {}
        for x in sim.heroes:
            if x.slot == i:
                h = x
        if h.is_empty():
            out.append({"hero": "", "index": i, "role": "assist", "progress": 0.0, "ready": false, "pips": -1,
                "pips_max": 0, "returning": false, "loan": false, "empty": true})
            continue
        var id: String = h.stats.id
        var a := {"hero": id, "index": i, "role": "lead" if i == 0 else "assist",
            "progress": 1.0, "ready": true, "pips": -1, "pips_max": 0, "returning": h.returning,
            "loan": trial or roster.status(id) not in ["owned", ""], "empty": false}
        if i == 0:
            var full: int = sim.ticks(sim.bcfg.leader_cd)
            a.progress = 1.0 - float(sim.lead_cd) / full
            a.ready = sim.lead_cd == 0
        else:
            for k in sim.assists:
                var s: Dictionary = sim.assists[k]
                if s.hero.stats.id != id:
                    continue
                var full: int = sim.ticks(s.skill.cd)
                a.ready = s.cd == 0
                a.progress = 1.0 - float(s.cd) / full
                if s.skill.has("hits"):
                    a.pips_max = int(s.skill.hits)
                    a.pips = int(s.count)
        out.append(a)
    return out

func result_model() -> Dictionary:
    return _result

func _build_result() -> Dictionary:
    var r: Dictionary = sim.result()
    var total := 0
    for w in sim.stage.waves:
        for n in Content.wave_units(w).values():
            total += int(n)
    var kill_gold := 0
    var wave_gold := 0
    var win_gold := 0
    for k in sim.ledger:
        var g := int(sim.ledger[k])
        if str(k).begins_with("kill:"):
            kill_gold += g
        elif str(k).begins_with("wave:"):
            wave_gold += g
        else:
            win_gold += g
    var worst := ""
    var worst_dmg := 0
    for u in team_damage_by_unit:
        if int(team_damage_by_unit[u]) > worst_dmg:
            worst = u
            worst_dmg = int(team_damage_by_unit[u])
    var hint := ""
    if r.outcome == "defeat":
        hint = str(ui.hints.get(worst, "")) if r.reason == "hp" and worst != "" else (str(ui.hints.time) if r.reason == "time" else "")
    var reason_text := text("reason_" + r.reason)
    if r.reason == "clear" and ui.get("stage_clear", {}).has(stage_id):
        reason_text = str(ui.stage_clear[stage_id])
    # The first clear shown is what the profile booked, not the run's own preview.
    var first := str(receipt.get("first", ""))
    var first_name := ""
    if first != "":
        for g in data.progression.gear:
            if g[0] == first:
                first_name = g[1]
    return {
        "outcome": r.outcome, "reason": r.reason, "title": text(r.outcome), "reason_text": reason_text,
        "stage": stage_id, "stage_label": stage_label(), "next": next_stage_id(),
        "time": r.time, "hp": r.hp, "max_hp": sim.max_hp, "kills": r.kills, "total": total,
        "gold": int(receipt.get("coins", r.gold)), "kill_gold": kill_gold, "wave_gold": wave_gold, "win_gold": win_gold,
        "xp": int(receipt.get("xp", r.xp)),
        "first_clear": first, "first_clear_name": first_name,
        "run_id": run_id, "save_failed": save_dirty, "coins_total": coins(), "xp_total": xp_total(),
        "worst_unit": worst, "worst_damage": worst_dmg,
        "worst_name": str(ui.unit_names.get(worst, worst)), "hint": hint,
        "stars": r.stars, "star_labels": star_labels(), "trial": trial,
    }

func choice_model() -> Array:
    var o: Dictionary = sim.bcfg.wave_choice.options
    return [
        {"id": "rush", "title": text("rush"), "desc": text("rush_desc") % str(o.rush.attack_interval)},
        {"id": "regroup", "title": text("regroup"),
            "desc": text("regroup_desc") % [roundi(float(o.regroup.heal_ratio) * 100), int(o.regroup.shield)]},
    ]
