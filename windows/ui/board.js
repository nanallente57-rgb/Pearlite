// 專案頁：中間是照編號排的卡片，右邊欄是匯出、投稿前檢查、統一樣式、編號、素材資料夾（對照 Mac 版的 ProjectBoard.swift、Check.swift）
import { api, Btn, Check, context, cx, emit, Field, h, host, IBtn, Icon, imgURL, L, menuAt, Seg, Sel, Spin, Switch, T, TIcon, useEffect, useState } from './lib.js';
import { docOf, figureKinds, IMAGE_EXTS, kindOf, refOf, S, showFile, dropped } from './core.js';
import { addToProject, applyPhotoStyle, checkProject, docsFrom, exportProject, forkFigure, importIntoProject, linkFolder, makeDataDoc, makeFromFolder, moveItem, moveToSI, numbered, openFromProject, openProject, optionChoices, pickExportDir, projectName, projectThumb, projFor,
  renameProject, rereadSource, setIgnored, signature, sourceChanged, updateProject } from './project.js';
import { PanelHead, Row, Section, Thumb } from './inspector.js';
import { Toast } from './canvas.js';

export const KINDS = () => [['photo', T('照片'), 'photo'], ['linescan', T('線掃'), 'wave'], ['chart', T('圖表'), 'chart'], ['multi', T('拼版'), 'grid']];
const nameOf = ref => (docOf(ref) || { name: T('（找不到這張圖）') }).name;
const pick = i => { S.picked = i; emit(); };
const removeItem = i => { S.picked = null; updateProject(p => { p.items.splice(i, 1); }); };

// ── 拖進來的東西：專案裡的圖（排順序）、圖庫的圖、檔案總管的檔案 ──
const dragItem = i => ({ draggable: 'true', ondragstart: e => { e.stopPropagation(); e.dataTransfer.setData('text/plain', 'pearlite-item:' + i); } });
const over = e => { e.preventDefault(); e.stopPropagation(); };
const onDrop = (before, si) => async e => {
  e.preventDefault(); e.stopPropagation();
  const s = e.dataTransfer.getData('text/plain');
  if (e.dataTransfer.files.length) { const p = await dropped(e); if (p.length) importIntoProject(p, before); return; }
  if (s.startsWith('pearlite-item:')) { const i = +s.slice(14); S.picked = null; si ? moveToSI(i, true) : moveItem(i, before); } else if (s.startsWith('pearlite-ref:')) { await addToProject(s.slice(13), S.projectFile, before); if (si) { const i = S.project.items.findIndex(x => x.ref === s.slice(13)); if (i >= 0) moveToSI(i, true); } }
};

export function ProjectPage() {
  const p = S.project, [on, setOn] = useState(false), nums = numbered(p), run = [], blocks = [];
  if (p.kind === 'paper') return page(paper()); 
  p.items.forEach((it, i) => { if (it.t === 'fig') run.push(i); else { if (run.length) blocks.push(run.splice(0)); blocks.push([i]); } });
  if (run.length) blocks.push(run.splice(0));
  return page(blocks.map(b => { const it = p.items[b[0]]; return it.t === 'head' ? h('div', { key: 'h' + b[0], class: 'row chapter', ...dragItem(b[0]), ondragover: over, ondrop: onDrop(b[0]) }, h(Field, { v: it.s || '', on: v => updateProject(q => { q.items[b[0]].s = v; }), prompt: T('章節標題'), c: 'title small' }), h(IBtn, { icon: 'minusc', c: 'faint', on: () => removeItem(b[0]), tip: T('拿掉這個章節標題') }))
    : it.t === 'proj' ? h(ProjBlock, { key: 'p' + b[0], i: b[0], p, nums }) : h(Cards, { key: 'f' + b[0], ids: b, p, nums }); }));
  function paper() {
    const si = p.items.findIndex(x => x.t === 'si'), figs = p.items.map((x, i) => (x.t === 'fig' ? i : -1)).filter(i => i >= 0), main = figs.filter(i => si < 0 || i < si), sup = figs.filter(i => si >= 0 && i > si);
    return [main.length > 0 && [h('h3', { key: 'm' }, T('正文')), h(Cards, { key: 'mc', ids: main, p, nums })], p.items.length > 0 && [h('h3', { key: 's' }, T('補充資料（Supporting Information）')), sup.length ? h(Cards, { key: 'sc', ids: sup, p, nums }) : h('div', { key: 'sd', class: 'dropzone', ondragover: over, ondrop: onDrop(null, true) }, T('把圖拖到這裡，加入補充資料'))]];
  }
  function page(body) {
    return h('div', { class: cx('canvas board', S.showPanel && 'with-panel', on && 'over'), ondragover: e => { e.preventDefault(); if (!on) setOn(true); }, ondragleave: e => { if (!e.currentTarget.contains(e.relatedTarget)) setOn(false); }, ondrop: e => { setOn(false); onDrop(null)(e); } },
      h('div', { class: 'bscroll' }, h('div', { class: 'row top' }, h('div', { class: 'grow' }, h(Field, { key: S.projectFile, v: projectName(S.projectFile), on: renameProject, live: false, prompt: T('專案名稱'), c: 'title' }), h('div', { class: 'dim' }, p.kind === 'paper' ? T('論文，{0} 張圖', nums.length) : T('彙整，{0} 張圖', nums.length))),
        h(Btn, { icon: S.adding ? 'x' : 'plus', on: () => { S.adding = !S.adding; emit(); } }, S.adding ? T('收起') : T('加入圖'))),
      S.adding && h(Drawer, { p }), S.pendingData && S.pendingData.length > 0 && h(DataBanner, { it: S.pendingData[0] }),
      !p.items.length && !S.adding && h('div', { class: 'dropzone big' }, h(Icon, { n: 'save', s: 30 }), h('b', null, T('把圖拖進來')), h('span', null, T('從圖庫或檔案總管拖進來，或按「加入圖」'))),
      body, p.folder && h(Materials, { key: p.folder, p })), h(Toast));
  }
}
function Card({ label, r, p, on, ...rest }) {
  return h('div', { class: cx('fcard', on && 'on'), ...rest }, h(Thumb, { r, get: x => projectThumb(x, p), sig: signature(p) }), h('small', { class: 'mono' }, h('b', null, label)), h('span', { class: 'cut' }, nameOf(r)));
}
function Cards({ ids, p, nums }) {
  return h('div', { class: 'fcards' }, ids.map(i => {
    const r = p.items[i].ref, lab = (nums.find(n => n.item === i && n.sub === null) || { label: '' }).label;
    return h(Card, { key: r, label: lab, r, p, on: S.picked === i, onclick: () => pick(S.picked === i ? null : i), ondblclick: () => openFromProject(r), ...dragItem(i), ondragover: over, ondrop: onDrop(i),
      oncontextmenu: e => context(e, [{ t: T('打開'), on: () => openFromProject(r) }, { t: T('複製一份給這個專案用'), on: () => forkFigure(i) }, null, { t: T('從專案拿掉（原圖不刪）'), danger: true, on: () => removeItem(i) }]) });
  }));
}
function ProjBlock({ i, p, nums }) {
  const e = projFor(p.items[i].ref);
  return h('div', { class: 'pblock', ...dragItem(i), ondragover: over, ondrop: onDrop(i) }, h('div', { class: 'row' }, h(Icon, { n: 'doc' }), h('b', null, e ? T('論文：{0}', e.name) : T('（找不到這個專案）')), h('small', null, T('順序跟著原論文')), h('span', { class: 'grow' }), e && h(Btn, { small: true, on: () => openProject(e.f) }, T('打開那篇')), h(IBtn, { icon: 'minusc', c: 'faint', on: () => removeItem(i), tip: T('拿掉這篇（那篇論文不受影響）') })),
    h('div', { class: 'fcards' }, nums.filter(n => n.item === i).map(n => h(Card, { key: n.label, label: n.label, r: n.ref, p, ondblclick: () => openFromProject(n.ref) }))));
}
/** 數據檔：選範本 */
function DataBanner({ it }) {
  const next = () => { S.pendingData = S.pendingData.slice(1); emit(); }, k = figureKinds();
  return h('div', { class: 'banner' }, h('div', { class: 'row' }, h(Icon, { n: 'table' }), h('b', { class: 'grow' }, T('「{0}」要做成哪一種圖？', it.file || it.name)), h(Btn, { small: true, on: next }, T('略過'))),
    h('div', { class: 'row wrap' }, [...k.charts, ...k.photos.filter(s => s.id === 'linescan')].map(s => h('button', { key: s.id, class: 'btn', onclick: () => { next(); makeDataDoc(it, s); } }, h(TIcon, { t: s.id }), s.name))), h('small', null, T('用選擇的範本開新圖並匯入數據，存檔後加入專案。')));
}
// ── 加入：圖庫、其他專案、本機檔案 ──
function Drawer({ p }) {
  const [src, setSrc] = useState('library'), [kind, setKind] = useState('all'), have = new Set(p.items.filter(i => i.t === 'fig').map(i => i.ref));
  const tile = r => { const on = have.has(r); return h('button', { key: r, class: cx('ftile', on && 'on'), title: nameOf(r), onclick: () => (on ? updateProject(q => { q.items = q.items.filter(i => !(i.t === 'fig' && i.ref === r)); }) : addToProject(r, S.projectFile)) }, h(Thumb, { r, get: x => projectThumb(x, p), sig: signature(p) }), h('span', { class: cx('badge', on && 'ok') }, h(Icon, { n: on ? 'check' : 'plus', s: 11 })), h('span', { class: 'cut' }, nameOf(r))); };
  const docs = S.docs.filter(d => kind === 'all' || kindOf(d.t) === kind), others = S.projects.filter(e => e.f !== S.projectFile);
  const files = async () => { const r = await host('openFile', { multi: true, title: T('選照片、EDAX 線掃（.csv）或數據檔：照片自動加比例尺，做好加進專案'), kind: T('照片和數據'), exts: [...IMAGE_EXTS, 'csv', 'xlsx', 'xls', 'txt', 'xy', 'dat', 'tsv'], key: 'project' }); if (r) importIntoProject([].concat(r)); };
  return h('div', { class: 'drawer' }, h('div', { class: 'row wrap' }, h(Seg, { v: src, items: [['library', T('圖庫')], ['projects', T('其他專案')], ['files', T('本機檔案')]], on: setSrc }), src === 'library' && h(Seg, { v: kind, items: [['all', T('全部')], ...KINDS().map(k => [k[0], k[1]])], on: setKind })),
    src === 'library' ? [docs.length ? h('div', { key: 't', class: 'ftiles big' }, docs.map(d => tile(refOf(d)))) : h('small', { key: 'n' }, T('圖庫裡還沒有這一種的圖')), h('small', { key: 'h' }, T('點一下加入，再點一下移除。'))]
      : src === 'projects' ? [!others.length && h('small', { key: 'n' }, T('還沒有其他專案')), others.map(e => { const rs = [...new Set(numbered(e.p).map(n => n.ref))]; return h('div', { key: e.f, class: 'stack' }, h('div', { class: 'row' }, h(Icon, { n: e.p.kind === 'paper' ? 'doc' : 'books' }), h('b', { class: 'grow' }, e.name),
        p.kind === 'collection' && e.p.kind === 'paper' && h(Btn, { small: true, on: () => updateProject(q => { if ((q.numbering || 'chapter') === 'chapter') q.items.push({ t: 'head', s: e.name }); q.items.push({ t: 'proj', ref: 'proj:' + e.p.id }); }) }, T('整篇加入（當一章）'))), rs.length ? h('div', { class: 'ftiles big' }, rs.map(tile)) : h('small', null, T('沒有圖'))); })]
        : h('div', { key: 'f', class: 'stack' }, h('div', null, h(Btn, { icon: 'folder', on: files }, T('選擇檔案…'))), h('small', null, T('照片會做成照片圖，EDAX 線掃做成線掃圖；其他數據檔會詢問要用哪個範本。'))));
}
// ── 素材：連結的資料夾裡的照片、線掃、數據 ──
function Materials({ p }) {
  const [items, setItems] = useState(null), busy = !!S.folderWorking;
  useEffect(() => { let on = true; api('scan_folder', { path: p.folder }).then(r => on && setItems(r.items), () => on && setItems([])); return () => { on = false; }; }, [p.folder, S.docs]);
  const all = items || [], n = k => all.filter(i => i.kind === k).length, unused = all.filter(i => i.kind !== 'data' && !docsFrom(i.path).length), made = all.flatMap(i => docsFrom(i.path)).filter(d => d.t === 'photo');
  return h('div', { class: 'stack mats' }, h('div', { class: 'row' }, h('h3', { class: 'grow' }, T('素材：') + p.folder.split(/[\\/]/).filter(Boolean).pop()), busy && [h(Spin), h('small', null, S.folderWorking)]), h('small', null, T('照片 {0} 張、EDAX 線掃 {1} 個、其他數據 {2} 個。Pearlite 只讀取，不會搬動或修改原本的檔案。', n('photo'), n('edax'), n('data'))),
    h('div', { class: 'row' }, h(Btn, { small: true, disabled: !unused.length || busy, on: () => makeFromFolder(unused), tip: T('照片做成照片圖（自動找比例、加比例尺），EDAX 做成線掃圖，存進圖庫') }, T('全部做成圖（{0}）', unused.length)),
      h(Btn, { small: true, on: e => menuAt(e, made.length ? made.map(d => ({ t: d.name, on: () => applyPhotoStyle(d, made) })) : [{ t: T('還沒有用這個資料夾做的照片圖'), off: true }]), tip: T('挑一張調好的照片圖當範本，比例尺樣式、裁切比例、期刊、標註大小套到這個資料夾做的全部照片圖（照片、裁切範圍、標註本身不動）') }, T('套用樣式…'))),
    items === null ? h(Spin) : !all.length ? h('small', null, T('這個資料夾裡沒有照片或數據')) : h('div', { class: 'mtiles' }, all.map(it => {
      const d = docsFrom(it.path)[0], ch = d && sourceChanged(it, d);
      return h('div', { key: it.path, class: 'mtile' }, h('span', { class: 'thumb' }, it.kind === 'data' ? h(Icon, { n: 'table', s: 24, c: 'faint' }) : h('img', { src: imgURL(it.image || (it.kind === 'photo' ? it.path : null), 240) || undefined, loading: 'lazy' }), d && h('span', { class: 'badge ok' }, h(Icon, { n: 'check', s: 11 }))), h('small', { class: 'cut', title: it.rel }, it.rel),
        h('div', { class: 'row' }, d ? [ch && h(Btn, { small: true, on: () => rereadSource(it, d), tip: T('原檔改過了') }, T('重新讀取')), h(Btn, { small: true, on: () => openFromProject(refOf(d)) }, T('打開')), !p.items.some(i => i.ref === refOf(d)) && h(Btn, { small: true, icon: 'plus', on: () => addToProject(refOf(d), S.projectFile), tip: T('加進專案') })]
          : it.kind === 'data' ? h(Btn, { small: true, on: e => menuAt(e, figureKinds().charts.map(s => ({ t: s.name, on: () => makeDataDoc(it, s) }))) }, T('做成…')) : h(Btn, { small: true, disabled: busy, on: () => makeFromFolder([it]) }, it.kind === 'edax' ? T('做成線掃圖') : T('做成圖'))),
        d && h('small', { class: cx('cut', ch && 'orange') }, ch ? T('原檔改過了') : T('已做成「{0}」', d.name)));
    })));
}

// ── 右邊欄 ──
/** 資料夾位置：照檔案總管網址列的樣子（資料夾圖示＋ › 連起來的名稱），放不下時前面省略；點一下換資料夾 */
export function PathBar({ path, on, tip }) {
  const a = path.split(/[\\/]/).filter(Boolean), s = a.length > 4 ? [a[0], '…', ...a.slice(-2)] : a;
  return h('button', { class: 'pathbar', title: `${path}\n${tip || ''}`.trim(), onclick: on }, h(Icon, { n: 'folder', s: 14 }), h('span', { class: 'cut' }, s.map((x, i) => [i > 0 && h('i', null, '›'), h('span', null, x)])));
}
export function ProjectInspector() {
  const p = S.project, i = S.picked, it = i != null ? p.items[i] : null, fmts = p.formats || ['pdf', 'png'], n = numbered(p).length, w = p.label || 'Figure', pap = p.kind === 'paper';
  const flip = (f, on) => { const s = fmts.filter(x => x !== f); if (on) s.push(f); if (s.length) updateProject(q => { s.sort(); if (s.join() === 'pdf,png') delete q.formats; else q.formats = s; }); };
  const style = (t, k) => h(Row, { t }, h(Sel, { v: (p.style || {})[k] ?? '', items: [['', T('照每張圖')], null, ...optionChoices(k).map(c => [c[0], c[1] || c[0]])], on: v => updateProject(q => { const s = { ...(q.style || {}) }; if (v) s[k] = v; else delete s[k]; if (Object.keys(s).length) q.style = s; else delete q.style; }) }));
  const place = p.exportDir ? p.exportDir.split(/[\\/]/).filter(Boolean).pop() : 'Exports › ' + projectName(S.projectFile), inSI = it && p.items.findIndex(x => x.t === 'si') >= 0 && i > p.items.findIndex(x => x.t === 'si');
  return h('div', { class: 'panel' }, h(PanelHead), h('div', { class: 'pbody', key: S.projectFile },
    h(Section, { t: T('匯出'), foot: T('依編號存成 {0} 1、{0} 2…，放在 {1}', w, place) }, h('div', { class: 'row wrap' }, [['pdf', 'PDF'], ['png', 'PNG'], ['tiff', 'TIFF'], ['svg', 'SVG']].map(([f, t]) => h(Check, { key: f, v: fmts.includes(f), on: v => flip(f, v) }, t))),
      h('div', { class: 'row' }, h(Btn, { main: true, icon: 'share', disabled: !n || S.busy > 0, on: () => exportProject([...fmts].sort()) }, T('全部匯出')), S.busy > 0 && h(Spin), h(Check, { v: !!p.exportDir, tip: T('勾選後選一個資料夾，全部匯出就放在那裡'), on: v => (v ? pickExportDir() : updateProject(q => { delete q.exportDir; })) }, p.exportDir ? '' : T('指定資料夾')), p.exportDir && h(PathBar, { path: p.exportDir, on: pickExportDir, tip: T('點一下換資料夾') })),
      h('div', { class: 'opt' }, h('span', { class: 'ot' }, T('存檔時自動更新'), h('small', null, T('存檔後自動更新匯出的圖。Word 用「連結至檔案」插入，就會跟著更新。'))), h('span', { class: 'ov' }, h(Switch, { v: !!p.autoExport, on: v => updateProject(q => { if (v) q.autoExport = true; else delete q.autoExport; }) })))),
    h(CheckSection, { p, n }),
    it && it.t === 'fig' && h(Section, { t: T('選取的圖') }, h('b', { class: 'cut' }, nameOf(it.ref)), h('div', { class: 'row wrap' }, h(Btn, { small: true, on: () => openFromProject(it.ref) }, T('打開來改')), pap && h(Btn, { small: true, on: () => { S.picked = null; moveToSI(i, !inSI); } }, inSI ? T('移回正文') : T('移到補充資料'))),
      h('div', { class: 'row wrap' }, h(Btn, { small: true, on: () => forkFigure(i), tip: T('之後在專案裡改它不影響原圖（例如申報書要中文標籤）') }, T('複製一份給這個專案用')), h(Btn, { small: true, c: 'red', on: () => removeItem(i) }, T('從專案拿掉（原圖不刪）')))),
    h(Section, { t: T('統一樣式'), foot: T('只套用在這個專案的匯出，原圖不變。') }, style(T('期刊'), 'journal'), style(T('字體'), 'typeface'), style(T('子圖標號'), 'panel_style')),
    h(Section, { t: T('編號') }, h(Row, { t: T('寫法') }, h(Sel, { v: w, items: [['Figure', pap ? 'Figure 1' : 'Figure 2.1'], ['Fig.', pap ? 'Fig. 1' : 'Fig. 2.1'], (L.lang !== 'zh-Hans' || w === '圖') && ['圖', pap ? '圖 1' : '圖 2-1'], (L.lang === 'zh-Hans' || w === '图') && ['图', pap ? '图 1' : '图 2-1']].filter(Boolean), on: v => updateProject(q => { if (v === 'Figure') delete q.label; else q.label = v; }) })),
      !pap && [h(Row, { key: 'n', t: T('方式') }, h(Sel, { v: p.numbering || 'chapter', items: [['chapter', T('按章節')], ['flat', T('連續')]], on: v => updateProject(q => { q.numbering = v; }) })), h(Btn, { key: 'c', small: true, on: () => updateProject(q => { q.items.push({ t: 'head', s: T('新的章節') }); }) }, T('加入章節標題'))]),
    h(Section, { t: T('素材資料夾') }, p.folder ? [h(PathBar, { key: 'b', path: p.folder, on: () => showFile(p.folder), tip: T('在檔案總管中顯示') }), h('div', { key: 'r', class: 'row wrap' }, h(Btn, { small: true, on: () => showFile(p.folder) }, T('在檔案總管中顯示')), h(Btn, { small: true, on: linkFolder, tip: T('資料夾搬了地方：選新的位置，用它做的圖會改記新位置') }, T('換…')), h(Btn, { small: true, on: () => updateProject(q => { delete q.folder; }), tip: T('只是不在專案裡列出，資料夾和做好的圖都不動') }, T('取消連結'))), h('small', { key: 's' }, T('照片和數據會列在下方的「素材」。'))]
      : [h('div', { key: 'l' }, h(Btn, { small: true, icon: 'folder', on: linkFolder }, T('連結資料夾…'))), h('small', { key: 't' }, T('連結一次實驗的資料夾，裡面的照片和數據會列在「素材」，點一下就能做成圖。不會改動原檔。'))])));
}
function CheckSection({ p, n }) {
  const [more, setMore] = useState(false), r = S.check && S.check.f === S.projectFile ? S.check : null, ig = new Set(p.ignore || []), open = r ? r.findings.filter(f => !ig.has(f.key)) : [], hid = r ? r.findings.filter(f => ig.has(f.key)) : [];
  const row = (f, off) => { const refs = [...new Set(f.key.split('|').slice(1).map(x => x.split('#')[0]).filter(Boolean))].slice(0, 2); return h('div', { key: f.key + f.where, class: 'finding' }, h('div', { class: 'row' }, h(Icon, { n: 'warn', c: off ? 'faint' : f.level === 'error' ? 'red' : 'orange' }), h('b', null, f.where)), h('small', null, f.text),
    h('div', { class: 'row' }, refs.map((x, i) => docOf(x) && h(Btn, { key: x, small: true, on: () => openFromProject(x) }, refs.length > 1 ? (i ? T('打開第二張') : T('打開第一張')) : T('打開'))), h(Btn, { small: true, on: () => setIgnored(f.key, !off), tip: off ? T('之後檢查再列出來') : T('例如故意用同一張照片、已經在圖說寫明：之後不再列出') }, off ? T('恢復') : T('略過')))); };
  return h(Section, { t: T('投稿前檢查'), foot: T('檢查正文和補充資料的圖：字級、線寬、照片解析度、尺寸、範例數據和重複的照片。') }, h('div', { class: 'row' }, h(Btn, { icon: 'check', disabled: !n || S.checking, on: checkProject }, r ? T('重新檢查') : T('檢查')), S.checking && [h(Spin), h('small', null, T('檢查中…'))], h('span', { class: 'grow' }), r && !S.checking && h('small', null, r.at.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }))),
    r && [open.length ? [h('small', { key: 'c' }, T('{0} 項需要修改、{1} 項建議確認', open.filter(f => f.level === 'error').length, open.filter(f => f.level !== 'error').length)), open.map(f => row(f))] : h('div', { key: 'ok', class: 'row green' }, h(Icon, { n: 'check' }), T('{0} 張圖都沒有問題', r.figures)), hid.length > 0 && h('div', { key: 'm' }, h(Btn, { link: true, on: () => setMore(!more) }, more ? T('收起已略過的 {0} 項', hid.length) : T('已略過 {0} 項', hid.length))), more && hid.map(f => row(f, true))]);
}
