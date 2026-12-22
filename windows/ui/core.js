// 整個 App 的狀態：範本、圖庫、目前編輯的圖、預覽、存檔（對照 Mac 版的 Store.swift）
import { api, clone, copyText, emit, eq, Fail, g, host, hosted, imgURL, L, num, outURL, T, tr, upload } from './lib.js';
import * as PJ from './project.js';

export const S = {
  specs: [], palettes: [], cmaps: [], settings: {}, docs: [], projects: [], ready: false,
  doc: null, file: null, serial: 0, selection: null, backTo: null, backToProject: null,
  preview: null, sizeText: '', hits: [], notes: [], busy: 0, renderError: null, renderDetail: null,
  toast: null, showPanel: true, pendingReset: null, lastErrMode: 'mean', tableCommand: null, incoming: null,
  photoEditing: false, microMode: 'crop', selectedMark: null, liveStrip: false,
  ocrBusy: false, ocrSlow: false, page: null, query: '',
  project: null, projectFile: null, activeProject: null, pendingProjectAdd: null, formats: ['pdf', 'png'],
};
export const coll = new Intl.Collator(undefined, { numeric: true, sensitivity: 'base' });
export const setting = (k, d) => S.settings[k] ?? d;
export function saveSetting(k, v) {
  S.settings[k] = v;
  api('settings', { kv: { [k]: v ?? null } }).catch(() => {});
  emit();
}

// ── 提示 ──
export function say(text, action, on) {
  const t = (S.toast = text ? { text, action, on, id: Math.random() } : null);
  emit();
  if (t) setTimeout(() => { if (S.toast === t) { S.toast = null; emit(); } }, action ? 8000 : 4000);
}
export const showFile = p => api('show', { path: p }).catch(e => say(e.message));

// ── 啟動 ──
export function takeLib(r) {
  S.docs = r.docs; S.projects = r.projects;
  byID.clear(); byFile.clear();
  for (const d of S.docs) { byID.set(d.id, d); byFile.set(d.f, d); }
  PJ.libraryChanged();
  emit();
}
const byID = new Map(), byFile = new Map();
export async function loadSpecs() {
  const r = await api('specs');
  S.specs = r.specs; S.palettes = r.palettes; S.cmaps = r.cmaps || [];
  takeLib(r);
  S.ready = true;
  if (S.specs[0] && !S.doc && !S.project) newDoc(S.specs[0]);
  emit();
}
export const reloadLib = async () => takeLib(await api('lib'));

// ── 範本規格 ──
export const spec = () => S.doc && S.specs.find(s => s.id === S.doc.template);
export const specOf = id => S.specs.find(s => s.id === id);
export const mode = () => { const s = spec(); return s && (s.modes.find(m => m.id === S.doc.mode) || s.modes[0]); };
export const untitled = () => T('未命名') + ' ';
const text = v => (v === true ? 'true' : v === false || v == null ? '' : typeof v === 'number' ? g(v) : typeof v === 'string' ? v : '');
export const optText = text;
/** 選項目前的值（沒設過＝範本預設，再沒有就是第一個選項）；清掉的（null）＝空字串 */
export function choice(key) {
  const o = S.doc && S.doc.options, s = spec();
  if (o && key in o) return text(o[key]);
  if (s && key in s.defaults.options) return text(s.defaults.options[key]);
  const c = s && s.options.find(x => x.key === key);
  return c && c.choices && c.choices[0] ? c.choices[0][0] : '';
}
export const opt = key => S.doc && S.doc.options[key];
export const optOr = key => { const v = opt(key); return v !== undefined ? v : spec() ? spec().defaults.options[key] : undefined; };
const met = c => Object.entries(c).every(([k, ok]) => { const v = choice(k); return ok.some(x => (x === '@set' ? v !== '' : x === '@empty' ? v === '' : x === v)); });
export const tableVisible = t => !(t.hideIf && met(t.hideIf));
export const tableOn = k => !!optOr(k);
const truthy = v => v === true || (typeof v === 'string' && v !== '');
export function visibleOptions(list) {
  const n = groupCount();
  return list.filter(o => (!o.modes || o.modes.includes(S.doc.mode)) && (!o.requires || truthy(opt(o.requires))) &&
    (!o.showIf || met(o.showIf)) && !(o.hideIf && met(o.hideIf)) && (!o.groups || (o.groups === 'single' ? n <= 1 : n > 1)));
}
function groupCount() {
  const m = mode(), t = m && m.tables.find(x => x.group);
  return t ? groupNames(t).length || 0 : 1;
}
/** 有標籤頁的表目前有哪幾頁（照順序） */
export function groupNames(t) {
  const d = table(t.key), i = t.group ? d.columns.indexOf(t.group.key) : -1;
  if (i < 0) return [];
  return [...new Set(d.rows.map(r => r[i]).filter(Boolean))];
}

// ── 表格 ──
export const storeKey = key => `${(mode() && mode().store) || S.doc.mode}:${key}`;
export const table = key => (S.doc && S.doc.tables[storeKey(key)]) || { columns: [], rows: [] };
export function setTable(key, t) { if (!S.doc) return; S.doc = { ...S.doc, tables: { ...S.doc.tables, [storeKey(key)]: t } }; changed(); }
export const hasData = key => table(key).rows.some(r => r.some(c => c !== ''));
export function cell(key, r, name) { const t = table(key), c = t.columns.indexOf(name); return (c >= 0 && t.rows[r] && t.rows[r][c]) || ''; }
export function setCell(key, r, name, v) {
  const t = clone(table(key));
  if (!t.rows[r]) return;
  let c = t.columns.indexOf(name);
  if (c < 0) { c = t.columns.length; t.columns.push(name); t.rows.forEach(x => x.push('')); }
  setAt(t, r, c, v); setTable(key, t);
}
export function setAt(t, r, c, v) { while (t.rows[r].length <= c) t.rows[r].push(''); t.rows[r][c] = v; }
export function removeRow(key, r) { const t = clone(table(key)); if (t.rows[r]) { t.rows.splice(r, 1); setTable(key, t); } }

// ── 圖庫、參照 ──
export const kindOf = t => (t === 'photo' || t === 'linescan' || t === 'multi' ? t : 'chart');
export const refOf = d => 'id:' + d.id;
export const docOf = ref => !ref ? undefined : ref.startsWith('id:') ? byID.get(ref.slice(3)) : ref.startsWith('doc:') ? byFile.get(ref.slice(4)) : undefined;
export const docFile = f => byFile.get(f);
export const isLocal = ref => /^filec?:/.test(ref || '');
export function refTemplate(ref) {
  if (isLocal(ref)) return 'photo';
  if ((ref || '').startsWith('tpl:')) return ref.slice(4);
  const d = docOf(ref);
  return d ? (d.t === 'grouped' ? 'bar' : d.t) : null;
}
export const photoName = p => { const n = (p || '').split(/[\\/]/).pop(); return /^images\//.test(p) && n[8] === '-' ? n.slice(9) : n; };
export function figureName(ref) {
  if (isLocal(ref)) return photoName(ref.replace(/^filec?:/, ''));
  const d = docOf(ref);
  if (d) return d.name;
  if ((ref || '').startsWith('id:')) return T('（找不到這張圖）');
  if ((ref || '').startsWith('doc:')) return ref.slice(4);
  if ((ref || '').startsWith('tpl:')) return T('範例：{0}', (specOf(ref.slice(4)) || { name: ref.slice(4) }).name);
  return ref || T('（空）');
}
export const docsOf = t => S.docs.filter(d => (d.t === 'grouped' ? 'bar' : d.t) === t).map(d => ({ name: d.name, ref: refOf(d) })).sort((a, b) => coll.compare(a.name, b.name));
export function figureKinds() {
  const all = S.specs.filter(s => s.id !== 'multi'), ph = ['photo', 'linescan'];
  return { photos: all.filter(s => ph.includes(s.id)).sort((a, b) => ph.indexOf(a.id) - ph.indexOf(b.id)), charts: all.filter(s => !ph.includes(s.id)) };
}
const docCache = new Map();
/** 圖庫裡某張圖的內容（檔案沒變就用記住的） */
export async function getDoc(f) {
  const d = byFile.get(f), c = docCache.get(f);
  if (!d) return null;
  if (c && c.mt === d.mt) return c.doc || c.wait;
  const wait = api('doc_read', { f }).then(r => { if (r.doc.template === 'grouped') r.doc.template = 'bar'; return r.doc; }, () => null);
  docCache.set(f, { mt: d.mt, wait });
  const doc = await wait;
  docCache.set(f, { mt: d.mt, doc });
  PJ.docLoaded();
  emit();
  return doc;
}
/** 已經讀過就直接給；還沒讀過先回 null，讀好後畫面會自己更新 */
export function peekDoc(f) {
  const d = byFile.get(f), c = docCache.get(f);
  if (!d) return null;
  if (c && c.mt === d.mt) return c.doc || null;
  getDoc(f);
  return (c && c.doc) || null;
}
/** 直接改圖庫裡某張圖（不打開它）；看得到的改變：開了自動更新的專案跟著重新匯出 */
export async function editDoc(f, change, keep) {
  const d = clone(await getDoc(f));
  if (!d || change(d) === false) return false;
  takeLib(await api('doc_write', { f, doc: d, keep }));
  if (!keep) PJ.autoExportAfterSave([f]);
  return true;
}
export function photoPathOf(ref) {
  if (isLocal(ref)) return ref.replace(/^filec?:/, '');
  const d = docOf(ref);
  return d ? d.photo : null;
}

// ── 縮圖：照片直接讀照片檔（快）；圖表請引擎畫一張小的，畫過就記住 ──
const thumbs = new Map();
export function hash(s) { let a = 5381n; for (const b of new TextEncoder().encode(s)) a = (a * 33n + BigInt(b)) & 0xffffffffffffffffn; return a.toString(36); }
export function engineThumb(doc, key) {
  if (thumbs.size > 400) thumbs.clear();
  if (!thumbs.has(key)) thumbs.set(key, api('thumb', { doc, key, dpi: 50 }).then(r => outURL(r.png), () => null));
  return thumbs.get(key);
}
export const dropThumbs = () => thumbs.clear();
export async function figureThumb(ref) {
  if (isLocal(ref) || refTemplate(ref) === 'photo') { const p = photoPathOf(ref); if (p) return imgURL(p, 240); }
  const e = docOf(ref), d = e && (await getDoc(e.f));
  return d ? engineThumb(d, hash(`plain|${e.f}|${e.mt}`)) : null;
}

// ── 開圖、存圖 ──
function show(doc, file, sel) {
  flushSave();
  Object.assign(S, { doc, file, selection: sel, serial: S.serial + 1, backTo: null, backToProject: null, photoEditing: false, project: null, projectFile: null,
    pendingProjectAdd: null, page: null, pendingReset: null, incoming: null, selectedMark: null });
  scheduleRender(true);
  emit();
}
export function newDoc(s) { show({ ...clone(s.defaults), name: untitled() + s.name }, null, 't:' + s.id); }
export async function open(f) {
  let d;
  try { flushSave(); await saving; d = (await api('doc_read', { f })).doc; } catch (e) { say(e.message); return false; }
  const o = d.options;
  if (d.template === 'grouped') d.template = 'bar';                       // 舊的圖：換成現在的寫法
  if (o.arrange === '3d' && o.stack3d === undefined) o.stack3d = true;
  if (typeof o.sequential === 'boolean' && o.bar_colors === undefined) o.bar_colors = o.sequential ? 'Blues' : 'palette';
  if (d.template === 'multi') migrate(d);
  show(d, f, 'd:' + f);
  return true;
}
/** 拼版裡舊的「doc:名稱」換成固定編號（之後改名也不會斷） */
function migrate(d) {
  const conv = r => { const x = typeof r === 'string' && r.startsWith('doc:') && docOf(r); return x ? refOf(x) : r; };
  for (const t of Object.values(d.tables)) { const i = t.columns.indexOf('fig'); if (i >= 0) t.rows.forEach(r => { if (i < r.length) r[i] = conv(r[i]); }); }
  if (Array.isArray(d.options.zooms)) d.options.zooms.forEach(z => { z.from = conv(z.from); z.to = conv(z.to); });
}
let saveTimer = null, saving = Promise.resolve();
const saved = new Map();                                     // 每次打開的圖最後存在哪個檔案
function autosave() { clearTimeout(saveTimer); saveTimer = setTimeout(save, 800); }
function flushSave() { if (saveTimer) save(); }
export function save() {
  clearTimeout(saveTimer); saveTimer = null;
  if (!S.doc) return saving;
  const u = untitled();
  if (S.doc.name.startsWith(u)) S.doc = { ...S.doc, name: S.doc.name.slice(u.length) };
  const serial = S.serial, doc = S.doc, was = S.file, add = S.pendingProjectAdd || S.activeProject;
  saving = saving.then(async () => {
    const now = serial === S.serial;                      // 排在前面的存檔可能剛改過檔名、給了編號；已經換到別張圖就用按下時的
    if (now) doc.id = doc.id || S.doc.id;
    const f = now ? S.file : saved.get(serial) || was;
    try {
      const r = await api('doc_save', { doc, f });
      saved.set(serial, r.f);
      if (serial === S.serial) {
        S.file = r.f;
        if (!S.doc.id) S.doc = { ...S.doc, id: r.id };
        if (!r.same) S.selection = 'd:' + r.f;
      }
      if (r.same) return;
      takeLib(r);
      if (r.new) { S.pendingProjectAdd = null; if (add) await PJ.addToProject('id:' + r.id, add); }
      PJ.autoExportAfterSave([r.f]);
      emit();
    } catch (e) { say(T('存檔失敗：{0}', e.message)); }
  });
  return saving;
}
/** 名字直接在畫布上改；存過的圖停手後自動存（檔名一起改） */
export function setName(name) { if (S.doc && S.doc.name !== name) { S.doc = { ...S.doc, name }; if (S.file) autosave(); emit(); } }
export async function deleteDoc(f) {
  if (S.file === f) { clearTimeout(saveTimer); saveTimer = null; S.file = null; }
  try { takeLib(await api('doc_trash', { f })); } catch (e) { say(e.message); }
}
export async function openFigure(ref) {
  const d = docOf(ref);
  if (!d) return say(T('找不到這張圖'));
  if (!S.file) { await save(); say(T('已先把拼版存進圖庫')); }
  const back = S.file;
  if (await open(d.f)) { S.backTo = back; emit(); }
}

// ── 修改 ──
function changed() { scheduleRender(); if (S.file) autosave(); emit(); }
export function setOptions(kv) { if (S.doc) { S.doc = { ...S.doc, options: { ...S.doc.options, ...kv } }; changed(); } }
export const setOption = (k, v) => setOptions({ [k]: v });
export function setMode(id) {
  const s = spec(), d = S.doc;
  if (!s || d.mode === id) return;
  if (d.mode !== 'plain') S.lastErrMode = d.mode;
  const target = s.modes.find(m => m.id === id), from = mode().store || d.mode, to = (target && target.store) || id;
  const base = k => s.defaults.tables[k];
  const untouched = ((target && target.tables) || []).every(t => { const k = `${to}:${t.key}`; return !d.tables[k] || eq(d.tables[k], base(k)); });
  const go = () => { S.doc = { ...S.doc, mode: id }; changed(); };
  if (from === to || !untouched || !Object.keys(d.tables).some(k => k.startsWith(from + ':') && !eq(d.tables[k], base(k)))) return go();
  const serial = S.serial;
  api('convert', { doc: d, to: id }).then(r => { if (serial === S.serial && r.tables) S.doc = { ...S.doc, tables: { ...S.doc.tables, ...r.tables } }; }, () => {})
    .then(() => serial === S.serial && go());
}
export const errorBarsOn = () => S.doc && S.doc.mode !== 'plain';
export const hasErrorBars = () => !!spec() && spec().modes.some(m => m.id === 'plain');
export const setErrorBars = on => setMode(on ? S.lastErrMode : 'plain');

export function askReset(ex) {
  S.pendingReset = ex ? { msg: T('以「{0}」取代目前的數據？', tr(ex.name)), button: T('取代'), ex } : { msg: T('清空所有表格？'), button: T('清空') };
  emit();
}
export function confirmReset() {
  const r = S.pendingReset, s = spec();
  S.pendingReset = null;
  if (!r || !s) return emit();
  if (r.ex) S.doc = { ...S.doc, tables: clone(r.ex.tables), options: { ...S.doc.options, ...clone(r.ex.options) } };
  else {
    const tables = { ...S.doc.tables };
    for (const t of mode().tables) {
      const k = storeKey(t.key);
      let cols = (s.defaults.tables[k] || {}).columns || t.columns.map(c => c.key).filter(Boolean);
      if (t.extra && !t.extra.editableHeader) cols = cols.filter(c => t.columns.some(x => x.key === c)).concat([1, 2, 3].map(i => t.extra.prefix + i));
      const row = cols.map(c => (t.group && c === t.group.key ? t.group.prefix + (t.group.next === 'number' ? '1' : 'A') : ''));
      tables[k] = { columns: [...cols], rows: [row] };
    }
    S.doc = { ...S.doc, tables };
  }
  changed();
}

// ── 自己選的符號 ──
export const symbols = () => [['o', T('● 圓')], ['s', T('■ 方')], ['^', T('▲ 三角')], ['v', T('▼ 倒三角')], ['D', T('◆ 菱形')], ['p', T('⬟ 五邊形')], ['h', T('⬢ 六邊形')], ['*', T('★ 星')]];
export const marker = (o, name) => (opt(o) && typeof opt(o) === 'object' ? opt(o)[name] : null) || null;
export function setMarker(o, name, code) { const d = { ...(opt(o) || {}) }; if (code) d[name] = code; else delete d[name]; setOption(o, d); }

// ── 線掃：拖區域交界、匯入、自動分區 ──
/** 拖出來的數值只留到 X 軸範圍的約 1/500，不會多出量不到的位數 */
export function roundForAxis(v, span) {
  const dec = Math.max(0, Math.min(6, Math.ceil(-Math.log10(Math.max(Math.abs(span), 1e-9) / 500)))), p = 10 ** dec;
  return g(Math.round(v * p) / p);
}
export function moveBoundary(old, to, span) {
  const key = (spec().modes.flatMap(m => m.tables).find(t => t.auto) || { key: 'regions' }).key, t = clone(table(key));
  const cs = [t.columns.indexOf('x0'), t.columns.indexOf('x1')];
  if (cs.includes(-1)) return;
  const s = roundForAxis(to, span);
  for (const r of t.rows) for (const c of cs) { const x = num(r[c]); if (x !== null && Math.abs(x - old) < 1e-6 * Math.max(1, Math.abs(old))) r[c] = s; }
  setTable(key, t);
}
export async function autofill(key) {
  const serial = S.serial;
  try {
    const r = await api('autofill', { doc: S.doc, table: key });
    if (serial !== S.serial) return;
    if (!r.rows || !r.rows.length) return say(T('線掃數據裡沒有明顯的成分變化，請自己加區域'));
    setTable(key, { columns: r.columns, rows: r.rows });
    say(T('照成分變化分成 {0} 區；名稱、邊界都可以再改', r.rows.length));
  } catch (e) { say(T('自動判斷失敗：{0}', e.message)); }
}
let pendingScan = null;
export async function applyPendingLinescan() {
  const i = pendingScan;
  pendingScan = null;
  if (!i || S.doc.template !== 'linescan') return;
  const kv = { xlim: null }, serial = S.serial;
  if (i.unit && (opt('ylabel') || '') === 'Intensity (counts)') kv.ylabel = `Content (${i.unit})`;
  let note = T('已匯入 EDAX 線掃');
  const rel = i.image && scanOf(i) ? await importPhoto(i.image) : null;
  if (serial !== S.serial) return;
  if (rel) {
    Object.assign(kv, { photo: rel, scan: scanOf(i), scan_exact: true, curve_h: null });
    note = T('已匯入 EDAX 線掃：照片 {0}、掃描線位置都帶進來了', i.image.split(/[\\/]/).pop());
  }
  setOptions(kv);
  if (!hasData('regions')) await autofill('regions');
  say(T('{0}。元素太多可以在表格下面關掉不畫的', note));
}
export function scanOf(i) {
  const { start: s, end: e, res: r } = i;
  return s && e && r && s.length === 2 && e.length === 2 && r[0] > 0 && r[1] > 0 ? [s[0] / r[0], s[1] / r[1], e[0] / r[0], e[1] / r[1]].map(v => Math.round(v * 1e5) / 1e5) : null;
}
/** 匯入新數據後，範例的固定座標軸範圍多半不對：改回自動 */
export function autoRanges() {
  const o = { ...S.doc.options };
  for (const k of ['xlim', 'ylim', 'ylim_right']) if (o[k] != null) o[k] = null;
  S.doc = { ...S.doc, options: o };
}

// ── 重畫（停手 0.3 秒後才畫，打字時不會一直重畫）──
let rTimer = null, rSeq = 0, live = false, liveAgain = false;
export function scheduleRender(now) { clearTimeout(rTimer); if (now) render(); else rTimer = setTimeout(render, 300); }
const loadImage = url => new Promise(ok => { const im = new Image(); im.onload = im.onerror = () => ok(im); im.src = url; });
async function render() {
  const seq = ++rSeq, d = S.doc;
  if (!d) return;
  S.busy++; emit();
  try {
    const r = await api('render', { doc: d, dpi: 220 });
    if (seq !== rSeq) return;
    const im = await loadImage(outURL(r.png));
    if (seq !== rSeq) return;
    Object.assign(S, { preview: { url: im.src, w: im.naturalWidth, h: im.naturalHeight }, notes: r.notes || [], hits: r.hits || [], renderError: null, renderDetail: null });
    if (r.mm) S.sizeText = `${r.mm[0].toFixed(1)} × ${r.mm[1].toFixed(1)} mm · ${(d.options.journal || 'acs').toUpperCase()}`;
  } catch (e) {
    if (seq === rSeq) { S.renderError = e.message; S.renderDetail = e.detail; }
  } finally { S.busy--; emit(); }
}
/** 要即時的改動（方向鍵微調）：不等 0.3 秒，畫完一張馬上用最新的再畫，一直到追上為止 */
export async function setOptionsLive(kv) {
  S.doc = { ...S.doc, options: { ...S.doc.options, ...kv } };
  if (S.file) autosave();
  clearTimeout(rTimer); emit();
  if (live) { liveAgain = true; return; }
  live = true;
  do { liveAgain = false; await render(); } while (liveAgain);
  live = false; S.liveStrip = false; emit();
}
/** 拖動旋轉立體圖：一直送最新的角度畫快速預覽（上一張回來才送下一張），放開才正式畫 */
let rot = null, rotBusy = false;
export async function rotatePreview(elev, azim) {
  rot = { elev: Math.round(elev), azim: Math.round(azim) };
  if (rotBusy) return;
  rotBusy = true;
  while (rot) {
    const a = rot; rot = null;
    try {
      const r = await api('render', { preview: true, dpi: 150, doc: { ...S.doc, options: { ...S.doc.options, ...a } } });
      const im = await loadImage(outURL(r.png));
      if (rotBusy) { S.preview = { url: im.src, w: im.naturalWidth, h: im.naturalHeight }; emit(); }
    } catch { /* 預覽畫不出來就等正式的那張 */ }
    if (!rotBusy) return;
  }
  rotBusy = false;
}
export function endRotation(elev, azim) { rot = null; rotBusy = false; setOptions({ elev: Math.round(elev), azim: Math.round(azim) }); }

// ── 匯出 ──
export async function exportDoc(formats) {
  if (!S.doc || !formats.length) return;
  const u = untitled(), base = S.doc.name.startsWith(u) ? S.doc.name.slice(u.length) : S.doc.name;
  const p = await host('saveFile', { name: base.replace(/[\\/:*?"<>|]/g, c => '＼／：＊？＂＜＞｜'['\\/:*?"<>|'.indexOf(c)]), dir: setting('lastExportDir') || S.exports, formats, ask: T('已經有同名的檔案，要取代嗎？'),
    title: `${T('匯出')} ${formats.map(f => f.toUpperCase()).join(' + ')}` });
  if (!p) return;
  saveSetting('lastExportDir', p.dir);
  try {
    const r = await api('export', { doc: S.doc, name: p.name, formats, folder: p.dir });
    say(T('已匯出 {0}', r.files.map(f => f.split(/[\\/]/).pop()).join(L.comma)), T('在檔案總管中顯示'), () => showFile(r.files[0]));
  } catch (e) { say(T('匯出失敗：{0}', e.message)); }
}

// ── 匯入數據、識圖 ──
export async function readTable(q) {
  try {
    const r = await api(q.path ? 'import' : 'parse', q);
    pendingScan = r.linescan || null;
    return { columns: r.columns, rows: r.rows };
  } catch (e) { say(T('讀不到數據：{0}', e.message)); return null; }
}
export const canUseTable = () => !!S.doc && !S.project && !S.page && spec() && !spec().figures;
/** 選單、快捷鍵、拖進來的檔案：交給設定面板裡的第一張表格 */
export function sendTable(action, path) { if (canUseTable()) { S.showPanel = true; S.tableCommand = { action, path, id: Math.random() }; emit(); } }
/// 內建識圖：整張先讀一次，再把每一格挑出來逐格讀（單獨的短字 Windows 常漏掉），還是沒讀到的重複幾遍再試。
/// Windows 的語言不是英文時，每次都再用英文辨識讀一遍：數字、單位用英文的，中文用原本的
export async function readWords(path, useEnglish = true) {
  const a = await host('ocr', { path }), first = a.words, two = useEnglish && a.english && !/^en/i.test(a.language), en = async p => (two ? (await host('ocr', { path: p, lang: 'en' })).words : []);
  const english = await en(path), info = { first, language: a.language, weak: !a.english };
  let words = [];
  for (const again of [false, true]) {
    const m = await api('ocr_cells', { path, words, first, again });
    if (!m.sheet) { if (again) break; return { words: first, ...info }; }
    words = (await api('ocr_fill', { again, words, cells: m.cells, found: (await host('ocr', { path: m.sheet })).words, english: await en(m.sheet) })).words;
  }
  return { words: (await api('ocr_merge', { words, first, english })).words, ...info };
}
export async function recognize(path) {
  S.ocrBusy = true; S.ocrSlow = false; emit();
  try {
    let r, note;
    if (setting('ocrSource', 'builtin') === 'api') r = await api('ocr_model', { path });
    else {
      if (!hosted && !(window.devHost && window.devHost.ocr)) throw new Fail(T('內建識圖只能在 Windows 上使用'));
      const { words, weak } = await readWords(path);
      if (weak) note = T('這台電腦沒有英文的文字辨識，數字很容易讀錯，尤其會漏掉小數點。匯入前請逐一核對。到 Windows 設定的「時間與語言」，在語言裡加入 English，會準確很多。');
      r = await api('ocr_words', { words });
    }
    return { columns: r.columns, rows: r.rows, note };
  } catch (e) { say(e.message || T('辨識失敗')); return null; } finally { S.ocrBusy = false; emit(); }
}

// ── 照片 ──
export const photoPath = () => { const s = spec(); return (s && s.photo && opt(s.photo.key)) || null; };
export const isMicrograph = () => !!spec() && !!spec().photo && spec().photo.role === 'micrograph';
/** 選的照片複製進 images（原檔搬走也不會壞）；PDF、SVG 先轉成高解析度 PNG（約 1200 dpi，長邊最多 6000 像素，白底） */
export async function importPhoto(path) {
  try {
    const m = path.match(/([^\\/]+)\.(pdf|svg)$/i);
    if (!m) return (await api('import_photo', { path })).rel;
    const png = m[2].toLowerCase() === 'pdf' ? await host('pdfToPng', { path }) : await svgToPng(path);
    if (!png) throw new Fail(T('讀不出這個檔案'));
    return (await api('import_photo', { path: png, name: m[1] + '.png' })).rel;
  } catch (e) { say(e.message); return null; }
}
async function svgToPng(path) {
  const im = await loadImage(imgURL(path));
  const w = im.naturalWidth || 600, k = im.naturalHeight || 400;
  if (!im.complete || !im.naturalWidth) return null;
  const s = Math.min(1200 / 96, 6000 / Math.max(w, k)), c = document.createElement('canvas');
  c.width = Math.max(1, Math.round(w * s)); c.height = Math.max(1, Math.round(k * s));
  const x = c.getContext('2d');
  x.fillStyle = '#fff'; x.fillRect(0, 0, c.width, c.height); x.drawImage(im, 0, 0, c.width, c.height);
  return upload(await new Promise(ok => c.toBlob(ok, 'image/png')), 'figure.png');
}
export const IMAGE_EXTS = ['tif', 'tiff', 'png', 'jpg', 'jpeg', 'bmp'];
export async function pickImage(done, vector) {
  const p = await host('openFile', { title: T('選擇照片'), kind: T('圖片'), exts: vector ? [...IMAGE_EXTS, 'pdf', 'svg'] : IMAGE_EXTS, key: 'image' });
  if (p) done(p);
}
export async function runScript() {
  const { path: dir } = await api('templates');
  const p = await host('openFile', { title: T('選擇範本程式'), kind: 'Python', exts: ['py'], dir });
  if (!p) return;
  S.busy++; emit();
  try {
    const r = await api('run_script', { path: p });
    if (r.failed) { await copyText(r.out); say(T('{0} 執行失敗，錯誤訊息已複製', p.split(/[\\/]/).pop())); }
    else if (r.file) showFile(r.file); else say(T('已輸出到匯出資料夾'));
  } catch (e) { say(T('無法執行範本程式：{0}', e.message)); } finally { S.busy--; emit(); }
}
/** 拖進來的檔案 → 路徑（外殼程式給真正的路徑；一般瀏覽器裡先上傳到暫存） */
export async function dropped(e) {
  const files = [...e.dataTransfer.files];
  if (!files.length) return [];
  return (hosted ? await host('paths', {}, files) : await host('paths', { files })) || [];
}
