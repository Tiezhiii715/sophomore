"""Retune only the three mixing weights using the original frozen 600 judgments."""
from datetime import datetime, timedelta, timezone
import hashlib
import json
from pathlib import Path

import numpy as np
from sklearn.metrics import ndcg_score

ROOT = Path(__file__).resolve().parents[1]
TRAIN = ROOT / 'data/weight_search_100_20261205'
COMPARE = ROOT / 'data/model_comparison_100_20261205'
OUT = ROOT / 'data/jina_weight_search_100_20261205'
BASELINE = np.array([.73, .18, .09])


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def write(name, data):
    (OUT / name).write_text(json.dumps(data, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')


def main():
    OUT.mkdir(exist_ok=True)
    if (OUT / 'training_result.json').exists():
        print((OUT / 'training_result.json').read_text(encoding='utf-8'))
        return
    comparison = json.loads((COMPARE / 'summary.json').read_text(encoding='utf-8'))
    preserved = {p: sha(ROOT / p) for p in comparison['preserved_sha256']}
    config = json.loads((TRAIN / 'frozen_config.json').read_text(encoding='utf-8'))
    labels = json.loads((TRAIN / 'frozen_judgments.json').read_text(encoding='utf-8'))['judgments']
    pools = json.loads((TRAIN / 'pool.json').read_text(encoding='utf-8'))
    scores = json.loads((COMPARE / 'local_judged_scores.json').read_text(encoding='utf-8'))
    sql = json.loads((COMPARE / 'sql_results.json').read_text(encoding='utf-8'))
    assert comparison['database_verified'] and len(labels) == len(pools) == 100
    fields = ['synopsis_similarity', 'genre_similarity', 'director_similarity']
    by_pair = {(r['target_movieid'], r['movieid']): r for r in scores if r['model'] == 'jina'}
    sql_pairs = {(r['target_movieid'], r['movieid']): r for r in sql['judged_scores'] if r['model'] == 'jina'}
    mids, grades, xs = [], [], []
    for pool in pools:
        target = pool['target']['movieid']
        judgments = labels[str(target)]
        assert len(judgments) == 6
        mids.append([mid for mid, grade, reason in judgments])
        grades.append([grade for mid, grade, reason in judgments])
        xs.append([[by_pair[(target, mid)][f] for f in fields] for mid, grade, reason in judgments])
        for mid, grade, reason in judgments:
            assert all(abs(by_pair[(target, mid)][f] - sql_pairs[(target, mid)][f]) < 1e-6 for f in fields)
    mids = np.array(mids)
    grades = np.array(grades)
    x = np.array(xs)
    # All integer-percent nonnegative weight triples summing to 100%.
    integers = np.array([[p, g, 100-p-g] for p in range(101) for g in range(101-p)])
    weights = integers / 100
    assert len(weights) == 5151 and np.allclose(weights.sum(axis=1), 1)
    totals = np.einsum('qcf,wf->wqc', x, weights)
    rank = np.lexsort((np.broadcast_to(mids, totals.shape),
                       np.broadcast_to(-x[:, :, 0], totals.shape), -totals), axis=-1)
    gains = np.exp2(grades)-1
    discount = 1/np.log2(np.arange(2, 7))
    ideal = np.sum(np.sort(gains, axis=1)[:, ::-1][:, :5]*discount, axis=1)
    assert np.all(ideal > 0)
    ranked_gains = np.take_along_axis(np.broadcast_to(gains, totals.shape), rank, axis=2)
    ndcg = np.sum(ranked_gains[:, :, :5]*discount, axis=2)/ideal
    ranked_grades = np.take_along_axis(np.broadcast_to(grades, totals.shape), rank, axis=2)
    precision = np.mean(ranked_grades[:, :, :3]>=2, axis=2)
    positions = np.argsort(rank, axis=2)
    pairwise = np.zeros((len(weights), 100))
    for qi in range(100):
        pairs = [(a,b) for a in range(6) for b in range(6) if grades[qi,a]>grades[qi,b]]
        pairwise[:,qi] = np.mean([positions[:,qi,a]<positions[:,qi,b] for a,b in pairs],axis=0) if pairs else 1
    distances = np.abs(weights-BASELINE).sum(axis=1)

    def ordering(mask, indices):
        candidates = np.flatnonzero(mask)
        means = ndcg[candidates][:,indices].mean(axis=1)
        pairs = pairwise[candidates][:,indices].mean(axis=1)
        order = np.lexsort((weights[candidates,2],-weights[candidates,0],
                            np.round(distances[candidates],12),-np.round(pairs,12),-np.round(means,12)))
        return candidates[order]

    restricted = (integers[:,0]>=50)&(integers[:,2]<=10)
    assert restricted.sum() == 506
    all_mask = np.ones(len(weights),dtype=bool)
    all_indices = np.arange(100)
    ranked = ordering(all_mask,all_indices)
    selected = int(ranked[0])
    restricted_best = int(ordering(restricted,all_indices)[0])
    baseline = int(np.flatnonzero((integers==[73,18,9]).all(axis=1))[0])
    pure = int(np.flatnonzero((integers==[100,0,0]).all(axis=1))[0])
    assert abs(ndcg[baseline].mean()-comparison['models']['jina']['ndcg_at_5'])<1e-12
    assert abs(precision[baseline].mean()-comparison['models']['jina']['precision_at_3_judged'])<1e-12

    def metric(k):
        return {'weights':dict(zip(['synopsis','genres','directors'],weights[k].tolist())),
                'mean_ndcg_at_5':float(ndcg[k].mean()),
                'mean_precision_at_3_in_judged_pool':float(precision[k].mean()),
                'mean_pairwise_accuracy':float(pairwise[k].mean())}

    loo=[]
    for qi,target in enumerate(config['training_queries']):
        others=np.delete(all_indices,qi)
        choice=int(ordering(all_mask,others)[0])
        small_choice=int(ordering(restricted,others)[0])
        loo.append({'movieid':target,'weights':weights[choice].tolist(),
                    'ndcg_at_5':float(ndcg[choice,qi]),'baseline_ndcg_at_5':float(ndcg[baseline,qi]),
                    'restricted_weights':weights[small_choice].tolist(),
                    'restricted_ndcg_at_5':float(ndcg[small_choice,qi])})
    # Independent sklearn check, including exact documented tie-breaking.
    for k in {selected,restricted_best,baseline,pure,*[int(i) for i in ranked[:10]]}:
        for qi in range(100):
            ordinal=np.empty(6);ordinal[rank[k,qi]]=np.arange(6,0,-1)
            value=ndcg_score(gains[qi][None,:],ordinal[None,:],k=5,ignore_ties=True)
            assert abs(value-ndcg[k,qi])<1e-12
    delta=ndcg[selected]-ndcg[baseline]
    frequencies={}
    for row in loo:
        key='/'.join(str(round(v*100)) for v in row['weights'])
        frequencies[key]=frequencies.get(key,0)+1
    training_result={
        'frozen_at':datetime.now(timezone(timedelta(hours=8))).isoformat(),
        'model':'jinaai/jina-embeddings-v5-text-nano-text-matching',
        'training_queries':100,'frozen_judgments':600,'grid_settings':5151,
        'search_range':'All nonnegative integer-percent triples summing to 100%; also report the original restricted 506-setting grid.',
        'tie_breaking':'NDCG@5 DESC; pairwise accuracy DESC; L1 distance to 73/18/9 ASC; synopsis weight DESC; director weight ASC.',
        'baseline':metric(baseline),'selected':metric(selected),'same_restricted_grid_best':metric(restricted_best),
        'synopsis_only':metric(pure),
        'training_ndcg_gain':float(delta.mean()),
        'queries_improved':int(np.sum(delta>1e-12)),'queries_unchanged':int(np.sum(np.abs(delta)<=1e-12)),
        'queries_worsened':int(np.sum(delta< -1e-12)),
        'leave_one_query_out_mean_ndcg_at_5':float(np.mean([r['ndcg_at_5'] for r in loo])),
        'restricted_leave_one_query_out_mean_ndcg_at_5':float(np.mean([r['restricted_ndcg_at_5'] for r in loo])),
        'fixed_baseline_mean_ndcg_at_5':float(ndcg[baseline].mean()),
        'leave_one_query_out_weight_frequencies':dict(sorted(frequencies.items(),key=lambda item:-item[1])),
        'best_primary_metric_tie_count':int(np.sum(np.abs(ndcg.mean(axis=1)-ndcg[selected].mean())<1e-12)),
        'grid_settings_within_0_001_of_best':int(np.sum(ndcg.mean(axis=1)>=ndcg[selected].mean()-.001)),
        'original_labels_unchanged':True,'database_default_weights_changed':False,
        'independent_sklearn_verification':True,
        'limitations':['Only the original six judged candidates per query are ranked; this is not full-catalog accuracy.',
            'Reference judgments were made by the assistant and sampled using the old model.',
            'Leave-one-query-out is an internal stability check; all 100 films have already been reused for model comparison.',
            'The best weights are specific to these labels and the integer-percent grid; no universal optimum is claimed.'],
        'preserved_sha256':preserved}
    assert {p:sha(ROOT/p) for p in preserved}==preserved
    write('training_result.json',training_result)
    write('leave_one_query_out.json',loo)
    write('top_20_settings.json',[metric(int(k)) for k in ranked[:20]])
    write('per_query_metrics.json',[{'query_no':qi+1,'movieid':q['target']['movieid'],'title':q['target']['title'],
        'baseline_ndcg_at_5':float(ndcg[baseline,qi]),'selected_ndcg_at_5':float(ndcg[selected,qi]),
        'delta':float(delta[qi])} for qi,q in enumerate(pools)])
    np.savez_compressed(OUT/'grid_metrics.npz',weights=weights,ndcg=ndcg,pairwise=pairwise,precision=precision)
    (OUT/'result.txt').write_text(json.dumps({k:v for k,v in training_result.items() if k not in ['preserved_sha256','limitations']},ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
    notes_path=ROOT/'data/pending_report_notes.json'
    notes=json.loads(notes_path.read_text(encoding='utf-8'))
    notes.setdefault('workflow_preferences',{})['no_unrequested_webpages']='Keep the existing comparison page; do not create further websites/HTML displays without explicit instructions.'
    notes['jina_weight_search_100']={k:v for k,v in training_result.items() if k!='preserved_sha256'}
    notes['jina_weight_search_100']['evidence']='data/jina_weight_search_100_20261205/training_result.json'
    notes_path.write_text(json.dumps(notes,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
    print(json.dumps({k:v for k,v in training_result.items() if k not in ['preserved_sha256','limitations']},ensure_ascii=False,indent=2))


if __name__=='__main__':main()
