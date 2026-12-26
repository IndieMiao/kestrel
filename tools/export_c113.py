"""KES-C-113: export the fourth dungeon experiment's Android test APK over the third one (same package).

    python3 tools/export_c113.py                 # -> build/android/kestrel-c113-dungeon.apk and a JSON report

Same as tools/export_c111.py (scratch copy of game/ with scenes/dungeon.tscn as the main scene, package
dev.kestrel.dungeonlab, debug key outside the repo, export_android checks) with version name <config/version>-c113
(0.5.0-c113) and version code CODE (10 > C-112's 9) in the scratch copy's preset only, so it installs over the
C-112 experiment build and leaves the release and dev builds (and the repository's preset) alone. Never uploads
or publishes.
"""
import argparse,json,re,subprocess,sys,tempfile
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
import export_android as ea
import export_c107 as e7

OUT=ea.root/'build'/'android'/'kestrel-c113-dungeon.apk'
SUFFIX='-c113'
CODE=10

def stage(proj):
    version=e7.stage(proj,SUFFIX)
    ep=proj/'export_presets.cfg'
    t=ep.read_text(encoding='utf-8')
    sec=next(s for s in re.findall(r'^\[(preset\.\d+)\]$',t,re.M) if re.search(r'^name="%s"$'%re.escape(ea.PRESET),t[t.index('[%s]'%s):].split('\n[')[0],re.M))
    start=t.index('[%s.options]'%sec)
    end=t.find('\n[',start+1)
    end=len(t) if end<0 else end
    body,n=re.subn(r'^version/code=.*$','version/code=%d'%CODE,t[start:end],count=1,flags=re.M)
    if not n:
        raise SystemExit('no version/code in [%s.options]'%sec)
    ep.write_text(t[:start]+body+t[end:],encoding='utf-8')
    return version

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
    with tempfile.TemporaryDirectory(prefix='kestrel-c113-apk-') as w:
        proj=Path(w)/'game'
        version=stage(proj)
        ea.game=proj
        rep,problems=ea.export_apk(st,a.out,proj)
    rep.update(package_wanted=e7.PACKAGE,name=e7.NAME,version_wanted=version,version_code_wanted=CODE,main_scene=e7.MAIN)
    aapt2=Path(st['apksigner']).parent/'aapt2' if st.get('apksigner') else None
    if aapt2 and aapt2.exists() and a.out.exists():
        badge=subprocess.run([str(aapt2),'dump','badging',str(a.out)],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,encoding='utf-8',errors='replace').stdout
        rep['version_code']=ea.badging_field(badge,'versionCode')
        if rep['version_code']!=str(CODE):
            problems.append('versionCode %s, want %d'%(rep['version_code'],CODE))
    print(json.dumps(rep,ensure_ascii=False,indent=1))
    return 1 if problems else 0

if __name__=='__main__':
    sys.exit(main())
