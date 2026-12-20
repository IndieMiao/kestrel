extends RefCounted
## Reads the animation metadata written by `tools/assets.py pack` (kind kestrel.sprite_anim).
## Presentation only: maps (animation, direction, time) to an atlas cell. It never decides hits;
## contact_time() exists so views can align the swing with the logic tick (docs/06).

const KIND:="kestrel.sprite_anim"

var meta:Dictionary={}
var base_dir:=""
var error:=""

func load_file(path:String)->bool:
    var text:=FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
    if text.is_empty():
        error="cannot read "+path
        return false
    var data=JSON.parse_string(text)
    if typeof(data)!=TYPE_DICTIONARY or data.get("kind")!=KIND:
        error=path+" is not "+KIND
        return false
    meta=data
    base_dir=path.get_base_dir()
    error=""
    return true

func directions()->PackedStringArray:
    return PackedStringArray(meta.directions)

func has_anim(anim:String)->bool:
    return meta.animations.has(anim)

func cell()->Vector2i:
    return Vector2i(int(meta.cell_px[0]),int(meta.cell_px[1]))

## Foot point inside a cell, in pixels (padding included).
func pivot()->Vector2:
    return Vector2(float(meta.pivot_px[0]),float(meta.pivot_px[1]))

func frame_count(anim:String)->int:
    return int(meta.animations[anim].frames)

func atlas_path(anim:String)->String:
    return base_dir.path_join(meta.animations[anim].atlas)

## Whole cell (padding included) for a 0-based frame.
func frame_rect(anim:String,dir:String,frame:int)->Rect2i:
    var r:=int(meta.animations[anim].rows[dir])
    var c:=cell()
    return Rect2i(frame*c.x,r*c.y,c.x,c.y)

## 0-based frame shown at time t seconds; loops wrap, one-shots hold the last frame.
func frame_at(anim:String,t:float)->int:
    var a:Dictionary=meta.animations[anim]
    var n:=int(a.frames)
    var f:=int(floor(max(t,0.0)*float(a.fps)+0.000001))
    return posmod(f,n) if a.loop else mini(f,n-1)

## Seconds from animation start to the 1-based contact frame, or -1 when the action has none.
func contact_time(anim:String)->float:
    var a:Dictionary=meta.animations[anim]
    if a.get("contact_frame")==null:
        return -1.0
    return float(int(a.contact_frame)-1)/float(a.fps)

## Nearest of the eight rows for a screen-space facing vector (y down, S faces the viewer).
func direction_for(v:Vector2)->String:
    var dirs:=directions()
    if v==Vector2.ZERO:
        return dirs[0]
    var step:=roundi((rad_to_deg(atan2(v.y,v.x))-90.0)/45.0)
    return dirs[posmod(step,dirs.size())]
