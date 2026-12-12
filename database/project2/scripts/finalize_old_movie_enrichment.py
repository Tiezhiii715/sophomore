import collections,csv,hashlib,json
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
DATA=ROOT/'data'
csv.field_size_limit(100_000_000)
with (DATA/'complete_enrichment_verification_20261204.csv').open(encoding='utf-8',newline='') as f:
    result=json.loads(next(csv.DictReader(f))['verification'])
assert result['movies']==result['movies_with_genres']==result['movies_with_directors']==9951
assert result['movies_with_cast']==9949 and result['old_movies_with_cast']==8449
assert result['new_movies']==1500 and result['old_movies']==8451
assert result['people']==22554 and result['credits']==55706 and result['genre_links']==23835
assert result['created_people']==1541 and result['new_credits']==2163
assert result['original_existing_people_preserved'] and result['original_existing_credits_preserved']
assert result['movie_rows_unchanged'] and result['new_film_credits_unchanged']
assert result['orphan_credit_movies']==result['orphan_credit_people']==0
assert [r['movieid'] for r in result['cast_exceptions']]==[2498,2601]
(DATA/'complete_enrichment_verification_20261204.json').write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
p=json.loads((DATA/'old_movie_enrichment_payload.json').read_text(encoding='utf-8'))
roles=collections.Counter(r['credited_as'] for r in p['credits']); roles['A']+=3
notes=f'''旧电影题材及演职员补充结果（2026-12-04）

已经实际提交到project2，并保存数据库数据备份：p2_before_enrich20261204。
电影总数保持9951，其中旧8451、新增1500；所有电影行（含简介、片长）、原有人员、原有演职员关联均保留。没有合并人员，没有删除电影或人员。

当前覆盖：
题材：9951部，包含全部8451部旧电影。旧片题材8405部来自原TMDB快照、1部来自已下载Letterboxd数据、45部由公开资料核验补充；逐条链接及标签映射见old_movie_web_supplements.json及old_movie_enrichment_payload.json。
导演：9951部，旧片缺导演的816部已补。
演员/出镜人物：9949部，旧片缺演员关联由277部降到2部。
剩余两部：movieid=2498，The Wizard of Oz（1933，动画短片）；movieid=2601，Begone Dull Care（1949，抽象动画）。当前来源未提供可靠演员名单，不虚构人物记录。后者的爵士乐演奏者没有被自动当作演员。
纪录片Heroin(e)的三位出镜人物已依据制作方及IMDb登记，人员外部编号分别是Jan Rader/nm9611089、Patricia Keller/nm9484112、Necia Freeman/nm9484110；credited_as=A在此表示出镜参与，不表示职业演员。

本次增加：
电影题材关联19868条，总计23835条。
演职员关联2163条（导演{roles['D']}条、演员/出镜人物{roles['A']}条），总计55706条。
复用已有人员400条、新建来源人员记录1541条，人员总计22554。
人物外部编号：TMDB 7969条、IMDb 1752条，总计9721条；未给没有TMDB人物编号的纪录片出镜者虚构TMDB编号。
原有电影外部编号不变：TMDB 9951条、IMDb 9942条。

人员身份规则与未完成事项：
原导入复用了1611人，另外建立4524条记录；原规则要求规范姓名/别名与同片同角色证据，覆盖有限，不等于完整人员去重。之前未充分说明这一点。
本次先按已有TMDB人物编号复用，再参考姓名/别名、出生年份、共同作品和角色；对原库出生年份/性别冲突保留证据，不静默覆盖原属性。已能区分的同名不同人保留独立记录，如导演与演员同名但IMDb身份不同。
同名筛查的169组不等于169个重复人物；扩大到别名、出生年份及作品证据后，得到188条原有映射复核候选，其中183条有单一替代记录、5条有多个替代记录。它们尚未执行合并，也不能未经核验全部当成重复。见person_identity_review_20261204.json及人员身份复核清单_20261204.txt。
另有7条来源演员关联因缺少人物资料或身份仍不明确而暂缓；这些电影已登记其他演员，电影层面的演员覆盖仅剩上述2部例外。名单在old_movie_enrichment_payload.json的deferred_credits中。

merge_people说明：
原始filmdb(1).sql自带的5行辅助表，仅id、should_be_id两列，没有主外键，不是本次新增的人员去重结果。
实际数据如9822=Sam Mendes、9823=Luis Mendez，两者不能仅按这张表直接合并。该表本次未修改。

复现补充步骤：17_export_people_for_enrichment.sql → prepare_old_movie_enrichment.py（依赖已下载资料及网页核验清单）→ build_enrichment_sql.py → 18_enrich_old_movies.sql → 19_verify_old_movie_enrichment.sql → 20_add_documentary_cast.sql → 21_verify_complete_enrichment.sql。
18、20为带状态守卫的一次性补充事务，防止在不同数据状态下误重跑；原数据快照保留在备份schema，两个核验SQL可用于当前结果核验（另选输出路径避免覆盖文件报错）。
报告正文按用户约定继续等待统一修改。当前验证证据：complete_enrichment_verification_20261204.json；早先current_tables_audit_20261204.json是补充前的历史审计。
'''
(DATA/'旧电影资料补充结果_20261204.txt').write_text(notes,encoding='utf-8')
review=['人员身份复核清单（候选，不是自动合并授权）','原同名筛查169组；以下188项按外部身份及别名、出生年份、作品证据产生，统计口径不同。','本次未合并任何原有人员。','']
for x in p['existing_duplicate_candidates']:
    review.append(f"TMDB={x['tmdb_id']}，来源姓名={x['source_name']}，来源出生年={x['source_born']}，当前peopleid={x['mapped_peopleid']}")
    for a in x['alternatives']:
        review.append(f"  候选peopleid={a['peopleid']}，姓名={a['name']}，出生年={a['born']}，出生年一致={a['birth_agrees']}，同片同角色证据={a['shared_movie_role_evidence']}")
(DATA/'人员身份复核清单_20261204.txt').write_text('\n'.join(review)+'\n',encoding='utf-8')
path=DATA/'pending_report_notes.json'; n=json.loads(path.read_text(encoding='utf-8'))
n['verified_changes'].update({'old_movies_with_genres':8451,'old_movies_with_directors':8451,'old_movies_with_cast':8449,
    'current_total_people':22554,'current_total_credits':55706,'current_movie_genre_links':23835})
n['current_state_evidence']='data/complete_enrichment_verification_20261204.json'
n['backups']=list(dict.fromkeys(n['backups']+['p2_before_enrich20261204']))
n['old_movie_enrichment']={'executed':True,'evidence':n['current_state_evidence'],
    'notes':'data/旧电影资料补充结果_20261204.txt','remaining_cast_movies':[2498,2601],
    'existing_person_identity_review_cases':188,'existing_person_merges_performed':0,
    'review_list':'data/人员身份复核清单_20261204.txt'}
path.write_text(json.dumps(n,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
old_checklist=DATA/'当前数据库检查清单_20261204.txt'
old_text=old_checklist.read_text(encoding='utf-8')
notice='【后续状态更新】本清单是2026-12-04补充前审计。之后已完成旧片题材、导演及可确认出镜人物补充；当前结果见“旧电影资料补充结果_20261204.txt”和complete_enrichment_verification_20261204.json。以下历史缺失数量不代表当前状态。\n\n'
if not old_text.startswith('【后续状态更新】'): old_checklist.write_text(notice+old_text,encoding='utf-8')
assert hashlib.sha256((ROOT/'report.md').read_bytes()).hexdigest()=='c8d9b32b9c8dfa95a426507af0b96fc5f837488e7db3d288bef21978d3102c3b'
print(json.dumps({'verified':True,'movies':result['movies'],'with_genres':9951,'with_directors':9951,'with_cast':9949,'roles_inserted':dict(roles),'report_unchanged':True}))
