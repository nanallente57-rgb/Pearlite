// 主視窗：側邊欄、工具列、選單、快捷鍵（對照 Mac 版的 PearliteApp.swift）
import { api, Btn, cmdKey, context, cx, drag, emit, Field, h, host, hosted, IBtn, Icon, L, MenuHost, menuAt, onHost, setLang, Spin, start, T, TIcon, useRef } from './lib.js';
import { canUseTable, deleteDoc, docFile, dropped, exportDoc, figureKinds, kindOf, loadSpecs, newDoc, open, refOf, runScript, S, save, saveSetting, say, sendTable, setting, showFile, spec } from './core.js';
import { addToProject, canvasDrop, clickProject, deactivate, deleteProject, editFigures, exportProject, inScope, newProject, projectName } from './project.js';
import { Canvas } from './canvas.js';
import { Inspector, PanelHandle } from './inspector.js';
import { KINDS, ProjectInspector, ProjectPage } from './board.js';
import { openSettings, SettingsDialog } from './settings.js';

const saveNow = () => (S.project ? say(T('專案會自動儲存')) : save());
const exportNow = f => (S.project ? exportProject(f) : exportDoc(f));
const togglePanel = () => { S.showPanel = !S.showPanel; emit(); };
const fileOf = (kind, f) => `${S.root}${S.sep}${kind}${S.sep}${f}.json`;

function mainMenu(e) {
  const off = !canUseTable();
  menuAt(e, [{ t: T('儲存'), key: 'Ctrl+S', on: saveNow }, { t: T('匯出 PDF 和 PNG'), key: 'Ctrl+E', on: () => exportNow(['pdf', 'png']) }, null, { t: T('匯入數據…'), key: 'Ctrl+Shift+I', off, on: () => sendTable('file') }, { t: T('貼上表格'), key: 'Ctrl+Shift+V', off, on: () => sendTable('paste') }, { t: T('識圖…'), key: 'Ctrl+Shift+O', off, on: () => sendTable('snap') }, null,
    { t: T('執行範本程式…'), key: 'Ctrl+R', on: runScript }, { t: S.showPanel ? T('隱藏設定面板') : T('顯示設定面板'), key: 'Ctrl+Alt+I', on: togglePanel }, null, { t: T('使用手冊'), key: 'F1', on: manual }, { t: T('範本資料夾'), on: () => folder('templates') }, { t: T('資料夾'), on: () => folder('data') }, { t: T('匯出資料夾'), on: () => folder('exports') }, null, { t: T('設定…'), key: 'Ctrl+,', on: () => openSettings() }]);
}
const folder = which => api('open_folder', { which }).catch(e => say(e.message)), manual = () => folder('manual');
window.addEventListener('keydown', e => {
  if (!S.ready) return;
  const k = e.key.toLowerCase(), c = cmdKey(e), run = f => { e.preventDefault(); f(); };
  if (e.key === 'F1') return run(manual);
  if (!c) return;
  if (e.altKey) { if (e.code === 'KeyI') run(togglePanel); return; }
  if (e.shiftKey) { if (k === 'i') run(() => sendTable('file')); else if (k === 'v' && !e.target.isContentEditable) run(() => sendTable('paste')); else if (k === 'o') run(() => sendTable('snap')); return; }
  if (k === 's') run(saveNow); else if (k === 'e') run(() => exportNow(['pdf', 'png'])); else if (k === 'r') run(runScript); else if (k === ',') run(() => openSettings()); else if (k === 'f') run(() => { const s = document.querySelector('.side .search input'); if (s) { s.focus(); s.select(); } }); else if (k === 'p') run(() => {});
});
// 拖錯地方時不要讓視窗跑去打開那個檔案
for (const n of ['dragover', 'drop']) window.addEventListener(n, e => { if (!e.defaultPrevented) { e.preventDefault(); if (n === 'dragover') e.dataTransfer.dropEffect = 'none'; } });
window.addEventListener('contextmenu', e => { if (!/INPUT|TEXTAREA/.test(e.target.tagName) && !e.target.isContentEditable) e.preventDefault(); });

// ── 左邊：新圖＋專案＋圖庫 ──
function DocRow({ d }) {
  return h('button', { class: cx('li', S.selection === 'd:' + d.f && !S.project && 'on'), title: d.name, onclick: () => open(d.f), draggable: 'true', ondragstart: e => e.dataTransfer.setData('text/plain', 'pearlite-ref:' + refOf(d)), oncontextmenu: e => context(e, [S.projects.length > 0 && { t: T('加入專案'), sub: S.projects.map(p => ({ t: p.name, on: () => addToProject(refOf(d), p.f) })) }, S.projects.length > 0 && null, { t: T('在檔案總管中顯示'), on: () => showFile(fileOf('Library', d.f)) }, { t: T('移到資源回收筒'), danger: true, on: () => deleteDoc(d.f) }].filter(x => x !== false)) },
    h(TIcon, { t: d.t }), h('span', { class: 'cut' }, d.name));
}
function Fold({ id, title, icon, n, children }) {
  const list = setting('libOpen', 'recent').split(',').filter(Boolean), on = list.includes(id);
  return h('div', null, h('button', { class: 'li fold', 'aria-expanded': String(on), onclick: () => saveSetting('libOpen', (on ? list.filter(x => x !== id) : [...list, id]).sort().join(',')) }, h(Icon, { n: on ? 'down' : 'right', s: 10, c: 'faint' }), h(Icon, { n: icon }), h('span', { class: 'cut grow' }, title), n != null && h('small', { class: 'mono' }, n)), on && h('div', { class: 'sub' }, children));
}
function Sidebar() {
  const act = S.activeProject, name = act && projectName(act), lib = act ? S.docs.filter(inScope) : S.docs, q = S.query.trim().toLowerCase(), k = figureKinds(), two = setting('newFigureColumns', 2) >= 2 && L.lang !== 'en', multi = S.specs.filter(s => s.id === 'multi'), hits = q && lib.filter(d => d.name.toLowerCase().includes(q));
  const cell = s => h('button', { key: s.id, class: cx('li', S.selection === 't:' + s.id && !S.project && 'on'), title: s.desc, onclick: () => newDoc(s) }, h(TIcon, { t: s.id }), h('span', { class: 'cut' }, s.name));
  const make = [{ t: T('新論文'), on: () => newProject('paper') }, { t: T('新彙整'), on: () => newProject('collection') }], size = e => { const el = e.currentTarget.parentNode, w = el.offsetWidth; let n = w; drag(e, { move: (_, dx) => { n = Math.min(280, Math.max(190, w + dx)); el.style.width = n + 'px'; }, end: () => saveSetting('sideWidth', n) }); };
  return h('nav', { class: 'side', style: { width: setting('sideWidth', 210) + 'px' } }, h('div', { class: 'search' }, h(Icon, { n: 'search', s: 13, c: 'faint' }), h(Field, { v: S.query, on: v => { S.query = v; emit(); }, prompt: act ? T('搜尋「{0}」的圖', name) : T('搜尋圖庫') }), S.query && h(IBtn, { icon: 'xc', s: 13, on: () => { S.query = ''; emit(); }, tip: T('清除') })),
    h('div', { class: 'slist' }, hits ? [h('h4', { key: 'h' }, hits.length ? T('找到 {0} 張', hits.length) : T('找不到「{0}」', S.query)), hits.map(d => h(DocRow, { key: d.f, d }))] : [
      h('h4', { key: 'n' }, T('新圖')), h('div', { key: 'np', class: cx('new', two && 'two') }, k.photos.map(cell)), h('hr', { key: 'nh' }), h('div', { key: 'nc', class: cx('new', two && 'two') }, [...k.charts, ...multi].map(cell)),
      h('h4', { key: 'p' }, h('span', { class: 'grow' }, T('專案')), h(IBtn, { icon: 'plus', s: 13, on: e => menuAt(e, make, 'right'), tip: T('新專案') })),
      S.projects.map(p => h('button', { key: 'p:' + p.f, class: cx('li', act === p.f && 'act'), title: act === p.f ? T('已選中：圖庫只顯示這個專案的圖。再點一次取消') : T('選中這個專案'), onclick: () => clickProject(p.f), oncontextmenu: e => context(e, [{ t: T('在檔案總管中顯示'), on: () => showFile(fileOf('Projects', p.f)) }, { t: T('移到資源回收筒'), danger: true, on: () => deleteProject(p.f) }]) }, h(Icon, { n: p.p.kind === 'collection' ? 'books' : 'doc' }), h('span', { class: 'cut' }, p.name))),
      !S.projects.length && h('div', { key: 'pn', class: 'row pad', title: T('論文：一篇論文的 Figure 1…、補充資料 S1…；彙整：畢業論文、申報書、綜述，可以把整篇論文放進來當一章') }, make.map(m => h(Btn, { key: m.t, small: true, on: m.on }, m.t))),
      h('h4', { key: 'l' }, h('span', { class: 'grow' }, T('圖庫')), act && h('button', { class: 'chip on cutx', title: T('只看「{0}」的圖；按一下看整個圖庫', name), onclick: deactivate }, h('span', { class: 'cut' }, name), h(Icon, { n: 'x', s: 9 }))),
      !S.docs.length && h('small', { key: 'le', class: 'pad' }, T('還沒有存過圖')), act && !lib.length && S.docs.length > 0 && h('small', { key: 'la', class: 'pad' }, T('這個專案還沒有圖')),
      lib.length > 3 && h(Fold, { key: 'recent', id: 'recent', title: T('最近'), icon: 'clock' }, lib.slice(0, 5).map(d => h(DocRow, { key: d.f, d }))), KINDS().map(([id, t, icon]) => { const ds = lib.filter(d => kindOf(d.t) === id); return ds.length > 0 && h(Fold, { key: id, id, title: t, icon, n: ds.length }, ds.map(d => h(DocRow, { key: d.f, d }))); })]),
    h('div', { class: 'sizer', onpointerdown: size }));
}
function Toolbar() {
  const FM = [['pdf', 'PDF'], ['png', 'PNG'], ['tiff', 'TIFF (600 dpi)'], ['svg', 'SVG']], ex = e => { const r = e.currentTarget, show = () => menuAt({ preventDefault() {}, stopPropagation() {}, currentTarget: r }, [...FM.map(([id, t]) => ({ t, check: S.formats.includes(id), keep: true, on: () => { S.formats = S.formats.includes(id) ? S.formats.filter(x => x !== id) : [...S.formats, id]; show(); } })), null, { t: T('匯出'), off: !S.formats.length, on: () => exportDoc([...S.formats].sort()) }], 'right'); e.stopPropagation(); show(); };
  return h('div', { class: 'bar' }, h(IBtn, { icon: 'list', s: 17, on: mainMenu, tip: T('選單') }), h('span', { class: 'grow' }), !S.project && [h(Btn, { key: 's', plain: true, icon: 'save', on: saveNow, tip: 'Ctrl+S' }, T('儲存')), h(Btn, { key: 'e', plain: true, icon: 'share', on: ex }, T('匯出'), h(Icon, { n: 'down', s: 10 }))], h(IBtn, { icon: 'gear', s: 17, on: () => openSettings(), tip: T('設定') }), h(IBtn, { icon: 'panel', s: 17, on: togglePanel, tip: T('顯示或隱藏設定面板 Ctrl+Alt+I') }));
}
async function drop(e) {                                  // 從檔案總管拖檔案進來＝匯入；從左邊圖庫拖一張圖到拼版：加一格
  e.preventDefault();
  const s = e.dataTransfer.getData('text/plain');
  if (e.dataTransfer.files.length) return canvasDrop(await dropped(e));
  if (!s.startsWith('pearlite-ref:')) return;
  if (!spec() || !spec().figures) return say(T('圖庫的圖可以拖到拼版或專案裡'));
  editFigures(a => a.push(s.slice(13)));
}
function App() {
  const title = useRef(''), t = S.project ? projectName(S.projectFile) : S.doc ? S.doc.name : '';
  if (title.current !== t) { title.current = t; document.title = t ? t + ' - Pearlite' : 'Pearlite'; }
  document.documentElement.dataset.theme = setting('theme', 'native');
  document.documentElement.dataset.box = setting('titleBoxStyle', 'white');
  if (S.bootError) return h('div', { class: 'splash' }, h(Icon, { n: 'warn', s: 28 }), h('b', null, S.bootError), h(Btn, { on: () => location.reload() }, T('再試一次')));
  if (!S.ready) return h('div', { class: 'splash' }, h('img', { src: 'icon.png', width: 72, height: 72 }), h('b', null, 'Pearlite'), h(Spin, { s: 20 }), S.slow && h('span', { class: 'dim' }, T('第一次開啟要整理字體，約需半分鐘。')));
  return h('div', { class: 'app' }, h(Sidebar), h('div', { class: 'work' }, h(Toolbar), h('div', { class: 'body' }, S.project ? h(ProjectPage, { key: 'p' + S.projectFile }) : h('div', { key: 'c', class: 'fill', ondragover: e => e.preventDefault(), ondrop: drop }, h(Canvas)), S.showPanel ? (S.project ? h(ProjectInspector, { key: 'pi' }) : h(Inspector, { key: 'i' })) : h(PanelHandle, { key: 'h' }))), S.settingsOpen && h(SettingsDialog), h(MenuHost));
}
/** Windows 的強調色：淺色用本來的、深色用亮一點的；字的顏色看底色亮暗 */
function accent([a, b]) {
  const css = document.createElement('style'), on = c => { const v = [1, 3, 5].map(i => parseInt(c.slice(i, i + 2), 16)); return v[0] * .299 + v[1] * .587 + v[2] * .114 > 150 ? '#101418' : '#fff'; };
  css.textContent = `:root[data-theme=native] { --win: ${a}; --win-light: ${b}; --on-accent: ${on(a)}; } @media (prefers-color-scheme: dark) { :root[data-theme=native] { --on-accent: ${on(b)}; } }`;
  document.head.append(css);
}
async function boot() {
  try {
    const r = await api('boot');
    setLang(r.lang, r.table);
    document.documentElement.lang = r.lang;
    Object.assign(S, { settings: r.settings, exports: r.exports, root: r.root, sep: r.sep, version: r.version, docs: [], projects: r.projects, activeProject: r.settings.activeProject || null });
    if (hosted) { const a = await host('accent').catch(() => null); if (a) accent(a); }
    setTimeout(() => { if (!S.ready) { S.slow = true; emit(); } }, 4000);
    emit();
    await loadSpecs();
    host('ready').catch(() => {});
  } catch (e) { S.bootError = e.message; emit(); }
}
// 關視窗前：存過的圖還沒寫進檔案的改動先寫好
onHost('closing', async () => { try { if (S.doc && docFile(S.file)) await Promise.race([save(), new Promise(r => setTimeout(r, 4000))]); } finally { host('close'); } });
window.addEventListener('unhandledrejection', e => { console.error(e.reason); if (e.reason && e.reason.message) say(e.reason.message); });
start(App, document.getElementById('app'));
boot();
window.PE = S;
