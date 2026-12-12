# GitHub资料说明

本目录收录报告、SQL、Python程序、实验输入与结果、核验记录和截图。文件清单及SHA-256见[upload_manifest.json](upload_manifest.json)。本地文件不因上传整理而删除。

## 大文件恢复

两份向量CSV以`.csv.gz`无损压缩保存。克隆仓库后，在项目目录执行：

```powershell
python scripts/restore_github_data.py
```

程序校验压缩文件及恢复文件的SHA-256，恢复成历史SQL所需的原文件名；已有同内容文件会跳过，已有不同内容文件不会覆盖。不需要恢复时，可直接阅读报告、SQL和实验结果。

## 运行入口

- [report.md](report.md)：完整报告。
- [README.md](README.md)：现库查询、分阶段重建步骤及注意事项。
- [TASK4.md](TASK4.md)：自然语言查询配置及测试。
- [requirements.txt](requirements.txt)：实验环境中使用的Python依赖版本。任务4单独运行只需`psycopg[binary]`；数据库另需pgvector扩展。
- [data/baseline_filmdb.sql](data/baseline_filmdb.sql)：课程原始FilmDB输入，文件校验值与`baseline.json`一致。

原历史脚本保留当时的绝对路径和阶段检查。换电脑时须按README调整输入位置，不能在当前数据库无差别重跑所有迁移。部分`prepare_*.py`用于从Assignment 4原始档案重新整理输入；这些档案不在本目录，已整理的导入载荷和实验输入则随项目保存。

任务4已附本项目使用的TMDB人物姓名与别名子集`data/task4_person_aliases.sqlite`，优先读取该文件，无需复制Assignment 4完整档案。模型权重从报告中链接的上游仓库下载，版本见向量清单。

## 未上传的本地文件

- API密钥、`.env`和数据库密码。
- 模型权重、未完成下载、分块下载缓存、Python缓存和临时目录。
- 编辑备份、老师提供的Project 1案例。
- Letterboxd整份上游Parquet数据；来源链接及本项目的补充结果保留。

这些文件不影响查阅报告和已保存结果。`.env.example`只提供空配置项；实际使用API时自行填写本机密钥，不提交到仓库。
