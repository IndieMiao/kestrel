extends SceneTree
## Reads a real `tools/assets.py pack` output. Usage:
## godot --headless --path game --script res://tests/asset_pack_smoke.gd -- <path/to/hero.route.anim.json>
## K08a: check.py also runs it on the four sets installed under res://assets/sprites/.
## KES-C-37: those are the old-school 32 px sets (route pixel32, own foot anchor 0.94).
const AnimAtlas=preload("res://src/anim_atlas.gd")
const DIRS:=["S","SW","W","NW","N","NE","E","SE"]
const ANCHOR_Y:={"pixel":0.82,"render":0.82,"pixel32":0.94,"pixel64":0.94}   # art/contract.json routes
const SPEC:={"idle":[6,8,true],"run":[8,12,true],"attack":[8,16,false],"hit":[4,12,false],"down":[8,12,false]}
var failures:=0

func check(ok:bool,what:String):
    if not ok:
        failures+=1
        printerr("FAIL ",what)

func _initialize():
    var args:=OS.get_cmdline_user_args()
    check(args.size()==1,"expects one metadata path after --")
    if args.size()==1:
        run(args[0])
    print("ASSET_PACK failures=",failures)
    quit(1 if failures else 0)

func run(path:String):
    var atlas=AnimAtlas.new()
    check(atlas.load_file(path),"load metadata: "+atlas.error)
    if atlas.meta.is_empty():
        return
    check(Array(atlas.directions())==DIRS,"eight-direction row order")
    var ay:float=ANCHOR_Y.get(str(atlas.meta.get("route","")),0.82)
    check(atlas.meta.anchor==[0.5,ay],"anchor contract")
    var c:Vector2i=atlas.cell()
    var pad:=int(atlas.meta.padding_px)
    var content:=c-Vector2i(2*pad,2*pad)
    check(atlas.pivot().is_equal_approx(Vector2(pad+0.5*content.x,pad+ay*content.y)),"pivot from anchor")
    for anim in SPEC:
        check(atlas.has_anim(anim),"has "+anim)
        if not atlas.has_anim(anim):
            continue
        var a:Dictionary=atlas.meta.animations[anim]
        var n:int=SPEC[anim][0]
        check(atlas.frame_count(anim)==n and int(a.fps)==SPEC[anim][1] and a.loop==SPEC[anim][2],anim+" frames/fps/loop")
        # Bytes, as the game reads them (hero_sprites.gd): installed atlases are importer="keep" files.
        var img:=Image.new()
        img.load_png_from_buffer(FileAccess.get_file_as_bytes(atlas.atlas_path(anim)))
        check(img!=null and not img.is_empty(),anim+" atlas loads")
        if img==null or img.is_empty():
            continue
        check(img.get_size()==Vector2i(n*c.x,DIRS.size()*c.y),anim+" atlas size")
        check(img.get_size()==Vector2i(int(a.atlas_px[0]),int(a.atlas_px[1])),anim+" atlas_px")
        for dir in DIRS:
            for f in range(n):
                var rect:Rect2i=atlas.frame_rect(anim,dir,f)
                check(rect.position==Vector2i(f*c.x,DIRS.find(dir)*c.y),anim+" rect "+dir+str(f))
                check(not img.get_region(Rect2i(rect.position+Vector2i(pad,pad),content)).is_invisible(),anim+" frame drawn "+dir+str(f))
                check(img.get_region(Rect2i(rect.position,Vector2i(c.x,pad))).is_invisible(),anim+" top padding clear "+dir+str(f))
                check(img.get_region(Rect2i(rect.position+Vector2i(0,c.y-pad),Vector2i(c.x,pad))).is_invisible(),anim+" bottom padding clear "+dir+str(f))
        var south:=img.get_region(atlas.frame_rect(anim,"S",0)).get_data()
        var north:=img.get_region(atlas.frame_rect(anim,"N",0)).get_data()
        check(south!=north,anim+" S and N rows differ")
    # timing: loops wrap, one-shots hold, attack contact on the 4th frame (1-based)
    check(atlas.frame_at("idle",0.0)==0 and atlas.frame_at("idle",0.74)==5 and atlas.frame_at("idle",0.75)==0,"idle loops at 8 fps")
    check(atlas.frame_at("attack",10.0)==7,"attack holds last frame")
    check(is_equal_approx(atlas.contact_time("attack"),3.0/16.0),"attack contact time")
    check(atlas.frame_at("attack",atlas.contact_time("attack"))==3,"contact time shows frame 4")
    check(atlas.contact_time("run")<0,"run has no contact frame")
    check(atlas.direction_for(Vector2(0,1))=="S" and atlas.direction_for(Vector2(1,0))=="E","direction S/E")
    check(atlas.direction_for(Vector2(-1,-1))=="NW" and atlas.direction_for(Vector2(1,1))=="SE","direction diagonals")
    check(atlas.direction_for(Vector2(0,-1))=="N" and atlas.direction_for(Vector2(-1,0.2))=="W","direction N/W")
    var bad=AnimAtlas.new()
    check(not bad.load_file(path.get_base_dir().path_join("missing.anim.json")) and bad.error!="","missing metadata rejected")
