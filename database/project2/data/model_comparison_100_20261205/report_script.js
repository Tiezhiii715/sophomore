
(() => {
  'use strict';
  const data=JSON.parse(document.getElementById('comparison-data').textContent);
  const el=id=>document.getElementById(id);
  const S=data.summary, names={improved:'Jina提高',same:'不变',worsened:'Jina下降'};
  const known={969:'星际穿越',1037:'盗梦空间',7514:'寻梦环游记',1341:'火星救援',1325:'地心引力',962:'阿凡达',1216:'黑客帝国'};
  const title=m=>(known[m.movieid] ? known[m.movieid]+' / ' : '')+m.title;
  const number=x=>x.toFixed(4), percent=x=>(100*x).toFixed(2)+'%';
  const add=(parent,tag,text,className)=>{const n=document.createElement(tag);n.textContent=text;if(className)n.className=className;parent.appendChild(n);return n;};
  for(const [label,key,fmt] of [['NDCG@5 ↑','ndcg_at_5',number],['前三名较相关占比（参考分≥2）↑','precision_at_3_judged',percent],['不同等级候选的顺序一致率 ↑','pairwise_accuracy',percent]]){
    const tr=add(el('metrics'),'tr','');add(tr,'td',label);add(tr,'td',fmt(S.models.minilm[key]));add(tr,'td',fmt(S.models.jina[key]));
  }
  el('counts').textContent=`Jina排序提高 ${S.improved} 部 · 不变 ${S.same} 部 · 下降 ${S.worsened} 部。全库前十平均重合 ${S.mean_top10_overlap.toFixed(2)} 部，第一名相同 ${S.top1_same_count} 部。`;
  let visible=[],selected=data.results[0].target.movieid;
  const allInfo=new Map();
  for(const r of data.results){allInfo.set(r.target.movieid,r.target);for(const m of ['minilm','jina'])for(const f of r.models[m].top10)allInfo.set(f.movieid,f);}
  function candidateCell(tr,m,shared,judgments){
    const td=add(tr,'td','',shared?'shared':'');add(td,'div',title(m),'candidate');
    add(td,'div',`${m.year} · 编号 ${m.movieid}`,'meta');
    add(td,'div',m.genres.join(' / '),'meta');
    add(td,'div',`总分 ${number(m.similarity)} ｜ 简介 ${number(m.synopsis_similarity)} ｜ 题材 ${number(m.genre_similarity)} ｜ 导演 ${number(m.director_similarity)}`,'score');
    const j=judgments.get(m.movieid);add(td,'div',j?`原参考分 ${j.grade}/3：${j.reason}`:'原参考集未评分','tag');
    const det=add(td,'details','');add(det,'summary','展开简介与导演');add(det,'p',m.synopsis);add(det,'p','导演：'+m.directors.join(' / '));
  }
  function render(){
    const r=visible.find(r=>r.target.movieid===selected);const position=visible.indexOf(r);
    el('previous').disabled=position<=0;el('next').disabled=position<0||position>=visible.length-1;
    el('state').textContent=r?`当前 ${position+1}/${visible.length} · 原清单第 ${r.query_no}/100 部 · ${names[r.status]}`:'没有符合条件的电影';
    el('recommendations').replaceChildren();el('judgments').replaceChildren();
    if(!r){el('target-title').textContent='';el('target-meta').textContent='';el('target-synopsis').textContent='';el('selected-metrics').textContent='';return;}
    const t=r.target;el('target-title').textContent=title(t)+` (${t.year})`;
    el('target-meta').textContent=`编号 ${t.movieid} ｜ 题材：${t.genres.join(' / ')} ｜ 导演：${t.directors.join(' / ')}`;
    el('target-synopsis').textContent=t.synopsis;
    el('selected-metrics').textContent=`原6候选NDCG@5：MiniLM ${number(r.models.minilm.ndcg_at_5)} ｜ Jina ${number(r.models.jina.ndcg_at_5)} ｜ 变化 ${r.ndcg_delta>=0?'+':''}${number(r.ndcg_delta)}。全库前十重合 ${r.top10_overlap}/10。`;
    el('selected-metrics').className='two-stats stats '+(r.status==='improved'?'good':r.status==='worsened'?'bad':'');
    const left=r.models.minilm.top10,right=r.models.jina.top10;
    const a=new Set(left.map(m=>m.movieid)),b=new Set(right.map(m=>m.movieid)),j=new Map(r.judgments.map(v=>[v.movieid,v]));
    for(let i=0;i<10;i++){const tr=add(el('recommendations'),'tr','');add(tr,'td',String(i+1));candidateCell(tr,left[i],b.has(left[i].movieid),j);candidateCell(tr,right[i],a.has(right[i].movieid),j);}
    for(const v of r.judgments){const tr=add(el('judgments'),'tr','');add(tr,'td',title(v)+` (${v.year}; #${v.movieid}) · ${v.grade}/3`);add(tr,'td',String(v.minilm_rank));add(tr,'td',String(v.jina_rank));add(tr,'td',v.reason);}
    el('target').value=String(selected);
  }
  function filter(){const query=el('search').value.trim().toLowerCase(),kind=el('filter').value;visible=data.results.filter(r=>(kind==='all'||r.status===kind)&&(`${title(r.target)} ${r.target.movieid}`.toLowerCase().includes(query)));if(!visible.some(r=>r.target.movieid===selected))selected=visible[0]?.target.movieid;el('target').replaceChildren();for(const r of visible){const option=add(el('target'),'option',`${String(r.query_no).padStart(3,'0')} · ${title(r.target)} (${r.target.year})`);option.value=String(r.target.movieid);}render();}
  el('search').addEventListener('input',filter);el('filter').addEventListener('change',filter);el('target').addEventListener('change',()=>{selected=Number(el('target').value);render();});
  el('previous').addEventListener('click',()=>{const i=visible.findIndex(r=>r.target.movieid===selected);if(i>0){selected=visible[i-1].target.movieid;render();}});
  el('next').addEventListener('click',()=>{const i=visible.findIndex(r=>r.target.movieid===selected);if(i>=0&&i<visible.length-1){selected=visible[i+1].target.movieid;render();}});
  filter();
})();
