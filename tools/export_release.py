"""C-27: export one release (0.1.0, codename finger) for Linux x86_64, macOS (Apple silicon) and
Android debug, all from the same commit (KES-C-40: 0.2.0, KES-C-53: 0.3.0, KES-C-58: 0.3.1, KES-C-87: 0.3.2, KES-C-91: 0.3.3, KES-C-104: 0.4.0, KES-C-105: 0.5.0, KES-C-115: 0.6.0, KES-C-144: 0.7.0, Android only, `--only android`). For the owner's own machines only: nothing is uploaded,
desktop builds carry no certificate signature and are not notarized (macOS gets Godot's built-in
ad-hoc signature, without which Apple silicon refuses to start an arm64 app), the APK has only the
debug signature of tools/export_android.py.

    python3 tools/export_release.py               # preflight, export, verify -> build/release/<version>/
    python3 tools/export_release.py --check       # preflight only, list what this machine is missing
    python3 tools/export_release.py --verify build/release/0.7.0   # re-check packages built earlier
    python3 tools/export_release.py --only linux,macos             # a subset (manifest says which)

The game is taken from `git archive <ref>` (default HEAD), not from the working tree, so every
package is built from exactly one commit; the manifest records it. Needs everything
tools/export_android.py needs plus linux_debug.x86_64, linux_release.x86_64 and macos.zip in the
same Godot export_templates/<version>/ folder.

Writes into build/release/<version>/: kestrel-<v>-linux-x86_64.tar.gz, kestrel-<v>-macos-arm64.zip,
kestrel-<v>-android-debug.apk, manifest.json (commit, Godot, size and SHA-256 of each package) and
SHA256SUMS. Each package is checked: the project's version in it, no tests/, src/dev/ or data/dev_* inside,
the packed data and font byte for byte (game/tests/export_pack_probe.gd on the desktop .pck files),
and the Linux binary boots headless for a few frames.
"""
import argparse,datetime,hashlib,io,json,os,plistlib,re,shutil,struct,subprocess,sys,tarfile,tempfile,zipfile
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
import export_android as ea

root=ea.root
game=ea.game
PLATFORMS=('linux','macos','android')
PRESETS={'linux':'Linux','macos':'macOS','android':ea.PRESET}
TEMPLATES={'linux':('linux_debug.x86_64','linux_release.x86_64'),'macos':('macos.zip',),'android':ea.TEMPLATES}
LINUX_EXE='Kestrel.x86_64'
FALLBACK='falls back to the placeholder'   # K08a sprite warning, see tools/check.py
RELEASE_DIR=root/'docs'/'release'

def release_notes(version,folder=None):
    """KES-C-40: the notes of a version are docs/release/<version>.md or <version>-<codename>.md (exactly one);
    returns (path, codename or ''), path None when there is none or more than one."""
    folder=Path(folder or RELEASE_DIR)
    found=sorted(p for p in folder.glob(version+'*.md') if p.stem==version or p.stem.startswith(version+'-'))
    if len(found)!=1:
        return None,''
    return found[0],found[0].stem[len(version)+1:]

def project_version(text=None):
    text=text if text is not None else (game/'project.godot').read_text(encoding='utf-8')
    for line in text.splitlines():
        if line.startswith('config/version='):
            return line.split('=',1)[1].strip().strip('"')
    raise KeyError('project.godot has no application/config/version')

def package_names(version):
    return {'linux':'kestrel-%s-linux-x86_64.tar.gz'%version,'macos':'kestrel-%s-macos-arm64.zip'%version,
            'android':'kestrel-%s-android-debug.apk'%version}

def version_problems(presets_text,version):
    """Every preset that names a version must name the project's."""
    problems=[]
    _,mac=ea.preset_section(presets_text,PRESETS['macos'])
    for k in ('application/short_version','application/version'):
        if mac.get(k)!=version:
            problems.append('macOS 预设 %s=%r，应为 %s'%(k,mac.get(k),version))
    _,apk=ea.preset_section(presets_text,PRESETS['android'])
    if apk.get('version/name')!=version:
        problems.append('Android 预设 version/name=%r，应为 %s'%(apk.get('version/name'),version))
    return problems

def dev_entries(names):
    """Archive entries that are development-only: tests, the dev tavern code, dev_ data."""
    pat=re.compile(r'(^|/)(tests/|src/dev/|data/dev_)')
    return sorted(n for n in names if pat.search(n))

def sha256(path):
    h=hashlib.sha256()
    with open(path,'rb') as f:
        for b in iter(lambda:f.read(1<<20),b''):
            h.update(b)
    return h.hexdigest()

def file_rep(path):
    return {'file':Path(path).name,'bytes':Path(path).stat().st_size,'sha256':sha256(path)}

def elf_x86_64(head):
    return head[:4]==b'\x7fELF' and head[4]==2 and struct.unpack('<H',head[18:20])[0]==0x3E

ARM64=0x0100000C
def macho_arches(head):
    """CPU types in a Mach-O (thin 64-bit little endian or fat) header; [] if not Mach-O."""
    if head[:4]==b'\xcf\xfa\xed\xfe':
        return [struct.unpack('<I',head[4:8])[0]]
    if head[:4]==b'\xca\xfe\xba\xbe':
        n=struct.unpack('>I',head[4:8])[0]
        return [struct.unpack('>I',head[8+20*i:12+20*i])[0] for i in range(min(n,8))]
    return []

def verify_linux(tgz,version):
    """Check the Linux tarball; return (report, problems, {member: bytes} of the .pck)."""
    rep,problems,pck=file_rep(tgz),[],None
    with tarfile.open(tgz,'r:gz') as t:
        members={m.name:m for m in t.getmembers()}
        tops={n.split('/',1)[0] for n in members}
        want_top='kestrel-%s-linux-x86_64'%version
        if tops!={want_top}:
            problems.append('Linux 包顶层目录应只有 %s，实际 %s'%(want_top,sorted(tops)))
        exe=members.get(want_top+'/'+LINUX_EXE)
        if exe is None or not exe.isfile():
            problems.append('Linux 包缺可执行文件 '+LINUX_EXE)
        else:
            if not exe.mode&0o111:
                problems.append('Linux 可执行文件没有执行权限')
            if not elf_x86_64(t.extractfile(exe).read(64)):
                problems.append('Linux 可执行文件不是 x86_64 ELF')
        p=members.get(want_top+'/'+LINUX_EXE.rsplit('.',1)[0]+'.pck')
        if p is None or not p.isfile():
            problems.append('Linux 包缺 Kestrel.pck')
        else:
            pck=t.extractfile(p).read()
            if pck[:4]!=b'GDPC':
                problems.append('Kestrel.pck 不是 Godot 资源包')
        dev=dev_entries(members)
        if dev:
            problems.append('Linux 包带了开发文件：'+', '.join(dev))
        rep['entries']=sorted(members)
    return rep,problems,pck

def verify_macos(zpath,version,bundle_id):
    """Check the macOS zip; return (report, problems, bytes of the .pck)."""
    rep,problems,pck=file_rep(zpath),[],None
    with zipfile.ZipFile(zpath) as z:
        names=z.namelist()
        plists=[n for n in names if re.fullmatch(r'[^/]+\.app/Contents/Info\.plist',n)]
        if len(plists)!=1:
            problems.append('macOS 包应有且只有一个 .app/Contents/Info.plist，实际 %d 个'%len(plists))
            return rep,problems,None
        app=plists[0].split('/',1)[0]
        rep['app']=app
        info=plistlib.loads(z.read(plists[0]))
        for k,want in (('CFBundleShortVersionString',version),('CFBundleVersion',version),('CFBundleIdentifier',bundle_id)):
            rep[k]=info.get(k)
            if info.get(k)!=want:
                problems.append('Info.plist %s=%r，应为 %s'%(k,info.get(k),want))
        exe=app+'/Contents/MacOS/'+str(info.get('CFBundleExecutable',''))
        if exe not in names:
            problems.append('macOS 包缺可执行文件 '+exe)
        else:
            arches=macho_arches(z.read(exe)[:64])
            rep['arches']=['arm64' if a==ARM64 else hex(a) for a in arches]
            if ARM64 not in arches:
                problems.append('macOS 可执行文件不含 arm64（Apple 芯片）')
            mode=z.getinfo(exe).external_attr>>16
            if not mode&0o111:
                problems.append('macOS 可执行文件在 zip 里没有执行权限')
        # Built-in ad-hoc signature (no certificate): Apple silicon will not start an unsigned arm64 binary.
        rep['codesign']='ad-hoc' if app+'/Contents/_CodeSignature/CodeResources' in names else 'none'
        if rep['codesign']=='none':
            problems.append('macOS 包没有 ad-hoc 签名（_CodeSignature），Apple 芯片上无法启动')
        pcks=[n for n in names if n.startswith(app+'/Contents/Resources/') and n.endswith('.pck')]
        if len(pcks)!=1:
            problems.append('macOS 包应有一个 Contents/Resources/*.pck，实际 %d 个'%len(pcks))
        else:
            pck=z.read(pcks[0])
            if pck[:4]!=b'GDPC':
                problems.append(pcks[0]+' 不是 Godot 资源包')
        bad=[n for n in names if n.lower().endswith(ea.KEY_EXT)]
        if bad:
            problems.append('macOS 包里有密钥或证书文件：'+', '.join(bad))
        dev=dev_entries(names)
        if dev:
            problems.append('macOS 包带了开发文件：'+', '.join(dev))
        rep['entries']=len(names)
    return rep,problems,pck

def git(*argv):
    return subprocess.run(['git',*argv],cwd=root,stdout=subprocess.PIPE,stderr=subprocess.PIPE,encoding='utf-8',check=True).stdout.strip()

def archive_game(ref,dest):
    """Extract game/ of the commit into dest (dest/game); return (commit SHA, tree SHA of its game/).
    A later commit with the same game/ tree builds the same game."""
    commit=git('rev-parse','--verify',ref+'^{commit}')
    tree=git('rev-parse',commit+':game')
    data=subprocess.run(['git','archive','--format=tar',commit,'game'],cwd=root,stdout=subprocess.PIPE,check=True).stdout
    with tarfile.open(fileobj=io.BytesIO(data)) as t:
        t.extractall(dest,filter='data')
    return commit,tree

def godot(engine,*argv,env=None,timeout=600,forbid=None):
    cmd=[engine,'--headless',*argv]
    print('>',*cmd,file=sys.stderr,flush=True)
    cp=subprocess.run(cmd,env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,encoding='utf-8',errors='replace',timeout=timeout)
    bad=[l for l in cp.stdout.splitlines() if 'ERROR:' in l or (forbid and forbid in l)]
    if cp.returncode or bad:
        sys.stderr.write(cp.stdout[-3000:]+'\n')
        sys.exit('Godot failed (exit %d): %s'%(cp.returncode,' '.join(argv[:4])))
    return cp.stdout

def probe_pck(engine,pck_bytes,version,work,tag):
    """Mount the pack in an empty project and run export_pack_probe.gd with the release version."""
    w=Path(work)/('probe-'+tag)
    w.mkdir()
    (w/'project.godot').write_text('config_version=5\n',encoding='utf-8')
    shutil.copy(game/'tests'/'export_pack_probe.gd',w)
    pck=w/'game.pck'
    pck.write_bytes(pck_bytes)
    exp=ea.expected_files()
    font=next(p for p in exp if p.endswith('.ttf'))
    lic=next(p for p in exp if p.endswith('OFL.txt'))
    data={'res://'+p:h for p,h in exp.items() if p.startswith('data/')}
    (w/'data.json').write_text(json.dumps(data),encoding='utf-8')
    out=godot(engine,'--path',str(w),'--script','res://export_pack_probe.gd','--',str(pck),'res://'+font,exp[font],
              'res://'+lic,exp[lic],str(w/'data.json'),version,timeout=120)
    if 'EXPORT_PACK failures=0' not in out:
        sys.stderr.write(out[-3000:])
        return ['%s 的资源包没通过 export_pack_probe'%tag]
    return []

def boot_linux(tgz,work):
    """Run the exported Linux binary itself headless for a few frames (no screen needed)."""
    d=Path(work)/'boot-linux'
    with tarfile.open(tgz,'r:gz') as t:
        t.extractall(d,filter='data')
    exe=next(d.glob('*/'+LINUX_EXE))
    env=dict(os.environ,XDG_DATA_HOME=str(d/'data'),XDG_CONFIG_HOME=str(d/'config'))
    godot(str(exe),'--quit-after','4',env=env,timeout=120,forbid=FALLBACK)
    return []

def preflight(args):
    st=ea.preflight(argparse.Namespace(sdk=args.sdk,keystore=args.keystore))
    if not args.with_android:
        st['missing']=[m for m in st['missing'] if m.startswith(('Godot','导出模板'))]
    st['missing']=[m for m in st['missing'] if not m.startswith('导出模板')]
    if st.get('templates'):
        tdir=Path(st['templates'])
        for p in args.only:
            for t in TEMPLATES[p]:
                if not (tdir/t).is_file():
                    st['missing'].append('导出模板 %s（%s，来自 Godot_v%s_export_templates.tpz）'%(tdir/t,PRESETS[p],st['godot_version'].split('.stable')[0]+'-stable'))
    version=project_version()
    st['version']=version
    notes,st['codename']=release_notes(version)
    st['notes']=notes and notes.relative_to(root).as_posix()
    if notes is None:
        st['missing'].append('版本说明：docs/release/ 下应有且只有一个 %s.md 或 %s-<代号>.md'%(version,version))
    st['missing']+=version_problems((game/'export_presets.cfg').read_text(encoding='utf-8'),version)
    return st

def verify_all(engine,out,version,platforms,apksigner,work):
    """Offline checks plus the Godot pack probe and Linux boot; returns {platform: report}."""
    _,mac=ea.preset_section((game/'export_presets.cfg').read_text(encoding='utf-8'),PRESETS['macos'])
    names=package_names(version)
    reps={}
    for p in platforms:
        f=Path(out)/names[p]
        if p=='linux':
            rep,problems,pck=verify_linux(f,version)
            if pck and engine:
                problems+=probe_pck(engine,pck,version,work,p)
            if not problems:
                problems+=boot_linux(f,work)
                rep['boot']='headless --quit-after 4 ok'
        elif p=='macos':
            rep,problems,pck=verify_macos(f,version,mac['application/bundle_identifier'])
            if pck and engine:
                problems+=probe_pck(engine,pck,version,work,p)
        else:
            rep,problems=ea.verify_apk(f,apksigner)
            rep['file']=rep.pop('apk') and f.name
            if engine:   # KES-C-55: every launcher icon is the nearest-neighbour render
                rep['icons'],bad=ea.verify_icons(f,engine)
                problems+=bad
            if rep.get('version_name') not in (None,version):
                problems.append('APK versionName %s 不是 %s'%(rep.get('version_name'),version))
        rep['problems']=problems
        reps[p]=rep
    return reps

def main(argv=None):
    ap=argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--check',action='store_true',help='preflight only')
    ap.add_argument('--verify',metavar='DIR',help='re-check the packages in DIR against its manifest.json')
    ap.add_argument('--only',default=','.join(PLATFORMS),help='comma list of linux, macos, android')
    ap.add_argument('--ref',default='HEAD',help='commit to build from (default HEAD)')
    ap.add_argument('--out',help='output folder (default build/release/<version>)')
    ap.add_argument('--sdk',help='Android SDK root, as tools/export_android.py')
    ap.add_argument('--keystore',help='debug keystore outside the repo, as tools/export_android.py')
    args=ap.parse_args(argv)
    args.only=[p for p in PLATFORMS if p in args.only.split(',')]
    args.with_android='android' in args.only
    st=preflight(args)
    if args.verify:
        man=json.loads((Path(args.verify)/'manifest.json').read_text(encoding='utf-8'))
        with tempfile.TemporaryDirectory(prefix='kestrel-rel-') as work:
            reps=verify_all(st['godot'],args.verify,man['version'],[p['platform'] for p in man['packages']],st['apksigner'],work)
        problems=[q for r in reps.values() for q in r['problems']]
        for p in man['packages']:
            if sha256(Path(args.verify)/p['file'])!=p['sha256']:
                problems.append('%s 与 manifest 记录的 SHA-256 不一致'%p['file'])
        print(json.dumps({'ok':not problems,'problems':problems,'packages':reps},ensure_ascii=False,indent=1))
        return 1 if problems else 0
    if args.check or st['missing']:
        st['ok']=not st['missing']
        print(json.dumps(st,ensure_ascii=False,indent=1))
        return 0 if st['ok'] else 2
    version=st['version']
    out=Path(args.out) if args.out else root/'build'/'release'/version
    out.mkdir(parents=True,exist_ok=True)
    names=package_names(version)
    for f in list(names.values())+['manifest.json','SHA256SUMS']:
        (out/f).unlink(missing_ok=True)
    with tempfile.TemporaryDirectory(prefix='kestrel-rel-') as work:
        work=Path(work)
        commit,tree=archive_game(args.ref,work/'src')
        proj=work/'src'/'game'
        if 'linux' in args.only:
            top=work/'linux'/('kestrel-%s-linux-x86_64'%version)
            top.mkdir(parents=True)
            godot(st['godot'],'--path',str(proj),'--export-release',PRESETS['linux'],str(top/LINUX_EXE))
            with tarfile.open(out/names['linux'],'w:gz') as t:
                t.add(top,arcname=top.name,filter=lambda ti:(setattr(ti,'uid',0),setattr(ti,'gid',0),setattr(ti,'uname',''),setattr(ti,'gname',''),ti)[-1])
        if 'macos' in args.only:
            godot(st['godot'],'--path',str(proj),'--export-release',PRESETS['macos'],str(out/names['macos']))
        if 'android' in args.only:
            rep,problems=ea.export_apk(st,out/names['android'],proj)
            if problems:
                sys.exit('APK check failed: '+'; '.join(problems))
            (out/(names['android']+'.idsig')).unlink(missing_ok=True)   # apksigner's v4 sidecar, not needed to install
        reps=verify_all(st['godot'],out,version,args.only,st['apksigner'],work)
    problems=[q for r in reps.values() for q in r['problems']]
    notes=root/st['notes']
    man={'version':version,'codename':st['codename'],'commit':commit,'game_tree':tree,'ref':args.ref,'godot':st['godot_version'],
         'built_at':datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ'),
         'notes':st['notes'],
         'packages':[dict(platform=p,preset=PRESETS[p],**{k:v for k,v in reps[p].items() if k!='entries'}) for p in args.only],
         'problems':problems}
    (out/'manifest.json').write_text(json.dumps(man,ensure_ascii=False,indent=1)+'\n',encoding='utf-8')
    (out/'SHA256SUMS').write_text(''.join('%s  %s\n'%(reps[p]['sha256'],names[p]) for p in args.only),encoding='utf-8')
    shutil.copy(notes,out/notes.name)
    print(json.dumps(man,ensure_ascii=False,indent=1))
    return 1 if problems else 0

if __name__=='__main__':
    sys.exit(main())
