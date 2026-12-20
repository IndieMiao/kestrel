"""Offline tests for tools/export_android.py (K09a): preset contents, template folder name,
keystore placement, and the APK check on synthetic APKs. No Godot, SDK or templates needed.

Run: python3 tools/test_export_android.py
"""
import hashlib,io,sys,tempfile,unittest,zipfile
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
        # ...and a project icon (placeholder SVG) for the launcher.
        self.assertIn('config/icon="res://icon.svg"',project)
        self.assertTrue((ea.game/'icon.svg').read_text(encoding='utf-8').lstrip().startswith('<svg'))
        self.assertTrue((ea.game/'icon.svg.import').is_file())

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
