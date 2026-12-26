extends RefCounted
# Finger -> rally commands. Owns pointer ownership, the control mode, lift mode and the play
# field rect. No Node access: views feed it screen positions, tests feed it synthetic ones.
#
# Rules (docs/02): only the first finger inside the field moves the squad; a second
# finger cannot take over; release or cancel stops the rally point where it is;
# clear() (pause, focus loss) drops the pointer so a later lift or drag is ignored.
# KES-C-64 control modes:
#   "finger" (K02, the default here): the rally goal is the point under the finger (minus lift).
#   "stick": a floating joystick. The press point anywhere on the field is the stick's base;
#            the drag's direction and length (dead_px .. radius_px, screen) set the rally
#            point's direction and speed (sim.set_drive); dragging past radius_px pulls the
#            base along when follow is on. The finger never has to be near the squad.
# keys(v): arrow keys / WASD, a screen direction; moves the rally point at full speed while
# no finger steers and stops it when the keys are let go.
# KES-C-103 huddle(): the 集合 button, passed to the sim (BattleSim.huddle) and recorded like
# the finger, so a replay presses it on the same tick.
# When `recording` is on, every accepted command is logged with the sim tick at which
# it was applied, so the same record_log replays through play_entry() to the same events.
const Ground = preload("res://src/battle/ground.gd")
const NONE := -2
const FINGER := "finger"
const STICK := "stick"
const MODES := [STICK, FINGER]

var sim
var field := Rect2(0, 140, 720, 966)
var lift_mode := true
var control := FINGER
var stick := {"radius_px": 110.0, "dead_px": 12.0, "follow": true}
var pointer := NONE
var origin := Vector2.ZERO        # stick base (screen) while a stick finger is down
var knob := Vector2.ZERO          # last finger position (screen) while a stick finger is down
var key_dir := Vector2.ZERO       # held arrow / WASD direction (screen, unnormalised)
var cam := Vector2.ZERO           # KES-C-107: screen offset of the field (the dungeon's camera); finger goals undo it
var recording := false
var record_log: Array = []

func _init(squad_sim, play_field := Rect2(0, 140, 720, 966)):
    sim = squad_sim
    field = play_field

func lift() -> float:
    return float(sim.cfg.touch_lift_px) if lift_mode else 0.0

func in_field(p: Vector2) -> bool:
    return p.x >= field.position.x and p.x <= field.end.x and p.y >= field.position.y and p.y <= field.end.y

func down(id: int, p: Vector2) -> bool:
    if pointer != NONE or not in_field(p):
        return false
    pointer = id
    _record({"op": "down", "id": id, "x": p.x, "y": p.y})
    if control == STICK:
        origin = p
        _stick(p)
    else:
        _aim(p)
    return true

func move(id: int, p: Vector2):
    if id != pointer:
        return
    _record({"op": "move", "id": id, "x": p.x, "y": p.y})
    if control == STICK:
        _stick(p)
    else:
        _aim(p)

func up(id: int, canceled := false):
    if id != pointer:
        return
    _record({"op": "up", "id": id, "cancel": canceled})
    pointer = NONE
    sim.release()
    _apply_keys()

func clear():
    if pointer != NONE or key_dir != Vector2.ZERO:
        _record({"op": "clear"})
    pointer = NONE
    key_dir = Vector2.ZERO
    sim.release()

func set_lift_mode(on: bool):
    lift_mode = on
    _record({"op": "mode", "lift": on})

# KES-C-64: "stick" or "finger". A finger already down is dropped (the rally point stops).
func set_control(mode: String):
    assert(mode in MODES, "unknown control " + mode)
    if pointer != NONE:
        pointer = NONE
        sim.release()
    control = mode
    _record({"op": "control", "mode": mode})

# Stick tuning from ui.json "stick" (radius_px, dead_px, follow).
func set_stick(cfg: Dictionary):
    for k in cfg:
        stick[k] = cfg[k]

# Arrow keys / WASD as a screen direction (x right, y down; zero when none held).
func keys(v: Vector2):
    if v == key_dir:
        return
    key_dir = v
    _record({"op": "keys", "x": v.x, "y": v.y})
    if pointer == NONE:
        if v == Vector2.ZERO:
            sim.release()
        else:
            _apply_keys()

func _apply_keys():
    if key_dir != Vector2.ZERO:
        sim.set_drive(to_drive(key_dir.normalized()))

# A screen direction (length = speed fraction) -> ground drive: the rally point moves the way
# the finger points on screen, undoing the ground's vertical squash.
func to_drive(screen_dir: Vector2) -> Vector2:
    if screen_dir == Vector2.ZERO:
        return Vector2.ZERO
    var g := Vector2(screen_dir.x, screen_dir.y / float(sim.cfg.y_scale))
    return g.normalized() * minf(screen_dir.length(), 1.0)

# Speed fraction for a stick offset: 0 inside dead_px, 1 at radius_px and beyond.
func stick_amount(len_px: float) -> float:
    var r := float(stick.radius_px)
    var dz := float(stick.dead_px)
    return clampf((len_px - dz) / maxf(r - dz, 1.0), 0.0, 1.0)

func _stick(p: Vector2):
    knob = p
    var off := p - origin
    var r := float(stick.radius_px)
    if bool(stick.follow) and off.length() > r:
        origin = p - off.normalized() * r
        off = p - origin
    sim.set_drive(to_drive(off.normalized() * stick_amount(off.length())) if off != Vector2.ZERO else Vector2.ZERO)

# What the view draws for the stick: {} unless a stick finger is down; else the base, the
# knob (kept inside the ring) and the ring radius, in screen pixels.
func stick_model() -> Dictionary:
    if control != STICK or pointer == NONE:
        return {}
    var r := float(stick.radius_px)
    return {"origin": origin, "knob": origin + (knob - origin).limit_length(r), "radius": r}

# KES-C-103 集合: true when the sim took it (false on cooldown, alone, or a sim without it).
func huddle() -> bool:
    if not sim.has_method("huddle"):
        return false
    var ok: bool = sim.huddle()
    if ok:
        _record({"op": "huddle"})
    return ok

func _aim(p: Vector2):
    sim.set_goal(Ground.to_ground(sim.cfg, p - cam, lift()))

func _record(entry: Dictionary):
    if recording:
        entry.tick = sim.tick_count
        record_log.append(entry)

func play_entry(e: Dictionary):
    match str(e.op):
        "down":
            down(int(e.id), Vector2(e.x, e.y))
        "move":
            move(int(e.id), Vector2(e.x, e.y))
        "up":
            up(int(e.id), bool(e.cancel))
        "clear":
            clear()
        "mode":
            set_lift_mode(bool(e.lift))
        "control":
            set_control(str(e.mode))
        "keys":
            keys(Vector2(e.x, e.y))
        "huddle":
            huddle()
