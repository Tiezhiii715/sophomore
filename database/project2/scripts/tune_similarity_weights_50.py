"""Grid-search global weights against frozen assistant relevance assessments.

The training metric reranks SIX judged candidates per query. It must not be
presented as precision or NDCG of the entire 9951-movie collection.
"""
import csv
from datetime import datetime, timedelta, timezone
import hashlib
import json
from pathlib import Path
import numpy as np

ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/'data/weight_search_50_20261204'

def write_json(path,data):
    path.write_text(json.dumps(data,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')

def sha(path):return hashlib.sha256(path.read_bytes()).hexdigest()

def main():
    if (OUT/'training_result.json').exists():
        print('This run is frozen. Existing result: '+str(OUT/'training_result.json'))
        return
    config=json.loads((OUT/'config.json').read_text(encoding='utf-8'))
    assert config['held_out_queries']==[]
    pools=json.loads((OUT/'pool.json').read_text(encoding='utf-8'))
    judgments={}
    for file in sorted(OUT.glob('judgments_*.json')):
        chunk=json.loads(file.read_text(encoding='utf-8'))
        assert not (judgments.keys() & chunk.keys())
        judgments.update(chunk)
    query_count=len(pools)
    assert query_count in (50,100) and len(judgments)==query_count
    for q in pools:
        rows=judgments[str(q['target']['movieid'])]
        assert len(rows)==6 and {r[0] for r in rows}=={c['movieid'] for c in q['candidates']}
        assert all(r[1] in range(4) and r[2] for r in rows)
    frozen={'assessor':config['assessor'],'rubric':config['rubric'],
        'assessment_basis':'Only source synopses and story relationships; scores, weights, genre labels and director identities were not shown in the assessment file.',
        'judgments':judgments}
    write_json(OUT/'frozen_judgments.json',frozen)
    config.update({'status':'Labels frozen before weight search.',
        'tie_breaking':'Mean NDCG@5 DESC; mean pairwise accuracy DESC; L1 distance to original weights ASC; synopsis weight DESC; director weight ASC.',
        'original_weights':[.8,.17,.03],
        'judgments_sha256':sha(OUT/'frozen_judgments.json')})
    write_json(OUT/'frozen_config.json',config)
    archive=np.load(OUT/'components.npz',allow_pickle=False)
    scores=archive['scores'];ids=archive['ids'];queries=archive['queries']
    assert list(queries)==config['training_queries']
    index={int(mid):i for i,mid in enumerate(ids)}
    weights=np.array(config['grid'])
    original=np.array(config['original_weights'])
    assert len(weights)==506 and np.allclose(weights.sum(axis=1),1)
    query_scores=[];query_grades=[];query_ids=[]
    for qi,q in enumerate(pools):
        candidate_ids=np.array([c['movieid'] for c in q['candidates']])
        by_id={r[0]:r[1] for r in judgments[str(q['target']['movieid'])]}
        grades=np.array([by_id[int(mid)] for mid in candidate_ids])
        query_ids.append(candidate_ids)
        query_grades.append(grades)
        query_scores.append(scores[qi,[index[int(mid)] for mid in candidate_ids]])
    def evaluate(w):
        ndcg=[];pairwise=[];precision=[]
        for x,y,mids in zip(query_scores,query_grades,query_ids):
            rank=np.lexsort((mids,-x[:,0],-(x@w)))
            gains=np.exp2(y)-1
            discounts=1/np.log2(np.arange(2,7))
            ideal=np.sum(np.sort(gains)[::-1][:5]*discounts)
            ndcg.append(float(np.sum(gains[rank[:5]]*discounts)/ideal) if ideal else 0.)
            positions=np.empty(len(rank),dtype=int);positions[rank]=np.arange(len(rank))
            pairs=[positions[a]<positions[b] for a in range(len(y)) for b in range(len(y)) if y[a]>y[b]]
            pairwise.append(float(np.mean(pairs)) if pairs else 1.)
            precision.append(float(np.mean(y[rank[:3]]>=2)))
        return np.array(ndcg),np.array(pairwise),np.array(precision)
    evaluations=[evaluate(w) for w in weights]
    ndcg=np.array([e[0] for e in evaluations]);pairwise=np.array([e[1] for e in evaluations]);precision=np.array([e[2] for e in evaluations])
    def ordering(indices):
        return sorted(range(len(weights)),key=lambda k:(-round(float(ndcg[k,indices].mean()),12),
            -round(float(pairwise[k,indices].mean()),12),round(float(np.abs(weights[k]-original).sum()),12),
            -weights[k,0],weights[k,2]))
    ranked=ordering(np.arange(query_count));best=ranked[0]
    baseline=evaluate(original)
    pure=evaluate(np.array([1.,0.,0.]))
    loo=[]
    for qi in range(query_count):
        chosen=ordering(np.array([j for j in range(query_count) if j!=qi]))[0]
        loo.append({'movieid':int(queries[qi]),'weights':weights[chosen].tolist(),
            'ndcg_at_5':float(ndcg[chosen,qi]),'baseline_ndcg_at_5':float(baseline[0][qi])})
    best_query_scores=ndcg[best]
    score_summary=lambda values:{'mean_ndcg_at_5':float(values[0].mean()),
        'mean_pairwise_accuracy':float(values[1].mean()),'mean_precision_at_3_in_judged_pool':float(values[2].mean())}
    summary={'frozen_at':datetime.now(timezone(timedelta(hours=8))).isoformat(),
        'status':'Training completed; weights frozen; waiting for ten user-supplied validation movies.',
        'training_queries':query_count,'judged_pairs':6*query_count,'judgment_grade_counts':{str(g):sum(r[1]==g for rows in judgments.values() for r in rows) for g in range(4)},
        'search_combinations':len(weights),'search_range':{'synopsis':[.5,1.],'genres':[0,.5],'directors':[0,.1],'step':.01},
        'selected_weights':dict(zip(['synopsis','genres','directors'],weights[best].tolist())),
        'original_weights':dict(zip(['synopsis','genres','directors'],original.tolist())),
        'selected_training_metrics':score_summary(evaluations[best]),'original_training_metrics':score_summary(baseline),
        'synopsis_only_training_metrics':score_summary(pure),
        'queries_improved':int(np.sum(best_query_scores>baseline[0]+1e-12)),
        'queries_unchanged':int(np.sum(np.abs(best_query_scores-baseline[0])<=1e-12)),
        'queries_worsened':int(np.sum(best_query_scores<baseline[0]-1e-12)),
        'leave_one_query_out_mean_ndcg_at_5':float(np.mean([r['ndcg_at_5'] for r in loo])),
        'best_primary_metric_tie_count':int(sum(abs(ndcg[k].mean()-ndcg[best].mean())<1e-12 for k in range(len(weights)))),
        'frozen_judgments_sha256':sha(OUT/'frozen_judgments.json'),'frozen_config_sha256':sha(OUT/'frozen_config.json'),
        'snapshot_sha256':config['snapshot_sha256'],
        'limitations':['Assistant reference judgments, not user ratings or independent human ground truth.',
            'Training NDCG@5 is measured within each fixed six-candidate pool, not full-catalog retrieval quality.',
            'Optimum is relative to the frozen labels, sampled pools and searched grid; it is not a universal best.',
            'The ten external validation movies have not been supplied or evaluated.']}
    write_json(OUT/'training_result.json',summary)
    write_json(OUT/'leave_one_query_out.json',loo)
    grid_rows=[]
    for place,k in enumerate(ranked,1):
        grid_rows.append({'rank':place,'synopsis':weights[k,0],'genres':weights[k,1],'directors':weights[k,2],
            'ndcg_at_5':ndcg[k].mean(),'pairwise_accuracy':pairwise[k].mean(),'precision_at_3_in_judged_pool':precision[k].mean()})
    with (OUT/'grid_search.csv').open('w',encoding='utf-8-sig',newline='') as f:
        writer=csv.DictWriter(f,fieldnames=list(grid_rows[0]));writer.writeheader();writer.writerows(grid_rows)
    # All-catalog top 10, independently computed for later SQL verification.
    reference=[];changes=[]
    for qi,q in enumerate(pools):
        target=int(queries[qi]);x=scores[qi]
        for profile,w in [('original',original),('tuned',weights[best])]:
            totals=x@w;totals[index[target]]=-np.inf
            order=np.lexsort((ids,-x[:,0],-totals))[:10]
            for place,j in enumerate(order,1):
                reference.append({'profile':profile,'target_movieid':target,'rank_no':place,'movieid':int(ids[j]),
                    'similarity':float(totals[j]),'synopsis_similarity':float(x[j,0]),'genre_similarity':float(x[j,1]),'director_similarity':float(x[j,2])})
        changes.append({'movieid':target,'title':q['target']['title'],'baseline_ndcg_at_5':float(baseline[0][qi]),
            'tuned_ndcg_at_5':float(best_query_scores[qi])})
    write_json(OUT/'numpy_top10_reference.json',reference)
    write_json(OUT/'per_query_training_metrics.json',changes)
    print(json.dumps(summary,ensure_ascii=False,indent=2))
    print('TOP FIVE SETTINGS:',json.dumps(grid_rows[:5],ensure_ascii=False))

if __name__=='__main__':
    import argparse
    parser=argparse.ArgumentParser()
    parser.add_argument('--run-dir',type=Path,default=OUT)
    args=parser.parse_args()
    candidate=args.run_dir.resolve()
    if not candidate.is_relative_to(ROOT/'data'):
        raise ValueError('Run directory must stay under project2/data')
    OUT=candidate
    main()
