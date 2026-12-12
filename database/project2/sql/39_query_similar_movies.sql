-- Default: Jina, synopsis 91%, genres 4%, directors 5%.
-- Replace 969 with the target movieid.
SELECT * FROM p2_similarity_trial20261204.similar_movies(969,10);
-- Original MiniLM 80/17/3 remains available as:
-- SELECT * FROM p2_similarity_trial20261204.similar_movies_minilm_80_17_3(969,10);
