# Project 2：运行与重建说明

[在线报告](https://github.com/Tiezhiii715/sophomore/blob/main/database/project2/report.md) · [GitHub资料说明与大文件恢复](GITHUB_FILES.md)

仓库包含报告、代码、实验输入、结果和截图。两份较大的向量CSV压缩为`.csv.gz`，按资料说明恢复后再运行相关历史SQL。Python依赖见[requirements.txt](requirements.txt)。

本文件保存详细运行说明、历史重建入口与提交检查；报告正文只保留主要复现操作。讨论约定与修改历史另存于[报告协作记录](REPORT_NOTES.md)，不纳入最终报告。实验环境和外部依赖见[报告](report.md)第1、8部分。

## 使用范围

本地项目位于 `E:\chatgpt\database`，工作数据库为 `project2`。下文的“当前库”指已完成数据导入、向量补齐和函数部署的工作库；若使用另一台电脑，应先准备相应数据库及配套数据，不能只创建同名空库就直接执行查询。

这份说明保留各阶段重建入口，不是可以对现库一键重放全部历史脚本的安装器。历史脚本带有各阶段计数、文件校验值和状态要求，完整重建还需对应输入文件。自然语言查询的独立启动步骤见[TASK4.md](TASK4.md)。

## 当前库查询与分阶段重建入口

**当前工作库直接查询，不重跑初始化。** 相似电影示例见 [39_query_similar_movies.sql](sql/39_query_similar_movies.sql)；用户推荐和解释见 [48_query_aspect_recommendations.sql](sql/48_query_aspect_recommendations.sql)。当前设置分别保存在 [任务2配置](data/task2_active_similarity_settings.json)、[任务3配置](data/task3_active_recommendation_settings.json)。

```sql
-- 当前库复现：一个相似电影查询、两种用户画像的推荐。
SELECT * FROM p2_similarity_trial20261204.similar_movies(969,10);
SELECT * FROM p2_similarity_trial20261204.recommend_movies(11,10,100);
SELECT * FROM p2_similarity_trial20261204.recommend_movies(14,10,100);
```

11号比例对照冻结于9,966部目录；danse结果来自补片后的9,971部目录。当前重查使用最新目录，不能要求所有历史快照逐项不变。

从空库重建时，需同时保留数据文件、模型版本和各阶段脚本；迁移脚本包含数据库名、输入文件校验值及状态检查，不应在现库把全部SQL再次顺序执行。

1. 创建独立空库 `project2`，导入课程原始SQL，再执行 [00_verify_baseline.sql](sql/00_verify_baseline.sql)。原始输入已附为 [baseline_filmdb.sql](data/baseline_filmdb.sql)，原文件位置和校验值见 [baseline.json](baseline.json)。
2. 按阶段执行 [03 导入新增片](sql/03_import_tmdb_1500.sql) → [06 复用旧片资料并调整结构](sql/06_adjust_and_reuse_ass4.sql) → [10 排除未确认旧片](sql/10_exclude_unresolved_753.sql) → [13 建立反馈表](sql/13_create_movie_feedback.sql) → [18 补齐旧片题材和演职员](sql/18_enrich_old_movies.sql) → [20 补充纪录片出镜人员](sql/20_add_documentary_cast.sql) → [24 人员身份归一](sql/24_merge_duplicate_people.sql)。保留对应输入载荷和备份，不用后期计数去核验初始阶段。
3. 使用保存的特征文件，执行 [28 建立原向量计算模式](sql/28_run_similarity_trial.sql) → [35 加入Jina向量](sql/35_import_jina_vectors.sql) → [38 采用最终默认设置](sql/38_adopt_jina_default.sql)。若重新生成向量，参考 [MiniLM编码脚本](scripts/prepare_similarity_trial.py) 和 [Jina编码脚本](scripts/prepare_jina_vectors.py)，保持电影顺序、简介校验值、前缀、归一化方式及固定模型版本一致。
4. 对照模型时沿用原100部和600条冻结参考分，见 [对照复算脚本](scripts/compare_embedding_models_100.py)、[数据库全库对照](sql/37_compare_embedding_models_100.sql)；比例搜索见 [Jina调参脚本](scripts/tune_jina_weights_100.py)。原实验输出已冻结，重做实验应另设输出目录，避免覆盖历史证据。
5. 任务3先建立反馈与方面约束，再安装独立正负贡献函数，最后应用Drama移除与题材0.1；主要DDL及迁移链接见[报告](report.md)4.7节。用户画像分别见 [11号](data/task3_user11_survey_20261206/current_profile.json)、[mcr](data/task3_mcr_20261206/confirmed_input.json)、[yjx](data/task3_yjx_additional_20261206/current_profile.json)、[danse](data/task3_danse_20261210/current_profile.json)。补片按各批次计划和对应向量执行，目录清单记录20部增量；[84补片及danse偏好](sql/84_add_danse_movies_and_preferences.sql) 和 [85推荐查询](sql/85_recommend_danse.sql) 展示最后一轮完整输入与结果导出。
6. 重放历史迁移时需处于对应阶段，不能对现库把所有编号SQL重新顺序运行；例如部分脚本检查当时电影数或反馈条数。SQL核验后，用 [独立复算脚本](scripts/verify_yjx_recommendations.py) 指定该轮目录、`--exclude-drama --genre-multiplier 0.1` 和对应片库数量；danse使用`--catalog-size 9971`。固定试验结果、参与者评分和后续新增反馈分开保存，不为改善指标改写旧参考分。
7. 任务4无需迁移表。按[运行说明](TASK4.md)在本机配置自己的API密钥，再手动运行`assignment4/.venv/Scripts/python.exe project2/scripts/task4_query.py --save`，交互填写数据库用户名和密码。输入问题才调用API，输入`q`正常退出后保存记录。本次10题可使用[已验证SQL](sql/86_task4_verified_queries.sql)直接只读复查，不消耗API额度；检验模型解析则需重新调用API，结果可能随模型服务更新而变化。

## 相似度特征与查询细节

`p2_similarity_trial20261204.features`以`movieid`为主键，保存简介校验值`synopsis_sha256`、旧向量`embedding vector(384)`、新向量`embedding_jina vector(768)`、题材数组`genreids`和导演数组`directorids`。向量来自简介，数组来自关联表，均可重建；业务数据仍以`movies`、`movie_genres`、`credits`为准。

基础9,951部完成Jina编码、维度及归一化核验，简介未截断，旧向量保留。后续20部沿用相同版本、前缀及归一化，当前两套向量均有9,971条。固定版本为`a75863a1a1ada69eda80f20ae26b5f40b4a823bc`，文件见[向量清单](data/jina_vectors_20261205/manifest.json)、[增量目录](data/catalog_feature_extensions.json)。

给定电影编号，SQL比较全库其他电影，不限于6个参考候选：

```sql
SELECT *
FROM p2_similarity_trial20261204.similar_movies(969, 10);
```

函数排除目标自身，计算其余9,970部的分项及总分，按总分降序、简介分降序、`movieid`升序取前10，返回分项、共同题材和导演。结果不重复、不含自身；目标不存在则返回空集，无共同题材或导演则对应项为0。新片需先补特征，缺失简介不能用全零向量替代。

查询使用全库精确扫描，不使用近似索引召回。旧函数保留为`similar_movies_minilm_80_17_3`，示例见[39_query_similar_movies.sql](sql/39_query_similar_movies.sql)。

## 提交前检查

- [ ] `report.pdf` 包含数据库设计、相似度、推荐方法、实际结果、局限和复现步骤。
- [ ] 配套 SQL、程序、依赖和必要数据材料已整理，报告中的相对链接有效。
- [x] 选做已包含10个实际问题、对应SQL、数据库结果和两张代表性截图。
- [x] AI辅助与外部依赖声明已写入报告；提交前核对配套文件一致。
- [ ] 按课程平台要求分别提交文件，不压成一个总压缩包。
- [x] 协作记录和工作进度已从报告正文移到独立笔记。
- [ ] 填写作者姓名／学号，检查最终PDF的分页、表格、ER图和截图。

- [ ] 提交包中不包含 `.env`、API Key、数据库密码或其他本机凭证。
