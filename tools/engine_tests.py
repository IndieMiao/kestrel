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

Run: python3 tools/engine_tests.py list   # the classes as JSON, no Godot needed
     python3 tools/engine_tests.py run    # every test, then tour_record (GODOT_BIN or godot on PATH)
"""
import json,os,re,shutil,subprocess,sys,time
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

def run_all(engine,run):
    """Run every discovered test, then tour_record with its recorder log check. run is tools/check.py run()."""
    found=tests()
    print('ENGINE_TESTS %d found in %s: %s'%(len(found),TESTS,' '.join(s for s,_ in found)),flush=True)
    took={}
    for stem,token in found:
        timed(run,engine,stem,token,took)
    # KES-C-28: the recorded tour, headless (flow only); its output must satisfy the recorder's log check.
    sys.path.insert(0,str(root/'tools'))
    import record_tour
    tour=record_tour.parse_log(timed(run,engine,'tour_record','TOUR_RECORD',took))
    print('TOUR_LOG recorder check OK runs=%d'%len(tour['runs']))
    slow=sorted((s for s in took if took[s]>SLOW*LIMIT),key=lambda s:-took[s])
    print('ENGINE_TESTS slow (over %d%% of %ds): %s'%(100*SLOW,LIMIT,' '.join('%s=%.1fs'%(s,took[s]) for s in slow) or 'none'))
    print('ENGINE_TESTS all %d passed, and tour_record'%len(found),flush=True)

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
