"""KES-C-81: engine tests are found in game/tests (tools/engine_tests.py), no list to edit.

  - the real game/tests: every script is a test or excluded by a named rule, none is in error;
    every test of the old hand-written lists (tools/check.py and the remote test step before
    KES-C-81) is still found with the same token; the tools are not;
  - each rule on a scratch folder: name suffixes, the skip marker, SEPARATE / TOOLS, and the
    errors (not SceneTree, no token, two tokens, a token shared by two tests, a header that says
    "evidence tool", a missing SEPARATE file); sub-folders are not scanned;
  - tools/check.py and the remote check name no single engine test and both call engine_tests;
  - failures still fail: with a fake Godot, a test printing failures=1, no token, ERROR: or SCRIPT
    ERROR:, or exiting non-zero stops both tools/check.py's own run() and `engine_tests.py run`
    (KES-C-109: the remote test step runs check.py --part test) at that test with a non-zero exit; with every test passing both reach
    tour_record and its recorder log check;
  - KES-C-110, side by side (KESTREL_ENGINE_JOBS>1, fake Godot): the same tests run as one by one;
    up to JOBS at a time and more than one at once; SERIAL (c32_perf) only after all others ended;
    each test in its own user data folder (XDG_DATA_HOME), checked by the probe first, and a probe
    that answers with a shared folder stops the run; a failure does not stop the others, it is named
    (ENGINE_TEST_FAIL) and listed at the end with a non-zero exit; bad KESTREL_ENGINE_JOBS values stop;
  - the merge host: two cards each add one test file onto the same base, merged with `git merge`
    and `git merge-tree --write-tree`: no conflict, and the merged tree finds both tests while
    check.py and the workflow stay byte for byte the base. The old way (each card appends a line
    after the same line of the workflow) is shown to conflict.
No Godot needed. Every git command and its output are printed.

Run: python3 tools/test_engine_tests.py
"""
import contextlib,io,json,os,re,shutil,subprocess,sys,tempfile,unittest
from pathlib import Path
root=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(root/'tools'))
import engine_tests
ENV={k:v for k,v in os.environ.items() if not k.startswith('GIT_')}
ENV.update(GIT_CONFIG_NOSYSTEM='1',GIT_CONFIG_GLOBAL=os.devnull,LC_ALL='C',LANG='C',LANGUAGE='C',
           GIT_AUTHOR_NAME='sim',GIT_AUTHOR_EMAIL='sim@localhost',GIT_COMMITTER_NAME='sim',GIT_COMMITTER_EMAIL='sim@localhost')
WORKFLOW='.github/workflows/cardigan-check.yml'
# tools/check.py before KES-C-81 (main 1fb84c8, with KES-C-70): the 41 tests of its list, then tour_record.
OLD_CHECK_PY=[('smoke','SQUAD_LAB'),('input_smoke','INPUT_LAB'),('k02_follow','K02_FOLLOW'),('k02_replay','K02_REPLAY'),('k03_battle','K03_BATTLE'),('k03_runs','K03_RUNS'),('k03b_ui','K03B_UI'),('k03b_autoplay','K03B_AUTOPLAY'),('k05_battle','K05_BATTLE'),('k05_runs','K05_RUNS'),
    ('k04_default','K04_DEFAULT'),('k04_skills','K04_SKILLS'),('k04_hits','K04_HITS'),('k04_team','K04_TEAM'),('k03d_av','K03D_AV'),
    ('k05b_battle','K05B_BATTLE'),('k05b_runs','K05B_RUNS'),('k08_sprites','K08_SPRITES'),('k08_pixel','K08_PIXEL'),
    ('k06a_save','K06A_SAVE'),('k07_tavern','K07_TAVERN'),('k07b_recruit','K07B_RECRUIT'),('k06b_growth','K06B_GROWTH'),('k06c_merge','K06C_MERGE'),('c30_field','C30_FIELD'),('c31_boss','C31_BOSS'),
    ('talent_tree','TALENT_TREE'),('c32_upgrades','C32_UPGRADES'),('c32_perf','C32_PERF'),('c39_balance','C39_BALANCE'),('c45_pace','C45_PACE'),('c47_slots','C47_SLOTS'),('c59_heroes','C59_HEROES'),('c60_gear','C60_GEAR'),('c61_stars','C61_STARS'),('c62_hero_page','C62_HERO_PAGE'),('c70_transition','C70_TRANSITION'),('c52_ui','C52_UI'),('c57_text_fit','C57_TEXT_FIT'),('c50_impact','C50_IMPACT'),('c65_feedback','C65_FEEDBACK')]
# The remote test step before KES-C-81 (godot_run lines): a subset of the above, then tour_record.
OLD_WORKFLOW=['smoke','input_smoke','k02_follow','k02_replay','k03_battle','k03_runs','k03b_ui','k03b_autoplay','k05_battle','k05_runs','k03d_av',
    'k05b_battle','k05b_runs','k08_sprites','k06a_save','k07_tavern','k07b_recruit','k06b_growth','talent_tree','c30_field','c31_boss','c32_upgrades',
    'c32_perf','c39_balance','c45_pace','c47_slots','c59_heroes','c60_gear','c61_stars','c62_hero_page','c70_transition','c52_ui','c57_text_fit']
# Scripts that are not tests (evidence tools, writers, harnesses, report tools) or are run separately.
NOT_TESTS={'asset_pack_smoke','export_pack_probe','tour_record','c50_feel','c57_device','c60_runs','font_sheet',
    'k06a_writer','k06b_writer','k06c_writer','talent_writer','k08_sheet',
    'c37_shots','c45_shots','c47_shots','c48_shots','c51_shots','c52_shots','c57_shots','c59_shots','c60_shots','c61_shots','c62_shots','c65_shots','c70_shots'}

def git(cwd,*args,check=True,show=True):
    cp=subprocess.run(['git',*args],cwd=cwd,env=ENV,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,encoding='utf-8',errors='replace')
    print('$ git',' '.join(args),'  # rc=%d in %s'%(cp.returncode,Path(cwd).name))
    if show and cp.stdout.strip(): print('  '+cp.stdout.rstrip().replace('\n','\n  '))
    if check and cp.returncode: raise AssertionError('git %s failed rc=%d'%(' '.join(args),cp.returncode))
    return cp

def git_version():
    out=subprocess.run(['git','version'],env=ENV,stdout=subprocess.PIPE,encoding='utf-8').stdout
    return tuple(int(x) for x in re.search(r'(\d+)\.(\d+)',out).groups())

def test_script(token,header='# a scratch test'):
    return 'extends SceneTree\n%s\n\nfunc _initialize():\n\tprint("%s failures=%%d" %% 0)\n\tquit(0)\n'%(header,token)

def test_step(text):
    """The run block of the workflow's test step."""
    m=re.search(r'\n      - name: test\n        run: \|\n(.*?)\n      - name: ',text,re.S)
    assert m,'no test step in '+WORKFLOW
    return m.group(1)

class RealTree(unittest.TestCase):
    def test_every_script_classified(self):
        found=engine_tests.discover()
        print('ENGINE_TESTS found=%d separate=%d tool=%d error=%d'%(len(found['tests']),len(found['separate']),len(found['tool']),len(found['error'])))
        self.assertEqual(found['error'],{})
        stems=[s for s,_ in found['tests']]
        self.assertEqual(stems,sorted(stems))
        self.assertEqual(set(found['separate']),set(engine_tests.SEPARATE))
        on_disk={p.stem for p in (root/engine_tests.TESTS).glob('*.gd')}
        self.assertEqual(set(stems)|set(found['separate'])|set(found['tool']),on_disk)
        self.assertEqual(engine_tests.tests(),found['tests'])

    def test_old_lists_kept(self):
        found=dict(engine_tests.tests())
        for stem,token in OLD_CHECK_PY:
            self.assertEqual(found.get(stem),token,stem)
        self.assertLessEqual(set(OLD_WORKFLOW),set(found))
        new=sorted(set(found)-{s for s,_ in OLD_CHECK_PY})
        print('OLD_LISTS check.py %d kept, remote test step %d kept (+%d it lacked), found beyond the old check.py list: %s'%(
            len(OLD_CHECK_PY),len(OLD_WORKFLOW),len(OLD_CHECK_PY)-len(OLD_WORKFLOW),new or '-'))

    def test_tools_not_collected(self):
        found=engine_tests.discover()
        stems={s for s,_ in found['tests']}
        self.assertEqual(stems&NOT_TESTS,set())
        for stem in NOT_TESTS:
            self.assertIn(stem,set(found['tool'])|set(found['separate']),stem)
        # Every script that reads its own arguments and is a test runs fine without them (it is in the old list).
        for p in sorted((root/engine_tests.TESTS).glob('*.gd')):
            if p.stem in stems and 'get_cmdline_user_args' in p.read_text(encoding='utf-8'):
                self.assertIn(p.stem,dict(OLD_CHECK_PY),p.name+' reads arguments and is new: check it runs without them')

    def test_check_py_and_workflow_name_no_test(self):
        check=(root/'tools'/'check.py').read_text(encoding='utf-8')
        self.assertIn('engine_tests.run_all(engine,run)',check)
        # The limit run_all reports each test's time against is check.py's own timeout too.
        self.assertIn('timeout=%d)'%engine_tests.LIMIT,check)
        # Only the SEPARATE scripts are named (export_pack_probe as res://export_pack_probe.gd in its scratch project).
        self.assertEqual(sorted(set(re.findall(r'res://(?:tests/)?(\w+)\.gd',check))),['asset_pack_smoke','export_pack_probe'])
        self.assertNotIn('K02_FOLLOW',check)
        step=test_step((root/WORKFLOW).read_text(encoding='utf-8'))
        # KES-C-109: the test step runs check.py's test part, which calls run_all (tools/test_check_parts.py).
        self.assertIn('python3 tools/check.py --part test',step)
        self.assertNotIn('res://tests/',step); self.assertNotIn('failures=0',step); self.assertNotIn('godot_run',step)

class Rules(unittest.TestCase):
    def setUp(self):
        self.dir=Path(tempfile.mkdtemp(prefix='kestrel-c81-rules-'))
        for stem in engine_tests.SEPARATE: self.put(stem,test_script(stem.upper()))
    def tearDown(self):
        shutil.rmtree(self.dir,ignore_errors=True)
    def put(self,stem,text,sub=None):
        d=self.dir/sub if sub else self.dir
        d.mkdir(parents=True,exist_ok=True)
        (d/(stem+'.gd')).write_text(text,encoding='utf-8')

    def test_good_and_excluded(self):
        self.put('c901_alpha',test_script('C901_ALPHA'))
        self.put('c900_zulu',test_script('C900_ZULU'))
        self.put('c901_shots',test_script('C901_SHOTS','# evidence tool (not in check.py)'))
        self.put('c901_writer','extends SceneTree\n# helper for the kill test\n')
        self.put('c901_sheet',test_script('C901_SHEET'))
        self.put('c901_clip',test_script('C901_CLIP','# makes a clip\n# engine-tests: skip needs --clip <dir> and a display'))
        self.put('c57_device','extends Node\n')   # TOOLS by name
        self.put('helper',test_script('HELPER'),sub='lib')   # sub-folders are not scanned
        found=engine_tests.discover(self.dir)
        print('RULES',found)
        self.assertEqual(found['error'],{})
        self.assertEqual(found['tests'],[('c900_zulu','C900_ZULU'),('c901_alpha','C901_ALPHA')])
        self.assertEqual(found['tool'],{'c57_device':engine_tests.TOOLS['c57_device'],'c901_clip':'marker: needs --clip <dir> and a display',
                                        'c901_sheet':'name ends in _sheet','c901_shots':'name ends in _shots','c901_writer':'name ends in _writer'})
        self.assertEqual(set(found['separate']),set(engine_tests.SEPARATE))

    def test_errors_stop_the_check(self):
        self.put('c902_node','extends Node\nfunc _ready():\n\tprint("C902_NODE failures=0")\n')
        self.put('c902_none','extends SceneTree\nfunc _initialize():\n\tprint("done")\n')
        self.put('c902_two',test_script('C902_TWO')+'\tprint("C902_TOO failures=0")\n')
        self.put('c902_same_a',test_script('C902_SAME'))
        self.put('c902_same_b',test_script('C902_SAME'))
        self.put('c902_clip',test_script('C902_CLIP','# KES-C-902 evidence tool (not in check.py): a clip'))
        (self.dir/'tour_record.gd').unlink()
        found=engine_tests.discover(self.dir)
        print('ERRORS',found['error'])
        self.assertEqual(sorted(found['error']),['c902_clip','c902_node','c902_none','c902_same_a','c902_same_b','c902_two','tour_record'])
        self.assertIn('extends SceneTree',found['error']['c902_node'])
        self.assertIn('none',found['error']['c902_none'])
        self.assertIn("['C902_TOO', 'C902_TWO']",found['error']['c902_two'])
        self.assertIn('more than one test',found['error']['c902_same_b'])
        self.assertIn('engine-tests: skip',found['error']['c902_clip'])
        with self.assertRaises(SystemExit) as cm: engine_tests.tests(self.dir)
        for stem in found['error']: self.assertIn(stem+'.gd',str(cm.exception.code))

FAKE_GODOT='''#!%s
# Fake Godot for KES-C-81: prints "<TOKEN> failures=0" for the test it is given (token read from the
# file), except for FAKE_TARGET, where FAKE_MODE picks the failure. tour_record gets no tour log.
# KES-C-110: answers the user data probe, and logs [stem, start, end, XDG_DATA_HOME] to FAKE_LOG.
import json,os,re,sys,time
script=sys.argv[sys.argv.index('--script')+1].removeprefix('res://')
if script=='tests/lib/user_dir_probe.gd':
    print('USER_DIR_PROBE '+(os.environ.get('FAKE_PROBE_DIR') or os.path.join(os.environ['XDG_DATA_HOME'],'godot','app_userdata','Kestrel')))
    sys.exit(0)
start=time.time()
time.sleep(float(os.environ.get('FAKE_SLEEP','0')))
if os.environ.get('FAKE_LOG'):
    with open(os.environ['FAKE_LOG'],'a',encoding='utf-8') as f:
        f.write(json.dumps([os.path.basename(script)[:-3],start,time.time(),os.environ.get('XDG_DATA_HOME')])+'\\n')
text=open(os.path.join('game',script),encoding='utf-8').read()
token=re.search(r'"([A-Z][A-Z0-9_]*) failures=',text).group(1)
mode=os.environ['FAKE_MODE'] if script=='tests/%%s.gd'%%os.environ['FAKE_TARGET'] else 'ok'
if mode!='no_token': print(token+' failures='+('1' if mode=='failures' else '0'))
if mode=='error': print('ERROR: 1 resources still in use at exit')
if mode=='script_error': print('SCRIPT ERROR: Parse Error: x')
sys.exit(3 if mode=='exit' else 0)
'''

def check_py_run():
    """tools/check.py's own run(), lifted out of the script (running check.py would run every check)."""
    import ast
    src=(root/'tools'/'check.py').read_text(encoding='utf-8')
    fn=next(n for n in ast.parse(src).body if isinstance(n,ast.FunctionDef) and n.name=='run')
    ns={'subprocess':subprocess,'root':root}
    exec(compile(ast.Module(body=[fn],type_ignores=[]),'tools/check.py','exec'),ns)
    return ns['run']

class FailuresStillFail(unittest.TestCase):
    """A test that fails, prints no token, prints ERROR: or exits non-zero stops both runners at that test."""
    TARGET='k03_battle'   # in the middle of the sorted list: the tests before it pass with the fake
    @classmethod
    def setUpClass(cls):
        cls.tmp=Path(tempfile.mkdtemp(prefix='kestrel-c81-fake-'))
        cls.fake=cls.tmp/'godot'
        cls.fake.write_text(FAKE_GODOT%sys.executable,encoding='utf-8'); cls.fake.chmod(0o755)
    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.tmp,ignore_errors=True)
    def runners(self):
        yield 'tools/check.py run()',check_py_run()
        yield 'tools/engine_tests.py run',None
    def outcome(self,mode,runner,**extra):
        """(exit code or message, last script run) of run_all with the fake engine, one test at a time
        (KES-C-110: KESTREL_ENGINE_JOBS=1, the run from before) unless extra sets it."""
        env=dict(os.environ,FAKE_MODE=mode,FAKE_TARGET=self.TARGET)
        env[engine_tests.JOBS_ENV]='1'
        env.update(extra)
        if runner is None:   # python3 tools/engine_tests.py run with GODOT_BIN set
            cp=subprocess.run([sys.executable,'tools/engine_tests.py','run'],cwd=root,env=dict(env,GODOT_BIN=str(self.fake)),
                              stdout=subprocess.PIPE,stderr=subprocess.STDOUT,encoding='utf-8')
            out,code=cp.stdout,cp.returncode
        else:
            buf=io.StringIO(); old=dict(os.environ); os.environ.update(env)
            try:
                with contextlib.redirect_stdout(buf): engine_tests.run_all(str(self.fake),runner)
                code=0
            except SystemExit as e: code=e.code
            finally: os.environ.clear(); os.environ.update(old)
            out=buf.getvalue()
        last=(re.findall(r'^> .* --script res://tests/(\w+)\.gd',out,re.M) or [None])[-1]
        return code,last,out

    def test_each_failure_fails(self):
        for mode in ('failures','no_token','error','script_error','exit'):
            for name,runner in self.runners():
                with self.subTest(mode=mode,runner=name):
                    code,last,out=self.outcome(mode,runner)
                    print('FAKE %-12s %-45s exit=%r stopped at %s'%(mode,name,code,last))
                    self.assertNotIn(code,(0,None)); self.assertEqual(last,self.TARGET)
                    # KES-C-83: the failed test is named with its time; the ones before it passed.
                    self.assertRegex(out,r'(?m)^ENGINE_TEST_TIME %s [\d.]+s of %ds \(\d+%%\) FAILED$'%(self.TARGET,engine_tests.LIMIT))
                    self.assertNotRegex(out,r'(?m)^ENGINE_TEST_TIME (?!%s ).* FAILED$'%self.TARGET)

    def test_control_reaches_the_tour_log_check(self):
        # With every test passing, both runners get to tour_record, whose fake output fails the recorder log check.
        for name,runner in self.runners():
            with self.subTest(runner=name):
                code,last,out=self.outcome('ok',runner)
                print('FAKE %-12s %-45s exit=%r stopped at %s'%('ok',name,code,last))
                self.assertEqual(last,'tour_record'); self.assertNotIn(code,(0,None))
                self.assertEqual(len(re.findall(r'^\w+ failures=0$',out,re.M)),len(engine_tests.tests())+1)
                self.assertIn('unexpected stage runs',str(code)+out)
                self.assertEqual(len(re.findall(r'(?m)^ENGINE_TEST_TIME \w+ [\d.]+s of \d+s \(\d+%\)$',out)),len(engine_tests.tests())+1)   # each test and tour_record timed

class SideBySide(FailuresStillFail):
    """KES-C-110: KESTREL_ENGINE_JOBS>1 with the fake Godot."""
    JOBS=3
    def side(self,mode,**extra):
        log=self.tmp/('log-%s-%d.jsonl'%(mode,len(os.listdir(self.tmp))))
        # The user data folders (kept after a failure) go under this test's scratch folder, removed with it.
        old,tempfile.tempdir=tempfile.tempdir,str(self.tmp)
        try:
            code,last,out=self.outcome(mode,None if extra.pop('cli',False) else check_py_run(),FAKE_LOG=str(log),TMPDIR=str(self.tmp),
                                       **{engine_tests.JOBS_ENV:str(self.JOBS)},**extra)
        finally: tempfile.tempdir=old
        rows=[json.loads(l) for l in log.read_text(encoding='utf-8').splitlines()] if log.exists() else []
        return code,out,rows

    def test_same_tests_as_one_by_one(self):
        _,_,one=self.outcome('ok',check_py_run())
        code,out,rows=self.side('ok')
        timed=lambda o:sorted(re.findall(r'(?m)^ENGINE_TEST_TIME (\w+) ',o))
        print('SIDE ok exit=%r tests=%d one-by-one=%d'%(code,len(timed(out)),len(timed(one))))
        self.assertEqual(timed(out),timed(one))
        self.assertEqual(sorted(r[0] for r in rows),sorted([s for s,_ in engine_tests.tests()]+['tour_record']))
        self.assertIn('ENGINE_TESTS jobs=%d (KESTREL_ENGINE_JOBS)'%self.JOBS,out)
        self.assertIn('ENGINE_TESTS jobs=1 (KESTREL_ENGINE_JOBS)',one)
        # Both stop at the recorder log check of the fake tour_record, after every test passed.
        self.assertIn('unexpected stage runs',str(code)+out)
        self.assertEqual(len(re.findall(r'^\w+ failures=0$',out,re.M)),len(engine_tests.tests())+1)

    def test_at_most_jobs_and_serial_alone(self):
        code,out,rows=self.side('ok',FAKE_SLEEP='0.05')   # each fake test lasts long enough to overlap
        events=sorted([(r[1],1) for r in rows]+[(r[2],-1) for r in rows])
        now=peak=0
        for _,d in events: now+=d; peak=max(peak,now)
        print('SIDE peak=%d of jobs=%d serial=%s'%(peak,self.JOBS,sorted(engine_tests.SERIAL)))
        self.assertGreater(peak,1); self.assertLessEqual(peak,self.JOBS)
        self.assertIn('tour_record',[r[0] for r in sorted(rows,key=lambda r:r[1])[:self.JOBS]],'tour_record starts first')
        self.assertIn('c32_perf',engine_tests.SERIAL)
        self.assertLessEqual(set(engine_tests.SERIAL),{s for s,_ in engine_tests.tests()})
        for stem in engine_tests.SERIAL:
            mine=next(r for r in rows if r[0]==stem)
            others=[r for r in rows if r[0]!=stem]
            self.assertGreaterEqual(mine[1],max(r[2] for r in others),stem+' starts after every other test ended')

    def test_own_user_folder(self):
        code,out,rows=self.side('ok')
        folders=[r[3] for r in rows]
        self.assertEqual(len(set(folders)),len(rows)); self.assertNotIn(None,folders)
        self.assertNotIn(os.environ.get('XDG_DATA_HOME'),folders)
        self.assertTrue(all(Path(f).parent.name==r[0] for f,r in zip(folders,rows)),folders[:3])
        self.assertRegex(out,r'(?m)^ENGINE_TESTS user data per test, e\.g\. .*_probe/data/godot/app_userdata/Kestrel$')

    def test_shared_folder_stops(self):
        code,out,rows=self.side('ok',FAKE_PROBE_DIR=str(Path.home()/'.local/share/godot/app_userdata/Kestrel'))
        print('SIDE probe outside: exit=%r'%code)
        self.assertIn('ENGINE_TESTS user data is not under',str(code)); self.assertIn('KESTREL_ENGINE_JOBS=1',str(code))
        self.assertEqual(rows,[])

    def test_each_failure_fails(self):
        for mode in ('failures','no_token','error','script_error','exit'):
            for cli in ((False,True) if mode=='exit' else (False,)):   # python3 tools/engine_tests.py run once
                with self.subTest(mode=mode,cli=cli):
                    code,out,rows=self.side(mode,cli=cli)
                    print('SIDE %-12s cli=%s exit=%r tests run=%d'%(mode,cli,code,len(rows)))
                    self.assertNotIn(code,(0,None))
                    # The others still run, the failed one is named, then listed at the end.
                    self.assertEqual(len(rows),len(engine_tests.tests())+1)
                    self.assertRegex(out,r'(?m)^ENGINE_TEST_TIME %s [\d.]+s of %ds \(\d+%%\) FAILED$'%(self.TARGET,engine_tests.LIMIT))
                    self.assertNotRegex(out,r'(?m)^ENGINE_TEST_TIME (?!%s ).* FAILED$'%self.TARGET)
                    self.assertRegex(out,r'(?m)^ENGINE_TEST_FAIL %s: .+$'%self.TARGET)
                    # The fake tour_record has no tour log: its recorder check fails too, and is listed.
                    self.assertRegex(out,r'(?m)^ENGINE_TESTS FAILED 2 of %d: %s \(.+\) tour_record \(recorder log check: unexpected stage runs'%(
                        len(engine_tests.tests())+1,self.TARGET))

    def test_control_reaches_the_tour_log_check(self): pass   # test_same_tests_as_one_by_one

    def test_jobs_values(self):
        old=os.environ.get(engine_tests.JOBS_ENV)
        try:
            for v,want in (('1',1),('4',4),(' 2 ',2)):
                os.environ[engine_tests.JOBS_ENV]=v; self.assertEqual(engine_tests.jobs(),want)
            os.environ[engine_tests.JOBS_ENV]=''; self.assertGreaterEqual(engine_tests.jobs(),1)
            for v in ('0','-1','x','2.5'):
                os.environ[engine_tests.JOBS_ENV]=v
                with self.assertRaises(SystemExit) as cm: engine_tests.jobs()
                self.assertIn(engine_tests.JOBS_ENV,str(cm.exception.code))
        finally:
            if old is None: os.environ.pop(engine_tests.JOBS_ENV,None)
            else: os.environ[engine_tests.JOBS_ENV]=old

class ParallelMerge(unittest.TestCase):
    """Two cards add a test each onto the same main; the merge host merges A, then B onto it."""
    @classmethod
    def setUpClass(cls):
        if git_version()<(2,38): raise unittest.SkipTest('git merge-tree --write-tree needs git 2.38+')
        cls.tmp=Path(tempfile.mkdtemp(prefix='kestrel-c81-'))
        cls.repo=r=cls.tmp/'repo'
        git(cls.tmp,'init','-q','-b','main',str(r))
        files=['tools/check.py','tools/engine_tests.py',WORKFLOW]+[p.relative_to(root).as_posix() for p in sorted((root/engine_tests.TESTS).glob('*.gd'))]
        for f in files:
            (r/f).parent.mkdir(parents=True,exist_ok=True); shutil.copy(root/f,r/f)
        git(r,'add','-A'); git(r,'commit','-qm','base')
        cls.base={f:(r/f).read_bytes() for f in ('tools/check.py','tools/engine_tests.py',WORKFLOW)}
        cls.branch('card-a',{'game/tests/c901_alpha.gd':test_script('C901_ALPHA','# KES-C-901 scratch test')})
        cls.branch('card-b',{'game/tests/c902_beta.gd':test_script('C902_BETA','# KES-C-902 scratch test')})
        # The way before KES-C-81: each card adds its line right after the same line of the remote test step.
        wf=(r/WORKFLOW).read_text(encoding='utf-8')
        anchor='          python3 tools/check.py --part test 2>&1 | tee "$RUNNER_TEMP/check-test.log"\n'
        assert anchor in wf
        line="          godot_run '%s failures=0' --headless --path game --script res://tests/%s.gd\n"
        cls.branch('old-a',{WORKFLOW:wf.replace(anchor,anchor+line%('C901_ALPHA','c901_alpha'))})
        cls.branch('old-b',{WORKFLOW:wf.replace(anchor,anchor+line%('C902_BETA','c902_beta'))})
    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.tmp,ignore_errors=True)
    @classmethod
    def branch(cls,name,files):
        r=cls.repo
        git(r,'checkout','-q','-b',name,'main')
        for f,text in files.items(): (r/f).write_text(text,encoding='utf-8')
        git(r,'add','-A'); git(r,'commit','-qm',name); git(r,'checkout','-q','main')

    def merged(self,first,second,how):
        """Merge first into main (fast-forward), then second onto it; (conflicted paths, worktree of the result)."""
        wt=self.tmp/('wt-%s-%s'%(how,second))
        git(self.repo,'worktree','add','-q','--detach',str(wt),first)
        self.addCleanup(git,self.repo,'worktree','remove','--force',str(wt))
        if how=='merge':
            cp=git(wt,'merge','--no-edit',second,check=False)
            conflicted=set(git(wt,'diff','--name-only','--diff-filter=U').stdout.split())
        else:
            cp=git(wt,'merge-tree','--write-tree','--name-only','--no-messages',first,second,check=False)
            self.assertIn(cp.returncode,(0,1))
            out=cp.stdout.split('\n'); conflicted={l for l in out[1:] if l}
            if not cp.returncode: git(wt,'read-tree','-u','--reset',out[0])   # check the merged tree out
        self.assertEqual(bool(cp.returncode),bool(conflicted))
        return conflicted,wt

    def test_two_new_tests_merge_clean(self):
        for how in ('merge','merge-tree'):
            with self.subTest(how):
                print('-- git',how,': card-b onto card-a')
                conflicted,wt=self.merged('card-a','card-b',how)
                self.assertEqual(conflicted,set())
                for f,data in self.base.items(): self.assertEqual((wt/f).read_bytes(),data,f)
                found=dict(engine_tests.tests(wt/engine_tests.TESTS))
                self.assertEqual(found.get('c901_alpha'),'C901_ALPHA'); self.assertEqual(found.get('c902_beta'),'C902_BETA')
                self.assertEqual(set(found)-{'c901_alpha','c902_beta'},{s for s,_ in engine_tests.tests()})
                print('  merged tree finds %d tests, both new ones in'%len(found))

    def test_old_way_conflicts(self):
        for how in ('merge','merge-tree'):
            with self.subTest(how):
                print('-- git',how,': old-b onto old-a (both add a line after the same workflow line)')
                conflicted,wt=self.merged('old-a','old-b',how)
                self.assertEqual(conflicted,{WORKFLOW})
                if how=='merge': git(wt,'merge','--abort')

if __name__=='__main__':
    print('git',subprocess.run(['git','version'],env=ENV,stdout=subprocess.PIPE,encoding='utf-8').stdout.strip())
    unittest.main(verbosity=2)
