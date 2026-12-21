"""Offline tests for tools/export_android.py (K09a): preset contents, template folder name,
keystore placement, and the APK check on synthetic APKs. No Godot, SDK or templates needed.

Run: python3 tools/test_export_android.py
"""
import hashlib,io,os,shutil,subprocess,sys,tempfile,unittest,zipfile
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
import export_android as ea

def fake_apk(path,files):
    with zipfile.ZipFile(path,'w') as z:
        for n,b in files.items():
            z.writestr(n,b)

class ExportAndroid(unittest.TestCase):
    def setUp(self):
        self.tmp=Path(tempfile.mkdtemp(prefix='kestrel-k09-'))
        self.expected=ea.expected_files()
        self.good={'assets/'+p:(ea.game/p).read_bytes() for p in self.expected}
        self.good.update({'AndroidManifest.xml':b'x','lib/arm64-v8a/libgodot_android.so':b'x','lib/x86_64/libgodot_android.so':b'x',
                          'assets/src/ui/battle_flow.gdc':b'x','classes.dex':b'x'})

    def tearDown(self):
        for p in sorted(self.tmp.rglob('*'),reverse=True):
            p.unlink() if p.is_file() else p.rmdir()
        self.tmp.rmdir()

    def check(self,files):
        apk=self.tmp/'t.apk'
        fake_apk(apk,files)
        return ea.verify_apk(apk,None,self.expected)

    def test_preset(self):
        text=(ea.game/'export_presets.cfg').read_text(encoding='utf-8')
        f,o=ea.preset_section(text)
        lf,_=ea.preset_section(text,'Linux')
        self.assertEqual(f['platform'],'Android')
        # Same files as the formal Linux pack: data JSON and the font license in, dev tavern and tests out.
        self.assertEqual(f['include_filter'],lf['include_filter'])
        self.assertEqual(f['exclude_filter'],lf['exclude_filter'])
        self.assertIn('data/*.json',f['include_filter'])
        self.assertEqual(f['export_path'],'../build/android/kestrel-debug.apk')
        self.assertEqual(o['gradle_build/use_gradle_build'],'false')
        self.assertEqual((o['architectures/arm64-v8a'],o['architectures/x86_64']),('true','true'))
        # No key material or passwords in the repo: every keystore field stays empty.
        for k in ('keystore/debug','keystore/debug_user','keystore/debug_password','keystore/release','keystore/release_user','keystore/release_password'):
            self.assertEqual(o[k],'',k)
        self.assertEqual(o['permissions/internet'],'false')
        self.assertNotIn('.release',o['package/unique_name'])
        with self.assertRaises(KeyError):
            ea.preset_section(text,'iOS')

    def test_project_android_settings(self):
        # Android back must reach BattleFlow.back() (pause / close panel), not quit the game.
        project=(ea.game/'project.godot').read_text(encoding='utf-8')
        self.assertIn('config/quit_on_go_back=false',project)
        # Godot refuses an Android export unless ETC2/ASTC import is on.
        self.assertIn('textures/vram_compression/import_etc2_astc=true',project)
        # ...and a project icon: KES-C-55 pixel icon, 48 cells enlarged x16 by nearest neighbour. Texture importer:
        # Godot packs the raw project icon by itself, importer keep would pack it twice (apksigner refuses that).
        self.assertIn('config/icon="res://icon.png"',project)
        w,h,_=ea.pngio.decode_any((ea.game/'icon.png').read_bytes())
        self.assertEqual((w,h),(768,768))
        self.assertIn('importer="texture"',(ea.game/'icon.png.import').read_text(encoding='utf-8'))
        self.assertFalse((ea.game/'icon.svg').exists())

    def test_preset_icons(self):
        # KES-C-55: launcher icon and adaptive layers set in the preset, at the sizes Godot asks for, kept as raw PNGs.
        text=(ea.game/'export_presets.cfg').read_text(encoding='utf-8')
        _,o=ea.preset_section(text)
        for opt,size in {opt:(192 if px==48 else 432) for opt,px in ea.ICON_LAYERS.values()}.items():
            path=o[opt]
            self.assertTrue(path.startswith('res://assets/icon/'),opt)
            f=ea.game/path[len('res://'):]
            w,h,_=ea.pngio.decode_any(f.read_bytes())
            self.assertEqual((w,h),(size,size),opt)
            self.assertIn('importer="keep"',f.with_name(f.name+'.import').read_text(encoding='utf-8'))
        # macOS builds its .icns from the project icon: nearest neighbour, not Lanczos.
        _,mac=ea.preset_section(text,'macOS')
        self.assertEqual(mac['application/icon_interpolation'],'0')

    def test_icon_entries(self):
        e=ea.icon_entries()
        self.assertEqual(len(e),4*6+1)
        self.assertEqual(e['res/mipmap-xxhdpi-v4/icon_foreground.webp'],('launcher_icons/adaptive_foreground_432x432',324))
        self.assertEqual(e['res/mipmap-hdpi-v4/icon.webp'],('launcher_icons/main_192x192',72))
        self.assertEqual(e['res/mipmap/icon_background.webp'][1],432)
        self.assertEqual(e[ea.SPLASH_ICON],('launcher_icons/adaptive_foreground_432x432',432))

    def test_icon_renders_keep_cells(self):
        # Every density is a nearest-neighbour render: the 8 px cells of a 432 px layer become 6/4/3/2 px cells,
        # each a single colour taken from the source, and the 192 px icon never gets a colour it does not have.
        names=[n for n in ea.icon_entries()]
        renders=ea.icon_renders(names)
        _,o=ea.preset_section((ea.game/'export_presets.cfg').read_text(encoding='utf-8'))
        fg=ea.pngio.decode_any((ea.game/o['launcher_icons/adaptive_foreground_432x432'][len('res://'):]).read_bytes())
        main=ea.pngio.decode_any((ea.game/o['launcher_icons/main_192x192'][len('res://'):]).read_bytes())
        px=lambda f,x,y:bytes(f[2][(y*f[0]+x)*4:(y*f[0]+x)*4+4])
        for dens,cell in (('xxxhdpi',8),('xxhdpi',6),('xhdpi',4),('hdpi',3),('mdpi',2)):
            r=renders['res/mipmap-%s-v4/icon_foreground.webp'%dens]
            self.assertEqual(r[0],54*cell)
            for cy in range(54):
                for cx in range(54):
                    want=px(fg,cx*8,cy*8)
                    for y in range(cell):
                        for x in range(cell):
                            self.assertEqual(px(r,cx*cell+x,cy*cell+y),want,(dens,cx,cy))
        colours={px(main,x,y) for y in range(192) for x in range(192)}
        for dens,size in (('hdpi',72),('mdpi',48),('xxhdpi',144)):
            r=renders['res/mipmap-%s-v4/icon.webp'%dens]
            self.assertEqual(r[0],size)
            self.assertLessEqual({px(r,x,y) for y in range(size) for x in range(size)},colours)
        self.assertEqual(bytes(renders['res/mipmap/icon.webp'][2]),bytes(main[2]))
        self.assertEqual(bytes(renders[ea.SPLASH_ICON][2]),bytes(fg[2]))

    def test_crisp_icons_on_a_synthetic_apk(self):
        # The real tools on a fake APK: Godot encodes the WebP files, zipalign, apksigner signs with a throwaway key;
        # verify_icons then decodes them and compares with the renders; a Lanczos-blurred icon is caught.
        engine=os.getenv('GODOT_BIN') or shutil.which('godot') or shutil.which('godot4')
        sdk=ea.find_sdk(None)
        signer=ea.find_apksigner(sdk)
        jh=ea.find_java_home()
        if not (engine and signer and (signer.parent/'zipalign').exists() and jh):
            self.skipTest('needs Godot, Android build-tools (zipalign, apksigner) and a JDK')
        ks=self.tmp/'test.keystore'
        subprocess.run([str(jh/'bin'/'keytool'),'-genkeypair','-keystore',str(ks),'-storepass','testpass','-alias','t','-keypass','testpass',
                        '-keyalg','RSA','-keysize','2048','-validity','2','-dname','CN=Test','-storetype','pkcs12'],check=True,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        env={'GODOT_ANDROID_KEYSTORE_DEBUG_PATH':str(ks),'GODOT_ANDROID_KEYSTORE_DEBUG_USER':'t','GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD':'testpass'}
        files=dict(self.good)
        files.update({n:b'RIFF-template-icon' for n in ea.icon_entries()})
        files['META-INF/CERT.SF']=b'old v1 signature'
        apk=self.tmp/'icons.apk'
        fake_apk(apk,files)
        st={'godot':engine,'apksigner':str(signer)}
        sizes=ea.crisp_icons(apk,st,env,min_sdk=24)
        self.assertEqual(set(sizes),set(ea.icon_entries()))
        cp=subprocess.run([str(signer),'verify','--min-sdk-version','24',str(apk)],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,encoding='utf-8')
        self.assertEqual(cp.returncode,0,cp.stdout)
        with zipfile.ZipFile(apk) as z:
            self.assertNotIn('META-INF/CERT.SF',z.namelist())
            self.assertEqual(z.read('assets/data/ui.json'),(ea.game/'data'/'ui.json').read_bytes())
            self.assertTrue(all(z.read(n)[:4]==b'RIFF' and z.read(n)[8:12]==b'WEBP' for n in ea.icon_entries()))
        rep,problems=ea.verify_icons(apk,engine)
        self.assertEqual(problems,[])
        self.assertEqual(rep['res/mipmap-xxhdpi-v4/icon.webp'],144)
        # One density swapped for a blurred render (what Godot's Lanczos resize leaves): caught by name.
        name='res/mipmap-xxhdpi-v4/icon_foreground.webp'
        w,h,px=ea.icon_renders([name])[name]
        blur=bytearray(px)
        for o in range(0,len(blur)-4,4):
            blur[o:o+3]=bytes((a+b)//2 for a,b in zip(px[o:o+3],px[o+4:o+7]))
        pngio_path=self.tmp/'blur.png'
        ea.pngio.write_rgba(pngio_path,w,h,blur)
        self.assertEqual(ea.icon_webp(engine,'encode',[(pngio_path,self.tmp/'blur.webp')]),[])
        with zipfile.ZipFile(apk) as z:
            files={n:z.read(n) for n in z.namelist()}
        files[name]=(self.tmp/'blur.webp').read_bytes()
        fake_apk(apk,files)
        _,problems=ea.verify_icons(apk,engine)
        self.assertEqual(len(problems),1,problems)
        self.assertIn(name,problems[0])
        # A missing density is reported too.
        del files['res/mipmap-mdpi-v4/icon.webp']
        fake_apk(apk,files)
        _,problems=ea.verify_icons(apk,engine)
        self.assertTrue(any('缺启动图标 res/mipmap-mdpi-v4/icon.webp' in p for p in problems),problems)

    def test_template_version(self):
        self.assertEqual(ea.template_version('4.8.stable.official.6b1d9928d'),'4.8.stable')
        self.assertEqual(ea.template_version('4.7.2.stable.official.abc'),'4.7.2.stable')
        with self.assertRaises(ValueError):
            ea.template_version('4.8')

    def test_keystore_outside_repo(self):
        self.assertTrue(ea.inside_repo(ea.root/'build'/'debug.keystore'))
        self.assertFalse(ea.inside_repo(self.tmp/'debug.keystore'))

    def test_expected_files(self):
        self.assertIn('data/ui.json',self.expected)
        self.assertIn('data/battle.json',self.expected)
        self.assertNotIn('data/dev_tavern.json',self.expected)
        self.assertTrue(any(p.endswith('.ttf') for p in self.expected))
        self.assertTrue(any(p.endswith('OFL.txt') for p in self.expected))
        on_disk={'data/'+p.name for p in (ea.game/'data').glob('*.json') if not p.name.startswith('dev_')}
        self.assertEqual(on_disk,{p for p in self.expected if p.startswith('data/')})

    def test_verify_good(self):
        rep,problems=self.check(self.good)
        self.assertEqual(problems,[])
        self.assertEqual(rep['data_files'],len([p for p in self.expected if p.startswith('data/')]))
        self.assertEqual(rep['native_libs'],['arm64-v8a','x86_64'])
        self.assertEqual(rep['apksigner'],'not run')
        self.assertEqual(rep['sha256'],hashlib.sha256((self.tmp/'t.apk').read_bytes()).hexdigest())

    def test_verify_missing_and_changed(self):
        files=dict(self.good)
        del files['assets/data/ui.json']
        files['assets/data/battle.json']=b'{}'
        _,problems=self.check(files)
        self.assertTrue(any('缺 assets/data/ui.json' in p for p in problems),problems)
        self.assertTrue(any('battle.json 与仓库不一致' in p for p in problems),problems)

    def test_verify_dev_and_keys(self):
        files=dict(self.good)
        files['assets/data/dev_tavern.json']=b'{}'
        files['assets/src/dev/dev_tavern.gdc']=b'x'
        files['assets/tests/k07_tavern.gdc']=b'x'
        files['assets/release.keystore']=b'x'
        files['META-INF/CERT.pem']=b'x'
        _,problems=self.check(files)
        text='\n'.join(problems)
        for s in ('dev_tavern.json','src/dev/dev_tavern.gdc','tests/k07_tavern.gdc','release.keystore','CERT.pem'):
            self.assertIn(s,text)

    def test_repo_has_no_keys(self):
        # Acceptance: no signing key or certificate anywhere in the tracked tree.
        import subprocess
        tracked=subprocess.run(['git','ls-files'],cwd=ea.root,stdout=subprocess.PIPE,encoding='utf-8',check=True).stdout.split('\n')
        bad=[p for p in tracked if p.lower().endswith(ea.KEY_EXT)]
        self.assertEqual(bad,[])

if __name__=='__main__':
    unittest.main(verbosity=2)
