"""Prepare 50-query reranking judgments; no new weights are fitted here."""
import csv,json,math,hashlib
from pathlib import Path
import numpy as np

ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/'data/weight_search_50_20261204'
OUT.mkdir(exist_ok=True)
csv.field_size_limit(100_000_000)
snapshot=ROOT/'data/similarity_trial_snapshot_20261204.csv'
with snapshot.open(encoding='utf-8',newline='') as f:
    data=json.loads(next(csv.DictReader(f))['snapshot'])
movies=data['movies'];ids=np.array([m['movieid'] for m in movies]);index={int(mid):i for i,mid in enumerate(ids)}
train=[969,1037,10191,10414,7514,10642,
 1216,1341,1325,962,1019,1074,351,2745,
 1430,1495,7984,982,2243,7807,1026,1075,1015,7659,
 98,5373,2344,2563,1309,7696,8305,
 5184,2119,729,1492,1826,
 8789,207,301,6003,316,264,
 741,7267,88,870,292,546,167,113]
assert len(train)==len(set(train))==50 and all(mid in index for mid in train)
vectors=np.load(ROOT/'data/similarity_trial_20261204/synopsis_vectors.npy',allow_pickle=False).astype(np.float64)
vectors/=np.linalg.norm(vectors,axis=1)[:,None]
genres=np.zeros((len(movies),19),dtype=np.float64)
for i,m in enumerate(movies): genres[i,np.array(m['genreids'])-1]=1
genres/=np.linalg.norm(genres,axis=1)[:,None]
directors=[set(d['peopleid'] for d in m['directors']) for m in movies]
grid=[[s/100,g/100,d/100] for s in range(50,101) for d in range(11) if (g:=100-s-d)>=0]
settings=[[1,0,0],[.8,.17,.03],[.5,.45,.05],[.8,.1,.1]]
components=[];pools=[]
for no,target in enumerate(train,1):
 i=index[target]
 scores=np.column_stack([vectors@vectors[i],genres@genres[i],
   [len(s&directors[i])/math.sqrt(len(s)*len(directors[i])) for s in directors]])
 components.append(scores)
 lists=[]
 for weights in settings:
  total=scores@np.array(weights);total[i]=-np.inf
  lists.append(np.lexsort((ids,-scores[:,0],-total))[:10])
 # Round-robin samples introduce differing feature tradeoffs; labels see no scores or ranks.
 chosen=[]
 for rank in range(10):
  for ranked in lists:
   j=int(ranked[rank])
   if j not in chosen:chosen.append(j)
   if len(chosen)==6:break
  if len(chosen)==6:break
 assert len(chosen)==6
 def entry(j):
  m=movies[j];return {'movieid':m['movieid'],'title':m['title'],'year':m['year_released'],'synopsis':m['description']}
 pools.append({'query_no':no,'target':entry(i),'candidates':[entry(j) for j in sorted(chosen,key=lambda j:int(ids[j]))]})
np.savez_compressed(OUT/'components.npz',scores=np.array(components),ids=ids,queries=np.array(train))
(OUT/'pool.json').write_text(json.dumps(pools,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
config={'training_queries':train,'held_out_queries':[],
 'held_out_source':'User will supply ten additional movies after training weights are frozen; do not preselect or inspect validation movies.',
 'candidate_sampling':settings,'candidates_per_training_query':6,
 'training_evaluation_scope':'Fixed six-candidate reranking sets, not an exhaustive relevance annotation of 9951 movies.',
 'grid':grid,'primary_metric':'Macro NDCG@5 within judged training candidate sets; gain 2^grade-1.',
 'secondary_metric':'Macro pairwise accuracy on candidate pairs with different relevance grades.',
 'assessor':'Assistant synopsis-based semantic judgments, not independent human/user annotations.',
 'rubric':{'0':'Unrelated central story; incidental words/names do not count.','1':'Loose shared background/theme only.',
 '2':'Related central premise, goal, or conflict.','3':'Strong specific story overlap or directly connected installment.'},
 'held_out_policy':'Freeze chosen weights before assessing held-out results; do not retune on held-out labels.',
 'snapshot_sha256':hashlib.sha256(snapshot.read_bytes()).hexdigest()}
(OUT/'config.json').write_text(json.dumps(config,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
with (OUT/'50部调参电影.csv').open('w',encoding='utf-8-sig',newline='') as f:
 w=csv.writer(f);w.writerow(['序号','movieid','电影','年份','候选数'])
 for p in pools:w.writerow([p['query_no'],p['target']['movieid'],p['target']['title'],p['target']['year'],6])
print(json.dumps({'queries':len(pools),'judgments_required':sum(len(p['candidates']) for p in pools),'weight_combinations':len(grid)},ensure_ascii=False))
