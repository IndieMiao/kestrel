"""KES-C-28: record the tour (1-1, a pre-battle team change, 1-2, 1-3) on a virtual screen; KES-C-30 field gameplay;
KES-C-40 final cut: 1-3 lost once without dodging (the squad's death), retried with dodging through every boss
phase to the boss's death show, then a labelled full-field effects showcase. KES-C-53 (0.3.0): the tour starts on
home, unlocks the second hero slot, and the winning 1-3 must show the boss walking (boss_moves >= 1). KES-C-87 (0.3.2):
every run steers with the floating stick drawn (stick >= 1, KES-C-64), and the winning 1-3 shows the warning countdown
(fronts >= 1, KES-C-65), the cover rocks (rocks >= 1) and a barrage cast while they stand (cover_barrages >= 1, KES-C-67).
KES-C-91 (0.3.3): 1-1 opens with the squad walked to the left, bottom and right edges (edges = 3, KES-C-89) and shows
a physical normal attack hit (basic_phys >= 1), 1-2 an archer's magic hit (basic_magic >= 1, KES-C-90).

    python3 tools/record_tour.py                 # -> build/tour/kestrel-tour.mp4 and a JSON report
    python3 tools/record_tour.py --check         # preflight only, list what this machine is missing
    python3 tools/record_tour.py --out <mp4> --fps 30
    python3 tools/record_tour.py --audio         # keep the game's sound (KES-C-38); the title card says so

Needs a Linux machine with Xvfb (xvfb-run), ffmpeg/ffprobe and Godot 4.8 stable (GODOT_BIN).
Godot runs game/tests/tour_record.gd inside xvfb-run with Movie Maker (--write-movie, fixed
fps) from a scratch copy of game/ whose window override is the full viewport (Movie Maker takes
its frame size from window_width/height_override, not --resolution), so every frame is rendered (Mesa llvmpipe on a box without a GPU) and the game runs at
its own speed no matter how slow the renderer is. ffmpeg then drops the audio track and
encodes H.264 (MPEG-4 Part 2 when libx264 is missing). The title card and the bottom strip
say "非实体屏幕"; the title also shows the commit, the machine and the GL adapter.
The video is for the owner only; this tool never uploads or publishes it.
"""
import argparse,hashlib,json,os,platform,re,shutil,socket,subprocess,sys,tempfile
from pathlib import Path

root=Path(__file__).resolve().parents[1]
SCRIPT='res://tests/tour_record.gd'
SIZE=(720,1280)          # project viewport (game/project.godot)
XVFB_SCREEN='1080x1920x24'   # roomier than the window so it is never clamped
HZ=60                    # sim ticks per second; fps must divide it
DURATION=(60.0,300.0)    # sane length of the tour, seconds (KES-C-40 final cut is about 3.3 minutes)
STAGES=['pine_01','pine_02','pine_03','pine_03']
OUTCOMES=['victory','victory','defeat','victory']
DEFAULT_OUT=root/'build'/'tour'/'kestrel-tour.mp4'

def find_godot():
    return os.environ.get('GODOT_BIN') or shutil.which('godot') or shutil.which('godot4')

def preflight(which=shutil.which,godot=None):
    """Missing prerequisites, as human-readable lines (empty: ready)."""
    missing=[]
    for tool,why in (('xvfb-run','Xvfb virtual screen (apt install xvfb)'),('ffmpeg','ffmpeg encoder'),('ffprobe','ffprobe (comes with ffmpeg)')):
        if not which(tool):
            missing.append('%s: %s'%(tool,why))
    if not godot:
        missing.append('Godot: set GODOT_BIN to Godot 4.8 stable')
    elif not (Path(godot).exists() or which(godot)):
        missing.append('Godot: %s not found'%godot)
    return missing

def check_fps(fps):
    if fps<=0 or HZ%fps:
        raise SystemExit('--fps must divide %d (got %d)'%(HZ,fps))
    return fps

def commit_label(run=subprocess.run):
    """Short HEAD SHA, with +dirty when the work tree has changes (the video then is not exactly that commit)."""
    sha=run(['git','rev-parse','--short=12','HEAD'],cwd=root,capture_output=True,text=True,check=True).stdout.strip()
    dirty=run(['git','status','--porcelain'],cwd=root,capture_output=True,text=True,check=True).stdout.strip()
    return sha+('+dirty' if dirty else '')

def movie_settings(text,size=SIZE):
    """project.godot text with the window override set to size (Movie Maker records at that size)."""
    w,h=size
    if not re.search(r'^\[display\]$',text,re.M):
        raise SystemExit('project.godot has no [display] section')
    for key,v in (('window_width_override',w),('window_height_override',h)):
        line='window/size/%s=%d'%(key,v)
        text,n=re.subn(r'^window/size/%s=.*$'%key,line,text,flags=re.M)
        if not n:
            text=re.sub(r'^\[display\]$','[display]\n'+line,text,count=1,flags=re.M)
    return text

def stage_project(dst,size=SIZE):
    """Copy game/ to dst (without the .godot cache) and set its window override to size; the repo copy is untouched."""
    shutil.copytree(root/'game',dst,ignore=shutil.ignore_patterns('.godot'))
    pg=Path(dst)/'project.godot'
    pg.write_text(movie_settings(pg.read_text(encoding='utf-8'),size),encoding='utf-8')
    return Path(dst)

def project_version(project=None):
    for line in (Path(project or root/'game')/'project.godot').read_text(encoding='utf-8').splitlines():
        if line.startswith('config/version='):
            return line.split('=',1)[1].strip().strip('"')
    return ''

def godot_cmd(godot,movie,fps,commit,machine,size=SIZE,project=None,sound=False):
    w,h=size
    screen='Xvfb 虚拟屏幕 %d×%d'%(w,h)
    return ['xvfb-run','-a','-s','-screen 0 '+XVFB_SCREEN,godot,'--path',str(project or root/'game'),
            '--resolution','%dx%d'%(w,h),'--fixed-fps',str(fps),'--write-movie',str(movie),
            '--script',SCRIPT,'--','--fps',str(fps),'--commit',commit,'--machine',machine,'--screen',screen,
            '--version',project_version(project)]+(['--sound'] if sound else [])

def field(run,key):
    """Value of key=... in one TOUR_RUN line, None if absent."""
    m=re.search(r'\b%s=(\S+)'%key,run)
    return m.group(1) if m else None

def parse_log(text):
    """Stage runs and the adapter from the tour output; raises if the tour did not finish cleanly."""
    if 'SCRIPT ERROR' in text:
        raise SystemExit('tour script error (see the Godot output above)')
    m=re.search(r'^TOUR_RECORD failures=(\d+)$',text,re.M)
    if not m or m.group(1)!='0':
        raise SystemExit('tour did not finish with failures=0')
    runs=re.findall(r'^TOUR_RUN (.*)$',text,re.M)
    stages=[field(r,'stage') for r in runs]
    if stages!=STAGES or [field(r,'outcome') for r in runs]!=OUTCOMES:
        raise SystemExit('unexpected stage runs: %r'%runs)
    # KES-C-40: the first 1-3 ends with the squad wiped out; the second reaches every boss phase and the death show.
    if field(runs[2],'reason')!='hp':
        raise SystemExit('the first 1-3 run must end with the squad wiped out: %r'%runs[2])
    if int(field(runs[3],'phases') or 0)<3 or field(runs[3],'death_show')!='yes':
        raise SystemExit('the second 1-3 run must show all three boss phases and the death show: %r'%runs[3])
    # KES-C-53: the 0.3.0 tour must show the boss walking its route (KES-C-51) in the winning 1-3.
    if int(field(runs[3],'boss_moves') or 0)<1:
        raise SystemExit('the second 1-3 run must show the boss walking (boss_moves >= 1): %r'%runs[3])
    # KES-C-87: the 0.3.2 tour shows the floating stick in every run, and the countdown, the rocks and a barrage with rocks in the winning 1-3.
    for r in runs:
        if int(field(r,'stick') or 0)<1:
            raise SystemExit('every run must show the floating stick (stick >= 1): %r'%r)
    for k in ('fronts','rocks','cover_barrages'):
        if int(field(runs[3],k) or 0)<1:
            raise SystemExit('the second 1-3 run must show %s >= 1: %r'%(k,runs[3]))
    # KES-C-91: the 0.3.3 tour walks to the edges in 1-1 and shows both kinds of normal attack hit.
    if int(field(runs[0],'edges') or 0)!=3:
        raise SystemExit('the 1-1 run must reach the left, bottom and right edges (edges = 3): %r'%runs[0])
    if int(field(runs[0],'basic_phys') or 0)<1:
        raise SystemExit('the 1-1 run must show a physical normal attack hit (basic_phys >= 1): %r'%runs[0])
    if int(field(runs[1],'basic_magic') or 0)<1:
        raise SystemExit('the 1-2 run must show a magic normal attack hit (basic_magic >= 1): %r'%runs[1])
    if not re.search(r'^TOUR steps .*\bteam\b.*\bstart\b.*\bretry\b.*\bshowcase$',text,re.M):
        raise SystemExit('tour steps miss the team change, the 1-3 retry or the showcase')
    show=re.search(r'^TOUR_SHOWCASE .*\bfx_max=(\d+)',text,re.M)
    if not show or int(show.group(1))<20:
        raise SystemExit('no full-field effects showcase (fx_max >= 20)')
    adapter=re.search(r'^TOUR start .* adapter=(.*)$',text,re.M)
    return {'runs':runs,'showcase':re.search(r'^TOUR_SHOWCASE (.*)$',text,re.M).group(1),'adapter':adapter.group(1).strip() if adapter else ''}

def pick_encoder(run=subprocess.run):
    out=run(['ffmpeg','-hide_banner','-encoders'],capture_output=True,text=True).stdout
    if re.search(r'^\s*V\S*\s+libx264\s',out,re.M):
        return ['-c:v','libx264','-preset','medium','-crf','20','-pix_fmt','yuv420p']
    return ['-c:v','mpeg4','-q:v','3','-pix_fmt','yuv420p']

def encode_cmd(src,out,encoder,audio=False):
    # KES-C-38: --audio keeps the game's own mix (AAC) for listening to the recorded sounds; default stays silent.
    sound=['-c:a','aac','-b:a','128k'] if audio else ['-an']
    return ['ffmpeg','-hide_banner','-loglevel','error','-y','-i',str(src),*sound,*encoder,'-movflags','+faststart',str(out)]

def probe(path,run=subprocess.run):
    cp=run(['ffprobe','-v','error','-show_streams','-show_format','-of','json',str(path)],capture_output=True,text=True,check=True)
    return json.loads(cp.stdout)

def check_probe(info,size=SIZE,duration=DURATION,audio=False):
    """Video facts from ffprobe JSON; raises unless one video stream of the given size, sane length, and an audio
    stream exactly when audio is asked for."""
    streams=info.get('streams',[])
    video=[s for s in streams if s.get('codec_type')=='video']
    has_audio=any(s.get('codec_type')=='audio' for s in streams)
    if has_audio and not audio:
        raise SystemExit('the mp4 still has an audio stream')
    if audio and not has_audio:
        raise SystemExit('the mp4 has no audio stream')
    if len(video)!=1:
        raise SystemExit('expected one video stream, got %d'%len(video))
    v=video[0]
    if (v.get('width'),v.get('height'))!=tuple(size):
        raise SystemExit('video is %sx%s, expected %dx%d'%(v.get('width'),v.get('height'),*size))
    sec=float(info.get('format',{}).get('duration') or v.get('duration') or 0)
    if not duration[0]<=sec<=duration[1]:
        raise SystemExit('video is %.1f s, expected %g-%g s'%(sec,*duration))
    num,_,den=str(v.get('avg_frame_rate','0/1')).partition('/')
    fps=float(num)/float(den or 1) if float(den or 1) else 0.0
    return {'width':v['width'],'height':v['height'],'seconds':round(sec,2),'fps':round(fps,2),'codec':v.get('codec_name',''),'audio':has_audio}

def sha256(path):
    h=hashlib.sha256()
    with open(path,'rb') as f:
        for b in iter(lambda:f.read(1<<20),b''):
            h.update(b)
    return h.hexdigest()

def main(argv=None):
    ap=argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--out',type=Path,default=DEFAULT_OUT)
    ap.add_argument('--fps',type=int,default=30)
    ap.add_argument('--machine',default=socket.gethostname())
    ap.add_argument('--check',action='store_true',help='preflight only')
    ap.add_argument('--audio',action='store_true',help='keep the game audio (AAC) instead of a silent mp4')
    a=ap.parse_args(argv)
    fps=check_fps(a.fps)
    godot=find_godot()
    missing=preflight(godot=godot)
    if platform.system()!='Linux':
        missing.append('platform: %s; the virtual screen needs Linux with Xvfb'%platform.system())
    if missing or a.check:
        print(json.dumps({'ok':not missing,'missing':missing,'godot':godot},ensure_ascii=False,indent=1))
        return 1 if missing else 0
    version=subprocess.run([godot,'--version'],capture_output=True,text=True).stdout.strip()
    if not version.startswith('4.8.stable'):
        raise SystemExit('Godot %r is not 4.8 stable (GODOT_BIN)'%version)
    commit=commit_label()
    work=Path(tempfile.mkdtemp(prefix='kestrel-tour-'))
    try:
        movie=work/'tour.avi'
        proj=stage_project(work/'game')
        cmd=godot_cmd(godot,movie,fps,commit,a.machine,project=proj,sound=a.audio)
        print('>',' '.join(cmd),flush=True)
        cp=subprocess.run(cmd,cwd=root,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,encoding='utf-8',errors='replace')
        print(cp.stdout)
        if cp.returncode:
            raise SystemExit('Godot exited %d'%cp.returncode)
        tour=parse_log(cp.stdout)
        if not movie.exists():
            raise SystemExit('Movie Maker wrote no %s'%movie)
        raw=[s for s in probe(movie).get('streams',[]) if s.get('codec_type')=='video']
        if not raw or (raw[0].get('width'),raw[0].get('height'))!=SIZE:
            raise SystemExit('Movie Maker recorded %s, expected %dx%d'%(['%sx%s'%(v.get('width'),v.get('height')) for v in raw],*SIZE))
        a.out.parent.mkdir(parents=True,exist_ok=True)
        subprocess.run(encode_cmd(movie,a.out,pick_encoder(),a.audio),check=True)
        facts=check_probe(probe(a.out),audio=a.audio)
    finally:
        shutil.rmtree(work,ignore_errors=True)
    report={'ok':True,'out':str(a.out),'bytes':a.out.stat().st_size,'sha256':sha256(a.out),**facts,'commit':commit,
            'machine':a.machine,'screen':'Xvfb %dx%d'%SIZE,'adapter':tour['adapter'],'godot':version,'runs':tour['runs'],'showcase':tour['showcase']}
    print(json.dumps(report,ensure_ascii=False,indent=1))
    return 0

if __name__=='__main__':
    sys.exit(main())
