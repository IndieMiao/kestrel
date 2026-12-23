"""Offline tests for tools/record_tour.py (KES-C-28): preflight, the Godot and ffmpeg command
lines, the tour log check and the ffprobe check. When ffmpeg is installed, a short synthetic
clip with a sound track goes through the real encode step and must come out silent.
No Godot or Xvfb needed (tools/check.py feeds the real headless tour output to parse_log).

Run: python3 tools/test_record_tour.py
"""
import shutil,subprocess,sys,tempfile,unittest
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
import record_tour as rt

LOG='''TOUR start fps=30 commit=abc machine=ci screen=Xvfb movie=/tmp/t.avi adapter=llvmpipe (LLVM 15.0.7, 256 bits)
TOUR_RUN stage=pine_01 outcome=victory reason=clear time=24.37s hp=260/300 kills=45/45 gold=185 phases=0 death_show=no stick=900 fronts=0 rocks=0 cover_barrages=0 edges=3 basic_phys=250 basic_magic=0 team=bruno,penny,nick
TOUR_RUN stage=pine_02 outcome=victory reason=clear time=34.18s hp=221/300 kills=50/50 gold=195 phases=0 death_show=no stick=1500 fronts=400 rocks=0 cover_barrages=0 edges=0 basic_phys=240 basic_magic=80 team=bruno,astra,nick
TOUR_RUN stage=pine_03 outcome=defeat reason=hp time=13.52s hp=0/300 kills=3/0 gold=16 phases=1 death_show=no boss_moves=0 stick=600 fronts=250 rocks=3 cover_barrages=1 team=bruno,astra,nick
TOUR_RUN stage=pine_03 outcome=victory reason=clear time=47.33s hp=183/300 kills=23/0 gold=156 phases=3 death_show=yes boss_moves=2 stick=2000 fronts=1000 rocks=3 cover_barrages=2 team=bruno,astra,nick
TOUR_SHOWCASE stage=pine_02 seconds=10.0 mobs=18 upgrades=21 fx_max=73
TOUR steps pine_01 victory | next | pause | confirm_quit | quit | team | slot:1 | hero:astra | start | pine_02 victory | next | pine_03 defeat | retry | pine_03 victory | showcase
TOUR_RECORD failures=0
'''

def probe_info(streams,duration='98.6'):
    return {'streams':streams,'format':{'duration':duration}}

VIDEO={'codec_type':'video','codec_name':'h264','width':720,'height':1280,'avg_frame_rate':'30/1'}

class RecordTour(unittest.TestCase):
    def test_preflight(self):
        self.assertEqual(rt.preflight(which=lambda t:'/usr/bin/'+t,godot='godot'),[])
        missing=rt.preflight(which=lambda t:None if t=='xvfb-run' else '/usr/bin/'+t,godot=None)
        self.assertEqual(len(missing),2)
        self.assertTrue(missing[0].startswith('xvfb-run'))
        self.assertIn('GODOT_BIN',missing[1])
        self.assertIn('not found',rt.preflight(which=lambda t:None if t=='/no/godot' else t,godot='/no/godot')[0])

    def test_fps(self):
        for ok in (30,60,20):
            self.assertEqual(rt.check_fps(ok),ok)
        for bad in (0,25,-30):
            with self.assertRaises(SystemExit):
                rt.check_fps(bad)

    def test_godot_cmd(self):
        cmd=rt.godot_cmd('/opt/godot','/tmp/w/tour.avi',30,'abc123','ci')
        self.assertEqual(cmd[:4],['xvfb-run','-a','-s','-screen 0 '+rt.XVFB_SCREEN])
        sw,sh=(int(x) for x in rt.XVFB_SCREEN.split('x')[:2])
        self.assertTrue(sw>=rt.SIZE[0] and sh>=rt.SIZE[1],'virtual screen holds the window')
        self.assertEqual(cmd[4],'/opt/godot')
        self.assertNotIn('--headless',cmd)   # Movie Maker needs a real (virtual) display
        get=lambda flag,c=cmd:c[c.index(flag)+1]
        self.assertEqual(get('--resolution'),'720x1280')
        self.assertEqual(get('--fixed-fps'),'30')
        self.assertEqual(get('--write-movie'),'/tmp/w/tour.avi')
        self.assertEqual(get('--script'),rt.SCRIPT)
        user=cmd[cmd.index('--')+1:]
        self.assertEqual(get('--fps',user),'30')   # the script paces the sim by the same fps
        self.assertEqual(get('--commit',user),'abc123')
        self.assertEqual(get('--machine',user),'ci')
        self.assertIn('Xvfb',get('--screen',user))
        self.assertEqual(get('--version',user),rt.project_version())   # KES-C-40 title card names the release
        self.assertNotIn('--sound',user)
        self.assertEqual(rt.godot_cmd('/opt/godot','/tmp/w/tour.avi',30,'abc123','ci',sound=True)[-1],'--sound')
        self.assertTrue((rt.root/'game'/rt.SCRIPT.removeprefix('res://')).exists())

    def test_project_size(self):
        project=(rt.root/'game'/'project.godot').read_text(encoding='utf-8')
        self.assertIn('window/size/viewport_width=%d'%rt.SIZE[0],project)
        self.assertIn('window/size/viewport_height=%d'%rt.SIZE[1],project)

    def test_movie_settings(self):
        project=(rt.root/'game'/'project.godot').read_text(encoding='utf-8')
        out=rt.movie_settings(project)
        self.assertIn('window/size/window_width_override=720\n',out)
        self.assertIn('window/size/window_height_override=1280\n',out)
        self.assertNotIn('override=405',out)
        self.assertEqual(out.count('window_width_override'),1)
        self.assertEqual(out.replace('override=720','override=405').replace('override=1280','override=720'),project)
        bare=rt.movie_settings('[application]\nx=1\n\n[display]\nwindow/stretch/mode="canvas_items"\n')
        self.assertIn('[display]\nwindow/size/window_height_override=1280\nwindow/size/window_width_override=720\n',bare)
        with self.assertRaises(SystemExit):
            rt.movie_settings('[application]\n')

    def test_stage_project(self):
        before=(rt.root/'game'/'project.godot').read_bytes()
        with tempfile.TemporaryDirectory() as d:
            proj=rt.stage_project(Path(d)/'game')
            self.assertTrue((proj/rt.SCRIPT.removeprefix('res://')).exists())
            self.assertFalse((proj/'.godot').exists())
            self.assertIn('window_width_override=720',(proj/'project.godot').read_text(encoding='utf-8'))
            cmd=rt.godot_cmd('/opt/godot','/tmp/t.avi',30,'abc','ci',project=proj)
            self.assertEqual(cmd[cmd.index('--path')+1],str(proj))
        self.assertEqual((rt.root/'game'/'project.godot').read_bytes(),before)   # repo settings untouched

    def test_parse_log(self):
        r=rt.parse_log(LOG)
        self.assertEqual(len(r['runs']),4)
        self.assertEqual(r['adapter'],'llvmpipe (LLVM 15.0.7, 256 bits)')
        self.assertIn('fx_max=73',r['showcase'])
        # KES-C-40: a wipe-out first 1-3, all three boss phases and the death show in the second, a showcase;
        # KES-C-53: the boss walks at least once in the second.
        for bad in (LOG.replace('failures=0','failures=2'),LOG.replace('TOUR_RECORD failures=0\n',''),
                    LOG.replace('stage=pine_02 outcome=victory','stage=pine_02 outcome=defeat'),
                    LOG.replace('TOUR_RUN stage=pine_03','TOUR_RUN stage=pine_02'),
                    LOG.replace('outcome=defeat reason=hp','outcome=defeat reason=time'),
                    LOG.replace('outcome=defeat','outcome=victory'),
                    LOG.replace('phases=3','phases=2'),LOG.replace('death_show=yes','death_show=no'),
                    LOG.replace('boss_moves=2','boss_moves=0'),LOG.replace(' boss_moves=2',''),
                    # KES-C-87: the stick in every run; the countdown, rocks and a barrage with rocks in the winning 1-3.
                    LOG.replace('stick=900','stick=0'),LOG.replace(' stick=1500',''),
                    LOG.replace('fronts=1000','fronts=0'),LOG.replace('rocks=3 cover_barrages=2','rocks=0 cover_barrages=2'),
                    LOG.replace('cover_barrages=2','cover_barrages=0'),LOG.replace(' cover_barrages=2',''),
                    # KES-C-91: the edges in 1-1, a physical hit in 1-1 and a magic hit in 1-2.
                    LOG.replace('edges=3','edges=2'),LOG.replace(' edges=3',''),LOG.replace('basic_phys=250','basic_phys=0'),
                    LOG.replace(' basic_phys=250',''),LOG.replace('basic_magic=80','basic_magic=0'),LOG.replace(' basic_magic=80',''),
                    LOG.replace(' | retry',''),LOG.replace(' | showcase',''),LOG.replace('fx_max=73','fx_max=4'),
                    '\n'.join(l for l in LOG.splitlines() if not l.startswith('TOUR_SHOWCASE'))+'\n',
                    LOG.replace(' team | ',' | '),LOG+'SCRIPT ERROR: x\n'):
            with self.assertRaises(SystemExit):
                rt.parse_log(bad)

    def test_check_probe(self):
        f=rt.check_probe(probe_info([VIDEO]))
        self.assertEqual((f['width'],f['height'],f['seconds'],f['fps'],f['audio']),(720,1280,98.6,30.0,False))
        bad=[probe_info([VIDEO,{'codec_type':'audio'}]),probe_info([]),probe_info([dict(VIDEO,width=405,height=720)]),
             probe_info([VIDEO],'12.0'),probe_info([VIDEO],'400')]
        for info in bad:
            with self.assertRaises(SystemExit):
                rt.check_probe(info)
        # KES-C-38 --audio: the audio stream is required instead of refused.
        self.assertTrue(rt.check_probe(probe_info([VIDEO,{'codec_type':'audio'}]),audio=True)['audio'])
        with self.assertRaises(SystemExit):
            rt.check_probe(probe_info([VIDEO]),audio=True)

    def test_encode_cmd(self):
        cmd=rt.encode_cmd('in.avi','out.mp4',['-c:v','mpeg4'])
        self.assertIn('-an',cmd)
        self.assertLess(cmd.index('-i'),cmd.index('-an'))
        self.assertEqual(cmd[-1],'out.mp4')
        cmd=rt.encode_cmd('in.avi','out.mp4',['-c:v','mpeg4'],audio=True)
        self.assertNotIn('-an',cmd)
        self.assertEqual(cmd[cmd.index('-c:a')+1],'aac')
        fake=lambda out:(lambda *a,**k:subprocess.CompletedProcess(a,0,stdout=out))
        self.assertIn('libx264',rt.pick_encoder(fake(' V....D libx264              libx264 H.264\n')))
        self.assertIn('mpeg4',rt.pick_encoder(fake(' V.S..D mpeg4                MPEG-4 part 2\n')))

    @unittest.skipUnless(shutil.which('ffmpeg') and shutil.which('ffprobe'),'ffmpeg not installed')
    def test_real_encode_drops_audio(self):
        tmp=Path(tempfile.mkdtemp(prefix='kestrel-tour-test-'))
        try:
            src,out=tmp/'in.avi',tmp/'out.mp4'
            subprocess.run(['ffmpeg','-hide_banner','-loglevel','error','-y','-f','lavfi','-i','testsrc=size=72x128:rate=30:duration=2',
                            '-f','lavfi','-i','sine=frequency=440:duration=2','-c:v','mjpeg','-c:a','pcm_s16le',str(src)],check=True)
            self.assertIn('audio',[s['codec_type'] for s in rt.probe(src)['streams']])
            subprocess.run(rt.encode_cmd(src,out,rt.pick_encoder()),check=True)
            f=rt.check_probe(rt.probe(out),size=(72,128),duration=(1.5,2.5))
            self.assertFalse(f['audio'])
            self.assertEqual(f['fps'],30.0)
            self.assertEqual(len(rt.sha256(out)),64)
            subprocess.run(rt.encode_cmd(src,out,rt.pick_encoder(),audio=True),check=True)
            self.assertTrue(rt.check_probe(rt.probe(out),size=(72,128),duration=(1.5,2.5),audio=True)['audio'])
        finally:
            shutil.rmtree(tmp,ignore_errors=True)

if __name__=='__main__':
    unittest.main()
