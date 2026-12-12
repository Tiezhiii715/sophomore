"""Semantic fixture checks; no API, credentials, network, or actual database access."""
import json
from pathlib import Path
import sqlite3
import unittest
from unittest.mock import patch

import task4_query as app


def plan(filters=None, action="list", group=None, sort="year", desc=False, limit=100):
    return {"action": action, "filters": filters or [], "group_by": group,
            "sort": sort, "descending": desc, "limit": limit, "clarification": None}


def condition(field, value, op="eq"):
    return {"field": field, "op": op, "value": value}


class QuerySemanticsTests(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(":memory:")
        self.db.row_factory = sqlite3.Row
        self.db.execute("ATTACH DATABASE ':memory:' AS public")
        self.db.executescript("""
        CREATE TABLE public.countries(country_code TEXT, country_name TEXT);
        INSERT INTO public.countries VALUES ('cn','China'),('us','USA'),('jp','Japan');
        CREATE TABLE public.movies(movieid INTEGER, title TEXT, country TEXT, year_released INTEGER, runtime INTEGER);
        INSERT INTO public.movies VALUES
          (1,'Early','cn',1930,90),(2,'Together','cn',2018,120),
          (3,'Long','us',2020,150),(4,'Animated','jp',2023,100),
          (5,'Unknown','us',NULL,NULL),(6,'Winter','us',2010,95),
          (7,'Literal%_','cn',2019,110),(8,'LiteralXX','cn',2019,110);
        CREATE TABLE public.people(peopleid INTEGER, display_name TEXT, first_name TEXT, surname TEXT);
        INSERT INTO public.people VALUES (5037,'You Ge',NULL,NULL),(16133,'Ge You',NULL,NULL),
          (4437,'Xiaogang Feng',NULL,NULL),(99,'Other',NULL,NULL);
        CREATE TABLE public.credits(movieid INTEGER,peopleid INTEGER,credited_as TEXT);
        INSERT INTO public.credits VALUES
          (1,5037,'A'),(1,4437,'D'),(2,16133,'A'),(2,4437,'D'),
          (3,5037,'D'),(3,4437,'A'),(4,99,'A');
        CREATE TABLE public.genres(genreid INTEGER,genre_name TEXT);
        INSERT INTO public.genres VALUES (3,'Animation'),(8,'Family'),(6,'Documentary');
        CREATE TABLE public.movie_genres(movieid INTEGER,genreid INTEGER);
        INSERT INTO public.movie_genres VALUES (4,3),(4,8),(2,8),(3,6),(6,6);
        CREATE TABLE public.alt_titles(movieid INTEGER,title TEXT);
        INSERT INTO public.alt_titles VALUES (6,'A Christmas Story'),(6,'Christmas Again');
        """)
        self.resolver = app.Resolver()
        for alias, code in [("中国", "cn"), ("美国", "us"), ("日本", "jp")]:
            self.resolver.add("country", alias, code)
        for alias, identifier in [("动画", 3), ("家庭", 8), ("纪录片", 6)]:
            self.resolver.add("genre", alias, identifier)
        self.resolver.add("person", "葛优", 5037)
        self.resolver.add("person", "葛优", 16133)
        self.resolver.add("person", "冯小刚", 4437)

    def tearDown(self):
        self.db.close()

    def run_query(self, query_plan):
        sql, params, _ = app.compile_plan(query_plan, self.resolver)
        return [dict(row) for row in self.db.execute(sql.replace("%s", "?"), params)]

    def test_earliest_chinese(self):
        rows = self.run_query(plan([condition("country", "中国")], limit=1))
        self.assertEqual([r["movieid"] for r in rows], [1])

    def test_actor_and_director_roles_and_both_ge_records(self):
        rows = self.run_query(plan([condition("actor", "葛优"), condition("director", "冯小刚")]))
        self.assertEqual([r["movieid"] for r in rows], [1, 2])

    def test_combined_year_country_runtime(self):
        rows = self.run_query(plan([condition("country", "中国"), condition("year", [2015, 2020], "between"),
                                    condition("runtime", 120, "gte")], sort="runtime", desc=True))
        self.assertEqual([r["movieid"] for r in rows], [2])

    def test_latest_excludes_null_from_top(self):
        rows = self.run_query(plan(sort="year", desc=True, limit=1))
        self.assertEqual(rows[0]["movieid"], 4)

    def test_two_genres_are_intersection(self):
        rows = self.run_query(plan([condition("genre", "动画"), condition("genre", "家庭")]))
        self.assertEqual([r["movieid"] for r in rows], [4])

    def test_in_is_union_within_one_filter(self):
        rows = self.run_query(plan([condition("country", ["美国", "日本"], "in")]))
        self.assertEqual({r["movieid"] for r in rows}, {3, 4, 5, 6})

    def test_alias_match_does_not_duplicate_movie(self):
        rows = self.run_query(plan([condition("title", "Christmas", "contains")]))
        self.assertEqual([r["movieid"] for r in rows], [6])

    def test_title_contains_literal_wildcards(self):
        rows = self.run_query(plan([condition("title", "%_", "contains")]))
        self.assertEqual([r["movieid"] for r in rows], [7])

    def test_total_count(self):
        rows = self.run_query(plan([condition("genre", "纪录片")], action="count", sort="count"))
        self.assertEqual(rows, [{"movie_count": 2}])

    def test_group_counts_do_not_multiply_multi_genre_movies(self):
        rows = self.run_query(plan([condition("genre", ["动画", "家庭"], "in")],
                                   action="group", group="country", sort="count", desc=True))
        self.assertEqual({r["label"]: r["movie_count"] for r in rows}, {"China": 1, "Japan": 1})

    def test_group_year_in_numeric_order(self):
        rows = self.run_query(plan([condition("year", [2010, 2020], "between")],
                                   action="group", group="year", sort="label"))
        self.assertEqual([r["label"] for r in rows], [2010, 2018, 2019, 2020])
        self.assertEqual(rows[2]["movie_count"], 2)

    def test_group_genre_and_actor_supported(self):
        rows = self.run_query(plan(action="group", group="genre", sort="count", desc=True))
        self.assertEqual({r["label"]: r["movie_count"] for r in rows},
                         {"Animation": 1, "Family": 2, "Documentary": 2})
        rows = self.run_query(plan(action="group", group="actor", sort="count", desc=True))
        self.assertEqual({r["label"]: r["movie_count"] for r in rows},
                         {"You Ge": 1, "Ge You": 1, "Xiaogang Feng": 1, "Other": 1})

    def test_title_is_bound_parameter_not_executable_sql(self):
        attack = "'; DROP TABLE public.movies; --"
        sql, params, _ = app.compile_plan(plan([condition("title", attack)]), self.resolver)
        self.assertNotIn(attack, sql)
        self.assertIn(attack, params)
        self.assertEqual(self.run_query(plan([condition("title", attack)])), [])
        self.assertEqual(self.db.execute("SELECT count(*) FROM public.movies").fetchone()[0], 8)

    def test_ambiguous_or_missing_people_require_confirmation(self):
        self.resolver.add("person", "同名", 1)
        self.resolver.add("person", "同名", 2)
        for name in ("同名", "不存在的人"):
            with self.assertRaises(app.QueryError):
                app.compile_plan(plan([condition("actor", name)]), self.resolver)

    def test_reject_model_sql_unknown_fields_and_malformed_types(self):
        invalid = [dict(plan(), sql="DELETE FROM movies"),
                   plan([condition("rating", 9)]), plan([condition("year", True)]),
                   plan([condition("year", [2020, 2010], "between")]),
                   dict(plan(), action=["list"]), dict(plan(), sort=[]),
                   plan([condition([], "x")]), dict(plan(), limit=1000)]
        for item in invalid:
            with self.subTest(item=item), self.assertRaises(app.QueryError):
                app.validate_plan(item)

    def test_clarification_never_generates_sql(self):
        item = dict(plan(), action="clarify", clarification="数据库没有票房字段。")
        with self.assertRaisesRegex(app.QueryError, "票房"):
            app.compile_plan(item, self.resolver)


class RequestBoundaryTests(unittest.TestCase):
    def test_no_api_key_or_password_in_system_prompt(self):
        self.assertNotIn("Authorization", app.SYSTEM_PROMPT)
        self.assertNotIn("DEEPSEEK_API_KEY", app.SYSTEM_PROMPT)

    def test_import_and_validation_have_no_network_side_effect(self):
        with patch.object(app, "build_opener") as network:
            app.validate_plan(plan())
            network.assert_not_called()

    def test_official_endpoint_only_and_redirects_disabled(self):
        self.assertEqual(app.ENDPOINT, "https://api.deepseek.com/chat/completions")
        self.assertIsNone(app.NoRedirect().redirect_request(None, None, 302, "", {}, "https://example.com"))

    def test_question_file_has_at_least_ten_and_teacher_examples(self):
        questions = json.loads((app.ROOT / "data/task4_questions.json").read_text(encoding="utf-8"))
        self.assertGreaterEqual(len(questions), 10)
        self.assertIn("中国最早的一部电影", questions)
        self.assertIn("葛优在冯小刚导演的哪些电影里出演过？", questions)


if __name__ == "__main__":
    unittest.main()
