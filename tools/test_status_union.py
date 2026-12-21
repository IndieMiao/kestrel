"""KES-C-56: STATUS.md merges with git's built-in union driver (.gitattributes), nothing else does.

Builds a throwaway repo from the real .gitattributes, STATUS.md and README.md, then simulates
the merge host: two cards each append a different row to the STATUS.md table and are merged
with `git merge` and with `git merge-tree --write-tree`. Both rows must survive without a
conflict, while a same-line change to another file must still conflict. Also pins the known
union hazard (two cards editing the same existing row keep both versions, no conflict) and
prints how merge-tree behaves where no checkout carries .gitattributes (bare repository).
Every git command and its output are printed (run with -v to see the test names too).

Run: python3 tools/test_status_union.py
"""
import os,re,shutil,subprocess,sys,tempfile,unittest
from pathlib import Path
root=Path(__file__).resolve().parents[1]
ENV={k:v for k,v in os.environ.items() if not k.startswith('GIT_')}
ENV.update(GIT_CONFIG_NOSYSTEM='1',GIT_CONFIG_GLOBAL=os.devnull,LC_ALL='C',LANG='C',LANGUAGE='C',
           GIT_AUTHOR_NAME='sim',GIT_AUTHOR_EMAIL='sim@localhost',GIT_COMMITTER_NAME='sim',GIT_COMMITTER_EMAIL='sim@localhost')
ROW_A='| 已交付待审（C-901） | 模拟卡 A：记录见 docs/plans/C-901.md。 |'
ROW_B='| 已交付待审（C-902） | 模拟卡 B：记录见 docs/plans/C-902.md。 |'
MARK='<<<<<<<'

def git(cwd,*args,check=True,show=True):
    cp=subprocess.run(['git',*args],cwd=cwd,env=ENV,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,encoding='utf-8',errors='replace')
    print('$ git',' '.join(args),'  # rc=%d in %s'%(cp.returncode,Path(cwd).name))
    if show and cp.stdout.strip(): print('  '+cp.stdout.rstrip().replace('\n','\n  '))
    if check and cp.returncode: raise AssertionError('git %s failed rc=%d'%(' '.join(args),cp.returncode))
    return cp

def git_version():
    out=subprocess.run(['git','version'],env=ENV,stdout=subprocess.PIPE,encoding='utf-8').stdout
    return tuple(int(x) for x in re.search(r'(\d+)\.(\d+)',out).groups())

def append_row(text,row):
    """Insert row where cards put theirs: after the last 已交付待审 row of the first table (else at its end)."""
    lines=text.split('\n')
    table=[i for i,l in enumerate(lines) if l.startswith('|')]
    assert table,'STATUS.md has no table'
    first=table[0]; end=first
    while end+1<len(lines) and lines[end+1].startswith('|'): end+=1
    done=[i for i in range(first,end+1) if lines[i].startswith('| 已交付待审')]
    at=(done[-1] if done else end)+1
    return '\n'.join(lines[:at]+[row]+lines[at:])

class StatusUnion(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if git_version()<(2,38): raise unittest.SkipTest('git merge-tree --write-tree needs git 2.38+')
        cls.tmp=Path(tempfile.mkdtemp(prefix='kestrel-c56-'))
        cls.repo=r=cls.tmp/'repo'
        git(cls.tmp,'init','-q','-b','main',str(r))
        for f in ('.gitattributes','STATUS.md','README.md'): shutil.copy(root/f,r/f)
        cls.status=(r/'STATUS.md').read_text(encoding='utf-8')
        cls.readme=(r/'README.md').read_text(encoding='utf-8')
        git(r,'add','-A'); git(r,'commit','-qm','base')
        old=next(l for l in cls.status.split('\n') if l.startswith('| ') and not l.startswith('| 状态') and not l.startswith('|---'))
        cls.old_row=old
        first=cls.readme.split('\n',1)[0]
        cls.branch('status-a',STATUS=append_row(cls.status,ROW_A))
        cls.branch('status-b',STATUS=append_row(cls.status,ROW_B))
        cls.branch('mixed-a',STATUS=append_row(cls.status,ROW_A),README=cls.readme.replace(first,first+'（A 改）',1))
        cls.branch('mixed-b',STATUS=append_row(cls.status,ROW_B),README=cls.readme.replace(first,first+'（B 改）',1))
        cls.branch('edit-a',STATUS=cls.status.replace(old,old[:-2]+'（A 改） |',1))
        cls.branch('edit-b',STATUS=cls.status.replace(old,old[:-2]+'（B 改） |',1))
        cls.bare=cls.tmp/'bare.git'
        git(cls.tmp,'clone','-q','--bare',str(r),str(cls.bare))
    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.tmp,ignore_errors=True)
    @classmethod
    def branch(cls,name,STATUS=None,README=None):
        r=cls.repo
        git(r,'checkout','-q','-b',name,'main')
        if STATUS is not None: (r/'STATUS.md').write_text(STATUS,encoding='utf-8')
        if README is not None: (r/'README.md').write_text(README,encoding='utf-8')
        git(r,'commit','-qam',name); git(r,'checkout','-q','main')

    # Each merge returns (conflicted paths, merged STATUS.md text). ours plays main after the first
    # card merged, theirs the second card; the base checkout is ours, as on the merge host.
    def via_merge(self,ours,theirs):
        wt=self.tmp/('wt-merge-'+theirs)
        git(self.repo,'worktree','add','-q','--detach',str(wt),ours)
        try:
            cp=git(wt,'merge','--no-edit',theirs,check=False)
            conflicted=set(git(wt,'diff','--name-only','--diff-filter=U').stdout.split())
            self.assertEqual(bool(cp.returncode),bool(conflicted))
            text=(wt/'STATUS.md').read_text(encoding='utf-8')
            if cp.returncode: git(wt,'merge','--abort')
            return conflicted,text
        finally:
            git(self.repo,'worktree','remove','--force',str(wt))
    def via_merge_tree(self,ours,theirs,where=None,pre=()):
        wt=where or self.tmp/('wt-tree-'+theirs)
        if where is None: git(self.repo,'worktree','add','-q','--detach',str(wt),ours)
        try:
            cp=git(wt,*pre,'merge-tree','--write-tree','--name-only','--no-messages',ours,theirs,check=False)
            self.assertIn(cp.returncode,(0,1))
            out=cp.stdout.split('\n')
            conflicted={l for l in out[1:] if l}
            self.assertEqual(bool(cp.returncode),bool(conflicted))
            text=git(wt,'cat-file','-p',out[0]+':STATUS.md',show=False).stdout
            return conflicted,text
        finally:
            if where is None: git(self.repo,'worktree','remove','--force',str(wt))
    def modes(self):
        yield 'git merge',self.via_merge
        yield 'git merge-tree --write-tree',self.via_merge_tree

    def assert_both_rows(self,text):
        lines=text.split('\n')
        rows=[l for l in lines if l in (ROW_A,ROW_B)]
        print('  merged STATUS.md: conflict markers=%d, appended rows in order: %s'%(text.count(MARK),' / '.join(r[2:15] for r in rows)))
        self.assertNotIn(MARK,text)
        self.assertEqual(text.count(ROW_A),1); self.assertEqual(text.count(ROW_B),1)
        self.assertEqual(text.replace(ROW_A+'\n','').replace(ROW_B+'\n',''),self.status)  # nothing else moved
        self.assertEqual(lines.index(ROW_B),lines.index(ROW_A)+1)  # side by side where both cards put them

    def test_gitattributes_only_status(self):
        rules=[l.split() for l in (root/'.gitattributes').read_text(encoding='utf-8').splitlines() if l.strip() and not l.lstrip().startswith('#')]
        self.assertEqual(rules,[['/STATUS.md','merge=union']])
        out=git(self.repo,'check-attr','merge','--','STATUS.md','README.md','docs/STATUS.md','docs/plans/C-56.md','game/data/ui.json').stdout
        self.assertEqual(out.splitlines(),['STATUS.md: merge: union','README.md: merge: unspecified','docs/STATUS.md: merge: unspecified',
                                           'docs/plans/C-56.md: merge: unspecified','game/data/ui.json: merge: unspecified'])

    def test_appended_rows_both_kept(self):
        for name,merge in self.modes():
            with self.subTest(name):
                print('--',name,': status-b onto status-a')
                conflicted,text=merge('status-a','status-b')
                self.assertEqual(conflicted,set())
                self.assert_both_rows(text)

    def test_other_files_still_conflict(self):
        for name,merge in self.modes():
            with self.subTest(name):
                print('--',name,': mixed-b onto mixed-a (README.md first line changed on both)')
                conflicted,text=merge('mixed-a','mixed-b')
                self.assertEqual(conflicted,{'README.md'})
                self.assert_both_rows(text)

    def test_same_row_edit_keeps_both_versions(self):
        # Known union hazard: editing the same existing row on two branches gives no conflict and both versions.
        for name,merge in self.modes():
            with self.subTest(name):
                print('--',name,': edit-b onto edit-a (same existing row changed on both)')
                conflicted,text=merge('edit-a','edit-b')
                self.assertEqual(conflicted,set())
                self.assertNotIn(MARK,text); self.assertNotIn(self.old_row+'\n',text)
                self.assertIn(self.old_row[:-2]+'（A 改） |',text); self.assertIn(self.old_row[:-2]+'（B 改） |',text)

    def test_without_checkout(self):
        # A bare repository has no checkout to read .gitattributes from; git does not read them from the
        # merged trees by default, so the outcome there is printed, not asserted (it changed across git versions).
        print('-- bare repository, no attribute source')
        conflicted,_=self.via_merge_tree('status-a','status-b',where=self.bare)
        print('BARE_MERGE_TREE git=%d.%d conflicted=%s'%(git_version()+(sorted(conflicted) or '-',)))
        if git_version()<(2,40): self.skipTest('git --attr-source needs git 2.40+')
        print('-- bare repository, git --attr-source=status-a (attributes from the base tree)')
        conflicted,text=self.via_merge_tree('status-a','status-b',where=self.bare,pre=('--attr-source=status-a',))
        self.assertEqual(conflicted,set())
        self.assert_both_rows(text)

if __name__=='__main__':
    print('git',subprocess.run(['git','version'],env=ENV,stdout=subprocess.PIPE,encoding='utf-8').stdout.strip())
    unittest.main(verbosity=2)
