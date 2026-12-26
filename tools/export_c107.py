"""KES-C-107: export the dungeon experiment's Android test APK (own package, installs next to the other builds).

    python3 tools/export_c107.py                 # -> build/android/kestrel-c107-dungeon.apk and a JSON report

Same machine needs as tools/export_android.py (Godot 4.8 stable with Android templates, SDK, JDK, debug key
outside the repo). Exports from a scratch copy of game/ in which the main scene is scenes/dungeon.tscn and the
"Android Debug" preset gets PACKAGE, NAME and VERSION below; the repository copy is not changed. Then the usual
checks of export_android.verify_apk / verify_icons against that scratch copy. Never uploads or publishes.
"""
import argparse,json,re,shutil,sys,tempfile
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
import export_android as ea

PACKAGE='dev.kestrel.dungeonlab'
NAME='红隼 地下城实验'
MAIN='res://scenes/dungeon.tscn'
OUT=ea.root/'build'/'android'/'kestrel-c107-dungeon.apk'

def set_key(text,key,value,section=None):
    """Set key=value (quoted) in an ini-like text, inside [section] when given (first match)."""
    line='%s="%s"'%(key,value)
    if section is None:
        new,n=re.subn(r'^%s=.*$'%re.escape(key),line,text,count=1,flags=re.M)
        if not n:
            raise SystemExit('no %s in the file'%key)
        return new
    start=text.index('[%s]'%section)
    end=text.find('\n[',start+1)
    end=len(text) if end<0 else end
    body,n=re.subn(r'^%s=.*$'%re.escape(key),line,text[start:end],count=1,flags=re.M)
    if not n:
        raise SystemExit('no %s in [%s]'%(key,section))
    return text[:start]+body+text[end:]

def stage(dst,suffix='-c107'):
    """Scratch copy of game/ with the dungeon main scene and the experiment's package, name and version."""
    shutil.copytree(ea.game,dst,ignore=shutil.ignore_patterns('.godot'))
    pg=dst/'project.godot'
    t=pg.read_text(encoding='utf-8')
    version=re.search(r'^config/version="(.*)"$',t,re.M).group(1)+suffix
    t=set_key(t,'run/main_scene',MAIN)
    t=set_key(t,'config/name','Kestrel Dungeon Lab')
    t=set_key(t,'config/version',version)
    pg.write_text(t,encoding='utf-8')
    ep=dst/'export_presets.cfg'
    t=ep.read_text(encoding='utf-8')
    sec=next(s for s in re.findall(r'^\[(preset\.\d+)\]$',t,re.M) if re.search(r'^name="%s"$'%re.escape(ea.PRESET),t[t.index('[%s]'%s):].split('\n[')[0],re.M))
    for k,v in (('package/unique_name',PACKAGE),('package/name',NAME),('version/name',version)):
        t=set_key(t,k,v,sec+'.options')
    ep.write_text(t,encoding='utf-8')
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
    with tempfile.TemporaryDirectory(prefix='kestrel-c107-apk-') as w:
        proj=Path(w)/'game'
        version=stage(proj)
        ea.game=proj        # verify_apk / expected_files / icons read the scratch copy's preset and data
        rep,problems=ea.export_apk(st,a.out,proj)
    rep.update(package_wanted=PACKAGE,name=NAME,version_wanted=version,main_scene=MAIN)
    print(json.dumps(rep,ensure_ascii=False,indent=1))
    return 1 if problems else 0

if __name__=='__main__':
    sys.exit(main())
