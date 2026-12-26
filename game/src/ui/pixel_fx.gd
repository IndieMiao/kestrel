extends RefCounted
# KES-C-37 pixel effects: one-shot (or one-cycle) KES-C-36 effect sprites spawned from sim
# events, on top of the K03b / KES-C-32 vector strokes that mark ranges and landings. All of
# them are decoration: low effects mode (pause panel, settings.cfg [video] low_fx) draws none,
# the warnings, ranges and landing marks stay. View-only, ages in sim ticks (they freeze
# while paused, like battle_fx.gd).
#
# Event -> effect id comes from data/pixel_art.json fx.map (keys below); area effects pick a
# whole-number scale that covers their radius (PixelArt.scale_for), the rest use the art scale.
# At most fx.max_items live at once (oldest dropped). An effect over a live enemy warning is
# drawn at fx.in_danger_alpha so the red telegraph under it stays readable (the view asks
# in_danger() per item).
var art
var hz := 60
var items: Array = []     # {"id", "pos" (ground), "t0", "s" (scale), "dy" (screen lift), "a" (alpha)}
var spawned := 0          # total ever spawned (tests)
var _sim = null

func _init(pixel_art, tick_hz := 60):
    art = pixel_art
    hz = tick_hz

func clear():
    items.clear()

func _id(key: String) -> String:
    var id := str(art.cfg.fx.map.get(key, ""))
    return "fx." + id if id != "" and art.has("fx." + id) else ""

func add(key: String, pos: Vector2, t: int, span := 0.0, dy := 0.0):
    var id := _id(key)
    if id == "":
        return
    var s: int = art.scale
    if span > 0.0:
        s = art.scale_for(id, span)
    if art.cfg.fx.big.has(key):
        s = mini(s + 1, int(art.cfg.fx.scale_max))
    # Area effects (sized to a radius) are a little see-through so what lies under them reads.
    var a := float(art.cfg.fx.area_alpha) if span > 0.0 else 1.0
    items.append({"id": id, "pos": pos, "t0": t, "s": s, "dy": dy, "a": a})
    spawned += 1
    var cap := int(art.cfg.fx.max_items)
    if items.size() > cap:
        items = items.slice(items.size() - cap)

func consume(sim, events: Array, last_pos: Dictionary):
    var span_k := float(art.cfg.fx.get("area_span", 2.0))   # sprite width / effect radius
    if not is_same(sim, _sim):
        _sim = sim
        items.clear()
    for e in events:
        var t := int(e.tick)
        match str(e.type):
            "damage":
                var melee := false
                for h in sim.heroes:
                    if h.stats.id == e.source_id:
                        melee = bool(h.stats.melee)
                if bool(e.get("crit", false)):
                    add("crit", e.impact, t, 0.0, -20)
                elif str(e.tag).begins_with("spark") or e.tag == "aftershock":
                    add("spark", e.impact, t, 0.0, -20)
                elif e.tag == "normal":
                    add("melee_hit" if melee else "ranged_hit", e.impact, t, 0.0, -20)
            "chain":
                for p in e.points:
                    add("hammer_chain" if e.tag == "hammer" else "chain", p, t, 0.0, -20)
            "guard_shield":
                add("guard_shield", sim.center, t, float(sim.cfg.radius) * span_k, -20)
            "blast":
                add("blast", e.pos, t, float(e.radius) * span_k)
            "kill":
                if last_pos.has(e.target):
                    add("kill", last_pos[e.target], t, 0.0, -20)
                    add("coin", last_pos[e.target], t, 0.0, -40)
            "scatter":
                add("scatter", e.pos, t, 0.0, -20)
            "cover_up", "cover_break":
                add(str(e.type), e.pos, t, float(e.radius) * span_k)    # KES-C-67 rock dust
            "boss_slam", "boss_aftershock", "boss_summon", "boss_sweep", "boss_barrage", "boss_leap", "boss_shift", "boss_charge":
                var key := "boss_circle"
                if e.type == "boss_aftershock":
                    key = "boss_aftershock"
                elif e.type == "boss_summon":
                    key = "boss_summon"
                for part in e.parts:
                    if part.shape == "circle":
                        add(key, part.center, t, float(part.radius) * span_k)
            "freeze":
                add("freeze", e.pos, t, 0.0, -20)
            "heal":
                if int(e.amount) > 0:
                    add("heal", sim.center, t, 0.0, -30)
            "level_up":
                add("level_up", sim.center, t, 0.0, -20)
            "upgrade":
                if not bool(e.get("evolved", false)):
                    add("upgrade", sim.center, t, 0.0, -20)
            "evolve":
                add("evolve", sim.center, t, 0.0, -20)
            "thorns":
                add("thorns", e.pos, t, 0.0, -20)
            "up_fx":
                match str(e.fx):
                    "blast":
                        add("up_blast", e.pos, t, float(e.radius) * span_k)
                    "meteor":
                        add("meteor", e.pos, t, float(e.radius) * span_k)
                    "nova":
                        add("nova", e.pos, t, float(e.radius) * span_k)
                    "pulse":
                        add("pulse", e.pos, t, float(sim.cfg.radius) * span_k, -20)
                    "pierce":
                        add("pierce", e.to, t, 0.0, -20)
                    "bounce", "chain":
                        for p in e.get("points", []):
                            add("bounce" if e.fx == "bounce" else "up_chain", p, t, 0.0, -20)
                    "spirit":
                        add("spirit", e.pos, t, 0.0, -20)
    prune(sim.tick_count)

func prune(now: int):
    items = items.filter(func(it): return now < int(it.t0) or art.frame_at(it.id, float(now - int(it.t0)) / hz, true) >= 0)

# Frame to show now (-1: done).
func frame(it: Dictionary, now: int) -> int:
    return art.frame_at(it.id, float(now - int(it.t0)) / hz, true)
