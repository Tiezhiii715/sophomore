"""Verify 100-query tuning without touching the user's future ten validation movies."""
import csv,json,hashlib
from datetime import datetime,timedelta,timezone
from pathlib import Path
import numpy as np
from sklearn.metrics import ndcg_score
ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/'data/weight_search_100_20261205'
PREV=ROOT/'data/weight_search_50_20261204'
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()

def main():
 result=json.loads((OUT/'training_result.json').read_text(encoding='utf-8'))
 config=json.loads((OUT/'frozen_config.json').read_text(encoding='utf-8'))
 frozen=json.loads((OUT/'frozen_judgments.json').read_text(encoding='utf-8'))
 old=json.loads((PREV/'frozen_judgments.json').read_text(encoding='utf-8'))
 pools=json.loads((OUT/'pool.json').read_text(encoding='utf-8'))
 assert len(pools)==100 and config['held_out_queries']==[]
 assert all(frozen['judgments'][k]==v for k,v in old['judgments'].items())
 assert sha(OUT/'frozen_judgments.json')==result['frozen_judgments_sha256']
 assert sha(OUT/'frozen_config.json')==result['frozen_config_sha256']
 archive=np.load(OUT/'components.npz',allow_pickle=False)
 index={int(mid):i for i,mid in enumerate(archive['ids'])}
 selected=np.array([result['selected_weights'][k] for k in ['synopsis','genres','directors']])
 weights={'original':[.8,.17,.03],'selected_on_50':[.66,.26,.08],'selected_on_100':selected}
 measured={k:[] for k in weights};label_rows=[]
 for qi,q in enumerate(pools):
  target=q['target']['movieid'];labels={mid:(g,reason) for mid,g,reason in frozen['judgments'][str(target)]}
  assert len(labels)==6 and set(labels)=={c['movieid'] for c in q['candidates']}
  mids=np.array([c['movieid'] for c in q['candidates']])
  gains=np.array([2**labels[int(mid)][0]-1 for mid in mids])
  x=archive['scores'][qi,[index[int(mid)] for mid in mids]]
  for profile,w in weights.items():
   rank=np.lexsort((mids,-x[:,0],-(x@np.array(w))))
   ordinal=np.empty(6);ordinal[rank]=np.arange(6,0,-1)
   measured[profile].append(float(ndcg_score(gains[None,:],ordinal[None,:],k=5,ignore_ties=True)))
  for c in q['candidates']:
   grade,reason=labels[c['movieid']]
   label_rows.append({'查询序号':q['query_no'],'目标编号':target,'目标电影':q['target']['title'],
    '候选编号':c['movieid'],'候选电影':c['title'],'相关程度0到3':grade,'评分理由':reason})
 comparison={key:float(np.mean(v)) for key,v in measured.items()}
 assert abs(comparison['original']-result['original_training_metrics']['mean_ndcg_at_5'])<1e-12
 assert abs(comparison['selected_on_100']-result['selected_training_metrics']['mean_ndcg_at_5'])<1e-12
 with (OUT/'grid_search.csv').open(encoding='utf-8-sig',newline='') as f:grid=list(csv.DictReader(f))
 assert len(grid)==506 and np.allclose([float(grid[0][k]) for k in ['synopsis','genres','directors']],selected)
 assert all(float(row['ndcg_at_5'])<=comparison['selected_on_100']+1e-12 for row in grid)
 refs=json.loads((OUT/'numpy_top10_reference.json').read_text(encoding='utf-8'))
 assert len(refs)==2000
 for qi,target in enumerate(config['training_queries']):
  for profile,w in [('original',np.array(weights['original'])),('tuned',selected)]:
   rows=sorted((r for r in refs if r['target_movieid']==target and r['profile']==profile),key=lambda r:r['rank_no'])
   totals=archive['scores'][qi]@w;totals[index[target]]=-np.inf
   rank=np.lexsort((archive['ids'],-archive['scores'][qi,:,0],-totals))[:10]
   assert len(rows)==10 and len({r['movieid'] for r in rows})==10 and all(r['movieid']!=target for r in rows)
   assert [r['movieid'] for r in rows]==archive['ids'][rank].tolist()
   assert np.allclose([r['similarity'] for r in rows],totals[rank],atol=1e-12)
 with (OUT/'600条参考评分.csv').open('w',encoding='utf-8-sig',newline='') as f:
  w=csv.DictWriter(f,fieldnames=list(label_rows[0]));w.writeheader();w.writerows(label_rows)
 csv.field_size_limit(100_000_000)
 with (ROOT/'data/similarity_trial_snapshot_20261204.csv').open(encoding='utf-8',newline='') as f:
  snapshot=json.loads(next(csv.DictReader(f))['snapshot'])
 names={m['movieid']:f"{m['title']} ({m['year_released']})" for m in snapshot['movies']}
 with (OUT/'新旧比例前十名对照.csv').open('w',encoding='utf-8-sig',newline='') as f:
  w=csv.writer(f);w.writerow(['方案','目标编号','目标电影','排名','候选编号','候选电影','总分','简介','题材','导演'])
  for r in refs:
   w.writerow([r['profile'],r['target_movieid'],names[r['target_movieid']],r['rank_no'],r['movieid'],names[r['movieid']],
    r['similarity'],r['synopsis_similarity'],r['genre_similarity'],r['director_similarity']])
 verification={'verified_at':datetime.now(timezone(timedelta(hours=8))).isoformat(),
  'training_queries':100,'reference_judgments':600,'first_50_judgments_unchanged':True,
  'grid_settings':506,'selected_weights':result['selected_weights'],'metrics_independently_match_sklearn':True,
  'same_100_query_metric_comparison':comparison,'top10_rows_verified':2000,
  'training_result_sha256':sha(OUT/'training_result.json'),'judgments_sha256':sha(OUT/'frozen_judgments.json'),
  'config_sha256':sha(OUT/'frozen_config.json'),'external_validation_movies_supplied':0,
  'database_default_weights_changed':False,'report_unchanged':sha(ROOT/'report.md')=='c8d9b32b9c8dfa95a426507af0b96fc5f837488e7db3d288bef21978d3102c3b'}
 assert verification['report_unchanged']
 (OUT/'training_verification.json').write_text(json.dumps(verification,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
 metrics=json.loads((OUT/'per_query_training_metrics.json').read_text(encoding='utf-8'))
 lines=['100部电影调参结果（2026-12-05）','',
  '本轮候选：简介73%，题材18%，导演9%。',
  f"权重已冻结：{result['frozen_at']}",
  '原50部保留并补入50部不同地区、年代和形式的电影；前50部的300条评分完全未改。',
  '100个查询，每个查询固定6部候选，共600条参考评分；比较506组全局比例。',
  '参考评分由助手逐条阅读简介给出，0无关、1略相关、2较相关、3非常相关；不是用户评分或独立人工金标准。',
  '评阅文件按编号排列，不显示当前得分、排序、题材标签和导演身份；评分冻结后才搜索比例。',
  '评价是固定6部候选集内部的平均NDCG@5，不是全库准确率。','',
  '在同一批100部上比较：',
  f" 原80/17/3：{comparison['original']:.6f}",
  f" 50部选出的66/26/8：{comparison['selected_on_50']:.6f}",
  f" 100部选出的73/18/9：{comparison['selected_on_100']:.6f}",
  '新比例相对原比例：27部提高、59部不变、14部下降。',
  f"内部留一交叉检查：{result['leave_one_query_out_mean_ndcg_at_5']:.6f}；每次99部选比例，再评剩余1部。",
  '内部留一得分仍低于固定原比例，且搜索第二名与第一名接近，说明权重选择仍有样本敏感性。',
  '73/18/9仅为本轮训练标签与搜索范围内的最佳候选，不能宣称对所有电影或真实用户普遍最优。',
  '保持冻结，等待用户另外提供10部电影检验；这些电影不参与本轮调参，也不会据其结果偷偷重调权重。',
  '数据库默认函数仍为80/17/3；本次调参未改写原始数据、默认函数或主报告。',
  '独立复核：scikit-learn重算得分一致；100部的新旧全库前十名共2000条已检查，均排除目标且无重复。','',
  '目标编号 | 电影 | 原比例NDCG@5 | 新比例NDCG@5 | 变化']
 for m in metrics:
  lines.append(f"{m['movieid']} | {m['title']} | {m['baseline_ndcg_at_5']:.4f} | {m['tuned_ndcg_at_5']:.4f} | {m['tuned_ndcg_at_5']-m['baseline_ndcg_at_5']:+.4f}")
 (ROOT/'data/100部电影调参结果_20261205.txt').write_text('\n'.join(lines)+'\n',encoding='utf-8')
 note_path=ROOT/'data/pending_report_notes.json';notes=json.loads(note_path.read_text(encoding='utf-8'))
 notes['weight_search_100']={'status':'Completed and frozen; user supplies ten unseen validation movies next.',
  'training_queries':100,'reference_judgments':600,'grid_settings':506,'selected_weights':result['selected_weights'],
  'same_100_query_metric_comparison':comparison,'first_50_labels_preserved':True,
  'evidence':'data/weight_search_100_20261205/training_verification.json','readable_results':'data/100部电影调参结果_20261205.txt',
  'training_list':'data/weight_search_100_20261205/100部调参电影.csv',
  'caveat':'Training optimum only; small gain and weaker leave-one-query-out than baseline. No external validation yet.',
  'database_default_weights_changed':False}
 notes['task2_decisions']['trained_candidate_weights']=result['selected_weights']
 notes['task2_decisions']['weight_status']='Original database trial remains 80/17/3; 100-query candidate 73/18/9 frozen pending ten external validation movies.'
 note_path.write_text(json.dumps(notes,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
 print(json.dumps(verification,ensure_ascii=False,indent=2))

if __name__=='__main__':main()
