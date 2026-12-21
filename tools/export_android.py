"""K09a: export the Android debug APK (self-install only; no release signing, no store).

    python3 tools/export_android.py            # preflight, export, verify -> build/android/kestrel-debug.apk
    python3 tools/export_android.py --check    # preflight only, list what this machine is missing
    python3 tools/export_android.py --verify <apk>   # verify an existing APK only

Needs on the machine (none of it lives in the repo):
  * Godot 4.8 stable (GODOT_BIN) and its Android export templates android_debug.apk and
    android_release.apk in <Godot data dir>/export_templates/<version>/ (Godot asks for both).
  * Android SDK with platform-tools/adb and build-tools/<n>/apksigner (ANDROID_HOME, --sdk,
    or /opt/android-sdk) and a JDK 17 with keytool (JAVA_HOME or java on PATH).
  * A debug keystore. GODOT_ANDROID_KEYSTORE_DEBUG_PATH/_USER/_PASSWORD are used when set;
    otherwise one is made once with keytool under <XDG data dir>/kestrel/android/ (the usual
    androiddebugkey / android debug values). It is never written inside the repository.

The APK is checked after export: every non-dev game/data/*.json and the bundled font and its
license sit in assets/ byte for byte, the dev tavern and tests are left out, no key or
certificate file is packed, and apksigner accepts the debug signature. Prints one JSON report
with the path, size and SHA-256.
"""
import argparse,hashlib,json,os,platform,shutil,subprocess,sys,tempfile,zipfile
from pathlib import Path

root=Path(__file__).resolve().parents[1]
game=root/'game'
PRESET='Android Debug'
TEMPLATES=('android_debug.apk','android_release.apk')
KEY_EXT=('.keystore','.jks','.p12','.pfx','.pk8','.pem','.key','.x509','.der','.cer','.crt','.mobileprovision')
DEFAULT_SDK=Path('/opt/android-sdk')

def preset_section(text,name=PRESET):
    """Return (header fields, options) of the named preset in export_presets.cfg."""
    sections,cur={},None
    for line in text.splitlines():
        line=line.strip()
        if line.startswith('[') and line.endswith(']'):
            cur=sections.setdefault(line[1:-1],{})
        elif cur is not None and '=' in line:
            k,v=line.split('=',1)
            cur[k]=v[1:-1] if v.startswith('"') and v.endswith('"') else v
    for sec,fields in sections.items():
        if sec.count('.')==1 and fields.get('name')==name:
            return fields,sections.get(sec+'.options',{})
    raise KeyError('preset %r not in export_presets.cfg'%name)

def godot_data_dir():
    s=platform.system()
    if s=='Darwin':
        return Path.home()/'Library'/'Application Support'/'Godot'
    if s=='Windows':
        return Path(os.environ.get('APPDATA',Path.home()))/'Godot'
    return Path(os.environ.get('XDG_DATA_HOME') or Path.home()/'.local'/'share')/'godot'

def template_version(version_line):
    """'4.8.stable.official.6b1d9928d' -> '4.8.stable' (the export_templates folder name)."""
    parts=version_line.strip().split('.')
    for i,p in enumerate(parts):
        if not p.isdigit():
            return '.'.join(parts[:i+1])
    raise ValueError('unexpected Godot version: %r'%version_line)

def find_sdk(arg):
    for c in (arg,os.environ.get('ANDROID_HOME'),os.environ.get('ANDROID_SDK_ROOT'),DEFAULT_SDK):
        if c and Path(c).is_dir():
            return Path(c)
    return None

def find_apksigner(sdk):
    tools=sorted((sdk/'build-tools').glob('*/apksigner'),key=lambda p:[int(x) if x.isdigit() else 0 for x in p.parent.name.split('.')]) if sdk else []
    return tools[-1] if tools else None

def find_java_home():
    jh=os.environ.get('JAVA_HOME')
    if jh and (Path(jh)/'bin'/'keytool').exists():
        return Path(jh)
    java=shutil.which('java')
    if java:
        home=Path(java).resolve().parents[1]
        if (home/'bin'/'keytool').exists():
            return home
    return None

def inside_repo(p):
    try:
        Path(p).resolve().relative_to(root)
        return True
    except ValueError:
        return False

def preflight(args):
    """Collect what the machine has; 'missing' lists what blocks an APK export."""
    st={'missing':[]}
    engine=os.getenv('GODOT_BIN') or shutil.which('godot') or shutil.which('godot4')
    st['godot']=engine
    if not engine:
        st['missing'].append('Godot 4.8 stable：设置 GODOT_BIN')
    else:
        ver=subprocess.run([engine,'--version'],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,encoding='utf-8',errors='replace').stdout.strip().splitlines()[-1]
        st['godot_version']=ver
        tdir=godot_data_dir()/'export_templates'/template_version(ver)
        st['templates']=str(tdir)
        for t in TEMPLATES:
            if not (tdir/t).is_file():
                st['missing'].append('导出模板 %s（来自 Godot_v%s_export_templates.tpz）'%(tdir/t,ver.split('.stable')[0]+'-stable'))
    sdk=find_sdk(args.sdk)
    st['sdk']=str(sdk) if sdk else None
    signer=find_apksigner(sdk)
    st['apksigner']=str(signer) if signer else None
    if not sdk or not (sdk/'platform-tools'/'adb').exists():
        st['missing'].append('Android SDK（platform-tools/adb）：设置 ANDROID_HOME 或 --sdk')
    if not signer:
        st['missing'].append('Android SDK build-tools（apksigner）')
    jh=find_java_home()
    st['java_home']=str(jh) if jh else None
    if not jh:
        st['missing'].append('JDK 17（keytool）：设置 JAVA_HOME')
    ks=os.environ.get('GODOT_ANDROID_KEYSTORE_DEBUG_PATH') or args.keystore
    if not ks:
        base=Path(os.environ.get('XDG_DATA_HOME') or Path.home()/'.local'/'share')
        ks=str(base/'kestrel'/'android'/'debug.keystore')
    st['keystore']=ks
    if inside_repo(ks):
        st['missing'].append('调试密钥库不能放在仓库里：%s'%ks)
    return st

def ensure_keystore(st):
    ks=Path(st['keystore'])
    if os.environ.get('GODOT_ANDROID_KEYSTORE_DEBUG_PATH'):
        if not ks.is_file():
            sys.exit('GODOT_ANDROID_KEYSTORE_DEBUG_PATH points at a missing file: %s'%ks)
        return {k:os.environ.get(k,'') for k in ('GODOT_ANDROID_KEYSTORE_DEBUG_PATH','GODOT_ANDROID_KEYSTORE_DEBUG_USER','GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD')}
    if not ks.is_file():
        ks.parent.mkdir(parents=True,exist_ok=True)
        subprocess.run([str(Path(st['java_home'])/'bin'/'keytool'),'-genkeypair','-v','-keystore',str(ks),'-storepass','android',
                        '-alias','androiddebugkey','-keypass','android','-keyalg','RSA','-keysize','2048','-validity','10000',
                        '-dname','CN=Android Debug,O=Android,C=US','-storetype','pkcs12'],check=True,stdout=subprocess.DEVNULL)
    return {'GODOT_ANDROID_KEYSTORE_DEBUG_PATH':str(ks),'GODOT_ANDROID_KEYSTORE_DEBUG_USER':'androiddebugkey','GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD':'android'}

def expected_files():
    """res-relative path -> sha256 of what the APK must carry from game/."""
    ui=json.loads((game/'data'/'ui.json').read_text(encoding='utf-8'))
    font=ui['font_file'].removeprefix('res://')
    want=[font,font.rsplit('/',1)[0]+'/OFL.txt']
    want+=['data/'+f.name for f in sorted((game/'data').glob('*.json')) if not f.name.startswith('dev_')]
    return {p:hashlib.sha256((game/p).read_bytes()).hexdigest() for p in want}

def verify_apk(apk,apksigner=None,expected=None):
    """Check an exported APK; return (report, problems)."""
    apk=Path(apk)
    data=apk.read_bytes()
    rep={'apk':str(apk),'bytes':len(data),'sha256':hashlib.sha256(data).hexdigest()}
    problems=[]
    expected=expected_files() if expected is None else expected
    with zipfile.ZipFile(apk) as z:
        names=set(z.namelist())
        for p,h in expected.items():
            n='assets/'+p
            if n not in names:
                problems.append('APK 缺 '+n)
            elif hashlib.sha256(z.read(n)).hexdigest()!=h:
                problems.append('APK 里 %s 与仓库不一致'%n)
        packed=sorted(n for n in names if n.startswith('assets/data/') and n.endswith('.json'))
        extra=[n for n in packed if n[len('assets/'):] not in expected]
        if extra:
            problems.append('APK 带了不该有的数据文件：%s'%', '.join(extra))
        for n in sorted(names):
            if n.startswith(('assets/src/dev/','assets/tests/','assets/data/dev_')):
                problems.append('APK 不该带开发文件：'+n)
            if n.lower().endswith(KEY_EXT):
                problems.append('APK 里有密钥或证书文件：'+n)
        rep['data_files']=len(packed)
        rep['entries']=len(names)
        rep['native_libs']=sorted({n.split('/')[1] for n in names if n.startswith('lib/') and n.count('/')>=2})
    if apksigner:
        cp=subprocess.run([str(apksigner),'verify','--print-certs',str(apk)],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,encoding='utf-8',errors='replace')
        rep['apksigner']='ok' if cp.returncode==0 else 'failed'
        cert=[l.split('certificate DN:',1)[1].strip() for l in cp.stdout.splitlines() if 'certificate DN:' in l]
        rep['signer']=cert[0] if cert else None
        if cp.returncode:
            problems.append('apksigner verify 失败：'+cp.stdout.strip()[-400:])
        # C-27: the manifest's versionName must be the preset's (0.2.0 since KES-C-40); aapt2 sits next to apksigner.
        aapt2=Path(apksigner).parent/'aapt2'
        if aapt2.exists():
            badge=subprocess.run([str(aapt2),'dump','badging',str(apk)],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,encoding='utf-8',errors='replace').stdout
            rep['package']=badging_field(badge,'name')
            rep['version_name']=badging_field(badge,'versionName')
            want=preset_section((game/'export_presets.cfg').read_text(encoding='utf-8'))[1]
            if rep['version_name']!=want['version/name'] or rep['package']!=want['package/unique_name']:
                problems.append('APK 包名或版本 %s %s 与预设 %s %s 不符'%(rep['package'],rep['version_name'],want['package/unique_name'],want['version/name']))
    else:
        rep['apksigner']='not run'
    return rep,problems

def badging_field(text,key):
    """package: name='dev.kestrel.debug' versionCode='1' versionName='0.1.0' ... -> the value of key."""
    for line in text.splitlines():
        if line.startswith('package:'):
            for part in line.split()[1:]:
                k,_,v=part.partition('=')
                if k==key:
                    return v.strip("'")
    return None

def export_apk(st,out,proj=None):
    """Export the APK to out from proj (default: a scratch copy of game/), then verify it.
    Returns (report, problems); exits when Godot fails. tools/export_release.py reuses this."""
    out=Path(out)
    if out.exists():
        out.unlink()
    out.parent.mkdir(parents=True,exist_ok=True)
    env=dict(os.environ,ANDROID_HOME=st['sdk'],JAVA_HOME=st['java_home'],**ensure_keystore(st))
    # Export from a scratch copy of game/ so the editor's first scan (.godot/, *.uid) stays out of the repo.
    with tempfile.TemporaryDirectory(prefix='kestrel-apk-') as work:
        if proj is None:
            proj=Path(work)/'game'
            shutil.copytree(game,proj,ignore=shutil.ignore_patterns('.godot'))
        cmd=[st['godot'],'--headless','--path',str(proj),'--export-debug',PRESET,str(out.resolve())]
        print('>',*cmd,file=sys.stderr,flush=True)
        cp=subprocess.run(cmd,env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,encoding='utf-8',errors='replace',timeout=600)
    errors=[l for l in cp.stdout.splitlines() if 'ERROR:' in l]
    if cp.returncode or errors or not out.is_file():
        sys.stderr.write('\n'.join(errors)+'\n'+cp.stdout[-2000:])
        sys.exit('Godot export failed (exit %d)'%cp.returncode)
    rep,problems=verify_apk(out,st['apksigner'])
    rep.update(godot=st['godot_version'],preset=PRESET,keystore=env['GODOT_ANDROID_KEYSTORE_DEBUG_PATH'],problems=problems)
    return rep,problems

def main(argv=None):
    ap=argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--check',action='store_true',help='preflight only')
    ap.add_argument('--verify',metavar='APK',help='verify an existing APK only')
    ap.add_argument('--sdk',help='Android SDK root (default ANDROID_HOME, ANDROID_SDK_ROOT, /opt/android-sdk)')
    ap.add_argument('--keystore',help='debug keystore path outside the repo (made with keytool if missing)')
    ap.add_argument('--out',help='APK path (default: the preset export_path, build/android/kestrel-debug.apk)')
    args=ap.parse_args(argv)
    st=preflight(args)
    if args.verify:
        rep,problems=verify_apk(args.verify,st['apksigner'])
        rep['problems']=problems
        print(json.dumps(rep,ensure_ascii=False,indent=1))
        return 1 if problems else 0
    if args.check or st['missing']:
        st['ok']=not st['missing']
        print(json.dumps(st,ensure_ascii=False,indent=1))
        return 0 if st['ok'] else 2
    fields,_=preset_section((game/'export_presets.cfg').read_text(encoding='utf-8'))
    out=Path(args.out) if args.out else (game/fields['export_path']).resolve()
    rep,problems=export_apk(st,out)
    print(json.dumps(rep,ensure_ascii=False,indent=1))
    return 1 if problems else 0

if __name__=='__main__':
    sys.exit(main())
