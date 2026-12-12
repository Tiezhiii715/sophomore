# 第四部分：自然语言查询

当前：20项离线检查通过；2026-12-11又完成10题真实DeepSeek API → PostgreSQL交互查询，均成功执行并返回非空结果。实际问题包含教师两个指定例题，覆盖全部要求类别；这只是所选样例的验证，不代表任意中文查询均正确。

本轮证据：[原始记录](data/task4_runs/20261211_141916_658923/results.json)、[逐题SQL与完整结果](data/task4_runs/20261211_141916_658923/query_results.md)、[记录核验](data/task4_runs/20261211_141916_658923/verification_summary.json)。在本地对保存的计划重新编译，10题SQL和参数均与原记录一致，没有额外调用API或重跑数据库。

中文问题 → DeepSeek 输出结构化查询计划 → 程序校验并生成参数化 SQL → 本地 PostgreSQL 只读执行 → 显示 SQL、参数和结果。

模型负责理解自然语言，不让用户输入表结构。表结构、角色含义、可支持的筛选与统计范围预先写在系统提示中。SQL 编译器只接受允许的字段、操作和排序。它不是用关键词 if 猜用户意图，也不直接执行模型任意返回的 SQL。

## 密钥与启动

GitHub副本已附项目所需的人物别名子集`data/task4_person_aliases.sqlite`。程序优先读取它；不存在时才尝试本机Assignment 4原档案。

若没有原电脑的虚拟环境，可在项目目录运行`python -m pip install "psycopg[binary]==3.3.9"`，然后运行`python scripts/task4_query.py --save`。

在本机 `.env` 中设置 `DEEPSEEK_API_KEY=你的密钥`。不要把 `.env` 放进提交包、截图或报告。`.gitignore` 只能防止 Git 意外提交，不能防止手动复制或打包。完整密钥会由程序作为认证信息发送给 DeepSeek 官方接口，不会出现在模型提示或结果文件中。

在 PowerShell 中运行：

```powershell
Set-Location E:\chatgpt\database
& .\assignment4\.venv\Scripts\python.exe .\project2\scripts\task4_query.py --save
```

填写 DataGrip 对应的数据库用户名、密码；密码输入不显示，也不写入文件。固定连接 `project2` 数据库。主机默认 localhost，端口默认5432，可通过 `--db-host` / `--db-port` 修改。

连接成功之后再输入中文问题。每个问题只调用一次 API；键入 `q` 退出。只保存密钥、启动程序或连接数据库，不会调用 API。无自动重试、后台任务、定时器或开机启动。查询超时限制10秒；数据库连接默认只读，SQL 仅由固定的 SELECT 编译器产生。

第一次先测试 `中国最早的一部电影`。不要一开始就批量运行。

## 测试与证据

预备题目文件为 [data/task4_questions.json](data/task4_questions.json)，包含12个问题；本轮实际按交互顺序执行其中10题，没有执行沈腾出演查询和Christmas片名查询。实际测试范围以原始运行记录为准，不将12道预备题全部记为已测试。空结果也应记录，不能称作已回答的成功案例。

只复查这次保存的SQL、无需再次调用API时，可在现库执行 [86_task4_verified_queries.sql](sql/86_task4_verified_queries.sql)。脚本仅查询，并包在只读事务中；内容从原始绑定参数转义生成，没有伪造新结果。本轮总用量7511 tokens（输入6995，输出516）。8351号电影时长444分钟仍待来源核查；2018/2019年收录偏少作为样本分布局限保留，未修改数据。

确认单题运行成功后，手动运行批量测试：

```powershell
& .\assignment4\.venv\Scripts\python.exe .\project2\scripts\task4_query.py --batch .\project2\data\task4_questions.json --save
```

程序先列出全部问题，输入 `RUN` 后才开始12次调用。HTTP 错误会显示安全的状态说明，不输出可能含认证信息的请求对象或完整错误响应。`--save` 把问题、结构化计划、实体编号、参数化 SQL、结果和 API 用量保存到 `data/task4_runs/`，不保存凭证。

离线检查（不读取密钥、不调用 API、不连接实际数据库）：

```powershell
& .\assignment4\.venv\Scripts\python.exe -m unittest discover -s .\project2\scripts -p test_task4_query.py -v
```

## 名称与局限

- 国家采用库内主要国家字段；“中国”默认 cn，不自动扩展港澳台。
- 题材映射到实际 genres 表；多题材筛选用 EXISTS，统计 COUNT(DISTINCT movieid)，防止连接放大计数。
- 人物先精确匹配库内主名/别名，再利用本地已采集 TMDB 人物别名与外部编号映射；不把整个数据集上传给模型。找不到或存在歧义时要求确认，不凭模糊姓名猜人。
- 原始数据里葛优有两条已核实记录（5037、16133），教师示例检索兼顾两条；不因此修改或删除原人物记录。冯小刚中文名映射到已核实编号4437。
- “最早”仅指当前数据库已收录电影；未知时长不参与时长条件，排序将 NULL 放在最后。
- 目前支持条件交集，以及同一字段 in 列表的任选；复杂跨字段 OR、否定人物、推荐、相似度和写操作返回需澄清。无评分、票房等字段，不能回答这些问题。
- 这是两阶段生成 SQL：模型生成查询计划，程序确定性编译成 SQL。计划合法不代表语义一定正确，真实测试仍需人工核对。

外部依赖：DeepSeek 官方 API（按用量计费），现有虚拟环境中的 psycopg；本地 TMDB 采集档案用于人物别名。程序与说明由 AI 协助编写。
