extends SceneTree
var failed := 0
var lab
func check(ok, name):
    if not ok:
        failed+=1
        printerr("FAIL ",name)

func touch(id:int, down:bool, pos: Vector2, cancel:=false):
    var ev:=InputEventScreenTouch.new()
    ev.index=id
    ev.pressed=down
    ev.position=pos
    ev.canceled=cancel
    lab._input(ev)

func _initialize():
    lab=load("res://squad_lab.tscn").instantiate()
    root.add_child(lab)
    var spot=Vector2(450,720)
    touch(0,true,spot)
    var goal=lab.sim.goal
    check(is_equal_approx(lab.sim.screen(goal).y,624.0),"offset aim")
    touch(1,true,Vector2(62,460))
    touch(1,false,Vector2(62,460))
    check(lab.sim.goal==goal and lab.pointer==0,"primary pointer held")
    touch(0,false,spot,true)
    check(lab.sim.center==lab.sim.goal and lab.pointer==-2,"cancel")
    touch(2,true,Vector2(520,1185))
    touch(2,true,spot)
    check(is_equal_approx(lab.sim.screen(lab.sim.goal).y,720.0),"direct aim")
    lab._notification(MainLoop.NOTIFICATION_APPLICATION_FOCUS_OUT)
    check(lab.paused and lab.pointer==-2 and lab.sim.center==lab.sim.goal,"focus loss")
    touch(2,true,Vector2(600,66))
    check(not lab.paused and lab.pointer==-2,"resume")
    touch(3,true,Vector2(130,1170))
    check(not lab.running and lab.sim.kills==0,"retry")
    lab.free()
    print("INPUT_LAB failures=",failed)
    quit(1 if failed else 0)
