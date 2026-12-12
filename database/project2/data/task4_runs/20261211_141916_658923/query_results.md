# 第四部分：10题实际 SQL 与结果

来源：[原始运行记录](results.json)。以下按实际交互顺序整理；只转换显示格式，没有重新调用 API 或重跑查询。
SQL 中的字面值由 psycopg 参数转义生成，含义与原记录的参数绑定查询一致。统计与作品属性只代表当时的 project2 数据库。

## 1. 中国最早的一部电影

```sql
SELECT m.movieid, m.title, m.year_released, c.country_name, m.runtime
FROM public.movies m LEFT JOIN public.countries c ON c.country_code = m.country
WHERE m.country IN ('cn')
ORDER BY m.year_released ASC NULLS LAST, m.movieid ASC
LIMIT 1;
```

实际返回 1 行。

```json
[
  {
    "movieid": 9126,
    "title": "Laogong Zhi Aiqing",
    "year_released": 1922,
    "country_name": "China",
    "runtime": 30
  }
]
```

## 2. 葛优在冯小刚导演的哪些电影里出演过？

```sql
SELECT m.movieid, m.title, m.year_released, c.country_name, m.runtime
FROM public.movies m LEFT JOIN public.countries c ON c.country_code = m.country
WHERE EXISTS (SELECT 1 FROM public.credits cr0 WHERE cr0.movieid = m.movieid AND cr0.credited_as = 'A' AND cr0.peopleid IN (5037, 16133))
  AND EXISTS (SELECT 1 FROM public.credits cr1 WHERE cr1.movieid = m.movieid AND cr1.credited_as = 'D' AND cr1.peopleid IN (4437))
ORDER BY m.year_released ASC NULLS LAST, m.movieid ASC
LIMIT 100;
```

实际返回 2 行。

```json
[
  {
    "movieid": 7158,
    "title": "Tiān Xià Wú Zéi",
    "year_released": 2004,
    "country_name": "China",
    "runtime": 113
  },
  {
    "movieid": 976,
    "title": "Sī Rén Dìng Zhì",
    "year_released": 2013,
    "country_name": "China",
    "runtime": 120
  }
]
```

## 3. 按国家统计电影数量，列出数量最多的10个国家

```sql
SELECT c.country_name AS label, COUNT(DISTINCT m.movieid) AS movie_count
FROM public.movies m LEFT JOIN public.countries c ON c.country_code = m.country
GROUP BY c.country_code, c.country_name
ORDER BY movie_count DESC NULLS LAST, c.country_code, c.country_name ASC NULLS LAST
LIMIT 10;
```

实际返回 10 行。

```json
[
  {
    "label": "United States",
    "movie_count": 5378
  },
  {
    "label": "United Kingdom",
    "movie_count": 884
  },
  {
    "label": "France",
    "movie_count": 625
  },
  {
    "label": "India",
    "movie_count": 538
  },
  {
    "label": "Italy",
    "movie_count": 304
  },
  {
    "label": "Japan",
    "movie_count": 302
  },
  {
    "label": "China",
    "movie_count": 207
  },
  {
    "label": "Germany",
    "movie_count": 190
  },
  {
    "label": "South Korea",
    "movie_count": 166
  },
  {
    "label": "Canada",
    "movie_count": 147
  }
]
```

## 4. 列出2015年至2023年中国出品的电影，按年份从新到旧取10部

```sql
SELECT m.movieid, m.title, m.year_released, c.country_name, m.runtime
FROM public.movies m LEFT JOIN public.countries c ON c.country_code = m.country
WHERE m.country IN ('cn')
  AND m.year_released BETWEEN 2015 AND 2023
ORDER BY m.year_released DESC NULLS LAST, m.movieid ASC
LIMIT 10;
```

实际返回 10 行。

```json
[
  {
    "movieid": 9281,
    "title": "Hidden Strike",
    "year_released": 2023,
    "country_name": "China",
    "runtime": 103
  },
  {
    "movieid": 9307,
    "title": "Miraculous: Ladybug & Cat Noir, The Movie",
    "year_released": 2023,
    "country_name": "China",
    "runtime": 100
  },
  {
    "movieid": 9608,
    "title": "Meg 2: The Trench",
    "year_released": 2023,
    "country_name": "China",
    "runtime": 116
  },
  {
    "movieid": 10191,
    "title": "流浪地球2",
    "year_released": 2023,
    "country_name": "China",
    "runtime": 173
  },
  {
    "movieid": 10223,
    "title": "封神第一部：朝歌风云",
    "year_released": 2023,
    "country_name": "China",
    "runtime": 148
  },
  {
    "movieid": 10328,
    "title": "龙马精神",
    "year_released": 2023,
    "country_name": "China",
    "runtime": 126
  },
  {
    "movieid": 10719,
    "title": "年会不能停！",
    "year_released": 2023,
    "country_name": "China",
    "runtime": 117
  },
  {
    "movieid": 9349,
    "title": "明日戰記",
    "year_released": 2022,
    "country_name": "China",
    "runtime": 101
  },
  {
    "movieid": 9616,
    "title": "Marry Me",
    "year_released": 2022,
    "country_name": "China",
    "runtime": 112
  },
  {
    "movieid": 9590,
    "title": "刺杀小说家",
    "year_released": 2021,
    "country_name": "China",
    "runtime": 130
  }
]
```

## 5. 库里最新的5部日本电影是什么？

```sql
SELECT m.movieid, m.title, m.year_released, c.country_name, m.runtime
FROM public.movies m LEFT JOIN public.countries c ON c.country_code = m.country
WHERE m.country IN ('jp')
ORDER BY m.year_released DESC NULLS LAST, m.movieid ASC
LIMIT 5;
```

实际返回 5 行。

```json
[
  {
    "movieid": 10634,
    "title": "Chainsaw Man - The Movie: Reze Arc",
    "year_released": 2025,
    "country_name": "Japan",
    "runtime": 99
  },
  {
    "movieid": 10690,
    "title": "Demon Slayer: Kimetsu no Yaiba Infinity Castle",
    "year_released": 2025,
    "country_name": "Japan",
    "runtime": 156
  },
  {
    "movieid": 10162,
    "title": "Ultraman: Rising",
    "year_released": 2024,
    "country_name": "Japan",
    "runtime": 117
  },
  {
    "movieid": 10183,
    "title": "The Lord of the Rings: The War of the Rohirrim",
    "year_released": 2024,
    "country_name": "Japan",
    "runtime": 134
  },
  {
    "movieid": 10652,
    "title": "Kingdom: Return of the Great General",
    "year_released": 2024,
    "country_name": "Japan",
    "runtime": 146
  }
]
```

## 6. 列出2000年以后时长至少120分钟的美国电影，按时长从长到短取10部

```sql
SELECT m.movieid, m.title, m.year_released, c.country_name, m.runtime
FROM public.movies m LEFT JOIN public.countries c ON c.country_code = m.country
WHERE m.country IN ('us')
  AND m.year_released > 2000
  AND m.runtime >= 120
ORDER BY m.runtime DESC NULLS LAST, m.movieid ASC
LIMIT 10;
```

实际返回 10 行。

```json
[
  {
    "movieid": 8351,
    "title": "Paranormal Activity",
    "year_released": 2007,
    "country_name": "United States",
    "runtime": 444
  },
  {
    "movieid": 10069,
    "title": "Zack Snyder's Justice League",
    "year_released": 2021,
    "country_name": "United States",
    "runtime": 242
  },
  {
    "movieid": 9290,
    "title": "Killers of the Flower Moon",
    "year_released": 2023,
    "country_name": "United States",
    "runtime": 206
  },
  {
    "movieid": 9207,
    "title": "Avatar: Fire and Ash",
    "year_released": 2025,
    "country_name": "United States",
    "runtime": 198
  },
  {
    "movieid": 9206,
    "title": "Avatar: The Way of Water",
    "year_released": 2022,
    "country_name": "United States",
    "runtime": 192
  },
  {
    "movieid": 9615,
    "title": "Babylon",
    "year_released": 2022,
    "country_name": "United States",
    "runtime": 189
  },
  {
    "movieid": 8692,
    "title": "The Hateful Eight",
    "year_released": 2015,
    "country_name": "United States",
    "runtime": 187
  },
  {
    "movieid": 3705,
    "title": "Pearl Harbor",
    "year_released": 2001,
    "country_name": "United States",
    "runtime": 183
  },
  {
    "movieid": 10330,
    "title": "Horizon: An American Saga - Chapter 1",
    "year_released": 2024,
    "country_name": "United States",
    "runtime": 182
  },
  {
    "movieid": 2914,
    "title": "Inland Empire",
    "year_released": 2006,
    "country_name": "United States",
    "runtime": 180
  }
]
```

## 7. 列出同时属于动画和家庭题材的电影，按年份从新到旧取10部

```sql
SELECT m.movieid, m.title, m.year_released, c.country_name, m.runtime
FROM public.movies m LEFT JOIN public.countries c ON c.country_code = m.country
WHERE EXISTS (SELECT 1 FROM public.movie_genres mg0 WHERE mg0.movieid = m.movieid AND mg0.genreid IN (3))
  AND EXISTS (SELECT 1 FROM public.movie_genres mg1 WHERE mg1.movieid = m.movieid AND mg1.genreid IN (8))
ORDER BY m.year_released DESC NULLS LAST, m.movieid ASC
LIMIT 10;
```

实际返回 10 行。

```json
[
  {
    "movieid": 10029,
    "title": "Dog Man",
    "year_released": 2025,
    "country_name": "United States",
    "runtime": 89
  },
  {
    "movieid": 10471,
    "title": "Elio",
    "year_released": 2025,
    "country_name": "United States",
    "runtime": 98
  },
  {
    "movieid": 10539,
    "title": "Zootopia 2",
    "year_released": 2025,
    "country_name": "United States",
    "runtime": 108
  },
  {
    "movieid": 10618,
    "title": "The Bad Guys 2",
    "year_released": 2025,
    "country_name": "United States",
    "runtime": 104
  },
  {
    "movieid": 9350,
    "title": "Despicable Me 4",
    "year_released": 2024,
    "country_name": "United States",
    "runtime": 94
  },
  {
    "movieid": 9516,
    "title": "Dragonkeeper",
    "year_released": 2024,
    "country_name": "China",
    "runtime": 99
  },
  {
    "movieid": 9720,
    "title": "That Christmas",
    "year_released": 2024,
    "country_name": "United Kingdom",
    "runtime": 91
  },
  {
    "movieid": 9852,
    "title": "Transformers One",
    "year_released": 2024,
    "country_name": "United States",
    "runtime": 104
  },
  {
    "movieid": 9962,
    "title": "The Garfield Movie",
    "year_released": 2024,
    "country_name": "Hong Kong",
    "runtime": 101
  },
  {
    "movieid": 10003,
    "title": "Mufasa: The Lion King",
    "year_released": 2024,
    "country_name": "United States",
    "runtime": 118
  }
]
```

## 8. 库里有多少部纪录片？

```sql
SELECT COUNT(DISTINCT m.movieid) AS movie_count
FROM public.movies m LEFT JOIN public.countries c ON c.country_code = m.country
WHERE EXISTS (SELECT 1 FROM public.movie_genres mg0 WHERE mg0.movieid = m.movieid AND mg0.genreid IN (6));
```

实际返回 1 行。

```json
[
  {
    "movie_count": 106
  }
]
```

## 9. 按年份统计2010年至2020年的电影数量，按年份从早到晚排列

```sql
SELECT m.year_released AS label, COUNT(DISTINCT m.movieid) AS movie_count
FROM public.movies m LEFT JOIN public.countries c ON c.country_code = m.country
WHERE m.year_released BETWEEN 2010 AND 2020
GROUP BY m.year_released
ORDER BY label ASC NULLS LAST, m.year_released ASC NULLS LAST
LIMIT 20;
```

实际返回 11 行。

```json
[
  {
    "label": 2010,
    "movie_count": 176
  },
  {
    "label": 2011,
    "movie_count": 194
  },
  {
    "label": 2012,
    "movie_count": 200
  },
  {
    "label": 2013,
    "movie_count": 199
  },
  {
    "label": 2014,
    "movie_count": 179
  },
  {
    "label": 2015,
    "movie_count": 186
  },
  {
    "label": 2016,
    "movie_count": 189
  },
  {
    "label": 2017,
    "movie_count": 135
  },
  {
    "label": 2018,
    "movie_count": 9
  },
  {
    "label": 2019,
    "movie_count": 3
  },
  {
    "label": 2020,
    "movie_count": 292
  }
]
```

## 10. 统计2000年以后的各题材电影数量，按数量从多到少排列

```sql
SELECT g.genre_name AS label, COUNT(DISTINCT m.movieid) AS movie_count
FROM public.movies m LEFT JOIN public.countries c ON c.country_code = m.country JOIN public.movie_genres mg ON mg.movieid = m.movieid JOIN public.genres g ON g.genreid = mg.genreid
WHERE m.year_released > 2000
GROUP BY g.genreid, g.genre_name
ORDER BY movie_count DESC NULLS LAST, g.genreid, g.genre_name ASC NULLS LAST
LIMIT 100;
```

实际返回 19 行。

```json
[
  {
    "label": "Drama",
    "movie_count": 2118
  },
  {
    "label": "Comedy",
    "movie_count": 1453
  },
  {
    "label": "Action",
    "movie_count": 1145
  },
  {
    "label": "Thriller",
    "movie_count": 1082
  },
  {
    "label": "Romance",
    "movie_count": 810
  },
  {
    "label": "Adventure",
    "movie_count": 740
  },
  {
    "label": "Crime",
    "movie_count": 621
  },
  {
    "label": "Fantasy",
    "movie_count": 504
  },
  {
    "label": "Science Fiction",
    "movie_count": 484
  },
  {
    "label": "Horror",
    "movie_count": 479
  },
  {
    "label": "Family",
    "movie_count": 424
  },
  {
    "label": "Mystery",
    "movie_count": 383
  },
  {
    "label": "Animation",
    "movie_count": 320
  },
  {
    "label": "History",
    "movie_count": 289
  },
  {
    "label": "War",
    "movie_count": 148
  },
  {
    "label": "Music",
    "movie_count": 121
  },
  {
    "label": "Documentary",
    "movie_count": 51
  },
  {
    "label": "Western",
    "movie_count": 41
  },
  {
    "label": "TV Movie",
    "movie_count": 20
  }
]
```
