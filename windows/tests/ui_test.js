// 介面自動測試：在真的視窗裡（Windows 的打包版，或開發時的瀏覽器）照使用者的操作順序走一遍。
// 只能在全新的資料夾上跑（會建立測試用的圖和專案）。結果放在 window.uiTest。
(async () => {
  const T = (window.uiTest = { done: false, results: [], errors: [], shot: null }), wait = ms => new Promise(r => setTimeout(r, ms));
  const [l, c, p] = await Promise.all(['/lib.js', '/core.js', '/project.js'].map(x => import(x))), S = c.S;
  window.addEventListener('error', e => T.errors.push(e.message));
  window.addEventListener('unhandledrejection', e => T.errors.push(String(e.reason && e.reason.stack || e.reason)));
  const err0 = console.error; console.error = (...a) => { T.errors.push(a.map(x => (x && x.stack) || String(x)).join(' ')); err0(...a); };
  const until = async (f, ms = 20000, what = '') => { const t = Date.now(); for (;;) { const v = await f(); if (v) return v; if (Date.now() - t > ms) throw new Error('等太久：' + (what || f.toString().slice(0, 120))); await wait(40); } };
  const idle = async () => { await wait(350); await until(() => S.busy === 0, 60000, '畫圖'); await wait(60); };
  const ok = (v, m) => { if (!v) throw new Error(m); }, $ = q => document.querySelector(q), $$ = q => [...document.querySelectorAll(q)];
  const byText = (q, t) => $$(q).find(x => x.textContent.trim() === t || x.title === t);
  const click = el => { ok(el, '找不到要按的東西'); el.click(); };
  const mouse = (el, type, x, y) => el.dispatchEvent(new PointerEvent(type, { bubbles: true, cancelable: true, clientX: x, clientY: y, button: 0, buttons: type === 'pointerup' ? 0 : 1, pointerId: 7, isPrimary: true }));
  const dragOn = async (el, a, b) => { mouse(el, 'pointerdown', ...a); for (let i = 1; i <= 6; i++) { mouse(el, 'pointermove', a[0] + (b[0] - a[0]) * i / 6, a[1] + (b[1] - a[1]) * i / 6); await wait(16); } mouse(el, 'pointerup', ...b); };
  const hitAt = h => { const r = $('.paper img').getBoundingClientRect(); return [r.left + (h.rect[0] + h.rect[2]) / 2 * r.width, r.top + (h.rect[1] + h.rect[3]) / 2 * r.height]; };
  const tap = async h => { const q = hitAt(h); mouse($('.paper'), 'pointerdown', ...q); mouse($('.paper'), 'pointerup', ...q); return until(() => $('.hud'), 3000, '小卡：' + h.id); };
  const type = async (el, t) => { el.focus(); getSelection().selectAllChildren(el); for (const ch of t) el.dispatchEvent(new InputEvent('beforeinput', { inputType: 'insertText', data: ch, bubbles: true, cancelable: true })); await wait(50); };
  const setInput = async (el, v) => { el.focus(); el.value = v; el.dispatchEvent(new InputEvent('input', { bubbles: true })); await wait(20); el.blur(); await wait(20); };
  const nd = async id => { c.newDoc(S.specs.find(s => s.id === id)); await idle(); ok(!S.renderError, S.renderError); };
  const step = async (name, f) => { const t = Date.now(); try { const note = await f(); ok(!$('.crash'), '畫面壞掉：' + ($('.crash') || {}).textContent); T.results.push([name, true, note || '', Date.now() - t]); } catch (e) { T.results.push([name, false, e.message, Date.now() - t]); $$('.hud').length && window.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape' })); } };
  const shot = async name => { T.shot = name; await until(() => T.shot === null, window.uiTestShots ? 20000 : 1, '截圖').catch(() => { T.shot = null; }); };

  await until(() => S.ready, 90000, '啟動').catch(e => { throw new Error(e.message + ' ' + S.bootError + ' ' + document.body.innerText.slice(0, 400)); });
  ok(!S.docs.length && !S.projects.length, '要在全新的資料夾上跑');

  const part = window.uiTestPart;                      // templates＝只測每種範本；ui＝其他操作；沒指定＝全部
  if (part !== 'ui') for (const s of S.specs) await step('範本 ' + s.id, async () => {
    await nd(s.id);
    ok(S.hits.length > 0 && S.preview.w > 100, '沒有畫出來');
    ok($$('.panel section').length >= 3, '設定面板沒有出來');
    if (window.uiTestShots) await shot('template-' + s.id);
    // 每一個切換、下拉都換一次，圖要照樣畫得出來
    let n = 0;
    for (const o of S.specs.find(x => x.id === s.id).options) {
      const v = c.optOr(o.key), keep = S.doc.options[o.key];
      let to;
      if (o.kind === 'toggle') to = v !== true; else if (o.kind === 'choice' && o.choices.length > 1) to = (o.choices.find(x => x[0] !== c.choice(o.key)) || [])[0]; else continue;
      if (!c.visibleOptions([o]).length) continue;
      c.setOption(o.key, to); await idle(); n++;
      ok(!S.renderError, `${o.key} → ${to}：${S.renderError}`);
      c.setOption(o.key, keep === undefined ? null : keep);
    }
    await idle();
    return `${S.sizeText}，換了 ${n} 個設定`;
  });

  if (part === 'templates') { console.error = err0; T.done = true; return; }
  await step('表格改數字，圖跟著變', async () => {
    await nd('line');
    const u = S.preview.url, el = $('.table input.cell[data-r="1"]:not([data-c="0"])') || $$('.table input.cell')[4];
    await setInput(el, '20'); await until(() => S.preview.url !== u, 10000, '新的圖');
    ok(JSON.stringify(S.doc.tables).includes('"20"'), '沒有寫進表格');
  });
  await step('點圖上的軸標題，直接改字', async () => {
    await tap(S.hits.find(h => h.kind === 'text' && h.keys[0] === 'xlabel'));
    const f = await until(() => $('.hud .richfield'));
    await type(f, 'Time (h)');
    click($('.hud .btn.main')); await idle();
    ok(S.doc.options.xlabel === 'Time (h)', 'xlabel=' + S.doc.options.xlabel);
    ok(!$('.hud'), '小卡沒有關掉');
  });
  await step('存檔、改名、重新打開', async () => {
    click(byText('.bar .btn', l.T('儲存'))); await until(() => S.docs.length === 1 && S.file);
    await setInput($('.chead input'), 'Test 1'); await c.save(); await until(() => S.docs[0].name === 'Test 1');
    ok(S.docs.length === 1, '改名多出一份');
    await nd('bar'); await c.save(); await until(() => S.docs.length === 2);
    await c.open(S.docs.find(d => d.name === 'Test 1').f); await idle();
    ok(S.doc.options.xlabel === 'Time (h)' && S.doc.name === 'Test 1', '內容不對');
  });
  await step('拖線掃的區域交界', async () => {
    await nd('linescan');
    const b = S.hits.find(h => h.kind === 'boundary'), q = hitAt(b), old = JSON.stringify(S.doc.tables);
    await dragOn($('.paper'), q, [q[0] + 25, q[1]]); await idle();
    ok(JSON.stringify(S.doc.tables) !== old, '交界沒有動');
  });
  await step('線掃照片條：移動掃描線', async () => {
    S.photoEditing = true; l.emit(); await until(() => $('.editor .pic'));
    const g = $$('.editor .grip')[0].getBoundingClientRect(), a = [g.left + g.width / 2, g.top + g.height / 2];
    const old = JSON.stringify(S.doc.options);
    await dragOn($('.editor .pic'), a, [a[0] + 20, a[1] + 8]); await wait(100);
    ok(JSON.stringify(S.doc.options) !== old, '掃描線沒有動');
    if (window.uiTestShots) await shot('linescan-edit');
    click($('.editor .btn.main')); await idle(); await c.save();
  });
  await step('轉動曲面圖', async () => {
    await nd('surface');
    const q = hitAt(S.hits.find(h => h.rot)), old = JSON.stringify(S.doc.options);
    await dragOn($('.paper'), q, [q[0] + 60, q[1] + 20]); await idle();
    ok(JSON.stringify(S.doc.options) !== old, '角度沒有變');
  });
  await step('照片：比例尺換角落、裁切、標註', async () => {
    await nd('photo');
    const sb = S.hits.find(h => h.kind === 'scalebar'), q = hitAt(sb), r = $('.paper').getBoundingClientRect();
    await dragOn($('.paper'), q, [r.left + 60, q[1]]); await idle();
    ok(c.choice('sb_pos') === 'lower left', 'sb_pos=' + c.choice('sb_pos'));
    S.photoEditing = true; S.microMode = 'marks'; l.emit(); await until(() => $('.editor .mtools') && $('.editor .pic'));
    const pic = $('.editor .pic').getBoundingClientRect(), at = (x, y) => [pic.left + x * pic.width, pic.top + y * pic.height], tool = i => { click($$('.mtools .seg')[0].children[i]); return wait(60); };
    await tool(3); await dragOn($('.editor .pic'), at(.2, .2), at(.45, .4)); await wait(80);
    await tool(5); await dragOn($('.editor .pic'), at(.6, .5), at(.75, .3)); await wait(80);
    await type(await until(() => $('.mtext .richfield')), 'Al2O3');
    await tool(1); const m = at(.3, .7); mouse($('.editor .pic'), 'pointerdown', ...m); mouse($('.editor .pic'), 'pointerup', ...m); await wait(80);
    ok((S.doc.options.marks || []).map(x => x.t).join() === 'box,arrow,point', JSON.stringify(S.doc.options.marks));
    ok(S.doc.options.marks[1].s === 'Al2O3', '標註文字');
    if (window.uiTestShots) await shot('photo-marks');
    click($('.editor .btn.main')); await idle(); ok(!S.renderError, S.renderError); await c.save();
    ok(S.docs.length === 4, '圖庫有 ' + S.docs.length + ' 張');
  });
  await step('匯入 CSV、對應欄位', async () => {
    await nd('scatter');
    const path = await l.upload(new Blob(['Time,A,B\n1,2,3\n2,4,5\n3,6,9\n4,8,11\n']), 'data test.csv');
    c.sendTable('file', path);
    const go = await until(() => $('.import .btn.main'), 8000, '匯入面板');
    if (window.uiTestShots) await shot('import');
    click(go); await idle();
    ok(!S.renderError, S.renderError); ok(JSON.stringify(S.doc.tables).includes('"8"'), JSON.stringify(S.doc.tables).slice(0, 200));
  });
  await step('拼版：放圖庫的圖', async () => {
    await nd('multi');
    p.editFigures(a => { a.splice(0, a.length, ...S.docs.map(d => c.refOf(d))); }); await idle();
    ok(!S.renderError, S.renderError); ok(S.hits.filter(h => h.kind === 'sub').length === S.docs.length, '格數不對');
    await tap(S.hits.find(h => h.kind === 'sub')); ok($('.hud .slotw'), '選圖卡');
    click($$('.hud .slot')[1]); await until(() => $('.hud .picker .ftile')); 
    if (window.uiTestShots) await shot('multi');
    window.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape' })); await wait(50);
    await c.save();
  });
  let dir;
  await step('專案：加圖、編號、排序、補充資料', async () => {
    await p.newProject('paper'); await until(() => S.project);
    for (const d of [...S.docs]) await p.addToProject(c.refOf(d), S.projectFile);
    await until(() => $$('.fcard').length === S.docs.length);
    ok(p.numbered(S.project).map(n => n.label).join().startsWith('Figure 1,Figure 2'), '編號');
    p.moveToSI(0, true); await wait(50); p.moveItem(1, 0); await wait(50);
    ok(p.numbered(S.project).some(n => /S1/.test(n.label)), 'S1');
    await p.renameProject('Paper test'); await wait(100); ok(p.projectName(S.projectFile) === 'Paper test', '改名');
  });
  await step('專案：全部匯出四種格式', async () => {
    p.updateProject(q => { q.formats = ['pdf', 'png', 'svg', 'tiff']; q.style = { typeface: 'Arial' }; });
    await p.exportProject(['pdf', 'png', 'svg', 'tiff']);
    dir = S.exports + S.sep + 'Paper test';
    const names = [];
    for (const n of p.numbered(S.project)) for (const f of ['pdf', 'png', 'svg', 'tiff']) names.push(dir + S.sep + n.label + '.' + f);
    const { files } = await l.api('describe', { paths: names });
    const none = files.filter(f => !(f.mt > 0)).map(f => f.rel);
    ok(!none.length, '沒有匯出：' + none.join() + ' ' + (S.toast && S.toast.text));
    return names.length + ' 個檔案';
  });
  await step('專案：投稿前檢查', async () => {
    await p.checkProject(); ok(S.check && S.check.figures === p.numbered(S.project).length, '沒有結果');
    ok($$('.finding').length > 0, '沒有列出來');
    if (window.uiTestShots) { await until(() => !$('.fcard .spin'), 60000, '縮圖'); await shot('project'); }
    return S.check.findings.length + ' 項';
  });
  await step('專案：放進照片和數據檔', async () => {
    const png = await (await fetch('/img?p=data/12_linescan_sem.png')).blob(), n = S.docs.length;
    await p.importIntoProject([await l.upload(png, 'SEM 01.png'), await l.upload(new Blob(['x,y\n1,2\n2,3\n']), 'curve.csv')]);
    ok(S.docs.length === n + 1, '照片沒有做成圖'); await until(() => $('.banner .btn'));
    click(byText('.banner .btn', S.specs.find(s => s.id === 'line').name)); await until(() => S.doc && !S.project); await idle();
    ok(!S.renderError, S.renderError);
  });
  await step('刪除：移到資源回收筒', async () => {
    const n = S.docs.length, f = S.docs[n - 1].f; await c.deleteDoc(f); await until(() => S.docs.length === n - 1); ok(!S.docs.some(d => d.f === f), '還在');
  });
  for (const t of ['zeiss', 'claude', 'native']) await step('外觀 ' + t, async () => {
    c.saveSetting('theme', t); await wait(150); ok(document.documentElement.dataset.theme === t, '沒有換');
    if (window.uiTestShots) await shot('theme-' + t);
  });
  for (const t of ['general', 'look', 'ocr']) await step('設定視窗 ' + t, async () => {
    (await import('/settings.js')).openSettings(t); await until(() => $('.dialog section')); await wait(150);
    if (t === 'ocr') { c.saveSetting('ocrSource', 'api'); await wait(200); ok($('.dialog input[type=password]'), '金鑰欄位'); }
    if (window.uiTestShots) await shot('settings-' + t);
    if (t === 'ocr') c.saveSetting('ocrSource', 'builtin');
    click($('.dialog .ibtn')); await until(() => !$('.dialog'));
  });
  if (l.hosted) {
    await step('Windows：剪貼簿', async () => {
      await l.host('setClipText', { text: 'T (K)\tValue\n300\t8.95 ± 0.1' }); const r = await l.host('clipboard');
      ok(r.text.replace(/\r/g, '') === 'T (K)\tValue\n300\t8.95 ± 0.1', JSON.stringify(r)); await l.host('setClipText', { text: '' });
    });
    await step('Windows：PDF 當圖片放進來', async () => {
      const rel = await c.importPhoto(dir + S.sep + 'Figure 1.pdf'); ok(rel, S.toast && S.toast.text);
      const im = new Image(); im.src = l.imgURL(rel); await im.decode(); ok(im.naturalWidth > 2000, im.naturalWidth); return im.naturalWidth + ' × ' + im.naturalHeight;
    });
    await step('Windows：內建識圖', async () => {
      const k = document.createElement('canvas'), x = k.getContext('2d'), rows = [['Sample', 'Hardness', 'Modulus'], ['A1', '12.35', '210'], ['B2', '15.80', '245'], ['C3', '9.47', '198']];
      k.width = 520; k.height = 190; x.fillStyle = '#fff'; x.fillRect(0, 0, 520, 190); x.fillStyle = '#000'; x.font = '20px Arial';
      rows.forEach((r, i) => r.forEach((t, j) => x.fillText(t, 24 + j * 170, 36 + i * 42)));
      const r = await c.recognize(await l.upload(await new Promise(f => k.toBlob(f, 'image/png')), 'table.png'));
      ok(r, S.toast && S.toast.text); const got = [r.columns, ...r.rows]; ok(JSON.stringify(got) === JSON.stringify(rows), JSON.stringify(got));
    });
  }
  console.error = err0;
  T.done = true;
})().catch(e => { window.uiTest.errors.push(String(e.stack || e)); window.uiTest.done = true; });
