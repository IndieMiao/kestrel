extends "res://src/ui/battle_flow.gd"
# KES-C-107 experiment (not merged): BattleFlow with the random dungeon stages of data/dungeon.json.
#
# The dungeon stages join battle.json as a first chapter (地下城, open from the start, never
# locked); 出战 on home starts dungeon.json home_stage. A dungeon run is a trial with dungeon.json
# team (the three heroes, the profile's levels and gear where it has them): it books nothing.
# Every new run from home, the map or the result's 换一张图 takes the next seed (kept in settings.cfg
# [dungeon] next_seed, so a restart goes on from there); 重试 keeps the seed, so the same map comes
# again. The HUD's progress reads 剩余 n (enemies left on the map).
const DungeonSim = preload("res://src/battle/dungeon_sim.gd")
const CampaignBase = preload("res://src/meta/campaign.gd")

# Dungeon stages are always open; the campaign stages keep their own chain (1-1 of the pine
# chapter open, each next one after the one before), as if the dungeon chapter were not there.
class DungeonCampaign extends "res://src/meta/campaign.gd":
    func unlocked(stage_id: String) -> bool:
        if stage_id.begins_with("dungeon_"):
            return true
        var rest: Array = order.filter(func(x): return not str(x).begins_with("dungeon_"))
        var i := rest.find(stage_id)
        return i == 0 or (i > 0 and cleared(rest[i - 1]))

var dungeon_seed := 1             # seed of the current (or last) dungeon run
var theme := ""                   # KES-C-111: art theme of the current dungeon run (jungle / dungeon)
var next_seed := 1                # seed the next new dungeon run takes
var _keep_seed := false

func _init(content: Dictionary = {}, ui_cfg: Dictionary = {}, settings := SETTINGS_PATH, save_dir := ""):
    super(with_stages(content if not content.is_empty() else Content.load_all()), ui_cfg, settings, save_dir)
    var best: Dictionary = campaign.best
    campaign = DungeonCampaign.new(stage_order())
    campaign.best = best
    next_seed = int(_settings().get_value("dungeon", "next_seed", int(data.dungeon.get("first_seed", 1))))
    dungeon_seed = next_seed

# content with dungeon.json and its stages as the first chapter (copies).
static func with_stages(base: Dictionary) -> Dictionary:
    var c := base.duplicate()
    var d: Dictionary = Content.read("dungeon")
    c.dungeon = d
    c.battle = base.battle.duplicate()
    var kits: Dictionary = base.battle.boss_kits.duplicate()
    kits.merge(d.boss_kits, true)
    c.battle.boss_kits = kits
    DungeonSim.merge_tables(c, base, d)      # KES-C-112: the dungeon's own skill and buff rows
    var ids: Array = []
    var stages: Array = base.battle.stages.duplicate()
    for st in d.stages:
        stages.append(DungeonSim.stage_def(d, str(st.id)))
        ids.append(str(st.id))
    c.battle.stages = stages
    c.battle.chapters = [{"id": d.chapter.id, "name": d.chapter.name, "stages": ids}] + base.battle.chapters
    return c

func is_dungeon(id: String) -> bool:
    return id.begins_with("dungeon_")

func dungeon_sim() -> bool:
    return sim != null and sim.get("map") != null and not sim.map.is_empty()

func home_stage() -> String:
    return str(data.dungeon.home_stage)

func new_run(id := "", t: Dictionary = {}):
    var sid := id if id != "" else stage_id
    if is_dungeon(sid):
        if not _keep_seed:
            dungeon_seed = next_seed
            next_seed += 1
            var c := _settings()
            c.set_value("dungeon", "next_seed", next_seed)
            c.save(settings_path)
        if t.is_empty():
            t = data.dungeon.team.duplicate(true)
    _keep_seed = false
    super.new_run(id, t)

func retry():
    _keep_seed = true
    super.retry()

func _new_sim(opts: Dictionary):
    if is_dungeon(stage_id):
        theme = theme_for(stage_id)
        opts["dungeon_seed"] = dungeon_seed
        return DungeonSim.new(data, stage_id, opts)
    return super._new_sim(opts)

# The result's main button on a dungeon run (won or lost): 换一张图, the same stage on the next seed.
func next_stage_id() -> String:
    if dungeon_sim() and sim.outcome != "":
        return stage_id
    return super.next_stage_id()

func text(key: String) -> String:
    if key == "next_stage" and dungeon_sim():
        return str(data.dungeon.text.new_map)
    return super.text(key)

func hud() -> Dictionary:
    var h := super.hud()
    if dungeon_sim():
        h.wave_label = str(data.dungeon.text.left) % sim.mobs_left()
        h.wave_icon = "icon_skull"
    return h

func seed_label() -> String:
    return str(data.dungeon.text.seed) % dungeon_seed

# ---- KES-C-111 art themes: each stage starts in its own (dungeon.json stages[].theme); the button
# under the minimap switches the run to the next theme, kept per stage in settings.cfg
# [dungeon] theme_<stage>. The map and the run go on unchanged; only the ground's art changes. ----

func themes() -> Array:
    return data.dungeon.art.themes.keys()

func theme_for(id: String) -> String:
    var def := "dungeon"
    for st in data.dungeon.stages:
        if st.id == id:
            def = str(st.get("theme", def))
    var t := str(_settings().get_value("dungeon", "theme_" + id, def))
    return t if themes().has(t) else def

func toggle_theme() -> String:
    var all := themes()
    theme = all[(all.find(theme) + 1) % all.size()]
    var c := _settings()
    c.set_value("dungeon", "theme_" + stage_id, theme)
    c.save(settings_path)
    return theme

func theme_label() -> String:
    return str(data.dungeon.text.theme) % str(data.dungeon.art.themes[theme].name)

func theme_rect() -> Rect2:
    var a: Array = data.dungeon.view.theme_button
    return Rect2(a[0], a[1], a[2], a[3])

func press(p: Vector2, id: int) -> String:
    if dungeon_sim() and overlay == "" and theme_rect().has_point(p):
        toggle_theme()
        return "theme"
    # KES-C-113: the ambience switches (under the minimap, or from the pause panel).
    if dungeon_sim() and overlay == "" and ambience_rect().has_point(p):
        open_ambience()
        return "ambience"
    if dungeon_sim() and overlay == "pause" and pause_ambience_rect().has_point(p):
        open_ambience()
        return "ambience"
    if overlay == "ambience":
        return _press_ambience(p)
    return super.press(p, id)

func back() -> String:
    if overlay == "ambience":
        overlay = amb_back
        amb_back = ""
        return "amb_close"
    return super.back()

# ---- KES-C-113 fog of war and the ambience switches ----
# The fog (src/battle/dungeon_fog.gd) is set up for every new dungeon run and revealed round the
# rally point after every tick (logic side, so headless tests see the same fog as the view).
# The ambience switches (dungeon.json ambience.items) live in settings.cfg [ambience] <id>
# (bool; occlude: "fade" / "outline"), all on by default; the "ambience" overlay lists them
# (opened from the 氛围 button under the minimap or from the pause panel; the run stays paused
# while it is open; closing goes back where it came from).
const DungeonFog = preload("res://src/battle/dungeon_fog.gd")

var fog = null
var fog_changed: Array = []       # sub cells the last reveal changed (the view patches its texture)
var fog_dirty := true             # the whole fog changed (new run): the view rebuilds
var amb := {}
var amb_back := ""                # overlay to go back to when the switches close

func _amb_load():
    var c := _settings()
    amb.clear()
    for it in data.dungeon.ambience.items:
        var id := str(it.id)
        if it.has("modes"):
            var v := str(c.get_value("ambience", id, str(it.get("default", it.modes[0]))))
            amb[id] = v if it.modes.has(v) else str(it.modes[0])
        else:
            amb[id] = bool(c.get_value("ambience", id, bool(it.get("default", true))))

func amb_on(id: String) -> bool:
    if amb.is_empty():
        _amb_load()
    return bool(amb.get(id, false))

func amb_mode(id: String) -> String:
    if amb.is_empty():
        _amb_load()
    return str(amb.get(id, ""))

func set_amb(id: String, v):
    if amb.is_empty():
        _amb_load()
    amb[id] = v
    var c := _settings()
    c.set_value("ambience", id, v)
    c.save(settings_path)

func toggle_amb(id: String):
    var it := _amb_item(id)
    if it.is_empty():
        return
    if it.has("modes"):
        var ms: Array = it.modes
        set_amb(id, str(ms[(ms.find(amb_mode(id)) + 1) % ms.size()]))
    else:
        set_amb(id, not amb_on(id))
    if id == "fog":
        fog_dirty = true

func set_all_amb(on: bool):
    for it in data.dungeon.ambience.items:
        if not it.has("modes"):
            set_amb(str(it.id), on)
    fog_dirty = true

func _amb_item(id: String) -> Dictionary:
    for it in data.dungeon.ambience.items:
        if str(it.id) == id:
            return it
    return {}

func fog_on() -> bool:
    return bool(data.dungeon.get("fog", {}).get("on", false)) and amb_on("fog")

func _new_fog():
    fog = DungeonFog.new(sim.map, data.dungeon.fog)
    fog_dirty = true
    fog_changed = fog.reveal(sim.center, true)

func _after_step() -> Array:
    var ev: Array = super._after_step()
    if dungeon_sim():
        if fog == null or not is_same(fog.get_meta("sim", null), sim):
            _new_fog()
            fog.set_meta("sim", sim)
        else:
            var ch: Array = fog.reveal(sim.center)
            if fog_on():
                fog_changed.append_array(ch)
    return ev

# The fog for this run (made on demand: the view may draw before the first tick).
func run_fog():
    if not dungeon_sim():
        return null
    if fog == null or not is_same(fog.get_meta("sim", null), sim):
        _new_fog()
        fog.set_meta("sim", sim)
    return fog

func ambience_rect() -> Rect2:
    var a: Array = data.dungeon.view.ambience_button
    return Rect2(a[0], a[1], a[2], a[3])

func pause_ambience_rect() -> Rect2:
    var b: Array = ui.layout.panel_buttons.quit
    return Rect2(b[0], b[1] + b[3] + 34, b[2], 80)

func open_ambience():
    amb_back = overlay
    overlay = "ambience"
    input.clear()

# The switches' boxes: {id -> Rect2}, the group headings [[name, Rect2]], all_on / all_off / close.
func ambience_layout() -> Dictionary:
    var a: Array = data.dungeon.ambience.panel
    var r := Rect2(a[0], a[1], a[2], a[3])
    var out := {"panel": r, "items": {}, "heads": []}
    var y := r.position.y + 90.0
    var gap := 8.0
    var w := (r.size.x - 40.0 - gap * 2.0) / 3.0
    var h := 54.0
    for g in data.dungeon.ambience.groups:
        var its: Array = data.dungeon.ambience.items.filter(func(it): return str(it.group) == str(g[0]))
        if its.is_empty():
            continue
        out.heads.append([str(g[1]), Rect2(r.position.x + 20, y, r.size.x - 40, 28)])
        y += 32.0
        for i in range(its.size()):
            if i > 0 and i % 3 == 0:
                y += h + gap
            out.items[str(its[i].id)] = Rect2(r.position.x + 20 + (i % 3) * (w + gap), y, w, h)
        y += h + 16.0
    var bw := (r.size.x - 40.0 - gap * 2.0) / 3.0
    var by := r.end.y - 84.0
    out.all_on = Rect2(r.position.x + 20, by, bw, 64)
    out.all_off = Rect2(r.position.x + 20 + bw + gap, by, bw, 64)
    out.close = Rect2(r.position.x + 20 + (bw + gap) * 2.0, by, bw, 64)
    return out

func amb_label(id: String) -> String:
    var it := _amb_item(id)
    var t: Dictionary = data.dungeon.ambience.text
    if it.has("modes"):
        return "%s：%s" % [str(it.name), str(it.mode_names[amb_mode(id)])]
    return "%s %s" % [str(it.name), str(t.on) if amb_on(id) else str(t.off)]

func _press_ambience(p: Vector2) -> String:
    var l := ambience_layout()
    for id in l.items:
        if l.items[id].has_point(p):
            toggle_amb(id)
            return "amb:" + id
    if l.all_on.has_point(p):
        set_all_amb(true)
        return "amb_all_on"
    if l.all_off.has_point(p):
        set_all_amb(false)
        return "amb_all_off"
    if l.close.has_point(p) or not l.panel.has_point(p):
        overlay = amb_back
        amb_back = ""
        return "amb_close"
    return "blocked"
