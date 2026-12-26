extends RefCounted
# KES-C-50 hit feel, view-only (data/impact.json). Reads the sim events the view already gets
# and turns them into layered feedback per tier:
#   hit        normal attack: sparks (plus the hit flash and the damage number elsewhere)
#   heavy      hero skill, barrel, back or armour-breaking hit: sparks, chunks, a small ring,
#              a short hitstop and a light shake
#   crit       gold sparks, a ring, hitstop, shake (and the big crit number)
#   kill       debris in the unit's colours, sparks, a ring; big units (kill.big) add dust,
#              a bigger ring, hitstop and shake
#   blast      embers, chunks, dust and a ring over the blast radius, shake
#   proc       upgrade blasts / meteors (embers, sparks) and novas; their shake is capped
#   boss_land  a boss skill landing: two shockwave rings, dust rolling out of the area,
#              rocks, hitstop and a strong shake; a sweep line throws dust along it
#   boss_phase / boss_death: rings, bursts, the longest stops and shakes
#   team_hit   the squad is hit: a shake; KES-C-65: the hero that was hit flashes white, then
#              red, and jolts sideways by whole art pixels (hero_hit), with a small red burst
# Hitstop holds the battle a few frames (the view skips the sim while hold > 0) within
# budget_sec per window_sec of real time, so a full screen never turns into slow motion; the
# rare boss phase and death stops (hitstop.unbudgeted) are never cut short.
# Shake is trauma (0..1) -> max_px * trauma^2, resampled at hz and snapped to whole art
# pixels. Low effects mode: no particles, rings or shake; hitstop follows hitstop.low_fx.
const PixelSparks = preload("res://src/ui/pixel_sparks.gd")
const CONFIG_PATH := "res://data/impact.json"

var cfg: Dictionary
var px := 3
var hz := 60
var sparks
var hold := 0.0               # hitstop seconds left
var trauma := 0.0
var offset := Vector2.ZERO    # current shake, whole art pixels
var clock := 0.0              # real seconds while fighting
var team_tick := -100000      # sim tick of the last squad hit
var hero_ticks := {}          # KES-C-65: hero id -> sim tick of its last hit (flash, tint, jolt)
var _stops: Array = []        # [clock, sec] granted inside the window
var _cool := {}               # shake kind -> clock of its last raise
var _next_sample := 0.0
var _sim = null
var rng := RandomNumberGenerator.new()
# Counters for tests and the evidence tools.
var stops := 0
var stopped_sec := 0.0
var shakes := 0
var tiers := {}

static func load_config(path := CONFIG_PATH) -> Dictionary:
    return JSON.parse_string(FileAccess.get_file_as_string(path))

func _init(c: Dictionary, art_px := 3, tick_hz := 60):
    cfg = c
    px = maxi(1, art_px)
    hz = tick_hz
    sparks = PixelSparks.new(cfg.particles, px, hz)
    rng.seed = 5051

func clear():
    sparks.clear()
    hold = 0.0
    trauma = 0.0
    offset = Vector2.ZERO
    team_tick = -100000
    hero_ticks.clear()
    _cool.clear()

# ---- per frame (real time) ----

# Advances the real clock; while a panel is open (active false) nothing moves.
func update(delta: float, active: bool):
    if not active:
        return
    clock += delta
    trauma = maxf(0.0, trauma - float(cfg.shake.decay_per_sec) * delta)
    if trauma <= 0.0:
        offset = Vector2.ZERO
    elif clock >= _next_sample:
        _next_sample = clock + 1.0 / float(cfg.shake.hz)
        var a := float(cfg.shake.max_px) * trauma * trauma
        var o := Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * a
        offset = Vector2(roundf(o.x / px) * px, roundf(o.y / px) * px)

# True while the hitstop holds this frame (and uses up its time).
func take_hold(delta: float) -> bool:
    if hold <= 0.001:      # float leftovers of whole frames do not hold one more
        hold = 0.0
        return false
    hold -= delta
    return true

func shake(low_fx: bool) -> Vector2:
    return Vector2.ZERO if low_fx else offset

# ---- events ----

func _stop(tier: String, low_fx: bool):
    var sec := float(cfg.hitstop.sec.get(tier, 0.0))
    if sec <= 0.0 or not bool(cfg.hitstop.on) or (low_fx and not bool(cfg.hitstop.low_fx)):
        return
    var window := float(cfg.hitstop.window_sec)
    _stops = _stops.filter(func(s): return clock - float(s[0]) < window)
    var used := 0.0
    for s in _stops:
        used += float(s[1])
    var add := sec - maxf(0.0, hold)
    if not cfg.hitstop.get("unbudgeted", []).has(tier):
        add = minf(add, float(cfg.hitstop.budget_sec) - used)
    if add < 0.5 / hz:
        return
    hold = maxf(0.0, hold) + add
    _stops.append([clock, add])
    stops += 1
    stopped_sec += add

func _shake(kind: String, low_fx: bool, cap := 1.0):
    if low_fx:
        return
    var amount := float(cfg.shake.trauma.get(kind, 0.0))
    if amount <= 0.0:
        return
    var cool := float(cfg.shake.cooldown_sec.get(kind, 0.0))
    if cool > 0.0 and clock - float(_cool.get(kind, -1000.0)) < cool:
        return
    _cool[kind] = clock
    var before := trauma
    trauma = maxf(trauma, minf(cap, trauma + amount))
    if trauma > before:
        shakes += 1
        _next_sample = clock

func _burst(name: String, p: Vector2, t: float, dy := -20.0, cols: Array = [], radius := 0.0):
    var b: Dictionary = cfg.particles.burst.get(name, {})
    for k in b:
        if k == "ring":
            var r: Dictionary = b.ring
            sparks.ring(p, float(r.from), float(r.to), t, float(r.sec), Color(str(r.color)), 1)
        elif k == "star":
            var st: Dictionary = b.star
            sparks.star(p, dy, int(st.r), t, float(st.sec), Color(str(st.color)))
        else:
            sparks.emit(k, int(b[k]), p, t, dy, cols if k == "chunk" else [], radius)
    tiers[name] = int(tiers.get(name, 0)) + 1

func _ring(name: String, p: Vector2, t: float, radius := 0.0, w := 2):
    var r: Dictionary = cfg.particles.rings[name]
    var k := radius if bool(r.rel) else 1.0
    sparks.ring(p, float(r.from) * k, float(r.to) * k, t, float(r.sec), Color(str(r.color)), w)

# Heavy hit: a back or armour-breaking hit, or a tag starting with one of heavy_tags.
static func is_heavy(e: Dictionary, tags: Array) -> bool:
    if bool(e.get("back", false)) or bool(e.get("broke", false)):
        return true
    var tag := str(e.get("tag", ""))
    for h in tags:
        if tag.begins_with(str(h)):
            return true
    return false

func unit_colors(unit: String) -> Array:
    return cfg.particles.unit_colors.get(unit, [])

func consume(sim, events: Array, last_pos: Dictionary, low_fx: bool):
    if not is_same(sim, _sim):
        _sim = sim
        clear()
        sparks.reseed(5050)
    var deco := not low_fx
    var t := clock      # particles age on the real clock (they fly through the hitstop)
    for e in events:
        match str(e.type):
            "damage":
                var tier := ""
                if bool(e.get("crit", false)):
                    tier = "crit"
                elif is_heavy(e, cfg.heavy_tags):
                    tier = "heavy"
                elif e.tag == "normal" or str(e.tag).begins_with("spark"):
                    tier = "hit"
                if tier == "":
                    continue
                if deco:
                    _burst(tier, e.impact, t)
                _stop(tier, low_fx)
                _shake(tier, low_fx)
            "kill":
                var unit := str(e.get("unit", ""))
                var big: bool = cfg.kill.big.has(unit)
                var p = last_pos.get(e.target)
                if p != null and deco:
                    _burst("kill_big" if big else "kill", p, t, -24.0, unit_colors(unit))
                if big:
                    _stop("kill_big", low_fx)
                    _shake("kill_big", low_fx)
            "blast":
                if deco:
                    _burst("blast", e.pos, t, -10.0, [], float(e.radius) * 0.4)
                    _ring("blast", e.pos, t, float(e.radius))
                _shake("blast", low_fx)
            "up_fx":
                match str(e.fx):
                    "blast", "meteor":
                        if deco:
                            _burst("proc", e.pos, t, -10.0, [], float(e.radius) * 0.3)
                        _shake("proc", low_fx, float(cfg.shake.proc_cap))
                    "nova":
                        _shake("proc", low_fx, float(cfg.shake.proc_cap))
            "boss_slam", "boss_aftershock", "boss_summon", "boss_sweep", "boss_barrage", "boss_leap", "boss_shift", "boss_charge":
                var n := 0
                for part in e.parts:
                    if n >= 6:
                        break     # a barrage lands many circles at once: the first six get debris
                    n += 1
                    if not deco:
                        continue
                    if part.shape == "circle":
                        var r := float(part.radius)
                        _burst("boss_land", part.center, t, -6.0, [], r * 0.8)
                        _ring("boss_land", part.center, t, r, 2)
                        _ring("boss_land_echo", part.center, t, r, 1)
                    elif part.shape == "line":
                        var steps := 5
                        for i in range(steps):
                            var q: Vector2 = part.from.lerp(part.to, (i + 0.5) / steps)
                            sparks.emit("dust", int(cfg.particles.burst.boss_line.dust) / steps + 1, q, t, -6.0, [],
                                float(part.half_width) * 0.6)
                        tiers["boss_line"] = int(tiers.get("boss_line", 0)) + 1
                _stop("boss_land", low_fx)
                _shake("boss_land", low_fx)
            "boss_phase":
                var b = sim.find_mob(e.target)
                if b != null and deco:
                    _burst("boss_phase", b.p, t, -84.0)
                    _ring("boss_phase", b.p, t, 0.0, 2)
                _stop("boss_phase", low_fx)
                _shake("boss_phase", low_fx)
            "boss_death":
                if deco:
                    _burst("boss_death", e.pos, t, -60.0, unit_colors(str(e.get("unit", "ogre"))), 40.0)
                    _ring("boss_death", e.pos, t, 0.0, 2)
                _stop("boss_death", low_fx)
                _shake("boss_death", low_fx)
            "team_damage":
                # KES-C-65: a hit the shield soaked whole still flashes the hero (it was hit).
                if int(e.damage) + int(e.get("absorbed", 0)) <= 0:
                    continue
                # KES-C-90: an enemy normal attack bursts in its own colours (basic_physical /
                # basic_magic) and shakes less than a red-warned skill (basic_hit).
                var basic := str(e.get("basic", ""))
                if e.has("hero"):
                    hero_ticks[str(e.hero)] = int(e.tick)
                    if deco:
                        _burst("basic_" + basic if basic != "" else "hero_hit", e.get("pos", Vector2.ZERO), t, -30.0)
                if int(e.damage) > 0:
                    team_tick = int(e.tick)
                    _shake("basic_hit" if basic != "" else "team_hit", low_fx)
    sparks.prune(clock)

# KES-C-65: seconds since hero `id` was last hit (on the view's effect clock), INF if never.
func hero_hit_age(id: String, now: int) -> float:
    if not hero_ticks.has(id):
        return INF
    var a := float(now - int(hero_ticks[id])) / hz
    return a if a >= 0.0 else INF

# Sprite modulate of a hero just hit (both effect modes: it is feedback, not decoration): white
# (flash.white_mod) for hero_hit.white_sec, then the red flash.team_mod until hero_hit.tint_sec.
func hero_mod(id: String, now: int) -> Color:
    var a := hero_hit_age(id, now)
    if a < float(cfg.hero_hit.white_sec):
        var w := float(cfg.flash.white_mod)
        return Color(w, w, w)
    if a < float(cfg.hero_hit.tint_sec):
        var m: Array = cfg.flash.team_mod
        return Color(float(m[0]), float(m[1]), float(m[2]))
    return Color.WHITE

# Sideways jolt of a hero just hit, in whole art pixels: jolt_art_px at first, easing to one,
# flipping side jolt_hz times a second, for jolt_sec. None in low effects mode.
func hero_jolt(id: String, now: int, low_fx: bool) -> Vector2:
    var a := hero_hit_age(id, now)
    var sec := float(cfg.hero_hit.jolt_sec)
    if low_fx or a >= sec:
        return Vector2.ZERO
    var n := maxi(1, ceili(float(cfg.hero_hit.jolt_art_px) * (1.0 - a / sec)))
    var side := 1.0 if int(a * float(cfg.hero_hit.jolt_hz)) % 2 == 0 else -1.0
    return Vector2(side * n * px, 0)

# Hit flash level of an enemy hit at tick `at`: white_mod for white_sec, then bright_mod
# until the hit flash ends (BattleFx.flashing), else 1.
func flash_mod(at: int, now: int) -> float:
    if float(now - at) / hz < float(cfg.flash.white_sec):
        return float(cfg.flash.white_mod)
    return float(cfg.flash.bright_mod)
