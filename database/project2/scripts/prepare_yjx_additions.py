"""Prepare four approved additions from the existing, read-only TMDB archive."""
import argparse,hashlib,json,os,sqlite3,time
from pathlib import Path
parser=argparse.ArgumentParser();parser.add_argument('--config');parser.add_argument('--output');parser.add_argument('--source-json');args=parser.parse_args()
ROOT=Path(__file__).resolve().parents[1]; OUT=Path(args.output) if args.output else ROOT/'data/task3_yjx_20261206'
OUT.mkdir(exist_ok=True)
con=sqlite3.connect(f'file:{ROOT.parent.as_posix()}/assignment4/data/source_research/tmdb_crawl/audit.sqlite?mode=ro',uri=True)
con.row_factory=sqlite3.Row
specs=[(372058,'你的名字。',2016),(47333,'简爱',1996),(47002,'情书',1995),(406997,'奇迹男孩',2017)]
if args.config:specs=[(x['tmdb_id'],x['chinese_title'],x['year']) for x in json.loads(Path(args.config).read_text(encoding='utf-8'))['missing_movies']]
movies=[];people={}
if args.source_json:
    prepared=json.loads(Path(args.source_json).read_text(encoding='utf-8'))
    movies=prepared['movies'];people={p['id']:p for p in prepared['people']};specs=[]
for tid,title,year in specs:
    m=dict(con.execute('SELECT * FROM movies WHERE id=?',(tid,)).fetchone())
    assert m['year']==year and m['overview'].strip()
    m.update(chinese_title=title,director_ids=json.loads(m['directors']),actor_ids=json.loads(m['actors'])[:5])
    for pid in set(m['director_ids']+m['actor_ids']):
        p=dict(con.execute('SELECT * FROM people WHERE id=?',(pid,)).fetchone())
        p['aliases']=json.loads(p['aliases'] or '[]');people[pid]=p
    movies.append(m)
if not args.source_json:
    (OUT/'addition_source.json').write_text(json.dumps({'movies':movies,'people':list(people.values()),'cast_scope':'all source directors and first five source cast members per added movie'},ensure_ascii=False,indent=2),encoding='utf-8')
CACHE=ROOT/'model_cache'
os.environ.update(HF_HOME=str(CACHE),HF_HUB_CACHE=str(CACHE/'hub'),HF_MODULES_CACHE=str(CACHE/'modules'),HF_HUB_OFFLINE='1',TRANSFORMERS_OFFLINE='1',TOKENIZERS_PARALLELISM='false')
import numpy as np
import torch
from sentence_transformers import SentenceTransformer
start=time.monotonic();torch.set_num_threads(8);torch.set_num_interop_threads(1)
texts=[m['overview'] for m in movies]
mini_revision='1110a243fdf4706b3f48f1d95db1a4f5529b4d41';jina_revision='a75863a1a1ada69eda80f20ae26b5f40b4a823bc'
mini_path=ROOT.parent/'assignment4/model_cache/hub/models--sentence-transformers--all-MiniLM-L6-v2/snapshots'/mini_revision
jina_path=CACHE/'hub/models--jinaai--jina-embeddings-v5-text-nano-text-matching/snapshots'/jina_revision
print(f'Encoding {len(texts)} descriptions with existing MiniLM model offline.',flush=True)
mini=SentenceTransformer(str(mini_path),device='cpu',local_files_only=True,trust_remote_code=False,model_kwargs={'use_safetensors':True})
assert all(len(mini.tokenizer(t,truncation=False)['input_ids'])<=mini.max_seq_length for t in texts)
vm=mini.encode(texts,normalize_embeddings=True,show_progress_bar=False,convert_to_numpy=True).astype(np.float32);del mini
print(f'Encoding {len(texts)} descriptions with existing Jina model offline.',flush=True)
jina=SentenceTransformer(str(jina_path),device='cpu',local_files_only=True,trust_remote_code=True,model_kwargs={'dtype':torch.float32,'attn_implementation':'sdpa','use_safetensors':True})
assert jina.prompts['document']=='Document: ' and jina.default_prompt_name=='document'
assert all(len(jina.tokenizer('Document: '+t,truncation=False)['input_ids'])<=jina.max_seq_length for t in texts)
vj=jina.encode(texts,prompt_name='document',normalize_embeddings=True,show_progress_bar=False,convert_to_numpy=True).astype(np.float32)
assert vm.shape==(len(texts),384) and vj.shape==(len(texts),768)
rows=[]
for i,m in enumerate(movies):
    for v in(vm[i],vj[i]):assert np.isfinite(v).all() and abs(float(np.linalg.norm(v.astype(np.float64)))-1)<1e-5
    np.save(OUT/f"{m['id']}_minilm.npy",vm[i:i+1],allow_pickle=False);np.save(OUT/f"{m['id']}_jina.npy",vj[i:i+1],allow_pickle=False)
    rows.append({'tmdb_id':m['id'],'description':texts[i],'synopsis_sha256':hashlib.sha256(texts[i].encode()).hexdigest(),
      'embedding':'['+','.join(format(float(v),'.9g') for v in vm[i])+']','embedding_jina':'['+','.join(format(float(v),'.9g') for v in vj[i])+']'})
(OUT/'addition_vectors.json').write_text(json.dumps({'movies':rows,'minilm_revision':mini_revision,'jina_revision':jina_revision,'jina_prompt':'Document: ','normalization':'L2','truncated':False},ensure_ascii=False,indent=2),encoding='utf-8')
print(f'Completed both vector sets in {time.monotonic()-start:.1f} seconds.',flush=True)
