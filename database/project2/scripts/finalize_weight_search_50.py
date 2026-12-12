"""Independently verify frozen tuning metrics and save reviewable evidence."""
import csv
from datetime import datetime,timedelta,timezone
import hashlib
import json
from pathlib import Path
import numpy as np
from sklearn.metrics import ndcg_score

ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/'data/weight_search_50_20261204'
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()

def main():
 result=json.loads((OUT/'training_result.json').read_text(encoding='utf-8'))
 config=json.loads((OUT/'frozen_config.json').read_text(encoding='utf-8'))
 frozen=json.loads((OUT/'frozen_judgments.json').read_text(encoding='utf-8'))
 pools=json.loads((OUT/'pool.json').read_text(encoding='utf-8'))
 assert config['held_out_queries']==[] and len(pools)==50
 assert sha(OUT/'frozen_judgments.json')==result['frozen_judgments_sha256']
 assert sha(OUT/'frozen_config.json')==result['frozen_config_sha256']
 assert sha(ROOT/'data/similarity_trial_snapshot_20261204.csv')==result['snapshot_sha256']
 archive=np.load(OUT/'components.npz',allow_pickle=False)
 index={int(mid):i for i,mid in enumerate(archive['ids'])}
 chosen=np.array([result['selected_weights'][k] for k in ['synopsis','genres','directors']])
 baseline=np.array([.8,.17,.03])
 independent={'original':[],'tuned':[]}
 label_rows=[]
 for qi,q in enumerate(pools):
  target=q['target']['movieid']; labels=frozen['judgments'][str(target)]
  labels={mid:(grade,reason) for mid,grade,reason in labels}
  assert len(labels)==6 and set(labels)=={c['movieid'] for c in q['candidates']}
  mids=np.array([c['movieid'] for c in q['candidates']])
  gains=np.array([2**labels[int(mid)][0]-1 for mid in mids])
  x=archive['scores'][qi,[index[int(mid)] for mid in mids]]
  for profile,w in [('original',baseline),('tuned',chosen)]:
   rank=np.lexsort((mids,-x[:,0],-(x@w)))
   ordinal=np.empty(6,dtype=float);ordinal[rank]=np.arange(6,0,-1)
   independent[profile].append(float(ndcg_score(gains[None,:],ordinal[None,:],k=5,ignore_ties=True)))
  for c in q['candidates']:
   grade,reason=labels[c['movieid']]
   label_rows.append({'查询序号':q['query_no'],'目标编号':target,'目标电影':q['target']['title'],
       '候选编号':c['movieid'],'候选电影':c['title'],'相关程度0到3':grade,'评分理由':reason})
 for profile,key in [('original','original_training_metrics'),('tuned','selected_training_metrics')]:
  assert abs(np.mean(independent[profile])-result[key]['mean_ndcg_at_5'])<1e-12
 with (OUT/'grid_search.csv').open(encoding='utf-8-sig',newline='') as f:grid=list(csv.DictReader(f))
 assert len(grid)==506
 assert max(float(r['ndcg_at_5']) for r in grid)==float(grid[0]['ndcg_at_5'])
 assert np.allclose([float(grid[0][k]) for k in ['synopsis','genres','directors']],chosen)
 assert abs(float(grid[0]['ndcg_at_5'])-np.mean(independent['tuned']))<1e-12
 refs=json.loads((OUT/'numpy_top10_reference.json').read_text(encoding='utf-8'))
 assert len(refs)==1000
 for qi,target in enumerate(config['training_queries']):
  for profile,w in [('original',baseline),('tuned',chosen)]:
   rows=sorted((r for r in refs if r['profile']==profile and r['target_movieid']==target),key=lambda r:r['rank_no'])
   assert len(rows)==10 and len({r['movieid'] for r in rows})==10 and all(r['movieid']!=target for r in rows)
   totals=archive['scores'][qi]@w;totals[index[target]]=-np.inf
   ordering=np.lexsort((archive['ids'],-archive['scores'][qi,:,0],-totals))[:10]
   assert [r['movieid'] for r in rows]==archive['ids'][ordering].tolist()
   assert np.allclose([r['similarity'] for r in rows],totals[ordering],atol=1e-12)
 with (OUT/'300条参考评分.csv').open('w',encoding='utf-8-sig',newline='') as f:
  writer=csv.DictWriter(f,fieldnames=list(label_rows[0]));writer.writeheader();writer.writerows(label_rows)
 metrics=json.loads((OUT/'per_query_training_metrics.json').read_text(encoding='utf-8'))
 assert len(metrics)==50
 assert sum(x['tuned_ndcg_at_5']>x['baseline_ndcg_at_5']+1e-12 for x in metrics)==result['queries_improved']
 assert sum(x['tuned_ndcg_at_5']<x['baseline_ndcg_at_5']-1e-12 for x in metrics)==result['queries_worsened']
 report=ROOT/'report.md'
 assert sha(report)=='c8d9b32b9c8dfa95a426507af0b96fc5f837488e7db3d288bef21978d3102c3b'
 verification={'verified_at':datetime.now(timezone(timedelta(hours=8))).isoformat(),
  'training_queries':50,'relevance_judgments':300,'grid_settings':506,
  'metrics_independently_match_sklearn':True,'top10_comparisons_verified':1000,
  'selected_weights':result['selected_weights'],'weights_frozen_at':result['frozen_at'],
  'training_result_sha256':sha(OUT/'training_result.json'),
  'judgments_sha256':sha(OUT/'frozen_judgments.json'),'config_sha256':sha(OUT/'frozen_config.json'),
  'external_validation_movies_supplied':0,'report_unchanged':True,
  'database_default_weights_changed':False}
 (OUT/'training_verification.json').write_text(json.dumps(verification,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
 names={}
 csv.field_size_limit(100_000_000)
 with (ROOT/'data/similarity_trial_snapshot_20261204.csv').open(encoding='utf-8',newline='') as f:
  snapshot=json.loads(next(csv.DictReader(f))['snapshot'])
 names={m['movieid']:f"{m['title']} ({m['year_released']})" for m in snapshot['movies']}
 lines=['50部电影调参结果','',f"权重冻结时间：{result['frozen_at']}",
  '训练候选比例：简介66%，题材26%，导演8%。',
  '原比例：简介80%，题材17%，导演3%。',
  '范围：简介50%～100%，导演0%～10%，其余为题材；步长1个百分点，共506组。',
  '样本：用户确认的50部电影，每部固定6部候选，共300条参考判断。',
  '候选由纯简介、原比例、较高题材权重和较高导演权重的结果轮流选取。',
  '评分由助手阅读简介后给出：0无关、1略相关、2较相关、3非常相关；每条理由另存CSV。',
  '评阅文件不显示候选的分数、排名、题材标签或导演身份；候选按编号排序。',
  '标签冻结后才进行权重搜索，没有根据搜索结果重写参考评分。',
  '目标：每部固定6部候选集内的NDCG@5平均值最高；这不是9951部全库检索的准确率。',
  f"原比例训练NDCG@5：{result['original_training_metrics']['mean_ndcg_at_5']:.6f}",
  f"候选比例训练NDCG@5：{result['selected_training_metrics']['mean_ndcg_at_5']:.6f}",
  f"纯简介训练NDCG@5：{result['synopsis_only_training_metrics']['mean_ndcg_at_5']:.6f}",
  '候选相对原比例：15部提高、25部不变、10部下降。',
  f"内部留一交叉检查NDCG@5：{result['leave_one_query_out_mean_ndcg_at_5']:.6f}。每次用49部选比例，再评剩余1部。",
  '内部留一平均分低于固定原比例，说明本轮训练提升不稳健，存在样本敏感性。',
  '因此66/26/8是本轮训练范围内的最佳候选，不能宣称为普遍最优或最终已验证的方案。',
  '下一步：用户在训练完成后另提供10部，不参与本轮调参；用冻结比例与原比例比较，记录结果，不据这10部再调权重。',
  '数据库默认函数当前仍使用原比例；本次训练未改写数据库数据、默认函数或主报告。',
  '排序得分已用scikit-learn独立复核；50部电影的新旧比例各前10名共1000条已核对。','',
  '【50部逐项训练得分】','目标编号 | 电影 | 原比例 | 候选比例 | 变化']
 for m in metrics:
  delta=m['tuned_ndcg_at_5']-m['baseline_ndcg_at_5']
  lines.append(f"{m['movieid']} | {m['title']} | {m['baseline_ndcg_at_5']:.4f} | {m['tuned_ndcg_at_5']:.4f} | {delta:+.4f}")
 lines+=['','【全库候选的新旧比例各前10名】','下面的电影未必都在已评阅的6部候选内，因此不能把训练候选集的得分套用为这些前十名的准确率。','']
 for target in config['training_queries']:
  lines.append(f"目标：{names[target]}，movieid={target}")
  for profile,label in [('original','原比例80/17/3'),('tuned','候选66/26/8')]:
   lines.append(label)
   for r in sorted((r for r in refs if r['target_movieid']==target and r['profile']==profile),key=lambda r:r['rank_no']):
    lines.append(f" {r['rank_no']:2d}. {names[r['movieid']]}；总分{r['similarity']:.4f}；简介{r['synopsis_similarity']:.4f}，题材{r['genre_similarity']:.4f}，导演{r['director_similarity']:.4f}")
  lines.append('')
 (ROOT/'data/50部电影调参结果_20261204.txt').write_text('\n'.join(lines)+'\n',encoding='utf-8')
 notes_path=ROOT/'data/pending_report_notes.json'
 notes=json.loads(notes_path.read_text(encoding='utf-8'))
 notes['weight_search_50'].update({'status':'Completed and frozen; ten user-supplied validation movies pending.',
   'reference_judgment_count':300,'weight_settings_searched':506,'selected_weights':result['selected_weights'],
   'evidence':'data/weight_search_50_20261204/training_verification.json',
   'training_result':'data/weight_search_50_20261204/training_result.json',
   'readable_results':'data/50部电影调参结果_20261204.txt',
   'reference_judgments':'data/weight_search_50_20261204/300条参考评分.csv',
   'caveat':'Small training gain, with 15 queries improved and 10 worsened; internal leave-one-out below baseline. Await unseen validation.',
   'database_default_weights_changed':False})
 notes['task2_decisions']['trained_candidate_weights']=result['selected_weights']
 notes['task2_decisions']['weight_status']='Original database trial remains 80/17/3; training candidate 66/26/8 frozen pending ten external validation movies.'
 notes_path.write_text(json.dumps(notes,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
 print(json.dumps(verification,ensure_ascii=False,indent=2))

if __name__=='__main__':main()
