"""Compare the original and frozen weights on the same five unseen queries."""
import csv,hashlib,json,math
from pathlib import Path
import numpy as np
ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/'data/validation_5_20261205'
csv.field_size_limit(100_000_000)
with (ROOT/'data/similarity_trial_snapshot_20261204.csv').open(encoding='utf-8',newline='') as f:
 snapshot=json.loads(next(csv.DictReader(f))['snapshot'])
movies=snapshot['movies'];ids=np.array([m['movieid'] for m in movies]);index={int(mid):i for i,mid in enumerate(ids)}
vectors=np.load(ROOT/'data/similarity_trial_20261204/synopsis_vectors.npy',allow_pickle=False).astype(np.float64)
vectors/=np.linalg.norm(vectors,axis=1)[:,None]
genres=np.zeros((len(movies),19))
for i,m in enumerate(movies):genres[i,np.array(m['genreids'])-1]=1
genres/=np.linalg.norm(genres,axis=1)[:,None]
directors=[set(d['peopleid'] for d in m['directors']) for m in movies]
saved=json.loads((OUT/'results.json').read_text(encoding='utf-8'))
references=json.loads((OUT/'reference_lookup.json').read_text(encoding='utf-8'))
summary=[];details=[]
for target in [9271,9399,9611,10667,252]:
 i=index[target];p=vectors@vectors[i];g=genres@genres[i]
 d=np.array([len(s&directors[i])/math.sqrt(len(s)*len(directors[i])) for s in directors])
 profiles={}
 for key,w in [('original_80_17_3',[.8,.17,.03]),('frozen_73_18_9',[.73,.18,.09])]:
  total=w[0]*p+w[1]*g+w[2]*d;total[i]=-np.inf
  order=np.lexsort((ids,-p,-total));order=order[order!=i]
  profiles[key]={'top10':ids[order[:10]].tolist(),'ranks':{int(ids[j]):rank for rank,j in enumerate(order,1)}}
  for rank,j in enumerate(order[:10],1):
   m=movies[j];details.append({'profile':key,'target_movieid':target,'target_title':movies[i]['title'],
    'rank':rank,'movieid':m['movieid'],'title':m['title'],'year':m['year_released'],
    'total':float(total[j]),'synopsis':float(p[j]),'genres':float(g[j]),'directors':float(d[j])})
 assert profiles['frozen_73_18_9']['top10']==[r['movieid'] for r in saved if r['target_movieid']==target]
 reference_hits={}
 for key,profile in profiles.items():
  reference_hits[key]=[r['reference'] for r in references if r['target_movieid']==target
    and any(m['movieid'] in profile['top10'] for m in r['matches'])]
 a=profiles['original_80_17_3']['top10'];b=profiles['frozen_73_18_9']['top10']
 summary.append({'movieid':target,'title':movies[i]['title'],'top10_overlap':len(set(a)&set(b)),
  'top1_unchanged':a[0]==b[0],'original_first':movies[index[a[0]]]['title'],
  'frozen_first':movies[index[b[0]]]['title'],'reference_title_hits':reference_hits,
  'frozen_top10_common_director_count':int(sum(d[index[mid]]>0 for mid in b))})
(OUT/'original_vs_frozen_comparison.json').write_text(json.dumps({'summary':summary,'details':details,
 'no_retuning':True,'reference_overlap_is_not_accuracy':True},ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
with (OUT/'原比例与冻结比例_同五部对照.csv').open('w',encoding='utf-8-sig',newline='') as f:
 w=csv.DictWriter(f,fieldnames=list(details[0]));w.writeheader();w.writerows(details)
notes_path=ROOT/'data/pending_report_notes.json'
notes=json.loads(notes_path.read_text(encoding='utf-8'))
notes['validation_five_movies']['original_weight_comparison']={
 'evidence':'data/validation_5_20261205/original_vs_frozen_comparison.json',
 'top10_candidate_overlap':[r['top10_overlap'] for r in summary],
 'top1_unchanged_count':sum(r['top1_unchanged'] for r in summary),
 'all_five_top10_have_zero_shared_director':True,
 'assessment':'No demonstrated clear improvement over original weights on these five queries; weak content matches remain. No retuning applied.'}
notes_path.write_text(json.dumps(notes,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
text_path=ROOT/'data/五部电影相似度测试_20261205.txt'
report=text_path.read_text(encoding='utf-8')
heading='【补充：同五部的原比例与冻结比例对照】'
if heading not in report:
 lines=[heading,'比较80/17/3与73/18/9，仅作事后评估，没有再次调参。',
  '4组前十候选集合完全相同，Dolittle前十重合9部；候选相同不代表顺序相同。',
  '4组第一名不变；圣诞男孩第一名从Once Upon a Snowman变为纳尼亚传奇第一部。',
  '两组比例对用户参考片单的前十重合项目相同；该重合不等于准确率。',
  '五组新比例的前十均没有共同导演，因此这批前十未显示导演9%的有效贡献。',
  '结论：本次独立测试没有显示新比例明显优于原比例；内容匹配的主要不足仍存在。',
  '同为单一题材且导演不同的候选之间，题材和导演分都一样，调权重不能改变其相互顺序。']
 text_path.write_text(report+'\n'+'\n'.join(lines)+'\n',encoding='utf-8')
print(json.dumps(summary,ensure_ascii=False,indent=2))
