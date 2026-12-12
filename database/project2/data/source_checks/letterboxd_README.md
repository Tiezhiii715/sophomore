---
license: cc-by-nc-4.0
pretty_name: Letterboxd Ratings (145M)
language:
  - en
size_categories:
  - 100M<n<1B
source_datasets:
  - original
tags:
  - recommender-systems
  - collaborative-filtering
  - movies
  - films
  - ratings
  - letterboxd
  - explicit-feedback
  - graph
configs:
  - config_name: ratings
    data_files: data/ratings.parquet
    default: true
  - config_name: films
    data_files: data/films.parquet
---

# Letterboxd Ratings (145M)

**145,446,611 explicit star ratings** (0.5–5 stars, half-star steps) given by **263,100 Letterboxd users** to **159,093 films**, plus a rich per-film metadata table: Letterboxd's genre/theme/nanogenre taxonomy, directors, cast, studios, countries, languages, release date, runtime, IMDb/TMDB ids and Letterboxd's own aggregate rating.

The dataset follows the MovieLens layout (one ratings table, one films table) and is designed for recommender-system research: collaborative filtering, graph-based recommendation (user–film bipartite graph, film–person–studio–tag heterogeneous graph), rating prediction and top-K ranking. It is a **k-core**: every film has ≥ 20 ratings and every user has ≥ 60 ratings.

| | |
|---|---:|
| Ratings | 145,446,611 |
| Users | 263,100 |
| Films | 159,093 |
| Density | 0.347% |
| Mean rating | 3.465 (std 1.002) |
| Median rating | 3.5 |
| Median ratings per user / per film | 311 / 71 |
| Snapshot | ratings: summer 2026 (latest diary date 2026-08-12) · film metadata: 12–14 Aug 2026 |
| Files | `data/ratings.parquet` (0.47 GB) · `data/films.parquet` (51 MB), Parquet + ZSTD |

> **What a "rating" is here, in one sentence:** the star rating a user attached to an entry of their Letterboxd **diary**, for users discovered through Letterboxd's popular-member and follow graphs, after de-duplication, bot removal, TV-series removal and k-core filtering. Read [Known limitations](#known-limitations-and-biases) before drawing conclusions about Letterboxd as a whole.

---

## Table of contents

1. [Quick start](#quick-start)
2. [Files and schema](#files-and-schema)
3. [How the data was collected](#how-the-data-was-collected)
4. [Statistics](#statistics)
5. [Film metadata details](#film-metadata-details)
6. [Known limitations and biases](#known-limitations-and-biases)
7. [Recommendations for use](#recommendations-for-use)
8. [Privacy, terms and license](#privacy-terms-and-license)
9. [Citation](#citation)

---

## Quick start

```python
from datasets import load_dataset

ratings = load_dataset("titouann/letterboxd-140M-movies-ratings-2026", "ratings", split="train")
films = load_dataset("titouann/letterboxd-140M-movies-ratings-2026", "films", split="train")
```

Both configurations expose a single `train` split, which simply holds the whole table. **No train/test split is provided**; see [Recommendations for use](#recommendations-for-use).

The ratings table is large (145M rows), so for analysis it is often easier to read the Parquet files directly:

```python
# pandas: use Arrow-backed dtypes (~4 GB of RAM for the ratings table;
# default object strings would need several times more)
import pandas as pd
ratings = pd.read_parquet("hf://datasets/titouann/letterboxd-140M-movies-ratings-2026/data/ratings.parquet",
                          dtype_backend="pyarrow")
films = pd.read_parquet("hf://datasets/titouann/letterboxd-140M-movies-ratings-2026/data/films.parquet")
```

```python
# polars, lazy
import polars as pl
top = (
    pl.scan_parquet("hf://datasets/titouann/letterboxd-140M-movies-ratings-2026/data/ratings.parquet")
    .group_by("film_slug").agg(pl.len().alias("n"), pl.col("rating").mean().alias("mean"))
    .sort("n", descending=True).head(10).collect()
)
```

```sql
-- DuckDB
SELECT f.title, COUNT(*) AS n, AVG(r.rating) AS mean
FROM 'hf://datasets/titouann/letterboxd-140M-movies-ratings-2026/data/ratings.parquet' r
JOIN 'hf://datasets/titouann/letterboxd-140M-movies-ratings-2026/data/films.parquet' f USING (film_slug)
GROUP BY f.title ORDER BY n DESC LIMIT 10;
```

To build a sparse user × film matrix:

```python
import numpy as np, scipy.sparse as sp
rows = ratings["user_id"].to_numpy(np.int64)
cols = pd.Categorical(ratings["film_slug"], categories=films["film_slug"]).codes  # column j = films row j
X = sp.csr_matrix((ratings["rating"].to_numpy(np.float32), (rows, cols)),
                  shape=(263_100, len(films)))
```

---

## Files and schema

### `data/ratings.parquet`: 145,446,611 rows

One row per (user, film). There are no duplicates, no missing values and no other columns.

| Column | Type | Description |
|---|---|---|
| `user_id` | `uint32` | Pseudonymous user id, dense in `0 … 263,099`. Ids were assigned in a **random order**, so they carry no information (not alphabetical, not chronological, not by activity). The username → id mapping is not published. |
| `film_slug` | `string` | Letterboxd's film identifier. It is the last part of the film URL: `https://letterboxd.com/film/{film_slug}/`. It is the join key with `films.parquet`. |
| `rating` | `float32` | Star rating in `{0.5, 1.0, 1.5, …, 5.0}` (10 possible values). Letterboxd has no 0-star rating. |

Rows are sorted by `user_id`, then `film_slug`. **The row order carries no temporal information**, and the dataset contains no timestamp at all (see [limitations](#known-limitations-and-biases)).

### `data/films.parquet`: 159,093 rows

One row per film appearing in `ratings.parquet` (the two film sets are identical), sorted by `film_slug`. Coverage is the share of films with a non-null value; *% of ratings* is the share of the 145M ratings whose film has a non-null value. That second share is much higher, because missing metadata concentrates on obscure films.

| Column | Type | Description | % films | % ratings |
|---|---|---|---:|---:|
| `film_slug` | `string` | Letterboxd film identifier (primary key). | 100% | 100% |
| `title` | `string` | Display title **including the release year**, e.g. `Pierrot le Fou (1965)`. It is the most frequent spelling seen across the scraped user pages, HTML entities decoded. | 100% | 100% |
| `year` | `int16` | Release year, parsed from `title`; when `title` has no year, it falls back to the year in the film-page metadata. | 99.97% | 100% |
| `release_date` | `date` | `dateCreated` field of the film page's schema.org JSON-LD. In practice this is the earliest release or premiere date, e.g. 1965-08-29 for *Pierrot le Fou* (Venice premiere). | 96.5% | 99.75% |
| `runtime_minutes` | `int32` | Runtime in minutes, from the JSON-LD ISO-8601 `duration`. | 96.3% | 99.71% |
| `directors` | `list<struct<name: string, slug: string>>` | Directors, as listed by Letterboxd. `slug` is the Letterboxd person id (`letterboxd.com/director/{slug}/`). It disambiguates homonyms: 630 director names are shared by several distinct people. | 95.3% | 99.65% |
| `actors` | `list<struct<name, slug>>` | Credited cast **in Letterboxd's billing order** (`letterboxd.com/actor/{slug}/`). The full cast is kept (median 13, max 463). | 88.7% | 98.79% |
| `studios` | `list<struct<name, slug>>` | Production companies (`letterboxd.com/studio/{slug}/`). | 81.8% | 97.95% |
| `countries` | `list<string>` | Countries of origin, as named by Letterboxd (`USA`, `UK`, `France`, …). | 91.0% | 99.05% |
| `languages` | `list<string>` | Language codes from the JSON-LD `inLanguage` field, mostly ISO 639-1 as used by TMDB. See [Languages](#languages) for special codes and ordering. | 91.3% | 99.28% |
| `genres` | `list<string>` | Letterboxd genres (19 distinct values). | 96.5% | 99.75% |
| `themes` | `list<string>` | Letterboxd themes (18 distinct values). | 15.9% | 83.92% |
| `mini_themes` | `list<string>` | Letterboxd mini-themes (91 distinct values). | 16.2% | 85.11% |
| `nanogenres` | `list<string>` | Letterboxd nanogenres (7,667 distinct values). Each label is a triplet of keywords, e.g. `Scary, Tense, Cliche`. | 16.1% | 84.51% |
| `imdb_id` | `string` | IMDb id (`tt…`), from the "More at IMDb" link of the Letterboxd page. | 95.1% | 99.67% |
| `tmdb_id` | `uint32` | TMDB **movie** id (`themoviedb.org/movie/{tmdb_id}`). It is never null: titles without a TMDB movie id (TV series) were excluded. | 100% | 100% |
| `num_ratings` | `uint32` | Number of ratings of this film **in this dataset**. It is at least 20 (k-core), and the column sums to 145,446,611. | 100% | 100% |
| `mean_rating` | `float32` | Mean rating of this film **in this dataset**. | 100% | 100% |
| `letterboxd_rating` | `float32` | Letterboxd's site-wide rating at scrape time. Letterboxd describes it as "a weighted average score for a movie based on all ratings cast to date by our members". It is null when Letterboxd displays none; the smallest `letterboxd_rating_count` with a rating present is 200. | 72.1% | 98.85% |
| `letterboxd_rating_count` | `uint32` | Number of ratings of the film on the whole of Letterboxd at scrape time. It is null exactly when `letterboxd_rating` is null. | 72.1% | 98.85% |
| `letterboxd_review_count` | `uint32` | Number of reviews of the film on the whole of Letterboxd at scrape time. | 72.1% | 98.85% |

Example row (`pierrot-le-fou`, lists truncated):

```json
{
  "film_slug": "pierrot-le-fou", "title": "Pierrot le Fou (1965)", "year": 1965,
  "release_date": "1965-08-29", "runtime_minutes": 110,
  "directors": [{"name": "Jean-Luc Godard", "slug": "jean-luc-godard-1"}],
  "actors": [{"name": "Jean-Paul Belmondo", "slug": "jean-paul-belmondo"}, {"name": "Anna Karina", "slug": "anna-karina"}, "… 17 more"],
  "studios": [{"name": "DDL Cinematografica", "slug": "ddl-cinematografica"}, "… 3 more"],
  "countries": ["France", "Italy"], "languages": ["en", "fr", "it"],
  "genres": ["Romance", "Crime", "Drama"],
  "themes": ["Humanity and the world around us"],
  "mini_themes": ["Powerful poetic and passionate drama", "Passion and romance", "… 3 more"],
  "nanogenres": ["Relationships, Sex, Lover", "Emotional, Philosophy, Poetic", "… 8 more"],
  "imdb_id": "tt0059592", "tmdb_id": 2786,
  "num_ratings": 15664, "mean_rating": 3.948,
  "letterboxd_rating": 4.02, "letterboxd_rating_count": 169883, "letterboxd_review_count": 41777
}
```

List columns are **null, never empty lists**, when the information is missing. Lists keep the order in which Letterboxd displays the items.

---


## Statistics

All statistics are computed on the published files.

### Rating distribution

| Rating | Count | Share |
|---:|---:|---:|
| 0.5 | 1,705,885 | 1.17% |
| 1.0 | 3,250,952 | 2.24% |
| 1.5 | 3,679,523 | 2.53% |
| 2.0 | 9,196,002 | 6.32% |
| 2.5 | 11,784,385 | 8.10% |
| 3.0 | 25,591,539 | 17.6% |
| 3.5 | 27,228,374 | 18.7% |
| 4.0 | 33,299,856 | 22.9% |
| 4.5 | 14,670,282 | 10.1% |
| 5.0 | 15,039,813 | 10.3% |

Half-star values (0.5, 1.5, …, 4.5) make up 40.6% of all ratings. The distribution is left-skewed, as is typical for explicit ratings: users mostly rate films they chose to watch.

### Activity

| Statistic | Ratings per user | Ratings per film |
|---|---:|---:|
| mean | 552.82 | 914.22 |
| std | 782.15 | 4,908.58 |
| min | 60 | 20 |
| p1 | 75 | 20 |
| p5 | 97 | 22 |
| p10 | 114 | 24 |
| p25 | 168 | 34 |
| p50 | 311 | 71 |
| p75 | 625 | 234 |
| p90 | 1,200 | 1,047 |
| p95 | 1,790 | 2,952 |
| p99 | 3,722 | 19,183 |
| max | 67,220 | 176,567 |

<details>
<summary><b>Users by activity bucket</b></summary>

| Ratings per user | Users | % users | Ratings | % ratings | Mean rating |
|---|---:|---:|---:|---:|---:|
| 60–99 | 14,842 | 5.64% | 1,267,543 | 0.87% | 3.744 |
| 100–249 | 93,436 | 35.5% | 15,505,895 | 10.7% | 3.670 |
| 250–499 | 70,103 | 26.6% | 24,994,671 | 17.2% | 3.613 |
| 500–999 | 49,815 | 18.9% | 34,801,581 | 23.9% | 3.525 |
| 1,000–2,499 | 28,219 | 10.7% | 42,007,835 | 28.9% | 3.416 |
| 2,500–4,999 | 5,521 | 2.10% | 18,446,604 | 12.7% | 3.278 |
| 5,000–9,999 | 1,037 | 0.39% | 6,666,923 | 4.58% | 3.167 |
| 10,000+ | 127 | 0.05% | 1,755,559 | 1.21% | 3.023 |

Heavier users rate lower on average.

</details>

<details>
<summary><b>Films by popularity bucket</b></summary>

| Ratings per film | Films | % films | Ratings | % ratings | Mean rating |
|---|---:|---:|---:|---:|---:|
| 20–49 | 61,809 | 38.9% | 1,935,780 | 1.33% | 2.900 |
| 50–99 | 31,388 | 19.7% | 2,204,944 | 1.52% | 2.954 |
| 100–249 | 27,615 | 17.4% | 4,331,704 | 2.98% | 3.021 |
| 250–499 | 13,104 | 8.24% | 4,617,976 | 3.18% | 3.088 |
| 500–999 | 8,832 | 5.55% | 6,232,667 | 4.29% | 3.149 |
| 1,000–4,999 | 10,894 | 6.85% | 23,971,051 | 16.5% | 3.224 |
| 5,000–9,999 | 2,380 | 1.50% | 16,770,919 | 11.5% | 3.306 |
| 10,000–49,999 | 2,676 | 1.68% | 56,563,891 | 38.9% | 3.529 |
| 50,000–99,999 | 351 | 0.22% | 23,325,085 | 16.0% | 3.884 |
| 100,000+ | 44 | 0.03% | 5,492,594 | 3.78% | 3.987 |

</details>

### Concentration (long tail)

| Share of all ratings held by the top… | …films | …users |
|---|---:|---:|
| 0.1% | 10.2% | 2.04% |
| 1% | 44.6% | 10.1% |
| 5% | 76.9% | 27.8% |
| 10% | 86.4% | 40.9% |
| 20% | 92.9% | 57.8% |
| 50% | 97.9% | 84.0% |

The Gini coefficient is **0.889** for films and **0.526** for users. Popularity is extremely skewed: 39% of the films have fewer than 50 ratings, while the 1,591 most-rated films (top 1%) receive 45% of all ratings.

### Subsets restricted to the most-rated films

Many experiments only keep the head of the catalogue. In this table, films are ranked by number of ratings, and "top X%" keeps the X% most-rated films with all their ratings. The user columns count users with at least 1, 20 or 60 ratings left in the subset.

| Top % films | Films | Min ratings / film | Ratings | % of all | Users ≥ 1 | Users ≥ 20 | Users ≥ 60 | Density |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 | 1,591 | 19,185 | 64,911,744 | 44.6% | 263,089 | 262,525 | 248,271 | 15.5% |
| 2 | 3,182 | 9,631 | 86,470,807 | 59.5% | 263,096 | 262,867 | 256,703 | 10.3% |
| 5 | 7,955 | 2,952 | 111,780,238 | 76.9% | 263,098 | 263,026 | 260,763 | 5.34% |
| 10 | 15,910 | 1,047 | 125,678,624 | 86.4% | 263,099 | 263,087 | 262,245 | 3.00% |
| 20 | 31,819 | 340 | 135,089,864 | 92.9% | 263,100 | 263,097 | 262,814 | 1.61% |
| 25 | 39,774 | 234 | 137,334,799 | 94.4% | 263,100 | 263,099 | 262,908 | 1.31% |
| 50 | 79,547 | 71 | 142,456,249 | 97.9% | 263,100 | 263,100 | 263,056 | 0.68% |
| 75 | 119,320 | 34 | 144,416,476 | 99.3% | 263,100 | 263,100 | 263,088 | 0.46% |
| 100 | 159,093 | 20 | 145,446,611 | 100% | 263,100 | 263,100 | 263,100 | 0.35% |

<details>
<summary><b>Same subsets: rating and metadata profile</b></summary>

| Top % films | Mean rating | Std | Median ratings / user | Median ratings / film | Median release year | Genres | Themes | IMDb | TMDB |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 | 3.729 | 0.932 | 180 | 32,671 | 2015 | 100% | 98.1% | 100% | 100% |
| 2 | 3.651 | 0.953 | 225 | 19,184 | 2012 | 100% | 96.8% | 100% | 100% |
| 5 | 3.568 | 0.976 | 268 | 7,430 | 2010 | 99.9% | 92.0% | 99.9% | 100% |
| 10 | 3.529 | 0.985 | 287 | 2,952 | 2009 | 99.9% | 79.9% | 99.8% | 100% |
| 20 | 3.501 | 0.990 | 300 | 1,047 | 2008 | 99.7% | 59.5% | 99.6% | 100% |
| 25 | 3.494 | 0.992 | 302 | 732 | 2008 | 99.6% | 52.1% | 99.5% | 100% |
| 50 | 3.477 | 0.997 | 308 | 234 | 2008 | 98.6% | 30.4% | 98.5% | 100% |
| 75 | 3.469 | 1.000 | 310 | 118 | 2009 | 97.6% | 21.0% | 96.9% | 100% |
| 100 | 3.465 | 1.002 | 311 | 71 | 2009 | 96.5% | 15.9% | 95.1% | 100% |

</details>

### User rating behaviour

| Statistic | Per-user mean rating | Per-user rating std |
|---|---:|---:|
| mean | 3.59 | 0.94 |
| std | 0.34 | 0.18 |
| min | 0.62 | 0.01 |
| p1 | 2.72 | 0.55 |
| p5 | 3.02 | 0.66 |
| p10 | 3.17 | 0.72 |
| p25 | 3.38 | 0.82 |
| p50 | 3.60 | 0.94 |
| p75 | 3.81 | 1.06 |
| p90 | 4.01 | 1.17 |
| p95 | 4.13 | 1.25 |
| p99 | 4.41 | 1.40 |
| max | 5.00 | 2.25 |

| Behaviour | Share of users |
|---|---:|
| use half stars at least once | 99.3% |
| use all 10 rating values | 65.4% |
| use 5 distinct values or fewer | 1.21% |
| never rate below 2 | 4.08% |
| never give 5 stars | 0.67% |
| have given the minimum (0.5) at least once | 74.2% |

Users use a median of 10 distinct rating values. Across users, the median of the popularity rank of the films they rate is 1,064: a typical user's ratings are centred on films around rank ~1,000 in popularity.

### Film ratings

| Statistic | Per-film mean rating |
|---|---:|
| mean | 3.00 |
| std | 0.64 |
| min | 0.50 |
| p1 | 1.29 |
| p5 | 1.80 |
| p10 | 2.11 |
| p25 | 2.60 |
| p50 | 3.07 |
| p75 | 3.45 |
| p90 | 3.75 |
| p95 | 3.92 |
| p99 | 4.27 |
| max | 4.97 |

Popular films are rated higher. The correlation between popularity and mean rating is 0.180 (Spearman, popularity vs mean rating) and 0.201 (Pearson, log popularity vs mean rating). The per-film mean (3.00) is much lower than the global mean (3.46) because the many obscure films are rated lower.

<details>
<summary><b>By popularity decile (1 = 10% most-rated films)</b></summary>

| Decile | Min ratings | Max ratings | Mean rating | Genres | Themes | IMDb | TMDB |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 | 1,047 | 176,567 | 3.529 | 99.9% | 79.9% | 99.8% | 100% |
| 2 | 340 | 1,046 | 3.135 | 99.6% | 39.0% | 99.5% | 100% |
| 3 | 173 | 340 | 3.055 | 98.9% | 19.0% | 98.7% | 100% |
| 4 | 106 | 173 | 3.008 | 97.9% | 9.31% | 97.9% | 100% |
| 5 | 71 | 106 | 2.973 | 96.8% | 4.81% | 96.5% | 100% |
| 6 | 51 | 71 | 2.940 | 96.4% | 2.75% | 94.8% | 100% |
| 7 | 39 | 51 | 2.915 | 95.0% | 1.75% | 93.4% | 100% |
| 8 | 30 | 39 | 2.906 | 94.6% | 1.12% | 92.0% | 100% |
| 9 | 24 | 30 | 2.891 | 93.4% | 0.77% | 89.8% | 100% |
| 10 | 20 | 24 | 2.880 | 92.2% | 0.62% | 88.7% | 100% |

</details>

#### How representative is this sample of Letterboxd?

`letterboxd_rating` is available for 65,185 films with at least 100 ratings in this dataset. For these films:
- **Correlation.** The dataset mean (`mean_rating`) correlates at **0.956** with Letterboxd's site-wide rating.
- **Offset.** The dataset mean is lower on average, by 0.13 stars (median gap −0.09, mean absolute gap 0.17). Part of this gap may come from Letterboxd's weighting, which is not public.
- **Share of all ratings.** Over all films, the dataset holds **5.8% of all Letterboxd ratings** of these films. The median share per film is 13.6% (p10 4.7%, p90 28.1%).

#### Most-rated films

| Title | Ratings | Mean | Std |
|---|---:|---:|---:|
| Sinners (2025) | 176,567 | 4.212 | 0.736 |
| Obsession (2025) | 170,347 | 4.061 | 0.784 |
| Barbie (2023) | 160,666 | 3.952 | 0.877 |
| The Odyssey (2026) | 151,894 | 4.297 | 0.738 |
| Weapons (2025) | 150,546 | 3.785 | 0.760 |
| The Substance (2024) | 149,898 | 3.932 | 0.879 |
| Project Hail Mary (2026) | 149,704 | 4.206 | 0.733 |
| One Battle After Another (2025) | 143,590 | 4.289 | 0.749 |
| Superman (2025) | 136,794 | 3.887 | 0.809 |
| Marty Supreme (2025) | 136,590 | 4.185 | 0.730 |

The head is dominated by 2023–2026 releases. This is consistent with diary-based collection: users log what they watch now, so ratings concentrate on films released while they were active.

<details>
<summary><b>Most-rated films 11–20</b></summary>

| Title | Ratings | Mean | Std |
|---|---:|---:|---:|
| Backrooms (2026) | 136,560 | 3.457 | 0.764 |
| Challengers (2024) | 135,199 | 4.089 | 0.790 |
| Nosferatu (2024) | 132,165 | 3.839 | 0.815 |
| Anora (2024) | 131,755 | 3.949 | 0.858 |
| Spider-Man: Brand New Day (2026) | 131,752 | 3.970 | 0.753 |
| The Drama (2026) | 131,652 | 3.781 | 0.667 |
| Oppenheimer (2023) | 131,153 | 4.228 | 0.775 |
| Dune: Part Two (2024) | 127,737 | 4.392 | 0.702 |
| Everything Everywhere All at Once (2022) | 126,177 | 4.290 | 0.888 |
| Dune (2021) | 125,110 | 3.972 | 0.786 |

</details>

<details>
<summary><b>Highest rated (≥ 10,000 ratings)</b></summary>

| Title | Ratings | Mean | Std |
|---|---:|---:|---:|
| You Can See Everything (2026) | 64,596 | 4.700 | 0.514 |
| 12 Angry Men (1957) | 69,249 | 4.681 | 0.494 |
| Stop Making Sense (1984) | 24,165 | 4.659 | 0.549 |
| Twin Peaks (1989) | 24,594 | 4.648 | 0.530 |
| Kill Bill: The Whole Bloody Affair (2004) | 20,592 | 4.637 | 0.520 |
| Parasite (2019) | 116,454 | 4.630 | 0.551 |
| The Lord of the Rings: The Return of the King (2003) | 59,429 | 4.619 | 0.591 |
| Come and See (1985) | 33,513 | 4.611 | 0.621 |
| Harakiri (1962) | 21,683 | 4.606 | 0.550 |
| Schindler's List (1993) | 33,258 | 4.601 | 0.615 |
| The Shawshank Redemption (1994) | 55,265 | 4.589 | 0.586 |
| Seven Samurai (1954) | 30,270 | 4.580 | 0.582 |
| The Godfather Part II (1974) | 48,481 | 4.570 | 0.592 |
| The Godfather (1972) | 75,114 | 4.565 | 0.658 |
| The Good, the Bad and the Ugly (1966) | 32,648 | 4.549 | 0.588 |
| High and Low (1963) | 27,632 | 4.544 | 0.525 |
| Whiplash (2014) | 101,527 | 4.539 | 0.629 |
| City of God (2002) | 38,735 | 4.538 | 0.614 |
| The Empire Strikes Back (1980) | 60,901 | 4.526 | 0.606 |
| Paris Is Burning (1990) | 24,269 | 4.522 | 0.566 |

</details>

<details>
<summary><b>Lowest rated (≥ 10,000 ratings)</b></summary>

| Title | Ratings | Mean | Std |
|---|---:|---:|---:|
| War of the Worlds (2025) | 20,954 | 0.890 | 0.855 |
| Winnie the Pooh: Blood and Honey (2023) | 13,344 | 1.150 | 0.856 |
| He's All That (2021) | 12,637 | 1.266 | 0.959 |
| Uglies (2024) | 15,128 | 1.303 | 0.829 |
| Cats (2019) | 16,834 | 1.341 | 1.102 |
| The Kissing Booth 2 (2020) | 10,509 | 1.416 | 0.994 |
| The Emoji Movie (2017) | 10,595 | 1.419 | 1.177 |
| After (2019) | 11,286 | 1.427 | 1.031 |
| Fantastic Four (2015) | 14,318 | 1.437 | 0.836 |
| Aliens vs Predator: Requiem (2007) | 10,342 | 1.497 | 0.868 |
| Return to Silent Hill (2026) | 13,319 | 1.518 | 0.959 |
| Borderlands (2024) | 13,789 | 1.542 | 0.886 |
| Madame Web (2024) | 40,130 | 1.548 | 0.989 |
| The Kissing Booth (2018) | 15,155 | 1.549 | 1.075 |
| Halloween: Resurrection (2002) | 10,811 | 1.599 | 0.922 |
| Morbius (2022) | 27,018 | 1.605 | 0.981 |
| Fifty Shades of Grey (2015) | 18,794 | 1.656 | 1.036 |
| Miller's Girl (2024) | 17,235 | 1.672 | 0.967 |
| Night Swim (2024) | 17,055 | 1.782 | 0.794 |
| Death Note (2017) | 10,422 | 1.788 | 1.080 |

</details>

<details>
<summary><b>Most polarizing: highest std (≥ 10,000 ratings)</b></summary>

| Title | Ratings | Mean | Std |
|---|---:|---:|---:|
| The Room (2003) | 16,642 | 2.379 | 1.870 |
| The Cat in the Hat (2003) | 15,018 | 2.934 | 1.423 |
| Salò, or the 120 Days of Sodom (1975) | 14,865 | 3.106 | 1.381 |
| Grown Ups 2 (2013) | 14,388 | 2.706 | 1.273 |
| Halloween II (2009) | 12,356 | 2.699 | 1.268 |
| Skinamarink (2022) | 23,738 | 2.903 | 1.253 |
| The Twilight Saga: Breaking Dawn – Part 2 (2012) | 31,039 | 2.957 | 1.246 |
| Megalopolis (2024) | 32,932 | 2.439 | 1.207 |
| The Twilight Saga: Breaking Dawn – Part 1 (2011) | 31,791 | 2.661 | 1.205 |
| Blonde (2022) | 24,742 | 2.075 | 1.204 |

</details>

<details>
<summary><b>Most consensual: lowest std (≥ 10,000 ratings)</b></summary>

| Title | Ratings | Mean | Std |
|---|---:|---:|---:|
| 12 Angry Men (1957) | 69,249 | 4.681 | 0.494 |
| You Can See Everything (2026) | 64,596 | 4.700 | 0.514 |
| Kill Bill: The Whole Bloody Affair (2004) | 20,592 | 4.637 | 0.520 |
| High and Low (1963) | 27,632 | 4.544 | 0.525 |
| Twin Peaks (1989) | 24,594 | 4.648 | 0.530 |
| Paper Moon (1973) | 18,011 | 4.372 | 0.544 |
| BlackBerry (2023) | 30,990 | 3.817 | 0.549 |
| Stop Making Sense (1984) | 24,165 | 4.659 | 0.549 |
| Harakiri (1962) | 21,683 | 4.606 | 0.550 |
| Parasite (2019) | 116,454 | 4.630 | 0.551 |

</details>

### Release years

The release years span **1874–2031**, with a median of 2009, a mean of 1996.6 and a standard deviation of 29.8. Quantiles: p5 = 1934, p25 = 1980, p75 = 2019, p95 = 2025.

| Decade | Films | % films | Ratings | % ratings | Mean rating | Median ratings / film |
|---:|---:|---:|---:|---:|---:|---:|
| 1870s | 31 | 0.02% | 18,736 | 0.01% | 2.913 | 402 |
| 1880s | 10 | 0.01% | 11,313 | 0.01% | 2.891 | 1,017 |
| 1890s | 1,199 | 0.75% | 171,780 | 0.12% | 2.734 | 55 |
| 1900s | 1,469 | 0.92% | 204,369 | 0.14% | 3.052 | 49 |
| 1910s | 1,353 | 0.85% | 201,631 | 0.14% | 3.148 | 44 |
| 1920s | 1,780 | 1.12% | 692,196 | 0.48% | 3.681 | 63 |
| 1930s | 4,848 | 3.05% | 1,492,918 | 1.03% | 3.494 | 70 |
| 1940s | 4,691 | 2.95% | 2,092,960 | 1.44% | 3.651 | 76 |
| 1950s | 5,644 | 3.55% | 3,132,501 | 2.15% | 3.737 | 82 |
| 1960s | 7,615 | 4.79% | 4,423,661 | 3.04% | 3.728 | 80 |
| 1970s | 10,137 | 6.37% | 6,598,166 | 4.54% | 3.676 | 80 |
| 1980s | 11,151 | 7.01% | 10,581,300 | 7.28% | 3.607 | 85 |
| 1990s | 12,295 | 7.73% | 13,994,789 | 9.62% | 3.645 | 79 |
| 2000s | 18,733 | 11.8% | 21,034,750 | 14.5% | 3.514 | 70 |
| 2010s | 40,540 | 25.5% | 36,001,062 | 24.8% | 3.392 | 69 |
| 2020s | 37,544 | 23.6% | 44,792,579 | 30.8% | 3.328 | 68 |
| 2030s | 1 | 0.00% | 70 | 0.00% | 2.729 | 70 |

52 films (1,830 ratings) have no known year.

<details>
<summary><b>Recent years</b></summary>

| Year | Films | Ratings | Mean |
|---:|---:|---:|---:|
| 2015 | 4,138 | 3,208,295 | 3.346 |
| 2016 | 4,516 | 3,924,298 | 3.391 |
| 2017 | 5,099 | 4,541,154 | 3.422 |
| 2018 | 5,265 | 4,645,513 | 3.339 |
| 2019 | 5,746 | 5,568,961 | 3.376 |
| 2020 | 5,279 | 3,810,452 | 3.241 |
| 2021 | 5,375 | 5,290,510 | 3.275 |
| 2022 | 5,968 | 7,058,916 | 3.328 |
| 2023 | 6,119 | 7,756,099 | 3.389 |
| 2024 | 6,125 | 7,749,095 | 3.288 |
| 2025 | 5,179 | 8,283,490 | 3.363 |
| 2026 (until late November) | 3,483 | 4,843,052 | 3.360 |
| 2027 | 11 | 643 | 3.589 |
| 2028 | 4 | 269 | 4.221 |
| 2029 | 1 | 53 | 2.689 |
| 2031 | 1 | 70 | 2.729 |

</details>

---

## Film metadata details

### Taxonomy

The four taxonomy levels come from Letterboxd's own classification pages.

| Category | Distinct tags | Films with ≥ 1 | Mean tags / film | Median | Max |
|---|---:|---:|---:|---:|---:|
| `genres` | 19 | 96.5% | 1.95 | 2 | 9 |
| `themes` | 18 | 15.9% | 1.33 | 1 | 5 |
| `mini_themes` | 91 | 16.2% | 3.82 | 5 | 5 |
| `nanogenres` | 7,667 | 16.1% | 9.86 | 10 | 10 |

5,627 films (3.5%) have no tag at all; one more film has themes but no genre. Mini-themes and nanogenres appear capped at 5 and 10 per film, which matches what Letterboxd displays.

**Themes, mini-themes and nanogenres exist only for sufficiently popular films.** They cover 16% of films but 84–85% of ratings, and their coverage falls from 80% of the most-rated decile to 0.6% of the least-rated one. Their absence mostly means "not popular enough", not "no theme".

<details>
<summary><b>Genres</b></summary>

| Genre | Films | % films | Ratings | % ratings | Mean | Std |
|---|---:|---:|---:|---:|---:|---:|
| Drama | 60,103 | 37.8% | 63,405,147 | 43.6% | 3.634 | 0.937 |
| Comedy | 43,000 | 27.0% | 46,192,172 | 31.8% | 3.425 | 0.997 |
| Thriller | 20,259 | 12.7% | 35,089,806 | 24.1% | 3.385 | 1.003 |
| Horror | 21,404 | 13.5% | 28,872,484 | 19.9% | 3.233 | 1.033 |
| Action | 15,825 | 9.95% | 26,885,314 | 18.5% | 3.343 | 1.023 |
| Adventure | 8,916 | 5.60% | 22,545,449 | 15.5% | 3.452 | 1.029 |
| Romance | 18,153 | 11.4% | 21,709,472 | 14.9% | 3.492 | 1.017 |
| Science Fiction | 8,914 | 5.60% | 21,453,872 | 14.8% | 3.417 | 1.029 |
| Crime | 13,234 | 8.32% | 20,431,913 | 14.0% | 3.555 | 0.937 |
| Fantasy | 8,888 | 5.59% | 16,074,870 | 11.1% | 3.428 | 1.046 |
| Mystery | 7,762 | 4.88% | 15,017,252 | 10.3% | 3.426 | 0.985 |
| Animation | 15,549 | 9.77% | 11,579,371 | 7.96% | 3.603 | 0.976 |
| Family | 8,437 | 5.30% | 11,300,597 | 7.77% | 3.461 | 1.050 |
| History | 4,573 | 2.87% | 5,431,076 | 3.73% | 3.658 | 0.888 |
| Music | 7,514 | 4.72% | 5,086,331 | 3.50% | 3.611 | 0.987 |
| Documentary | 23,233 | 14.6% | 4,956,456 | 3.41% | 3.597 | 0.906 |
| War | 3,264 | 2.05% | 3,148,850 | 2.16% | 3.694 | 0.919 |
| TV Movie | 8,099 | 5.09% | 1,980,673 | 1.36% | 3.156 | 1.106 |
| Western | 2,580 | 1.62% | 1,882,693 | 1.29% | 3.612 | 0.898 |

</details>

<details>
<summary><b>Themes (all 18)</b></summary>

| Theme | Films | Ratings | Mean |
|---|---:|---:|---:|
| Moving relationship stories | 4,271 | 28,356,316 | 3.767 |
| Crude humor and satire | 4,124 | 27,875,135 | 3.449 |
| Horror, the undead and monster classics | 4,103 | 23,073,615 | 3.306 |
| Humanity and the world around us | 1,794 | 22,944,907 | 3.895 |
| Intense violence and sexual transgression | 2,447 | 21,472,329 | 3.602 |
| Epic heroes | 2,258 | 18,526,188 | 3.410 |
| Relationship comedy | 2,148 | 13,601,873 | 3.476 |
| High speed and special ops | 1,375 | 10,873,275 | 3.385 |
| Thrillers and murder mysteries | 1,874 | 8,754,504 | 3.578 |
| Crime, drugs and gangsters | 1,620 | 8,667,690 | 3.683 |
| Monsters, aliens, sci-fi and the apocalypse | 1,284 | 7,931,359 | 3.415 |
| Underdogs and coming of age | 1,041 | 7,714,125 | 3.546 |
| Song and dance | 1,287 | 6,537,887 | 3.547 |
| Politics and human rights | 1,128 | 3,828,893 | 3.665 |
| War and historical adventure | 1,118 | 3,664,479 | 3.679 |
| Epic history and literature | 698 | 3,226,829 | 3.757 |
| Faith and religion | 685 | 2,745,595 | 3.610 |
| Westerns | 479 | 1,515,190 | 3.715 |

</details>

<details>
<summary><b>Top 10 mini-themes and nanogenres (by ratings)</b></summary>

| Mini-theme | Films | Ratings | Mean |
|---|---:|---:|---:|
| Twisted dark psychological thriller | 3,583 | 24,247,922 | 3.371 |
| Terrifying, haunted, and supernatural horror | 3,048 | 19,159,914 | 3.358 |
| Gory, gruesome, and slasher horror | 3,395 | 18,028,565 | 3.280 |
| Gags, jokes, and slapstick humor | 3,159 | 17,827,738 | 3.361 |
| Superheroes in action-packed battles with villains | 1,511 | 16,266,453 | 3.380 |
| Funny jokes and crude humor | 2,626 | 15,434,160 | 3.354 |
| Laugh-out-loud relationship entanglements | 2,619 | 15,232,254 | 3.375 |
| Heartfelt and sentimental family stories | 2,805 | 15,009,537 | 3.732 |
| Powerful stories of heartbreak and suffering | 2,382 | 14,123,432 | 3.797 |
| Creepy, chilling, and terrifying horror | 2,264 | 13,734,272 | 3.327 |

| Nanogenre | Films | Ratings | Mean |
|---|---:|---:|---:|
| Scary, Tense, Cliche | 1,107 | 5,229,752 | 3.167 |
| Action, Epic, Emotion | 363 | 4,920,781 | 3.556 |
| Eerie, Disturbing, Fear | 559 | 4,027,058 | 3.275 |
| Animation, Jokes, Cute | 390 | 3,845,069 | 3.552 |
| Suspense, Guns, Action-Packed | 377 | 3,827,247 | 3.273 |
| Gory, Thrills, Haunted | 569 | 3,511,792 | 3.252 |
| Fighting, Cool, Killing | 729 | 3,425,592 | 3.354 |
| Horror, Twist, Death | 790 | 3,287,189 | 2.858 |
| Comic-Book, Hero, Exciting | 185 | 3,284,417 | 3.452 |
| Weird, Disturbing, Intriguing | 334 | 3,096,366 | 3.615 |

</details>

### People, studios, countries

| Entity | Distinct (by slug or name) | Films with ≥ 1 | Median per film | Max per film |
|---|---:|---:|---:|---:|
| Directors | 65,144 | 95.3% | 1 | 145 |
| Actors | 899,534 | 88.7% | 13 (p90: 37) | 463 |
| Studios | 72,573 | 81.8% | 2 | 34 |
| Countries | 247 | 91.0% | 1 | 25 |
| Languages | 178 | 91.3% | 1 | 19 |

The very long lists come from anthologies and compilations; the 145-director maximum is one example.

<details>
<summary><b>Top directors</b></summary>

By total number of ratings across their films:

| Director | Films | Ratings |
|---|---:|---:|
| Steven Spielberg | 43 | 971,395 |
| Christopher Nolan | 17 | 956,405 |
| Martin Scorsese | 50 | 898,100 |
| Wes Anderson | 22 | 851,140 |
| David Fincher | 16 | 673,029 |
| Quentin Tarantino | 15 | 670,863 |
| Ridley Scott | 32 | 663,580 |
| Denis Villeneuve | 23 | 619,126 |
| Paul Thomas Anderson | 20 | 609,807 |
| Joel Coen | 21 | 547,216 |

By number of films: Dave Fleischer (391), Friz Freleng (304), Chuck Jones (286), Georges Méliès (208), D.W. Griffith (202), Louis Lumière (198), Robert McKimson (191), Jesús Franco (146). These are animated shorts and early cinema; see [Runtime](#runtime).

</details>

<details>
<summary><b>Top countries</b></summary>

| Country | Films | Ratings |
|---|---:|---:|
| USA | 64,888 | 111,684,992 |
| UK | 14,634 | 22,198,464 |
| France | 13,656 | 12,199,698 |
| Japan | 7,780 | 5,959,764 |
| Canada | 7,723 | 6,567,258 |
| Germany | 6,619 | 6,908,055 |
| India | 5,704 | 1,705,002 |
| Italy | 5,625 | 3,889,163 |
| Spain | 3,624 | 2,390,060 |
| Brazil | 3,362 | 1,298,338 |
| Hong Kong | 2,501 | 1,814,988 |
| Belgium | 2,139 | 1,667,570 |
| South Korea | 2,053 | 1,879,264 |
| Australia | 2,027 | 2,560,084 |
| Mexico | 2,024 | 965,932 |

A film can have several countries, so the columns do not sum to the totals.

</details>

### Languages

`languages` holds the codes Letterboxd exposes in the JSON-LD `inLanguage` field: the original and spoken languages, mostly **ISO 639-1** as used by TMDB. Points to know:
- **Special codes.** `xx` means *no language* (silent films, many shorts; 8,242 films). `cn` is TMDB's code for **Cantonese** (1,824 films), distinct from `zh` (Mandarin/Chinese). A handful of ISO 639-2 codes also appear: `mic`, `ceb`, `osa`, `bem`.
- **Order.** The order is Letterboxd's and **does not reliably put the original language first**. For example, *Pierrot le Fou* is `["en", "fr", "it"]`. Do not use `languages[0]` as "original language".

<details>
<summary><b>Top languages</b></summary>

| Code | Films | Ratings |
|---|---:|---:|
| en | 85,960 | 124,958,684 |
| fr | 12,259 | 16,578,970 |
| es | 9,482 | 15,059,277 |
| xx | 8,242 | 2,211,141 |
| ja | 7,835 | 8,183,629 |
| de | 6,374 | 8,278,139 |
| it | 5,549 | 7,359,791 |
| pt | 4,340 | 3,082,838 |
| zh | 3,292 | 4,113,431 |
| ru | 2,901 | 5,224,180 |
| hi | 2,410 | 1,341,355 |
| ar | 2,316 | 2,144,719 |
| ko | 2,087 | 2,465,946 |
| cn | 1,824 | 2,303,437 |
| tl | 1,563 | 619,100 |

</details>

### Runtime

Runtime quantiles: p1 = 1 min, p5 = 6, p25 = 59, **median = 89**, p75 = 101, p95 = 132, p99 = 167 minutes.

**Short films are included.** 32,405 films (20.4%) last under 40 minutes, and they account for 5,551,283 ratings (3.8%). Filter on `runtime_minutes` if you only want features. 234 titles last over 4 hours. The extreme values are genuine: *Logistics (2011)* runs 51,420 minutes (35.7 days), and *The Clock (2010)* runs 1,440.

### Release date vs year

`year` comes from the title, which is what Letterboxd displays. `release_date` comes from the page's JSON-LD. They disagree for 19 films, and by more than one year for 5. No `release_date` is later than 2031-12-17.

### Films without metadata

5,561 films (3.5% of films, 0.25% of ratings) have no taxonomy tag **and** no page metadata. They are obscure titles: median 35 ratings, max 3,596. Only `film_slug`, `title`, `year`, `imdb_id`, `tmdb_id`, `num_ratings` and `mean_rating` are filled for them. This gap comes from the metadata scrape, which skipped them, not from Letterboxd.

---

## Known limitations and biases

1. **Diary ratings only.** Ratings given without a diary entry are almost entirely missing (see [What a rating is](#what-a-rating-is-precisely)). Per-user histories are therefore incomplete and skewed towards films watched since the user started logging, i.e. towards recent releases. For the 65k films compared above, the dataset holds 5.8% of Letterboxd's ratings; the share is not uniform across films.
2. **For rewatched films, the earliest diary rating is kept,** not necessarily the user's current opinion.
3. **Users are not a random sample.** They are popular members, people they follow and followers of very popular accounts, all with at least 60 ratings. Casual users are absent by construction, and English-speaking users probably dominate (not measured, since no profile data is published).
4. **The k-core changes the distribution.** Films with fewer than 20 ratings and users with fewer than 60 do not exist here. Real cold-start conditions are harder than what this dataset suggests.
5. **No timestamps.** Watch dates exist on Letterboxd only for diary entries, and were dropped. No temporal split or sequential model can be evaluated on this dataset as published.
6. **Popularity is extremely skewed** (Gini 0.889). Popularity baselines are strong, and models that ignore this will over-recommend the head.
7. **The catalogue mixes features, shorts, documentaries, TV movies, music videos and concert films.** Filter with `runtime_minutes`, `genres` or `num_ratings` if your use case needs it. TV series were removed by a rule (no TMDB movie id) that is very accurate but not perfect.
8. **Point-in-time snapshot.** Ratings date from summer 2026 and metadata from August 2026. Letterboxd slugs, metadata and aggregate ratings change over time; `film_slug` may occasionally redirect to a renamed slug.
9. **Bot filtering is minimal.** Only users with a constant rating were removed. Other forms of automated or low-effort rating may remain.

---

## Recommendations for use

- **Splits.** There are no timestamps, so use random hold-out or leave-k-out per user. For models meant to serve **new users** (inductive setting), prefer *strong generalization*: hold out a set of users entirely, feed part of each held-out user's history at test time, and predict the rest.
- **Metrics.** Prefer full-ranking metrics (Recall@K, NDCG@K over the whole catalogue) to metrics computed on sampled negatives, which can rank models inconsistently (Krichene & Rendle, KDD 2020). Report catalogue coverage and popularity bias as well.
- **Implicit vs explicit.** For top-K recommendation, a common choice is to treat ratings ≥ 3.5 or ≥ 4 as positives. Low ratings are informative negatives that most implicit-feedback datasets do not have.
- **Smaller variants.** The [top-X% table](#subsets-restricted-to-the-most-rated-films) shows how much data each truncation keeps. The top 10% of films (15,910 films) already holds 86% of the ratings, with 262k users still having ≥ 60 ratings. If you truncate, re-apply your own k-core afterwards.
- **Graphs.** `film_slug`, director, actor and studio `slug`s, `countries`, `languages` and the four taxonomy levels give stable node ids for a heterogeneous graph. Use person slugs, not names, as ids.

---

## Privacy, terms and license

### Pseudonymization

Letterboxd usernames were replaced by random integers, and the mapping is kept private. **Pseudonymization is not anonymization.** Letterboxd diaries are public, and a sufficiently long rating vector could in principle be matched against public profiles (cf. Narayanan & Shmatikov, 2008, on the Netflix Prize data). The dataset contains no usernames, display names, profile text, follower relationships, review text or dates, which limits this risk. Do not attempt to re-identify users.

**Removal requests.** If you are a Letterboxd user and want your ratings removed from future versions, open a discussion on this repository with your username. The private mapping allows your rows to be removed without publishing your username.

### Terms of use

This dataset was built by scraping publicly accessible pages of letterboxd.com, a service whose terms of use restrict automated collection and redistribution of its content. It is shared **for non-commercial research and educational purposes only**. It is **not affiliated with, endorsed by or sponsored by Letterboxd**. Letterboxd, TMDB and IMDb names and identifiers belong to their respective owners. Film metadata (credits, genres, dates) is factual information as displayed by Letterboxd, which sources much of it from TMDB. Synopses, posters and reviews are not included. If you are a rights holder and object to this publication, please open a discussion on the repository.

### License

The compilation is released under **[CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/)**: attribution required, no commercial use. This license covers the work of collecting, cleaning and structuring the data. It cannot grant rights over third-party content that the author does not hold.

---

## Citation

```bibtex
@misc{letterboxd_ratings_141m_2026,
  title        = {Letterboxd Ratings (145M): explicit film ratings and metadata from Letterboxd},
  author       = {Mokrani, Titouan},
  year         = {2026},
  howpublished = {\url{https://huggingface.co/datasets/titouann/letterboxd-140M-movies-ratings-2026}},
  note         = {Snapshot of summer 2026; 145,446,611 ratings, 263,100 users, 159,093 films}
}
```

Ps : you can check [this website](https://rewind-letterboxd.vercel.app/), which was made using this dataset ! 

<sub><span style="color:gray">Edit 28/11/2026: dataset updated with the films released since August, +3,990,863 ratings and +1,712 films.</span></sub>
