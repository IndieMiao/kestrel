"""Offline design checks. Do not use this test oracle as a live reward service."""
import json, sys, unittest
from pathlib import Path
from math import isclose
base=Path(__file__).resolve().parents[1]
def read(name):
    return json.loads((base/'game'/'data'/(name+'.json')).read_text(encoding='utf-8'))
t=read('tavern')
roster=read('roster')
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
        self.assertEqual((len(b['stages']),len(p['gear']),len(p['talents'])),(3,7,9))
        for stage in b['stages']:
            self.assertIn(stage['reward'],[v[0] for v in p['gear']])
            ts=[w['at'] for w in stage['waves']]
            self.assertTrue(ts==sorted(set(ts)) and ts[0]==0 and ts[-1]<stage['limit'])
            for w in stage['waves']:
                self.assertTrue(w['units'].keys()<=b['units'].keys())
                self.assertTrue(all(i>0 for i in w['units'].values()))
    def test_battle_rules(self):
        b=read('battle')
        p=read('progression')
        sk=read('skills')
        f=read('follow')
        self.assertEqual(set(b['spawn_order']),set(b['units']))
        for uid,u in b['units'].items():
            self.assertTrue(u['hp']>0 and u['speed']>=0 and u['hit']>0 and u['reach']>0 and u['cd']>0 and u['tell']>0,uid)
            self.assertIn(u['shape'],['circle','line'],uid)
            if u['shape']=='circle':
                self.assertGreater(u['radius'],0,uid)
            else:
                self.assertTrue(u['length']>0 and u['width']>0 and u['charge_speed']>0,uid)
        self.assertTrue(b['units']['guard'].get('shield'))
        self.assertTrue(0<b['guard_factor']<1<b['broken_multiplier'] and 0<b['guard_front_deg']<360)
        self.assertTrue(b['guard_face_lock']>0 and b['guard_time']>0 and b['leader_cd']>0 and b['team_hp']>0)
        self.assertTrue(b['next_wave_min_gap']>0 and b['spawn_safe_dist']>0 and b['spawn_safe_sec']>0)
        bar=b['barrel']
        self.assertTrue(bar['radius']>0 and bar['damage']>0 and bar['fuse']>0 and bar['trigger']>0 and bar['hit_radius']>=0)
        ch=b['wave_choice']
        self.assertEqual(set(ch['options']),{'rush','regroup'})
        self.assertTrue(1<=ch['after_wave']<len(b['stages'][0]['waves']))
        self.assertTrue(0<ch['options']['rush']['attack_interval']<1)
        rg=ch['options']['regroup']
        self.assertTrue(0<rg['heal_ratio']<=1 and rg['shield']>=0 and rg['shield_sec']>=0)
        patterns={'lanes','flanks','gate','boss'}
        for stage in b['stages']:
            for w in stage['waves']:
                self.assertIn(w['pattern'],patterns)
                # K05a: optional extra groups, each with its own pattern and unit counts.
                for g in w.get('extra',[]):
                    self.assertEqual(set(g),{'pattern','units'},g)
                    self.assertIn(g['pattern'],patterns)
                    self.assertTrue(g['units'] and all(k in b['units'] and n>0 for k,n in g['units'].items()),g)
        self.assertFalse(any('extra' in w for w in b['stages'][0]['waves']),'1-1 waves unchanged (no extra groups)')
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
            if uid!='archer':
                self.assertFalse({'aim','face_lock','back_bonus','volley'}&set(u),uid+' keeps the 1-1 rules')
        # K05b ogre boss: rivet trial (weak point) and aftershock; 02 table row unchanged.
        o=b['units']['ogre']
        self.assertEqual((o['hp'],o['speed'],o['hit'],o['reach'],o['cd'],o['tell'],o['radius']),(620,45,54,245,4.2,1.25,135),'02 ogre row')
        tr=o['trial']
        self.assertTrue(isinstance(tr['first'],int) and isinstance(tr['every'],int) and 1<=tr['first'] and tr['every']>=2)
        self.assertTrue(tr['sec']>0 and 0<tr['taken']<1<tr['stun_taken'] and tr['stun_sec']>0,'trial: reduced, then stunned and exposed')
        self.assertTrue(tr['fail_tell']>0 and tr['fail_hit']>0 and tr['rivet_radius']>0 and 0<tr['rivet_hold']<tr['sec'])
        self.assertEqual(len(tr['rivets']),2)
        lo,hi=f['center_margin'],[f['world_size'][0]-f['center_margin'],f['world_size'][1]-f['center_margin']]
        for x,y in tr['rivets']:
            self.assertTrue(lo<=x<=hi[0] and lo<=y<=hi[1],'rally point can reach rivet (%s,%s)'%(x,y))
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
        # Skills: explicit IDs per prototype hero, no natural-language parsing at runtime.
        roster_ids={h['id'] for h in roster}
        for hid,slots in sk['heroes'].items():
            self.assertIn(hid,roster_ids)
            for slot in ('lead','assist'):
                sid=slots[slot]
                if sid is not None:
                    self.assertIn(sid,sk['skills'])
                    self.assertEqual((sk['skills'][sid]['hero'],sk['skills'][sid]['slot']),(hid,slot))
        self.assertIsNotNone(sk['heroes'][f['team']['lead']]['lead'],'the default lead needs a lead skill')
        # K04: every fielded hero has both a lead skill and an assist, dispatched by kind.
        lead_kinds={'boomerang','bounce_bomb','chain'}
        assist_kinds={'guard_shield','stick_bomb','sunder_spark','aftershock'}
        self.assertEqual(set(sk['heroes']),set(f['heroes']))
        lead_tags=set()
        for hid,slots in sk['heroes'].items():
            lead,assist=sk['skills'][slots['lead']],sk['skills'][slots['assist']]
            self.assertIn(lead['kind'],lead_kinds,hid)
            self.assertIn(assist['kind'],assist_kinds,hid)
            self.assertTrue(lead['name'] and assist['name'],hid)
            lead_tags|=set(lead.get('tags',[]))
        kinds=[sk['skills'][sk['heroes'][h]['assist']]['kind'] for h in sk['heroes']]
        self.assertEqual(len(set(kinds)),len(kinds),'assist kinds are unique (one slot each)')
        for sid,x in sk['skills'].items():
            if 'needs_lead_tag' in x:
                self.assertIn(x['needs_lead_tag'],lead_tags,sid)
        for x in sk['skills'].values():
            for t in x.get('tags',[]):
                self.assertIn(t,{'break','blast','jump','knockback'})
        boom=sk['skills']['bruno_boomerang']
        self.assertEqual((boom['range'],boom['damage_out'],boom['damage_back'],boom['half_width']),(245,28,28,22))
        self.assertEqual((boom['twin']['offset'],boom['twin']['half_width'],boom['twin']['ratio'],boom['twin']['gear']),(36,16,0.75,'twin'))
        self.assertIn(boom['twin']['gear'],[g[0] for g in p['gear']])
        pen=sk['skills']['penny_stick_bomb']
        self.assertEqual((pen['hits'],pen['fuse'],pen['radius'],pen['damage'],pen['cd']),(3,0.5,90,22,3.0))
        nk=sk['skills']['nick_sunder_spark']
        self.assertEqual((nk['damage'],nk['near'],nk['cd'],nk['noshield_interval']),(18,130,2.0,6.0))
        bb=sk['skills']['penny_bounce_bomb']
        self.assertEqual((bb['count_radius'],bb['fuse'],bb['radius'],bb['damage']),(105,0.35,105,48))
        arc=sk['skills']['nick_arc']
        self.assertEqual((arc['damage'],arc['jumps'],arc['jump_range'],arc['decay'],arc['target']),(42,2,150,0.2,'nearest'))
        hm=sk['skills']['astra_hammer']
        self.assertEqual((hm['damage'],hm['jumps'],hm['jump_range'],hm['decay'],hm['target']),(38,3,145,0.2,'fresh'))
        gs=sk['skills']['bruno_guard']
        self.assertEqual((gs['targets'],gs['shield'],gs['shield_sec'],gs['cd']),(2,18,3.0,6.0))
        af=sk['skills']['astra_aftershock']
        self.assertEqual((af['min_hits'],af['targets'],af['damage'],af['cd'],af['needs_lead_tag']),(2,2,20,3.0,'blast'))
        self.assertEqual(p['star_damage'][0],1.0)
        # K05b stage stars: clear, HP ratio left, battle time.
        st=p['stage_stars']
        self.assertEqual(set(st),{'hp_ratio','time_sec'})
        self.assertTrue(0<st['hp_ratio']<=1 and all(0<st['time_sec']<=x['limit'] for x in b['stages']))
        self.assertTrue(p['damage_per_level']>=0)
    def test_team(self):
        tm=read('team')
        f=read('follow')
        sk=read('skills')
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
        fieldable=set(start['owned'])|set(start['loans'])
        team=f['team']
        self.assertTrue({team['lead']}|set(team['aids'])<=fieldable,'default team must be fieldable at start')
        self.assertEqual(sorted(tm['selectable']),sorted(f['heroes']))
        self.assertTrue(set(tm['selectable'])<=fieldable and set(tm['selectable'])<=set(sk['heroes']))
    def test_stage_reward(self):
        b=read('battle')
        p=read('progression')
        def count(s):
            return sum(sum(w['units'].values())+sum(sum(g['units'].values()) for g in w.get('extra',[])) for w in s['waves'])
        s=next(x for x in b['stages'] if x['id']=='pine_01')
        enemies=count(s)
        self.assertEqual(enemies,27)
        gold=enemies*p['kill_gold']+len(s['waves'])*p['wave_gold']+p['win_gold']
        self.assertEqual((gold,p['stage_xp']),(164,20))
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
    def test_ui(self):
        u=read('ui')
        b=read('battle')
        f=read('follow')
        ids=[s['id'] for s in b['stages']]
        self.assertIn(u['stage'],ids)
        # K05a: playable stage order starts at the launch stage, follows battle.json order.
        order=u['stage_order']
        self.assertEqual(order[0],u['stage'])
        self.assertEqual(order,[i for i in ids if i in order],'stage_order follows battle.json')
        self.assertEqual(len(set(order)),len(order))
        self.assertTrue(set(u['stage_clear'])<=set(ids) and all(u['stage_clear'].values()))
        L=u['layout']
        def inside(r):
            return r[0]>=0 and r[1]>=0 and r[2]>0 and r[3]>0 and r[0]+r[2]<=720 and r[1]+r[3]<=1280
        rects=[L[k] for k in ('field','top_bar','bottom_bar','pause','next_wave','waves','hp','timer','panel','result_panel','result_retry','result_retry_pair','result_next',
                              'result_map','result_map_pair','map_title','boss_bar',
                              'result_team','prepare_faction','prepare_notice','prepare_back','prepare_start')]
        rects+=list(L['map_nodes'].values())
        rects+=list(L['panel_buttons'].values())+list(L['confirm_buttons'].values())+list(L['choice_cards'].values())
        rects+=list(L['prepare_slots'].values())+L['prepare_cards']
        self.assertEqual(set(L['prepare_slots']),{s['id'] for s in f['slots']})
        self.assertGreaterEqual(len(L['prepare_cards']),len(read('team')['selectable']))
        for r in L['prepare_cards']+list(L['prepare_slots'].values())+[L['prepare_back'],L['prepare_start'],L['result_team']]:
            self.assertTrue(r[2]>=96 and r[3]>=96,'prepare targets at least 48 dp: %s'%r)
        def overlap(a,b):
            return a[0]<b[0]+b[2] and b[0]<a[0]+a[2] and a[1]<b[1]+b[3] and b[1]<a[1]+a[3]
        taps=L['prepare_cards']+list(L['prepare_slots'].values())+[L['prepare_back'],L['prepare_start']]
        for i in range(len(taps)):
            for j in range(i+1,len(taps)):
                self.assertFalse(overlap(taps[i],taps[j]),'prepare targets overlap: %s %s'%(taps[i],taps[j]))
        for k in ('result_retry','result_retry_pair','result_next','result_map','result_map_pair'):
            self.assertFalse(overlap(L[k],L['result_team']),k)
        rp=L['result_panel']
        self.assertTrue(rp[0]<=L['result_team'][0] and L['result_team'][0]+L['result_team'][2]<=rp[0]+rp[2] and rp[1]<=L['result_team'][1] and L['result_team'][1]+L['result_team'][3]<=rp[1]+rp[3],'换队 inside the result panel')
        for r in rects:
            self.assertTrue(inside(r),r)
        field=L['field']
        self.assertEqual(field[1],f['screen_origin_y'],'field starts where the ground projection starts')
        self.assertAlmostEqual(field[3],f['world_size'][1]*f['y_scale'],msg='field height is the projected map depth')
        self.assertEqual(L['top_bar'][1]+L['top_bar'][3],field[1])
        self.assertEqual(L['bottom_bar'][1],field[1]+field[3])
        self.assertTrue(L['pause'][2]>=96 and L['pause'][3]>=96,'pause button at least 48 dp')
        self.assertEqual(set(L['panel_buttons']),{'resume','lift','sfx','retry','quit'})
        self.assertEqual(set(L['confirm_buttons']),{'yes','no'})
        self.assertEqual(set(L['choice_cards']),set(b['wave_choice']['options']))
        self.assertEqual(len(L['avatar_x']),len(f['slots']))
        self.assertTrue(all(v>0 for v in u['fx'].values()))
        self.assertTrue(0<u['fx']['circle_dim_alpha']<=1)
        self.assertTrue(set(b['units'])<=set(u['unit_names']))
        self.assertTrue(set(u['hints'])<=set(b['units'])|{'time'})
        t=u['text']
        # K05b: all three stages playable in order; one map node per stage; star labels.
        self.assertEqual(order,ids)
        self.assertEqual(set(L['map_nodes']),set(order))
        self.assertEqual(len(L['result_star_x']),3)
        self.assertIn('%d',t['star_hp']); self.assertIn('%d',t['star_time']); self.assertIn('%d',t['best'])
        for k in ('pause','resume','retry','quit','next_wave','victory','defeat','reward','gold','xp','first_clear','yes','no','next_stage','stage_label',
                  'map','map_title','star_clear','sfx_on','sfx_off'):
            self.assertTrue(t[k],k)
        for k in b['wave_choice']['options']:
            self.assertTrue(t[k] and t[k+'_desc'],k)
        for k in ('hp','time','quit','clear'):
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
        self.assertTrue(u['font_file'].startswith('res://assets/fonts/'))
        font=base/'game'/u['font_file'].removeprefix('res://')
        self.assertTrue(font.is_file() and font.read_bytes()[:4]==b'\x00\x01\x00\x00','font_file is a TrueType file')
        self.assertIn('SIL Open Font License',(font.parent/'OFL.txt').read_text(encoding='utf-8'))
        self.assertIn('importer="keep"',(font.parent/(font.name+'.import')).read_text(encoding='utf-8'))
        # K06a: save notices, the map wallet line and the notice panel; the session-only first
        # clear switch is gone (the profile books first clears).
        self.assertNotIn('first_clear_once_per_session',u)
        for k in ('recovered','reset','newer','team','failed'):
            self.assertTrue(t['save_'+k],k)
        self.assertTrue(t['notice_ok'])
        self.assertEqual(t['map_wallet'].count('%d'),4)
        np,ok=L['notice_panel'],L['notice_ok']
        self.assertTrue(inside(np) and ok[2]>=96 and ok[3]>=96,'notice button at least 48 dp')
        self.assertTrue(np[0]<=ok[0] and ok[0]+ok[2]<=np[0]+np[2] and np[1]<=ok[1] and ok[1]+ok[3]<=np[1]+np[3],'知道了 inside the notice panel')
        self.assertTrue(inside(L['map_wallet']))
        for r in L['map_nodes'].values():
            self.assertTrue(r[1]+r[3]<=L['map_wallet'][1],'map wallet line below the stage nodes')
        # K06b growth screen: one card per gear and talent, three slots, every target at least
        # 48 dp and none overlapping; 成长 on the result panel beside 换队.
        p=read('progression')
        self.assertEqual(len(L['grow_gear']),len(p['gear']))
        self.assertEqual(len(L['grow_talents']),len(p['talents']))
        self.assertEqual(set(L['grow_slots']),set(p['slots']))
        gtaps=L['grow_gear']+L['grow_talents']+list(L['grow_slots'].values())+[L['grow_back'],L['grow_level'],L['grow_reset']]
        for r in gtaps+[L['result_grow']]:
            self.assertTrue(inside(r) and r[2]>=96 and r[3]>=96,'growth targets at least 48 dp: %s'%r)
        for i in range(len(gtaps)):
            for j in range(i+1,len(gtaps)):
                self.assertFalse(overlap(gtaps[i],gtaps[j]),'growth targets overlap: %s %s'%(gtaps[i],gtaps[j]))
        for k in ('grow_title','grow_info','grow_stats','grow_detail','grow_notice'):
            self.assertTrue(inside(L[k]),k)
            for r in gtaps:
                self.assertFalse(overlap(L[k],r),'%s over a growth target'%k)
        for k in ('result_retry','result_retry_pair','result_next','result_map','result_map_pair','result_team'):
            self.assertFalse(overlap(L[k],L['result_grow']),k)
        self.assertTrue(rp[0]<=L['result_grow'][0] and L['result_grow'][0]+L['result_grow'][2]<=rp[0]+rp[2] and L['result_grow'][1]+L['result_grow'][3]<=rp[1]+rp[3],'成长 inside the result panel')
        for k in ('coins','scrap','xp','max_level','max_rank','owned','badge','locked','not_owned','unknown','nothing'):
            self.assertTrue(t['grow_err_'+k],k)
        for k in ('craft','equip','unequip','rank','level','reset'):
            self.assertTrue(t['grow_ok_'+k],k)
        for s in p['slots']:
            self.assertTrue(t['slot_'+s],s)
        for k in ('grow','grow_title','grow_info','grow_stats','grow_level_up','grow_level_max','grow_reset','drops','drop_new','drop_scrap'):
            self.assertTrue(t[k],k)
    def test_progression(self):
        # K06b: gear and talent effects are structured data dispatched by ID (docs/07), one
        # entry per gear / talent, with the numbers docs/03 gives.
        p=read('progression')
        b=read('battle')
        sk=read('skills')
        gear={g[0]:g for g in p['gear']}
        self.assertEqual(len(gear),7)
        self.assertTrue(all(len(g)==4 and g[2] in p['slots'] for g in p['gear']))
        self.assertEqual(p['slots'],['weapon','armor','badge'])
        self.assertEqual(set(gear),set(p['gear_fx']))
        self.assertEqual([t[0] for t in p['talents']],list(p['talent_fx']))
        self.assertEqual(len(p['talents']),9)
        normal=[g[0] for g in p['gear'] if g[2] in p['normal_slots']]
        self.assertEqual(normal,['edge','spring','plate','boots'])
        badges=[g[0] for g in p['gear'] if g[2]=='badge']
        self.assertEqual(sorted(badges),sorted(s['reward'] for s in b['stages']),'each badge is one stage first clear')
        self.assertIn(p['craft_unlock_stage'],[s['id'] for s in b['stages']])
        fx=p['gear_fx']
        self.assertEqual((fx['edge'],fx['spring'],fx['plate'],fx['boots']),
            ({'normal_add':0.15},{'lead_cd_mult':0.85},{'hp_add':60},{'speed_add':0.10,'anchor_add':0.10}))
        self.assertEqual(fx['twin']['range_add'],0.15)
        self.assertEqual(sk['skills'][fx['twin']['twin_skill']]['twin']['gear'],'twin')
        self.assertEqual((fx['fuse']['delay'],fx['fuse']['ratio'],fx['fuse']['lead_add']),(0.6,0.5,0.10))
        self.assertTrue(set(fx['fuse']['bomb_skills'])<=set(sk['skills']))
        self.assertTrue(all(sk['skills'][x]['kind'] in ('bounce_bomb','stick_bomb') for x in fx['fuse']['bomb_skills']))
        self.assertEqual((fx['coil']['extra_jumps'],fx['coil']['last_decay'],fx['coil']['interval_mult']),(1,0.25,0.92))
        self.assertTrue(set(fx['coil']['chain_kinds'])<={s['kind'] for s in sk['skills'].values()})
        self.assertEqual(p['talent_fx'],{'strike':{'normal_add':0.05},'cast':{'skill_add':0.05},'sunder':{'break_sec':0.4},
            'vigor':{'hp_add':15},'march':{'speed_add':0.04},'rescue':{'wave_heal':6},'purse':{'wave_gold':3},
            'forge':{'salvage_add':1},'scout':{'radius_add':6}})
        self.assertEqual((p['cost_per_rank'],p['craft_cost'],p['salvage'],p['xp_per_level'],p['max_level']),([60,120,240],24,6,100,20))
        self.assertTrue(0<p['gear_drop_per_wave']<1 and p['win_random_gear']>=0)
        # docs/03: 1-1 expects 4 x 0.3 + 1 = 2.2 normal templates a victory.
        s1=next(x for x in b['stages'] if x['id']=='pine_01')
        self.assertAlmostEqual(len(s1['waves'])*p['gear_drop_per_wave']+p['win_random_gear'],2.2)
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
            self.assertEqual((meta['kind'],meta['hero'],meta['directions'],meta['anchor']),
                             ('kestrel.sprite_anim',hero,contract['directions'],contract['anchor']),hero)
            self.assertTrue(meta['review'].startswith('human:'),hero)
            for a in s['animations']:
                png=meta_path.parent/meta['animations'][a]['atlas']
                self.assertTrue(png.is_file(),png)
                self.assertIn('importer="keep"',(png.parent/(png.name+'.import')).read_text(encoding='utf-8'))
    def test_sfx(self):
        s=read('sfx')
        self.assertTrue(8000<=s['mix_rate']<=48000 and 1<=s['voices']<=12,'docs/05: at most 12 voices')
        self.assertTrue(0<s['attack_sec']<0.05 and 0<s['hit_merge_sec']<=0.08 and s['volume_db']<=0)
        cues=set(s['events'].values())|set(s['results'].values())
        self.assertEqual(cues,{'hit','hurt','shield_break','wave_start','victory','defeat'})
        self.assertEqual(set(s['results']),{'victory','defeat'})
        self.assertTrue(cues<=set(s['sounds']))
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
    def test_first_event(self):
        draws=t['weekly']['gold']*(t['event_days']//7)+t['first_event_gold']
        self.assertEqual(draws,20)
        self.assertTrue(isclose(1-.98**draws,.332392,abs_tol=.000001))
if __name__=='__main__':
    assert sys.flags.optimize==0,'Run without -O'
    unittest.main(verbosity=2)
