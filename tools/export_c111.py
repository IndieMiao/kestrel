"""KES-C-111: export the second dungeon experiment's Android test APK over the first one (same package).

    python3 tools/export_c111.py                 # -> build/android/kestrel-c111-dungeon.apk and a JSON report

Same as tools/export_c107.py (scratch copy of game/ with scenes/dungeon.tscn as the main scene, package
dev.kestrel.dungeonlab, debug key outside the repo, export_android checks) with version name <config/version>-c111
(0.5.0-c111) and the preset's version code (8 > C-107's 7), so it installs over the C-107 experiment build and
leaves the release and dev builds alone. Never uploads or publishes.
"""
import argparse,json,sys,tempfile
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
import export_android as ea
import export_c107 as e7

OUT=ea.root/'build'/'android'/'kestrel-c111-dungeon.apk'
SUFFIX='-c111'

def main(argv=None):
    ap=argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--out',type=Path,default=OUT)
    ap.add_argument('--sdk')
    ap.add_argument('--keystore')
    a=ap.parse_args(argv)
    st=ea.preflight(a)
    if st['missing']:
        print(json.dumps({'ok':False,'missing':st['missing']},ensure_ascii=False,indent=1))
        return 2
    with tempfile.TemporaryDirectory(prefix='kestrel-c111-apk-') as w:
        proj=Path(w)/'game'
        version=e7.stage(proj,SUFFIX)
        ea.game=proj
        rep,problems=ea.export_apk(st,a.out,proj)
    rep.update(package_wanted=e7.PACKAGE,name=e7.NAME,version_wanted=version,main_scene=e7.MAIN)
    print(json.dumps(rep,ensure_ascii=False,indent=1))
    return 1 if problems else 0

if __name__=='__main__':
    sys.exit(main())
