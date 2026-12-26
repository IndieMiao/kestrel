"""KES-C-113: record the fourth dungeon experiment clips (game/tests/c113_clip.gd) on a virtual screen, like tools/record_clip.py.

    python3 tools/record_c113.py                       # -> build/clip/c113-*.mp4 and a JSON report
    python3 tools/record_c113.py --out-dir <dir> --fps 30

Two clips, every ambience switch on: the no-boss stage (dungeon_01, seed 3, jungle) with the fog opening, the new
border canopies and the tree fade; the boss stage (dungeon_02, seed 2, dungeon) with the torch light, then (test
set-up) the boss arena: braziers, rune glow, the red dim while the boss warns. Same machinery as tools/record_c107.py. Needs Linux with Xvfb (xvfb-run), ffmpeg/ffprobe and Godot 4.8 stable (GODOT_BIN).
Uses record_tour's scratch copy of game/ (window override = viewport), drops the audio, encodes H.264.
The title card and the bottom strip say "非实体屏幕". Never uploads or publishes anything.
"""
import argparse,json,platform,re,shutil,socket,subprocess,sys,tempfile
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
import record_tour as rt

SCRIPT='res://tests/c113_clip.gd'
CLIPS=(('c113-jungle-fog-seed3',['--stage','dungeon_01','--seed','3','--fog','--play','75']),
       ('c113-boss-dungeon-seed2',['--stage','dungeon_02','--seed','2','--arena','--play','80']))
DURATION=(30.0,360.0)

def parse_log(text):
    if 'SCRIPT ERROR' in text:
        raise SystemExit('clip script error (see the Godot output above)')
    m=re.search(r'^C113_CLIP failures=(\d+)$',text,re.M)
    if not m or m.group(1)!='0':
        raise SystemExit('clip did not finish with failures=0')
    run=re.search(r'^CLIP_RUN (.*)$',text,re.M)
    extra=re.search(r'^CLIP_EXTRA (.*)$',text,re.M)
    adapter=re.search(r'^CLIP start .* adapter=(.*?) stage=',text,re.M)
    return {'run':run.group(1) if run else '','extra':extra.group(1) if extra else '','adapter':adapter.group(1).strip() if adapter else ''}

def main(argv=None):
    ap=argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--out-dir',type=Path,default=rt.root/'build'/'clip')
    ap.add_argument('--fps',type=int,default=30)
    ap.add_argument('--machine',default=socket.gethostname())
    a=ap.parse_args(argv)
    fps=rt.check_fps(a.fps)
    godot=rt.find_godot()
    missing=rt.preflight(godot=godot)
    if platform.system()!='Linux':
        missing.append('platform: %s; the virtual screen needs Linux with Xvfb'%platform.system())
    if missing:
        print(json.dumps({'ok':False,'missing':missing},ensure_ascii=False,indent=1))
        return 1
    version=subprocess.run([godot,'--version'],capture_output=True,text=True).stdout.strip()
    if not version.startswith('4.8.stable'):
        raise SystemExit('Godot %r is not 4.8 stable (GODOT_BIN)'%version)
    commit=rt.commit_label()
    work=Path(tempfile.mkdtemp(prefix='kestrel-c113-'))
    reports=[]
    try:
        proj=rt.stage_project(work/'game')
        for name,extra in CLIPS:
            movie=work/(name+'.avi')
            cmd=rt.godot_cmd(godot,movie,fps,commit,a.machine,project=proj)
            cmd[cmd.index(rt.SCRIPT)]=SCRIPT
            cmd+=extra
            print('>',' '.join(cmd),flush=True)
            cp=subprocess.run(cmd,cwd=rt.root,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,encoding='utf-8',errors='replace')
            print(cp.stdout)
            if cp.returncode:
                raise SystemExit('Godot exited %d'%cp.returncode)
            clip=parse_log(cp.stdout)
            if not movie.exists():
                raise SystemExit('Movie Maker wrote no %s'%movie)
            out=a.out_dir/(name+'.mp4')
            out.parent.mkdir(parents=True,exist_ok=True)
            subprocess.run(rt.encode_cmd(movie,out,rt.pick_encoder()),check=True)
            movie.unlink()
            facts=rt.check_probe(rt.probe(out),duration=DURATION)
            reports.append({'out':str(out),'bytes':out.stat().st_size,'sha256':rt.sha256(out),**facts,'run':clip['run'],'extra':clip['extra'],'adapter':clip['adapter']})
    finally:
        shutil.rmtree(work,ignore_errors=True)
    print(json.dumps({'ok':True,'commit':commit,'machine':a.machine,'screen':'Xvfb %dx%d'%rt.SIZE,'godot':version,'clips':reports},ensure_ascii=False,indent=1))
    return 0

if __name__=='__main__':
    sys.exit(main())
