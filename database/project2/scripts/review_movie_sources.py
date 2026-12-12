"""Download public movie metadata for source review; never connects to PostgreSQL."""
import concurrent.futures
import hashlib
import json
import sys
import time
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "data" / "source_checks"
OUT.mkdir(parents=True, exist_ok=True)


def read_url(url):
    request = urllib.request.Request(url, headers={"User-Agent": "FilmDB-course-project-source-review"})
    for attempt in range(3):
        try:
            with urllib.request.urlopen(request, timeout=50) as response:
                return response.read()
        except Exception:
            if attempt == 2:
                raise
            time.sleep(attempt + 1)


def main():
    newer = "NdeyeAidaNdour/tmdb-movies-2000-2026"
    letterboxd = "titouann/letterboxd-140M-movies-ratings-2026"
    metadata = {}
    jobs = []
    for dataset in [newer, letterboxd]:
        info = json.loads(read_url("https://huggingface.co/api/datasets/" + dataset))
        revision = info["sha"]
        metadata[dataset] = {"revision": revision, "last_modified": info.get("lastModified")}
        folder = "new_movies" if dataset == newer else "letterboxd"
        for item in info["siblings"]:
            name = item["rfilename"]
            wanted = (name.startswith("data/movies/") or name.startswith("data/genres/")) if dataset == newer else name == "data/films.parquet"
            if wanted:
                url = f"https://huggingface.co/datasets/{dataset}/resolve/{revision}/{name}"
                jobs.append((dataset, url, OUT / folder / name))
        (OUT / f"{folder}_README.md").write_bytes(read_url(f"https://huggingface.co/datasets/{dataset}/raw/{revision}/README.md"))

    def download(job):
        dataset, url, target = job
        target.parent.mkdir(parents=True, exist_ok=True)
        if not target.exists():
            payload = read_url(url)
            temporary = target.with_suffix(target.suffix + ".partial")
            temporary.write_bytes(payload)
            temporary.replace(target)
        digest = hashlib.sha256(target.read_bytes()).hexdigest()
        return {"dataset": dataset, "url": url, "path": str(target.relative_to(ROOT)), "bytes": target.stat().st_size, "sha256": digest}

    with concurrent.futures.ThreadPoolExecutor(max_workers=6) as executor:
        files = list(executor.map(download, jobs))
    manifest = {"review_date": "2026-11-29", "purpose": "Movie metadata source review only; no ratings and no database import", "datasets": metadata, "files": files}
    (OUT / "download_manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")
    print(json.dumps({"downloaded_files": len(files), "bytes": sum(x["bytes"] for x in files)}, ensure_ascii=False), flush=True)

    sys.path.insert(0, str(ROOT.parent / "tmp" / "movie_data_deps"))
    import duckdb
    db = duckdb.connect()
    # The directory also contains the 19-row genre vocabulary.
    movie_files = [str(ROOT / x["path"]) for x in files if "/data/movies/" in x["url"]]
    db.read_parquet(movie_files).create_view("movies")
    db.read_parquet(str(OUT / "letterboxd" / "data" / "films.parquet")).create_view("raw_films")
    # One row per external movie id for this source review; retain the raw file.
    db.sql("""CREATE VIEW films AS SELECT * FROM raw_films
        QUALIFY row_number() OVER (PARTITION BY tmdb_id ORDER BY num_ratings DESC, film_slug) = 1""")
    db.sql("""CREATE VIEW combined AS
        SELECT m.*, f.countries, f.genres, f.directors, f.actors, f.film_slug
        FROM movies m JOIN films f ON m.id = f.tmdb_id""")
    summary = {
        "newer_movies": db.sql("SELECT count(*) FROM movies").fetchall()[0][0],
        "newer_unique_tmdb_ids": db.sql("SELECT count(DISTINCT id) FROM movies").fetchall()[0][0],
        "letterboxd_films": db.sql("SELECT count(*) FROM raw_films").fetchall()[0][0],
        "letterboxd_unique_tmdb_ids": db.sql("SELECT count(DISTINCT tmdb_id) FROM raw_films").fetchall()[0][0],
        "review_join_rule": "One Letterboxd row per TMDB id, keeping most dataset ratings then film_slug; original file preserved. This does not establish deduplication against the course database.",
        "joined_rows": db.sql("SELECT count(*) FROM combined").fetchall()[0][0],
    }
    def rows(query):
        result = db.sql(query)
        names = result.columns
        return [dict(zip(names, values)) for values in result.fetchall()]
    summary["joint_completeness"] = rows("""SELECT count(*) AS total,
        count(*) FILTER (WHERE overview IS NOT NULL AND trim(overview) <> '' AND len(genres)>0) AS genre_and_description,
        count(*) FILTER (WHERE overview IS NOT NULL AND trim(overview) <> '' AND len(genres)>0
            AND len(countries)>0 AND len(directors)>0 AND len(actors)>0
            AND release_date BETWEEN DATE '2020-01-01' AND DATE '2026-11-29'
            AND status='Released' AND adult=false) AS complete_released_2020_onwards
        FROM combined""")
    summary["recent_china"] = rows("""SELECT id,title,original_title,release_date,countries,genres,directors,
        len(actors) AS actors_count, overview IS NOT NULL AND trim(overview)<>'' AS has_description
        FROM combined WHERE list_contains(countries, 'China') AND original_language IN ('zh','cn')
        AND release_date BETWEEN DATE '2024-01-01' AND DATE '2026-11-29' AND adult=false
        ORDER BY vote_count DESC LIMIT 35""")
    summary["recent_china_total"] = rows("""SELECT count(*) AS total,
        count(*) FILTER (WHERE overview IS NOT NULL AND trim(overview)<>'' AND len(genres)>0
            AND len(directors)>0 AND len(actors)>0) AS with_description_genres_directors_actors
        FROM combined WHERE list_contains(countries,'China') AND original_language IN ('zh','cn')
        AND release_date BETWEEN DATE '2024-01-01' AND DATE '2026-11-29' AND adult=false AND status='Released'""")
    summary["country_coverage"] = rows("""SELECT country,count(*) AS films FROM combined,
        UNNEST(countries) AS t(country) GROUP BY country ORDER BY films DESC""")
    summary["review_date"] = "2026-11-29"
    (OUT / "joined_source_review.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2, default=str), encoding="utf-8")
    print(json.dumps(summary, ensure_ascii=False, default=str), flush=True)


if __name__ == "__main__":
    main()
