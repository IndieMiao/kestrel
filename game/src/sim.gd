extends "res://src/battle/squad_sim.gd"
# Squad lab facade over the K02 simulation module (src/battle/squad_sim.gd).
# Keeps the original lab API (tick/aim/stop/screen/rays/t) so the squad lab scene
# and its two headless tests keep working. Rays are display-only and are rebuilt
# from attack_hit events; they never feed back into the simulation.
const RAY_SEC := 0.12
var rays: Array = []
var t: float:
    get:
        return float(tick_count) / hz

func reset():
    super.reset()
    rays = []

func screen(p: Vector2) -> Vector2:
    return Ground.to_screen(cfg, p)

func aim(p: Vector2, lift: float):
    set_goal(Ground.to_ground(cfg, p, lift))

func stop():
    release()

# Real-time entry used by the lab: accumulates into fixed 60 Hz steps.
func tick(seconds: float):
    advance(seconds)
    for e in drain_events():
        if e.type == "attack_hit":
            var h = heroes[_hero_index(e.hero)]
            rays.append({"a": h.p, "b": e.impact, "until": t + RAY_SEC, "id": e.hero})
    while not rays.is_empty() and rays[0].until <= t:
        rays.pop_front()

func _hero_index(id: String) -> int:
    for h in heroes:
        if h.stats.id == id:
            return h.index
    return 0
