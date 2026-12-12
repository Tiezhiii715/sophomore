"""Load immutable original vectors plus explicitly registered catalog additions."""
import csv,json
from pathlib import Path
import numpy as np

def load_current_catalog(root=None):
    root=Path(root) if root else Path(__file__).resolve().parents[1]
    data=root/'data';csv.field_size_limit(100_000_000)
    snapshot=json.loads(next(csv.DictReader((data/'jina_vectors_20261205/source_snapshot.csv').open(encoding='utf-8',newline='')))['snapshot'])
    movies=list(snapshot['movies'])
    vectors=np.load(data/'jina_vectors_20261205/synopsis_vectors_jina.npy').astype(np.float64)
    original_ids=json.loads((data/'jina_vectors_20261205/movie_ids.json').read_text(encoding='utf-8'))
    assert [m['movieid'] for m in movies]==original_ids
    vector_rows=[vectors]
    registry=data/'catalog_feature_extensions.json'
    if registry.exists():
        for extension in json.loads(registry.read_text(encoding='utf-8'))['extensions']:
            metadata=json.loads((data/extension['metadata_file']).read_text(encoding='utf-8'))
            assert metadata['movieid']==extension['movieid']
            movies.append(metadata['movie'])
            vector_rows.append(np.load(data/extension['jina_vector_file']).astype(np.float64))
    vectors=np.concatenate(vector_rows)
    order=sorted(range(len(movies)),key=lambda i:movies[i]['movieid'])
    movies=[movies[i] for i in order];vectors=vectors[order]
    vectors/=np.linalg.norm(vectors,axis=1,keepdims=True)
    assert len({m['movieid'] for m in movies})==len(movies)==vectors.shape[0]
    return movies,vectors
