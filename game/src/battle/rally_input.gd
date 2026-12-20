extends RefCounted
# Finger -> rally commands. Owns pointer ownership, lift mode and the play field rect.
# No Node access: views feed it screen positions, tests feed it synthetic ones.
#
# Rules (docs/02): only the first finger inside the field moves the squad; a second
# finger cannot take over; release or cancel stops the rally point where it is;
# clear() (pause, focus loss) drops the pointer so a later lift or drag is ignored.
# When `recording` is on, every accepted command is logged with the sim tick at which
# it was applied, so the same record_log replays through play_entry() to the same events.
const Ground = preload("res://src/battle/ground.gd")
const NONE := -2

var sim
var field := Rect2(0, 140, 720, 966)
var lift_mode := true
var pointer := NONE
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
    _aim(p)
    return true

func move(id: int, p: Vector2):
    if id != pointer:
        return
    _record({"op": "move", "id": id, "x": p.x, "y": p.y})
    _aim(p)

func up(id: int, canceled := false):
    if id != pointer:
        return
    _record({"op": "up", "id": id, "cancel": canceled})
    pointer = NONE
    sim.release()

func clear():
    if pointer != NONE:
        _record({"op": "clear"})
    pointer = NONE
    sim.release()

func set_lift_mode(on: bool):
    lift_mode = on
    _record({"op": "mode", "lift": on})

func _aim(p: Vector2):
    sim.set_goal(Ground.to_ground(sim.cfg, p, lift()))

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
