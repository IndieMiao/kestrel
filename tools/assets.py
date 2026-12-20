"""Preflight only. Offline, no credentials, no image editing or provider calls."""
from pathlib import Path
import json, argparse
root=Path(__file__).resolve().parents[1]
briefs=json.loads((root/'art/briefs.json').read_text(encoding='utf-8'))
example=json.loads((root/'art/manifest.example.json').read_text(encoding='utf-8'))
p=argparse.ArgumentParser()
p.add_argument('command',choices=['plan','generate'])
p.add_argument('--hero',default='bruno',choices=['bruno','penny','nick','astra'])
p.add_argument('--route',choices=['pixel','render','both'],default='both')
p.add_argument('--dry-run',action='store_true')
a=p.parse_args()
if a.command=='generate' and not a.dry_run:
    p.error('No vendor configured. Use --dry-run to inspect the local work orders.')
directions=example['directions']
spec={'idle':(6,8),'run':(8,12),'attack':(8,16),'hit':(4,12),'down':(8,12)}
tasks=[]
for route in ['pixel','render'] if a.route=='both' else [a.route]:
    side=96 if route=='pixel' else 192
    for action,(frames,fps) in spec.items():
        task=dict(example,asset_id=f'hero.{a.hero}.{action}.{route}.v001',route=route,
            source_brief='art/briefs.json#'+a.hero,frame_count_per_view=frames,fps=fps,
            content_px=[side,side],loop=action in ('idle','run'),
            prompt=' '.join([briefs['shared'],briefs[a.hero],briefs[route],action+'.','Avoid '+', '.join(briefs['avoid'])+'.']))
        tasks.append(task)
print(json.dumps({'mode':'offline_preflight','provider_requests':0,'frames':sum(t['frame_count_per_view']*len(directions) for t in tasks),'tasks':tasks},indent=2,ensure_ascii=True))
