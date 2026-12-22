// 內建識圖考試：每張圖讀兩次（整張、補讀漏掉的格子），把讀到的字和位置交出去，由 ocr_score.py 打分數
(async () => {
  const T = (window.uiTest = { done: false, results: [], errors: [], shot: null, data: [] }), l = await import('/lib.js'), S = (await import('/core.js')).S;
  while (!S.ready) await new Promise(r => setTimeout(r, 100));
  for (const path of window.uiTestData) {
    const t = Date.now(), file = path.split(/[\\/]/).pop();
    try {
      const a = await l.host('ocr', { path }), m = await l.api('ocr_missed', { path, words: a.words }), b = m.sheet ? await l.host('ocr', { path: m.sheet }) : { words: [] };
      const { words } = m.sheet ? await l.api('ocr_fill', { words: a.words, cells: m.cells, found: b.words }) : a;
      T.data.push({ file, words, first: a.words, cells: m.cells || [], second: b.words, language: a.language, t: (Date.now() - t) / 1000 });
      T.results.push([file, true, a.words.length + ' + ' + (words.length - a.words.length), Date.now() - t]);
    } catch (e) { T.results.push([file, false, e.message, Date.now() - t]); }
  }
  T.done = true;
})().catch(e => { window.uiTest.errors.push(String(e.stack || e)); window.uiTest.done = true; });
