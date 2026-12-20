extends SceneTree
const Sim=preload("res://src/sim.gd")
var failures:=0
func check(ok:bool,what:String):
    if not ok:
        failures+=1
        printerr("FAIL ",what)
func _initialize():
    var s=Sim.new()
    var dt:=1.0/60
    check(s.heroes.size()==3,"team size")
    s.aim(s.screen(s.center)+Vector2(0,96),96)
    check(s.goal.is_equal_approx(s.center),"projection + offset")
    s.aim(Vector2(-999,0),96)
    check(s.goal==Vector2(130,130),"clamp")
    s.remaining=0
    var seen:=false
    for i in range(220):
        var prev=s.center
        s.tick(dt)
        check(s.center.distance_to(prev)<8.76,"speed bound")
        for h in s.heroes:
            seen=seen or h.returning
    check(seen,"return branch exercised")
    for h in s.heroes:
        check(h.p.distance_to(s.center+s.pair(h.stats.offset))<1,"slot settled")
    s.aim(Vector2(410,702),0)
    s.tick(dt)
    var c=s.center
    s.stop()
    s.tick(dt)
    check(s.center==c,"release stops anchor")
    s.reset()
    s.remaining=0
    s.mobs=[{"p":s.center+Vector2(180,0),"hp":42.0,"id":77}]
    s.tick(dt)
    check(s.rays.is_empty(),"no ranged attacks outside circle")
    s.reset()
    for i in range(3600):
        s.tick(dt)
    check(s.kills==24,"full lab wave")
    s.reset()
    check(s.rays.is_empty() and s.kills==0 and s.mobs.is_empty(),"restart clean")
    print("SQUAD_LAB failures=",failures)
    quit(1 if failures else 0)
