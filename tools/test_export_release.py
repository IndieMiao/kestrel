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

V='0.7.0'   # KES-C-144 (0.6.0 was KES-C-115, 0.5.0 KES-C-105, 0.4.0 KES-C-104, 0.3.3 KES-C-91, 0.3.2 KES-C-87, 0.3.1 KES-C-58, 0.3.0 KES-C-53, 0.2.0 KES-C-40, 0.1.0 KES-C-27)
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
        self.assertTrue(er.version_problems(self.presets,'0.1.0'))
        # The game name stays Kestrel; only the version is new.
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
        # KES-C-40: 0.2.0 installs over 0.1.0 (versionCode 1) as an upgrade, same package and debug signature;
        # KES-C-53: 0.3.0 over 0.2.0 (versionCode 2); KES-C-58: 0.3.1 over 0.3.0 (versionCode 3);
        # KES-C-87: 0.3.2 over 0.3.1 (versionCode 4); KES-C-91: 0.3.3 over 0.3.2 (versionCode 5);
        # KES-C-104: 0.4.0 over 0.3.3 (versionCode 6); KES-C-105: 0.5.0 over 0.4.0 (versionCode 7) and 0.3.3;
        # KES-C-115: 0.6.0 over 0.5.0 (versionCode 8); KES-C-144: 0.7.0 over 0.6.0 (versionCode 9).
        self.assertGreaterEqual(int(apk['version/code']),10)

    def test_dungeon_not_an_experiment_build(self):
        """KES-C-114: the dungeon is in the game (its map's 地下城 tab hands over to scenes/dungeon.tscn);
        the release still starts on the game's own scene and home, under the release package name,
        and the experiment's own export scripts and package are gone."""
        proj=(ea.game/'project.godot').read_text(encoding='utf-8')
        self.assertIn('run/main_scene="res://scenes/battle.tscn"',proj)
        self.assertNotIn('dungeon.tscn',proj)
        self.assertNotIn('dungeonlab',self.presets)
        for p in er.PLATFORMS:
            _,o=ea.preset_section(self.presets,er.PRESETS[p])
            self.assertFalse(any('dungeon' in str(v) for v in o.values()),p)
        tools=Path(__file__).resolve().parent
        self.assertEqual(sorted(x.name for x in tools.glob('export_c1*.py')),[])
        for name in ('export_release.py','export_android.py'):
            t=(tools/name).read_text(encoding='utf-8')
            self.assertNotIn('dungeonlab',t,name)
            self.assertNotIn('dungeon.tscn',t,name)
            self.assertNotIn('import export_c',t,name)
        # The dungeon's scene, scripts and data are packed like the rest of the game.
        f,_=ea.preset_section(self.presets,er.PRESETS['android'])
        self.assertIn('data/*.json',f['include_filter'])
        for d in ('scenes','src/ui','src/battle'):
            self.assertNotIn(d,f['exclude_filter'])

    def test_ui_shows_version(self):
        import json
        ui=json.loads((ea.game/'data'/'ui.json').read_text(encoding='utf-8'))
        self.assertEqual(ui['text']['map_version']%V,'版本 0.7.0')

    def test_notes(self):
        # 0.1.0 (KES-C-27) keeps its codename notes.
        old,code=er.release_notes('0.1.0')
        self.assertEqual((old.name,code),('0.1.0-finger.md','finger'))
        text=old.read_text(encoding='utf-8')
        for s in ('finger','0.1.0','能玩什么','已知问题','没测的项目','右键','“打开”','允许安装未知来源应用','KES-C-27'):
            self.assertIn(s,text)
        for n in er.package_names('0.1.0').values():
            self.assertIn(n,text)
        # KES-C-40: 0.2.0 has no codename, Android only; the notes say what changed since 0.1.0, the known
        # problems, what was not tested, and that there are no desktop packages this time.
        notes,code=er.release_notes('0.2.0')
        self.assertEqual((notes.name,code),('0.2.0.md',''))
        text=notes.read_text(encoding='utf-8')
        for s in ('0.2.0','和 0.1.0 比','已知问题','没测的项目','本轮不出桌面包','允许安装未知来源应用','dev.kestrel.debug','KES-C-40','KES-C-41'):
            self.assertIn(s,text)
        self.assertIn(er.package_names('0.2.0')['android'],text)
        # KES-C-53: 0.3.0, no codename, Android only; changes since 0.2.0 (KES-C-45..C-55), the known problems,
        # what was not tested, and what is left for later (one life per hero, separate gear).
        notes,code=er.release_notes('0.3.0')
        self.assertEqual((notes.name,code),('0.3.0.md',''))
        text=notes.read_text(encoding='utf-8')
        for s in ('0.3.0','和 0.2.0 比','已知问题','没测的项目','本轮不出桌面包','允许安装未知来源应用','dev.kestrel.debug',
                  'versionCode 3','KES-C-53','KES-C-45','KES-C-47','KES-C-48','KES-C-49','KES-C-50','KES-C-51','KES-C-52','KES-C-55',
                  '每个英雄各一条血'):
            self.assertIn(s,text)
        self.assertIn(er.package_names('0.3.0')['android'],text)
        # KES-C-58: 0.3.1, no codename, Android only; only the text fix (KES-C-57) since 0.3.0: the level-up
        # cards and the lineup notes in full on Android, three lines on the lineup page; known problems, not tested.
        notes,code=er.release_notes('0.3.1')
        self.assertEqual((notes.name,code),('0.3.1.md',''))
        text=notes.read_text(encoding='utf-8')
        for s in ('0.3.1','和 0.3.0 比','已知问题','没测的项目','本轮不出桌面包','允许安装未知来源应用','dev.kestrel.debug',
                  'versionCode 4','KES-C-58','KES-C-57','截断','三行','每个英雄各一条血'):
            self.assertIn(s,text)
        self.assertIn(er.package_names('0.3.1')['android'],text)
        # KES-C-87: 0.3.2, no codename, Android only; every card merged since 0.3.1, the save and talent
        # points after installing over 0.3.1, known problems and what was not tested.
        notes,code=er.release_notes('0.3.2')
        self.assertEqual((notes.name,code),('0.3.2.md',''))
        text=notes.read_text(encoding='utf-8')
        for s in ('0.3.2','和 0.3.1 比','已知问题','没测的项目','本轮不出桌面包','允许安装未知来源应用','dev.kestrel.debug',
                  'versionCode 5','KES-C-87','覆盖升级','天赋点','轮盘','遮挡物','预警圈'):
            self.assertIn(s,text)
        for c in (64,65,66,67,68,69,70,71,74,77,79,80):
            self.assertIn('KES-C-%d'%c,text)
        self.assertIn(er.package_names('0.3.2')['android'],text)
        # KES-C-91: 0.3.3, no codename, Android only; the battle screen layout (KES-C-89) and the enemy
        # normal attacks (KES-C-90) merged since 0.3.2, installing over 0.3.2, known problems, not tested.
        notes,code=er.release_notes('0.3.3')
        self.assertEqual((notes.name,code),('0.3.3.md',''))
        text=notes.read_text(encoding='utf-8')
        for s in ('0.3.3','和 0.3.2 比','已知问题','没测的项目','本轮不出桌面包','允许安装未知来源应用','dev.kestrel.debug',
                  'versionCode 6','KES-C-91','KES-C-89','KES-C-90','覆盖升级','头像','屏幕边','底栏','普通攻击','物理','法术'):
            self.assertIn(s,text)
        self.assertIn(er.package_names('0.3.3')['android'],text)
        # KES-C-104: 0.4.0, no codename, Android only; step one of KES-C-92 (skills and three classes):
        # every card merged since 0.3.3, the save wipe on installing over 0.3.3 (KES-C-92#12), the new gear
        # left switched off, known problems and what was not tested.
        notes,code=er.release_notes('0.4.0')
        self.assertEqual((notes.name,code),('0.4.0.md',''))
        text=notes.read_text(encoding='utf-8')
        for s in ('0.4.0','和 0.3.3 比','已知问题','没测的项目','本轮不出桌面包','允许安装未知来源应用','dev.kestrel.debug',
                  'versionCode 7','KES-C-104','KES-C-92#12','覆盖升级','游戏大改版','旧存档已重置','开始新档','profile.sav.old-v10',
                  '布鲁诺 1 级','战士','法师','祭祀','蓝量','天赋树','集合','顶栏','enabled','脚本对局'):
            self.assertIn(s,text)
        for c in (97,99,100,101,102,103):
            self.assertIn('KES-C-%d'%c,text)
        self.assertIn(er.package_names('0.4.0')['android'],text)
        # KES-C-105: 0.5.0, no codename, Android only; steps one and two of KES-C-92 against 0.3.3 (the owner
        # never got 0.4.0): skills and classes, the save wipe, and the new gear switched on (eight slots,
        # random affixes, sets and legends, chests, the bag, the gambling market; no workshop or forging).
        notes,code=er.release_notes('0.5.0')
        self.assertEqual((notes.name,code),('0.5.0.md',''))
        text=notes.read_text(encoding='utf-8')
        for s in ('0.5.0','和 0.3.3 比','已知问题','没测的项目','本轮不出桌面包','允许安装未知来源应用','dev.kestrel.debug',
                  'versionCode 8','KES-C-105','KES-C-92#12','覆盖升级','游戏大改版','旧存档已重置','开始新档','profile.sav.old-v10',
                  '布鲁诺 1 级','战士','法师','祭祀','蓝量','天赋树','集合','顶栏','enabled','脚本对局',
                  '8 个槽位','词条','霜纹秘仪','松林守望','余烬之心','宝箱','背包','市场','工坊','锻造','合成','0.4.0'):
            self.assertIn(s,text)
        for c in (97,99,100,101,102,103,104):
            self.assertIn('KES-C-%d'%c,text)
        self.assertIn(er.package_names('0.5.0')['android'],text)
        # KES-C-115: 0.6.0, no codename, Android only, against 0.5.0: chapter 1's five stages are the fourth
        # version's dungeons (KES-C-114, KES-C-116; the owner in KES-C-106#45 and #46), no save wipe on
        # installing over 0.5.0, how rewards and stars work now, known problems and what was not tested.
        notes,code=er.release_notes('0.6.0')
        self.assertEqual((notes.name,code),('0.6.0.md',''))
        text=notes.read_text(encoding='utf-8')
        for s in ('0.6.0','和 0.5.0 比','已知问题','没测的项目','本轮不出桌面包','允许安装未知来源应用','dev.kestrel.debug',
                  'versionCode 9','KES-C-115','KES-C-106#45','KES-C-106#46','覆盖升级','不清档','存档',
                  '随机地图','警戒','回家','清图','冲锋','跳砸','换位','丛林','地下城','迷雾','小地图','红点','树',
                  '19 项','氛围','风格','奖励','星章','宝箱','无人倒下','穿墙','程序生成','环境音','帧率','脚本对局'):
            self.assertIn(s,text)
        for c in (109,110,114,116):
            self.assertIn('KES-C-%d'%c,text)
        self.assertIn(er.package_names('0.6.0')['android'],text)
        # KES-C-144: 0.7.0, no codename, Android only, against 0.6.0 (the owner in KES-C-143): the new hero
        # showcase (KES-C-122), the grinder's first batch (KES-C-129..133), music per scene (KES-C-135) and the
        # second batch (KES-C-136..142); no save wipe on installing over 0.6.0, known problems, what was not tested.
        notes,code=er.release_notes(V)
        self.assertEqual((notes.name,code),('0.7.0.md',''))
        text=notes.read_text(encoding='utf-8')
        for s in ('0.7.0','和 0.6.0 比','已知问题','没测的项目','本轮不出桌面包','允许安装未知来源应用','dev.kestrel.debug',
                  'versionCode 10','versionCode 9','KES-C-143','KES-C-144','覆盖升级','不清档','存档',
                  '演出','编队引导','三选一','英雄经验','精英','词缀','萨满','炸药','蜘蛛','骸骨','神龛','本局拾取',
                  '背景音乐','音乐','音效','音量','按时结束','装备分','更好','一键换装','全队换装','保留更好','结算自动卖',
                  '全部换上','新词条','传奇','林泉圣咏','噩梦','普通 / 噩梦',
                  '噩梦 1-3 偏容易','套装行文字重复','陨星法杖的图标是一把剑','试听','帧率','脚本对局'):
            self.assertIn(s,text)
        for c in (122,129,130,131,132,133,135,136,137,138,139,140,141,142):
            self.assertIn('KES-C-%d'%c,text)
        self.assertIn(er.package_names(V)['android'],text)

    def test_release_notes_lookup(self):
        d=self.tmp/'notes'
        d.mkdir()
        self.assertEqual(er.release_notes('0.3.0',d),(None,''))
        (d/'0.3.0.md').write_text('x',encoding='utf-8')
        (d/'0.3.01.md').write_text('x',encoding='utf-8')   # another version, not a codename
        self.assertEqual(er.release_notes('0.3.0',d),(d/'0.3.0.md',''))
        (d/'0.3.0-wing.md').write_text('x',encoding='utf-8')
        self.assertEqual(er.release_notes('0.3.0',d),(None,''))   # two candidates: ambiguous
        (d/'0.3.0.md').unlink()
        self.assertEqual(er.release_notes('0.3.0',d),(d/'0.3.0-wing.md','wing'))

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
        top='kestrel-%s-linux-x86_64/'%V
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
