"""Offline tests for tools/export_release.py (C-27): the three release presets, one version
everywhere, the release notes, and the Linux / macOS package checks on synthetic archives.
No Godot, templates or SDK needed.

Run: python3 tools/test_export_release.py
"""
import io,plistlib,struct,sys,tarfile,tempfile,unittest,zipfile
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
import export_android as ea
import export_release as er

V='0.1.0'
ELF=b'\x7fELF\x02\x01\x01'+b'\0'*11+struct.pack('<H',0x3E)+b'\0'*44
MACHO_ARM64=b'\xcf\xfa\xed\xfe'+struct.pack('<I',er.ARM64)+b'\0'*56
MACHO_X86=b'\xcf\xfa\xed\xfe'+struct.pack('<I',0x01000007)+b'\0'*56
PCK=b'GDPC'+b'\0'*60

def tar_add(t,name,data,mode=0o644):
    ti=tarfile.TarInfo(name)
    ti.size,ti.mode=len(data),mode
    t.addfile(ti,io.BytesIO(data))

class ExportRelease(unittest.TestCase):
    def setUp(self):
        self.tmp=Path(tempfile.mkdtemp(prefix='kestrel-c27-'))
        self.presets=(ea.game/'export_presets.cfg').read_text(encoding='utf-8')

    def tearDown(self):
        for p in sorted(self.tmp.rglob('*'),reverse=True):
            p.unlink() if p.is_file() else p.rmdir()
        self.tmp.rmdir()

    def test_version_everywhere(self):
        self.assertEqual(er.project_version(),V)
        self.assertEqual(er.version_problems(self.presets,V),[])
        self.assertTrue(er.version_problems(self.presets,'0.2.0'))
        self.assertEqual(er.CODENAME,'finger')
        # The game name stays Kestrel; only the version and codename are new.
        self.assertIn('config/name="Kestrel"',(ea.game/'project.godot').read_text(encoding='utf-8'))
        with self.assertRaises(KeyError):
            er.project_version('[application]\nconfig/name="Kestrel"\n')

    def test_presets(self):
        filters=set()
        for p in er.PLATFORMS:
            f,_=ea.preset_section(self.presets,er.PRESETS[p])
            filters.add((f['include_filter'],f['exclude_filter']))
            for d in ('tests/*','src/dev/*','data/dev_*.json'):
                self.assertIn(d,f['exclude_filter'],p)
        self.assertEqual(len(filters),1,'all three presets pack the same files')
        _,lin=ea.preset_section(self.presets,'Linux')
        self.assertEqual(lin['binary_format/architecture'],'x86_64')
        f,mac=ea.preset_section(self.presets,'macOS')
        self.assertEqual(f['platform'],'macOS')
        self.assertEqual(mac['binary_format/architecture'],'arm64')
        # Not certificate signed, not notarized: only Godot's built-in ad-hoc signature (1),
        # no identity, team, certificate or provisioning profile in the repo.
        self.assertEqual(mac['codesign/codesign'],'1')
        self.assertEqual(mac['notarization/notarization'],'0')
        for k in ('codesign/identity','codesign/certificate_file','codesign/certificate_password','codesign/apple_team_id',
                  'codesign/provisioning_profile','codesign/installer_identity'):
            self.assertEqual(mac[k],'',k)
        self.assertEqual(mac['export/distribution_type'],'1')
        _,apk=ea.preset_section(self.presets,ea.PRESET)
        self.assertEqual(apk['package/unique_name'],'dev.kestrel.debug')

    def test_ui_shows_version(self):
        import json
        ui=json.loads((ea.game/'data'/'ui.json').read_text(encoding='utf-8'))
        self.assertEqual(ui['text']['map_version']%V,'版本 0.1.0')

    def test_notes(self):
        text=er.NOTES.read_text(encoding='utf-8')
        for s in ('finger','0.1.0','能玩什么','已知问题','没测的项目','右键','“打开”','允许安装未知来源应用','KES-C-27'):
            self.assertIn(s,text)
        for n in er.package_names(V).values():
            self.assertIn(n,text)

    def test_dev_entries(self):
        names=['k/Kestrel.pck','assets/data/ui.json','assets/tests/k07.gdc','x/src/dev/tavern_view.gdc','assets/data/dev_tavern.json',
               'Kestrel.app/Contents/Resources/Kestrel.pck','assets/src/ui/devices.gdc','assets/data/devices.json']
        self.assertEqual(er.dev_entries(names),['assets/data/dev_tavern.json','assets/tests/k07.gdc','x/src/dev/tavern_view.gdc'])

    def linux(self,files):
        p=self.tmp/er.package_names(V)['linux']
        with tarfile.open(p,'w:gz') as t:
            for n,(d,m) in files.items():
                tar_add(t,n,d,m)
        return er.verify_linux(p,V)

    def test_linux_good_and_bad(self):
        top='kestrel-0.1.0-linux-x86_64/'
        good={top+'Kestrel.x86_64':(ELF,0o755),top+'Kestrel.pck':(PCK,0o644)}
        rep,problems,pck=self.linux(good)
        self.assertEqual(problems,[])
        self.assertEqual(pck,PCK)
        self.assertEqual(len(rep['sha256']),64)
        _,problems,_=self.linux({top+'Kestrel.x86_64':(ELF,0o644),top+'Kestrel.pck':(b'zip',0o644),top+'tests/k.gd':(b'x',0o644),'other/x':(b'',0o644)})
        text='\n'.join(problems)
        for s in ('执行权限','不是 Godot 资源包','tests/k.gd','顶层目录'):
            self.assertIn(s,text)
        _,problems,_=self.linux({top+'Kestrel.x86_64':(MACHO_ARM64,0o755)})
        self.assertTrue(any('x86_64 ELF' in q for q in problems) and any('缺 Kestrel.pck' in q for q in problems),problems)

    def macos(self,files,exe_mode=0o755):
        p=self.tmp/er.package_names(V)['macos']
        with zipfile.ZipFile(p,'w') as z:
            for n,d in files.items():
                zi=zipfile.ZipInfo(n)
                zi.external_attr=((exe_mode if '/MacOS/' in n else 0o644)|0o100000)<<16
                z.writestr(zi,d)
        return er.verify_macos(p,V,'dev.kestrel.finger')

    def mac_files(self,**info):
        plist=dict(CFBundleShortVersionString=V,CFBundleVersion=V,CFBundleIdentifier='dev.kestrel.finger',CFBundleExecutable='Kestrel')
        plist.update(info)
        return {'Kestrel.app/Contents/Info.plist':plistlib.dumps(plist),'Kestrel.app/Contents/MacOS/Kestrel':MACHO_ARM64,
                'Kestrel.app/Contents/Resources/Kestrel.pck':PCK,'Kestrel.app/Contents/_CodeSignature/CodeResources':b'<plist/>'}

    def test_macos_good(self):
        rep,problems,pck=self.macos(self.mac_files())
        self.assertEqual(problems,[])
        self.assertEqual((rep['arches'],rep['codesign'],rep['CFBundleShortVersionString'],pck),(['arm64'],'ad-hoc',V,PCK))

    def test_macos_bad(self):
        files=self.mac_files(CFBundleShortVersionString='0.1.0-dev')
        files['Kestrel.app/Contents/MacOS/Kestrel']=MACHO_X86
        del files['Kestrel.app/Contents/_CodeSignature/CodeResources']
        files['Kestrel.app/Contents/Resources/data/dev_tavern.json']=b'{}'
        files['Kestrel.app/Contents/embedded.p12']=b'x'
        _,problems,_=self.macos(files,exe_mode=0o644)
        text='\n'.join(problems)
        for s in ('CFBundleShortVersionString','arm64','执行权限','ad-hoc','dev_tavern.json','embedded.p12'):
            self.assertIn(s,text)

    def test_macho_fat(self):
        fat=b'\xca\xfe\xba\xbe'+struct.pack('>I',2)+struct.pack('>5I',0x01000007,3,0,0,0)+struct.pack('>5I',er.ARM64,0,0,0,0)
        self.assertEqual(er.macho_arches(fat),[0x01000007,er.ARM64])
        self.assertEqual(er.macho_arches(ELF),[])

    def test_archive_game(self):
        commit,tree=er.archive_game('HEAD',self.tmp)
        self.assertEqual(commit,er.git('rev-parse','HEAD'))
        self.assertEqual(tree,er.git('rev-parse','HEAD:game'))
        self.assertTrue((self.tmp/'game'/'project.godot').is_file())
        self.assertFalse((self.tmp/'game'/'.godot').exists())

    def test_badging(self):
        line="package: name='dev.kestrel.debug' versionCode='1' versionName='0.1.0' platformBuildVersionName=''\nsdkVersion:'24'"
        self.assertEqual((ea.badging_field(line,'name'),ea.badging_field(line,'versionName')),('dev.kestrel.debug','0.1.0'))
        self.assertIsNone(ea.badging_field('nothing','name'))

if __name__=='__main__':
    unittest.main(verbosity=2)
