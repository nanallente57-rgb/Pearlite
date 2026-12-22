// 專案：編號、統一樣式、匯出、自動更新、素材資料夾做成圖（對照 Mac 版的 Project.swift、Folder.swift、Check.swift）
import { api, clone, emit, eq, host, L, num, T } from './lib.js';
import { calibrated } from './photo.js';
import { docFile, docOf, dropThumbs, engineThumb, getDoc, hash, IMAGE_EXTS, importPhoto, newDoc, open, opt, optText, peekDoc, refOf, refTemplate, reloadLib, S, saveSetting, say,
  scanOf, scheduleRender, setOption, setTable, showFile, spec, specOf, table, takeLib, canUseTable, sendTable, isLocal, editDoc } from './core.js';

// ── 讀寫 ──
export const entry = f => S.projects.find(p => p.f === f);
export const projectOf = f => { const e = entry(f); return e ? e.p : null; };
export const projectName = f => (entry(f) || { name: f }).name;
const byRef = ref => (ref || '').startsWith('proj:') ? S.projects.find(e => e.p.id === ref.slice(5)) : null;
export const projFor = byRef;

export async function openProject(f) {
  await reloadLib();
  const e = entry(f);
  if (!e) return say(T('打不開這個專案'));
  Object.assign(S, { project: e.p, projectFile: f, selection: 'p:' + f, photoEditing: false, page: null, picked: null, adding: false });
  setActive(f);
  emit();
}
export function setActive(f) { if (S.activeProject !== f) { S.activeProject = f; saveSetting('activeProject', f); } refreshScope(); }
/** 再點一次選中的專案＝取消選中，圖庫顯示全部 */
export function clickProject(f) {
  if (S.activeProject === f && S.projectFile === f && S.project) deactivate(); else openProject(f);
}
export function deactivate() {
  if (!S.activeProject) return;
  setActive(null);
  if ((S.selection || '').startsWith('p:')) S.selection = null;
  say(T('已顯示整個圖庫'));
}
export async function newProject(kind) {
  const r = await api('project_new', { kind });
  takeLib(r);
  openProject(r.f);
}
let writing = Promise.resolve();
function write(f, p, old) {
  const e = entry(f);
  if (e) e.p = p;
  writing = writing.then(() => api('project_write', { f, project: p })).catch(x => say(x.message));
  if (p.autoExport && old && ['items', 'label', 'numbering', 'style', 'formats', 'autoExport', 'name'].some(k => !eq(old[k] ?? null, p[k] ?? null))) schedule(f);
  return writing;
}
export function updateProject(change) {
  if (!S.project) return;
  const old = S.project, p = clone(old);
  change(p);
  S.project = p;
  write(S.projectFile, p, old);
  refreshScope();
  emit();
}
export async function renameProject(name) {
  const f = S.projectFile;
  if (!f || !name.trim() || name.trim() === projectName(f)) return;
  await writing;
  try {
    const r = await api('project_rename', { f, name });
    const act = S.activeProject === f;
    if (S.projectFile === f) { S.projectFile = r.f; S.selection = 'p:' + r.f; }
    if (act) { S.activeProject = r.f; saveSetting('activeProject', r.f); }
    takeLib(r);
    if (S.projectFile === r.f) S.project = projectOf(r.f);
    if (S.project && S.project.autoExport) schedule(r.f);
    emit();
  } catch (e) { say(e.message); }
}
export async function deleteProject(f) {
  try {
    const r = await api('project_trash', { f });
    if (S.activeProject === f) setActive(null);
    if (S.projectFile === f) { S.project = null; S.projectFile = null; }
    takeLib(r);
    if (!S.project && !S.doc && S.specs[0]) newDoc(S.specs[0]);
  } catch (e) { say(e.message); }
}

// ── 編號：論文＝Figure 1…、補充資料之後 Figure S1…；彙整＝按章節（Figure 2.1）或連續 ──
export function numbered(p) {
  const out = [], word = p.label || 'Figure', sep = '圖图'.includes(word) ? '-' : '.';
  const chap = p.kind === 'collection' && (p.numbering || 'chapter') === 'chapter';
  let n = 0, s = 0, ch = 0, k = 0, si = false;
  const next = () => {
    if (p.kind === 'paper') return si ? `${word} S${++s}` : `${word} ${++n}`;
    if (chap) { ch = ch || 1; return `${word} ${ch}${sep}${++k}`; }
    return `${word} ${++n}`;
  };
  p.items.forEach((it, i) => {
    if (it.t === 'si') si = true;
    else if (it.t === 'head') { ch++; k = 0; } else if (it.t === 'fig' && it.ref) out.push({ ref: it.ref, label: next(), item: i, sub: null });
    else if (it.t === 'proj') { const e = byRef(it.ref); if (e) mainFigures(e.p).forEach((r, j) => out.push({ ref: r, label: next(), item: i, sub: j })); }
  });
  return out;
}
/** 論文的正文圖（補充資料分隔之前） */
export function mainFigures(p) {
  const out = [];
  for (const it of p.items) { if (it.t === 'si') break; if (it.t === 'fig' && it.ref) out.push(it.ref); }
  return out;
}

// ── 工作範圍：專案的圖、拼版裡的每一格、用專案素材資料夾做的圖 ──
let scopeKey = '', scopeSet = new Set(), lib = 0;
export const libraryChanged = () => { lib++; if (S.activeProject && !entry(S.activeProject)) S.activeProject = null; if (S.projectFile && entry(S.projectFile) && !S.project) S.project = projectOf(S.projectFile); };
export const docLoaded = () => { lib++; };
export function refreshScope() { scopeKey = ''; }
export function scopeOf(p) {
  const out = new Set();
  for (const { ref } of numbered(p)) {
    out.add(ref);
    const d = docOf(ref);
    if (d && d.t === 'multi') { const x = peekDoc(d.f); if (x) panelRefs(x).forEach(r => out.add(r)); }
  }
  if (p.folder) for (const d of S.docs) if (inside(d.src, p.folder)) out.add(refOf(d));
  return out;
}
const inside = (src, folder) => { const f = (folder || '').replace(/[\\/]+$/, ''); return !!src && !!f && src.startsWith(f) && /[\\/]/.test(src[f.length] || ''); };
export function inScope(d) {
  const p = S.activeProject && projectOf(S.activeProject);
  if (!p) return true;
  const key = `${S.activeProject}|${lib}|${JSON.stringify(p.items)}|${p.folder || ''}`;
  if (key !== scopeKey) { scopeKey = key; scopeSet = scopeOf(p); }
  return scopeSet.has(refOf(d));
}
/** 現在這張圖屬於哪個專案（拼版選圖時，專案的圖排前面） */
export function contextProject() {
  for (const f of [S.activeProject, S.backToProject]) if (f && entry(f)) return entry(f);
  if (!S.file || !docFile(S.file)) return null;
  const r = refOf(docFile(S.file));
  return S.projects.find(e => e.p.items.some(i => i.ref === r)) || null;
}

// ── 樣式、縮圖 ──
export function styled(d, p) {
  const st = Object.fromEntries(Object.entries(p.style || {}).filter(([k, v]) => v != null && k !== 'mark_lw' && k !== 'mark_size'));
  return { ...d, options: { ...d.options, ...st } };
}
export const signature = p => Object.entries(p.style || {}).filter(e => e[1] != null).sort().map(([k, v]) => `${k}=${optText(v)}`).join(',');
export async function projectThumb(ref, p) {
  const e = docOf(ref), d = e && (await getDoc(e.f));
  return d ? engineThumb(styled(d, p), hash(`${e.f}|${e.mt}|${signature(p)}`)) : null;
}
export function optionChoices(key) {
  const k = key === 'panel_style' ? 'panel_label' : key;
  for (const s of S.specs) { const o = s.options.find(x => x.key === k); if (o && o.choices) return o.choices; }
  return [];
}

// ── 加入、移動、複製 ──
export async function addToProject(ref, f, before) {
  const e = entry(f);
  if (!e) return;
  const old = e.p, p = clone(old);
  if (p.items.some(i => i.t === 'fig' && i.ref === ref)) return say(T('這張圖已經在「{0}」裡', e.name));
  const it = { t: 'fig', ref }, si = p.items.findIndex(i => i.t === 'si');
  if (before != null && p.items[before]) p.items.splice(before, 0, it);
  else if (p.kind === 'paper' && si >= 0) p.items.splice(si, 0, it); else p.items.push(it);
  if (S.projectFile === f && S.project) S.project = p;
  write(f, p, old);
  refreshScope();
  say(T('已加入「{0}」', e.name));
}
export const moveItem = (i, j) => updateProject(p => {
  const [x] = p.items.splice(i, 1);
  p.items.splice(j == null ? p.items.length : j > i ? j - 1 : j, 0, x);
});
export const moveToSI = (i, on) => updateProject(p => {
  const [x] = p.items.splice(i, 1);
  if (on) { if (!p.items.some(k => k.t === 'si')) p.items.push({ t: 'si' }); p.items.push(x); } else {
    const si = p.items.findIndex(k => k.t === 'si');
    p.items.splice(si < 0 ? p.items.length : si, 0, x);
  }
});
export async function forkFigure(i) {
  const d = docOf(S.project.items[i].ref), x = d && clone(await getDoc(d.f));
  if (!x) return say(T('複製失敗'));
  x.name = `${d.name}（${projectName(S.projectFile)}）`;
  const r = await api('doc_new', { doc: x });
  takeLib(r);
  updateProject(p => { p.items[i].ref = 'id:' + r.id; });
  say(T('已複製成「{0}」：之後改它不會動到原圖', docFile(r.f).name));
}
export async function openFromProject(ref) {
  const d = docOf(ref), back = S.projectFile;
  if (!d) return say(T('找不到這張圖'));
  if (await open(d.f)) { S.backToProject = back; emit(); }
}

// ── 匯出、自動更新 ──
const base = p => (p || '').replace(/[\\/]+$/, '').split(/[\\/]/).pop();
export async function exportProject(formats) {
  if (!numbered(S.project).length) return say(T('專案裡還沒有圖'));
  S.busy++; emit();
  try { await exportFigures(S.projectFile, formats, null, false); } finally { S.busy--; emit(); }
}
export async function pickExportDir() {
  const d = await host('openFolder', { title: T('選擇專案匯出的資料夾'), dir: S.project.exportDir });
  if (d) updateProject(p => { p.exportDir = d; }); else emit();
}
async function exportFigures(f, formats, only, auto) {
  const p = projectOf(f), list = numbered(p).filter(x => !only || only.has(x.ref));
  if (!list.length) return;
  const { folder } = await api('export_folder', { name: p.name, dir: p.exportDir || null });
  const lines = [], made = [];
  let missing = 0;
  for (const x of list) {
    const e = docOf(x.ref), d = e && (await getDoc(e.f));
    if (!d) { missing++; continue; }
    try {
      const r = await api('export', { doc: styled(d, p), name: x.label, folder, formats });
      made.push(...r.files.map(base));
      lines.push(`${x.label}\t${e.name}`);
    } catch (err) { return say(T('{0} 匯出失敗：{1}', x.label, err.message)); }
  }
  if (!only) await api('export_finish', { folder, made, lines });
  const what = auto && only && lines.length <= 3 ? lines.map(l => l.split('\t')[0]).join(L.comma) : T('{0} 張圖', lines.length);
  const place = p.exportDir ? base(folder) : 'Exports › ' + projectName(f);
  say((auto ? T('已自動更新「{0}」裡的 {1}', place, what) : T('已匯出 {0}到「{1}」', what, place)) + (missing ? T('（{0} 張找不到，沒匯出）', missing) : ''),
    T('在檔案總管中顯示'), () => showFile(folder));
}
/** 存了圖：開了自動更新的專案裡，用到它的編號圖（直接放的、或拼版裡的一格）重新匯出 */
export async function autoExportAfterSave(files) {
  const set = new Set(files);
  for (const e of S.projects) {
    if (!e.p.autoExport) continue;
    const hit = new Set();
    for (const { ref } of numbered(e.p)) {
      const d = docOf(ref);
      if (!d) continue;
      if (set.has(d.f)) hit.add(ref);
      else if (d.t === 'multi') { const x = await getDoc(d.f); if (x && panelRefs(x).some(r => docOf(r) && set.has(docOf(r).f))) hit.add(ref); }
    }
    if (hit.size) await exportFigures(e.f, e.p.formats || ['pdf', 'png'], hit, true).catch(x => say(x.message));
  }
}
const timers = new Map();
function schedule(f) {
  clearTimeout(timers.get(f));
  timers.set(f, setTimeout(() => { const p = projectOf(f); if (p && p.autoExport) exportFigures(f, p.formats || ['pdf', 'png'], null, true).catch(x => say(x.message)); }, 1500));
}

// ── 投稿前檢查 ──
export async function checkProject() {
  const p = S.project, f = S.projectFile, seen = new Set(), figs = [], found = [];
  for (const x of numbered(p)) {
    if (seen.has(x.ref)) continue;
    seen.add(x.ref);
    const e = docOf(x.ref), d = e && (await getDoc(e.f));
    if (d) figs.push({ label: x.label, ref: x.ref, doc: styled(d, p) });
    else found.push({ level: 'error', key: 'missing|' + x.ref, where: x.label, text: T('找不到這張圖（被刪掉或改了位置）') });
  }
  if (!seen.size) return say(T('專案裡還沒有圖'));
  S.checking = true; emit();
  try {
    const r = await api('check', { figs });
    found.push(...r.findings);
    found.sort((a, b) => (a.level === 'error' ? 0 : 1) - (b.level === 'error' ? 0 : 1) || (a.where < b.where ? -1 : a.where > b.where ? 1 : 0));
    S.check = { f, findings: found, figures: seen.size, at: new Date() };
  } catch (e) { say(T('檢查失敗：{0}', e.message)); } finally { S.checking = false; emit(); }
}
export const setIgnored = (key, on) => updateProject(p => { const a = (p.ignore || []).filter(k => k !== key); if (on) a.push(key); p.ignore = a.length ? a : null; });

// ── 檔案 → 圖 ──
const scaleOptions = async rel => (await calibrated(rel)) || { scalebar: false };
export async function makePhotoDoc(it) {
  const rel = await importPhoto(it.path);
  if (!rel) return null;
  const d = clone(specOf('photo').defaults), k = await scaleOptions(rel);
  d.name = it.name;
  Object.assign(d.options, { photo: rel, ...k, source: it.path, source_mtime: it.mt });
  const r = await api('doc_new', { doc: d });
  takeLib(r);
  return { ...r, noScale: k.scalebar === false };
}
async function linescanDoc(it) {
  const d = clone(specOf('linescan').defaults), r = await api('import', { path: it.path });
  if (!r.columns || r.columns.length < 2) return null;
  const named = r.rows.length && num(r.rows[0][0]) === null, parts = it.path.split(/[\\/]/);
  d.name = it.name.length <= 3 ? `${parts[parts.length - 2] || ''} ${it.name}`.trim() : it.name;
  d.tables = { 'default:profile': { columns: ['x', ...(named ? r.rows[0] : r.columns).slice(1)], rows: named ? r.rows.slice(1) : r.rows } };
  Object.assign(d.options, { xlim: null, photo: null });
  const i = r.linescan, rel = i && i.image && scanOf(i) ? await importPhoto(i.image) : null;
  if (rel) Object.assign(d.options, { photo: rel, scan: scanOf(i), scan_exact: true, curve_h: null });
  const a = await api('autofill', { doc: d, table: 'regions' }).catch(() => null);
  if (a && a.rows && a.rows.length) d.tables['default:regions'] = { columns: a.columns, rows: a.rows };
  Object.assign(d.options, { source: it.path, source_mtime: it.mt });
  return d;
}
export async function makeLinescanDoc(it) {
  try {
    const d = await linescanDoc(it);
    if (!d) return null;
    const r = await api('doc_new', { doc: d });
    takeLib(r);
    return r;
  } catch (e) { say(e.message); return null; }
}
/** 拖進專案（或選進來）的檔案：照片→照片圖、EDAX→線掃圖，做好加進專案；數據檔先問要用哪個範本 */
export async function importIntoProject(paths, before) {
  const { files } = await api('describe', { paths }), f = S.projectFile, bad = [];
  let made = 0;
  for (const it of files) {
    if (it.kind === 'data') { S.pendingData = [...(S.pendingData || []), it]; emit(); continue; }
    const r = it.kind === 'photo' ? await makePhotoDoc(it) : it.kind === 'edax' ? await makeLinescanDoc(it) : null;
    if (r) { await addToProject('id:' + r.id, f, before); made++; } else if (it.kind !== 'photo' && it.kind !== 'edax') bad.push(it.file);
  }
  if (bad.length) say(T('放不進來：{0}（只收照片、EDAX 線掃和數據檔）', bad.join(L.comma)));
  else if (made) say(T('加進了 {0} 張圖（照片自動加了比例尺）', made));
}
export function makeDataDoc(it, s) {
  const back = S.projectFile;
  newDoc(s);
  S.doc.name = it.stem || it.name;
  Object.assign(S.doc.options, { source: it.path, source_mtime: it.mt });
  S.pendingProjectAdd = back; S.backToProject = back;
  sendTable('file', it.path);
  emit();
}
export async function makeFromFolder(list) {
  let n = 0, no = 0;
  for (let i = 0; i < list.length; i++) {
    S.folderWorking = `${i + 1}／${list.length}`; emit();
    const r = list[i].kind === 'edax' ? await makeLinescanDoc(list[i]) : await makePhotoDoc(list[i]);
    if (r) n++;
    if (r && r.noScale) no++;
  }
  S.folderWorking = '';
  say(T('做好 {0} 張圖，在圖庫裡', n) + (no ? T('（{0} 張照片找不到比例，先不加比例尺：打開按「量比例尺」）', no) : ''));
}
/** 原檔改過了：重新讀取（照片換成新的複本；線掃換數據和照片，區域、樣子都留著） */
export async function rereadSource(it, d) {
  let kv = {}, prof = null;
  if (it.kind === 'photo') { const rel = await importPhoto(it.path); if (!rel) return; kv.photo = rel; } else {
    const x = await linescanDoc(it).catch(e => say(e.message));
    if (!x) return;
    prof = x.tables['default:profile'];
    for (const k of ['photo', 'scan', 'scan_exact']) kv[k] = x.options[k] ?? null;
  }
  await editDoc(d.f, x => { Object.assign(x.options, kv, { source_mtime: it.mt }); if (prof) x.tables['default:profile'] = prof; });
  dropThumbs();
  say(T('已重新讀取「{0}」', base(it.path)));
}
/** 一張照片圖的樣子（比例尺樣式、裁切比例、期刊、標註大小…）套到這個資料夾做的全部照片圖；照片、裁切範圍、標註、比例不動 */
export async function applyPhotoStyle(model, docs) {
  const m = await getDoc(model.f), skip = new Set(['photo', 'crop', 'marks', 'tag', 'scale_src', 'mag', 'hfw_um', 'nm', 'sb_nm', 'ref_mm', 'crop_mag', 'crop_fw', 'source', 'source_mtime']);
  const keys = [...new Set([...specOf('photo').options.map(o => o.key), 'mark_lw', 'mark_size', 'mark_color', 'sb_pos', 'sb_color', 'sb_label', 'sb_box'])].filter(k => !skip.has(k));
  let n = 0;
  for (const d of docs) if (d.f !== model.f && await editDoc(d.f, x => { for (const k of keys) if (m.options[k] != null) x.options[k] = m.options[k]; else delete x.options[k]; })) n++;
  dropThumbs();
  say(T('已將「{0}」的樣式套用到 {1} 張照片', model.name, n));
}
export async function linkFolder() {
  const d = await host('openFolder', { title: T('選擇放照片和數據的資料夾（Pearlite 不會修改裡面的檔案）'), dir: S.project.folder });
  if (!d) return;
  const old = S.project.folder;
  if (old && old !== d) takeLib(await api('move_sources', { old, new: d }));
  updateProject(p => { p.folder = d; });
}
export const docsFrom = path => S.docs.filter(d => d.src === path);
export const sourceChanged = (it, d) => it.mt > (d.smt || 0) + 1;
const folders = new Map();
/** 專案素材資料夾裡的照片（拼版選圖用；20 秒內不重掃） */
export function folderPhotos(path) {
  const c = folders.get(path);
  if (!c || Date.now() - c.at > 20000) {
    folders.set(path, { at: Date.now(), items: c ? c.items : [] });
    api('scan_folder', { path }).then(r => { folders.set(path, { at: Date.now(), items: r.items.filter(i => i.kind === 'photo') }); emit(); }, () => {});
  }
  return folders.get(path).items;
}

// ── 拖到畫布的檔案、圖庫的圖 ──
export async function canvasDrop(paths) {
  if (!S.doc || !paths.length) return;
  const { files } = await api('describe', { paths }), u = files[0], img = u.kind === 'photo';
  const { addMicrograph } = await import('./photo.js'), { addPhoto } = await import('./scan.js');
  if (S.doc.template === 'photo') return img ? addMicrograph(u.path) : say(T('照片這裡放照片（TIFF、PNG、JPG、BMP）'));
  if (S.doc.template === 'linescan') return img ? addPhoto(u.path) : importFile(u.path);
  if (S.doc.template === 'multi') {
    const im = files.filter(x => x.kind === 'photo' || x.kind === 'vector');
    if (!im.length) return say(T('拼版這裡可以放圖片、PDF、SVG（加成一格）；其他的圖先做好存進圖庫再選'));
    const add = [];
    for (const x of im) { const rel = await importPhoto(x.path); if (rel) add.push((x.kind === 'vector' ? 'filec:' : 'file:') + rel); }
    return editFigures(a => a.push(...add));
  }
  return img ? say(T('這裡放數據檔（CSV、Excel、TXT）')) : importFile(u.path);
}
const importFile = path => (canUseTable() ? sendTable('file', path) : say(T('這種圖沒有數據表可以匯入')));
export const isImage = p => IMAGE_EXTS.includes((p.split('.').pop() || '').toLowerCase());

// ── 拼版 ──
export const figKey = () => (spec() && spec().figures) || 'panels';
export function figRefs() { const t = table(figKey()), i = Math.max(0, t.columns.indexOf('fig')); return t.rows.map(r => r[i] || ''); }
export function editFigures(change) { const a = figRefs(); change(a); setTable(figKey(), { columns: ['fig'], rows: a.map(r => [r]) }); }
export const letter = i => `(${String.fromCharCode(97 + (i % 26))})`;
export function panelRefs(d) {
  const e = Object.entries(d.tables).find(([k]) => k.endsWith(':panels')), i = e ? e[1].columns.indexOf('fig') : -1;
  return i < 0 ? [] : e[1].rows.map(r => r[i]).filter(Boolean);
}
const refs = () => (S.doc && S.doc.template === 'multi' ? panelRefs(S.doc) : []);
export const photoCount = () => refs().filter(r => docOf(r) && docOf(r).t === 'photo').length;
export const chartCount = () => refs().filter(r => !isLocal(r) && ((r.startsWith('tpl:') && r) || docOf(r)) && !['photo', 'multi', null].includes(refTemplate(r))).length;

export const BAR = [['sb_style', 'classic'], ['sb_pos', 'lower right'], ['sb_color', 'auto'], ['sb_label', true], ['sb_box', false]];
/** 拼版的照片對齊（和引擎 multi_mark_style、multi_bar_style 一樣：自己選的；沒選＝照多數，平手照預設） */
export function unifyInfo() {
  if (!S.doc || S.doc.template !== 'multi') return null;
  const panels = [];
  panelRefs(S.doc).forEach((ref, k) => {
    const e = docOf(ref), d = e && e.t === 'photo' && peekDoc(e.f);
    if (!d) return;
    const o = d.options, marks = Array.isArray(o.marks) && o.marks.length > 0, bar = o.scalebar !== false && !!o.photo;
    if (marks || bar) panels.push({ ref, f: e.f, name: e.name, letter: letter(k), marks, lw: o.mark_lw || 'normal', size: o.mark_size || 'normal', hasBar: bar,
      bar: Object.fromEntries(BAR.map(([key, dv]) => [key, o[key] ?? dv])) });
  });
  const pick = (key, vals, dv) => {
    if (opt(key) != null) return opt(key);
    if (!vals.length) return dv;
    const c = new Map();
    vals.forEach(v => c.set(v, (c.get(v) || 0) + 1));
    const top = Math.max(...c.values());
    return c.get(dv) === top ? dv : vals.find(v => c.get(v) === top);
  };
  const mk = panels.filter(p => p.marks), bk = panels.filter(p => p.hasBar);
  const info = {
    lw: pick('mark_lw', mk.map(p => p.lw), 'normal'), size: pick('mark_size', mk.map(p => p.size), 'normal'), marksAuto: opt('mark_lw') == null && opt('mark_size') == null,
    bar: Object.fromEntries(BAR.map(([k, dv]) => [k, pick(k, bk.map(p => p.bar[k]), dv)])), barAuto: BAR.every(([k]) => opt(k) == null),
    panels, keep: new Set(Array.isArray(opt('mark_keep')) ? opt('mark_keep') : []),
  };
  info.marksDiffer = p => p.marks && (p.lw !== info.lw || p.size !== info.size);
  info.barDiffers = p => p.hasBar && BAR.some(([k]) => p.bar[k] !== info.bar[k]);
  return info;
}
export function setKeep(ref, on) {
  const a = (Array.isArray(opt('mark_keep')) ? opt('mark_keep') : []).filter(r => r !== ref);
  if (on) a.push(ref);
  setOption('mark_keep', a.length ? a : null);
}
/** 把那張圖本身的標註、比例尺樣式改成和拼版一樣（改原圖的檔案） */
export async function matchFigure(pp, info) {
  const { relText, rel, LW, SZ } = await import('./marks.js');
  await editDoc(pp.f, d => {
    const o = d.options;
    if (pp.hasBar) for (const [k] of BAR) o[k] = info.bar[k];
    if (!pp.marks) return;
    for (const m of o.marks || []) {                    // 單個標註舊的寫法先換成相對原本全部的檔數，全部改了它們跟著移
      if (m.lw in LW) m.lw = relText(rel(m.lw, o.mark_lw || 'normal', LW));
      if (m.sz in SZ) m.sz = relText(rel(m.sz, o.mark_size || 'normal', SZ));
      if (m.lw == null) delete m.lw;
      if (m.sz == null) delete m.sz;
    }
    if (info.lw === 'normal') delete o.mark_lw; else o.mark_lw = info.lw;
    if (info.size === 'normal') delete o.mark_size; else o.mark_size = info.size;
  });
  setKeep(pp.ref, false);
  dropThumbs();
  say(pp.marks ? T('「{0}」本身的標註、比例尺也改成和拼版一樣了', pp.name) : T('「{0}」本身的比例尺也改成和拼版一樣了', pp.name));
  scheduleRender(true);
}
/** 拼版「放大自 → 自動找位置」：在 from 那張照片裡找 to 那張拍的地方，加一個框，回傳框的序號 */
export async function locateZoom(from, to) {
  const big = docOf(from), small = isLocal(to) ? to.replace(/^filec?:/, '') : (docOf(to) || {}).photo;
  if (!big || !big.photo || !small) return null;
  const r = await api('locate_photo', { big: big.photo, small }).catch(() => null), b = r && r.found && r.found.box;
  if (!b || b.length !== 4) return null;
  let n = 0;
  const ok = await editDoc(big.f, d => {
    const m = (d.options.marks = d.options.marks || []);
    n = m.filter(x => x.t === 'box').length;
    m.push({ t: 'box', p: b.map(v => Math.round(v * 1e5) / 1e5) });
  });
  return ok ? n : null;
}
