// 內建識圖考試：每張圖讀兩次（整張、補讀漏掉的格子），把讀到的字和位置交出去，由 ocr_score.py 打分數
(async () => {
  const T = (window.uiTest = { done: false, results: [], errors: [], shot: null, data: [] }), l = await import('/lib.js'), S = (await import('/core.js')).S;
  while (!S.ready) await new Promise(r => setTimeout(r, 100));
  for (const path of window.uiTestData) {
    const t = Date.now(), file = path.split(/[\\/]/).pop();
    try {
      const a = await l.host('ocr', { path }), lab = {};
      for (const [k, style] of Object.entries({ A: {}, B: { copies: 8 }, C: { copies: 8, gap: 14, line: 60 }, D: { anchor: 'Sample' }, E: { copies: 6, size: 48, line: 110, gap: 30 }, F: { copies: 1, anchor: 'Sample' }, G: { size: 24, line: 60, gap: 16 } })) {
        const m = await l.api('ocr_missed', { path, words: [], style });
        lab[k] = { cells: m.cells, found: m.sheet ? (await l.host('ocr', { path: m.sheet })).words : [] };
      }
      T.data.push({ file, first: a.words, words: a.words, lab, language: a.language, t: (Date.now() - t) / 1000 });
      T.results.push([file, true, '', Date.now() - t]);
    } catch (e) { T.results.push([file, false, e.message, Date.now() - t]); }
  }
  T.done = true;
})().catch(e => { window.uiTest.errors.push(String(e.stack || e)); window.uiTest.done = true; });
