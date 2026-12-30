"""KES-C-109: the remote check runs each check of tools/check.py once.

The remote test step runs `tools/check.py --part test` (the Python tests and every engine test) and the
lint step `tools/check.py --part lint` (the rest, ending in KESTREL BASELINE PASS); `tools/check.py`
without arguments runs both parts, as before. Here:
  - check.py itself: every check call is under `if T:` or `if L:` (only `<godot> --version` is in
    both), none is in both parts; the test part keeps every check the remote test step ran before
    KES-C-109 and the lint part keeps every other check of check.py at main ca69374;
  - the workflow: the test step and the lint step each call check.py once with their part and run
    nothing else from tools/; no other step calls check.py or the engine tests;
  - check.py run for real in a scratch copy whose tools and Godot are stubs that log each call: the
    calls of `--part test` plus those of `--part lint` are exactly the calls of the full run, none
    in both but the version print; the engine test list (ENGINE_TESTS ... found) is printed once,
    by the test part; each part ends with its own pass line; a bad argument stops before any check;
  - a bare call inside the remote "Cardigan check" workflow (GITHUB_ACTIONS, GITHUB_WORKFLOW) is its
    lint step: the merge host runs main's workflow, whose lint step calls check.py with no argument
    after a test step that ran the test part. It makes the calls of `--part lint`; a bare call in any
    other workflow, or outside GitHub, runs everything.
No Godot needed.

Run: python3 tools/test_check_parts.py
"""
import ast,collections,json,os,re,shutil,subprocess,sys,tempfile,unittest
from pathlib import Path
root=Path(__file__).resolve().parents[1]
CHECK='tools/check.py'
WORKFLOW='.github/workflows/cardigan-check.yml'
CHECKS=('check_output','run_all','export_apk')   # besides run(): the calls that are checks
BOTH={"run(engine, '--version')"}
# The remote test step at main ca69374 (before KES-C-109), as check.py calls.
OLD_TEST_STEP={"run(sys.executable, 'tools/verify.py')","run(sys.executable, 'tools/test_assets.py')",
    "run(sys.executable, 'tools/test_pixelart.py')","run(sys.executable, 'tools/test_export_android.py')",
    "run(sys.executable, 'tools/test_export_release.py')","run(sys.executable, 'tools/test_record_tour.py')",
    "run(sys.executable, 'tools/test_elevenlabs.py')","run(sys.executable, 'tools/test_sfx_mix.py')",
    "run(sys.executable, 'tools/test_status_union.py')","run(sys.executable, 'tools/test_ui_icons.py')",
    "run(sys.executable, 'tools/ui_icons.py', 'check')","run(sys.executable, 'tools/test_engine_tests.py')",
    "run(sys.executable, 'tools/elevenlabs.py', 'install', '--check')","engine_tests.run_all(engine, run)"}
# The other checks of tools/check.py at main ca69374: before KES-C-109 only the lint step ran them.
OLD_REST={"subprocess.check_output([sys.executable, 'tools/assets.py', 'generate', '--route', route, '--dry-run'], cwd=root)",
    "run(sys.executable, 'tools/test_pixellab.py')","run(sys.executable, 'tools/pixelart.py', 'icon-install', '--check')",
    "run(sys.executable, 'tools/assets.py', *argv)","run(sys.executable, 'tools/assets.py', 'install', '--check')",
    "run(engine, '--headless', '--path', 'game', '--script', 'res://tests/asset_pack_smoke.gd', '--', meta, expected='ASSET_PACK failures=0')",
    "run(engine, '--headless', '--path', 'game', '--quit-after', '4', forbid=fallback)",
    "run(engine, '--headless', '--path', str(proj), '--export-pack', preset, str(pck))",
    "run(engine, '--headless', '--path', str(probe), '--script', 'res://export_pack_probe.gd', '--', str(pck), font, sha(font), lic, sha(lic), str(work / 'data.json'), version, expected='EXPORT_PACK failures=0')",
    "run(engine, '--headless', '--main-pack', str(pck), '--quit-after', '4', forbid=fallback)",
    "export_android.export_apk(st, work / 'kestrel-debug.apk')"}

def check_calls(src):
    """[(part, call source)] of every check call in check.py; part is 'T', 'L' or None (in both)."""
    out=[]
    def walk(node,part):
        if isinstance(node,ast.If) and isinstance(node.test,ast.Name) and node.test.id in ('T','L'):
            for n in node.body: walk(n,node.test.id)
            for n in node.orelse: walk(n,part)
            return
        if isinstance(node,ast.Call):
            f=node.func
            if (isinstance(f,ast.Name) and f.id=='run') or (isinstance(f,ast.Attribute) and f.attr in CHECKS):
                out.append((part,ast.unparse(node)))
        for c in ast.iter_child_nodes(node):
            if not isinstance(c,ast.FunctionDef): walk(c,part)
    walk(ast.parse(src),None)
    return out

def step(text,name):
    """The run block of one workflow step."""
    m=re.search(r'\n      - name: %s\n        run: \|\n(.*?)(?=\n      - name: |\Z)'%re.escape(name),text,re.S)
    assert m,'no %s step in %s'%(name,WORKFLOW)
    return m.group(1)

def commands(block):
    return [l.strip() for l in block.splitlines() if l.strip() and not l.strip().startswith('#')]

class Source(unittest.TestCase):
    def test_every_check_in_one_part(self):
        calls=check_calls((root/CHECK).read_text(encoding='utf-8'))
        parts=collections.defaultdict(list)
        for part,call in calls: parts[part].append(call)
        for part in ('T','L',None): print('CHECK_PARTS %s %d: %s'%(part,len(parts[part]),' | '.join(parts[part])))
        self.assertEqual(set(parts[None]),BOTH,'a check outside `if T:` / `if L:` would run in both remote steps')
        self.assertEqual(set(parts['T'])&set(parts['L']),set())
        self.assertLessEqual(OLD_TEST_STEP,set(parts['T']))
        self.assertLessEqual(OLD_REST,set(parts['L']))
        self.assertEqual(parts['T'].count('engine_tests.run_all(engine, run)'),1)

    def test_workflow_steps(self):
        wf=(root/WORKFLOW).read_text(encoding='utf-8')
        names=re.findall(r'(?m)^      - name: (.+)$',wf)
        # check.py knows a bare call in the remote check by this name (GITHUB_WORKFLOW).
        self.assertEqual(re.search(r'(?m)^name: (.+)$',wf).group(1),re.search(r"(?m)^REMOTE_WORKFLOW='([^']+)'",(root/CHECK).read_text(encoding='utf-8')).group(1))
        self.assertEqual([n for n in names if n in ('install','build','test','lint','deps','e2e')],['install','build','test','lint','deps','e2e'])
        test,lint=commands(step(wf,'test')),commands(step(wf,'lint'))
        print('WORKFLOW test:',test); print('WORKFLOW lint:',lint)
        self.assertEqual([c for c in test if 'tools/' in c],['python3 tools/check.py --part test 2>&1 | tee "$RUNNER_TEMP/check-test.log"'])
        self.assertIn('grep -qx \'KESTREL TEST PART PASS\' "$RUNNER_TEMP/check-test.log"',test)
        self.assertEqual([c for c in lint if 'tools/' in c],['python3 tools/check.py --part lint 2>&1 | tee "$RUNNER_TEMP/check.log"'])
        self.assertIn('grep -qx \'KESTREL BASELINE PASS\' "$RUNNER_TEMP/check.log"',lint)
        for name in ('install','build','deps','e2e'):
            block=step(wf,name)
            self.assertNotIn('check.py',block,name); self.assertNotIn('engine_tests',block,name); self.assertNotIn('tools/test_',block,name)

# A stand-in for every tools/*.py check.py runs: logs its argv and prints one JSON that satisfies every report check.
STUB='''import json,os,sys
open(os.environ['C109_LOG'],'a',encoding='utf-8').write(json.dumps(['py']+sys.argv)+'\\n')
print(json.dumps({'ok':True,'provider_requests':0,'icons':27,'files':[1,2,3,4,5],'frames':272,'tasks':[1,2,3,4,5],
    'frames_checked':272,'outputs':[1,2,3,4,5,6],'metadata':'res://stub.anim.json','heroes':['a','b','c','d'],
    'mobs':[1,2,3,4,5,6,7,8,9],'props':{'bg':1,'ui':1,'proj':1,'fx':1},'font':{'ok':True}}))
'''
FAKE_GODOT='''#!%s
import json,os,sys
open(os.environ['C109_LOG'],'a',encoding='utf-8').write(json.dumps(['godot']+sys.argv[1:])+'\\n')
print('4.8.stable.fake\\nASSET_PACK failures=0\\nEXPORT_PACK failures=0\\nSTUB failures=0')
'''
ENGINE_TESTS='''def run_all(engine,run):
    print('ENGINE_TESTS 1 found in game/tests: stub',flush=True)
    run(engine,'--headless','--path','game','--script','res://tests/stub.gd',expected='STUB failures=0')
'''
EXPORT_ANDROID='''def preflight(ns): return {'missing':['stub']}
'''

class Run(unittest.TestCase):
    """check.py itself, in a scratch copy with stub tools and a fake Godot."""
    @classmethod
    def setUpClass(cls):
        cls.tmp=Path(tempfile.mkdtemp(prefix='kestrel-c109-'))
        s=cls.root=cls.tmp/'repo'
        (s/'tools').mkdir(parents=True)
        shutil.copy(root/CHECK,s/CHECK)
        names={re.search(r"'tools/(\w+)\.py'",c).group(1) for _,c in check_calls((root/CHECK).read_text(encoding='utf-8')) if "'tools/" in c}
        for n in names: (s/'tools'/(n+'.py')).write_text(STUB,encoding='utf-8')
        (s/'tools'/'engine_tests.py').write_text(ENGINE_TESTS,encoding='utf-8')
        (s/'tools'/'export_android.py').write_text(EXPORT_ANDROID,encoding='utf-8')
        g=s/'game'
        (g/'tests').mkdir(parents=True); (g/'data').mkdir()
        shutil.copy(root/'game'/'project.godot',g/'project.godot')
        shutil.copy(root/'game'/'tests'/'export_pack_probe.gd',g/'tests')
        for f in (root/'game'/'data').glob('*.json'): shutil.copy(f,g/'data')
        ui=json.loads((root/'game'/'data'/'ui.json').read_text(encoding='utf-8'))
        for font in (ui['font_file'],ui['font_fallback_file']):
            for r in (font,font.rsplit('/',1)[0]+'/OFL.txt'):
                src=root/'game'/r.removeprefix('res://'); dst=g/r.removeprefix('res://')
                dst.parent.mkdir(parents=True,exist_ok=True); shutil.copy(src,dst)
        cls.godot=cls.tmp/'godot'
        cls.godot.write_text(FAKE_GODOT%sys.executable,encoding='utf-8'); cls.godot.chmod(0o755)
        cls.runs={part:cls.check(part) for part in ('all','test','lint')}
        cls.runs['remote-bare']=cls.check('all',name='remote-bare',env={'GITHUB_ACTIONS':'true','GITHUB_WORKFLOW':'Cardigan check'})
        cls.runs['other-ci']=cls.check('all',name='other-ci',env={'GITHUB_ACTIONS':'true','GITHUB_WORKFLOW':'Some other workflow'})
    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.tmp,ignore_errors=True)
    @classmethod
    def check(cls,part,name=None,env=None):
        """(exit code, output, [logged call]) of one check.py run; scratch paths in the calls made the same.
        The GitHub variables of the run this test is in are dropped (env adds them back where wanted)."""
        name=name or part
        log=cls.tmp/('calls-%s.log'%name)
        base={k:v for k,v in os.environ.items() if not k.startswith('GITHUB_')}
        env=dict(base,GODOT_BIN=str(cls.godot),C109_LOG=str(log),ANDROID_HOME='',ANDROID_SDK_ROOT='',**(env or {}))
        cp=subprocess.run([sys.executable,CHECK]+([] if part=='all' else ['--part',part]),cwd=cls.root,env=env,
                          stdout=subprocess.PIPE,stderr=subprocess.STDOUT,encoding='utf-8',errors='replace',timeout=120)
        calls=[]
        for line in (log.read_text(encoding='utf-8').splitlines() if log.exists() else []):
            argv=json.loads(line)
            calls.append(' '.join(re.sub(r'.*/kestrel-check-[^/]+','<work>',a) for a in argv))
        print('CHECK %s exit=%d calls=%d first=%r last=%r'%(name,cp.returncode,len(calls),cp.stdout.splitlines()[:1],cp.stdout.strip().splitlines()[-1:]))
        return cp.returncode,cp.stdout,calls

    def test_all_parts_pass(self):
        for part,(code,out,calls) in self.runs.items():
            with self.subTest(part):
                self.assertEqual(code,0,out[-3000:])
                self.assertEqual(out.strip().splitlines()[-1],'KESTREL TEST PART PASS' if part=='test' else 'KESTREL BASELINE PASS')
                self.assertEqual(out.splitlines()[0].split()[:2],['CHECK_PART',{'remote-bare':'lint','other-ci':'all'}.get(part,part)])

    def test_parts_split_the_full_run(self):
        full,test,lint=(collections.Counter(self.runs[p][2]) for p in ('all','test','lint'))
        both=test&lint
        print('CALLS all=%d test=%d lint=%d in both: %s'%(sum(full.values()),sum(test.values()),sum(lint.values()),dict(both)))
        self.assertEqual(dict(both),{'godot --version':1})
        self.assertEqual(test+lint-both,full)
        self.assertTrue(all(n==1 for c,n in full.items() if not c.startswith('godot ')),full)   # each Python check runs once
        self.assertIn('py tools/verify.py',test); self.assertIn('py tools/test_engine_tests.py',test)
        self.assertIn('py tools/test_pixellab.py',lint)
        self.assertTrue(any('--export-pack' in c for c in lint)); self.assertFalse(any('--export-pack' in c for c in test))
        self.assertTrue(any('res://tests/stub.gd' in c for c in test)); self.assertFalse(any('res://tests/stub.gd' in c for c in lint))

    def test_bare_call_in_the_remote_workflow(self):
        self.assertEqual(self.runs['remote-bare'][2],self.runs['lint'][2])
        self.assertIn("bare call in the remote 'Cardigan check' workflow",self.runs['remote-bare'][1].splitlines()[0])
        self.assertEqual(self.runs['other-ci'][2],self.runs['all'][2])
        # main's lint step (before KES-C-109) ran a bare check.py after a test step that ran the test part:
        # together they still run each check once.
        joined=collections.Counter(self.runs['test'][2])+collections.Counter(self.runs['remote-bare'][2])
        self.assertEqual(joined-collections.Counter({'godot --version':1}),collections.Counter(self.runs['all'][2]))

    def test_engine_list_once(self):
        for part,n in (('all',1),('test',1),('lint',0)):
            self.assertEqual(len(re.findall(r'(?m)^ENGINE_TESTS \d+ found','\n'.join(self.runs[part][1].splitlines()))),n,part)
        joined=self.runs['test'][1]+self.runs['lint'][1]
        self.assertEqual(len(re.findall(r'(?m)^ENGINE_TESTS \d+ found',joined)),1)

    def test_bad_argument(self):
        for argv in (['--part'],['--part','e2e'],['lint'],['--part','test','--part','lint']):
            with self.subTest(argv):
                cp=subprocess.run([sys.executable,CHECK]+argv,cwd=self.root,env=dict(os.environ,C109_LOG=str(self.tmp/'bad.log')),
                                  stdout=subprocess.PIPE,stderr=subprocess.STDOUT,encoding='utf-8',timeout=30)
                self.assertNotEqual(cp.returncode,0); self.assertIn('--part lint',cp.stdout)
                self.assertFalse((self.tmp/'bad.log').exists())

if __name__=='__main__':
    unittest.main(verbosity=2)
