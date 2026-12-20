"""Run from any directory. Exit on failed checks or missing Godot."""
import os,shutil,subprocess,sys,json,tempfile
from pathlib import Path
root=Path(__file__).resolve().parents[1]
def run(*argv,expected=None):
    print('>',*argv,flush=True)
    cp=subprocess.run(argv,cwd=root,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,encoding='utf-8',errors='replace',timeout=90)
    print(cp.stdout)
    if cp.returncode or 'SCRIPT ERROR:' in cp.stdout or 'ERROR:' in cp.stdout or (expected and expected not in cp.stdout):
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
    engine=os.getenv('GODOT_BIN') or shutil.which('godot') or shutil.which('godot4')
    if not engine:
        sys.exit('Godot missing, set GODOT_BIN to its executable. Engine checks not run.')
    run(engine,'--version')
    for s,token in [('smoke','SQUAD_LAB'),('input_smoke','INPUT_LAB'),('k02_follow','K02_FOLLOW'),('k02_replay','K02_REPLAY'),('k03_battle','K03_BATTLE'),('k03_runs','K03_RUNS'),('k03b_ui','K03B_UI'),('k03b_autoplay','K03B_AUTOPLAY'),('k05_battle','K05_BATTLE'),('k05_runs','K05_RUNS'),
                     ('k04_default','K04_DEFAULT'),('k04_skills','K04_SKILLS'),('k04_hits','K04_HITS'),('k04_team','K04_TEAM')]:
        run(engine,'--headless','--path','game','--script','res://tests/'+s+'.gd',expected=token+' failures=0')
    for meta in metas:
        run(engine,'--headless','--path','game','--script','res://tests/asset_pack_smoke.gd','--',meta,expected='ASSET_PACK failures=0')
    run(engine,'--headless','--path','game','--quit-after','4')
finally:
    shutil.rmtree(work,ignore_errors=True)
print('KESTREL BASELINE PASS')
