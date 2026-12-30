"""Offline design checks. Do not use this test oracle as a live reward service."""
import hashlib, json, re, sys, unittest
from pathlib import Path
from math import isclose
base=Path(__file__).resolve().parents[1]
def read(name):
    return json.loads((base/'game'/'data'/(name+'.json')).read_text(encoding='utf-8'))
t=read('tavern')
roster=read('roster')
# KES-C-74: stage play order from battle.json chapters (chapter after chapter).
def battle_map(f):
    # KES-C-89: the battle's follow config (follow.json with its battle_map over it; the squad lab keeps follow.json).
    out=dict(f); out.update({k:v for k,v in f.get('battle_map',{}).items() if k!='note'}); return out

# KES-C-97: enemy attacks live in the skill table (abilities.json) and buff table (buffs.json); a
# battle.json unit lists its rows (slots in priority order, basic, trial, aftershock) and a boss
# kit maps its moves to rows (skills), its roar (on_phase) and its haste timer (passives). The
# K03-KES-C-90 battle checks below read them back under their old field names through these views.
def ref_id(r):
    return r['id'] if isinstance(r,dict) else r
def unit_view(u,ab,bf):
    out={k:v for k,v in u.items() if k not in ('slots','basic','trial','aftershock')}
    rows=[ab[ref_id(r)] for r in u['slots']]
    main=rows[-1]
    out.update(hit=main.get('base',0),reach=main['range'],cd=main['cooldown'],tell=main['windup'],shape=main.get('shape',main.get('effect')))
    if main.get('shape')=='circle': out['radius']=main['radius']
    elif main.get('shape')=='line': out.update(length=main['length'],width=main['width'],charge_speed=main['displace']['speed'])
    else: out['radius']=main['radius']     # KES-C-131 the shaman's ward: no hit, a radius round itself
    for r in rows[:-1]:
        if r.get('tell_flag')=='volley':
            out['volley']={'every':r['cast_if']['nth']['every'],'tell':r['windup'],'radius':r['radius'],'hit':r['base'],
                'back_interrupt':r.get('interrupt')=='back'}
    if 'basic' in u:
        ba=ab[u['basic']]
        out['basic']={'kind':'physical' if ba['school']=='physical' else 'magic','range':ba['range'],'hit':ba['base'],'cd':ba['cooldown'],'windup':ba['windup']}
        if ba['delivery']=='projectile': out['basic']['speed']=ba['speed']
    if 'trial' in u:
        t=ab[u['trial']]; fail=ab[t['on_timeout']]
        add=lambda buff,i:[e for e in bf[buff]['effects'] if e['type']=='stat' and e['stat']=='dmg_taken'][0]['add']
        guard,down=t['applies'][0]['buff'],t['on_break'][0]['buff']
        out['trial']={'first':t['cast_if']['nth']['first'],'every':t['cast_if']['nth']['every'],'sec':t['duration'],'taken':1+add(guard,0),
            'rivets':t['rivets'],'rivet_radius':t['rivet_radius'],'rivet_hold':t['rivet_hold'],'stun_sec':bf[down]['duration'],
            'stun_taken':1+add(down,0),'fail_tell':fail['windup'],'fail_hit':fail['base']}
    if 'aftershock' in u:
        a=ab[u['aftershock']['ability']]
        out['aftershock']={'below':u['aftershock']['below'],'tell':a['windup'],'ratio':a['ratio']}
    return out
def kit_view(k,ab,bf):
    out=dict(k)
    out['roar_sec']=ab[k['on_phase']]['windup']
    tm=k['passives'][0]; t=ab[ref_id(tm)]; e=bf[t['applies'][0]['buff']]['effects'][0]
    out['haste']={'start_sec':t['start_sec'],'every_sec':t['every_sec'],'step':-e['add'],
        'floor':e['floor']+e.get('floor_per_level',0)*(tm.get('level',1)-1)}
    sk={}
    for sid,ref in k['skills'].items():
        r=ab[ref_id(ref)]; v={'tell':r['windup']}
        if 'base' in r: v['hit']=r['base']
        if r.get('base_from')=='parent': v['ratio']=r['ratio']
        if r['shape']=='circle': v['radius']=r['radius']
        if r['shape']=='line': v.update(lines=r.get('count',1),spread_deg=r.get('spread_deg',0),length=r['length'],width=r['width'])
        if 'summon' in r: v['unit']=r['summon']['unit']
        for x in ('safe_sets','safe_radius'):
            if x in r: v[x]=r[x]
        sk[sid]=v
    out['skills']=sk
    out['phases']=[dict(ph,skills={sid:{('tell' if f=='windup' else f):val for f,val in o.items()} for sid,o in ph['skills'].items()})
        if 'skills' in ph else ph for ph in k['phases']]
    return out
def battle_view():
    b=read('battle'); ab=read('abilities')['abilities']; bf=read('buffs')['buffs']
    b['units']={uid:unit_view(u,ab,bf) for uid,u in b['units'].items()}
    b['boss_kits']={kid:kit_view(k,ab,bf) for kid,k in b['boss_kits'].items()}
    return b

def stage_order(b):
    return [i for c in b.get('chapters',[{'stages':[x['id'] for x in b['stages']]}]) for i in c['stages']]
# KES-C-74: the stage select's laid-out areas (stage rows, chapter tabs).
def map_rects(L):
    return [L['map_stages'],L['map_chapters']]
# KES-C-74: rows of a chapter of n stages as battle_flow.map_node_rect lays them out (1st lowest).
def stage_rects(L,n):
    x,y,w,hh=L['map_stages']
    gap=L['map_stage_gap']
    h=min(L['map_stage_h'],(hh-gap*(n-1))/max(1,n))
    return [[x,y+hh-(k+1)*h-k*gap,w,h] for k in range(n)]
# KES-C-74: one tab per chapter across map_chapters (battle_flow.chapter_model).
def chapter_rects(L,n):
    x,y,w,h=L['map_chapters']
    gap=L['map_chapter_gap']
    tw=(w-gap*(n-1))/max(1,n)
    return [[x+i*(tw+gap),y,tw,h] for i in range(n)]
def pick(counts,roll):
    """Input is integer in [0,9999]. counts = (consecutive SR, consecutive non-UR)."""
    a,b=counts
    assert 0<=roll<10000
    u=t['odds_bp']['UR']
    if b>=t['max_gap']['UR']-1 or roll<u:
        return 'UR',(0,0)
    if a>=t['max_gap']['SSR_plus']-1 or roll<u+t['odds_bp']['SSR']:
        return 'SSR',(0,b+1)
    return 'SR',(a+1,b+1)
def multi(state,rolls):
    replies=[]
    for r in rolls:
        tier,state=pick(state,r)
        replies.append(tier)
    return replies,state
def grant(star,shards,univ):
    if not star:return 1,shards,univ
    if star==5:return star,shards,univ+t['max_star_universal']
    shards+=t['duplicate']
    cost=t['rank_up_cost'][star-1]
    return (star+1,shards-cost,univ) if shards>=cost else (star,shards,univ)
REC_FIXTURE=base/'game'/'tests'/'fixtures'/'rec_reference.json'
def rec_reference():
    """K07 cases the GDScript tavern must reproduce (game/tests/k07_tavern.gd)."""
    import random
    rng=random.Random(20261220)
    states=[(0,0),(8,48),(9,49),(0,48),(9,16),(0,2),(8,8),(9,0),(0,49),(3,47)]
    states+=[(rng.randrange(10),rng.randrange(50)) for _ in range(30)]
    rolls=[0,199,200,1999,2000,9999]
    picks=[]
    for st in states:
        for r in rolls+[rng.randrange(10000) for _ in range(4)]:
            tier,after=pick(st,r)
            picks.append({'state':list(st),'roll':r,'tier':tier,'after':list(after)})
    batches=[]
    for st,rs in [((0,0),[9999]*50),((8,48),[9999]*10),((0,0),[199]+[9999]*9)]:
        tiers,after=multi(st,rs)
        batches.append({'state':list(st),'rolls':rs,'tiers':tiers,'after':list(after)})
    for _ in range(12):
        st=(rng.randrange(10),rng.randrange(50))
        rs=[rng.randrange(10000) for _ in range(rng.choice([1,10,10,37,120]))]
        tiers,after=multi(st,rs)
        batches.append({'state':list(st),'rolls':rs,'tiers':tiers,'after':list(after)})
    grants=[]
    h=(0,0,0)
    for _ in range(14):
        h=grant(*h)
        grants.append(list(h))
    return {'note':'generated by python3 tools/verify.py --write-rec; do not edit','picks':picks,'batches':batches,'grants':grants}
class Validation(unittest.TestCase):
    def test_roster(self):
        ids={h['id'] for h in roster}
        self.assertEqual(len(ids),len(roster))
        self.assertEqual([sum(h['tier']==q for h in roster) for q in ['SR','SSR','UR']],[6,3,3])
        self.assertEqual({h['id'] for h in roster if h['tier']=='UR'},set(sum([x['UR'] for x in t['pools'].values()],[])))
        f=read('follow')
        self.assertTrue(set(f['heroes'])<=ids)
        self.assertTrue({h['faction'] for h in roster}<=set(read('team')['factions']))
    def test_follow(self):
        f=read('follow')
        self.assertEqual(f['tick_hz'],60)
        self.assertTrue(0<f['return_at']<f['radius']<f['leash'])
        self.assertTrue(f['separation_radius']>0 and 0<f['separation_max_step']<=f['separation_radius'])
        self.assertTrue(0<=f['lock_extra']<f['leash']-f['radius'] and 0<f['lock_grace_sec']<=1)
        self.assertTrue(0<f['edge_margin']<f['center_margin'] and f['slot_settle']>0 and f['goal_line_min']>=0)
        # KES-C-89 battle map: the rally centre reaches the side and bottom edges (as far as hero
        # feet go); at the top it stops where the heroes stop, within return_at of them, so a
        # returning hero can always end its return.
        bm=battle_map(f)
        self.assertEqual(set(f['battle_map']),{'note','screen_origin_y','world_size','hero_margin'})
        side,top,bottom=bm['hero_margin']
        self.assertTrue(bm['edge_margin']<=side<bm['world_size'][0]/4 and bm['edge_margin']<=top<bm['world_size'][1]/4 and bm['edge_margin']<=bottom<bm['world_size'][1]/4)
        self.assertEqual(bm['world_size'][0],f['world_size'][0])
        self.assertGreaterEqual(bm['world_size'][1],f['world_size'][1],'the battle map only grows')
        self.assertTrue(top<f['start'][1]<bm['world_size'][1]-bottom,'start inside')
        self.assertEqual([s['id'] for s in f['slots']],['lead','left','right'])
        offsets=[tuple(s['offset']) for s in f['slots']]
        self.assertEqual(len(set(offsets)),3)
        for a in range(3):
            for b in range(a+1,3):
                d=((offsets[a][0]-offsets[b][0])**2+(offsets[a][1]-offsets[b][1])**2)**.5
                self.assertGreaterEqual(d,f['separation_radius'],'slots overlap separation radius')
        for hid,s in f['heroes'].items():
            self.assertTrue(s['speed']>0 and s['range']>0 and s['damage']>0,hid)
            self.assertTrue(0<s['windup']<s['cd'],hid)
            self.assertIsInstance(s['melee'],bool)
            self.assertNotIn('offset',s,'positions belong to slots, not heroes')
        # docs/03 M2 four-hero table: speed / range / damage / interval.
        table={'bruno':(410,80,24,0.55),'penny':(370,218,15,0.80),'nick':(380,205,13,0.60),'astra':(400,165,18,0.70)}
        self.assertEqual(set(f['heroes']),set(table))
        for hid,(spd,rng,dmg,cd) in table.items():
            h=f['heroes'][hid]
            self.assertEqual((h['speed'],h['range'],h['damage']),(spd,rng,dmg),hid)
            self.assertTrue(isclose(h['cd'],cd),hid)
        team=f['team']
        ids=[team['lead']]+team['aids']
        self.assertEqual(ids,['bruno','penny','nick'],'default lineup Bruno lead, Penny left, Nick right')
        self.assertLessEqual(len(team['aids']),2)
        lab=f['lab']
        self.assertTrue(lab['mob_count']>0 and 0<lab['wave_size']<=lab['mob_count'] and lab['mob_hp']>0)
        self.assertTrue(lab['mob_hold']<f['radius'],'lab mobs must stop inside the engage circle')
    def test_stages(self):
        b=read('battle')
        p=read('progression')
        self.assertEqual((len(b['stages']),len(p['gear'])),(5,7))
        # KES-C-30 field stages: static enemies kept at a density, kill or boss goal; KES-C-39
        # five stages. KES-C-66: no stage has a time limit any more (a run never ends on time);
        # the time star stays as a bonus target.
        self.assertEqual([x['id'] for x in b['stages']],['pine_01','pine_02','pine_03','pine_04','pine_05'])
        self.assertTrue(all('limit' not in x for x in b['stages']),'no stage time limit')
        # KES-C-101: the time star keeps each stage's old ratio to the scripted 走位 average (docs/plans/C-101.md).
        self.assertEqual([x['star_time'] for x in b['stages']],[66,55,88,58,93])
        # KES-C-59: one HP bar per hero (no shared pool), every selectable hero has one; revive
        # (rally point next to a downed hero) with its time, HP ratio, count and radius.
        self.assertNotIn('team_hp',b); self.assertNotIn('team_hp_by_heroes',b)
        hh=b['hero_hp']
        self.assertTrue(set(read('follow')['heroes'])<=set(hh) and all(isinstance(v,int) and 50<=v<=400 for v in hh.values()),'hero_hp')
        self.assertTrue(hh['bruno']>max(hh[x] for x in hh if x!='bruno'),'the guard has the thickest bar')
        rv=b['revive']
        self.assertEqual(set(rv),{'on','sec','ratio','per_hero','radius'})
        self.assertTrue(isinstance(rv['on'],bool) and 0<rv['sec']<=5 and 0<rv['ratio']<=1 and isinstance(rv['per_hero'],int) and rv['per_hero']>=0 and 20<=rv['radius']<=200,'revive')
        for stage in b['stages']:
            # KES-C-39: 1-4 and 1-5 give no badge (reward ""), only gold, XP and tickets.
            self.assertIn(stage['reward'],[v[0] for v in p['gear']]+[''])
            sc=stage['field'].get('scale',{})
            # KES-C-90: basic / basic_cd scale the enemies' normal attack hit and interval.
            # KES-C-101: the chapter 1 recalibration lifts 1-3's and 1-4's hits past 3 (up to 4).
            self.assertTrue(set(sc)<={'hp','hit','basic','basic_cd'} and all(0<v<=4 for v in sc.values()),stage['id']+' field scale')
            pay=stage.get('pay',{})
            # KES-C-101: XP is progression.json hero_levels (each hero's), no stage xp override.
            self.assertTrue(set(pay)<={'kill','wave','win'} and all(isinstance(v,int) and v>=0 for v in pay.values()),stage['id']+' pay')
            if 'boss' in stage['field']:
                self.assertTrue(0<stage['field']['boss'].get('hit',1)<=3,stage['id']+' boss hit scale')
            self.assertNotIn('waves',stage,'field stages have no timed waves')
            fd,goal=stage['field'],stage['goal']
            self.assertTrue(0<fd['initial']<=fd['cap'] and fd['respawn_sec']>0,stage['id'])
            self.assertTrue(fd['order'] and set(fd['order'])<=b['units'].keys()-{'ogre'},stage['id'])
            ms=fd['milestones']
            self.assertTrue(ms==sorted(set(ms)) and ms[0]>0,stage['id'])
            self.assertEqual(len(goal),1)
            if 'kills' in goal:
                self.assertEqual(goal['kills'],ms[-1],'last milestone is the kill goal')
                self.assertNotIn('boss',fd)
            else:
                self.assertEqual(goal['boss'],fd['boss']['unit'])
                self.assertIn(fd['boss']['unit'],b['units'])
                self.assertTrue(fd['boss']['hp']>0 and len(fd['boss']['pos'])==2)
            self.assertTrue(0<stage['star_time']<=300)
        self.assertEqual([list(x['goal'].items())[0] for x in b['stages']],
            [('kills',30),('kills',40),('boss','ogre'),('kills',55),('boss','ogre')])   # KES-C-47: 1-2 40 kills
        # KES-C-39: later stages pay at least as much win gold (KES-C-101: XP is hero_levels.first).
        pay=lambda s,k,g:s.get('pay',{}).get(k,p[g])
        wins=[pay(s,'win','win_gold') for s in b['stages']]
        self.assertEqual(wins,sorted(wins),'win pay rises stage by stage')
        # The two boss stages use different kits; the later one is tougher.
        bs=[s['field']['boss'] for s in b['stages'] if 'boss' in s['field']]
        self.assertEqual(len({x['kit'] for x in bs}),len(bs),'each boss stage has its own skill mix')
        self.assertEqual([x['hp'] for x in bs],sorted(x['hp'] for x in bs))
        fr=b['field_rules']
        # KES-C-45 field pace: heroes and enemies only ever slowed (factor >= 1); team level
        # takes part of the hero slowdown back, never below `floor` of it.
        # KES-C-101: the heroes' attack intervals and skill cooldowns are the class rows' own (design
        # KES-C-94), so the pace only stretches the enemies now (no hero keys, no level part).
        pc=fr['pace']
        hero,enemy=[],['enemy_cd','enemy_tell','boss_rest','boss_tell']
        self.assertEqual(set(pc),set(enemy))
        self.assertTrue(all(1<=pc[k]<=3 for k in enemy),'pace factors slow down, within reason')
        self.assertTrue(pc['enemy_cd']>1,'the opening is slower than before KES-C-45')
        for stage in b['stages']:
            self.assertTrue(set(stage['field'].get('pace',{}))<=set(hero+enemy),stage['id']+' pace override')
        g=fr['grid']
        self.assertTrue(g['rows']>0 and g['dy']>0 and g['cols'] and g['cols_odd'] and fr['slot_gap']>0 and fr['stride']>0)
        self.assertGreater(fr['clear_radius'],read('follow')['radius']+read('follow')['lock_extra'],
            'respawns land outside the rally circle, so standing still runs dry')
    def test_dungeon_props(self):
        # KES-C-132: interactable props, shrines and ground loot (dungeon.json props, src/battle/dungeon_loot.gd).
        d,g,b=read('dungeon'),read('gear'),read('battle')
        p=d['props']
        self.assertIn(p['stages'],('chapter','all'))
        self.assertIn(p['gear_odds'],g['chests'])
        self.assertTrue(0<p['herb']['heal']<=1 and p['pickup']['center']>0 and p['pickup']['hero']>0 and p['pickup']['delay_sec']>=0)
        self.assertTrue(0<p['scatter'][0]<=p['scatter'][1])
        self.assertEqual(set(p['kinds']),{'leaves','trash','crate','bones','chest'},'the five kinds of the first batch')
        for k,x in p['kinds'].items():
            self.assertTrue(x['themes'] and set(x['themes'])<=set(d['art']['themes']),k)
            self.assertTrue(0<=x['count'][0]<=x['count'][1],k)
            self.assertTrue(x['hits']>=0 and x['gold'][0]<=x['gold'][1],k)
            self.assertTrue(x['drops'] and all(w>0 and what in ('gold','herb','gear','spawn','none') for what,w in x['drops']),k)
            if any(what=='spawn' for what,_ in x['drops']):
                self.assertTrue(x.get('spawn'),k+': names the unit that climbs out')
            if x.get('locked'):
                self.assertEqual(x['hits'],0,k+': opens by itself')
            if x.get('from_obstacle'):
                self.assertIn(x['from_obstacle'],d['obstacles']['kinds'])
        self.assertEqual(p['kinds']['trash']['spawn'],'goblin')
        self.assertIn(p['kinds']['trash']['spawn'],b['units'])
        sh=p['shrines']
        self.assertTrue(1<=sh['count'][0]<=sh['count'][1]<=len(sh['kinds']) and sh['sec']>0 and sh['radius']>0)
        self.assertEqual(set(sh['kinds']),{'rage','wind','ward','wealth'})
        for k,x in sh['kinds'].items():
            self.assertTrue(x['buff']=='' or x['buff'] in d['buffs'],k)
            self.assertTrue(x['buff'] or x.get('gold_mult',1)>1,k+': a buff or a coin multiplier')
            if x['buff']:
                self.assertEqual(d['buffs'][x['buff']]['duration'],sh['sec'],k+': the buff lasts the boon\'s time')
    def test_chapter_dungeon(self):
        # KES-C-116: the chapter's five stages are dungeons (battle.json stages[].dungeon on top of
        # dungeon.json); field and goal stay as the 0.5.0 field, the fallback without the block.
        b,d,ab=read('battle'),read('dungeon'),read('abilities')['abilities']
        ab.update(d['abilities'])
        keys={'theme','star_time','pay','scale','map','packs','ai','obstacles','squad','boss'}
        blocks=[s['dungeon'] for s in b['stages']]
        self.assertEqual([x['theme'] for x in blocks],['jungle','jungle','dungeon','jungle','dungeon'])
        for s,x in zip(b['stages'],blocks):
            self.assertTrue(set(x)<=keys and x['theme'] in d['art']['themes'],s['id'])
            self.assertEqual(set(x['pay']),{'kill','win'},s['id']+': coins per kill and the win only')
            self.assertTrue(all(isinstance(v,int) and v>0 for v in x['pay'].values()))
            # KES-C-133: red-warning hits up to x8 (1-4 is at 6: Penny's heals soak a steady stream, only big dodgeable hits tell).
            self.assertTrue(set(x['scale'])<={'hp','hit','basic','basic_cd'} and all(0<v<=(8 if k=='hit' else 4) for k,v in x['scale'].items()),s['id'])
            self.assertTrue(0<x['star_time']<=600,s['id'])
            for k in ('map','packs','ai','obstacles','squad','boss'):
                self.assertTrue(set(x.get(k,{}))<=set(d[k]),s['id']+' '+k+' overrides dungeon.json keys only')
            # The stage's own enemies: its 0.5.0 line-up (field.order) and (KES-C-131) the new enemies of
            # its theme and place: the bomber from 1-1's later rooms on, the shaman from 1-2 on, the
            # spider in the jungle stages from 1-2, the skeleton in the dungeon stages; each one ensured
            # on every map of the stage.
            pk=x['packs']
            late=set(pk.get('late',{}).get('weights',{}))
            units=set(pk['weights'])|late
            new=units-set(s['field']['order'])
            self.assertTrue(set(s['field']['order'])<=set(pk['weights']),s['id']+' 0.5.0 line-up kept')
            self.assertTrue(new<={'shaman','bomber','spider','skeleton'},s['id']+' enemy line-up')
            want_new={'bomber'}|({'shaman'} if s['id']!='pine_01' else set())|({'spider'} if x['theme']=='jungle' and s['id']!='pine_01' else set())|({'skeleton'} if x['theme']=='dungeon' else set())
            self.assertEqual(new,want_new,s['id']+' new enemies (C-119 v2 2.4)')
            # KES-C-133: 1-2 and 1-4 also ensure archers (the volley is their clearest dodge check).
            self.assertEqual(set(pk.get('ensure',{}))-({'archer'} if s['id'] in ('pine_02','pine_04') else set()),new,s['id']+' every new enemy on every map')
            if s['id']=='pine_01':
                self.assertEqual(late,{'bomber'},'1-1: the bomber weighted in the later rooms')
                self.assertNotIn('bomber',pk['weights'])
            # KES-C-133 (C-119 v2 2.4 第 2 条): 1-1's first danger is a bomber (two in every room, so the
            # first fight has one); 1-2's first room has a shaman and a guard.
            first=pk.get('first',{})
            self.assertTrue(set(first)<={'rooms','units'} and set(first.get('units',{}))<=units,s['id']+' first-room units')
            if s['id']=='pine_01':
                self.assertTrue(first['units'].get('bomber',0)>=1 and first.get('rooms',1)>=d['map']['rooms'],'1-1: a bomber in every room')
            if s['id']=='pine_02':
                self.assertTrue(first['units'].get('shaman',0)>=1 and first['units'].get('guard',0)>=1,'1-2: a shaman and a guard in the first room')
            self.assertEqual('boss' in x,'boss' in s['goal'],s['id']+' boss stage')
            if 'boss' in x:
                kit=d['boss_kits'][x['boss']['kit']]
                old=b['boss_kits'][s['field']['boss']['kit']]
                self.assertEqual(x['boss']['unit'],'ogre')
                self.assertTrue(set(x['boss']['escort'])<=set(s['field']['order']))
                self.assertNotIn('move',kit,'the walk along battle-map spots is out')
                self.assertEqual(kit['timer_from'],'wake')
                self.assertEqual(len(kit['phases']),len(old['phases']))
                for ph,op in zip(kit['phases'],old['phases']):
                    self.assertEqual(ph.get('below'),op.get('below'))
                    self.assertTrue(set(op['rotation'])<=set(ph['rotation']),'the field kit\'s moves stay')
                    self.assertTrue({'charge','leap'}<=set(ph['rotation']))
                for k,v in old['skills'].items():
                    self.assertEqual(kit['skills'][k],v)
                self.assertTrue(all(kit['skills'][k] in ab for k in kit['skills']))
                self.assertTrue(set(kit['gap'])<=set(kit['skills']))
        # Later stages: at least as many rooms and at least as strong enemies.
        rooms=[x.get('map',{}).get('rooms',d['map']['rooms']) for x in blocks]
        self.assertEqual(rooms,sorted(rooms))
        hp=[x['scale'].get('hp',1) for x in blocks]
        self.assertEqual(hp,sorted(hp))
        lay=d['boss_room']['layout']
        self.assertEqual(sum(r.count('T') for r in lay),2,'two rivet spots in the arena')
        self.assertEqual(d['boss_room']['legend']['T'],'rivet')
    def test_nightmare(self):
        # KES-C-142 (B6, design KES-C-134 v2 section 8 plan N-A): battle.json nightmare and each chapter stage's
        # nightmare block (src/battle/nightmare.gd makes the twins). Defaults tuned by the 走位 runs of
        # docs/plans/C-142.md; every number may change.
        b,u=read('battle'),read('unlocks')
        n=b['nightmare']
        self.assertEqual((n['on'],n['suffix'],n['label'],n['unlock'],n['pay']),(True,'_nm','噩梦','nightmare',1.5))
        self.assertEqual(set(n),{'note','on','suffix','label','unlock','pay','props'})
        f={x['id']:x['stage'] for x in u['features']}
        chapter=[c for c in b['chapters'] if c['stages']][0]['stages']
        self.assertEqual(f[n['unlock']],chapter[-1],'噩梦 opens with the first clear of 1-5')
        rows=[s for s in b['stages'] if 'nightmare' in s]
        self.assertEqual([s['id'] for s in rows],chapter,'every chapter stage has a nightmare twin')
        want={'pine_01':{'hp':2.8,'hit':3.5,'packs_min':1},'pine_02':{'hp':3.0,'hit':3.6,'packs_min':1},
            'pine_03':{'hp':3.2,'hit':3.8,'boss_hp':3.5,'boss_hit':12,'packs_min':1},'pine_04':{'hp':4.0,'hit':4.6,'packs_min':1},
            'pine_05':{'hp':3.6,'hit':3.0,'boss_hp':2.5,'packs_min':1}}
        self.assertEqual({s['id']:s['nightmare'] for s in rows},want)
        for s in rows:
            k=s['nightmare']
            self.assertTrue(set(k)<={'hp','hit','basic','boss_hp','boss_hit','packs_min','pack_size'},s['id'])
            self.assertTrue(all(1<=k[x]<=16 for x in ('hp','hit','basic','boss_hp','boss_hit') if x in k),s['id'])
            self.assertEqual('boss_hp' in k,'boss' in s['dungeon'],s['id']+' boss HP only on a boss stage')
            self.assertTrue(0<=k.get('packs_min',0)<=2 and 0<=k.get('pack_size',0)<=2)
            self.assertFalse(s['id'].endswith(n['suffix']))
        # Harder than the normal stage everywhere (design: 怪更硬, at least twice the HP and more damage).
        self.assertTrue(all(s['nightmare']['hp']>=2 and s['nightmare']['hit']>1 for s in rows))
    def test_elites(self):
        # KES-C-130: elite packs (data/elites.json, docs/plans/C-130.md); the four mobs and the ogre keep
        # their 0.6.0 numbers (an elite multiplies its own copy, the tables are not changed).
        e,b,ab,bf=read('elites'),read('battle'),read('abilities')['abilities'],read('buffs')['buffs']
        g=read('gear')
        self.assertEqual(e['schema'],1)
        self.assertEqual(set(e['affixes']),{'frenzy','armored','fire','frost','summon','guardian'})
        self.assertTrue(e['hp_mult']==4.0 and e['hit_mult']==1.3 and e['size']==1.3)
        self.assertEqual(e['drop'],{'gold':15,'gear':1,'odds':'normal','quality_up':1,'ground':True})  # KES-C-140 ground: dropped at the death
        self.assertIn(e['drop']['odds'],g['chests'])
        for c in ('outline','plate'):
            self.assertRegex(e[c],r'^[0-9a-f]{6}$')
        self.assertTrue(set(e['units'])<=set(b['units']) and 'ogre' not in e['units'])
        self.assertTrue(set(e['units'])<=set(e['names']))
        stages=[s['id'] for s in b['stages'] if 'dungeon' in s]
        # KES-C-142: the nightmare stages (battle.json nightmare) have rows of their own.
        nm=[s['id']+b['nightmare']['suffix'] for s in b['stages'] if 'nightmare' in s]
        self.assertEqual(set(e['stages']),set(stages)|set(nm))
        for st in e['stages'].values():
            self.assertTrue(set(st.get('units',e['units']))<=set(e['names']) and set(st.get('units',e['units']))<=set(b['units']))
        # Design KES-C-134 v2 section 8: 2 / 3 / 3 (one the boss's escort) / 4 / 4 (one the escort, three affixes)
        # elites with two affixes; the new enemies may turn elite there, not the bomber (its blast ends it).
        self.assertEqual([e['stages'][x]['affixes'] for x in nm],[[2,2],[2,2,2],[2,2,2],[2,2,2,2],[2,2,2,3]])
        for s,x in zip([s for s in b['stages'] if 'nightmare' in s],nm):
            self.assertEqual(e['stages'][x].get('escort',0)==1,'boss' in s['dungeon'],x)
            self.assertTrue({'shaman','spider','skeleton'}<=set(e['stages'][x]['units']) and 'bomber' not in e['stages'][x]['units'],x)
        # The design's counts: 1-1 one, 1-2 two, 1-3 two and the boss, 1-4 three (one with two
        # affixes), 1-5 three with two affixes and the boss; a boss stage turns one escort elite.
        # KES-C-133: the escort elite is on top of the pack elites (1-3 two and the escort, 1-5 three and the escort).
        self.assertEqual([len(e['stages'][s]['affixes']) for s in stages],[1,2,3,3,4])
        self.assertEqual(sorted(e['stages']['pine_04']['affixes']),[1,1,2])
        self.assertEqual(e['stages']['pine_05']['affixes'],[2,2,2,2])
        for s in b['stages']:
            st=e['stages'][s['id']]
            self.assertEqual(st.get('escort',0)==1,'boss' in s['dungeon'],s['id'])
            self.assertTrue(all(1<=k<=2 for k in st['affixes']))
        self.assertTrue(all(1<=k<=3 for x in nm for k in e['stages'][x]['affixes']))
        for k,x in e['affixes'].items():
            self.assertTrue(x['name'] and x['weight']>0,k)
        a=e['affixes']
        self.assertTrue(abs(1/a['frenzy']['cd_mult']-1.5)<0.01 and a['frenzy']['speed_mult']==1.3,'攻速 +50%, 移速 +30%')
        self.assertEqual(a['armored']['taken'],0.6)
        self.assertEqual(a['armored']['front_deg'],b['guard_front_deg'],'the guard\'s front check')
        self.assertEqual(a['fire']['sec'],3.0)
        self.assertEqual((a['frost']['every'],a['frost']['buff'],a['frost']['buff_sec']),(8.0,'chill',2.0))
        self.assertIn(a['frost']['buff'],bf)
        self.assertEqual(e['abilities'][a['frost']['ability']]['windup'],1.0,'red circle 1 s first')
        self.assertEqual((a['summon']['unit'],a['summon']['count'],a['summon']['max'],a['summon']['every']),('goblin',2,4,10.0))
        self.assertEqual(a['guardian']['taken'],0.7)
        for k in ('fire','frost'):
            self.assertIn(a[k]['ability'],e['abilities'])
            self.assertNotIn(a[k]['ability'],ab,'elite rows are their own, not the shared table\'s')
        missing=json.loads((base/'art'/'source'/'pixelart'/'font'/'font.json').read_text(encoding='utf-8'))['missing_in_source']
        self.assertEqual([c for c in missing if c in json.dumps(e,ensure_ascii=False)],[],'elite texts only use characters the pixel font has')
        pinned={'goblin':{"hp":36,"speed":78,"slots":["goblin_strike"],"basic":"goblin_basic"},
            'guard':{"hp":90,"speed":53,"shield":True,"slots":["guard_strike"],"basic":"guard_basic"},
            'archer':{"hp":42,"speed":62,"aim":True,"face_lock":0.6,"back_deg":180,"back_bonus":1.5,"slots":["archer_volley","archer_shot"],"basic":"archer_basic"},
            'runner':{"hp":25,"speed":165,"slots":["runner_thrust"],"basic":"runner_basic"},
            'ogre':{"hp":620,"speed":45,"side":"boss","slots":["ogre_hammer"],"trial":"ogre_trial","aftershock":{"ability":"ogre_aftershock","below":0.5}}}
        for k,v in pinned.items():
            self.assertEqual(b['units'][k],v,k+' as in 0.6.0')
        # KES-C-133 (A5) raised 1-5's boss hit scale (a stage number) from 0.6.0's 1.2 to 1.8; the ogre itself is as in 0.6.0.
        self.assertEqual([(s['dungeon']['boss']['hp'],s['dungeon']['boss']['hit']) for s in b['stages'] if 'boss' in s['dungeon']],[(3000,1.2),(5600,1.8)])
    def test_skill_system(self):
        """KES-C-97: the skill and buff system's tables against design KES-C-93 v3.1 (sections 1, 2, 4-8)."""
        cb=read('combat'); ab=read('abilities')['abilities']; bf=read('buffs')['buffs']; b=read('battle')
        rg=cb['stats']['ranges']
        want={'hp':[1,99999],'mana_max':[0,300],'mana_regen':[0,30],'mana_on_hit':[0,20],'atk':[0,9999],'spell':[0,9999],
            'armor':[-50,1000],'crit':[0,0.75],'crit_mult':[1.5,2.0],'atk_speed':[0.3,3.0],'cd_mult':[0.3,2.0],'move_speed':[0,600],
            'dmg_bonus':[-0.9,2.0],'dmg_taken':[-0.9,2.0],'heal_taken':[0,3.0],'cc_resist':[0,0.9]}
        for k,v in want.items(): self.assertEqual(rg[k],v,k)
        for x in ('frost','fire','arcane','nature','heal'): self.assertEqual(rg['spell_'+x],[0,9999])
        for x in ('frost','fire','arcane','nature'): self.assertEqual(rg['res_'+x],[-50,1000])
        self.assertEqual((rg['res_shadow'],rg['res_holy']),([0,0],[0,0]),'shadow and holy resist fixed at 0')
        self.assertIn('heal_bonus',rg,'C-93#64 1: 治疗加成 has its own row')
        d=cb['stats']['defaults']
        self.assertEqual(set(d['all']),set(rg),'every stat has a default')
        self.assertTrue(all(rg[k][0]<=v<=rg[k][1] for k,v in d['all'].items()),'defaults inside their ranges')
        self.assertEqual((d['hero']['mana_max'],d['hero']['crit'],d['all']['crit_mult'],d['boss']['cc_resist']),(100,0.05,1.5,0.5))
        for side in ('mob','boss'):
            st=dict(d['all'],**d[side])
            self.assertTrue(st['atk']==st['spell']==st['mana_max']==st['crit']==0,side+': no power, no mana, no crit')
        sch=cb['schools']
        self.assertEqual(list(sch),['physical','frost','fire','arcane','nature','heal','shadow','holy'])
        self.assertEqual([k for k,v in sch.items() if v.get('placeholder')],['shadow','holy'])
        self.assertEqual(sch['physical']['power'],['atk']); self.assertEqual(sch['heal']['power'],['spell','spell_heal'])
        for k in ('frost','fire','arcane','nature'):
            self.assertEqual(sch[k]['power'],['spell','spell_'+k]); self.assertEqual(sch[k]['resist'],'res_'+k)
        self.assertEqual((sch['physical']['resist'],sch['heal']['resist']),('armor',''))
        self.assertEqual({k:v['buff'] for k,v in sch.items() if v['buff']},{'frost':'chill','fire':'burn','nature':'poison'})
        ru=cb['rules']
        self.assertEqual((ru['growth'],ru['crit_mult'],ru['crit_mult_max'],ru['bonus_floor'],ru['taken_floor'],ru['min_damage']),(0.15,1.5,2.0,-0.9,-0.9,1))
        self.assertEqual(ru['resist'],{'k':100,'cap':0.75,'neg_per':0.01,'neg_cap':0.5})
        self.assertEqual((ru['dot_crit'],ru['shield_crit'],ru['split_hits']),(False,False,True),'C-97 defaults: no crit on dots and shields, multi-hit splits')
        self.assertEqual(set(ru['boss']['immune']),{'knockback','taunt'}); self.assertEqual(ru['boss']['cc_resist'],0.5)
        self.assertIn(ru['boss']['tenacity'],bf); self.assertEqual(bf[ru['boss']['tenacity']]['duration'],6.0)
        # KES-C-136: a row without a duration lasts this long; the buffs heroes take all have their own and run out.
        self.assertEqual(ru['buff_default_sec'],6.0)
        for id in ('war_cry','blessing','blessing_mana','war_song','sprint','shield_wall','guard_ally','ring_guard','invuln','root','chill'):
            self.assertIsInstance(bf[id]['duration'],(int,float),id+': a hero buff runs out (KES-C-136)')
        self.assertEqual(cb['ai'],{'hero':{'think_sec':0.25,'gap_sec':0.5},'mob':{'think_sec':0,'gap_sec':0}})
        mp=cb['mana']
        self.assertEqual(mp['plan'],'A','Q-144: plan A, cooldown first')
        a,bb=mp['plans']['A'],mp['plans']['B']
        self.assertEqual((a['mana_max'],a['regen'],a['on_hit'],a['cost'],a['cooldown'],a['reserve'],a['tick_sec']),
            (100,{'caster':10,'warrior':5},{'warrior':6},[10,35],[4,20],[0,0],0.25))
        self.assertEqual((bb['regen'],bb['on_hit'],bb['start']['warrior'],bb['cost'],bb['cooldown']),({'caster':10,'warrior':0},{'warrior':10},0.0,[25,60],[1,6]))
        effects={'damage','heal','shield','buff','displace','summon','trial','ward'}     # KES-C-131 ward: the shaman's
        targets={'nearest','farthest','weakest_enemy','densest','random','self','weakest_ally','team','all_enemies','same_spot','lowest_hp','lowest_ally','allies'}
        shapes={'single','circle','cone','line','chain','field','same'}
        open_sch={k for k,v in sch.items() if not v.get('placeholder')}
        for id,r in ab.items():
            self.assertTrue(r['name'],id)
            self.assertIn(r['trigger'],('basic','active','passive'),id)
            self.assertIn(r.get('effect','damage'),effects,id)
            if 'school' in r: self.assertIn(r['school'],open_sch,id+' open school')
            if 'target' in r: self.assertIn(r['target'],targets,id)
            if 'shape' in r: self.assertIn(r['shape'],shapes,id)
            if r.get('shape')=='circle': self.assertTrue(30<=r['radius']<=300,id+' radius')
            if r.get('shape')=='line':
                # Boss sweeps keep their current 760 / 820 (KES-C-93 9.3 现值), past the 600 the design gives others.
                self.assertTrue(20<=r['width']<=100 and 60<=r['length']<=900 and 1<=r.get('count',1)<=7,id+' line')
            self.assertTrue(0<=r.get('range',0)<=600 and 0<=r.get('base',0)<=9999 and 1<=r.get('hits',1)<=10 and 0<=r.get('channel',0)<=6,id)
            self.assertTrue(0<=r.get('mana_cost',0)<=100 and 0<=r.get('mana_reserve',0)<=100 and 0<=r.get('cooldown',0)<=60 and 0<=r.get('windup',0)<=3,id)
            self.assertLessEqual(len(r.get('applies',[])),4,id)
            for x in r.get('applies',[])+r.get('on_break',[]):
                self.assertIn(x['buff'],bf,id); self.assertIn(x.get('to','target'),('target','self','team','allies'),id)
                self.assertTrue(0<x.get('chance',1)<=1,id)
            if 'displace' in r: self.assertIn(r['displace']['dir'],('charge','push','pull'),id)
            if 'summon' in r: self.assertTrue(r['summon']['unit'] in b['units'] and 1<=r['summon']['count']<=6,id)
            if r.get('base_from')=='parent': self.assertTrue(0<r['ratio']<=1,id)
            if 'cast_if' in r: self.assertTrue(set(r['cast_if'])<={'nth','cover_ready','enemies_in_range','ally_hp_below','self_without','target_without','phase',
                'enemies_in','enemy_within','self_below','or_warned','ally_below','allies_below','or_boss'},id)    # KES-C-101 hero conditions
            if r.get('blocked_by_cover'): self.assertEqual(r['shape'],'field',id+': only whole-field attacks hide behind rocks')
            for lv,o in r.get('milestones',{}).items(): self.assertIn(int(lv),(3,5),id+' milestones at 3 and 5')
        # Every enemy row: no mana, never crits, a red warning once its wind-up is 0.5 s or more (KES-C-65).
        refs=[]
        for uid,u in b['units'].items():
            self.assertTrue(u['slots'],uid)
            refs+=[(uid,ref_id(r)) for r in u['slots']]+[(uid,u[k]) for k in ('basic','trial') if k in u]
            if 'aftershock' in u: refs.append((uid,u['aftershock']['ability']))
            if 'basic' in u: self.assertEqual(ab[u['basic']]['trigger'],'basic',uid)
            if 'trial' in u: self.assertEqual(ab[u['trial']]['effect'],'trial',uid); refs.append((uid,ab[u['trial']]['on_timeout']))
            self.assertIn(u.get('side','mob'),('mob','boss'),uid)
            self.assertNotIn('stats',u,uid+': mobs and bosses keep the default stats (no power) for now')
        for kid,k in b['boss_kits'].items():
            refs+=[(kid,ref_id(r)) for r in k['skills'].values()]+[(kid,k['on_phase'])]+[(kid,ref_id(r)) for r in k['passives']]
            self.assertEqual(ab[k['on_phase']]['effect'],'buff',kid+': the phase roar only puts on a buff')
            for r in k['passives']: self.assertEqual((ab[ref_id(r)]['trigger'],ab[ref_id(r)]['event']),('passive','timer'),kid)
        for who,id in refs:
            self.assertIn(id,ab,'%s refers to %s'%(who,id))
            r=ab[id]
            self.assertFalse(r.get('can_crit',False),id+': enemies never crit')
            self.assertEqual(r.get('mana_cost',0),0,id)
            if r.get('effect','damage')=='damage' and r['trigger']!='basic' and r.get('windup',0)>=0.5:
                self.assertEqual(r.get('telegraph'),'shape',id+': red warning')
        stack={'refresh','refresh_higher','stack','independent','strongest'}
        etypes={'stat','dot','hot','slow','stun','root','shield','taunt','cc_immune','event','mark','invuln'}
        for id,x in bf.items():
            self.assertTrue(x['name'] and x['polarity'] in ('buff','debuff'),id)
            self.assertTrue(x['duration']=='run' or 0.1<=x['duration']<=120,id+' duration')
            self.assertTrue(0.25<=x.get('tick',1)<=2 and x.get('stacking','refresh') in stack and 1<=x.get('max_stacks',1)<=10,id)
            self.assertIn(x.get('boss_rule','cc'),('cc','immune','none'),id)
            if 'school' in x: self.assertIn(x['school'],open_sch,id)
            for e in x['effects']:
                self.assertIn(e['type'],etypes,id)
                if e['type']=='stat':
                    self.assertIn(e['stat'],rg,id)
                    if rg[e['stat']][1]<=3.0:
                        self.assertTrue(-0.9<=e.get('add',0)<=2.0 and -0.9<=e.get('pct',0)<=2.0,id+' each source -90 % to +200 %')
                    else:
                        self.assertTrue(rg[e['stat']][0]<=e.get('add',0)<=rg[e['stat']][1],id+' a flat add inside the stat range')    # KES-C-101 祝福·回蓝
                if e['type']=='slow': self.assertTrue(-0.8<=e['move']<=-0.05,id)
                if e['type']=='dot': self.assertTrue(0<e['ratio']<=1,id)
        # Design section 5: chill -20 % 2 s refresh; burn 30 % over 3 s, refresh keeping the higher; poison 20 % a stack over 4 s, 5 stacks.
        self.assertEqual((bf['chill']['effects'][0]['move'],bf['chill']['duration'],bf['chill'].get('stacking','refresh')),(-0.2,2.0,'refresh'))
        self.assertEqual((bf['burn']['effects'][0]['ratio'],bf['burn']['duration'],bf['burn']['stacking']),(0.3,3.0,'refresh_higher'))
        self.assertEqual((bf['poison']['effects'][0]['ratio'],bf['poison']['duration'],bf['poison']['stacking'],bf['poison']['max_stacks']),(0.2,4.0,'stack',5))
        self.assertEqual(bf['ogre_down']['boss_rule'],'none','the rivet trial is a script: 不减免')
    def test_battle_rules(self):
        b=battle_view()     # KES-C-97: units and kits with their skill and buff rows
        p=read('progression')
        f=battle_map(read('follow'))
        self.assertEqual(set(b['spawn_order']),set(b['units']))
        for uid,u in b['units'].items():
            if u['shape']=='ward':
                # KES-C-131 the shaman: no hit of its own, it shields and enrages the allies round it.
                self.assertTrue(u['hp']>0 and u['reach']>0 and u['cd']>0 and u['radius']>0,uid)
                continue
            # KES-C-131 the bomber blows itself up: no cooldown after its one warned blast.
            self.assertTrue(u['hp']>0 and u['speed']>=0 and u['hit']>0 and u['reach']>0 and (u['cd']>0 or uid=='bomber') and u['tell']>0,uid)
            self.assertIn(u['shape'],['circle','line'],uid)
            if u['shape']=='circle':
                self.assertGreater(u['radius'],0,uid)
            else:
                self.assertTrue(u['length']>0 and u['width']>0 and u['charge_speed']>0,uid)
        self.assertTrue(b['units']['guard'].get('shield'))
        # KES-C-90 enemy normal attacks: every rank-and-file unit has one (melee physical, the ranged
        # archer magic with a bolt speed), the boss none; it reaches the melee hero's attack range.
        kinds={uid:u['basic']['kind'] for uid,u in b['units'].items() if 'basic' in u}
        self.assertEqual(kinds,{'goblin':'physical','guard':'physical','runner':'physical','archer':'magic',
            'shaman':'magic','spider':'physical','skeleton':'physical'})     # KES-C-131: the bomber only blows up
        for uid,u in b['units'].items():
            if 'basic' not in u: continue
            ba=u['basic']
            self.assertEqual(set(ba)-{'speed'},{'kind','range','hit','cd','windup'},uid)
            self.assertTrue(ba['range']>0 and ba['hit']>0 and ba['cd']>ba['windup']>0,uid)
            self.assertEqual('speed' in ba,ba['kind']=='magic',uid)
            if ba['kind']=='magic': self.assertGreater(ba['speed'],0,uid)
            else: self.assertGreater(ba['range'],max(h['range'] for h in f['heroes'].values() if h['melee']),uid+' reaches a melee hero')
        rules=b['field_rules']['basic']
        self.assertEqual(set(rules),{'on','slack'}); self.assertIsInstance(rules['on'],bool); self.assertTrue(rules['slack']>=0)
        self.assertTrue(0<b['guard_factor']<1<b['broken_multiplier'] and 0<b['guard_front_deg']<360)
        self.assertTrue(b['guard_face_lock']>0 and b['guard_time']>0 and b['leader_cd']>0)
        self.assertTrue(b['next_wave_min_gap']>0 and b['spawn_safe_dist']>0 and b['spawn_safe_sec']>0)
        bar=b['barrel']
        self.assertTrue(bar['radius']>0 and bar['damage']>0 and bar['fuse']>0 and bar['trigger']>0 and bar['hit_radius']>=0)
        ch=b['wave_choice']
        self.assertEqual(set(ch['options']),{'rush','regroup'})
        self.assertTrue(1<=ch['after_wave']<len(b['stages'][0]['field']['milestones']))
        self.assertTrue(0<ch['options']['rush']['attack_interval']<1)
        rg=ch['options']['regroup']
        self.assertTrue(0<rg['heal_ratio']<=1 and rg['shield']>=0 and rg['shield_sec']>=0)
        patterns={'lanes','flanks','gate','boss'}
        # The K03-K05b timed-wave stages live on as a test fixture (game/tests/fixtures).
        old=json.loads((base/'game'/'tests'/'fixtures'/'wave_stages.json').read_text(encoding='utf-8'))['stages']
        for stage in old:
            for w in stage['waves']:
                self.assertIn(w['pattern'],patterns)
                # K05a: optional extra groups, each with its own pattern and unit counts.
                for g in w.get('extra',[]):
                    self.assertEqual(set(g),{'pattern','units'},g)
                    self.assertIn(g['pattern'],patterns)
                    self.assertTrue(g['units'] and all(k in b['units'] and n>0 for k,n in g['units'].items()),g)
        self.assertFalse(any('extra' in w for w in old[0]['waves']),'1-1 waves unchanged (no extra groups)')
        # K05a archer: aim line, facing, back attack bonus and the charged volley.
        a=b['units']['archer']
        self.assertEqual((a['hp'],a['speed'],a['hit'],a['reach'],a['cd'],a['tell'],a['radius']),(42,62,15,320,2.8,0.8,68),'02 archer row')
        self.assertTrue(a['aim'] is True and a['face_lock']>0 and 0<a['back_deg']<=360 and a['back_bonus']>1)
        v=a['volley']
        self.assertTrue(isinstance(v['every'],int) and v['every']>=2,'a volley is not every shot')
        self.assertTrue(v['tell']>a['tell'] and v['radius']>a['radius'] and v['hit']>a['hit'],'volley: longer, wider, heavier')
        self.assertIsInstance(v['back_interrupt'],bool)
        # Dodgeable: at hero speed the squad can leave the widest volley circle well inside the tell.
        slowest=min(x['speed'] for x in f['heroes'].values())
        self.assertLess((v['radius']+f['radius'])/slowest,v['tell'],'volley circle can be left before it lands')
        for uid,u in b['units'].items():
            if uid=='spider':
                # KES-C-131: the spider aims like the archer (the dashed line), no back bonus or volley.
                self.assertFalse({'back_bonus','volley'}&set(u),uid)
                self.assertTrue(u['aim'] and u['face_lock']>0,uid)
            elif uid!='archer':
                self.assertFalse({'aim','face_lock','back_bonus','volley'}&set(u),uid+' keeps the 1-1 rules')
        # K05b ogre boss: rivet trial (weak point) and aftershock; 02 table row unchanged.
        o=b['units']['ogre']
        self.assertEqual((o['hp'],o['speed'],o['hit'],o['reach'],o['cd'],o['tell'],o['radius']),(620,45,54,245,4.2,1.25,135),'02 ogre row')
        tr=o['trial']
        self.assertTrue(isinstance(tr['first'],int) and isinstance(tr['every'],int) and 1<=tr['first'] and tr['every']>=2)
        self.assertTrue(tr['sec']>0 and 0<tr['taken']<1<tr['stun_taken'] and tr['stun_sec']>0,'trial: reduced, then stunned and exposed')
        self.assertTrue(tr['fail_tell']>0 and tr['fail_hit']>0 and tr['rivet_radius']>0 and 0<tr['rivet_hold']<tr['sec'])
        self.assertEqual(len(tr['rivets']),2)
        # KES-C-89: the battle map's rally centre goes where hero feet go (hero_margin [side, top, bottom]).
        side,top,bottom=f['hero_margin']
        lo,hi=side,[f['world_size'][0]-side,f['world_size'][1]-bottom]
        for x,y in tr['rivets']:
            self.assertTrue(lo<=x<=hi[0] and top<=y<=hi[1],'rally point can reach rivet (%s,%s)'%(x,y))
        (x1,y1),(x2,y2)=tr['rivets']
        gap=((x1-x2)**2+(y1-y2)**2)**.5
        self.assertGreaterEqual(gap,300,'rivets on both sides (two-side transition)')
        # Both rivets can be broken in time: rally point travel between them plus both holds.
        self.assertLess(max(0,gap-2*tr['rivet_radius'])/f['anchor_speed']+2*tr['rivet_hold'],tr['sec'])
        af=o['aftershock']
        self.assertTrue(0<af['below']<1 and af['tell']>0 and 0<af['ratio']<=1)
        for uid,u in b['units'].items():
            if uid!='ogre':
                self.assertFalse({'trial','aftershock'}&set(u),uid+' has no boss rules')
        # KES-C-31 boss kit of the 1-3 field boss: three or more red-warned skills besides the
        # rivet trial, HP-ratio phases that change the mix, every skill dodgeable in its tell.
        kits=b['boss_kits']
        for st in b['stages']:
            self.assertEqual('boss' in st['field'],'boss' in st['goal'],st['id'])
        # KES-C-39: every kit a boss stage uses (1-3 pine_ogre, 1-5 pine_ogre_ii) passes the same checks.
        used_kits=[st['field']['boss']['kit'] for st in b['stages'] if 'boss' in st['field']]
        self.assertTrue(used_kits and set(used_kits)<=set(kits))
        for kit_id in used_kits:
            kit=kits[kit_id]
            self.assertTrue(kit['reach']>0 and kit['roar_sec']>0 and kit['banner_sec']>0 and kit['death_sec']>0)
            # KES-C-66 haste: the longer the fight, the shorter the rest between skills, with a floor.
            hs=kit['haste']
            self.assertEqual(set(hs),{'start_sec','every_sec','step','floor'})
            self.assertTrue(hs['start_sec']>=0 and hs['every_sec']>0 and 0<hs['step']<1 and 0.2<=hs['floor']<1,kit_id+' haste')
            ph=kit['phases']
            self.assertGreaterEqual(len(ph),2)
            self.assertNotIn('below',ph[0])
            belows=[x['below'] for x in ph[1:]]
            self.assertTrue(all(0<v<1 for v in belows) and belows==sorted(belows,reverse=True) and len(set(belows))==len(belows),'phase thresholds fall')
            used=set()
            for i,x in enumerate(ph):
                self.assertTrue(x['rest']>0 and x['rotation'] and 'trial' in x['rotation'],'phase %d keeps the weak point'%i)
                self.assertTrue(set(x['rotation'])<=set(kit['skills'])|{'trial'})
                self.assertTrue(set(x.get('skills',{}))<=set(kit['skills']))
                if i:
                    self.assertNotEqual(x['rotation'],ph[i-1]['rotation'],'phase %d changes the skill mix'%i)
                used|=set(x['rotation'])-{'trial'}
            self.assertGreaterEqual(len(used),3,'three different boss skills')
            self.assertTrue(set(kit['skills'])-{'aftershock'}<=used)
            if any(x.get('aftershock') for x in ph):
                self.assertTrue(0<kit['skills']['aftershock']['ratio']<=1 and kit['skills']['aftershock']['tell']>0)
            hero_speed=min(h['speed'] for h in f['heroes'].values())
            for i,x in enumerate(ph):
                ks={k:dict(v,**x.get('skills',{}).get(k,{})) for k,v in kit['skills'].items()}
                for sid in set(x['rotation'])-{'trial'}:
                    self.assertTrue(ks[sid]['tell']>0 and ks[sid]['hit']>0,sid)
                # Circles under the squad: the slowest hero can walk out within the tell.
                for sid in ('slam','summon'):
                    self.assertLess((ks[sid]['radius']+30)/hero_speed,ks[sid]['tell'],'%s dodgeable in phase %d'%(sid,i))
                self.assertIn(ks['summon']['unit'],b['units'])
                sw=ks['sweep']
                self.assertTrue(sw['lines']>=1 and sw['width']>0 and sw['length']>0 and 0<sw['spread_deg']*(sw['lines']-1)<180)
                self.assertLess((sw['width']/2+90)/hero_speed,sw['tell'],'sweep: step aside in time')
                br=ks['barrage']
                slot_r=max((o['offset'][0]**2+o['offset'][1]**2)**.5 for o in f['slots'])
                if 'cover' in kit:
                    # KES-C-67: rocks instead of safe circles. Every phase keeps at least two rocks,
                    # spaced apart, near the boss (inside its reach) but off its body; the shelter
                    # behind a rock holds the whole squad halfway down; a new set is announced and
                    # rises soon (the boss holds its barrage until it stands).
                    cv=dict(kit['cover'],**x.get('cover',{}))
                    self.assertGreaterEqual(cv['count'],2,'phase %d: two or more rocks'%i)
                    self.assertTrue(cv['radius']>0 and cv['shadow']>0 and cv['clear']>0 and cv['tries']>=cv['count']*10)
                    self.assertTrue(cv['radius']+60<=cv['ring'][0]<cv['ring'][1]<=kit['reach'],'rocks near the boss, off its body')
                    self.assertGreaterEqual(cv['gap'],2*cv['radius']+60,'rocks spaced apart')
                    ax0,ay0,ax1,ay1=cv['area']
                    self.assertTrue(0<ax0<ax1<f['world_size'][0] and 0<ay0<ay1<f['world_size'][1])
                    self.assertTrue(0<=cv['widen']<1 and 0<cv['spread_deg']<=180 and cv['hide_depth']>0 and isinstance(cv['on_arrive'],bool))
                    half=cv['radius']+cv['widen']*cv['shadow']/2
                    self.assertGreater(half,slot_r+f['slot_settle'],'halfway down, a shelter holds the whole squad')
                    self.assertTrue(0.6<=cv['hint_sec']<=2 and 0<cv['respawn_sec']<=3,'rocks are announced, then rise soon')
                    self.assertNotIn('safe_sets',br,'one kind of shelter per kit')
                    continue
                self.assertGreater(br['safe_radius'],slot_r+f['slot_settle'],'a safe circle holds the whole squad')
                for spots in br['safe_sets']:
                    self.assertTrue(spots)
                    for x0,y0 in spots:
                        self.assertTrue(lo<=x0<=hi[0] and lo<=y0<=hi[1],'safe circle (%s,%s) reachable'%(x0,y0))
                    # From anywhere the rally point can be, some safe circle of the set is reachable in time.
                    worst=max(min(((cx-x0)**2+(cy-y0)**2)**.5 for x0,y0 in spots) for cx in (lo,360,hi[0]) for cy in (lo,700,hi[1]))
                    self.assertLess(max(0,worst-br['safe_radius']+slot_r)/hero_speed,br['tell'],'barrage set %s dodgeable'%spots)
        # KES-C-51: both field bosses stand mid-field (route points at y 650 or lower, so the
        # whole squad fits between the boss bar and the boss: tests/c31_boss.gd test_room) and
        # walk slowly between 3-4 route points in order after a readable hint; the opening spot
        # is out of reach of the squad's start, no barrel or spawn spot sits on the route.
        def seg(p,a,c):
            dx,dy=c[0]-a[0],c[1]-a[1]
            t=max(0,min(1,((p[0]-a[0])*dx+(p[1]-a[1])*dy)/(dx*dx+dy*dy)))
            return ((p[0]-a[0]-t*dx)**2+(p[1]-a[1]-t*dy)**2)**.5
        lead=[f['start'][0]+f['slots'][0]['offset'][0],f['start'][1]+f['slots'][0]['offset'][1]]
        for st in b['stages']:
            if 'boss' not in st['field']:
                continue
            bo=st['field']['boss']
            kit=kits[bo['kit']]
            mv,path=kit['move'],bo['path']
            self.assertTrue(isinstance(mv['every'],int) and mv['every']>=1 and 0.6<=mv['tell']<=2 and 0<mv['speed']<=80 and mv['clear']>0,st['id']+' boss walk')
            self.assertTrue(3<=len(path)<=4 and bo['pos']==path[0],st['id']+' route of 3-4 points from the opening spot')
            for x,y in path:
                self.assertTrue(lo<=x<=hi[0] and 650<=y<=f['world_size'][1]/2+150,st['id']+' route point (%s,%s) mid-field'%(x,y))
            self.assertGreater(((path[0][0]-lead[0])**2+(path[0][1]-lead[1])**2)**.5,kit['reach'],st['id']+' boss leaves the start alone')
            legs=[(path[i],path[(i+1)%len(path)]) for i in range(len(path))]
            for q in st['barrels']:
                self.assertGreater(min(seg(q,a,c) for a,c in legs),mv['clear'],st['id']+' barrel %s off the route'%q)
            g=b['field_rules']['grid']
            slots=[(x,g['y0']+g['dy']*r) for r in range(g['rows']) for x in (g['cols'] if r%2==0 else g['cols_odd'])]
            free=[q for q in slots if min(seg(q,a,c) for a,c in legs)>=mv['clear']]
            self.assertGreaterEqual(len(free),2*st['field']['cap'],st['id']+' enough spawn spots off the route')
        # KES-C-101: no lead skills or assists any more; every fielded hero has a class (test_classes).
        self.assertFalse((base/'game'/'data'/'skills.json').exists(),'skills.json (lead skills and assists) is gone')
        self.assertEqual(set(read('classes')['heroes']),set(f['heroes']))
        self.assertEqual(p['star_damage'][0],1.0)
        # KES-C-61: one damage and one max HP factor per star (tavern rank_up_cost + 1 stars), rising,
        # at most +12% (docs/04). KES-C-101: no team level (each hero's own level, classes.json).
        tv=read('tavern')
        for key in ('star_damage','star_hp'):
            t=p[key]
            self.assertEqual(len(t),len(tv['rank_up_cost'])+1,key)
            self.assertEqual(t[0],1.0,key)
            self.assertTrue(all(b>a for a,b in zip(t,t[1:])) and t[-1]<=1.12+1e-9,key)
        self.assertNotIn('hp_per_level',p); self.assertNotIn('damage_per_level',p)
        # K05b stage stars: clear, nobody down (KES-C-59, was HP ratio left), battle time.
        st=p['stage_stars']
        self.assertEqual(set(st),{'time_sec'})
        self.assertTrue(all(0<x.get('star_time',st['time_sec'])<=300 for x in b['stages']))
    def test_team(self):
        tm=read('team')
        f=read('follow')
        cl=read('classes')
        ids={h['id'] for h in roster}
        self.assertEqual(tm['max_aids'],2)
        self.assertTrue(2<=tm['pair_count']<tm['banner_count']<=3)
        fx=tm['factions']
        self.assertEqual(set(fx),{'wing','tusk','storm'})
        self.assertEqual(fx['wing']['pair'],{'break_sec':1.0})
        self.assertEqual(fx['tusk']['pair'],{'knockback_mult':1.25})
        self.assertEqual(fx['storm']['pair'],{'jump_mult':1.2})
        for v in fx.values():
            self.assertTrue(v['name'] and v['desc'] and v['benefits'] in {'break','blast','jump','knockback'})
        start=tm['start']
        self.assertTrue(set(start['owned'])<=ids and set(start['loans'])<=ids)
        self.assertFalse(set(start['owned'])&set(start['loans']),'a hero is either owned or loaned')
        self.assertTrue(set(start['loans'].values())<={'tutorial','trial'})
        # KES-C-101 (design KES-C-94 section 8): no trial heroes; Bruno alone, 佩妮 given on 1-2's first
        # clear and 尼克 on 1-4's (the stages that open the second and third slot), 阿斯特拉 only from the tavern.
        self.assertEqual((start['owned'],start['loans']),({'bruno':{'stars':1}},{}))
        self.assertEqual(tm['gifts'],{'pine_02':'penny','pine_04':'nick'})
        fieldable=set(start['owned'])|set(start['loans'])
        # KES-C-47 slot unlocks: per slot (lead, left, right) the stage whose first clear opens it,
        # the lead open from the start, each a stage of the campaign in order; a new profile
        # starts with team.json start.team, which fits the slots open from the start.
        unlock=tm['slot_unlock']
        order=[x['id'] for x in read('battle')['stages']]
        self.assertEqual(len(unlock),3)
        self.assertEqual(unlock[0],'','the lead slot is open from the start')
        later=[order.index(x) for x in unlock if x]
        self.assertTrue(all(x in order for x in unlock if x) and later==sorted(later),'slots open on campaign stages, in order')
        self.assertEqual(unlock,['','pine_02','pine_04'])
        st=start['team']
        open_now=sum(1 for x in unlock if x=='')
        filled=[x for x in [st['lead']]+st['aids'] if x]
        self.assertTrue(st['lead'] and set(filled)<=fieldable and all(x is None for x in ([st['lead']]+st['aids'])[open_now:]),
            'start team: a lead, only heroes a new profile can field, nothing in a locked slot')
        self.assertEqual(sorted(tm['selectable']),sorted(f['heroes']))
        self.assertTrue(set(tm['selectable'])<=set(cl['heroes']) and fieldable<=set(tm['selectable']))
        self.assertEqual(set(tm['gifts'].values())|fieldable,set(tm['selectable'])-{'astra'})
        self.assertEqual(list(tm['gifts']),[x for x in tm['slot_unlock'] if x],'each gift on the stage that opens a slot for it')
    def test_stage_reward(self):
        # KES-C-30: a field win pays at least goal kills x kill_gold + every milestone + the
        # win bonus (1-1 185, 1-2 195); a fought-out loss pays defeat_gold plus its kills.
        b=read('battle')
        p=read('progression')
        st={x['id']:x for x in b['stages']}
        pay=lambda s,k,g:s.get('pay',{}).get(k,p[g])
        win=lambda s:s['goal']['kills']*pay(s,'kill','kill_gold')+len(s['field']['milestones'])*pay(s,'wave','wave_gold')+pay(s,'win','win_gold')
        # KES-C-74 slower coins (about a third less): 1-1 30 x 2 + 3 x 10 + 40 = 130 (was 185),
        # 1-2 40 x 1 + 3 x 10 + 65 = 135 (was 195), 1-4 55 x 1 + 3 x 15 + 70 = 170 (was 260).
        self.assertEqual((win(st['pine_01']),win(st['pine_02'])),(130,135))
        self.assertEqual((st['pine_02']['goal']['kills'],st['pine_02']['pay']['win']),(40,65))
        self.assertEqual(win(st['pine_04']),170)
        self.assertTrue(0<p['defeat_gold']<p['win_gold'])
        b={'stages':json.loads((base/'game'/'tests'/'fixtures'/'wave_stages.json').read_text(encoding='utf-8'))['stages']}
        def count(s):
            return sum(sum(w['units'].values())+sum(sum(g['units'].values()) for g in w.get('extra',[])) for w in s['waves'])
        s=next(x for x in b['stages'] if x['id']=='pine_01')
        enemies=count(s)
        self.assertEqual(enemies,27)
        gold=enemies*p['kill_gold']+len(s['waves'])*p['wave_gold']+p['win_gold']
        self.assertEqual(gold,164)
        # K05a 1-2: 28 enemies (flank archers in wave 2 included) -> 166 gold, 20 xp.
        s2=next(x for x in b['stages'] if x['id']=='pine_02')
        self.assertEqual(count(s2),28)
        self.assertEqual(count(s2)*p['kill_gold']+len(s2['waves'])*p['wave_gold']+p['win_gold'],166)
        w2=s2['waves'][1]
        # K05b 1-3: 25 enemies -> 160 gold, 20 xp; boss wave last.
        s3=next(x for x in b['stages'] if x['id']=='pine_03')
        self.assertEqual(count(s3),25)
        self.assertEqual(count(s3)*p['kill_gold']+len(s3['waves'])*p['wave_gold']+p['win_gold'],160)
        self.assertEqual((s3['waves'][-1]['pattern'],s3['waves'][-1]['units']),('boss',{'ogre':1,'goblin':4}))
        self.assertEqual((w2['pattern'],w2['units'],w2['extra']),('gate',{'guard':3},[{'pattern':'flanks','units':{'archer':2}}]))
    def test_no_fps_counter(self):
        # KES-C-45: the game never shows a frame rate. Nothing shipped reads or prints one
        # (tests may: c32_perf measures frame times), and project.godot does not turn on
        # Godot's FPS print. A number in a phone's corner comes from the phone (developer
        # options), not from the game (docs/plans/C-45.md).
        bad=('get_frames_per_second','TIME_FPS','print_fps','Performance.get_monitor')
        files=sorted((base/'game'/'src').rglob('*.gd'))+sorted((base/'game'/'scenes').glob('*.tscn'))+[base/'game'/'project.godot']
        for f in files:
            t=f.read_text(encoding='utf-8')
            for w in bad:
                self.assertNotIn(w,t,'%s shows or reads the frame rate (%s)'%(f.relative_to(base),w))
        ui=read('ui')
        g=ui['drag_guide']
        self.assertIn(g['stage'],stage_order(read('battle')))
        self.assertTrue(g['drag_px']>0 and g['idle_sec']>0 and g['reach']>0 ); self.assertNotIn('countdown_sec',ui)
        self.assertNotIn('headline_time',ui['text']); self.assertNotIn('reason_time',ui['text']); self.assertNotIn('time',ui['hints'])
        for k in ('guide_drag','confirm_win','headline_hp','headline_quit','defeat_line'):
            self.assertTrue(ui['text'][k],k)
    def test_ui(self):
        u=read('ui')
        b=read('battle')
        f=read('follow')
        ids=[s['id'] for s in b['stages']]
        self.assertIn(u['stage'],ids)
        # K05a: playable stage order starts at the launch stage, follows battle.json order.
        # KES-C-74: the order comes from battle.json chapters, chapter after chapter; every stage
        # in exactly one chapter; a chapter without stages (下一轮开放) only after the real ones.
        order=stage_order(b)
        self.assertEqual(order[0],u['stage'])
        self.assertEqual(order,[i for i in ids if i in order],'stage_order follows battle.json')
        self.assertEqual(len(set(order)),len(order))
        ch=b['chapters']
        self.assertEqual(len({c['id'] for c in ch}),len(ch))
        filled=[bool(c['stages']) for c in ch]
        self.assertEqual(filled,sorted(filled,reverse=True),'placeholder chapters come last')
        self.assertTrue(all(c['name'] for c in ch if c['stages']),'a chapter with stages has a name')
        self.assertEqual(ch[0]['stages'],['pine_01','pine_02','pine_03','pine_04','pine_05'])
        self.assertEqual(len(ch),2); self.assertEqual(ch[1]['stages'],[])
        self.assertGreaterEqual(len(u['text']['chapter_nums']),len(ch))
        self.assertIn('%s',u['text']['chapter_tab']); self.assertTrue(u['text']['chapter_soon'])
        self.assertTrue(set(u['stage_clear'])<=set(ids) and all(u['stage_clear'].values()))
        L=u['layout']
        def inside(r):
            return r[0]>=0 and r[1]>=0 and r[2]>0 and r[3]>0 and r[0]+r[2]<=720 and r[1]+r[3]<=1280
        def overlap(a,b):
            return a[0]<b[0]+b[2] and b[0]<a[0]+a[2] and a[1]<b[1]+b[3] and b[1]<a[1]+a[3]
        def targets(name,taps,clear=()):
            # Every target at least 48 dp (96 px), inside the screen, none overlapping; lines clear of them.
            for r in taps:
                self.assertTrue(inside(r) and r[2]>=96 and r[3]>=96,'%s targets at least 48 dp: %s'%(name,r))
            for i in range(len(taps)):
                for j in range(i+1,len(taps)):
                    self.assertFalse(overlap(taps[i],taps[j]),'%s targets overlap: %s %s'%(name,taps[i],taps[j]))
            for k in clear:
                self.assertTrue(inside(L[k]),k)
                for r in taps:
                    self.assertFalse(overlap(L[k],r),'%s over a %s target'%(k,name))
        rects=[L[k] for k in ('field','top_bar','pause','next_wave','waves','hp','timer','panel','result_panel','result_main',
                              'boss_bar','prepare_faction','prepare_notice','prepare_start','page_bar','page_back','page_title','page_side')]
        rects+=map_rects(L)+list(L['result_sub'].values())
        # KES-C-74: stage rows are laid out from the data (the tallest chapter fits at full
        # height), the chapter tabs sit between the page header and the rows, each tab at least
        # 48 dp wide and the C-79 chip height high.
        ms,mc=L['map_stages'],L['map_chapters']
        most=max(len(c['stages']) for c in ch)
        self.assertTrue(L['map_stage_h']>=96 and most*L['map_stage_h']+(most-1)*L['map_stage_gap']<=ms[3])
        self.assertTrue(L['page_bar'][1]+L['page_bar'][3]<=mc[1] and mc[1]+mc[3]<=ms[1])
        self.assertGreaterEqual((mc[2]-L['map_chapter_gap']*(len(ch)-1))/len(ch),96); self.assertGreaterEqual(mc[3],96)
        rects+=list(L['panel_buttons'].values())+list(L['confirm_buttons'].values())+list(L['choice_cards'].values())
        rects+=list(L['prepare_slots'].values())+L['prepare_cards']
        self.assertEqual(set(L['prepare_slots']),{s['id'] for s in f['slots']})
        self.assertGreaterEqual(len(L['prepare_cards']),len(read('team')['selectable']))
        # KES-C-79: every L1 / L2 page has the same header band: 返回 at the left, the title in the
        # middle, the side button (记录, 重置) at the right end.
        bar=L['page_bar']
        self.assertEqual(bar[:3],[0,0,720])
        for k in ('page_back','page_title','page_side'):
            r=L[k]
            self.assertTrue(r[1]>=bar[1] and r[1]+r[3]<=bar[1]+bar[3],'%s inside the header'%k)
        head=[L['page_back'],L['page_side']]
        targets('header',head)
        self.assertFalse(overlap(L['page_title'],L['page_back']) or overlap(L['page_title'],L['page_side']))
        below=lambda r:r[1]>=bar[1]+bar[3]
        targets('prepare',L['prepare_cards']+list(L['prepare_slots'].values())+[L['prepare_start']]+head,('prepare_faction','prepare_notice'))
        self.assertTrue(all(below(r) for r in L['prepare_cards']+list(L['prepare_slots'].values())),'prepare below the header')
        # Result: one main button, then 重试 / 回据点 (left, right) or 回据点 alone (mid), inside the panel;
        # the reward cells fit the panel above them.
        rp=L['result_panel']
        for r in [L['result_main']]+list(L['result_sub'].values()):
            self.assertTrue(rp[0]<=r[0] and r[0]+r[2]<=rp[0]+rp[2] and rp[1]<=r[1] and r[1]+r[3]<=rp[1]+rp[3],'result button inside the panel: %s'%r)
        self.assertEqual(set(L['result_sub']),{'left','right','mid'})
        targets('result',[L['result_main'],L['result_sub']['left'],L['result_sub']['right']])
        targets('result',[L['result_main'],L['result_sub']['mid']])
        rc=L['result_cells']
        self.assertTrue(rc['per_row']*rc['w']+(rc['per_row']-1)*rc['gap']<=rp[2]-66,'reward cells fit the panel')
        self.assertLessEqual(rc['y']+rc['rows']*(rc['h']+rc['gap']),L['result_main'][1],'reward cells above the buttons')
        for r in rects:
            self.assertTrue(inside(r),r)
        field=L['field']
        bm=battle_map(f)
        self.assertEqual(field[1],bm['screen_origin_y'],'field starts where the ground projection starts')
        # KES-C-102 (design KES-C-94 9.4): the band grew 195 -> 215 and the field moved down 20 with
        # the same map, so the map's last 20 px run past the screen bottom (hero_margin keeps the squad on screen).
        depth=bm['world_size'][1]*bm['y_scale']
        self.assertTrue(field[3]<=depth<=field[3]+20,'field shows the projected map depth less at most the band growth')
        self.assertEqual(L['top_bar'][1]+L['top_bar'][3],field[1])
        # KES-C-89: no bottom bar; the battle map runs to the screen bottom and the stage art keeps
        # its place on the map (painted with the map top at y 140 of the 720x1280 image).
        self.assertNotIn('bottom_bar',L)
        self.assertEqual(field[1]+field[3],1280,'the battle field reaches the screen bottom')
        self.assertEqual(L['stage_bg_y'],bm['screen_origin_y']-140,'stage art moves with the map top')
        # Hero chips: three in the top band, inside the screen, apart, clear of the HUD rows,
        # pause and timer (the boss bar and next wave sit below the band).
        hc=L['hero_chips']; band=L['top_bar']
        chips=[[x,hc['y'],hc['w'],hc['h']] for x in hc['x']]
        self.assertEqual(len(chips),3)
        for i,c in enumerate(chips):
            self.assertTrue(inside(c) and c[1]>=band[1] and c[1]+c[3]<=band[1]+band[3],'hero chip in the top band: %s'%c)
            for k in ('waves','hp','timer','pause','xp_bar','boss_bar','next_wave'):
                self.assertFalse(overlap(c,L[k]),'hero chip over %s'%k)
            for d in chips[i+1:]:
                self.assertFalse(overlap(c,d),'hero chips overlap')
        self.assertTrue(2*hc['r']<=hc['h'] and hc['tag_h']+hc['bar_h']<=hc['h'] and hc['crop'][2]*2<=2*hc['r']+4)
        self.assertTrue(0<hc['status_px']<=hc['bar_h']+4,'倒下 line keeps to the bar row (V-304)')
        self.assertGreaterEqual(hc['tag_h'],30,'试用 tag as tall as the other tags (V-301: 24 swallowed its 18 px text)')
        for k in ('boss_bar','next_wave'):
            self.assertGreaterEqual(L[k][1],field[1],k+' below the HUD band')
        # A hero at the hero_margin edges: its 32 px sprite at x3 (15 art px left of the foot pivot at
        # most, 4 below it) and the HP bar over it (about 102 px up) stay on screen and below the band.
        side,top,bottom=bm['hero_margin']
        self.assertGreaterEqual(bm['screen_origin_y']+top*bm['y_scale']-102,band[1]+band[3],'hero below the band at the top edge')
        self.assertGreaterEqual(side,45,'hero sprite on screen at the side edges')
        self.assertLessEqual(bm['screen_origin_y']+(bm['world_size'][1]-bottom)*bm['y_scale']+12,1280,'hero on screen at the bottom edge')
        self.assertTrue(L['pause'][2]>=96 and L['pause'][3]>=96,'pause button at least 48 dp')
        self.assertEqual(set(L['panel_buttons']),{'resume','control','lift','sfx','fx','retry','quit'})
        for r in L['panel_buttons'].values():
            self.assertGreaterEqual(r[3],96,'pause buttons at least 48 dp: %s'%r)
        # KES-C-64: floating stick as the default control, finger follow kept as a setting.
        self.assertIn(u['control_default'],('stick','finger'))
        st=u['stick']
        self.assertTrue(0<=st['dead_px']<st['radius_px']<=200 and isinstance(st['follow'],bool) and 0<st['knob_px']<st['radius_px'],st)
        for k in ('control_stick','control_finger','guide_stick'):
            self.assertTrue(u['text'][k],k)
        # KES-C-37: the low effects switch sits on the pause panel, all buttons inside it.
        pn=L['panel']
        for r in L['panel_buttons'].values():
            self.assertTrue(pn[0]<=r[0] and r[0]+r[2]<=pn[0]+pn[2] and pn[1]<=r[1] and r[1]+r[3]<=pn[1]+pn[3],'pause button inside the panel: %s'%r)
        pb=sorted(L['panel_buttons'].values(),key=lambda r:r[1])
        for a,b2 in zip(pb,pb[1:]):
            self.assertLessEqual(a[1]+a[3],b2[1],'pause buttons do not overlap')
        self.assertIsInstance(u['low_fx_default'],bool)
        self.assertTrue(u['text']['fx_full'] and u['text']['fx_low'])
        self.assertEqual(set(L['confirm_buttons']),{'yes','no'})
        self.assertEqual(set(L['choice_cards']),set(b['wave_choice']['options']))
        self.assertEqual(len(L['hero_chips']['x']),len(f['slots']))
        self.assertTrue(all(v>0 for v in u['fx'].values()))
        # KES-C-31: one colour and one banner name per boss kit phase.
        nph=max(len(k['phases']) for k in b['boss_kits'].values())
        self.assertTrue(len(u['boss']['phase_colors'])>=nph and len(u['boss']['phase_names'])>=nph and all(u['boss']['phase_names']))
        self.assertTrue(u['text']['boss_down'])
        self.assertRegex(u['boss']['move_color'],'^[0-9a-f]{6}$','KES-C-51 boss walk hint colour')
        self.assertTrue(0<u['fx']['circle_dim_alpha']<=1)
        # KES-C-90 enemy normal attack marks: physical (light claws, gold rim) and magic (violet) colours.
        ma=u['mob_attack']
        self.assertEqual(set(ma),{'physical','physical_edge','magic','magic_core','number_size','claw_px','claw_width','claws','burst_px','bolt_px','bolt_trail','charge_px'})
        for k in ('physical','physical_edge','magic','magic_core'): self.assertRegex(ma[k],r'^[0-9a-f]{6}$')
        self.assertNotEqual(ma['physical'],ma['magic'])
        self.assertTrue(all(isinstance(ma[k],int) and ma[k]>0 for k in ('number_size','claw_px','claw_width','claws','burst_px','bolt_px','bolt_trail','charge_px')))
        # PM V-300: neither hit mark is white (the KES-C-65 hit flash is) and both are big enough to read at full size.
        self.assertFalse({'f2ece4','ffffff'}&{ma['physical'],ma['physical_edge'],ma['magic']})
        self.assertTrue(ma['claw_px']>=40 and ma['burst_px']>=48 and ma['bolt_px']>=8 and u['fx']['mob_hit_sec']>=0.4)
        self.assertTrue(set(b['units'])<=set(u['unit_names']))
        self.assertTrue(set(u['hints'])<=set(b['units'])|{'time'})
        t=u['text']
        # K05b: every stage playable in order (five since KES-C-39); one map node per stage; star labels.
        self.assertEqual(order,ids)
        self.assertEqual(len(L['result_star_x']),3)
        self.assertEqual(t['star_hp'],'无人倒下'); self.assertIn('%d',t['star_time']); self.assertIn('%d',t['best'])
        for k in ('pause','resume','retry','quit','next_wave','victory','defeat','reward','gold','xp','first_clear','yes','no','next_stage','stage_label',
                  'map','chapter_tab','chapter_soon','star_clear','sfx_on','sfx_off'):
            self.assertTrue(t[k],k)
        for k in b['wave_choice']['options']:
            self.assertTrue(t[k] and t[k+'_desc'],k)
        for k in ('hp','quit','clear'):   # KES-C-66: no 'time' reason
            self.assertTrue(t['reason_'+k],k)
        for k in ('duplicate','lead_missing','unavailable','unknown','too_many'):
            self.assertTrue(t['team_err_'+k],k)
        for k in ('team','prepare_title','start','back','slot_lead','slot_left','slot_right','slot_empty','loan','in_team',
                  'no_trigger','banner','faction_pair','faction_none','team_pick_slot'):
            self.assertTrue(t[k],k)
        names=u['font_names']
        self.assertTrue(names and all(isinstance(n,str) and n.strip() for n in names),'font_names are non-empty strings')
        self.assertEqual(len(set(names)),len(names),'font_names unique')
        self.assertIsInstance(u['sfx_default'],bool)
        # K03d bundled font: OFL text beside it, kept as a raw file so exports carry it.
        # KES-C-37: font_file is the Fusion Pixel 12 px font, the Noto subset its fallback.
        for key in ('font_file','font_fallback_file'):
            self.assertTrue(u[key].startswith('res://assets/fonts/'))
            font=base/'game'/u[key].removeprefix('res://')
            self.assertTrue(font.is_file() and font.read_bytes()[:4]==b'\x00\x01\x00\x00','%s is a TrueType file'%key)
            self.assertIn('SIL Open Font License',(font.parent/'OFL.txt').read_text(encoding='utf-8'))
            self.assertIn('importer="keep"',(font.parent/(font.name+'.import')).read_text(encoding='utf-8'))
        self.assertIn('fusion-pixel',u['font_file'])
        self.assertEqual(u['font_pixel'],12,'Fusion Pixel 12 px grid')
        # The pixel font lacks these; the texts avoid them (font.json missing_in_source).
        missing=json.loads((base/'art'/'source'/'pixelart'/'font'/'font.json').read_text(encoding='utf-8'))['missing_in_source']
        texts=json.dumps(u['text'],ensure_ascii=False)+json.dumps(u['hints'],ensure_ascii=False)+json.dumps(u['unit_names'],ensure_ascii=False)
        self.assertEqual([c for c in missing if c in texts],[],'ui.json texts only use characters the pixel font has')
        # K06a: save notices, the map wallet line and the notice panel; the session-only first
        # clear switch is gone (the profile books first clears).
        self.assertNotIn('first_clear_once_per_session',u)
        for k in ('recovered','reset','newer','team','failed'):
            self.assertTrue(t['save_'+k],k)
        self.assertTrue(t['notice_ok'])
        np,ok=L['notice_panel'],L['notice_ok']
        self.assertTrue(inside(np) and ok[2]>=96 and ok[3]>=96,'notice button at least 48 dp')
        self.assertTrue(np[0]<=ok[0] and ok[0]+ok[2]<=np[0]+np[2] and np[1]<=ok[1] and ok[1]+ok[3]<=np[1]+np[3],'知道了 inside the notice panel')
        # KES-C-79 选关 (L1): the header, the chapter tab, one row per stage, 出战.
        # KES-C-74: the rows of the tallest chapter and one tab per chapter instead of fixed rects.
        nodes=stage_rects(L,max(len(c['stages']) for c in ch))
        tabs=chapter_rects(L,len(ch))
        targets('map',nodes+tabs+[L['map_go']]+head)
        self.assertTrue(all(below(r) for r in nodes+tabs),'map below the header')
        for k in ('go_stage','boss_tag','stage_need'):
            self.assertTrue(t[k],k)
        p=read('progression')
        for k in ('coins','scrap','xp','max_level','points','prereq','maxed','pair','badge','locked','not_owned','unknown','nothing',
                  'count','max_quality','merge_badge','keep_badge','none','equipped','worn','nothing_better'):
            self.assertTrue(t['grow_err_'+k],k)
        tm=read('team')
        # KES-C-79 英雄 (L1, replaces the growth screen; KES-C-60 slots): a tab per selectable hero,
        # the overview, the three slots, a bag cell per gear, the detail area with its one action,
        # 工坊 and 一键换装.
        self.assertGreaterEqual(len(L['hero_tabs']),len(tm['selectable']))
        self.assertEqual(set(L['hero_slots']),set(p['slots']))
        self.assertEqual(len(L['hero_bag']),len(p['gear']))
        ha=L['hero_act']
        self.assertTrue(L['hero_detail'][0]<=ha[0] and ha[0]+ha[2]<=L['hero_detail'][0]+L['hero_detail'][2]
                        and L['hero_detail'][1]<=ha[1] and ha[1]+ha[3]<=L['hero_detail'][1]+L['hero_detail'][3],'the action sits in the detail area')
        # KES-C-102 (design KES-C-94 9.1): hero cards, the 概览 / 技能 / 装备 switch (chip height, as the
        # map's chapter tabs), one body per tab under it, 工坊 and 技能天赋 at the bottom. Each tab's
        # targets with the shared ones: at least 48 dp, inside the screen, apart.
        seg=L['hero_seg']
        self.assertEqual(list(seg),['overview','skills','gear'])
        shared=L['hero_tabs']+[L['hero_ws'],L['hero_talent']]+head
        for r in seg.values():
            self.assertTrue(inside(r) and r[3]>=56 and r[2]>=96,'segment %s'%r)
            for c in L['hero_tabs']:
                self.assertGreaterEqual(r[1],c[1]+c[3]+12,'segment under the hero cards (lift and the white triangle)')
        body_top=max(r[1]+r[3] for r in seg.values())
        body_end=min(L['hero_ws'][1],L['hero_talent'][1])
        gear=list(L['hero_slots'].values())+L['hero_bag']+[ha,L['hero_auto']]
        targets('hero page · 装备',shared+gear,('hero_bag_title','hero_notice'))
        skills=L['hero_sk_rows']+L['hero_sk_spare']
        targets('hero page · 技能',shared+skills,())
        self.assertTrue(L['hero_sk_handle']>=48 and all(L['hero_sk_handle']<r[2] for r in L['hero_sk_rows']),'handle inside a slot row')
        self.assertEqual(len(L['hero_sk_rows']),read('classes')['slots'])
        for k in ('hero_overview','hero_stats_box','hero_talent_box','hero_sk_box','hero_sk_spare_box','hero_sk_detail'):
            self.assertTrue(inside(L[k]) and L[k][1]>=body_top and L[k][1]+L[k][3]<=body_end,k)
        for a,b in (('hero_overview','hero_stats_box'),('hero_stats_box','hero_talent_box'),('hero_sk_box','hero_sk_spare_box'),('hero_sk_spare_box','hero_sk_detail')):
            self.assertFalse(overlap(L[a],L[b]),'%s %s'%(a,b))
        for r in gear+skills:
            self.assertTrue(r[1]>=body_top and r[1]+r[3]<=body_end,'tab body target between the switch and the bottom buttons: %s'%r)
        sr=L['hero_stat_rows']
        self.assertTrue(sr['y']+5*sr['h']+4*sr['gap']<=L['hero_stats_box'][1]+L['hero_stats_box'][3],'ten stats in two columns of five')
        self.assertTrue(all(below(r) for r in L['hero_tabs']),'hero tabs below the header')
        self.assertEqual(set(u['slot_icons']),set(p['slots']))
        self.assertEqual((t['hero_star_line'].count('%s'),t['hero_free_q'].count('%s'),t['hero_free_q'].count('%d')),(3,1,1))
        for k in ('hero_free_head','hero_free','hero_worn_by','hero_none','hero_auto','hero_ok_equip','hero_ok_take',
                  'hero_ok_unequip','hero_ok_auto','ws_ok_onto','bag','equip','unequip','craft','shard_full'):
            self.assertTrue(t[k],k)
        self.assertEqual(t['hero_ok_take'].count('%s'),3)
        # C-33 workshop (KES-C-79: the hero page's L2): one cell per normal template and quality
        # (row-major), 拆解 and 合成 at the bottom, the header's 返回.
        normal=[g[0] for g in p['gear'] if g[2] in p['normal_slots']]
        self.assertEqual(len(L['ws_cells']),len(normal)*len(p['qualities']))
        targets('workshop',L['ws_cells']+[L['ws_merge'],L['ws_dismantle']]+head,('ws_detail','ws_notice'))
        self.assertTrue(all(below(r) for r in L['ws_cells']),'workshop below the header')
        for k in ('workshop','ws_info','ws_count','ws_merge','ws_merge_cost','ws_dismantle','ws_dismantle_gain','ws_next','ws_top','ws_pick',
                  'ws_ok_merge','ws_ok_dismantle','fx_extra'):
            self.assertTrue(t[k],k)
        fxkeys={k for v in list(p['gear_fx'].values())+list(p['gear_extra'].values()) for k in v if not isinstance(v[k],(list,str))}
        for k in fxkeys:
            if k in ('twin_skill','bomb_skills','chain_kinds','delay','ratio','extra_jumps','last_decay','range_add'):
                continue
            self.assertIn('fx_'+k,t,'workshop text for effect key %s'%k)
        self.assertEqual(len(u['quality_colors']),len(p['qualities']))
        # KES-C-100 gear screens (design KES-C-95 v2 section 11, plan A; new gear switched on).
        gc=read('gear')
        concepts_k=set(v for k,v in u['icon_concepts'].items() if k!='note')
        self.assertEqual(u['kit_quality_colors'],['e8eef4','5aa9ff','ffd94a','6fdc6f','ff9b2f'])
        self.assertEqual(set(u['kit_slot_icons']),set(gc['slots']))
        self.assertTrue(set(u['kit_slot_icons'].values())<=concepts_k,'slot icons are in the one-icon-one-concept table')
        self.assertEqual(len(set(u['kit_slot_icons'].values())),len(gc['slots']),'one icon per slot')
        for k in ('kit_short','kit_stat_names'):
            self.assertTrue(all(isinstance(v,str) and v for v in u[k].values()),k)
        stat_keys={a['stat'] for a in gc['affixes'].values()}-{'res_all'}
        self.assertTrue(stat_keys<=set(u['kit_short']),'a short name for every affix stat: %s'%(stat_keys-set(u['kit_short'])))
        # KES-C-138: a comparison chip holds "<short> <value>" at 24 px in about 150 px (CJK 24, the rest 12), so a
        # percentage stat's short name is at most two characters ("+10.3%" is six); 击杀回血 shows whole HP.
        pct={a['stat'] for a in gc['affixes'].values() if a.get('dec',0)>=3}
        for k in pct:
            self.assertTrue(len(u['kit_short'][k])*24+12+6*12<=150,'%s: %s too long for a chip'%(k,u['kit_short'][k]))
        ss={k:v for k,v in u['kit_stat_school'].items() if k!='note'}
        self.assertEqual(ss,{'heal_bonus':'heal','heal_crit':'heal','burn_pct':'fire','chill_pct':'frost'})
        self.assertTrue(all('kit_school_'+v in u['text'] for v in ss.values()))
        base_keys={k for t in gc['types'].values() for k in t['base']}
        self.assertTrue(base_keys<=set(u['kit_stat_names']),'a name for every base stat')
        # The paper doll: four slots down each side of the hero, between the switch and the bottom row.
        D=L['kit_doll']
        self.assertEqual(set(D),set(gc['slots']))
        self.assertTrue(all(D[x][0]<D['neck'][0] for x in ('head','shoulder','chest','feet')),'头 肩膀 衣服 鞋子 on the left')
        self.assertEqual(sorted(D,key=lambda x:(D[x][0],D[x][1])),['head','shoulder','chest','feet','neck','ring','main','off'],'the design order down each side')
        doll=list(D.values())+[L['kit_auto'],L['kit_team']]     # KES-C-137: 一键换装 and 全队换装 side by side
        targets('hero page · 装备 (paper doll)',L['hero_tabs']+[L['hero_ws'],L['hero_talent']]+head+doll,('kit_notice','kit_set','kit_two_hand'))
        for r in doll+[L['kit_figure'],L['kit_set'],L['kit_two_hand'],L['kit_notice']]:
            self.assertTrue(r[1]>=body_top and r[1]+r[3]<=body_end,'doll piece between the switch and the bottom row: %s'%r)
        fig=L['kit_figure']
        self.assertTrue(max(D[x][0]+D[x][2] for x in ('head','shoulder','chest','feet'))<=fig[0] and fig[0]+fig[2]<=D['neck'][0],'the hero between the columns')
        ks=L['kit_stats']
        self.assertTrue(ks['y'][0]>=L['kit_set'][1]+L['kit_set'][3] and ks['y'][1]+ks['h']<=L['kit_notice'][1] and ks['x'][2]+ks['w']<=696,'six numbers under the set line')
        # KES-C-140 the result's 全部换上 row (under 本局拾取) and its place beside the chest's one card: inside the
        # result panel, the button on the row's right end, apart from the card; its texts.
        W,C,rp=L['kit_wear'],L['kit_chest'],L['result_panel']
        self.assertTrue(rp[0]<W['x'] and W['x']+W['w']<rp[0]+rp[2] and W['btn_w']<W['w']//2 and W['btn_h']<=W['h'],'全部换上 row inside the panel: %s'%W)
        card_end=W['side_cx']+C['card_w']/2
        self.assertTrue(card_end<=W['side_x'] and W['side_x']+W['side_w']<rp[0]+rp[2] and W['side_btn_h']<=C['card_h'] and W['side_cx']-C['box_w']/2>rp[0],
            '全部换上 beside the chest: %s'%W)
        self.assertEqual(W['haul_h'],56,'the 本局拾取 strip height as battle_view draws it')
        for k in ('kit_wear_line','kit_wear_all','kit_wear_done','kit_wear_side','kit_wear_side_done'):
            self.assertTrue(u['text'][k],k)
        self.assertTrue(u['text']['kit_wear_line'].startswith('▲') and u['text']['kit_wear_side'].startswith('▲'),'the count line starts with the triangle the view draws')
        # The item detail and the other popups: their targets inside the box, at least 48 dp, apart.
        P=L['kit_item']
        def within(r,box):
            return box[0]<=r[0] and r[0]+r[2]<=box[0]+box[2] and box[1]<=r[1] and r[1]+r[3]<=box[1]+box[3]
        for row in ([P['left'],P['right'],P['lock']],[P['wide'],P['lock']],P['heroes']+[P['lock']]):
            targets('item detail',row)
            self.assertTrue(all(within(r,P['panel']) for r in row),'detail buttons inside the panel')
        self.assertTrue(inside(P['panel']) and P['rows_y']>P['lock'][1]+P['lock'][3]-40 and P['row_h']>=36)
        K=L['kit_pick']
        targets('slot list',[K['worn'],K['close']]+K['cells'])
        self.assertTrue(all(within(r,K['panel']) for r in [K['worn'],K['close']]+K['cells']))
        for box,taps in ((L['kit_confirm']['box'],[L['kit_confirm']['no'],L['kit_confirm']['yes']]),
                         (L['kit_filter_box'],L['kit_filter_cells']),
                         (L['kit_quick']['panel'],L['kit_quick']['rows']+[L['kit_quick']['keep'],L['kit_quick']['no'],L['kit_quick']['yes']])):
            targets('gear popup',taps)
            self.assertTrue(inside(box) and all(within(r,box) for r in taps),'popup targets inside their box')
        self.assertEqual(len(L['kit_filter_cells']),1+len(gc['slots']),'全部 and the eight slots')
        self.assertEqual(len(L['kit_quick']['rows']),len(gc['bag']['quick_sell']))
        # KES-C-139: the 已锁定 line between 保留更好的 and the buttons.
        Q=L['kit_quick']
        self.assertTrue(Q['keep'][1]+Q['keep'][3]<Q['locked_y']-16 and Q['locked_y']+16<Q['no'][1] and t['kit_keep_better'].count('%d')==1)
        self.assertTrue(t['haul_auto_sold'].count('%d')==2 and t['haul_both_sold'].count('%d')==3)
        # 概率: one row per published quality (top 96, 66 apart, 56 high), 关闭 under the last one (review V-334).
        ob,oc=L['kit_odds_box'],L['kit_odds_close']
        nrows=sum(1 for x in gc['market']['odds'] if x>0)
        self.assertTrue(inside(ob) and within(oc,ob) and oc[2]>=96 and oc[3]>=96)
        self.assertLessEqual(ob[1]+96+(nrows-1)*66+56,oc[1],'关闭 under the last odds row')
        # 背包 and 市场 (L2 of the hero page): 40 cells, the header's 返回.
        self.assertEqual(len(L['kit_grid']),gc['bag']['size'])
        self.assertEqual(len(L['kit_mgrid']),gc['bag']['size'])
        targets('背包',[L['page_back'],L['kit_stash_take'],L['kit_filter_btn'],L['kit_sort_btn'],L['kit_quick_btn']]+L['kit_grid'],())
        self.assertTrue(within(L['kit_stash_take'],L['kit_stash']) and below(L['kit_stash']))
        tabs_m=list(L['kit_mtabs'].values())
        targets('市场 · 赌博',[L['page_back'],L['kit_odds'],L['kit_refresh']]+L['kit_shelf'],('kit_mnotice',))
        targets('市场 · 卖出',[L['page_back'],L['kit_msel_wb'],L['kit_msell']]+L['kit_mgrid'],('kit_mpicked',))
        self.assertEqual(len(L['kit_shelf']),gc['market']['shelf'])
        for r in tabs_m:
            self.assertTrue(inside(r) and r[3]>=56 and r[2]>=96 and below(r),'market tab %s (chip height, as the hero page switch)'%r)
            for x in [L['kit_msel_wb']]+L['kit_shelf']+L['kit_mgrid']:
                self.assertFalse(overlap(r,x),'market tab over a target')
        # The result's chest (design 11.5): two cards side by side inside the result panel.
        C=L['kit_chest']; rp=L['result_panel']
        self.assertTrue(2*C['card_w']+C['gap']<=rp[2]-60 and C['card_y']+C['card_h']<=C['h'] and C['box_w']<=rp[2])
        self.assertTrue(C['y']>=L['result_cells']['y']+48 and C['y']+C['h']<=L['result_main'][1],'the chest under the reward chips, above the buttons')
        for k in ('market','kit_sell','kit_equip','kit_give','kit_keep','kit_take','kit_quick','kit_buy','kit_chest','kit_boss_chest','kit_chest_tap',
                  'kit_odds_title','kit_tab_gamble','kit_tab_sell','kit_pick_wb','kit_sold','kit_free','kit_close','kit_cancel'):
            self.assertTrue(t[k],k)
        for k,n in (('kit_give',1),('kit_why_school',2),('kit_ok_take',3),('kit_ok_sell',2),('kit_set_miss',3),('kit_pick_title',2),('kit_card_sub',2)):
            self.assertEqual(t[k].count('%s')+t[k].count('%d'),n,k)
        for k in ('bag_count','drop_stash','drop_sold','drop_stash_tag','grow_err_bag_full','grow_err_unique','grow_err_off'):
            self.assertTrue(t[k],k)
        self.assertTrue(t['grow_ok_craft'])
        self.assertNotIn('grow_ok_level',t)
        for s in p['slots']:
            self.assertTrue(t['slot_'+s],s)
        for k in ('drops','drop_new','drop_scrap'):
            self.assertTrue(t[k],k)
        # KES-C-52: a team wipe holds the result panel back briefly (real seconds, at most 3).
        self.assertTrue(isinstance(u['wipe_result_delay_sec'],(int,float)) and 0<=u['wipe_result_delay_sec']<=3)
        # KES-C-79 据点 (L0): the level badge, 设置, the chapter card, 编队, one card per team slot,
        # 出战 and the five tabs (英雄, 天赋, 据点, 酒馆, 图鉴) along the bottom, in that order.
        self.assertEqual(set(L['home_heroes']),{s['id'] for s in f['slots']})
        self.assertEqual(u['tabs'],['hero','talent','home','tavern','codex'])
        self.assertEqual(set(L['home_tabs']),set(u['tabs']))
        self.assertEqual(set(u['tab_icons']),set(u['tabs']))
        tabs=[L['home_tabs'][k] for k in u['tabs']]
        self.assertTrue(all(a[0]+a[2]<=b2[0] and a[1]==b2[1] for a,b2 in zip(tabs,tabs[1:])),'tabs left to right in one row')
        tb=L['home_tab_bar']
        self.assertTrue(all(r[1]>=tb[1] and r[1]+r[3]<=tb[1]+tb[3] for r in tabs),'tabs inside the tab bar')
        hm=list(L['home_heroes'].values())+[L['home_'+k] for k in ('level','settings','chapter','team','go')]
        targets('home',hm+tabs,('home_team_title',))
        for r in hm:
            self.assertLessEqual(r[1]+r[3],tb[1],'home targets above the tab bar: %s'%r)
        for r in L['home_chips']:
            self.assertTrue(inside(r))
            for r2 in hm:
                self.assertFalse(overlap(r,r2),'resource chip over a home target')
        for k in ('home_title','home_go','home_team','home_team_title','home_level','home_chapter','to_home','settings_title','close'):
            self.assertTrue(t[k],k)
        for k in u['tabs']:
            self.assertTrue(t['tab_'+k],k)
        # L3 popups: 设置 (switches, KES-C-103 集合 side, dev pool, 关闭) in its own taller panel.
        pn=L['settings_panel']
        self.assertTrue(pn[1]>=0 and pn[1]+pn[3]<=1280 and pn[0]>=0 and pn[0]+pn[2]<=720)
        # KES-C-120: a music and a sound volume row (-, the bar, +) under the sound switch.
        # KES-C-139: 结算时自动卖 (auto_sell) under the 集合 side.
        self.assertEqual(set(L['settings_buttons']),{'control','lift','sfx','music_down','music_up','sfx_down','sfx_up','fx','huddle','auto_sell','dev','back'})
        self.assertTrue(t['auto_sell'].count('%s')==1 and all(t['auto_sell_'+m['id']] for m in gc['bag']['auto_sell']['modes']))
        self.assertEqual(set(L['settings_volume']),{'music','sfx'})
        for k,bar in L['settings_volume'].items():
            dn,up=L['settings_buttons'][k+'_down'],L['settings_buttons'][k+'_up']
            self.assertTrue(dn[1]==bar[1]==up[1] and dn[0]+dn[2]<=bar[0] and bar[0]+bar[2]<=up[0],k)
            self.assertTrue(t['volume_'+k],k)
        sb=list(L['settings_buttons'].values())+list(L['settings_volume'].values())
        for i,r in enumerate(sb):
            self.assertTrue(pn[0]<=r[0] and r[0]+r[2]<=pn[0]+pn[2] and pn[1]<=r[1] and r[1]+r[3]<=pn[1]+pn[3] and r[3]>=96,'设置 button inside the panel: %s'%r)
            for r2 in sb[i+1:]:
                self.assertFalse(overlap(r,r2))
        self.assertNotIn('level_panel',L)       # KES-C-101: the expedition level popup is gone
        # Colour groups (docs/05): every colour a hex, one meaning per colour inside each group.
        cg=u['colors']
        self.assertEqual(set(cg)-{'note'},{'button','edge','bar','remind'})
        for g in ('button','edge','bar','remind'):
            vals=list(cg[g].values())
            self.assertTrue(all(re.fullmatch('[0-9a-f]{6}',v) for v in vals),g)
            self.assertEqual(len(set(vals)),len(vals),'%s: one colour per meaning'%g)
        self.assertEqual(set(cg['button']),{'primary','secondary','normal','danger','off'})
        self.assertEqual(set(cg['bar']),{'ally','enemy','xp','pity'})
        self.assertEqual(set(cg['remind']),{'dot','new','trial'})
        # KES-C-71 图鉴 page (KES-C-79 codex, L1): under the shared header, a tile per entry under
        # the detail panel, every target at least 48 dp and none overlapping; the detail's parts
        # inside it; its texts.
        bt=L['bestiary_tiles']+[L['page_back']]
        det=L['bestiary_detail']
        def within(a,b): return b[0]<=a[0] and a[0]+a[2]<=b[0]+b[2] and b[1]<=a[1] and a[1]+a[3]<=b[1]+b[3]
        self.assertGreaterEqual(len(L['bestiary_tiles']),len(read('bestiary')['entries']),'a tile for every bestiary entry')
        for i,r in enumerate(bt):
            self.assertTrue(inside(r) and r[2]>=96 and r[3]>=96,'bestiary targets at least 48 dp: %s'%r)
            self.assertFalse(overlap(r,det) or overlap(r,L['bestiary_count']) or (r is not L['page_back'] and overlap(r,L['page_bar'])),'bestiary target over the detail: %s'%r)
            for r2 in bt[i+1:]:
                self.assertFalse(overlap(r,r2),'bestiary targets overlap: %s %s'%(r,r2))
        for k in ('bestiary_portrait','bestiary_name','bestiary_kind','bestiary_where','bestiary_desc','bestiary_tip'):
            self.assertTrue(within(L[k],det),'%s inside the detail panel'%k)
        for a,b in (('bestiary_name','bestiary_kind'),('bestiary_kind','bestiary_where'),('bestiary_where','bestiary_desc'),
                    ('bestiary_portrait','bestiary_desc'),('bestiary_portrait','bestiary_tip'),('bestiary_desc','bestiary_tip')):
            self.assertFalse(overlap(L[a],L[b]),'%s over %s'%(a,b))
        for k in ('bestiary_count','bestiary_detail'):
            self.assertGreaterEqual(L[k][1],L['page_bar'][1]+L['page_bar'][3],'%s under the page header'%k)
        for k in ('beast_unknown_name','beast_unknown','beast_mob','beast_boss'):
            self.assertTrue(t[k],k)
        for k in ('beast_where','beast_tip'):
            self.assertEqual(t[k].count('%s'),1,k)
        self.assertEqual(t['beast_count'].count('%d'),2)
        # KES-C-102 big tree (design KES-C-94 9.2 plan A): the header (返回, hero, points chip, 重置), the
        # canvas between the header and the detail area, the mini map on its left edge, the notice
        # line at the canvas bottom, the one main button under the detail area; no page tabs.
        cv=L['tree_canvas']
        self.assertTrue(inside(cv) and cv[1]>=L['page_bar'][1]+L['page_bar'][3],'canvas under the header')
        for k in ('tree_map','tree_notice'):
            r=L[k]
            self.assertTrue(cv[0]<=r[0] and r[0]+r[2]<=cv[0]+cv[2] and cv[1]<=r[1] and r[1]+r[3]<=cv[1]+cv[3],k+' inside the canvas')
        self.assertFalse(overlap(L['tree_map'],L['tree_notice']))
        dp,act=L['tree_detail'],L['tree_act']
        self.assertTrue(cv[1]+cv[3]<=dp[1] and dp[1]+dp[3]<=act[1] and act[1]+act[3]<=1280,'canvas, detail, button top to bottom')
        self.assertTrue(act[2]>=96 and act[3]>=96,'tree button at least 48 dp')
        targets('tree header',[L['page_back'],L['tree_hero'],L['page_side']],('tree_points',))
        self.assertTrue(L['tree_points'][1]>=L['page_bar'][1] and L['tree_points'][1]+L['tree_points'][3]<=L['page_bar'][1]+L['page_bar'][3])
        tv=L['tree_view']
        self.assertTrue(0<tv['zoom'][0]<=1.0<=tv['zoom'][1] and 0<tv['base']<=1.0 and 0<tv['lit_at']<1 and tv['slop']>0 and tv['wheel']>1)
        self.assertEqual(set(tv['sizes']),{'skill','passive','enhance','variant','key','legend'})
        tt=read('talent_trees')
        for c in tt['trees'].values():
            xs=[n['pos'][0] for n in c['nodes']]
            # Every node on screen at zoom 1 (left of the trunk scaled by base, clear of the mini map).
            lo=tv['trunk_x']+(min(xs)-tt['trunk_x'])*tv['base']; hi=tv['trunk_x']+(max(xs)-tt['trunk_x'])*tv['base']
            self.assertTrue(lo-tv['sizes']['variant']/2>=L['tree_map'][0]+L['tree_map'][2] and hi+tv['sizes']['variant']/2<=720,'tree on screen at zoom 1: %s..%s'%(lo,hi))
        tc=L['tree_confirm']
        targets('tree reset confirm',[tc['no'],tc['yes']],())
        self.assertLess(tc['no'][0],tc['yes'][0],'取消 left, 重置 right (design 9.6)')
        for r in (tc['no'],tc['yes']):
            self.assertTrue(tc['box'][0]<=r[0] and r[0]+r[2]<=tc['box'][0]+tc['box'][2] and tc['box'][1]<=r[1] and r[1]+r[3]<=tc['box'][1]+tc['box'][3])
        self.assertNotIn('tree_bar',L)
        for k in ('tree_points','tree_hero','tree_page','tree_hub','tree_meta','tree_needs_skill','tree_slot','tree_slot_none','tree_btn_learn','tree_btn_up',
                  'tree_btn_light','tree_btn_swap','tree_btn_full','tree_btn_short','tree_btn_dark','tree_btn_locked','tree_confirm','tree_confirm_note',
                  'tree_ok_rank','tree_ok_switch','tree_ok_reset','skill_line','hero_level','hero_level_max','hero_desc','save_wiped','notice_ok_wiped',
                  'grow_err_hub','grow_err_req','grow_err_hero','grow_err_not_learned','grow_err_points','grow_err_maxed')+tuple('tree_kind_'+k for k in ('skill','enhance','variant','passive','key','legend')):
            self.assertTrue(t[k],k)
        self.assertEqual((t['tree_points'].count('%d'),t['tree_hub'].count('%d'),t['tree_ok_rank'].count('%'),t['tree_ok_reset'].count('%d'),
            t['tree_confirm_note'].count('%'),t['grow_err_hub'].count('%d'),t['skill_line'].count('%')),(2,2,3,1,2,2,5))
        for k in ('tree_title','tree_free','tree_wing','tree_pair','tree_redone','tree_reset','level_title','grow_ok_level'):
            self.assertNotIn(k,t,'KES-C-101: %s (三翼星盘, 远征团等级) is gone'%k)
        icons=u['talent_icons']
        self.assertEqual({k for k in icons if k!='note'},{'_skill','_enhance','_variant','_passive','_key','_legend','_default'})
        self.assertTrue(all(v in u['icon_concepts'].values() for k,v in icons.items() if k!='note'),'tree icons from the icon table (KES-C-79)')
        # KES-C-102 (design KES-C-94 section 10): number colours by school, mint for our hints, warn red apart.
        sc=u['school_colors']
        self.assertEqual({k:v for k,v in sc.items() if k!='note'},{'physical':'ffd23f','frost':'6cc8ff','fire':'ff8a1f','arcane':'b98cff',
            'nature':'62d36b','heal':'3fe8b0','ally_hint':'62feda','warn':'e03b3b'})
        self.assertTrue(set(read('combat')['schools'])-{'shadow','holy'}<=set(sc),'a colour for every open school')
        self.assertIn('mana',u['hero_bar'])
        # KES-C-102: what the hero page and the tree say about each class skill: one glyph, the 3 and 5
        # level milestones, {field} placeholders the skill row has.
        info=u['skill_info']; ab=read('abilities')['abilities']
        skills={sk for c in read('classes')['classes'].values() for sk in c['skills']}
        self.assertEqual({k for k in info if k!='note'},skills,'skill_info for every class skill')
        for sk in skills:
            it=info[sk]
            self.assertTrue(set(it)<={'glyph','target','cond','extra','effect','ms'} and len(it['glyph'])==1 and set(it['ms'])=={'3','5'},sk)
            self.assertEqual(set(ab[sk].get('milestones',{})),{'3','5'},sk)
            texts=[it.get('target',''),it.get('effect','')]+[x[1] for x in it.get('extra',[])]
            for line in texts:
                for f,_ in re.findall(r'\{([a-z_]+)(%?)\}',line):
                    self.assertIn(f,ab[sk],'%s: {%s} is a field of the skill row'%(sk,f))
            self.assertEqual(ab[sk].get('effect')=='buff','effect' in it,'%s: buff skills say their effect'%sk)
        self.assertEqual(len({info[sk]['glyph'] for sk in skills}),len(skills),'one glyph per skill')
        for k in ('seg_overview','seg_skills','seg_gear','hero_talent_btn','ov_shards','ov_stats','ov_talent','sk_slots','sk_spare','sk_put',
                  'sk_cost','sk_lv','sk_lv_up','sk_lv_new','sk_value','sk_value_up','wipe_title','wipe_line','chip_mana','tree_hub_first','tree_rank_up'):
            self.assertTrue(t[k],k)
        self.assertEqual((t['sk_cost'].count('%'),t['sk_value'].count('%s'),t['sk_value_up'].count('%s'),t['tree_rank_up'].count('%d')),(2,3,4,4))
        for k in ('hp','atk','spell','armor','crit','crit_mult','regen','on_hit','speed','res'):
            self.assertTrue(t['stat_'+k],k)
    def test_progression(self):
        # K06b: gear and talent effects are structured data dispatched by ID (docs/07), one
        # entry per gear / talent, with the numbers docs/03 gives.
        p=read('progression')
        b=read('battle')
        gear={g[0]:g for g in p['gear']}
        self.assertEqual(len(gear),7)
        self.assertTrue(all(len(g)==4 and g[2] in p['slots'] for g in p['gear']))
        self.assertEqual(p['slots'],['weapon','armor','badge'])
        self.assertEqual(set(gear),set(p['gear_fx']))
        for k in ('talents','talent_tree','talent_fx','stage_xp','xp_per_level','xp_step','level_coins','max_level'):
            self.assertNotIn(k,p,'KES-C-101: %s (team level, 三翼星盘) is gone'%k)
        normal=[g[0] for g in p['gear'] if g[2] in p['normal_slots']]
        self.assertEqual(normal,['edge','spring','plate','boots'])
        badges=[g[0] for g in p['gear'] if g[2]=='badge']
        self.assertEqual(sorted(badges),sorted(s['reward'] for s in b['stages'] if s['reward']),'each badge is one stage first clear')
        self.assertIn(p['craft_unlock_stage'],[s['id'] for s in b['stages']])
        fx=p['gear_fx']
        # KES-C-60: every effect is the wearer's own (plate a share of its own bar, spring its own skill).
        self.assertEqual((fx['edge'],fx['spring'],fx['plate'],fx['boots']),
            ({'normal_add':0.15},{'cd_mult':0.85},{'hp_pct':0.30},{'speed_add':0.10,'anchor_add':0.10}))
        # KES-C-101: the badges no longer hook the old lead skills; each one's general effect stays.
        self.assertEqual((fx['twin'],fx['fuse'],fx['coil']),({'range_add':0.15},{'skill_add':0.10},{'interval_mult':0.92}))
        self.assertEqual((p['craft_cost'],p['salvage']),(24,6))
        # KES-C-101 each hero's level (design KES-C-94 section 6): 20 + 10 L + 2 L^2 to the next
        # level, 1..30; first clears 80 / 120 / 220 / 200 / 320, replays half, a loss 30% x progress,
        # x2 under the highest hero level. First clears alone take Bruno to 9 级 at the end of 1-5.
        hl=p['hero_levels']
        self.assertEqual((hl['max'],hl['curve'],hl['replay'],hl['defeat_max'],hl['catch_up']),(30,{'base':20,'lin':10,'sq':2},0.5,0.3,2.0))
        need=lambda L: hl['curve']['base']+hl['curve']['lin']*L+hl['curve']['sq']*L*L
        self.assertEqual([need(L) for L in (1,2,3,4,5,10,20,29)],[32,48,68,92,120,320,1020,1992])
        self.assertEqual(sum(need(L) for L in range(1,30)),22040)
        # KES-C-142: the nightmare stages' first clears x 1.5 (design KES-C-134 v2 section 8).
        nmf={k:v for k,v in hl['first'].items() if k.endswith(b['nightmare']['suffix'])}
        self.assertEqual({k:v for k,v in hl['first'].items() if k not in nmf},{'pine_01':80,'pine_02':120,'pine_03':220,'pine_04':200,'pine_05':320})
        self.assertEqual(set(hl['first'])-set(nmf),{x['id'] for x in b['stages']})
        self.assertEqual(nmf,{x['id']+b['nightmare']['suffix']:round(hl['first'][x['id']]*1.5) for x in b['stages'] if 'nightmare' in x})
        # KES-C-129 (KES-C-119 plan A, A1): on the main line the kills give kill_share of a win's stage XP
        # on the way (0 off, at most all of it); the settlement's total stays the stage XP above.
        self.assertTrue(isinstance(hl['kill_share'],(int,float)) and 0<=hl['kill_share']<=1,hl.get('kill_share'))
        self.assertEqual(hl['kill_share'],0.6)
        lv,xp=1,0
        for st in ('pine_01','pine_02','pine_03','pine_04','pine_05'):
            xp+=hl['first'][st]
            while xp>=need(lv): xp-=need(lv); lv+=1
        self.assertEqual(lv,9)
        # KES-C-60: a badge can be forged once its stage is won, dearer than a normal copy.
        self.assertTrue(p['badge_craft_cost']>p['craft_cost'] and p['badge_craft_cost']>p['salvage']*len(p['qualities']))
        self.assertNotIn('cost_per_rank',p)
        self.assertTrue(0<p['gear_drop_per_wave']<1 and p['win_random_gear']>=0)
        # C-33 qualities and merging: five qualities white..gold, rising multipliers from 1.0,
        # three copies per merge with a fee per step, purple+ extras for the normal templates
        # only, using effect keys the battle snapshot knows; drops are white.
        self.assertEqual([q[0] for q in p['qualities']],['white','green','blue','purple','gold'])  # profile.gd MAX_QUALITIES 5
        m=p['quality_mult']
        self.assertTrue(len(m)==5 and m[0]==1.0 and all(m[i]<m[i+1] for i in range(4)),m)
        self.assertEqual(p['merge_count'],3)
        self.assertTrue(len(p['merge_scrap'])==4 and all(x>=0 for x in p['merge_scrap']))
        self.assertEqual(p['extra_from'],3)
        self.assertEqual(p['drop_quality'],0)
        self.assertEqual(set(p['gear_extra']),set(normal))
        known={'normal_add','skill_add','speed_add','anchor_add','radius_add','hp_pct','wave_heal_pct','cd_mult','interval_mult','range_add'}
        self.assertEqual(p['gear_extra']['plate'],{'wave_heal_pct':0.05})
        for g in normal:
            self.assertTrue(set(p['gear_fx'][g])<=known and set(p['gear_extra'][g])<=known,g)
        self.assertTrue(all(1-(1-p['gear_fx'][g][k])*m[-1]>0 for g in normal for k in p['gear_fx'][g] if k.endswith('_mult')),'gold multipliers stay positive')
        # No scrap loop: merging then dismantling (6 x (q + 1)) always gives back less; forging
        # again costs more than dismantling the copy gives back (KES-C-60 repeat forging).
        for q in range(4):
            self.assertLess(p['salvage']*(q+2),3*p['salvage']*(q+1)+p['merge_scrap'][q])
        self.assertGreater(p['craft_cost'],(p['salvage']+2)*1)
        self.assertEqual(p['merge_scrap'],[3,6,12,24])
        # KES-C-60 (nine slots instead of three): 1-1 expected 3 milestones x 0.45 + 2 = 3.35
        # normal templates a victory (KES-C-30 had 3 x 0.3 + 1 = 1.9); KES-C-74 slower gear:
        # 3 x 0.25 + 1 = 1.75.
        s1=next(x for x in b['stages'] if x['id']=='pine_01')
        self.assertAlmostEqual(len(s1['field']['milestones'])*p['gear_drop_per_wave']+p['win_random_gear'],1.75)
    def test_gear(self):
        # KES-C-99 (design KES-C-95 v2, plan A, Q-145), recomputed here from the design's tables.
        g=read('gear'); ab=read('abilities')['abilities']; cm=read('combat')
        # The switch (PM C-99#6): shipped off until KES-C-100's screens were in; on since KES-C-100.
        self.assertIs(g['enabled'],True)
        S=['head','shoulder','chest','feet','neck','ring','main','off']
        self.assertEqual(g['slots'],S)
        self.assertEqual(set(g['slot_names']),set(S))
        T=g['types']
        self.assertEqual({t:T[t]['slot'] for t in T},{'helm':'head','hood':'head','pauldron':'shoulder','mantle':'shoulder','mail':'chest',
            'robe':'chest','boots':'feet','necklace':'neck','amulet':'neck','ring':'ring','sword':'main','axe':'main','wand':'main',
            'hammer':'main','greatsword':'main','staff':'main','shield':'off','focus':'off'})
        self.assertEqual({t for t in T if T[t].get('hands',1)==2},{'hammer','greatsword','staff'})
        at=lambda b,L: b[0]+b[1]*(L-1)
        # Section 3: the 5 and 10 columns.
        for t,k,v5,v10 in (('sword','atk',9,16.5),('wand','spell',9,16.5),('hammer','atk',16.2,29.7),('staff','spell',16.2,29.7),
                           ('shield','armor',9,16.5),('shield','hp',12,22),('focus','spell',4.5,8.25),('helm','armor',6,11),('hood','hp',9,16.5),
                           ('mail','armor',9,16.5),('robe','hp',15,27.5),('pauldron','armor',6,11),('mantle','hp',6,11),('boots','armor',3,5.5),
                           ('boots','hp',6,11),('necklace','res_frost',6,11),('amulet','res_nature',6,11)):
            self.assertTrue(isclose(at(T[t]['base'][k],5),v5) and isclose(at(T[t]['base'][k],10),v10),(t,k))
        self.assertTrue(isclose(at(T['ring']['base']['crit'],5),0.018) and isclose(at(T['ring']['base']['crit'],10),0.028))
        self.assertEqual((g['base_roll'],g['legend_base_mult'],g['two_hand_mult'],g['main_one_hand']),([0.9,1.1],1.15,1.6,0.6))
        # Section 5: 28 affixes, each on a KES-C-93 stat (or a skill tag), its 1 / 10 ranges.
        A=g['affixes']
        self.assertEqual(len(A),38)   # KES-C-138: + the second batch's 10 (below)
        stats=set(cm['stats']['ranges'])
        HOOK={'elite_dmg','kill_heal','find','gold_find'}
        for k,a in A.items():
            self.assertTrue(a['stat'] in stats or a.get('tag') or a['stat']=='res_all' or (a.get('hook') and a['stat'] in HOOK),k)
            self.assertTrue(set(a['slots'])<=set(S) and a['slots'] and a['prefix'],k)
        self.assertEqual({k for k,a in A.items() if a.get('tag')},{'aoe','single','dot'})
        self.assertEqual({k for k,a in A.items() if a.get('two_hand')},{'atk','spell','dmg','aoe','single'})
        rows={'atk':([1,2],[4,7]),'spell':([1,2],[4,7]),'spell_fire':([2,3],[6,10]),'crit':([0.01,0.015],[0.025,0.04]),'dmg':([0.01,0.02],[0.04,0.06]),
              'aoe':([0.02,0.03],[0.06,0.09]),'dot':([0.03,0.04],[0.08,0.12]),'atk_speed':([0.02,0.03],[0.05,0.08]),'cast_speed':([-0.01,-0.02],[-0.03,-0.05]),
              'hp':([3,5],[12,20]),'armor':([1,2],[5,8]),'res_arcane':([2,3],[7,11]),'res_all':([1,1],[3,5]),'dmg_taken':([-0.01,-0.01],[-0.02,-0.04]),
              'cc_resist':([0.03,0.04],[0.06,0.1]),'heal_taken':([0.03,0.04],[0.06,0.1]),'mana_regen':([0.2,0.4],[0.8,1.2]),'mana_max':([3,5],[10,15]),
              'mana_on_hit':([1,1],[1,2]),'move':([0.02,0.03],[0.05,0.08])}
        for k,(l1,l10) in rows.items():
            self.assertEqual((A[k]['l1'],A[k]['l10']),(l1,l10),k)
        self.assertEqual(A['move']['slots'],['feet'])
        self.assertEqual((A['mana_regen']['weight'],A['mana_max']['weight']),(0.5,0.5))
        self.assertEqual((g['caps'],g['off_lean'],g['team_lean']),({'cd_mult':-0.25,'dmg_taken':-0.2},0.25,0.6))
        # KES-C-138 (design KES-C-134 v2 section 6, P-A; values docs/plans/C-138.md): the first 28 rows exactly
        # as KES-C-99 left them (their order too, the affix pool walks the table in order), then 10 more.
        first=list(A)[:28]
        self.assertEqual(hashlib.sha256(json.dumps({k:A[k] for k in sorted(first)},ensure_ascii=False,sort_keys=True).encode()).hexdigest(),
                         '6aa6c1b05263fb1fb5757f91528ac830d0a1b103f9d1bf12db302cc73dd13e2c','the first 28 affixes unchanged')
        second={'crit_dmg':('crit_mult',[0.04,0.06],[0.1,0.15],['main','neck','ring'],None),
                'heal_bonus':('heal_bonus',[0.02,0.03],[0.06,0.09],['main','off','neck'],'spell'),
                'heal_crit':('heal_crit',[0.01,0.015],[0.025,0.04],['head','neck','ring'],'spell'),
                'burn':('burn_pct',[0.05,0.08],[0.15,0.25],['main','off','neck','ring'],'spell'),
                'chill':('chill_pct',[0.01,0.02],[0.03,0.05],['shoulder','off','ring'],'spell'),
                'shield':('shield_pct',[0.03,0.05],[0.08,0.12],['chest','off','shoulder'],None),
                'elite_dmg':('elite_dmg',[0.03,0.05],[0.08,0.12],['main','neck','ring'],None),
                'kill_heal':('kill_heal',[1,2],[3,5],['main','ring','chest'],None),
                'find':('find',[0.02,0.03],[0.05,0.08],['head','neck','ring'],None),
                'gold_find':('gold_find',[0.04,0.06],[0.1,0.15],['feet','neck','ring'],None)}
        self.assertEqual(list(A)[28:],list(second))
        for k,(st,l1,l10,sl,kind) in second.items():
            a=A[k]
            self.assertEqual((a['stat'],a['l1'],a['l10'],sorted(a['slots']),a.get('kind'),a['weight']),(st,l1,l10,sorted(sl),kind,1.0),k)
            self.assertFalse(a.get('two_hand') or a.get('tag'),k)
            self.assertEqual(bool(a.get('hook')),st in HOOK,k)
            self.assertEqual(a.get('dec',0),0 if k=='kill_heal' else 3,k)
            self.assertTrue(l1[0]<=l1[1] and l10[0]<=l10[1] and l1[1]<=l10[1],k)
        self.assertEqual(len({a['prefix'] for a in A.values()}),len(A),'one blue-name prefix per affix')
        # The caps the design names: 暴击伤害 within combat.json's crit_mult 2.0 and 冰冷减速 within chill_pct 0.5 (Combat.stat
        # clamps); 寻宝 and 拾取金币 summed over the team at most 30 % and 50 %.
        rg=cm['stats']['ranges']
        self.assertEqual((rg['crit_mult'],rg['chill_pct'],cm['rules']['crit_mult_max']),([1.5,2.0],[0,0.5],2.0))
        self.assertEqual(g['team_caps'],{'find':0.3,'gold_find':0.5})
        lv10=lambda k:A[k]['l10'][1]
        self.assertTrue(lv10('find')<g['team_caps']['find'] and lv10('gold_find')<g['team_caps']['gold_find'],'one Lv10 piece stays under the team caps')
        self.assertTrue(1.5+3*lv10('crit_dmg')<=2.0,'three Lv10 暴击伤害 pieces (main, neck, ring) alone stay within 2.0; talents or higher levels meet the cap')
        # Section 4: qualities and their affix counts.
        Q=g['qualities']
        self.assertEqual([q['id'] for q in Q],['white','blue','yellow','green','orange'])
        self.assertEqual([q['affixes'] for q in Q],[[[0,1.0]],[[1,0.6],[2,0.4]],[[3,0.65],[4,0.35]],[[2,1.0]],[[2,1.0]]])
        self.assertTrue(Q[4].get('upper_half'))
        self.assertEqual((len(g['rare_first']),len(g['rare_second'])),(20,20))
        # Sections 6 and 7: two sets of four, three legends (KES-C-141: + a third set and six legends, below).
        self.assertEqual({k:[(p['name'],T[p['type']]['slot'],p['fixed']) for p in v['parts']] for k,v in g['sets'].items()},{
            'frost_rite':[('霜纹兜帽','head','spell_frost'),('霜纹披肩','shoulder','cast_speed'),('霜纹法袍','chest','res_frost'),('霜纹魔杖','main','spell_frost')],
            'pine_watch':[('松林战盔','head','armor'),('松林胸甲','chest','hp'),('松林战靴','feet','cc_resist'),('松林圆盾','off','dmg_taken')],
            'grove_chant':[('林泉兜帽','head','spell_heal'),('林泉披肩','shoulder','mana_regen'),('林泉法袍','chest','hp'),('林泉法器','off','heal_bonus')]})
        self.assertEqual(g['sets']['frost_rite']['bonus']['2']['tags'],{'school_frost':0.15})
        self.assertEqual((g['sets']['frost_rite']['bonus']['4']['stats'],g['sets']['frost_rite']['bonus']['4']['rules']),({'chill_pct':0.15},{'frost_crit':{'add':0.15}}))
        self.assertEqual(g['sets']['pine_watch']['bonus']['2']['stats'],{'dmg_taken':-0.08})
        self.assertEqual(g['sets']['pine_watch']['bonus']['4']['rules'],{'pine_guard':{'below':0.5,'ratio':0.2,'sec':6.0,'every':20.0}})
        self.assertTrue(isclose(-0.2-g['sets']['frost_rite']['bonus']['4']['stats']['chill_pct'],-0.35),'冰冷 20% -> 35%')
        L=g['legends']
        self.assertEqual({k:(v['name'],v['type']) for k,v in L.items()},{'ember_heart':('余烬之心','necklace'),'cliff':('断崖','hammer'),'dawn_beads':('晨祷念珠','focus'),
            'rift_boots':('裂地战靴','boots'),'meteor_staff':('陨星法杖','staff'),'abyss_ring':('寒渊指环','ring'),'thorn_crown':('荆棘冠冕','hood'),
            'seeker_ring':('寻宝者之戒','ring'),'shrine_walker':('神龛行者','amulet')})
        # KES-C-141 (design KES-C-134 v2 section 7, L-A; values docs/plans/C-141.md): the first three legends and two sets exactly as
        # KES-C-99 left them, then 林泉圣咏 and six legends, one rule each; every stage prefers two (x legend_prefer when it drops orange).
        fp=lambda x:hashlib.sha256(json.dumps(x,ensure_ascii=False,sort_keys=True).encode()).hexdigest()
        self.assertEqual(list(L)[:3],['ember_heart','cliff','dawn_beads'])
        self.assertEqual(fp({k:L[k] for k in list(L)[:3]}),'2cce479888402afe412605899b2777b41650099b00b5b75406346cac6391e9c9','the first three legends unchanged')
        self.assertEqual(fp({k:g['sets'][k] for k in ('frost_rite','pine_watch')}),'a658e0a669834d23a26350890d9159e6307b694ac15323db797ce6a2deec41fb','the first two sets unchanged')
        gc=g['sets']['grove_chant']
        self.assertEqual((gc['name'],gc['lean'],gc['bonus']['2']['stats'],gc['bonus']['4']['rules']),('林泉圣咏','spell',{'heal_bonus':0.15},{'grove':{'cap':0.15,'sec':4.0}}))
        new={'rift_boots':('phys','hp',{'rift':{'ratio':0.5}}),'meteor_staff':('spell','spell_fire',{'meteor_ground':{'sec':3.0,'every':0.5,'ratio':0.1}}),
             'abyss_ring':('spell','spell_frost',{'abyss':{'cut':0.5}}),'thorn_crown':('spell','spell_nature',{'thorn_crown':{'extra':1,'ratio':0.6}}),
             'seeker_ring':('','crit',{'seeker':{'extra':0.3,'gold':0.4}}),'shrine_walker':('','hp',{'shrine_walker':{'sec_add':15.0,'heal':0.2}})}
        self.assertEqual(list(L)[3:],list(new))
        for k,(lean,fx,rules) in new.items():
            v=L[k]
            self.assertEqual((v['lean'],[f['affix'] for f in v['fixed']],v['rules']),(lean,[fx],rules),k)
            self.assertTrue(fx in A and v['text'] and v['fixed'][0]['l1'][0]<=v['fixed'][0]['l1'][1]<=v['fixed'][0]['l10'][1],k)
        self.assertEqual(sum(1 for v in L.values() if v['lean']=='phys'),2)   # warriors: 断崖, 裂地战靴
        self.assertEqual(g['legend_prefer'],3.0)
        pref={k:v['legends'] for k,v in g['stages'].items()}
        self.assertTrue(all(len(v)==2 and set(v)<=set(L) for v in pref.values()),pref)
        self.assertEqual(set(sum(pref.values(),[])),set(L),'every legend is preferred somewhere')
        self.assertEqual(pref['pine_03'],['cliff','rift_boots'])
        self.assertTrue(isclose(at(T['hammer']['base']['atk'],10)*1.15,34.155) and isclose(at(T['focus']['base']['spell'],10)*1.15,9.4875),'x1.15 (34 / 10)')
        self.assertEqual(L['ember_heart']['rules'],{'ember':{'burn_add':0.2,'burn_stacks':2}})
        self.assertEqual(L['cliff']['rules'],{'cliff':{'cut':0.3,'max_hits':5,'school':'physical'}})
        self.assertEqual(L['dawn_beads']['rules'],{'dawn':{'ratio':0.3,'sec':6.0}})
        # Section 3 drop levels, section 8 chests (plan A).
        # KES-C-142: the nightmare stages (battle.json nightmare) cap 11 .. 15 on the nightmare chest row, their boss
        # stages as the normal ones, the same preferred legends.
        bb=read('battle')
        sfx=bb['nightmare']['suffix']
        self.assertEqual({k:(v['cap'],v.get('boss',False)) for k,v in g['stages'].items() if not k.endswith(sfx)},{'pine_01':(2,False),'pine_02':(4,False),'pine_03':(6,True),'pine_04':(8,False),'pine_05':(10,True)})
        self.assertEqual({k:(v['cap'],v.get('boss',False),v['chest']) for k,v in g['stages'].items() if k.endswith(sfx)},
            {'pine_01_nm':(11,False,'nightmare'),'pine_02_nm':(12,False,'nightmare'),'pine_03_nm':(13,True,'nightmare'),'pine_04_nm':(14,False,'nightmare'),'pine_05_nm':(15,True,'nightmare')})
        self.assertEqual(set(g['stages']),{x['id'] for x in bb['stages']}|{x['id']+sfx for x in bb['stages'] if 'nightmare' in x})
        for k,v in g['stages'].items():
            if k.endswith(sfx):
                self.assertEqual(v['legends'],g['stages'][k[:-len(sfx)]]['legends'])
                self.assertIn(v['chest'],g['chests'])
        self.assertEqual(g['chests']['nightmare']['odds'],[0.35,0.48,0.14,0.02,0.01])
        self.assertTrue(isclose(sum(g['chests']['nightmare']['odds']),1.0))
        self.assertIn(bb['nightmare']['props']['gear_odds'],g['chests'])
        self.assertEqual(g['chapter2_caps'],[12,14,16,18,20])
        self.assertEqual(g['level_roll'],[[0,0.5],[1,0.3],[2,0.2]])
        C=g['chests']
        self.assertEqual((C['plan'],C['normal']['odds'],C['boss']['floor'],C['replay']['odds'],C['replay']['pity']),
            ('A',[0.55,0.42,0.027,0.002,0.001],[0,0,0.9,0.06,0.04],[0.52,0.45,0.025,0.003,0.002],40))
        for o in (C['normal']['odds'],C['boss']['floor'],C['replay']['odds'],g['market']['odds']):
            self.assertTrue(isclose(sum(o),1.0),o)
        p=sum(C['replay']['odds'][2:])
        self.assertTrue(isclose(p,0.03) and abs(p/(1-(1-p)**C['replay']['pity'])-0.043)<0.0006,'boss replay yellow+ with the pity ~4.3%')
        # Sections 9 and 10: bag, market prices.
        self.assertEqual((g['bag']['size'],g['bag']['stash'],g['bag']['quick_sell'],g['bag']['quick_default']),(40,10,[0,1,2],[0,1]))
        # KES-C-139 (plan F-A): 保留更好的 ticked by default; 结算时自动卖 关 / 白装 / 白蓝装, default off, white and blue only.
        A=g['bag']['auto_sell']
        self.assertIs(g['bag']['keep_better'],True)
        self.assertEqual([(m['id'],m['q']) for m in A['modes']],[('off',[]),('white',[0]),('white_blue',[0,1])])
        self.assertEqual(A['default'],'off')
        ids=[m['id'] for m in A['modes']]
        self.assertTrue(len(set(ids))==len(ids) and A['default'] in ids)
        for m in A['modes']:
            self.assertTrue(all(q in (0,1) for q in m['q']),'auto sell only white and blue: %s'%m)
        M=g['market']
        self.assertEqual((M['stage'],M['shelf'],M['base'],M['per_level'],M['round'],M['sell_div'],M['refresh_base'],M['refresh_per_level'],M['odds']),
            ('pine_02',6,100,40,5,5,10,2,[0,0.72,0.24,0.025,0.015]))
        price=lambda t,L: round((M['base']+M['per_level']*L)*T[t]['price']/M['round'])*M['round']
        for t,row in (('helm',(140,300,500)),('mail',(170,360,600)),('sword',(170,360,600)),('ring',(180,390,650)),('amulet',(180,390,650)),('staff',(250,540,900))):
            self.assertEqual(tuple(price(t,L) for L in (1,5,10)),row,t)
            self.assertEqual(tuple(price(t,L)//M['sell_div'] for L in (1,5,10)),tuple(x//5 for x in row),t)
        self.assertEqual([M['refresh_base']+M['refresh_per_level']*L for L in (1,5,10)],[12,20,30])
        self.assertIn(M['stage'],{x['id'] for x in read('battle')['stages']})
        # The old gear's conversion (docs/plans/C-99.md): scrap and each old copy by its quality.
        self.assertEqual(g['convert'],{'scrap':2,'copy':[12,40,130,420,1300]})
    def test_gear_score(self):
        # KES-C-137 装备分 (design KES-C-134 v2 section 2, plan G-A, Q-193): the table covers every stat
        # gear can add (bases, affixes, set bonuses; res_all spreads over the four resistances) and every
        # set and legend rule; the rows are well formed; the defaults are the design's.
        g=read('gear'); cm=read('combat'); cl=read('classes'); ab=read('abilities')['abilities']
        S=g['score']
        self.assertEqual((S['better'],S['fill_empty'],S['passes']),(0.01,True,3))
        self.assertTrue(0<S['better']<0.2 and isinstance(S['passes'],int) and S['passes']>=1)
        self.assertEqual(S['weights'],{'warrior':{'dps':0.5,'tough':0.5},'mage':{'dps':0.75,'tough':0.25},'priest':{'heal':0.5,'dps':0.2,'tough':0.3}})
        self.assertEqual(set(S['weights']),set(cl['classes']),'weights for every class')
        for k,w in S['weights'].items():
            self.assertTrue(set(w)<={'dps','tough','heal'} and isclose(sum(w.values()),1.0) and all(v>=0 for v in w.values()),k)
        used=set(k for t in g['types'].values() for k in t['base'])
        used|={a['stat'] for a in g['affixes'].values()}-{'res_all'}|set(g['res_all'])
        rules=set()
        for st in g['sets'].values():
            for b in st['bonus'].values():
                used|=set(b.get('stats',{}))|set(b.get('tags',{}))
                rules|=set(b.get('rules',{}))
        for lg in g['legends'].values():
            rules|=set(lg.get('rules',{}))
        self.assertTrue(set(S['ignore'])<=used and not set(S['ignore'])&set(S['stats']),'ignore: stats gear adds that score 0, without rows')
        self.assertTrue(used<=set(S['stats'])|set(S['ignore']),'a score row (or ignore) for every stat gear adds: %s'%(used-set(S['stats'])-set(S['ignore'])))
        self.assertTrue(rules<=set(S['rules']),'a score row for every set and legend rule: %s'%(rules-set(S['rules'])))
        ranges=set(cm['stats']['ranges'])
        tags={a['stat'] for a in g['affixes'].values() if a.get('tag')}|{k for st in g['sets'].values() for b in st['bonus'].values() for k in b.get('tags',{})}
        schools=set(cm['schools'])
        for k,rows in S['stats'].items():
            self.assertTrue(k in ranges or k in tags or k in used,'score row on a combat stat, a skill tag or a stat gear adds: %s'%k)
            self.assertTrue(isinstance(rows,list) and rows,k)
            for r in rows:
                self.assertIn(r['to'],('dps','tough','heal'),k)
                self.assertIn(r['how'],('per','flat','neg','crit','crit_mult','hp','armor','resist'),k)
                self.assertTrue(set(r)<={'to','how','k','of','lean','school'},k)
                self.assertTrue(r.get('k',1)>0,k)
                if r['how']=='per':
                    self.assertIn(r['of'],ranges,k)
                if 'lean' in r:
                    self.assertIn(r['lean'],g['leans'],k)
                if 'school' in r:
                    self.assertIn(r['school'],schools,k)
        for k,r in list(S['rules'].items())+[('rule_default',S['rule_default'])]:
            self.assertTrue(set(r)<={'to','v','school'} and r['to'] in ('dps','tough','heal') and 0<=r['v']<0.5,k)
            if 'school' in r:
                self.assertIn(r['school'],schools,k)
        # The design's table: attack / spell power on the hero's own power, a school's at half, resist x 0.15,
        # armor on (armor + 100), 攻速 / 出招 x 0.6, the tags x 0.3, rules worth 8 % by default.
        self.assertEqual(S['stats']['atk'],[{'to':'dps','how':'per','of':'atk','lean':'phys'}])
        self.assertEqual(S['stats']['spell'][0],{'to':'dps','how':'per','of':'spell','lean':'spell'})
        self.assertEqual(S['stats']['spell_fire'],[{'to':'dps','how':'per','k':0.5,'of':'spell','school':'fire'}])
        self.assertEqual((S['stats']['armor'],S['stats']['res_frost']),([{'to':'tough','how':'armor'}],[{'to':'tough','how':'resist','k':0.15}]))
        self.assertEqual((S['stats']['atk_speed'][0]['k'],S['stats']['cd_mult'][0]['k'],S['stats']['aoe'][0]['k']),(0.6,0.6,0.3))
        self.assertEqual(S['stats']['dmg_taken'],[{'to':'tough','how':'neg'}])
        self.assertEqual((S['rule_default'],S['rule_waste']),({'to':'dps','v':0.08},0.5))
        self.assertTrue(0<=S['rule_waste']<=1)
        # Every school a row asks for is a school some class skill has (a typo would make the row worth 0 for everyone).
        has={ab[sk].get('school') for c in cl['classes'].values() for sk in c['skills'] if sk in ab}
        for k,rows in S['stats'].items():
            for r in rows:
                if 'school' in r:
                    self.assertIn(r['school'],has,k)
    def test_classes(self):
        # KES-C-101 three classes and the first 12 skills (design KES-C-94 v2.1 sections 1, 2, 7).
        cl=read('classes'); ab=read('abilities')['abilities']; f=read('follow'); b=read('battle')
        self.assertEqual(cl['slots'],3)
        self.assertEqual({k:(v['stats'],v['per_level'],v['role'],v['starter']) for k,v in cl['classes'].items()},{
            'warrior':({'atk':10,'spell':0,'armor':20,'crit':0.05},{'atk':1,'armor':2},'warrior','whirlwind'),
            'mage':({'atk':0,'spell':10,'armor':0,'crit':0.05},{'spell':1},'caster','fireball'),
            'priest':({'atk':0,'spell':10,'armor':5,'crit':0.05},{'spell':1,'armor':1},'caster','heal')})
        self.assertEqual({h:(v['class'],v['rarity']) for h,v in cl['heroes'].items()},
            {'bruno':('warrior','SR'),'penny':('priest','SSR'),'nick':('mage','SSR'),'astra':('mage','UR')})
        self.assertEqual(set(cl['heroes']),set(f['heroes']))
        self.assertEqual({k:v['bonus'] for k,v in cl['rarity'].items()},{'SR':0.0,'SSR':0.05,'UR':0.05})
        self.assertEqual(cl['hp_per_level'],0.04)
        self.assertTrue(1<=cl['damage_scale']<=3 and 0.3<=cl['heal_scale']<=1.5,'chapter 1 recalibration factors (docs/plans/C-101.md)')
        want={'whirlwind':(18,20,6),'charge':(16,15,10),'war_cry':(0,30,18),'shield_wall':(0,20,15),'fireball':(30,15,4),'frost_nova':(10,25,8),
            'arcane_missiles':(36,20,6),'meteor':(40,35,18),'heal':(25,20,5),'thorns':(16,15,6),'blessing':(0,25,16),'healing_ring':(40,30,14)}
        for c in cl['classes'].values():
            self.assertEqual(ab[c['basic']]['trigger'],'basic')
            for sk in c['skills']:
                r=ab[sk]
                self.assertEqual((r.get('base',0),r['mana_cost'],r['cooldown']),want[sk],sk)
                self.assertEqual(r['trigger'],'active',sk)
                self.assertTrue(set(r.get('milestones',{}))<={'3','5'},sk)
        self.assertEqual(sorted(sum((c['skills'] for c in cl['classes'].values()),[])),sorted(want))
        self.assertEqual({k:(ab[k]['base'],ab[k]['cooldown'],ab[k]['range']) for k in ('warrior_basic','mage_basic','priest_basic')},
            {'warrior_basic':(6,1.2,95),'mage_basic':(3,1.5,240),'priest_basic':(2,1.5,240)})
        self.assertEqual(ab['meteor']['windup'],1.0); self.assertEqual(ab['meteor']['telegraph'],'ally','our hints are never the enemy red')
    def test_talent_tree(self):
        # KES-C-101 skill talent trees (design KES-C-94 v2.1 sections 3, 5, 7.1; the KES-C-77 三翼星盘
        # is gone): one tree per class, 4 hubs needing 0 / 5 / 10 / 15 points spent below them;
        # each hub 1-2 has two skill branches (skill 1-5 -> enhance -> two variants, one of them)
        # and a passive branch (root 1-3 -> two children 1-3 needing the root); hub 3 two key
        # passives (one of them) and a passive branch; hub 4 the legends (one of them, exclusives
        # for their hero only, needing their skill slotted). 56 points fill a tree. Every node has
        # big tree coordinates, at least 95 apart. The six builds of section 5 are checked node by
        # node here as a second implementation of the rules (game/tests/talent_tree.gd plays them
        # through src/meta/heroes.gd).
        t=read('talent_trees'); cl=read('classes'); ab=read('abilities')['abilities']; rg=read('combat')['stats']['ranges']
        self.assertEqual([(h['id'],h['need']) for h in t['hubs']],[(1,0),(2,5),(3,10),(4,15)])
        self.assertEqual(set(t['trees']),set(cl['classes']))
        nodes={}
        for c,tr in t['trees'].items():
            ns=tr['nodes']
            ids=[n['id'] for n in ns]
            self.assertEqual(len(ids),len(set(ids)),c)
            for n in ns:
                nodes[n['id']]=dict(n,cls=c)
                self.assertIn(n['kind'],('skill','enhance','variant','passive','key','legend'),n['id'])
                self.assertIn(n['hub'],(1,2,3,4),n['id'])
                self.assertTrue(n['name'],n['id'])
                for r in n['req']:
                    self.assertIn(r[0],ids,n['id']+' requires a node of the same tree')
                    self.assertTrue(nodes.get(r[0],{}).get('hub',n['hub'])==n['hub'] if r[0] in nodes else True)
                for fx in n.get('fx',[]):
                    self.assertEqual(len([k for k in ('stat','ability','rule') if k in fx]),1,n['id'])
                    if 'stat' in fx: self.assertTrue(fx['stat'] in rg or fx['stat']=='hp_pct',n['id']+' '+fx['stat'])
                    if 'ability' in fx: self.assertIn(fx['ability'],cl['classes'][c]['skills'],n['id'])
            skills=[n for n in ns if n['kind']=='skill']
            self.assertEqual([n['skill'] for n in skills],cl['classes'][c]['skills'])
            self.assertEqual([n['hub'] for n in skills],[1,1,2,2])
            full=sum(n['max'] for n in ns if n['kind'] in ('skill','enhance','passive'))+len(skills)+1+1-1
            self.assertEqual(full,56,c+': 56 points fill the tree (design 3)')
            for a in ns:
                for b2 in ns:
                    if a is not b2:
                        self.assertGreaterEqual(((a['pos'][0]-b2['pos'][0])**2+(a['pos'][1]-b2['pos'][1])**2)**.5,95,(a['id'],b2['id']))
                self.assertTrue(0<=a['pos'][0]<=t['canvas'][0] and 0<=a['pos'][1]<=t['canvas'][1],a['id'])
        groups={}
        for n in nodes.values():
            if 'group' in n: groups.setdefault(n['group'],[]).append(n)
        for g,ns in groups.items():
            self.assertTrue(len(ns)>=2 and len({n['kind'] for n in ns})==1 and all(n['max']==1 for n in ns),g)
        ex={n['id']:(n['hero'],n['needs_skill']) for n in nodes.values() if 'hero' in n}
        self.assertEqual(ex,{'m_arcane_echo':('nick','arcane_missiles'),'m_star_chain':('astra','fireball'),'p_bounce_flask':('penny','heal')})
        self.assertTrue(all(cl['heroes'][h]['exclusive']==i for i,(h,_) in ex.items()))
        self.assertEqual(cl['heroes']['bruno']['exclusive'],'','SR: no exclusive (design 7)')
        self.assertTrue(all(nodes[i]['kind']=='legend' and cl['heroes'][h]['rarity'] in ('SSR','UR') for i,(h,_) in ex.items()))
        def spent(pts,c,below=99):
            starter=next(n['id'] for n in t['trees'][c]['nodes'] if n['kind']=='skill' and n['skill']==cl['classes'][c]['starter'])
            return sum(v-(1 if k==starter else 0) for k,v in pts.items() if nodes[k]['hub']<=below)
        builds={
            '冲锋旋风':('bruno',{'w_whirlwind':5,'w_whirlwind_up':1,'w_whirlwind_storm':1,'w_charge':5,'w_charge_up':1,'w_charge_shock':1,
                'w_war_cry':3,'w_rage':1,'w_hone':1,'w_sweep':1,'w_wargod':1}),
            '铁壁守护':('bruno',{'w_whirlwind':3,'w_whirlwind_up':1,'w_whirlwind_blood':1,'w_vigor':3,'w_shield_wall':5,'w_shield_wall_up':1,
                'w_shield_wall_guard':1,'w_war_cry':1,'w_war_cry_up':1,'w_war_cry_awe':1,'w_precise':1,'w_hone':1,'w_undying':1}),
            '冰火控场':('astra',{'m_fireball':5,'m_fireball_up':1,'m_fireball_volley':1,'m_frost_nova':3,'m_frost_nova_up':1,'m_frost_nova_freeze':1,
                'm_meteor':3,'m_meteor_up':1,'m_meteor_rain':1,'m_fireice':1,'m_insight':2,'m_star_chain':1}),
            '奥术狙击':('nick',{'m_fireball':4,'m_fireball_up':1,'m_fireball_pyro':1,'m_meditate':2,'m_arcane_missiles':5,'m_arcane_missiles_up':1,
                'm_arcane_missiles_focus':1,'m_meteor':1,'m_mastery':1,'m_insight':2,'m_quick':1,'m_arcane_echo':1}),
            '圣疗':('penny',{'p_heal':5,'p_heal_up':1,'p_heal_shield':1,'p_piety':2,'p_mercy':1,'p_healing_ring':3,'p_healing_ring_up':1,
                'p_healing_ring_sanctuary':1,'p_blessing':1,'p_grace':1,'p_aura':3,'p_revival':1}),
            '荆棘战祭':('penny',{'p_heal':3,'p_heal_up':1,'p_heal_quick':1,'p_thorns':4,'p_thorns_up':1,'p_thorns_plague':1,'p_blessing':3,
                'p_blessing_up':1,'p_blessing_song':1,'p_nature':1,'p_aura':3,'p_bounce_flask':1}),
        }
        for name,(hero,pts) in builds.items():
            c=cl['heroes'][hero]['class']
            self.assertEqual(spent(pts,c),20,name+': 20 points at 20 级')
            for k,v in pts.items():
                n=nodes[k]
                self.assertEqual(n['cls'],c,name+' '+k)
                self.assertLessEqual(v,n['max'],name+' '+k)
                self.assertGreaterEqual(spent(pts,c,n['hub']-1),t['hubs'][n['hub']-1]['need'],name+' '+k+' hub')
                self.assertTrue(all(pts.get(r[0],0)>=r[1] for r in n['req']),name+' '+k+' requires')
                if 'hero' in n: self.assertEqual(n['hero'],hero,name+' '+k)
            for g,ns in groups.items():
                self.assertLessEqual(sum(1 for n in ns if pts.get(n['id'],0)),1,name+' one of '+g)
    def test_bestiary(self):
        # KES-C-71: every entry a battle unit with a name, in order, the four mobs and the ogre;
        # every battle unit listed; each one appears in some stage (field order, field boss, or
        # what a boss kit summons).
        bs=read('bestiary'); b=battle_view(); u=read('ui')
        self.assertEqual(bs['schema'],1)
        ids=[e['id'] for e in bs['entries']]
        self.assertEqual(len(set(ids)),len(ids),'bestiary ids unique')
        self.assertEqual(set(ids),set(b['units']),'every battle unit in the bestiary')
        units=set()
        for s in b['stages']:
            fd=s.get('field',{})
            units|=set(fd.get('order',[]))
            pk=s.get('dungeon',{}).get('packs',{})      # KES-C-131: the chapter's dungeon packs
            units|=set(pk.get('weights',{}))|set(pk.get('late',{}).get('weights',{}))
            if 'boss' in fd:
                units.add(fd['boss']['unit'])
                for sk in b['boss_kits'][fd['boss']['kit']]['skills'].values():
                    if 'unit' in sk: units.add(sk['unit'])
        for e in bs['entries']:
            self.assertIn(e['id'],u['unit_names'])
            self.assertIn(e['kind'],('mob','boss'))
            self.assertTrue(isinstance(e['desc'],str) and 10<=len(e['desc'])<=75,'%s description length'%e['id'])
            self.assertIn(e['id'],units,'%s appears in a stage'%e['id'])
            self.assertEqual(e['kind']=='boss',any(s.get('field',{}).get('boss',{}).get('unit')==e['id'] for s in b['stages']),e['id'])
        missing=json.loads((base/'art'/'source'/'pixelart'/'font'/'font.json').read_text(encoding='utf-8'))['missing_in_source']
        self.assertEqual([c for c in missing if c in json.dumps(bs,ensure_ascii=False)],[],'bestiary texts only use characters the pixel font has')
        self.assertIn('codex',read('sfx')['music_overlays']['home'])
    def test_save(self):
        # K06a save.json: where and how the profile file is written (docs/07 持久化).
        c=read('save')
        self.assertEqual(set(c),{'content','dir','file','magic','ledger_keep','settled_keep'})
        self.assertTrue(c['dir'].startswith('user://'),'saves live under user://')
        self.assertRegex(c['file'],r'^[a-z][a-z0-9_]*$')
        self.assertRegex(c['magic'],r'^[A-Z][A-Z0-9-]*$')
        self.assertRegex(c['content'],r'^\d+\.\d+\.\d+$')
        self.assertTrue(isinstance(c['ledger_keep'],int) and c['ledger_keep']>=8)
        self.assertTrue(isinstance(c['settled_keep'],int) and c['settled_keep']>=c['ledger_keep'],'every booked receipt stays deduplicated')
    def test_sprites(self):
        # K08a: one installed set per follow.json hero, five contract actions, unmirrored eight rows.
        s=read('sprites')
        contract=json.loads((base/'art'/'contract.json').read_text(encoding='utf-8'))
        self.assertEqual(set(s['heroes']),set(read('follow')['heroes']))
        self.assertEqual(s['animations'],list(contract['actions']))
        self.assertIn(s['start_dir'],contract['directions'])
        self.assertTrue(isinstance(s['scale'],int) and s['scale']>=1,'docs/06: whole-number pixel scale')
        self.assertTrue(0<s['run_speed_min']<=100 and 0<s['idle_after_sec']<=0.5)
        self.assertTrue(0<s['turn_step_sec']<=0.1 and 0<=s['dir_hysteresis_deg']<22.5)
        self.assertTrue(set(s['baked_shadow'])<=set(s['heroes']))
        for hero,path in s['heroes'].items():
            meta_path=base/'game'/path.removeprefix('res://')
            meta=json.loads(meta_path.read_text(encoding='utf-8'))
            anchor=contract['routes'][meta['route']].get('anchor',contract['anchor'])
            self.assertEqual((meta['kind'],meta['hero'],meta['directions'],meta['anchor']),
                             ('kestrel.sprite_anim',hero,contract['directions'],anchor),hero)
            self.assertEqual(meta['route'],'pixel32','KES-C-37: heroes use the old-school 32 px sets')
            self.assertTrue(meta['review'].startswith('human:'),hero)
            for a in s['animations']:
                png=meta_path.parent/meta['animations'][a]['atlas']
                self.assertTrue(png.is_file(),png)
                self.assertIn('importer="keep"',(png.parent/(png.name+'.import')).read_text(encoding='utf-8'))
            # KES-C-52: after a wipe the result waits until every hero's down animation has played.
            down=float(meta['animations']['down']['duration_s'])
            self.assertGreaterEqual(read('ui')['wipe_result_delay_sec'],down,'%s down %.2f s ends before the result shows'%(hero,down))
    def test_pixel_art(self):
        # KES-C-37: data/pixel_art.json against the installed packs and sets.
        a=read('pixel_art')
        s=read('sprites')
        self.assertTrue(isinstance(a['scale'],int) and a['scale']>=1 and a['scale']==s['scale'],'one whole-number art scale')
        packs={}
        for g,path in a['packs'].items():
            f=base/'game'/path.removeprefix('res://')
            m=json.loads(f.read_text(encoding='utf-8'))
            self.assertEqual((m['kind'],m['group']),('kestrel.pixel_pack',g))
            for k,e in m['items'].items():
                png=f.parent/e['file']
                self.assertTrue(png.is_file(),png)
                self.assertIn('importer="keep"',(png.parent/(png.name+'.import')).read_text(encoding='utf-8'))
                self.assertEqual(hashlib.sha256(png.read_bytes()).hexdigest(),e['sha256'],png)
                packs[g+'.'+k]=e
        for r in a['required']:
            self.assertIn(r,packs,'required piece %s is in its pack'%r)
        for name,m in a['nine'].items():
            e=packs['ui.'+name]
            self.assertTrue(len(m)==4 and all(isinstance(v,int) and v>=0 for v in m),name)
            self.assertTrue(m[0]+m[2]<e['size'][0] and m[1]+m[3]<=e['size'][1],'%s margins fit %s'%(name,e['size']))
        for name in a['fills']:
            self.assertIn(name,a['nine'])
        stages=[x['id'] for x in read('battle')['stages']]
        self.assertEqual(set(a['stage_bg']),set(stages),'one background per stage')
        for st,bg in a['stage_bg'].items():
            self.assertIn(bg,a['required'])
            self.assertGreaterEqual(packs[bg]['size'][0]*a['scale'],720)
            self.assertGreaterEqual(packs[bg]['size'][1]*a['scale'],1280)
        self.assertIn(a['menu_bg'],a['required'])
        self.assertTrue(0<a['menu_dim']<=1 and 0<a['fill_alpha']<=1 and 0<=a['mob_outline_alpha']<=1)
        units=read('battle')['units']
        self.assertTrue(set(units)<=set(a['mobs']),'every battle unit has a pixel set')
        contract=json.loads((base/'art'/'contract.json').read_text(encoding='utf-8'))
        for u,path in a['mobs'].items():
            f=base/'game'/path.removeprefix('res://')
            meta=json.loads(f.read_text(encoding='utf-8'))
            self.assertEqual((meta['kind'],meta['hero'],meta['directions']),('kestrel.sprite_anim',u,['W']),u)
            self.assertEqual(meta['anchor'],contract['routes'][meta['route']]['anchor'])
            self.assertTrue(meta['review'].startswith('human:'),u)
            for anim in a['mob_animations']:
                self.assertIn(anim,meta['animations'],u)
                png=f.parent/meta['animations'][anim]['atlas']
                self.assertIn('importer="keep"',(png.parent/(png.name+'.import')).read_text(encoding='utf-8'))
        self.assertTrue(set(a['mob_facing_units'])<=set(units))
        self.assertTrue(0<a['mob_face_deadzone_px']<=48 and 0<a['corpse_linger_sec']<=2)
        fx=a['fx']
        self.assertTrue(fx['max_items']>0 and 0<fx['in_danger_alpha']<1 and 0<fx['area_alpha']<=1 and 0.5<=fx['area_span']<=3)
        self.assertTrue(isinstance(fx['scale_max'],int) and fx['scale_max']>=a['scale'])
        for k,v in fx['map'].items():
            self.assertIn('fx.'+v,packs,'fx.map %s -> fx.%s is in the effects pack'%(k,v))
        self.assertTrue(set(fx['big'])<=set(fx['map']))
        ups={x['id'] for x in read('upgrades')['upgrades']}
        icons=a['upgrade_icons']
        self.assertEqual(set(icons)-{'_default'},ups,'one icon per upgrade')
        for v in icons.values():
            self.assertTrue('ui.'+v in packs or 'icons.'+v in packs,v)
        # KES-C-79: one icon per concept: a battle upgrade's icon names what it improves, never the
        # weapon slot (sword) or the star rating.
        self.assertFalse({'icon_sword','icon_star'}&set(icons.values()))
        u=read('ui')
        for v in list(u['tab_icons'].values())+list(u['slot_icons'].values()):
            self.assertTrue('ui.'+v in packs or 'icons.'+v in packs,v)
        self.assertEqual(len(set(u['tab_icons'].values())),len(u['tab_icons']),'one icon per tab')
        # The C-72 icon table: one icon per concept, every icon in a pack; tabs, slots and battle
        # upgrades only use icons from it.
        ic={k:v for k,v in u['icon_concepts'].items() if k!='note'}
        self.assertGreaterEqual(len(ic),34)
        self.assertEqual(len(set(ic.values())),len(ic),'one icon per concept')
        for v in ic.values():
            self.assertTrue('ui.'+v in packs or 'icons.'+v in packs,v)
        self.assertTrue(set(u['tab_icons'].values())|set(u['slot_icons'].values())|set(icons.values())<=set(ic.values()))
    def test_impact(self):
        # KES-C-50 hit feel: data/impact.json (view only). Palette colours, whole art pixels,
        # bounded hitstop and shake, number sizes on the pixel font grid.
        m=read('impact'); a=read('pixel_art'); ui=read('ui'); b=read('battle')
        self.assertEqual(m['schema'],1)
        pal={c.lstrip('#').lower() for c in json.loads((base/'art'/'pixelart.json').read_text(encoding='utf-8'))['palette']['colors']}
        h=m['hitstop']
        self.assertTrue(isinstance(h['on'],bool) and isinstance(h['low_fx'],bool))
        self.assertTrue(0<h['budget_sec']<=0.25*h['window_sec'],'hitstop is a small share of real time')
        self.assertTrue(set(h['unbudgeted'])<=set(h['sec']))
        for k,v in h['sec'].items():
            self.assertTrue(0<v<=0.25,'%s hitstop is a few frames'%k)
            if k not in h['unbudgeted']:
                self.assertLessEqual(v,h['budget_sec'])
        self.assertTrue(h['sec']['boss_death']>=h['sec']['boss_land']>h['sec']['heavy'])
        s=m['shake']
        self.assertTrue(s['max_px']%a['scale']==0 and 0<s['max_px']<=24,'shake in whole art pixels, small')
        self.assertTrue(0<s['hz']<=60 and s['decay_per_sec']>0 and 0<s['proc_cap']<=0.5)
        self.assertTrue(all(0<v<=1 for v in s['trauma'].values()))
        self.assertNotIn('hit',s['trauma'],'normal hits do not shake')
        self.assertTrue(s['trauma']['boss_death']>=s['trauma']['boss_land']>s['trauma']['heavy'])
        self.assertTrue(set(s['cooldown_sec'])<=set(s['trauma']))
        f=m['flash']
        self.assertTrue(f['white_mod']>f['bright_mod']>1 and 0<f['white_sec']<=ui['fx']['hit_flash_sec'] and len(f['team_mod'])==3)
        # KES-C-65: the hero hit flashes white, then red, and jolts a little (whole art pixels).
        hh=m['hero_hit']
        self.assertTrue(0<hh['white_sec']<hh['tint_sec']<=0.5)
        self.assertTrue(isinstance(hh['jolt_art_px'],int) and 1<=hh['jolt_art_px']<=3 and 0<hh['jolt_sec']<=0.3 and 0<hh['jolt_hz']<=60)
        self.assertIn('hero_hit',m['particles']['burst'])
        # KES-C-65 warnings: a light wash (units inside stay visible), no hatching, a countdown front.
        w=ui['warn']
        self.assertTrue(0<w['area_alpha']<=0.2 and 0<w['fill_alpha']<=0.3,'warning washes stay light')
        self.assertTrue(0<w['front_width']<=6 and 0<w['final_sec']<=0.5 and 3<w['final_width']<=8)
        self.assertNotIn('stripe_spacing',ui['fx'])
        self.assertTrue(set(m['kill']['big'])<=set(b['units']))
        p=m['particles']
        self.assertTrue(0<p['busy']<=p['max'] and 0<m['numbers']['busy']<=64)
        self.assertTrue(0<p['max']<=400 and 0<p['max_rings']<=64 and 0<p['max_stars']<=64 and 0<p['in_danger_alpha']<1)
        for k,v in p['kinds'].items():
            self.assertTrue(isinstance(v['size'],int) and 1<=v['size']<=3,'%s: whole art pixels'%k)
            self.assertTrue(0<v['life'][0]<=v['life'][1]<=1.0 and 0<v['speed'][0]<=v['speed'][1])
            for c in v['colors']:
                self.assertIn(c.lower(),pal,'%s colour %s is in kestrel32'%(k,c))
        self.assertTrue(set(b['units'])<=set(p['unit_colors']))
        for u,cols in p['unit_colors'].items():
            for c in cols:
                self.assertIn(c.lower(),pal,u)
        rings=dict(p['rings'])
        for name,burst in p['burst'].items():
            for k,v in burst.items():
                if k=='ring':
                    rings[name+'.ring']=v
                elif k=='star':
                    self.assertTrue(isinstance(v['r'],int) and 1<=v['r']<=16 and 0<v['sec']<=0.3)
                    self.assertIn(v['color'].lower(),pal)
                else:
                    self.assertIn(k,p['kinds'],'%s burst uses a known particle kind'%name)
                    self.assertTrue(isinstance(v,int) and 0<v<=40)
        for name,r in rings.items():
            self.assertTrue(0<=r['from']<r['to'] and 0<r['sec']<=1 and isinstance(r['rel'],bool),name)
            self.assertIn(r['color'].lower(),pal,name)
        n=m['numbers']
        grid=ui['font_pixel']
        for k in ['size','pop_size','heavy_size','crit_size','crit_pop_size','reduced_size']:
            self.assertEqual(n[k]%grid,0,'number %s on the %d px font grid'%(k,grid))
        self.assertTrue(n['pop_size']>n['size'] and n['crit_pop_size']>n['crit_size']>=n['size'])
        self.assertTrue(n['outline_px']%a['scale']==0 and 0<n['fade_from']<1 and n['hop_sec']+n['rebound_sec']<ui['fx']['number_sec'])
        for c in n['colors'].values():
            self.assertIn(c.lower(),pal)
    def test_showcase(self):
        # KES-C-122: the hero arrival show and its 编队 guide (docs/plans/C-122.md).
        c=read('showcase')
        n=c['new']
        self.assertEqual(set(n),{'SR','SSR','UR'})
        for k in ('sec','rays','sparks','flash'):
            self.assertTrue(n['SR'][k]<n['SSR'][k]<n['UR'][k],'%s grows with the tier'%k)
        self.assertTrue(n['SR']['shake']<=n['SSR']['shake']<n['UR']['shake'])
        self.assertEqual([n[t]['gate'] for t in ('SR','SSR','UR')],[False,False,True])
        for t,x in n.items():
            self.assertTrue(0<x['charge']<=x['burst']<x['burst']+c['land_sec']+c['text_at']['stars']<=x['sec']+1e-6,t)
            for col in x['colors']:
                self.assertRegex(col,r'^[0-9a-f]{6}$')
        self.assertTrue(c['dupe']['sec']<n['SR']['sec'] and c['dupe']['stamp']<c['dupe']['fly'])
        steps=c['guide']['steps']
        self.assertEqual(steps[0]['at'],'home')
        ui=read('ui')
        for st in steps:
            self.assertIn(st['at'],('home','prepare'))
            self.assertTrue(st['target'].startswith('hero:') or st['target'] in ui['layout'],st['target'])
        self.assertTrue(read('recruit')['showcase'])
        self.assertNotIn('showcase',read('dev_tavern'))
    def test_transitions(self):
        # KES-C-70 pixel screen transitions: data/transitions.json (view only). One kind per
        # change of screen, each its own pattern; short (no phase drags, presses are dropped
        # only during cover + hold); low effects mode shortens or turns them off; whole art
        # pixels; kestrel32 colours.
        m=read('transitions'); a=read('pixel_art')
        self.assertEqual(m['schema'],1)
        pal={c.lstrip('#').lower() for c in json.loads((base/'art'/'pixelart.json').read_text(encoding='utf-8'))['palette']['colors']}
        self.assertIsInstance(m['on'],bool)
        self.assertTrue(0<=m['low_fx_scale']<1,'low effects mode shortens (or with 0 turns off) every transition')
        self.assertTrue(isinstance(m['cell'],int) and m['cell']%a['scale']==0 and 24<=m['cell']<=96,'blocks are whole art pixels')
        self.assertTrue(0<m['spread']<=1)
        self.assertIn(m['ink'].lower(),pal)
        k=m['kinds']
        self.assertEqual(set(k),{'battle_in','stage_start','result_in','home_in'})
        self.assertEqual(len({v['pattern'] for v in k.values()}),len(k),'each transition has its own pattern')
        for name,v in k.items():
            self.assertIn(v['pattern'],['diamond','dither','stairs','rain'],name)
            self.assertIn(v['edge'].lower(),pal,name)
            self.assertTrue(0<v.get('spread',m['spread'])<=1,name)
            for ph in ['cover_sec','hold_sec','reveal_sec']:
                self.assertTrue(0<v[ph]<=0.3,'%s %s is short'%(name,ph))
            self.assertLessEqual(v['cover_sec']+v['hold_sec'],0.3,'%s drops presses at most 0.3 s'%name)
            self.assertLessEqual(v['cover_sec']+v['hold_sec']+v['reveal_sec'],0.5,'%s is over within half a second'%name)
    def test_upgrades(self):
        # KES-C-32 in-run upgrades: pool size, levels, evolved forms, texts, offer and panel layout.
        import re
        u=read('upgrades'); b=read('battle'); ui=read('ui'); L=ui['layout']
        ups=u['upgrades']; maxl=u['max_level']
        self.assertGreaterEqual(len(ups),20,'about 20 upgrades')
        # KES-C-129: off on the main line (the chapter's dungeon stages) by the data switch; the cards stay.
        self.assertIs(u['main_line'],False)
        self.assertTrue(all(isinstance(x.get('dungeon'),dict) for x in b['stages']),'main line = the chapter stages with a dungeon block')
        self.assertGreaterEqual(maxl,3,'at least two stacks before the evolved form')
        ids=[x['id'] for x in ups]
        self.assertEqual(len(ids),len(set(ids)))
        names=[x['name'] for x in ups]+[x['evolve'] for x in ups]
        self.assertEqual(len(names),len(set(names)),'base and evolved names all distinct')
        self.assertNotIn(u['fallback']['id'],ids)
        falling={'cd','every','hit_cd','fall'}
        for x in ups:
            self.assertGreater(x['weight'],0,x['id'])
            self.assertEqual(len(x['lv']),maxl,x['id'])
            keys=set(x['lv'][0])
            for lv in x['lv']:
                self.assertEqual(set(lv),keys,x['id']+' every level has the same values')
            for t in (x['desc'],x.get('evolve_desc',x['desc'])):
                for k in re.findall(r'\{(\w+)\}',t):
                    self.assertIn(k,keys,'%s text uses %s'%(x['id'],k))
            for k in keys:
                vals=[lv[k] for lv in x['lv']]
                if isinstance(vals[0],bool):
                    continue
                for a,c in zip(vals,vals[1:]):
                    if k in falling:
                        self.assertLessEqual(c,a,'%s %s gets shorter with level'%(x['id'],k))
                    else:
                        self.assertGreaterEqual(c,a,'%s %s grows with level'%(x['id'],k))
                if k in falling:
                    self.assertGreater(vals[0],0,'%s %s > 0'%(x['id'],k))
            self.assertNotEqual(x['lv'][-1],x['lv'][-2],x['id']+' evolved form is stronger')
        self.assertTrue(set(b['units'])<=set(u['xp']['units']),'every unit gives XP')
        xp=u['xp']; self.assertTrue(xp['base']>=1 and xp['step']>=0 and xp['cap']>=xp['base'])
        # KES-C-68: no level-up in the first first_sec seconds (about 20), XP banks up to first_bank levels.
        self.assertTrue(15<=xp['first_sec']<=30 and isinstance(xp['first_bank'],int) and xp['first_bank']>=1,'first level-up wait')
        self.assertLess(xp['first_sec'],min(x['star_time'] for x in b['stages'] if 'field' in x),'the wait ends before any time star (KES-C-66: no stage time limit)')
        oc=u['offer']; self.assertEqual(oc['count'],3,'three cards'); self.assertTrue(oc['owned_weight']>=1 and oc['evolve_weight']>=1)
        self.assertEqual(len(L['levelup_cards']),oc['count'])
        panel=L['levelup_panel']
        def overlap(a,c):
            return a[0]<c[0]+c[2] and c[0]<a[0]+a[2] and a[1]<c[1]+c[3] and c[1]<a[1]+a[3]
        for i,r in enumerate(L['levelup_cards']):
            self.assertTrue(r[2]>=96 and r[3]>=96,'cards at least 48 dp')
            self.assertTrue(panel[0]<=r[0] and r[0]+r[2]<=panel[0]+panel[2] and panel[1]<=r[1] and r[1]+r[3]<=panel[1]+panel[3],'card inside the panel')
            for c in L['levelup_cards'][i+1:]:
                self.assertFalse(overlap(r,c))
        self.assertTrue(0<=panel[0] and panel[0]+panel[2]<=720 and 0<=panel[1] and panel[1]+panel[3]<=1280)
        # KES-C-77 博闻: one card more (talent_fx offer_add) on the taller panel, two rows of two.
        extra=1     # KES-C-101: no talent gives 博闻's extra card any more; the four-card layout stays
        c4,p4=L['levelup_cards4'],L['levelup_panel4']
        self.assertEqual(len(c4),oc['count']+extra)
        self.assertTrue(0<=p4[0] and p4[0]+p4[2]<=720 and 0<=p4[1] and p4[1]+p4[3]<=1280)
        for i,r in enumerate(c4):
            self.assertTrue(r[2]>=200 and r[3]==L['levelup_cards'][0][3],'four cards as tall as three, no narrower: %s'%r)
            self.assertTrue(p4[0]<=r[0] and r[0]+r[2]<=p4[0]+p4[2] and p4[1]+100<=r[1] and r[1]+r[3]<=p4[1]+p4[3]-100,'card inside the panel, title and owned line clear')
            for c in c4[i+1:]:
                self.assertFalse(overlap(r,c))
        xb=L['xp_bar']; self.assertTrue(xb[1]+xb[3]<=L['top_bar'][1]+L['top_bar'][3],'XP bar inside the top bar')
        for k in ('level','levelup_title','levelup_evolve','levelup_new','levelup_lv','levelup_owned'):
            self.assertTrue(ui['text'][k],k)
        # KES-C-57: card text rows in order, inside the card (the GDScript test c57_text_fit checks every description).
        T=L['levelup_text']
        self.assertTrue(0<T['icon_y']<T['tag_y']<T['tag_y']+T['tag_h']<=T['name_y']<T['name_y']+T['name_h']<T['desc_y']<min(c[3] for c in L['levelup_cards']),T)
        self.assertTrue(all(0<T[k]*2<min(c[2] for c in L['levelup_cards'])-48 for k in ('name_inset','desc_inset')),'name and description at least two characters wide')
        text=json.dumps(u,ensure_ascii=False)
        for w in ('充值','购买','元','¥','$'):
            self.assertNotIn(w,text)

    def test_text_server_data(self):
        """KES-C-57: exports carry the ICU break data, or Chinese only wraps at spaces on Android and lines run out of their box."""
        proj=(base/'game'/'project.godot').read_text(encoding='utf-8')
        sec=proj.split('[internationalization]',1)
        self.assertEqual(len(sec),2,'project.godot has an [internationalization] section')
        body=sec[1].split('\n[',1)[0]
        self.assertIn('locale/include_text_server_data=true',body.split(),'include_text_server_data must stay true (KES-C-57)')

    def test_sfx(self):
        s=read('sfx')
        self.assertTrue(8000<=s['mix_rate']<=48000 and 1<=s['voices']<=12,'docs/05: at most 12 voices')
        self.assertTrue(0<s['attack_sec']<0.05 and s['volume_db']<=0)
        # KES-C-69: hits within 80 ms merge (docs/05), every limit is a gap and a voice count, a batch keeps a few cues.
        self.assertTrue(0<s['limits']['hit']['gap_sec']<=0.08)
        for k,lim in list(s['limits'].items())+[('default',s['default_limit'])]:
            self.assertEqual(set(lim),{'gap_sec','max_live'},k)
            self.assertTrue(0<=lim['gap_sec']<=1 and 1<=lim['max_live']<=s['voices'],k)
        self.assertTrue(1<=s['max_per_batch']<=s['voices'])
        b=s['buses']
        self.assertEqual((b['sfx'],b['music']),('Sfx','Music'))
        self.assertTrue(b['sfx_limit_db']<=b['master_limit_db']<=-0.5)
        # KES-C-65: heroes hit together play one hurt (its limits gap), on its own player, a little over the clips.
        self.assertIn('hurt',s['solo']); self.assertTrue(0<s['limits']['hurt']['gap_sec']<=0.3)
        # KES-C-90: an enemy normal attack on a hero has its own cue per kind (else hurt), each solo with one voice,
        # so many enemies hitting at once give one sound; a skill hit or a fall in the same batch keeps its own.
        td=s['events']['team_damage']
        self.assertEqual((td['by'],td['map'],td['else']),('basic',{'physical':'mob_hit_phys','magic':'mob_hit_magic'},'hurt'))
        for cue in td['map'].values():
            self.assertIn(cue,s['solo']); self.assertEqual(s['limits'][cue]['max_live'],1)
            self.assertIn(cue,s['replaces']['hurt']); self.assertIn(cue,s['replaces']['hero_down'])
        self.assertTrue(all(-6<=v<=6 for v in s['cue_gain_db'].values()))
        # KES-C-69: levelled WAVs peak at art/sfx_mix.json peak_db, so a solo voice stays under -6 dBFS.
        peak=json.loads((base/'art/sfx_mix.json').read_text(encoding='utf-8'))['peak_db']
        self.assertLessEqual(s['volume_db']+peak+max(s['cue_gain_db'].values()),-6,'a solo clip still peaks under -6 dBFS')
        self.assertEqual(set(s['results']),{'victory','defeat'})
        # K03d tones stay as the fallback of the six original cues.
        self.assertEqual(set(s['sounds']),{'hit','hurt','shield_break','wave_start','victory','defeat'})
        self.assertTrue(set(s['results'].values())<=set(s['sounds']))
        # KES-C-38 / KES-C-69: every cue the game names is a layered WAV of tools/sfx_mix.py (art/sfx_mix.json);
        # an events entry is a cue or {by, map, else, flag}; a cue with variants plays those clips.
        prof=json.loads((base/'art/elevenlabs.json').read_text(encoding='utf-8'))
        mix=json.loads((base/'art/sfx_mix.json').read_text(encoding='utf-8'))
        cues=set(s['results'].values())|set(s['ui'].values())
        for v in s['events'].values():
            if isinstance(v,dict):
                self.assertTrue(set(v)<={'by','map','else','flag'} and v['by'],v)
                cues|=set(v['map'].values())|set(v.get('flag',{}).values())|{v.get('else','')}
            else:
                cues.add(v)
        for per in s['unit_events'].values(): cues|=set(per.values())
        cues.discard('')
        for cue,vs in s['variants'].items():
            self.assertIn(cue,cues); self.assertTrue(vs and set(vs)<=set(mix['cues']),cue)
        cues-=set(s['variants'])
        self.assertTrue(cues<=set(mix['cues']),cues-set(mix['cues']))
        for k,steps in s['pitch'].items():
            self.assertTrue(steps and all(0.8<=x<=1.25 for x in steps),k)
        for k,rep in s['replaces'].items():
            self.assertIn(k,cues); self.assertTrue(set(rep)<=cues|set(s['variants']),k)
        self.assertTrue(set(s['music'].values())<=set(prof['music']))
        # KES-C-49: separate stage, boss and home tracks; overlays pick the scene, a change crossfades.
        # KES-C-120: the jungle and dungeon stages each have their own stage track (stage_<theme>, every art
        # theme of dungeon.json), one boss track; 设置 volume levels from silent to 0 dB, one per ui.json step.
        dun,u=read('dungeon'),read('ui')
        # KES-C-135 (owner Q-181): no candidate tracks or ambience picks of the experiment; only the dungeon has an
        # ambient loop, the jungle none.
        mbase={'stage','boss','home'}|{'stage_'+k for k in dun['art']['themes']}
        self.assertEqual(set(s['music']),mbase)
        items={it['id'] for it in dun['ambience']['items']}
        for th in dun['art']['themes']:
            self.assertNotIn(th+'_music',items); self.assertNotIn(th+'_amb',items)
        snd={k for k in dun['ambience']['fx']['sound'] if k not in ('db','bus')}
        self.assertEqual(snd,{'dungeon'})
        self.assertEqual(len(set(s['music'].values())),len(s['music']))
        lv=s['volume_levels_db']
        self.assertEqual(len(lv),u['volume_max']+1)
        self.assertTrue(lv[0]<=-60 and lv[-1]==0 and all(a<b for a,b in zip(lv,lv[1:])),lv)
        self.assertTrue(0<=u['music_level_default']<=u['volume_max'] and 0<=u['sfx_level_default']<=u['volume_max'])
        self.assertIn(dun['ambience']['fx']['sound']['bus'],s['buses'])
        self.assertEqual(set(s['music_overlays']),{'battle','home'})
        self.assertTrue(set(s['music_overlays']['battle']).isdisjoint(s['music_overlays']['home']))
        self.assertIn('',s['music_overlays']['battle']); self.assertIn('map',s['music_overlays']['home'])
        self.assertNotIn('result',s['music_overlays']['battle']+s['music_overlays']['home'])
        self.assertTrue(0<=s['music_fade_sec']<=3)
        self.assertEqual(set(s['ui']),{'click','choice','gold','draw','draw_rare'})
        self.assertEqual(s['rare_tiers'],['SSR','UR'])
        self.assertTrue(s['music_volume_db']<=0)
        self.assertTrue(-24<=s['clip_volume_db']<=0)
        self.assertEqual(s['clips_path'],'res://data/audio_clips.json')
        clips=read('audio_clips')
        self.assertEqual((clips['schema'],clips['provider']),(1,'elevenlabs'))
        for cue,c in clips['clips'].items():
            self.assertIn(cue,set(mix['cues'])|set(prof['music']))
            f=base/'game'/c['file'].removeprefix('res://')
            self.assertEqual(hashlib.sha256(f.read_bytes()).hexdigest(),c['sha256'],cue)
            if f.suffix=='.res':    # KES-C-49 music loop: a native Godot resource, no import step
                self.assertIn(cue,set(prof['music'])); self.assertTrue(c['loop'] and -12<=c['gain_db']<=6,cue)
            else:
                self.assertIn('importer="keep"',(f.parent/(f.name+'.import')).read_text(encoding='utf-8'))
        for k,segs in s['sounds'].items():
            self.assertTrue(segs,k)
            for g in segs:
                self.assertEqual(set(g),{'wave','f0','f1','at','sec','gain'},k)
                self.assertIn(g['wave'],('sine','square','triangle','saw','noise'),k)
                self.assertTrue(g['at']>=0 and s['attack_sec']<g['sec']<=1 and 0<g['gain']<=0.5,k)
                self.assertTrue(g['wave']=='noise' or (20<=g['f0']<=8000 and 20<=g['f1']<=8000),k)
            self.assertLessEqual(max(g['at']+g['sec'] for g in segs),1.5,k)
            for g in segs:   # overlapping segments cannot clip when summed
                self.assertLessEqual(sum(h['gain'] for h in segs if h['at']<=g['at']<h['at']+h['sec']),1.0,k)
    def test_probabilities(self):
        from collections import Counter
        self.assertEqual(Counter(pick((0,0),i)[0] for i in range(10000)),t['odds_bp'])
        self.assertEqual(Counter(pick((9,9),i)[0] for i in range(10000)),{'SSR':9800,'UR':200})
    def test_pity(self):
        self.assertEqual(pick((9,49),9999),('UR',(0,0)))
        self.assertEqual(pick((0,48),200),('SSR',(0,49)))
        self.assertEqual(pick((9,16),199),('UR',(0,0)))
        self.assertEqual(pick((0,2),2000),('SR',(1,3)))
        self.assertEqual(multi((0,0),[9999]*50)[0],(['SR']*9+['SSR'])*4+['SR']*9+['UR'])
    def test_batch(self):
        batch=multi((8,48),[9999]*10)
        self.assertEqual(batch[0][1],'UR')
        self.assertEqual(batch[1],(8,8))
    def test_duplicate(self):
        h=(0,0,0)
        for i in range(11): h=grant(*h)
        self.assertEqual(h,(5,0,0))
        self.assertEqual(grant(*h),(5,0,5))
    def test_rec_reference(self):
        # K07: the committed fixture equals what this reference produces today.
        self.assertEqual(json.loads(REC_FIXTURE.read_text(encoding='utf-8')),rec_reference(),
                         'rerun: python3 tools/verify.py --write-rec')
    def test_dev_tavern(self):
        # K07 dev test pool (docs/04 M2): four heroes, two pools with their own pity family,
        # 100 blue and gold tickets on reset, its own save file, the "开发测试池" label.
        d=read('dev_tavern')
        tiers={h['id']:h['tier'] for h in roster}
        self.assertEqual(d['label'],'开发测试池')
        self.assertEqual(d['grant'],{'blue':100,'gold':100})
        self.assertEqual(d['multi'],10)
        self.assertNotEqual(d['save_file'],read('save')['file'],'the test profile has its own file')
        self.assertRegex(d['save_file'],r'^[a-z][a-z0-9_]*$')
        self.assertEqual(d['anim_sec'],{'SR':0.6,'SSR':1.2,'UR':2.5},'docs/04 reveal times')
        self.assertTrue(d['keep']['placed']>=d['keep']['orders']>=10)
        pools=d['pools']
        self.assertEqual([p['ticket'] for p in pools],['blue','gold'])
        self.assertEqual(len({p['family'] for p in pools}),2,'blue and gold count separately')
        self.assertEqual(len({p['id'] for p in pools}),2)
        for p in pools:
            self.assertEqual(p['heroes'],{'SR':['bruno'],'SSR':['penny','nick'],'UR':['astra']},p['id'])
            for tier,ids in p['heroes'].items():
                self.assertTrue(all(tiers[i]==tier for i in ids),p['id'])
            self.assertTrue(isinstance(p['version'],int) and p['version']>=1)
        self.assertEqual(set(sum((sum(p['heroes'].values(),[]) for p in pools),[])),set(read('team')['selectable']))
        self.assertIn(d['trial_stage'],[x['id'] for x in read('battle')['stages']])
        L=d['layout']
        def inside(r):
            return r[0]>=0 and r[1]>=0 and r[2]>0 and r[3]>0 and r[0]+r[2]<=720 and r[1]+r[3]<=1280
        def overlap(a,b):
            return a[0]<b[0]+b[2] and b[0]<a[0]+a[2] and a[1]<b[1]+b[3] and b[1]<a[1]+a[3]
        self.assertEqual(len(L['pool_tabs']),len(pools))
        self.assertGreaterEqual(len(L['hero_rows']),4)
        self.assertEqual(len(L['slots']),d['multi'])
        self.assertEqual(set(L['place']),{'lead','aid','later'})
        main=L['pool_tabs']+[L[k] for k in ('single','multi','records','trial','reset','back')]
        # KES-C-79: 返回 sits in the header on every tavern screen.
        screens=[main,[L['skip'],L['back']],L['slots']+[L['ok'],L['back']],list(L['place'].values())+[L['back']],[L['back']],list(L['confirm'].values())]
        for taps in screens:
            for r in taps:
                self.assertTrue(inside(r) and r[2]>=96 and r[3]>=96,'tavern target at least 48 dp: %s'%r)
            for i in range(len(taps)):
                for j in range(i+1,len(taps)):
                    self.assertFalse(overlap(taps[i],taps[j]),'tavern targets overlap: %s %s'%(taps[i],taps[j]))
        for k in ('badge','notice','card','detail','record_first','confirm_panel'):
            self.assertTrue(inside(L[k]),k)
        self.assertEqual(len(L['pity']),2)
        shown=main+[L['badge'],L['notice']]+L['hero_rows']+L['pity']
        for i in range(len(shown)):
            self.assertTrue(inside(shown[i]))
            for j in range(i+1,len(shown)):
                self.assertFalse(overlap(shown[i],shown[j]),'dev tavern main screen overlaps: %s %s'%(shown[i],shown[j]))
        rows=L['record_first'][1]+L['record_first'][3]+(d['record_rows']-1)*L['record_step']
        self.assertTrue(L['record_first'][1]>=L['back'][1]+L['back'][3] and rows<=1280,'record rows between the header and the bottom')
        for k in ('title','tickets','version','single','multi','odds','worst','no_tickets','ticket_blue','ticket_gold','records',
                  'single_btn','multi_btn','records_short','pity_ur','pity_ssr','stars_full',
                  'records_empty','records_count','record_line','kind_single','kind_multi','trial','reset','reset_confirm','yes','no','back','skip','ok',
                  'kind_new','kind_shards','kind_star_up','kind_universal','stars','stars_max','lead','aid','later',
                  'placed_lead','placed_aid','placed_same','placed_bad','save_failed','save_reset'):
            self.assertTrue(d['text'][k],k)
        u=read('ui')
        self.assertTrue(u['text']['tavern'] and u['text']['dev_tavern'] and u['text']['trial_result'])
        # KES-C-79: the formal tavern is home's 酒馆 tab; the dev pool a button in 设置 (development
        # builds), which also shows the build version (C-27, project.godot).
        self.assertIn('tavern',u['layout']['home_tabs'])
        self.assertTrue(inside(u['layout']['settings_buttons']['dev']) and u['text']['dev_pool'])
        self.assertIn('%s',u['text']['map_version'])
        # No real money anywhere in the game text (docs/04: virtual test tickets only).
        money=('¥','￥','元','充值','购买','付费','支付','价格','人民币')
        for name in ('ui','dev_tavern','recruit'):
            for k,v in read(name)['text'].items():
                self.assertFalse(any(m in v for m in money),'%s text %s mentions money'%(name,k))
        # The formal export leaves the dev tavern out.
        presets=(base/'game'/'export_presets.cfg').read_text(encoding='utf-8')
        for line in presets.splitlines():
            if line.startswith('exclude_filter='):
                self.assertIn('src/dev/*',line)
                self.assertIn('data/dev_*.json',line)
    def test_recruit(self):
        # K07b (KES-C-35) formal tavern: the same four heroes as the dev pool in one standing
        # pool on the formal profile's recruitment tickets, no dev label, test file, grant,
        # trial or reset; tickets only from battles (progression.json recruit_tickets).
        r=read('recruit')
        d=read('dev_tavern')
        tiers={h['id']:h['tier'] for h in roster}
        for k in ('label','save_file','grant','trial_stage'):
            self.assertNotIn(k,r,'formal tavern has no dev field %s'%k)
        self.assertEqual((r['multi'],r['anim_sec'],r['keep'],r['record_rows']),(d['multi'],d['anim_sec'],d['keep'],d['record_rows']))
        pools=r['pools']
        self.assertEqual(len(pools),1)
        p=pools[0]
        self.assertEqual(p['heroes'],{'SR':['bruno'],'SSR':['penny','nick'],'UR':['astra']})
        for tier,ids in p['heroes'].items():
            self.assertTrue(ids and all(tiers[i]==tier for i in ids))
        self.assertTrue(set(sum(p['heroes'].values(),[]))<=set(read('team')['selectable']),'drawn heroes can be fielded')
        self.assertNotIn(p['family'],{x['family'] for x in d['pools']},'formal pity apart from the dev pools')
        self.assertTrue(isinstance(p['version'],int) and p['version']>=1)
        rt=read('progression')['recruit_tickets']
        self.assertEqual(set(rt),{'ticket','victory','first_clear','star'})
        self.assertEqual(rt['ticket'],p['ticket'],'battles pay the ticket the pool takes')
        self.assertTrue(all(isinstance(rt[k],int) and rt[k]>=0 for k in ('victory','first_clear','star')))
        self.assertGreaterEqual(rt['first_clear'],r['multi'],'a first clear pays at least one ten pull')
        self.assertNotIn(rt['ticket'],('coins','scrap'))
        L=r['layout']
        for k in ('trial','reset','badge','confirm','confirm_panel'):
            self.assertNotIn(k,L,'formal tavern has no %s'%k)
        def inside(x):
            return x[0]>=0 and x[1]>=0 and x[2]>0 and x[3]>0 and x[0]+x[2]<=720 and x[1]+x[3]<=1280
        def overlap(a,b):
            return a[0]<b[0]+b[2] and b[0]<a[0]+a[2] and a[1]<b[1]+b[3] and b[1]<a[1]+a[3]
        self.assertEqual(len(L['pool_tabs']),len(pools))
        self.assertGreaterEqual(len(L['hero_rows']),sum(len(v) for v in p['heroes'].values()))
        self.assertEqual(len(L['slots']),r['multi'])
        self.assertEqual(set(L['place']),{'lead','aid','later'})
        main=L['pool_tabs']+[L[k] for k in ('single','multi','records','back')]
        screens=[main,[L['skip'],L['back']],L['slots']+[L['ok'],L['back']],list(L['place'].values())+[L['back']],[L['back']]]
        for taps in screens:
            for x in taps:
                self.assertTrue(inside(x) and x[2]>=96 and x[3]>=96,'tavern target at least 48 dp: %s'%x)
            for i in range(len(taps)):
                for j in range(i+1,len(taps)):
                    self.assertFalse(overlap(taps[i],taps[j]),'tavern targets overlap: %s %s'%(taps[i],taps[j]))
        # KES-C-79: the pool banner, a row per hero, the two pity bars, the notice line, 单抽 / 十连.
        self.assertEqual(len(L['pity']),2)
        shown=main+[L['notice']]+L['hero_rows']+L['pity']
        for i in range(len(shown)):
            self.assertTrue(inside(shown[i]))
            for j in range(i+1,len(shown)):
                self.assertFalse(overlap(shown[i],shown[j]),'tavern main screen overlaps: %s %s'%(shown[i],shown[j]))
        rows=L['record_first'][1]+L['record_first'][3]+(r['record_rows']-1)*L['record_step']
        self.assertTrue(L['record_first'][1]>=L['back'][1]+L['back'][3] and rows<=1280,'record rows between the header and the bottom')
        for k in ('single_btn','multi_btn','records_short','pity_ur','pity_ssr','stars_full'):
            self.assertTrue(r['text'][k],k)
        self.assertEqual(r['text']['tickets'].count('%d'),len({x['ticket'] for x in pools}))
        for k in ('title','tickets','version','single','multi','odds','worst','no_tickets','ticket_'+p['ticket'],'records',
                  'records_empty','records_count','record_line','kind_single','kind_multi','back','skip','ok',
                  'kind_new','kind_shards','kind_star_up','kind_universal','stars','stars_max','not_owned','lead','aid','later',
                  'placed_lead','placed_aid','placed_same','placed_bad','save_failed'):
            self.assertTrue(r['text'][k],k)
        for k in ('trial','reset','reset_confirm','save_reset'):
            self.assertNotIn(k,r['text'])
        self.assertIn('%d',read('ui')['text']['tickets_gain'])
        # The formal pack keeps the formal tavern: nothing of it lives under src/dev/ or data/dev_*.
        for f in ('game/src/meta/tavern_flow.gd','game/src/ui/tavern_view.gd','game/data/recruit.json'):
            self.assertTrue((base/f).is_file(),f)
        self.assertFalse((base/'game'/'src'/'dev'/'tavern_view.gd').exists())
    def test_unlocks(self):
        # KES-C-80 unlocks.json: features opened by a stage's first clear (C-72 plan A order), their
        # first-time intros and the chapter 2 placeholder.
        c=read('unlocks')
        u=read('ui')
        b=read('battle')
        L=u['layout']
        self.assertEqual(set(c),{'note','features','tabs','intros','chapter2','kit'})
        ids=[f['id'] for f in c['features']]
        self.assertEqual(len(set(ids)),len(ids),'feature IDs unique')
        order=stage_order(b)
        concepts=set(v for k,v in u['icon_concepts'].items() if k!='note')
        for f in c['features']:
            self.assertEqual(set(f),{'id','stage','name','icon'},f)
            self.assertRegex(f['id'],r'^[a-z][a-z0-9_]*$')
            self.assertIn(f['stage'],order,'%s opens on a stage of the order'%f['id'])
            self.assertTrue(f['name'].strip(),f)
            self.assertIn(f['icon'],concepts,'%s icon in the one-icon-one-concept table'%f['id'])
        at=[order.index(f['stage']) for f in c['features']]
        self.assertEqual(at,sorted(at),'features listed in the order they open')
        self.assertEqual({f['id']:f['stage'] for f in c['features']},{'hero':'pine_01','talent':'pine_01','team':'pine_02','stars':'pine_02',
            'codex':'pine_03','tavern':'pine_04','hero_star':'pine_04','workshop':'pine_05','chapter2':'pine_05','nightmare':'pine_05'},
            'C-72 plan A with KES-C-101 (C-94#37): 1-1 英雄和技能天赋 → 1-2 编队和星章 → 1-3 图鉴 → 1-4 酒馆和星级 → 1-5 工坊; no 远征团等级')
        # KES-C-100: with the new gear on, 工坊 goes and 市场 opens with 关卡星章 on 1-2 (gear.json market.stage).
        kit=c['kit']
        self.assertEqual(set(kit),{'note','drop','features','intros'})
        self.assertEqual(kit['drop'],['workshop'])
        self.assertEqual([(f['id'],f['stage'],f['after']) for f in kit['features']],[('market',read('gear')['market']['stage'],'stars')])
        for f in kit['features']:
            self.assertEqual(set(f),{'id','stage','name','icon','after'})
            self.assertIn(f['icon'],concepts)
            self.assertIn(f['after'],ids)
            self.assertEqual(order.index(f['stage']),order.index({x['id']:x['stage'] for x in c['features']}[f['after']]),'opens with the feature it follows')
        self.assertTrue(set(kit['intros'])<=set(ids)-set(kit['drop'])|{f['id'] for f in kit['features']})
        # 编队's slot opens on the same stage (team.json slot_unlock), so 编队 never shows a team of one.
        self.assertEqual(read('team')['slot_unlock'][1],{f['id']:f['stage'] for f in c['features']}['team'])
        self.assertTrue(set(c['tabs'])<=set(u['tabs'])-{'home'} and set(c['tabs'].values())<=set(ids),'tabs name a tab and a feature')
        gear=[g[0] for g in read('progression')['gear']]
        pages={'home','hero','prepare','tree','tavern','map','codex','workshop'}
        texts=[]
        all_intros=list(c['intros'].items())+list(c['kit']['intros'].items())
        ids=ids+[f['id'] for f in c['kit']['features']]
        for k,it in all_intros:
            self.assertIn(k,ids,'an intro belongs to a feature')
            if 'dot' in it:
                self.assertEqual(set(it),{'dot'})
                self.assertIn(it['dot'],c['tabs'],'a dot intro sits on a tab')
                continue
            self.assertEqual(set(it),{'result','steps'},k)
            self.assertTrue(it['result'].startswith(u['text']['to_home']),'the result button goes home: '+it['result'])
            texts.append(it['result'])
            self.assertTrue(it['steps'] and it['steps'][0]['at']=='home','an intro starts on 据点')
            for st in it['steps']:
                self.assertEqual(set(st),{'at','target','text'},st)
                self.assertIn(st['at'],pages)
                self.assertTrue(st['text'].strip())
                texts.append(st['text'])
                kind,_,arg=st['target'].partition(':')
                if kind=='tab':
                    self.assertIn(arg,u['tabs'])
                elif kind=='bag':
                    self.assertIn(arg,gear)
                elif kind in ('card','node'):
                    self.assertIn(arg,('free','open'))
                elif kind=='tavern':
                    self.assertIn(arg,read('recruit')['layout'])
                elif kind=='seg':
                    self.assertIn(arg,L['hero_seg'])     # KES-C-102: a tab of the hero page switch
                elif kind in ('kit','pick'):
                    self.assertEqual(arg,'new')          # KES-C-100: the new item's doll slot / its cell in the slot list
                elif kind!='act':
                    self.assertIn(st['target'],L,'a layout rect')
            self.assertLessEqual(len(max((s['text'] for s in it['steps']),key=len)),16,'one bubble line')
        c2=c['chapter2']
        self.assertEqual(set(c2),{'opens','rows'})
        self.assertIn(c2['opens'],ids)
        for code,name in c2['rows']:
            self.assertRegex(code,r'^2-\d$')
            self.assertTrue(name.strip())
        texts+=[f['name'] for f in c['features']]
        # KES-C-74 chapters: the preview names a chapter that has no stages yet.
        self.assertTrue(any(not ch['stages'] for ch in b['chapters']),'a chapter without stages for 下一轮开放')
        missing=json.loads((base/'art'/'source'/'pixelart'/'font'/'font.json').read_text(encoding='utf-8'))['missing_in_source']
        self.assertEqual([ch for ch in missing if ch in ''.join(texts)],[],'unlocks.json texts only use characters the pixel font has')
        for k in ('unlock_new','unlock_banked'):
            self.assertTrue(u['text'][k])
        self.assertIn('%d',u['text']['unlock_banked'])
    def test_huddle(self):
        # KES-C-103 集合 (KES-C-94 design 9.5): battle.json huddle rules and the ui.json button.
        h=read('battle')['huddle']
        self.assertIsInstance(h['on'],bool)
        self.assertTrue(1<=h['speed_mult']<=5 and 0<h['hold_sec']<=5 and 0<h['gather_max_sec']<=5,'huddle speed and times')
        self.assertTrue(h['cooldown_sec']>=h['gather_max_sec']+h['hold_sec'],'the cooldown outlasts a huddle')
        self.assertTrue(8<=h['spacing']<=80 and 0<h['separation']<=h['spacing'] and 0<h['arrive_px']<=20,'huddle spacing')
        self.assertTrue(isinstance(h['min_alive'],int) and 2<=h['min_alive']<=3)
        u=read('ui');L=u['layout'];b=u['huddle'];f=read('follow')
        self.assertEqual(b['screen'],[720,1280])
        self.assertIn(b['side'],('right','left'))
        self.assertTrue(isinstance(b['min_slots'],int) and 1<=b['min_slots']<=3 and isinstance(b['guide'],bool) and 0<b['guide_sec']<=15)
        self.assertTrue(b['d']>=96,'集合 at least 48 dp across')
        # Off the system gesture strips: as far from the bottom as the squad's feet (hero_margin) and
        # off the side edge; nothing of the top band, boss bar or 下一波 under it, on either side.
        self.assertTrue(b['margin_bottom']>=48 and b['margin_x']>=24)
        for side in ('right','left'):
            r=b['d']/2
            cx=b['margin_x']+r if side=='left' else 720-b['margin_x']-r
            cy=1280-b['margin_bottom']-r
            box=[cx-r,cy-r,b['d'],b['d']]
            self.assertTrue(box[0]>=0 and box[0]+box[2]<=720 and box[1]+box[3]<=1280,'集合 on screen (%s)'%side)
            self.assertTrue(box[1]>=L['field'][1],'集合 in the field, under the top band')
            for k in ('top_bar','boss_bar','next_wave','pause'):
                o=L[k]
                self.assertFalse(box[0]<o[0]+o[2] and o[0]<box[0]+box[2] and box[1]<o[1]+o[3] and o[1]<box[1]+box[3],'集合 over %s'%k)
        for k in ('huddle','huddle_guide','huddle_right','huddle_left'):
            self.assertTrue(u['text'][k],k)
        self.assertLessEqual(len(u['text']['huddle_guide']),12,'guide line at most 12 characters (design 9.6)')

    def test_first_event(self):
        draws=t['weekly']['gold']*(t['event_days']//7)+t['first_event_gold']
        self.assertEqual(draws,20)
        self.assertTrue(isclose(1-.98**draws,.332392,abs_tol=.000001))
if __name__=='__main__':
    assert sys.flags.optimize==0,'Run without -O'
    if '--write-rec' in sys.argv:
        REC_FIXTURE.parent.mkdir(parents=True,exist_ok=True)
        REC_FIXTURE.write_text(json.dumps(rec_reference(),separators=(',',':'))+'\n',encoding='utf-8')
        print('wrote',REC_FIXTURE.relative_to(base))
        sys.exit(0)
    unittest.main(verbosity=2)
