"""Encode the single approved catalog addition using both existing pinned models."""
import hashlib,json,os,time
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/'data/task3_mcr_20261206'
CACHE=ROOT/'model_cache'
os.environ.update(HF_HOME=str(CACHE),HF_HUB_CACHE=str(CACHE/'hub'),HF_MODULES_CACHE=str(CACHE/'modules'),
    HF_HUB_OFFLINE='1',TRANSFORMERS_OFFLINE='1',TOKENIZERS_PARALLELISM='false')
import numpy as np
import torch
from sentence_transformers import SentenceTransformer

start=time.monotonic();torch.set_num_threads(8);torch.set_num_interop_threads(1)
source=json.loads((OUT/'wandering_earth_source.json').read_text(encoding='utf-8'))
text=source['movie']['overview'];assert text.strip()
mini_revision='1110a243fdf4706b3f48f1d95db1a4f5529b4d41'
jina_revision='a75863a1a1ada69eda80f20ae26b5f40b4a823bc'
mini_path=ROOT.parent/'assignment4/model_cache/hub/models--sentence-transformers--all-MiniLM-L6-v2/snapshots'/mini_revision
jina_path=CACHE/'hub/models--jinaai--jina-embeddings-v5-text-nano-text-matching/snapshots'/jina_revision
print('Loading existing MiniLM model offline.',flush=True)
mini=SentenceTransformer(str(mini_path),device='cpu',local_files_only=True,trust_remote_code=False,model_kwargs={'use_safetensors':True})
assert len(mini.tokenizer(text,truncation=False)['input_ids'])<=mini.max_seq_length
vmini=mini.encode([text],normalize_embeddings=True,show_progress_bar=False,convert_to_numpy=True).astype(np.float32)
assert vmini.shape==(1,384)
np.save(OUT/'wandering_earth_minilm.npy',vmini,allow_pickle=False)
del mini
print('Loading existing Jina model offline.',flush=True)
jina=SentenceTransformer(str(jina_path),device='cpu',local_files_only=True,trust_remote_code=True,
    model_kwargs={'dtype':torch.float32,'attn_implementation':'sdpa','use_safetensors':True})
assert jina.prompts['document']=='Document: ' and jina.default_prompt_name=='document'
assert len(jina.tokenizer('Document: '+text,truncation=False)['input_ids'])<=jina.max_seq_length
vjina=jina.encode([text],prompt_name='document',normalize_embeddings=True,show_progress_bar=False,convert_to_numpy=True).astype(np.float32)
assert vjina.shape==(1,768)
np.save(OUT/'wandering_earth_jina.npy',vjina,allow_pickle=False)
for v in(vmini,vjina):
    assert np.isfinite(v).all() and abs(float(np.linalg.norm(v.astype(np.float64)))-1)<1e-5
payload={'tmdb_id':535167,'description':text,'synopsis_sha256':hashlib.sha256(text.encode()).hexdigest(),
    'embedding':'['+','.join(format(float(v),'.9g') for v in vmini[0])+']',
    'embedding_jina':'['+','.join(format(float(v),'.9g') for v in vjina[0])+']',
    'models':{'minilm':{'revision':mini_revision,'dimensions':384,'prompt':None},
              'jina':{'revision':jina_revision,'dimensions':768,'prompt':'Document: '}},
    'normalization':'L2','truncated':False,'elapsed_seconds':round(time.monotonic()-start,2)}
(OUT/'wandering_earth_vectors.json').write_text(json.dumps(payload,ensure_ascii=False,indent=2),encoding='utf-8')
print(json.dumps({'done':True,'dimensions':[384,768],'elapsed_seconds':payload['elapsed_seconds']}),flush=True)
