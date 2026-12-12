-- Inspect both retained embedding models.
SELECT count(*) AS movies,
       count(embedding) AS original_384d_vectors,
       count(embedding_jina) AS jina_768d_vectors,
       min(public.vector_dims(embedding)) AS original_dimensions,
       min(public.vector_dims(embedding_jina)) AS jina_dimensions
FROM p2_similarity_trial20261204.features;
