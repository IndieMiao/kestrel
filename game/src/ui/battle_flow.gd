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
# (wave 2 pick), "result" and "map" (stage select). Any overlay swallows touches that miss its buttons, so a
# press on a panel never moves the squad. The pause button wins even while another
# finger steers (docs/02). The view only draws hud()/result_model() and forwards input.
const BattleSim = preload("res://src/battle/battle_sim.gd")
const RallyInput = preload("res://src/battle/rally_input.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Campaign = preload("res://src/meta/campaign.gd")

var data: Dictionary
var ui: Dictionary
var sim
var input
var overlay := ""
var confirm_action := ""          # "retry" or "quit" while overlay == "confirm"
var lift_mode := true
var stage_id := ""
var first_cleared := {}           # stage id -> true once its first clear reward was shown
var runs := 0
var team_damage_by_unit := {}     # unit id -> damage taken this run (after shield)
var hero_names := {}              # hero id -> display name (roster.json)
var campaign                      # session stars and unlocks (K05b)
var _result := {}

static func load_ui(path := "res://data/ui.json") -> Dictionary:
    var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
    assert(parsed is Dictionary, "cannot parse " + path)
    return parsed

static func rect(a: Array) -> Rect2:
    return Rect2(a[0], a[1], a[2], a[3])

func _init(content: Dictionary = {}, ui_cfg: Dictionary = {}):
    data = content if not content.is_empty() else Content.load_all()
    ui = ui_cfg if not ui_cfg.is_empty() else load_ui()
    lift_mode = bool(ui.lift_default)
    stage_id = str(ui.stage)
    var roster = JSON.parse_string(FileAccess.get_file_as_string("res://data/roster.json"))
    for h in roster:
        hero_names[h.id] = h.name
    campaign = Campaign.new(ui.stage_order)
    new_run()

func layout(key: String) -> Rect2:
    return rect(ui.layout[key])

func text(key: String) -> String:
    return str(ui.text[key])

# True while this session has not yet shown the stage's first clear reward.
func first_clear_open(id := "") -> bool:
    return not first_cleared.has(id if id != "" else stage_id)

func new_run(id := ""):
    if id != "":
        stage_id = id
    sim = BattleSim.new(data, stage_id, {"first_clear": first_clear_open()})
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
    var best: Dictionary = campaign.record(stage_id, sim.stars())
    _result = _build_result()
    _result.merge({"best_before": before, "best": best, "best_count": Campaign.count(best)}, true)
    if sim.outcome == "victory" and sim.first_clear_reward != "" and bool(ui.first_clear_once_per_session):
        first_cleared[stage_id] = true

# ---- input ----

# Returns what handled the press: "pause", "resume", "retry", "quit", "confirm_retry",
# "confirm_quit", "cancel", "lift", "next_wave", "choice:<id>", "rally", "map",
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
            return "blocked"
        "map":
            for n in map_model():
                if n.rect.has_point(p):
                    if not n.unlocked:
                        return "locked"
                    new_run(n.id)
                    return "stage:" + n.id
            return "blocked"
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

func retry():
    new_run()

# Stage after this one in ui.json stage_order, offered only after a victory; "" otherwise.
func next_stage_id() -> String:
    if sim.outcome != "victory":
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

# Voluntary exit settles as a defeat and shows the result.
func quit():
    sim.resume()
    sim.quit_battle()
    sim.drain_events()
    overlay = ""
    _open_result()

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
# pips counts a passive's hits toward its trigger.
func avatars() -> Array:
    var order := [1, 0, 2]
    var out: Array = []
    for i in order:
        var h: Dictionary = sim.heroes[i]
        var id: String = h.stats.id
        var a := {"hero": id, "index": i, "role": "lead" if i == 0 else "assist",
            "progress": 1.0, "ready": true, "pips": -1, "pips_max": 0, "returning": h.returning}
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
    var first_name := ""
    if r.first_clear != "":
        for g in data.progression.gear:
            if g[0] == r.first_clear:
                first_name = g[1]
    return {
        "outcome": r.outcome, "reason": r.reason, "title": text(r.outcome), "reason_text": reason_text,
        "stage": stage_id, "stage_label": stage_label(), "next": next_stage_id(),
        "time": r.time, "hp": r.hp, "max_hp": sim.max_hp, "kills": r.kills, "total": total,
        "gold": r.gold, "kill_gold": kill_gold, "wave_gold": wave_gold, "win_gold": win_gold, "xp": r.xp,
        "first_clear": r.first_clear, "first_clear_name": first_name,
        "worst_unit": worst, "worst_damage": worst_dmg,
        "worst_name": str(ui.unit_names.get(worst, worst)), "hint": hint,
        "stars": r.stars, "star_labels": star_labels(),
    }

func choice_model() -> Array:
    var o: Dictionary = sim.bcfg.wave_choice.options
    return [
        {"id": "rush", "title": text("rush"), "desc": text("rush_desc") % str(o.rush.attack_interval)},
        {"id": "regroup", "title": text("regroup"),
            "desc": text("regroup_desc") % [roundi(float(o.regroup.heal_ratio) * 100), int(o.regroup.shield)]},
    ]
