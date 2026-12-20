extends RefCounted
# Standalone steering experiment. Keep screen input and drawing outside of the simulation.
var cfg: Dictionary
var center: Vector2
var goal: Vector2
var size: Vector2
var heroes: Array = []
var mobs: Array = []
var rays: Array = []
var kills := 0
var t := 0.0
var remaining := 0
var next_spawn := 0.0

func _init():
    cfg = JSON.parse_string(FileAccess.get_file_as_string("res://data/follow.json"))
    size = pair(cfg.world_size)
    reset()

func pair(a: Array) -> Vector2:
    return Vector2(a[0], a[1])

func reset():
    center = pair(cfg.start)
    goal = center
    heroes.clear()
    mobs.clear()
    rays.clear()
    kills = 0
    remaining = 24
    t = 0.0
    next_spawn = 0.0
    for slot in cfg.slots:
        heroes.append({"stats":slot,"p":center + pair(slot.offset),"cd":0.0,"returning":false,"intent":"FOLLOW"})

func screen(p: Vector2) -> Vector2:
    return Vector2(p.x, cfg.screen_origin_y+p.y*cfg.y_scale)

func aim(p: Vector2, lift: float):
    var margin := Vector2.ONE * float(cfg.center_margin)
    goal = Vector2(p.x,(p.y-lift-cfg.screen_origin_y)/cfg.y_scale).clamp(margin, size-margin)

func stop():
    goal = center

func spawn():
    var count := mini(6, remaining)
    for i in range(count):
        var index := 24-remaining
        var pos := Vector2(90 + (index*103+17)%540, 75+(index*61)%310)
        mobs.append({"id":index,"p":pos,"hp":42.0})
        remaining -= 1
    next_spawn = t+6.0

func tick(dt: float):
    t += dt
    if remaining>0 and t>=next_spawn:
        spawn()
    center = center.move_toward(goal, dt*cfg.anchor_speed)
    for m in mobs:
        m.p = m.p.move_toward(center, minf(86*dt, maxf(0,m.p.distance_to(center)-80)))
    for h in heroes:
        steer(h,dt)
    for i in range(mobs.size()-1,-1,-1):
        if mobs[i].hp<=0:
            kills+=1
            mobs.remove_at(i)
    while not rays.is_empty() and rays[0].until<=t:
        rays.pop_front()

func steer(h: Dictionary, dt: float):
    var slot: Vector2 = center+pair(h.stats.offset)
    var dist: float = h.p.distance_to(center)
    h.cd = maxf(0,h.cd-dt)
    if dist > cfg.leash:
        h.returning=true
    elif dist <= cfg.return_at:
        h.returning=false
    var speed: float = h.stats.speed
    var dest := slot
    h.intent="FOLLOW"
    if h.returning:
        h.intent="RETURN"
        speed *= cfg.return_multiplier
    else:
        var target = null
        var best := INF
        for m in mobs:
            if m.hp<=0 or m.p.distance_to(center)>cfg.radius:
                continue
            var d: float = m.p.distance_squared_to(h.p)
            if d<best:
                target=m
                best=d
        if target!=null:
            if best>h.stats.range*h.stats.range:
                dest=target.p
                h.intent="CHASE"
            else:
                h.intent="ATTACK"
                if h.stats.id=="bruno":
                    dest=h.p
                if h.cd<=0:
                    target.hp-=h.stats.damage
                    h.cd=h.stats.cd
                    rays.append({"a":h.p,"b":target.p,"until":t+0.12,"id":h.stats.id})
    h.p=h.p.move_toward(dest,speed*dt).clamp(Vector2(28,28),size-Vector2(28,28))
