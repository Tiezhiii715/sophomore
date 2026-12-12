const fs = require('node:fs/promises');
const assert = require('node:assert/strict');
const { createRequire } = require('node:module');
const bundle = createRequire('C:/Program Files/WindowsApps/OpenAI.CodexPrimaryRuntime.v26-1204-27-0_26.1204.27.0_x64__3k8sg7r9htsxt/dependencies/node/node_modules/playwright/package.json');
const { chromium } = bundle('playwright');

(async () => {
  const browser = await chromium.launch({headless:true,channel:'msedge'});
  try {
    const page = await browser.newPage({viewport:{width:1400,height:1000}});
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    await page.goto('file:///E:/chatgpt/database/project2/data/MiniLM_Jina_100部并排对照_20261205.html');
    assert.equal(await page.locator('#target option').count(),100);
    assert.equal(await page.locator('#recommendations tr').count(),10);
    assert.equal(await page.locator('#recommendations td').count(),30);
    assert.equal(await page.locator('#judgments tr').count(),6);
    await page.locator('#search').fill('Coco');
    assert.equal(await page.locator('#target option').count(),1);
    assert.match(await page.locator('#target-title').innerText(),/Coco/);
    await page.locator('#filter').selectOption('worsened');
    assert.equal(await page.locator('#target option').count(),0);
    assert.match(await page.locator('#state').innerText(),/没有符合条件/);
    await page.locator('#search').fill('');
    assert.equal(await page.locator('#target option').count(),30);
    await page.locator('#filter').selectOption('improved');
    assert.equal(await page.locator('#target option').count(),53);
    await page.locator('#filter').selectOption('same');
    assert.equal(await page.locator('#target option').count(),17);
    await page.locator('#filter').selectOption('all');
    await page.locator('#target').selectOption('7514');
    assert.match(await page.locator('#target-title').innerText(),/寻梦环游记/);
    await page.locator('#next').click();
    assert.equal(await page.locator('#target').inputValue(),'10642');
    await page.locator('#previous').click();
    assert.equal(await page.locator('#target').inputValue(),'7514');
    await page.locator('#recommendations details summary').first().click();
    assert.equal(await page.locator('#recommendations details').first().getAttribute('open'),'');
    await page.screenshot({path:'E:/chatgpt/database/project2/evidence/08_model_comparison_100_20261205.png'});
    await page.setViewportSize({width:320,height:900});
    assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true);
    assert.deepEqual(errors,[]);
    const verification = {browser:'headless Microsoft Edge',query_options:100,top10_rows:10,
      filters:{improved:53,same:17,worsened:30},search_passed:true,
      previous_next_passed:true,details_expand_passed:true,mobile_320_no_page_overflow:true,
      page_errors:errors};
    await fs.writeFile('E:/chatgpt/database/project2/data/model_comparison_100_20261205/report_ui_verification.json',JSON.stringify(verification,null,2)+'\n');
    console.log(JSON.stringify(verification));
  } finally { await browser.close(); }
})().catch(error=>{console.error(error);process.exitCode=1;});
