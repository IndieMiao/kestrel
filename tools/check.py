"""Run from any directory. Exit on failed checks or missing Godot."""
import os,shutil,subprocess,sys,json,tempfile,hashlib
from pathlib import Path
root=Path(__file__).resolve().parents[1]
def run(*argv,expected=None,forbid=None):
    print('>',*argv,flush=True)
    cp=subprocess.run(argv,cwd=root,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,encoding='utf-8',errors='replace',timeout=90)
    print(cp.stdout)
    if cp.returncode or 'SCRIPT ERROR:' in cp.stdout or 'ERROR:' in cp.stdout or (expected and expected not in cp.stdout) or (forbid and forbid in cp.stdout):
        raise SystemExit(cp.returncode or 1)
    return cp.stdout
run(sys.executable,'tools/verify.py')
for route in ('pixel','render'):
    plan=json.loads(subprocess.check_output([sys.executable,'tools/assets.py','generate','--route',route,'--dry-run'],cwd=root))
    assert plan['frames']==272 and len(plan['tasks'])==5 and plan['provider_requests']==0
print('ASSET_PLAN offline preflight OK')
# K01 offline pipeline: unit tests, then procedural test atlas -> validate -> pack for both routes.
run(sys.executable,'tools/test_assets.py')
run(sys.executable,'tools/test_pixellab.py')  # PixelLab generator (fake transport) + committed art/source/pixellab cache
run(sys.executable,'tools/test_pixelart.py')  # KES-C-36 old-school pixel art sample (fake transport) + committed art/source/pixelart
run(sys.executable,'tools/test_export_android.py')  # K09a Android preset and APK check (no templates needed)
run(sys.executable,'tools/test_export_release.py')  # C-27 three-platform release presets and package checks (no templates needed)
run(sys.executable,'tools/test_record_tour.py')  # KES-C-28 tour recorder (no Godot or Xvfb needed)
run(sys.executable,'tools/test_elevenlabs.py')  # KES-C-38 ElevenLabs generator (fake transport) + committed audio cache
run(sys.executable,'tools/test_sfx_mix.py')  # KES-C-69 layered sound effects, loudness and install hand-off + committed WAVs
run(sys.executable,'tools/test_status_union.py')  # KES-C-56 STATUS.md union merge (.gitattributes), git merge and merge-tree
run(sys.executable,'tools/test_ui_icons.py')  # KES-C-79 procedural UI icons (tools/ui_icons.py)
report=json.loads(run(sys.executable,'tools/ui_icons.py','check'))
assert report['ok'] and report['provider_requests']==0 and report['icons']==20,report
print('UI_ICONS game/assets/pixel/icons matches tools/ui_icons.py OK')
run(sys.executable,'tools/test_engine_tests.py')  # KES-C-81 engine tests found in game/tests: rules, old list kept, parallel merge
report=json.loads(run(sys.executable,'tools/elevenlabs.py','install','--check'))
assert report['ok'] and report['provider_requests']==0,report
print('AUDIO_INSTALL game/assets/audio matches art/source/elevenlabs OK')
# KES-C-55: game/icon.png and the Android icon layers are the picked candidate enlarged by nearest neighbour.
report=json.loads(run(sys.executable,'tools/pixelart.py','icon-install','--check'))
assert report['ok'] and report['provider_requests']==0 and len(report['files'])==5,report
print('ICON_INSTALL game icons match art/source/pixelart/icon OK')
work=Path(tempfile.mkdtemp(prefix='kestrel-check-'))
try:
    metas=[]
    for route in ('pixel','render'):
        src,out=work/('synth-'+route),work/('pack-'+route)
        for argv in (['synth','--route',route,'--out',str(src)],['validate','--manifest',str(src/'manifest.json')],
                     ['pack','--manifest',str(src/'manifest.json'),'--out',str(out)]):
            report=json.loads(run(sys.executable,'tools/assets.py',*argv))
            assert report['provider_requests']==0 and report.get('ok',True),argv
        assert report['frames_checked']==272 and len(report['outputs'])==6
        metas.append(report['metadata'])
    print('ASSET_PIPELINE offline validate+pack OK')
    # K08a: game/assets/sprites must equal a fresh pack of the reviewed art/source sets (art/install.json).
    report=json.loads(run(sys.executable,'tools/assets.py','install','--check'))
    # KES-C-37: the old-school 32 px heroes, the six mobs and the boss, four prop groups and the pixel font.
    assert report['ok'] and report['provider_requests']==0 and len(report['heroes'])==4 and len(report['mobs'])==7,report
    assert set(report['props'])=={'bg','ui','proj','fx'} and report['font']['ok'],report
    installed=['res://assets/sprites/%s/%s.pixel32.anim.json'%(h,h) for h in report['heroes']]
    print('ASSET_INSTALL game/assets/sprites matches art/source OK')
    engine=os.getenv('GODOT_BIN') or shutil.which('godot') or shutil.which('godot4')
    if not engine:
        sys.exit('Godot missing, set GODOT_BIN to its executable. Engine checks not run.')
    run(engine,'--version')
    # KES-C-81: the engine tests are found in game/tests (tools/engine_tests.py); the remote test step runs the same list.
    sys.path.insert(0,str(root/'tools'))
    import engine_tests
    engine_tests.run_all(engine,run)
    for meta in metas+installed:
        run(engine,'--headless','--path','game','--script','res://tests/asset_pack_smoke.gd','--',meta,expected='ASSET_PACK failures=0')
    fallback='falls back to the placeholder'   # K08a / KES-C-37 sprite and pixel art warnings: the shipped game must load every piece
    run(engine,'--headless','--path','game','--quit-after','4',forbid=fallback)
    # K03d export: pack a scratch copy with the Linux preset, read the font and its license back
    # out of the pack from an empty project, then boot the packed game.
    # K09a: the "Android Debug" preset's pack goes through the same probe plus every shipped
    # game/data/*.json byte for byte (the APK itself needs export templates: tools/export_android.py).
    proj,probe=work/'proj',work/'probe'
    shutil.copytree(root/'game',proj,ignore=shutil.ignore_patterns('.godot'))
    probe.mkdir()
    (probe/'project.godot').write_text('config_version=5\n',encoding='utf-8')
    shutil.copy(root/'game'/'tests'/'export_pack_probe.gd',probe)
    ui=json.loads((root/'game'/'data'/'ui.json').read_text(encoding='utf-8'))
    fonts=[ui['font_file'],ui['font_fallback_file']]   # KES-C-37: the pixel font and its Noto fallback
    sha=lambda r:hashlib.sha256((root/'game'/r.removeprefix('res://')).read_bytes()).hexdigest()
    data={'res://data/'+f.name:sha('res://data/'+f.name) for f in sorted((root/'game'/'data').glob('*.json')) if not f.name.startswith('dev_')}
    (work/'data.json').write_text(json.dumps(data),encoding='utf-8')
    # C-27: the macOS preset too, and each pack must carry the release version (project.godot).
    version=next(l.split('=',1)[1].strip('"') for l in (root/'game'/'project.godot').read_text(encoding='utf-8').splitlines() if l.startswith('config/version='))
    for preset,name in (('Linux','kestrel.pck'),('Android Debug','kestrel-android.pck'),('macOS','kestrel-macos.pck')):
        pck=work/name
        run(engine,'--headless','--path',str(proj),'--export-pack',preset,str(pck))
        for font in fonts:
            lic=font.rsplit('/',1)[0]+'/OFL.txt'
            run(engine,'--headless','--path',str(probe),'--script','res://export_pack_probe.gd','--',str(pck),font,sha(font),lic,sha(lic),str(work/'data.json'),version,expected='EXPORT_PACK failures=0')
        run(engine,'--headless','--main-pack',str(pck),'--quit-after','4',forbid=fallback)
    # KES-C-55: where the Android templates and SDK are installed, export the APK itself and check that every
    # launcher icon density is the nearest-neighbour render (tools/export_android.py replaces Godot's Lanczos ones).
    import argparse,export_android
    st=export_android.preflight(argparse.Namespace(sdk=None,keystore=None))
    if st['missing']:
        print('ANDROID_APK icon check skipped, this machine lacks: '+'; '.join(st['missing']))
    else:
        rep,problems=export_android.export_apk(st,work/'kestrel-debug.apk')
        assert not problems and len(rep['icons'])==25,problems
        print('ANDROID_APK launcher icons nearest OK (%d files)'%len(rep['icons']))
finally:
    shutil.rmtree(work,ignore_errors=True)
print('KESTREL BASELINE PASS')
