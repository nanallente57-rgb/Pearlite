// 內建識圖考試：每張圖照 App 的做法讀，把讀到的字和位置交出去，由 ocr_score.py 打分數
(async () => {
  const T = (window.uiTest = { done: false, results: [], errors: [], shot: null, data: [] }), { S, readWords } = await import('/core.js');
  while (!S.ready) await new Promise(r => setTimeout(r, 100));
  for (const path of window.uiTestData) {
    const t = Date.now(), file = path.split(/[\\/]/).pop();
    try {
      const r = await readWords(path);
      T.data.push({ file, ...r, t: (Date.now() - t) / 1000 });
      T.results.push([file, true, r.first.length + ' → ' + r.words.length, Date.now() - t]);
    } catch (e) { T.results.push([file, false, e.message, Date.now() - t]); }
  }
  T.done = true;
})().catch(e => { window.uiTest.errors.push(String(e.stack || e)); window.uiTest.done = true; });
