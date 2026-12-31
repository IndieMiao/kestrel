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

KES-C-55: Godot scales the launcher icons to each screen density with Lanczos, which blurs the
pixel art. After the export every launcher icon in the APK is replaced by a nearest-neighbour
render of the preset's PNG at that density (lossless WebP via tools/icon_webp.gd), then the APK
is zipaligned and signed again with the same debug key.

The APK is checked after export: every non-dev game/data/*.json and the bundled font and its
license sit in assets/ byte for byte, the dev tavern and tests are left out, no key or
certificate file is packed, apksigner accepts the debug signature, and every launcher icon is
the nearest-neighbour render pixel for pixel. Prints one JSON report with the path, size and SHA-256.
"""
import argparse,hashlib,json,os,platform,shutil,subprocess,sys,tempfile,zipfile
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
import pngio

root=Path(__file__).resolve().parents[1]
game=root/'game'
PRESET='Android Debug'
TEMPLATES=('android_debug.apk','android_release.apk')
KEY_EXT=('.keystore','.jks','.p12','.pfx','.pk8','.pem','.key','.x509','.der','.cer','.crt','.mobileprovision')
DEFAULT_SDK=Path('/opt/android-sdk')
# KES-C-55: launcher icon files Godot 4.8 writes into a non-Gradle APK (platform/android/export/export_plugin.cpp):
# layer -> (preset option, size in px at mdpi); densities x1 .. x4, res/mipmap/ gets the x4 size.
ICON_LAYERS={'icon':('launcher_icons/main_192x192',48),'icon_foreground':('launcher_icons/adaptive_foreground_432x432',108),
             'icon_background':('launcher_icons/adaptive_background_432x432',108),
             'icon_monochrome':('launcher_icons/adaptive_monochrome_432x432',108)}
ICON_DENSITIES=(('mdpi',2),('hdpi',3),('xhdpi',4),('xxhdpi',6),('xxxhdpi',8))   # scale in half steps
SPLASH_ICON='res/drawable/splash_icon.webp'   # Android 12+ splash: the adaptive foreground as is
V1_SIGNATURE=('META-INF/MANIFEST.MF','.SF','.RSA','.DSA','.EC')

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
    # macOS: /usr/bin/java and /usr/bin/keytool are launcher stubs; JAVA_HOME=/usr makes Godot's keytool call
    # run the stub, which follows JAVA_HOME back to itself and never returns. Ask for the real JDK instead.
    if platform.system()=='Darwin' and Path('/usr/libexec/java_home').exists():
        cp=subprocess.run(['/usr/libexec/java_home'],stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,encoding='utf-8')
        if cp.returncode==0 and (Path(cp.stdout.strip())/'bin'/'keytool').exists():
            return Path(cp.stdout.strip())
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
        # C-27: the manifest's versionName must be the preset's (0.2.0 since KES-C-40, 0.3.0 since KES-C-53, 0.3.1 since KES-C-58, 0.3.2 since KES-C-87, 0.3.3 since KES-C-91, 0.4.0 since KES-C-104, 0.5.0 since KES-C-105, 0.6.0 since KES-C-115, 0.7.0 since KES-C-144); aapt2 sits next to apksigner.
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

def icon_entries():
    """APK entry -> (preset option, size px) for every launcher icon file and the splash icon."""
    out={}
    for layer,(opt,px) in ICON_LAYERS.items():
        for dens,half in ICON_DENSITIES:
            out['res/mipmap-%s-v4/%s.webp'%(dens,layer)]=(opt,px*half//2)
        out['res/mipmap/%s.webp'%layer]=(opt,px*4)
    out[SPLASH_ICON]=(ICON_LAYERS['icon_foreground'][0],432)
    return out

def nearest(frame,n):
    """Nearest-neighbour resize to n x n: each output pixel takes the source pixel under its centre, so the
    8 px cells of a 432 px layer become 6, 4, 3 and 2 px cells and no colour is mixed."""
    w,h,px=frame
    xs=[min(w-1,(2*i+1)*w//(2*n)) for i in range(n)]
    ys=[min(h-1,(2*i+1)*h//(2*n)) for i in range(n)]
    out=bytearray(n*n*4)
    for y in range(n):
        row=px[ys[y]*w*4:(ys[y]+1)*w*4]
        out[y*n*4:(y+1)*n*4]=b''.join(bytes(row[x*4:x*4+4]) for x in xs)
    return n,n,out

def icon_renders(names,proj=None):
    """{entry: (w, h, rgba)} nearest-neighbour renders of the Android preset's icon PNGs for these entries."""
    proj=Path(proj or game)
    _,opts=preset_section((proj/'export_presets.cfg').read_text(encoding='utf-8'))
    src,out={},{}
    for n in names:
        opt,size=icon_entries()[n]
        path=opts.get(opt,'')
        if not path.startswith('res://'):
            raise KeyError('Android 预设没有设置 %s'%opt)
        if path not in src:
            src[path]=pngio.decode_any((proj/path[len('res://'):]).read_bytes())
        out[n]=nearest(src[path],size)
    return out

def icon_webp(engine,mode,pairs):
    """Run tools/icon_webp.gd (encode | compare) on [(a, b), ...]; returns the failure lines."""
    with tempfile.TemporaryDirectory(prefix='kestrel-webp-') as w:
        (Path(w)/'project.godot').write_text('config_version=5\n',encoding='utf-8')
        shutil.copy(root/'tools'/'icon_webp.gd',w)
        cmd=[engine,'--headless','--path',w,'--script','res://icon_webp.gd','--',mode]+[str(x) for p in pairs for x in p]
        cp=subprocess.run(cmd,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,encoding='utf-8',errors='replace',timeout=300)
    bad=[l for l in cp.stdout.splitlines() if l.startswith('ICON_WEBP ') and 'failures=' not in l]
    if 'ICON_WEBP failures=0' not in cp.stdout or cp.returncode:
        bad=bad or ['icon_webp.gd 失败（exit %d）：%s'%(cp.returncode,cp.stdout.strip()[-400:])]
    return bad

def crisp_icons(apk,st,env,proj=None,min_sdk=None):
    """Replace every launcher icon in the exported APK with its nearest-neighbour render, drop the old v1
    signature files, zipalign (.so on 16 KB pages, as Godot does) and sign again with the debug key in env.
    Returns {entry: size}."""
    apk=Path(apk)
    with zipfile.ZipFile(apk) as z:
        names=[n for n in z.namelist() if n in icon_entries()]
    renders=icon_renders(names,proj)
    tools=Path(st['apksigner']).parent
    with tempfile.TemporaryDirectory(prefix='kestrel-icons-') as w:
        w=Path(w)
        pairs=[]
        for i,n in enumerate(names):
            pngio.write_rgba(w/('%02d.png'%i),*renders[n])
            pairs.append((w/('%02d.png'%i),w/('%02d.webp'%i)))
        bad=icon_webp(st['godot'],'encode',pairs)
        if bad:
            sys.exit('launcher icon WebP encode failed: '+'; '.join(bad))
        new={n:pairs[i][1].read_bytes() for i,n in enumerate(names)}
        unaligned=w/'unaligned.apk'
        with zipfile.ZipFile(apk) as src,zipfile.ZipFile(unaligned,'w') as dst:
            for info in src.infolist():
                if info.filename.startswith('META-INF/') and info.filename.upper().endswith(V1_SIGNATURE):
                    continue
                zi=zipfile.ZipInfo(info.filename,date_time=info.date_time)
                zi.compress_type,zi.external_attr=info.compress_type,info.external_attr
                dst.writestr(zi,new.get(info.filename) or src.read(info))
        page=['-P','16'] if '-P' in subprocess.run([str(tools/'zipalign')],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,encoding='utf-8',errors='replace').stdout else ['-p']
        subprocess.run([str(tools/'zipalign'),'-f',*page,'4',str(unaligned),str(apk)],check=True,stdout=subprocess.DEVNULL)
    sign=[str(st['apksigner']),'sign','--ks',env['GODOT_ANDROID_KEYSTORE_DEBUG_PATH'],'--ks-key-alias',env['GODOT_ANDROID_KEYSTORE_DEBUG_USER'],
          '--ks-pass','env:GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD']+(['--min-sdk-version',str(min_sdk)] if min_sdk else [])+[str(apk)]
    cp=subprocess.run(sign,env=dict(os.environ,**env),stdout=subprocess.PIPE,stderr=subprocess.STDOUT,encoding='utf-8',errors='replace')
    if cp.returncode:
        sys.exit('apksigner sign failed after replacing the icons: '+cp.stdout.strip()[-400:])
    apk.with_name(apk.name+'.idsig').unlink(missing_ok=True)   # v4 sidecar, not needed to install
    return {n:renders[n][0] for n in names}

def verify_icons(apk,engine,proj=None):
    """Every launcher icon and the splash icon in the APK equals the nearest-neighbour render of the preset PNG
    pixel for pixel (decoded by Godot). Returns (report, problems)."""
    with zipfile.ZipFile(apk) as z:
        have=set(z.namelist())
        names=[n for n in icon_entries() if n in have]
        problems=['APK 缺启动图标 '+n for n in icon_entries() if n not in have]
        renders=icon_renders(names,proj)
        with tempfile.TemporaryDirectory(prefix='kestrel-icons-') as w:
            w=Path(w)
            pairs=[]
            for i,n in enumerate(names):
                (w/('%02d.webp'%i)).write_bytes(z.read(n))
                pngio.write_rgba(w/('%02d.png'%i),*renders[n])
                pairs.append((w/('%02d.webp'%i),w/('%02d.png'%i)))
            bad=icon_webp(engine,'compare',pairs)
    for line in bad:
        for i,n in enumerate(names):
            line=line.replace(str(pairs[i][0]),n).replace(str(pairs[i][1]),'最近邻渲染')
        problems.append('启动图标不是最近邻放大的像素图：'+line)
    return {n:renders[n][0] for n in names},problems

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
        crisp_icons(out,st,env,proj)
        rep,problems=verify_apk(out,st['apksigner'])
        rep['icons'],bad=verify_icons(out,st['godot'],proj)
    rep.update(godot=st['godot_version'],preset=PRESET,keystore=env['GODOT_ANDROID_KEYSTORE_DEBUG_PATH'],problems=problems+bad)
    return rep,problems+bad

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
        if st['godot']:
            rep['icons'],bad=verify_icons(args.verify,st['godot'])
            problems+=bad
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
