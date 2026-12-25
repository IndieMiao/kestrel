"""KES-C-103: record the 集合 button clip (game/tests/c103_clip.gd) on a virtual screen, like tools/record_tour.py.

    python3 tools/record_clip.py                 # -> build/clip/kestrel-huddle.mp4 and a JSON report
    python3 tools/record_clip.py --out <mp4> --fps 30

Needs Linux with Xvfb (xvfb-run), ffmpeg/ffprobe and Godot 4.8 stable (GODOT_BIN). Uses record_tour's scratch
copy of game/ (window override = viewport, so Movie Maker renders every 720x1280 frame), drops the audio and
encodes H.264. The title card and the bottom strip say "非实体屏幕". Never uploads or publishes anything.
"""
import argparse,json,platform,re,shutil,socket,subprocess,sys,tempfile
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
import record_tour as rt

SCRIPT='res://tests/c103_clip.gd'
DURATION=(20.0,120.0)
DEFAULT_OUT=rt.root/'build'/'clip'/'kestrel-huddle.mp4'

def parse_log(text):
    if 'SCRIPT ERROR' in text:
        raise SystemExit('clip script error (see the Godot output above)')
    m=re.search(r'^C103_CLIP failures=(\d+)$',text,re.M)
    if not m or m.group(1)!='0':
        raise SystemExit('clip did not finish with failures=0')
    run=re.search(r'^CLIP_RUN (.*)$',text,re.M)
    adapter=re.search(r'^CLIP start .* adapter=(.*)$',text,re.M)
    return {'run':run.group(1) if run else '','adapter':adapter.group(1).strip() if adapter else ''}

def main(argv=None):
    ap=argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--out',type=Path,default=DEFAULT_OUT)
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
    work=Path(tempfile.mkdtemp(prefix='kestrel-clip-'))
    try:
        movie=work/'clip.avi'
        proj=rt.stage_project(work/'game')
        cmd=rt.godot_cmd(godot,movie,fps,commit,a.machine,project=proj)
        cmd[cmd.index(rt.SCRIPT)]=SCRIPT
        print('>',' '.join(cmd),flush=True)
        cp=subprocess.run(cmd,cwd=rt.root,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,encoding='utf-8',errors='replace')
        print(cp.stdout)
        if cp.returncode:
            raise SystemExit('Godot exited %d'%cp.returncode)
        clip=parse_log(cp.stdout)
        if not movie.exists():
            raise SystemExit('Movie Maker wrote no %s'%movie)
        a.out.parent.mkdir(parents=True,exist_ok=True)
        subprocess.run(rt.encode_cmd(movie,a.out,rt.pick_encoder()),check=True)
        facts=rt.check_probe(rt.probe(a.out),duration=DURATION)
    finally:
        shutil.rmtree(work,ignore_errors=True)
    report={'ok':True,'out':str(a.out),'bytes':a.out.stat().st_size,'sha256':rt.sha256(a.out),**facts,'commit':commit,
            'machine':a.machine,'screen':'Xvfb %dx%d'%rt.SIZE,'adapter':clip['adapter'],'godot':version,'run':clip['run']}
    print(json.dumps(report,ensure_ascii=False,indent=1))
    return 0

if __name__=='__main__':
    sys.exit(main())
