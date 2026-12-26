"""KES-C-81: the engine (Godot) test list, found in game/tests instead of written out by hand.

tools/check.py runs run_all() below (KES-C-109: in its test part, which is the remote check's test
step, .github/workflows/cardigan-check.yml; the lint step does not run them again). Adding a test is
adding its file; nothing else.

Every top-level game/tests/*.gd is put in exactly one class, in this order:
  1. tool by name: the stem ends in _shots, _writer or _sheet (screenshot evidence tools,
     child-process writers of the kill tests, CPU sprite / glyph sheets). Not run.
  2. tool by marker: a line `# engine-tests: skip <reason>` in the file. Not run. For other
     scripts that are not tests (they take arguments, need a display, write reports...).
  3. SEPARATE: run by tools/check.py itself with their own arguments or log check. Not in the list.
  4. TOOLS: older scripts that are not tests and whose name fits no rule above. Not run.
  5. test: everything else. It must `extends SceneTree`, print exactly one literal token
     "<TOKEN> failures=" that no other test prints, and its header comment must not call it a
     tool (NOT_A_TEST). It passes when its output holds `<TOKEN> failures=0` and no `ERROR:`.
A file that is in none of 1-4 and is not a valid test stops the check (a test that would be
skipped without anyone noticing). Sub-folders (lib/, fixtures/, replays/) are never scanned.

KES-C-110: the tests run JOBS at a time (env KESTREL_ENGINE_JOBS, the same switch for tools/check.py
locally and the remote check; unset = this machine's CPU count). Each test then gets its own empty
user data folder (XDG_DATA_HOME / XDG_CONFIG_HOME / XDG_CACHE_HOME, HOME on macOS, APPDATA on
Windows), which a probe (tests/lib/user_dir_probe.gd) confirms first, so no two tests share user://.
Each test's output is printed whole when it ends; a failure is named (ENGINE_TEST_FAIL <test>: <why>)
and the run goes on, then stops with every failed test listed. SERIAL tests (timing) run after the
others, alone. KESTREL_ENGINE_JOBS=1 is the run from before: one by one in order, no own folders,
stopping at the first failure.

Run: python3 tools/engine_tests.py list   # the classes as JSON, no Godot needed
     python3 tools/engine_tests.py run    # every test, then tour_record (GODOT_BIN or godot on PATH)
"""
import concurrent.futures,json,os,re,shutil,subprocess,sys,tempfile,time
from pathlib import Path
root=Path(__file__).resolve().parents[1]
TESTS='game/tests'
LIMIT=90   # seconds per engine test, the timeout of run() here and in tools/check.py
SLOW=0.8   # KES-C-83: tests over this share of LIMIT are named after the run
TOOL_SUFFIXES=('_shots','_writer','_sheet')
MARKER=re.compile(r'^\s*#\s*engine-tests:\s*skip\b(.*)$',re.M)
TOKEN=re.compile(r'"([A-Z][A-Z0-9_]*) failures=')
# Words the header comment of a tool script uses (KES-C-37 on: "evidence tool (not in check.py)").
NOT_A_TEST=('not in check.py','not part of check.py','evidence tool','report tool')
SEPARATE={
    'asset_pack_smoke':'needs a packed .anim.json argument; tools/check.py runs it once per synth / installed pack',
    'export_pack_probe':'runs from an empty scratch project against an exported .pck; tools/check.py drives it',
    'tour_record':'run last by run_all(), its log must also pass tools/record_tour.py parse_log',
}
TOOLS={
    'c50_feel':'evidence tool: hit-feel close-ups and a clip on a display (--sheet / --clip)',
    'c57_device':'device harness (extends Node), shown on Android, not a --script test',
    'c60_runs':'report tool: numbers for docs/plans/C-60.md',
    'font_sheet':'evidence tool: glyph sheet PNG (needs an output path)',
}

# KES-C-110: run after the parallel ones, with no other test running (they measure wall-clock time).
SERIAL={
    'c32_perf':'measures frame and tick times and fails on a stalled frame (C32_PERF frame_ms)',
}
JOBS_ENV='KESTREL_ENGINE_JOBS'
PROBE='res://tests/lib/user_dir_probe.gd'   # prints USER_DIR_PROBE <OS.get_user_data_dir()>

def classify(path):
    """('test', token) | ('tool' | 'separate', reason) | ('error', why) for one game/tests/*.gd."""
    stem=path.stem
    if stem.endswith(TOOL_SUFFIXES): return 'tool','name ends in '+next(s for s in TOOL_SUFFIXES if stem.endswith(s))
    text=path.read_text(encoding='utf-8')
    m=MARKER.search(text)
    if m: return 'tool','marker: '+(m.group(1).strip() or 'engine-tests: skip')
    if stem in SEPARATE: return 'separate',SEPARATE[stem]
    if stem in TOOLS: return 'tool',TOOLS[stem]
    first=next((l.strip() for l in text.splitlines() if l.strip()),'')
    if first!='extends SceneTree': return 'error','first line is %r, a test must extends SceneTree'%first
    header=' '.join(l.lstrip('#').strip() for l in text.splitlines()[1:40] if l.startswith('#')).lower()
    said=[w for w in NOT_A_TEST if w in header]
    if said: return 'error','header says %r: add `# engine-tests: skip <reason>` if it is not a test'%said[0]
    tokens=sorted(set(TOKEN.findall(text)))
    if len(tokens)!=1: return 'error','needs exactly one literal "<TOKEN> failures=" print, found %s'%(tokens or 'none')
    return 'test',tokens[0]

def discover(tests_dir=None):
    """{'tests': [(stem, token)...] sorted by stem, 'tool': {stem: reason}, 'separate': {...}, 'error': {...}}."""
    d=Path(tests_dir) if tests_dir else root/TESTS
    out={'tests':[],'tool':{},'separate':{},'error':{}}
    for p in sorted(d.glob('*.gd')):
        kind,value=classify(p)
        if kind=='test': out['tests'].append((p.stem,value))
        else: out[kind][p.stem]=value
    tokens=[t for _,t in out['tests']]
    for stem,t in out['tests']:
        if tokens.count(t)>1: out['error'][stem]='token %s is printed by more than one test'%t
    for stem in sorted(set(SEPARATE)-set(out['separate'])):
        out['error'][stem]='SEPARATE names %s.gd but there is no such file (or it is marked as a tool)'%stem
    return out

def tests(tests_dir=None):
    """The (stem, token) list, or SystemExit naming every file that is neither a test nor excluded."""
    found=discover(tests_dir)
    if found['error']:
        raise SystemExit('ENGINE_TESTS %s has scripts that are neither tests nor excluded (tools/engine_tests.py):\n'%TESTS+
                         '\n'.join('  %s.gd: %s'%kv for kv in sorted(found['error'].items())))
    return found['tests']

def timed(run,engine,stem,token,took):
    """run() one script and print its wall time against LIMIT (KES-C-83), kept in took. The line
    is printed when the script fails or times out too, so the log names the test that did."""
    t=time.monotonic()
    ok=False
    try:
        out=run(engine,'--headless','--path','game','--script','res://tests/%s.gd'%stem,expected=token+' failures=0')
        ok=True
    finally:
        took[stem]=time.monotonic()-t
        print('ENGINE_TEST_TIME %s %.1fs of %ds (%.0f%%)%s'%(stem,took[stem],LIMIT,100*took[stem]/LIMIT,'' if ok else ' FAILED'),flush=True)
    return out

def jobs():
    """How many engine tests run at a time: KESTREL_ENGINE_JOBS, or the CPUs this process may use."""
    v=os.getenv(JOBS_ENV,'').strip()
    if not v:
        count=getattr(os,'process_cpu_count',None) or getattr(os,'cpu_count')
        return max(1,count() or 1)
    if not v.isdigit() or int(v)<1: raise SystemExit('%s=%r: give a whole number of tests at a time, 1 or more'%(JOBS_ENV,v))
    return int(v)

def run_all(engine,run):
    """Run every discovered test, then tour_record with its recorder log check. run is tools/check.py run()."""
    found=tests()
    print('ENGINE_TESTS %d found in %s: %s'%(len(found),TESTS,' '.join(s for s,_ in found)),flush=True)
    n=jobs()
    if n>1: return run_parallel(engine,found,n)
    print('ENGINE_TESTS jobs=1 (%s): one by one, stopping at the first failure'%JOBS_ENV,flush=True)
    took={}
    for stem,token in found:
        timed(run,engine,stem,token,took)
    # KES-C-28: the recorded tour, headless (flow only); its output must satisfy the recorder's log check.
    sys.path.insert(0,str(root/'tools'))
    import record_tour
    tour=record_tour.parse_log(timed(run,engine,'tour_record','TOUR_RECORD',took))
    print('TOUR_LOG recorder check OK runs=%d'%len(tour['runs']))
    report_slow(took)
    print('ENGINE_TESTS all %d passed, and tour_record'%len(found),flush=True)

def report_slow(took):
    slow=sorted((s for s in took if took[s]>SLOW*LIMIT),key=lambda s:-took[s])
    print('ENGINE_TESTS slow (over %d%% of %ds): %s'%(100*SLOW,LIMIT,' '.join('%s=%.1fs'%(s,took[s]) for s in slow) or 'none'))

def user_env(folder):
    """The environment of one engine test whose user:// (and Godot's config and cache) is under folder."""
    dirs={'XDG_DATA_HOME':'data','XDG_CONFIG_HOME':'config','XDG_CACHE_HOME':'cache'}
    if sys.platform=='darwin': dirs['HOME']='home'   # Godot: $HOME/Library/Application Support
    if sys.platform=='win32': dirs.update(APPDATA='appdata',LOCALAPPDATA='appdata')
    env=dict(os.environ)
    for var,sub in dirs.items():
        (folder/sub).mkdir(parents=True,exist_ok=True)
        env[var]=str(folder/sub)
    return env

def failure(code,out,expected=None,forbid=None):
    """Why one run failed, by the checks of run() below and tools/check.py run(); None if it passed."""
    if code: return 'exit code %s'%code
    if 'SCRIPT ERROR:' in out: return 'SCRIPT ERROR: in its output'
    if 'ERROR:' in out: return 'ERROR: in its output'
    if expected and expected not in out: return 'no %r in its output'%expected
    if forbid and forbid in out: return '%r in its output'%forbid
    return None

def run_one(engine,stem,token,folder):
    """(stem, argv, output, seconds, why it failed or None) of one test in its own user data folder."""
    argv=(engine,'--headless','--path','game','--script','res://tests/%s.gd'%stem)
    t=time.monotonic()
    try:
        cp=subprocess.run(argv,cwd=root,env=user_env(folder),stdout=subprocess.PIPE,stderr=subprocess.STDOUT,
                          encoding='utf-8',errors='replace',timeout=LIMIT)
        out,why=cp.stdout,failure(cp.returncode,cp.stdout,expected=token+' failures=0')
    except subprocess.TimeoutExpired as e:
        out=e.stdout.decode('utf-8','replace') if isinstance(e.stdout,bytes) else (e.stdout or '')
        why='timed out after %ds'%LIMIT
    return stem,argv,out,time.monotonic()-t,why

def probe_user_dir(engine,folder):
    """Stop unless Godot puts user:// under the folder user_env() gives it (else tests would share one)."""
    cp=subprocess.run((engine,'--headless','--path','game','--script',PROBE),cwd=root,env=user_env(folder),
                      stdout=subprocess.PIPE,stderr=subprocess.STDOUT,encoding='utf-8',errors='replace',timeout=LIMIT)
    m=re.search(r'(?m)^USER_DIR_PROBE (.+)$',cp.stdout)
    got=Path(m.group(1).strip()).resolve() if m else None
    if failure(cp.returncode,cp.stdout) or not got or not got.is_relative_to(folder.resolve()):
        print(cp.stdout)
        raise SystemExit('ENGINE_TESTS user data is not under %s here (%s): run with %s=1'%(folder,got,JOBS_ENV))
    print('ENGINE_TESTS user data per test, e.g. %s'%got,flush=True)

def run_parallel(engine,found,n):
    """KES-C-110: every test and tour_record n at a time, then SERIAL alone; each in its own user data folder."""
    serial=[(s,t) for s,t in found if s in SERIAL]
    # tour_record is one of the longest (about a minute here): started first, it does not run alone at the end.
    pool=[('tour_record','TOUR_RECORD')]+[(s,t) for s,t in found if s not in SERIAL]
    print('ENGINE_TESTS jobs=%d (%s): %d tests %d at a time, then alone: %s'%(n,JOBS_ENV,len(pool),n,' '.join(s for s,_ in serial) or 'none'),flush=True)
    users=Path(tempfile.mkdtemp(prefix='kestrel-engine-users-'))
    took,failed,outputs={},{},{}
    def done(stem,argv,out,secs,why):
        took[stem]=secs; outputs[stem]=out
        print('>',*argv,flush=True)
        print(out)
        print('ENGINE_TEST_TIME %s %.1fs of %ds (%.0f%%)%s'%(stem,secs,LIMIT,100*secs/LIMIT,'' if why is None else ' FAILED'),flush=True)
        if why is not None:
            failed[stem]=why
            print('ENGINE_TEST_FAIL %s: %s'%(stem,why),flush=True)
    try:
        probe_user_dir(engine,users/'_probe')
        with concurrent.futures.ThreadPoolExecutor(max_workers=n) as ex:
            futures=[ex.submit(run_one,engine,s,t,users/s) for s,t in pool]
            for f in concurrent.futures.as_completed(futures): done(*f.result())
        for s,t in serial: done(*run_one(engine,s,t,users/s))
        if 'tour_record' not in failed:
            # KES-C-28: the recorded tour, headless (flow only); its output must satisfy the recorder's log check.
            sys.path.insert(0,str(root/'tools'))
            import record_tour
            try:
                tour=record_tour.parse_log(outputs['tour_record'])
                print('TOUR_LOG recorder check OK runs=%d'%len(tour['runs']))
            except SystemExit as e:
                failed['tour_record']='recorder log check: %s'%e.code
                print('ENGINE_TEST_FAIL tour_record: %s'%failed['tour_record'],flush=True)
        report_slow(took)
        if failed:
            print('ENGINE_TESTS FAILED %d of %d: %s (user data kept in %s)'%(len(failed),len(pool)+len(serial),
                  ' '.join('%s (%s)'%kv for kv in sorted(failed.items())),users),flush=True)
            raise SystemExit(1)
        print('ENGINE_TESTS all %d passed, and tour_record (%d at a time)'%(len(found),n),flush=True)
    finally:
        if not failed: shutil.rmtree(users,ignore_errors=True)

def run(*argv,expected=None,forbid=None):
    """Same checks as tools/check.py run(): exit code, ERROR: lines, the expected token."""
    print('>',*argv,flush=True)
    cp=subprocess.run(argv,cwd=root,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,encoding='utf-8',errors='replace',timeout=LIMIT)
    print(cp.stdout)
    if cp.returncode or 'SCRIPT ERROR:' in cp.stdout or 'ERROR:' in cp.stdout or (expected and expected not in cp.stdout) or (forbid and forbid in cp.stdout):
        raise SystemExit(cp.returncode or 1)
    return cp.stdout

if __name__=='__main__':
    cmd=sys.argv[1] if len(sys.argv)==2 else ''
    if cmd=='list':
        found=discover()
        print(json.dumps({'tests':[{'script':'res://tests/%s.gd'%s,'expected':t+' failures=0'} for s,t in found['tests']],
                          'separate':found['separate'],'tool':found['tool'],'error':found['error']},ensure_ascii=False,indent=1))
        sys.exit(1 if found['error'] else 0)
    if cmd=='run':
        engine=os.getenv('GODOT_BIN') or shutil.which('godot') or shutil.which('godot4')
        if not engine: sys.exit('Godot missing, set GODOT_BIN to its executable. Engine tests not run.')
        run_all(engine,run)
        sys.exit(0)
    sys.exit(__doc__)
