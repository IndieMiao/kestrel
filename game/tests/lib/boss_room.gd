extends RefCounted
# KES-C-51 room above the boss (tests/c31_boss.gd test_room, tests/c51_shots.gd): with the
# rally point straight above the boss's opening spot and the heroes on their slots, every
# hero sprite (its whole atlas cell, padding included) lies below the boss bar and its frame
# and above the boss sprite, so the squad can stand there without covering either.
const Ground = preload("res://src/battle/ground.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")

static func place(sim, c: Vector2):
    sim.center = c
    sim.goal = c
    for h in sim.heroes:
        h.p = c + sim.pair(h.stats.offset)
        h.target = sim.NO_TARGET

static func norm(r: Rect2) -> Rect2:
    return r.abs()

# Screen rects {bar, boss, heroes: [...]} for the current state.
static func rects(view, sim) -> Dictionary:
    var b = sim.find_mob(sim.boss_id)
    var bar: Rect2 = BattleFlow.rect(view.flow.ui.layout.boss_bar).grow(12)   # the nine-patch frame
    var boss: Rect2 = norm(view.mob_sprites.draw_info(sim, b, Ground.to_screen(sim.cfg, b.p)).rect)
    var heroes: Array = []
    for h in sim.heroes:
        heroes.append(norm(view.sprites.draw_info(sim, h, Ground.to_screen(sim.cfg, h.p)).rect))
    return {"bar": bar, "boss": boss, "heroes": heroes}

static func fits(view, sim) -> bool:
    var r := rects(view, sim)
    for hr in r.heroes:
        if hr.position.y < r.bar.end.y or hr.end.y > r.boss.position.y or hr.intersects(r.boss):
            return false
    return true

# Ground distances d (rally point at boss - (0, d)) where the squad fits, in steps of 5.
static func spots(view, sim) -> Array:
    var b = sim.find_mob(sim.boss_id)
    var out: Array = []
    var keep: Vector2 = sim.center
    for d in range(100, 700, 5):
        var c: Vector2 = b.p - Vector2(0, d)
        if c.y < Ground.goal_box(sim.cfg).position.y:
            break
        place(sim, c)
        if fits(view, sim):
            out.append(d)
    place(sim, keep)
    return out
