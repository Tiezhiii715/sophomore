"""Verify the saved PostgreSQL test and preserve exact, unedited results."""
import csv,hashlib,json,math,sqlite3,unicodedata
from pathlib import Path
import numpy as np
ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/'data/validation_5_20261205'
TRAIN=ROOT/'data/weight_search_100_20261205'
TARGETS=[9271,9399,9611,10667,252]
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()

def normalized(text):
 return ''.join(c for c in unicodedata.normalize('NFKD',text).casefold() if c.isalnum())

def main():
 csv.field_size_limit(100_000_000)
 with (OUT/'sql_metadata.csv').open(encoding='utf-8',newline='') as f:
  metadata=json.loads(next(csv.DictReader(f))['metadata'])
 with (OUT/'sql_results.csv').open(encoding='utf-8',newline='') as f:rows=list(csv.DictReader(f))
 assert metadata['database']=='project2' and metadata['ranked_rows']==len(rows)==50
 assert metadata['weights']=={'synopsis':.73,'genres':.18,'directors':.09}
 assert metadata['actual_postgresql_query'] and metadata['public_data_unchanged']
 assert metadata['targets_not_used_in_training'] and not metadata['reference_lists_used_for_ranking']
 assert sha(TRAIN/'training_result.json')==metadata['frozen_training_result_sha256']
 config=json.loads((TRAIN/'frozen_config.json').read_text(encoding='utf-8'))
 assert not set(TARGETS)&set(config['training_queries'])
 with (ROOT/'data/similarity_trial_snapshot_20261204.csv').open(encoding='utf-8',newline='') as f:
  snapshot=json.loads(next(csv.DictReader(f))['snapshot'])
 movies=snapshot['movies'];ids=np.array([m['movieid'] for m in movies]);index={int(mid):i for i,mid in enumerate(ids)}
 vectors=np.load(ROOT/'data/similarity_trial_20261204/synopsis_vectors.npy',allow_pickle=False).astype(np.float64)
 vectors/=np.linalg.norm(vectors,axis=1)[:,None]
 genres=np.zeros((len(movies),19))
 for i,m in enumerate(movies):genres[i,np.array(m['genreids'])-1]=1
 genres/=np.linalg.norm(genres,axis=1)[:,None]
 directors=[set(d['peopleid'] for d in m['directors']) for m in movies]
 for row in rows:
  for key in ['query_no','target_movieid','target_year','rank_no','movieid','year_released']:row[key]=int(row[key])
  for key in ['similarity','synopsis_similarity','genre_similarity','director_similarity']:row[key]=float(row[key])
 maximum_error=0.;full_rankings={}
 for target in TARGETS:
  i=index[target];p=vectors@vectors[i];g=genres@genres[i]
  d=np.array([len(s&directors[i])/math.sqrt(len(s)*len(directors[i])) for s in directors])
  total=.73*p+.18*g+.09*d;total[i]=-np.inf
  order=np.lexsort((ids,-p,-total))[:10]
  group=sorted((r for r in rows if r['target_movieid']==target),key=lambda r:r['rank_no'])
  assert len(group)==len({r['movieid'] for r in group})==10
  assert [r['rank_no'] for r in group]==list(range(1,11))
  assert [r['movieid'] for r in group]==ids[order].tolist() and target not in ids[order]
  for r,j in zip(group,order):
   error=max(abs(r['similarity']-total[j]),abs(r['synopsis_similarity']-p[j]),abs(r['genre_similarity']-g[j]),abs(r['director_similarity']-d[j]))
   maximum_error=max(maximum_error,error)
   assert error<1e-6
  full_order=np.lexsort((ids,-p,-total))[:-1]
  full_rankings[target]={int(ids[j]):(rank,float(total[j])) for rank,j in enumerate(full_order,1)}
 # Use the frozen source catalog solely for original-language titles and reference lookup.
 source_path=ROOT.parent/'assignment4/data/source_research/tmdb_crawl/audit.sqlite'
 connection=sqlite3.connect(source_path.resolve().as_uri()+'?mode=ro',uri=True)
 tmdb_to_local={int(m['tmdb_id']):m['movieid'] for m in movies}
 source_rows=connection.execute('SELECT id,title,original_title,year FROM movies WHERE id IN ('+','.join('?' for _ in tmdb_to_local)+')',list(tmdb_to_local)).fetchall()
 connection.close()
 originals={tmdb_to_local[mid]:original for mid,title,original,year in source_rows}
 name_index={}
 for m in movies:
  all_names=[m['title'],originals.get(m['movieid'],'')]+(m['aliases'] or [])
  for name in all_names:
   if name:name_index.setdefault(normalized(name),set()).add(m['movieid'])
 aliases={
  '奇幻森林':['The Jungle Book'],'1998怪医杜立德':['Dr. Dolittle','Doctor Dolittle'],
  '尼斯湖水怪':['The Water Horse: Legend of the Deep'],'彼得的龙':["Pete's Dragon"],
  '海洋奇缘':['Moana'],'夏洛特的网':["Charlotte's Web"],'神奇动物在哪里':['Fantastic Beasts and Where to Find Them'],
  '特工绍特':['Salt'],'安娜':['Anna'],'极寒之城':['Atomic Blonde'],'红雀':['Red Sparrow'],
  '致命黑兰':['Colombiana'],'汉娜':['Hanna'],'薄荷':['Peppermint'],
  '亚瑟的圣诞':['Arthur Christmas'],'极地特快':['The Polar Express'],'守护者联盟':['Rise of the Guardians'],
  '圣诞发明家':['The Man Who Invented Christmas'],'老狗':['Old Dog'],
  '忠犬八公':["Hachi: A Dog's Tale",'Hachiko','Hachiko Monogatari'],
  '人生大事':['Lighting Up the Stars'],'大象席地而坐':['An Elephant Sitting Still'],'路过未来':['Walking Past the Future'],
  '食品公司':['Food, Inc.'],'我们每日的面包':['Our Daily Bread'],'玉米大亨':['King Corn'],
  '奶牛阴谋':['Cowspiracy: The Sustainability Secret','Cowspiracy']}
 versions={'奇幻森林':2016,'1998怪医杜立德':1998,'海洋奇缘':2016,'安娜':2019,
  '我们每日的面包':2005,'Klaus':2019,'红雀':2018,'薄荷':2018}
 references=json.loads((OUT/'user_references.json').read_text(encoding='utf-8'))
 resolution=[]
 for group in references['groups']:
  target=group['movieid']
  for label in group['references']:
   matches=set()
   for name in [label]+aliases.get(label,[]):matches.update(name_index.get(normalized(name),set()))
   if label=='纳尼亚传奇':
    matches.update(m['movieid'] for m in movies if normalized(m['title']).startswith('thechroniclesofnarnia'))
   if label in versions:matches={mid for mid in matches if movies[index[mid]]['year_released']==versions[label]}
   note='仅作片单重合对照，不是准确率或完整标准答案。'
   if label in ['忠犬八公','夏洛特的网','彼得的龙','纳尼亚传奇']:note+='未指定单一版本/系列，列出当前库匹配项。'
   if label in ['肥胖','抓住圣诞老人']:note+='译名对应的英文名或年份待确认，未擅自推定版本。'
   resolution.append({'target_movieid':target,'reference':label,
    'status':'在当前库确认到对应标题/版本' if matches else '未在当前库确认到对应记录',
    'matches':[{'movieid':mid,'title':movies[index[mid]]['title'],'year':movies[index[mid]]['year_released'],
      'rank':full_rankings[target][mid][0],'similarity':full_rankings[target][mid][1],
      'in_top10':full_rankings[target][mid][0]<=10} for mid in sorted(matches)],'note':note})
 # Save exact SQL output as well as a convenient UTF-8-BOM CSV for review.
 for row in rows:
  original=originals.get(row['movieid'],'') or ''
  row['original_title']=original
  row['display_title']=original if any('\u4e00'<=c<='\u9fff' for c in original) else row['title']
 (OUT/'results.json').write_text(json.dumps(rows,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
 (OUT/'metadata.json').write_text(json.dumps(metadata,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
 (OUT/'reference_lookup.json').write_text(json.dumps(resolution,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
 with (OUT/'五部电影_前十相似结果.csv').open('w',encoding='utf-8-sig',newline='') as f:
  w=csv.writer(f);w.writerow(['目标编号','目标电影','目标年份','排名','电影编号','电影','数据库片名','年份','总相似度','简介相似度','题材相似度','导演相似度','共同题材','共同导演'])
  for r in rows:w.writerow([r['target_movieid'],r['target_title'],r['target_year'],r['rank_no'],r['movieid'],r['display_title'],r['title'],r['year_released'],r['similarity'],r['synopsis_similarity'],r['genre_similarity'],r['director_similarity'],r['common_genres'],r['common_directors']])
 verification={k:v for k,v in metadata.items() if k not in ['targets','public_table_fingerprints']}
 verification.update({'sql_numpy_rankings_match':True,'max_score_error':maximum_error,
  'frozen_weights_unchanged':sha(TRAIN/'training_result.json')==metadata['frozen_training_result_sha256'],
  'reference_title_items':len(resolution),'reference_lists_complete_ground_truth':False})
 (OUT/'verification.json').write_text(json.dumps(verification,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
 lines=['五部电影独立测试结果（2026-12-05）','',
  '固定比例：简介73%，题材18%，导演9%；使用100部训练结束前已冻结的比例。',
  '执行位置：PostgreSQL project2，经DataGrip执行sql/32_validate_five_movies.sql。',
  f"数据库查询时间：{metadata['queried_at']}",
  '每个目标均从其余9950部电影中评分和排序，各返回10部，合计50条。',
  '五个目标均不在100部训练名单中；同分按简介分降序、movieid升序。',
  '原始表数据未改变；比例未调整；用户参考片单没有用于生成排序。',
  f"SQL与独立NumPy复算排名全部一致，最大分数误差{maximum_error:.10g}。",'',
  '初步观察：Dolittle首位为1998年的Dr. Dolittle；Ava前列为女特工/刺客作品；圣诞男孩包含极地特快。',
  '狗阵出现了若干只有宽泛社会剧情联系的作品；粮食的真相出现了非食品题材纪录片，内容相关性偏弱。',
  '这是实际测试结果，保留全部成功和不理想的项目；没有据此重调权重。',
  '参考电影由另一AI提供且名单不完整，不能用简单命中数称作准确率。未确认匹配不等于该电影不存在。','']
 for target in TARGETS:
  group=[r for r in rows if r['target_movieid']==target]
  lines += [f"【{target}：{group[0]['target_title']}（{group[0]['target_year']}）】",
   '排名 | 电影编号 | 电影 | 年份 | 总分 | 简介 | 题材 | 导演']
  for r in group:lines.append(f"{r['rank_no']:2d} | {r['movieid']} | {r['display_title']} | {r['year_released']} | {r['similarity']:.4f} | {r['synopsis_similarity']:.4f} | {r['genre_similarity']:.4f} | {r['director_similarity']:.4f}")
  lines+=['参考片单在库检索：']
  for ref in (x for x in resolution if x['target_movieid']==target):
   if ref['matches']:
    items='；'.join(f"{m['title']}({m['year']},id={m['movieid']})：第{m['rank']}名" for m in ref['matches'])
   else:items=ref['status']
   lines.append(' '+ref['reference']+' → '+items)
  lines.append('')
 (ROOT/'data/五部电影相似度测试_20261205.txt').write_text('\n'.join(lines)+'\n',encoding='utf-8')
 note_path=ROOT/'data/pending_report_notes.json';notes=json.loads(note_path.read_text(encoding='utf-8'))
 notes['validation_five_movies']={'status':'Five user-provided unseen queries executed in PostgreSQL and saved.',
  'target_movieids':TARGETS,'weights':metadata['weights'],'ranked_rows':50,
  'evidence':'data/validation_5_20261205/verification.json','results':'data/五部电影相似度测试_20261205.txt',
  'csv':'data/validation_5_20261205/五部电影_前十相似结果.csv','reference_lookup':'data/validation_5_20261205/reference_lookup.json',
  'retuned_on_validation':False,'observations':'Mixed results; poor semantic matches in Black Dog and We Feed the World.'}
 note_path.write_text(json.dumps(notes,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
 (TRAIN/'external_validation_status.json').write_text(json.dumps({'supplied_movieids':TARGETS,'queries_executed':5,
  'results':'data/validation_5_20261205/verification.json','weights_unchanged':True},ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
 assert sha(ROOT/'report.md')=='c8d9b32b9c8dfa95a426507af0b96fc5f837488e7db3d288bef21978d3102c3b'
 print(json.dumps(verification,ensure_ascii=False,indent=2))
 print('REFERENCE TOP10 OVERLAPS:',json.dumps([{'target':target,'hits':[x['reference'] for x in resolution if x['target_movieid']==target and any(m['in_top10'] for m in x['matches'])]} for target in TARGETS],ensure_ascii=False))

if __name__=='__main__':main()
