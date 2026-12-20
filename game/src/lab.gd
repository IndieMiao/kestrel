extends Node2D
const Sim = preload("res://src/sim.gd")
const TOP = Rect2(536,33,162,75)
const AGAIN = Rect2(25,1152,220,86)
const MODE = Rect2(269,1152,425,86)
const HERO = [Color("286ade"),Color("ef6e36"),Color("008f95")]
var sim = Sim.new()
var pointer := -2
var running := false
var paused := false
var offset := true

func release():
    pointer=-2
    sim.stop()

func _notification(what):
    if what==NOTIFICATION_APPLICATION_FOCUS_OUT or what==NOTIFICATION_APPLICATION_PAUSED:
        if sim!=null:
            release()
            paused=running

func press(p:Vector2, id:int):
    if pointer!=-2:
        return
    if AGAIN.has_point(p):
        sim.reset()
        running=false
        paused=false
    elif TOP.has_point(p) and running:
        paused=not paused
        release()
    elif MODE.has_point(p):
        offset=not offset
    elif p.y>=140 and p.y<=1106 and p.x>=0 and p.x<=720 and not paused and sim.kills < 24:
        pointer=id
        running=true
        move(p)

func move(p:Vector2):
    sim.aim(p,sim.cfg.touch_lift_px if offset else 0.0)

func _input(e):
    if e is InputEventScreenTouch:
        if e.pressed and not e.canceled:
            press(e.position,e.index)
        elif pointer==e.index:
            release()
    elif e is InputEventScreenDrag and pointer==e.index:
        move(e.position)
    elif e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_LEFT:
        if e.pressed:
            press(e.position,-1)
        elif pointer==-1:
            release()
    elif e is InputEventMouseMotion and pointer==-1:
        move(e.position)

func _physics_process(delta):
    if running and not paused and sim.kills < 24:
        sim.tick(delta)
        if sim.remaining==0 and sim.mobs.is_empty():
            running=false
            release()
    queue_redraw()

func label(p:Vector2,s:String,font_size:int,col:=Color.WHITE):
    draw_string(ThemeDB.fallback_font,p,s,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size,col)

func button(rect:Rect2,s:String):
    draw_rect(rect,Color("264764"))
    draw_rect(rect,Color("49718d"),false,2)
    label(rect.position+Vector2(20,rect.size.y/2+8),s,24)

func _draw():
    draw_rect(Rect2(0,140,720,966),Color("254c46"))
    for i in range(12):
        draw_line(Vector2(0,145+80*i),Vector2(720,145+80*i),Color("32594e"),2)
    var c:Vector2=sim.screen(sim.center)
    if pointer!=-2:
        draw_dashed_line(c,sim.screen(sim.goal),Color("65ffe1"),3,9)
        draw_circle(sim.screen(sim.goal),9,Color.WHITE,false,3)
    draw_set_transform(c,0,Vector2(1,sim.cfg.y_scale))
    draw_circle(Vector2.ZERO,sim.cfg.radius,Color(0.1,1,0.78,0.12))
    draw_arc(Vector2.ZERO,sim.cfg.radius,0,TAU,96,Color("62feda"),4,true)
    draw_set_transform(Vector2.ZERO)
    draw_circle(c,6,Color.WHITE)
    for m in sim.mobs:
        var p:Vector2=sim.screen(m.p)
        draw_circle(p,19,Color("732f38"))
        draw_circle(p,15,Color("fb7154"))
        draw_line(p+Vector2(-15,-25),p+Vector2(-15+30*m.hp/42,-25),Color("ffdd89"),4)
    for r in sim.rays:
        draw_line(sim.screen(r.a),sim.screen(r.b),Color("ffe38b"),6,true)
    for i in range(3):
        var h:Dictionary=sim.heroes[i]
        var p:Vector2=sim.screen(h.p)
        draw_circle(p,29,Color("ffc768") if h.returning else Color("d8eeff"))
        draw_circle(p,25,HERO[i])
        label(p+Vector2(-9,9),["B","P","N"][i],25)
    draw_rect(Rect2(0,0,720,140),Color("10233a"))
    draw_rect(Rect2(0,1106,720,174),Color("10233a"))
    label(Vector2(25,54),"KESTREL   /   SQUAD LAB",25,Color("7bead3"))
    label(Vector2(25,105),"Defeated   %02d / 24        %04.1f s" % [sim.kills,sim.t],28)
    button(TOP,"RESUME" if paused else "PAUSE")
    button(AGAIN,"RESTART")
    button(MODE,"AIM   /   96 PX ABOVE" if offset else "AIM   /   DIRECT")
    if paused or not running:
        draw_rect(Rect2(90,465,540,136),Color("10233a"))
        var msg:="PAUSED" if paused else ("CLEAR  /  RESTART" if sim.kills==24 else "DRAG TO RALLY")
        label(Vector2(128,523),msg,34,Color("ffc865"))
        label(Vector2(128,570),"Knight   /   Bomber   /   Mage",24)
