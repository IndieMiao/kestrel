"""KES-C-131: record the four new enemies clip (game/tests/c131_clip.gd) and its screenshots on a virtual screen.

    python3 tools/record_c131.py                          # -> build/clip/c131-mobs.mp4, PNGs and a JSON report
    python3 tools/record_c131.py --screen gamescope       # no Xvfb: gamescope's headless backend (GPU, no window)
    python3 tools/record_c131.py --out-dir <dir> --fps 30

One clip through the game's own scene (scenes/battle.tscn), test set-up in memory (said on the title card and in
the strip): the shaman's ward (1-2), the bomber's circle and blast (1-1), the spider's aim line and web (1-4), the
skeleton's pile, rise and shatter (1-3), the codex. The screenshots are taken in the same run (--shots). Needs Linux
with Xvfb (xvfb-run) or gamescope, ffmpeg/ffprobe and Godot 4.8 stable (GODOT_BIN). Uses record_tour's scratch copy
of game/ (window override = viewport), drops the audio, encodes H.264. Never uploads or publishes anything.
"""
import argparse,json,platform,re,shutil,socket,subprocess,sys,tempfile
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
import record_tour as rt

SCRIPT='res://tests/c131_clip.gd'
DURATION=(20.0,180.0)

def parse_log(text):
    if 'SCRIPT ERROR' in text:
        raise SystemExit('clip script error (see the Godot output above)')
    m=re.search(r'^C131_CLIP failures=(\d+)$',text,re.M)
    if not m or m.group(1)!='0':
        raise SystemExit('clip did not finish with failures=0')
    run=re.search(r'^CLIP_RUN (.*)$',text,re.M)
    adapter=re.search(r'^CLIP start .* adapter=(.*?) shots=',text,re.M)
    return {'run':run.group(1) if run else '','adapter':adapter.group(1).strip() if adapter else '',
            'shots':re.findall(r'^CLIP_SHOT (\S+)',text,re.M)}

def screen_cmd(screen,size=rt.SIZE):
    w,h=size
    if screen=='gamescope':
        return ['gamescope','--backend','headless','-W',str(w),'-H',str(h),'-w',str(w),'-h',str(h),'--'],'gamescope 无界面后端 %d×%d'%(w,h)
    return ['xvfb-run','-a','-s','-screen 0 '+rt.XVFB_SCREEN],'Xvfb 虚拟屏幕 %d×%d'%(w,h)

def main(argv=None):
    ap=argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--out-dir',type=Path,default=rt.root/'build'/'clip')
    ap.add_argument('--fps',type=int,default=30)
    ap.add_argument('--machine',default=socket.gethostname())
    ap.add_argument('--screen',choices=('xvfb','gamescope'),default='xvfb')
    a=ap.parse_args(argv)
    fps=rt.check_fps(a.fps)
    godot=rt.find_godot()
    missing=[x for x in rt.preflight(godot=godot) if not (a.screen=='gamescope' and x.startswith('xvfb-run'))]
    if a.screen=='gamescope' and not shutil.which('gamescope'):
        missing.append('gamescope: not found (or use --screen xvfb)')
    if platform.system()!='Linux':
        missing.append('platform: %s; the virtual screen needs Linux'%platform.system())
    if missing:
        print(json.dumps({'ok':False,'missing':missing},ensure_ascii=False,indent=1))
        return 1
    version=subprocess.run([godot,'--version'],capture_output=True,text=True).stdout.strip()
    if not version.startswith('4.8.stable'):
        raise SystemExit('Godot %r is not 4.8 stable (GODOT_BIN)'%version)
    commit=rt.commit_label()
    work=Path(tempfile.mkdtemp(prefix='kestrel-c131-'))
    try:
        proj=rt.stage_project(work/'game')
        movie=work/'c131-mobs.avi'
        shots=a.out_dir/'c131-shots'
        shots.mkdir(parents=True,exist_ok=True)
        wrap,label=screen_cmd(a.screen)
        cmd=rt.godot_cmd(godot,movie,fps,commit,a.machine,project=proj)
        cmd=wrap+cmd[cmd.index(godot):]
        cmd[cmd.index(rt.SCRIPT)]=SCRIPT
        cmd[cmd.index('--screen')+1]=label
        cmd+=['--shots',str(shots.resolve())]
        print('>',' '.join(cmd),flush=True)
        cp=subprocess.run(cmd,cwd=rt.root,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,encoding='utf-8',errors='replace')
        print(cp.stdout)
        if cp.returncode:
            raise SystemExit('Godot exited %d'%cp.returncode)
        clip=parse_log(cp.stdout)
        if not movie.exists():
            raise SystemExit('Movie Maker wrote no %s'%movie)
        out=a.out_dir/'c131-mobs.mp4'
        subprocess.run(rt.encode_cmd(movie,out,rt.pick_encoder()),check=True)
        movie.unlink()
        facts=rt.check_probe(rt.probe(out),duration=DURATION)
        pngs=[{'file':str(shots/(n+'.png')),'sha256':rt.sha256(shots/(n+'.png'))} for n in clip['shots']]
        report={'out':str(out),'bytes':out.stat().st_size,'sha256':rt.sha256(out),**facts,'run':clip['run'],'adapter':clip['adapter'],'shots':pngs}
    finally:
        shutil.rmtree(work,ignore_errors=True)
    print(json.dumps({'ok':True,'commit':commit,'machine':a.machine,'screen':label,'godot':version,'clip':report},ensure_ascii=False,indent=1))
    return 0

if __name__=='__main__':
    sys.exit(main())
