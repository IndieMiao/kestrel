"""Run from any directory. Exit on failed checks or missing Godot."""
import os,shutil,subprocess,sys,json
from pathlib import Path
root=Path(__file__).resolve().parents[1]
def run(*argv,expected=None):
    print('>',*argv,flush=True)
    cp=subprocess.run(argv,cwd=root,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,encoding='utf-8',errors='replace',timeout=90)
    print(cp.stdout)
    if cp.returncode or 'SCRIPT ERROR:' in cp.stdout or 'ERROR:' in cp.stdout or (expected and expected not in cp.stdout):
        raise SystemExit(cp.returncode or 1)
run(sys.executable,'tools/verify.py')
for route in ('pixel','render'):
    plan=json.loads(subprocess.check_output([sys.executable,'tools/assets.py','generate','--route',route,'--dry-run'],cwd=root))
    assert plan['frames']==272 and len(plan['tasks'])==5 and plan['provider_requests']==0
print('ASSET_PLAN offline preflight OK')
engine=os.getenv('GODOT_BIN') or shutil.which('godot') or shutil.which('godot4')
if not engine:
    sys.exit('Godot missing, set GODOT_BIN to its executable. Engine checks not run.')
run(engine,'--version')
for s,token in [('smoke','SQUAD_LAB'),('input_smoke','INPUT_LAB'),('k02_follow','K02_FOLLOW'),('k02_replay','K02_REPLAY'),('k03_battle','K03_BATTLE'),('k03_runs','K03_RUNS'),('k03b_ui','K03B_UI'),('k03b_autoplay','K03B_AUTOPLAY')]:
    run(engine,'--headless','--path','game','--script','res://tests/'+s+'.gd',expected=token+' failures=0')
run(engine,'--headless','--path','game','--quit-after','4')
print('KESTREL BASELINE PASS')
