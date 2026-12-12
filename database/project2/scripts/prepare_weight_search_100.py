"""Append 50 diverse queries; preserve the frozen first 50 and their labels."""
import csv,hashlib,json,math,shutil
from pathlib import Path
import numpy as np
ROOT=Path(__file__).resolve().parents[1]
PREV=ROOT/'data/weight_search_50_20261204'
OUT=ROOT/'data/weight_search_100_20261205'
OUT.mkdir(exist_ok=True)
if (OUT/'pool.json').exists():raise SystemExit('100-query pool already exists; reuse it.')
csv.field_size_limit(100_000_000)
with (ROOT/'data/similarity_trial_snapshot_20261204.csv').open(encoding='utf-8',newline='') as f:
 data=json.loads(next(csv.DictReader(f))['snapshot'])
movies=data['movies'];ids=np.array([m['movieid'] for m in movies]);index={int(mid):i for i,mid in enumerate(ids)}
old_config=json.loads((PREV/'frozen_config.json').read_text(encoding='utf-8'))
added=[9,64,85,96,102,165,259,563,
 712,963,967,978,980,983,10687,10641,10670,10684,
 106,2032,2337,2256,25,34,66,71,87,
 19,37,152,605,53,158,103,230,430,437,101,853,
 935,1080,1081,928,946,4423,773,874,3128,9754,1213]
assert len(added)==len(set(added))==50
train=old_config['training_queries']+added
assert len(train)==len(set(train))==100 and all(mid in index for mid in train)
v=np.load(ROOT/'data/similarity_trial_20261204/synopsis_vectors.npy',allow_pickle=False).astype(np.float64)
v/=np.linalg.norm(v,axis=1)[:,None]
g=np.zeros((len(movies),19),dtype=np.float64)
for i,m in enumerate(movies):g[i,np.array(m['genreids'])-1]=1
g/=np.linalg.norm(g,axis=1)[:,None]
directors=[set(d['peopleid'] for d in m['directors']) for m in movies]
old=np.load(PREV/'components.npz',allow_pickle=False)
assert np.array_equal(old['ids'],ids)
new_scores=[];pools=json.loads((PREV/'pool.json').read_text(encoding='utf-8'))
settings=old_config['candidate_sampling']
for no,target in enumerate(added,51):
 i=index[target]
 scores=np.column_stack([v@v[i],g@g[i],[len(s&directors[i])/math.sqrt(len(s)*len(directors[i])) for s in directors]])
 new_scores.append(scores);ranked_lists=[]
 for w in settings:
  total=scores@np.array(w);total[i]=-np.inf
  ranked_lists.append(np.lexsort((ids,-scores[:,0],-total))[:10])
 chosen=[]
 for rank in range(10):
  for ranked in ranked_lists:
   j=int(ranked[rank])
   if j not in chosen:chosen.append(j)
   if len(chosen)==6:break
  if len(chosen)==6:break
 def entry(j):
  m=movies[j];return {'movieid':m['movieid'],'title':m['title'],'year':m['year_released'],'synopsis':m['description']}
 pools.append({'query_no':no,'target':entry(i),'candidates':[entry(j) for j in sorted(chosen,key=lambda j:int(ids[j]))]})
np.savez_compressed(OUT/'components.npz',scores=np.concatenate([old['scores'],np.array(new_scores)]),ids=ids,queries=np.array(train))
(OUT/'pool.json').write_text(json.dumps(pools,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
for file in PREV.glob('judgments_*.json'):shutil.copyfile(file,OUT/file.name)
config={k:v for k,v in old_config.items() if k not in ['judgments_sha256','status']}
config.update({'training_queries':train,'held_out_queries':[],
 'status':'100 queries prepared; first 50 labels unchanged; new 50 pending assessment.',
 'previous_run':'data/weight_search_50_20261204',
 'previous_judgments_sha256':hashlib.sha256((PREV/'frozen_judgments.json').read_bytes()).hexdigest()})
(OUT/'config.json').write_text(json.dumps(config,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
with (OUT/'100部调参电影.csv').open('w',encoding='utf-8-sig',newline='') as f:
 w=csv.writer(f);w.writerow(['序号','movieid','电影','年份','国家','轮次'])
 for p in pools:
  t=p['target'];w.writerow([p['query_no'],t['movieid'],t['title'],t['year'],movies[index[t['movieid']]]['country'],'原50部' if p['query_no']<=50 else '新增50部'])
print(json.dumps({'training_queries':len(pools),'new_queries':len(added),'new_judgments_required':300,
 'original_judgments_preserved':300,'grid_settings':len(config['grid'])},ensure_ascii=False))
